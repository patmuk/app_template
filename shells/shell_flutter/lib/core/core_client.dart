import 'dart:async';
import 'dart:convert';
import 'dart:developer' as developer;

import 'package:flutter/foundation.dart';

import '../schema/app.dart';
import 'background_time.dart';
import 'core_bridge.dart';
import 'pulled_view.dart';

/// The screens' hold on the Rust core: the app's constants and the first
/// views the open was answered with, events out ([emit]), the views
/// pulled back when the core tells them stale ([view]). No rule lives
/// here: what an event means is the core's, its bytes the typed layer's.
class CoreClient {
  /// The client over [_bridge]: the app's [constants], the views [opened] –
  /// each named at the open, as answered – to start from, the app kept
  /// running by [_backgroundTime] while it writes on the way out.
  CoreClient(
    this._bridge, {
    required this.constants,
    List<(OpenViewT, OpenedView)> opened = const [],
    this._backgroundTime = const NoBackgroundTime(),
  }) : _opened = {
         for (final (named, answered) in opened)
           (kind: named.kind, args: base64Encode(named.args)): answered,
       } {
    _stale = _bridge.staleViews.listen(_markStale);
    _unhandled = _bridge.unhandledErrors.listen(_show);
  }

  /// The app's constants, as the open's answer handed them.
  final AppConstants constants;

  final CoreBridge _bridge;
  final BackgroundTime _backgroundTime;
  late final StreamSubscription<List<int>> _stale;
  late final StreamSubscription<String> _unhandled;

  /// Every view pulled so far, by its kind and its arguments. A view is
  /// the app's for the process: the same one asked again is the same.
  final Map<_ViewKey, PulledView<Object?>> _views = {};

  /// The views the open's answer holds and no screen asked for yet: where
  /// each starts. A stale notice of its kind drops one – its view then
  /// pulls at once.
  final Map<_ViewKey, OpenedView> _opened;

  /// A failure no domain code handled, shown in development builds: a bug
  /// to fix with a failure path in the core.
  final ValueNotifier<String?> unhandled = ValueNotifier(null);

  /// The view of [kind] (`ViewKind`'s value) with the bytes of its
  /// arguments [args], read by [read] from its bytes: started from the
  /// open's answer where it holds the view, else pulled now; again on each
  /// stale notice of its kind; [initial] until the first pull lands.
  PulledView<T> view<T>(
    int kind,
    T initial,
    T Function(Uint8List bytes) read, {
    Uint8List? args,
  }) {
    final arguments = args ?? Uint8List(0);
    final key = (kind: kind, args: base64Encode(arguments));
    final known = _views[key];
    if (known is PulledView<T>) return known;
    final answered = _started(_opened.remove(key), read);
    final view = PulledView<T>(
      '$kind',
      answered == null ? initial : answered.value,
      pull: (held) => _bridge.pull(kind, arguments, held),
      read: read,
      digest: answered?.digest,
    );
    _views[key] = view;
    if (answered == null) view.markDirty();
    return view;
  }

  /// Emits [event] (an `EventMessage`, written by the typed layer) and
  /// completes once the core made its command's change. Throws `Refused`
  /// with the phrase to show when the event was refused.
  Future<void> emit(Uint8List event) => _bridge.emit(event);

  void start() => _bridge.start();

  void resume() => _bridge.resume();

  /// Completes once everything pending is written; the background time
  /// the platform holds meanwhile is released then, failed or not.
  Future<void> background() async {
    try {
      await _bridge.background();
    } finally {
      _backgroundTime.release();
    }
  }

  void _markStale(List<int> kinds) {
    _opened.removeWhere((key, _) => kinds.contains(key.kind));
    for (final MapEntry(:key, :value) in _views.entries) {
      if (kinds.contains(key.kind)) value.markDirty();
    }
  }

  void _show(String message) {
    developer.log(message, name: 'core', level: 1000);
    if (kDebugMode) unhandled.value = message;
  }

  Future<void> dispose() async {
    await _stale.cancel();
    await _unhandled.cancel();
    for (final view in _views.values) {
      view.dispose();
    }
    unhandled.dispose();
  }
}

typedef _ViewKey = ({int kind, String args});

/// The value and the digest [answered] starts its view at; `null` (logged)
/// for none, or bytes [read] or the typed layer refuse – whatever it
/// throws, as a pull's reader – the view then pulls.
({T value, Uint8List digest})? _started<T>(
  OpenedView? answered,
  T Function(Uint8List bytes) read,
) {
  if (answered == null) return null;
  try {
    final digest = Uint8List.fromList(answered.digest);
    if (digest.length != 16) {
      throw FormatException('a digest of ${digest.length} bytes');
    }
    return (value: read(Uint8List.fromList(answered.bytes)), digest: digest);
  } catch (error, stack) {
    developer.log(
      "the open's ${answered.kind} view is unreadable",
      name: 'views',
      error: error,
      stackTrace: stack,
    );
    return null;
  }
}
