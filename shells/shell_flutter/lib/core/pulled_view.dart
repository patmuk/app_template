import 'dart:async';
import 'dart:developer' as developer;

import 'package:flutter/foundation.dart';

/// A view's bytes a pull hands, and their digest, which the view keeps and
/// sends with its next pull.
typedef ViewBytes = ({Uint8List bytes, Uint8List digest});

/// One pull of a view: the digest held (none before the first pull lands),
/// answered with the view's bytes, or `null` when they have that digest.
typedef PullView = Future<ViewBytes?> Function(Uint8List? held);

/// One view of the core, as the shell last pulled it. A stale notice marks
/// it dirty and it pulls; a notice during a pull makes exactly one more
/// pull follow. The pull sends the digest of the bytes the view holds: the
/// core hands nothing when they did not change, and the value stays. A
/// failed pull keeps the value and waits for the next notice. The value is
/// only ever what was pulled, read by [read] from the view's bytes.
///
/// Listen to it in a widget; after a command, [current] or [first].
class PulledView<T> extends ChangeNotifier implements ValueListenable<T> {
  /// [initial] until the first pull lands; with a [digest] – the bytes
  /// [initial] was read from had it, as an open's answer hands a view –
  /// [initial] is the view as pulled, and it pulls on its first notice.
  PulledView(
    this._name,
    T initial, {
    required this._pull,
    required this._read,
    Uint8List? digest,
  }) : _value = initial,
       _digest = digest,
       _dirty = digest == null;

  final String _name;
  final PullView _pull;
  final T Function(Uint8List bytes) _read;
  T _value;
  Uint8List? _digest;
  bool _dirty;
  Future<void>? _pulling;
  bool _disposed = false;
  final List<_Waiter<T>> _waiters = [];

  /// The last pulled view.
  @override
  T get value => _value;

  /// A step made this view stale.
  void markDirty() {
    _dirty = true;
    _refresh();
  }

  /// The view, pulled first while it is stale or a pull is running.
  Future<T> current() async {
    if (_dirty || _pulling != null) await _refresh();
    return _value;
  }

  /// The view once it holds a value [wanted] takes: as pulled now, or the
  /// first such value a later pull lands.
  Future<T> first(bool Function(T value) wanted) async {
    final now = await current();
    if (wanted(now)) return now;
    final waiter = _Waiter(wanted);
    _waiters.add(waiter);
    return waiter.completer.future;
  }

  Future<void> _refresh() => _pulling ??= _pullWhileDirty();

  Future<void> _pullWhileDirty() async {
    try {
      while (_dirty && !_disposed) {
        _dirty = false;
        final pulled = await _pull(_digest);
        if (pulled != null) _assign(_read(pulled.bytes), pulled.digest);
      }
    } catch (error, stack) {
      // The next stale notice pulls again.
      _dirty = true;
      developer.log(
        'pulling the $_name view failed',
        name: 'views',
        error: error,
        stackTrace: stack,
      );
    } finally {
      _pulling = null;
    }
  }

  void _assign(T value, Uint8List digest) {
    if (_disposed) return;
    _value = value;
    _digest = digest;
    notifyListeners();
    final ready = _waiters.where((waiter) => waiter.wanted(value)).toList();
    _waiters.removeWhere(ready.contains);
    for (final waiter in ready) {
      waiter.completer.complete(value);
    }
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

class _Waiter<T> {
  _Waiter(this.wanted);

  final bool Function(T value) wanted;
  final Completer<T> completer = Completer();
}
