import 'dart:developer' as developer;
import 'dart:isolate';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';

import 'core/background_time.dart';
import 'core/core_client.dart';
import 'core/core_errors.dart';
import 'core/native_core_bridge.dart';
import 'core/start_failure.dart';
import 'i18n_generated/l10n/app_localizations.dart';
import 'schema/app.dart';
import 'ui/root_screen.dart';
import 'ui/start_failed_screen.dart';
import 'ui/theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(MyApp(start: await _startCore()));
}

/// The app's database in the support folder – a folder the system keeps
/// the app's own, not the user's documents.
Future<String> _databasePath() async =>
    '${(await getApplicationSupportDirectory()).path}/myapp.db';

/// The Rust core over the app's database, opened naming the views of the
/// first screen ([RootScreen.views]), which start from the open's answer;
/// or why it could not open it (logged), which the app says.
Future<CoreStart> _startCore() async {
  try {
    final named = RootScreen.views;
    final opened = await NativeCoreBridge.open(
      ShellOpen.message(open: OpenT(dbPath: await _databasePath())),
      views: ShellOpen.views(views: named),
    );
    final backgroundTime = await PlatformBackgroundTime.armed();
    return CoreStarted(
      CoreClient(
        opened.bridge,
        constants: opened.constants,
        opened: [
          for (final (at, view) in opened.views.indexed)
            if (at < named.length) (named[at], view),
        ],
        backgroundTime: backgroundTime,
      ),
    );
  } on NotStarted catch (error) {
    developer.log('The core could not start: ${error.reason}', name: 'app');
    return CoreNotStarted(StartFailure.of(error));
  } on MissingPlatformDirectoryException catch (error) {
    developer.log('The core could not start: $error', name: 'app');
    return CoreNotStarted(StartFailure.notMade(error.message));
  }
}

/// Sets the app's state aside off the main isolate – the database and the
/// files beside it renamed, nothing deleted. Throws [NotSetAside] with its
/// kind, or [MissingPlatformDirectoryException].
Future<void> _setAside() async {
  final path = await _databasePath();
  await Isolate.run(() => NativeCoreBridge.setAside(path));
}

/// Whether the core started: opening until its state is loaded.
sealed class CoreStart {
  /// The app's constants, as the open's answer handed them; none while it
  /// opens, or when the open was not made.
  AppConstants? get constants;
}

final class CoreOpening extends CoreStart {
  @override
  AppConstants? get constants => null;
}

final class CoreStarted extends CoreStart {
  CoreStarted(this.client);

  final CoreClient client;

  @override
  AppConstants get constants => client.constants;
}

final class CoreNotStarted extends CoreStart {
  CoreNotStarted(this.failure);

  /// Why, as the open's answer or the platform said it.
  final StartFailure failure;

  @override
  AppConstants? get constants => failure.constants;
}

/// The app over the core's start, opened again when the start-failed
/// screen asks ([open]), its state set aside first for "Start fresh"
/// ([setAside]); once started, the core is never let go.
class MyApp extends StatefulWidget {
  const MyApp({
    super.key,
    required this.start,
    this.open = _startCore,
    this.setAside = _setAside,
  });

  final CoreStart start;

  /// Opens the core again.
  final Future<CoreStart> Function() open;

  /// Sets the app's state aside off the main isolate.
  final Future<void> Function() setAside;

  @override
  State<MyApp> createState() => _MyAppState();
}

class _MyAppState extends State<MyApp> {
  late CoreStart _start = widget.start;

  /// Why "Start fresh" did not set the state aside; none before it was
  /// asked.
  NotSetAsideShown? _notSetAside;

  /// Whether an open or a set aside is under way: a second tap waits for
  /// it, it does nothing.
  bool _busy = false;

  /// Opens again: what the start-failed screen's "Try again" does. Nothing
  /// while an open or a set aside is under way.
  Future<void> _tryAgain() async {
    if (_busy) return;
    _busy = true;
    try {
      await _openAgain();
    } finally {
      _busy = false;
    }
  }

  /// Sets the state aside – the database and the files beside it renamed,
  /// nothing deleted, off the main isolate – and opens again on an empty
  /// one: the start-failed screen's "Start fresh", once the user confirmed
  /// it. Where no state lies, the next open starts empty all the same; any
  /// other refusal is shown on the screen, and after a refused rename
  /// "Start fresh" is no longer offered: the files the text names may lie
  /// under their new names. Nothing while an open or a set aside is under
  /// way.
  Future<void> _startFresh() async {
    if (_busy) return;
    _busy = true;
    try {
      final refused = await _setAsideRefused();
      if (refused == null) {
        await _openAgain();
      } else if (mounted) {
        setState(() => _notSetAside = refused);
      }
    } finally {
      _busy = false;
    }
  }

  Future<void> _openAgain() async {
    setState(() {
      _start = CoreOpening();
      _notSetAside = null;
    });
    final start = await widget.open();
    if (mounted) setState(() => _start = start);
  }

  /// The state set aside; none once it lies aside or there was none, else
  /// why not (logged).
  Future<NotSetAsideShown?> _setAsideRefused() async {
    try {
      await widget.setAside();
      return null;
    } on NotSetAside catch (refused) {
      if (refused.kind == NotSetAsideKind.noState) return null;
      developer.log('The state was not set aside: $refused', name: 'app');
      return NotSetAsideShown(
        refused.reason,
        mayStartFresh: refused.kind != NotSetAsideKind.notRenamed,
      );
    } on MissingPlatformDirectoryException catch (error) {
      developer.log('The state was not set aside: $error', name: 'app');
      return NotSetAsideShown(error.message, mayStartFresh: true);
    }
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
    onGenerateTitle: (context) => AppLocalizations.of(context).appTitle,
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    theme: myAppTheme(Brightness.light, _start.constants),
    darkTheme: myAppTheme(Brightness.dark, _start.constants),
    home: switch (_start) {
      CoreOpening() => const Scaffold(),
      CoreStarted(:final client) => _Running(client: client),
      CoreNotStarted(:final failure) => StartFailedScreen(
        failure: failure,
        notSetAside: _notSetAside,
        onTryAgain: _tryAgain,
        onStartFresh: _startFresh,
      ),
    },
  );
}

/// The app over a started core: the root screen, the core told when the
/// app comes back to the foreground and when it leaves it, a failure no
/// domain code handled over the screen in debug builds.
class _Running extends StatefulWidget {
  const _Running({required this.client});

  final CoreClient client;

  @override
  State<_Running> createState() => _RunningState();
}

class _RunningState extends State<_Running> {
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(
      onResume: widget.client.resume,
      onPause: widget.client.background,
    );
    WidgetsBinding.instance.addPostFrameCallback((_) => widget.client.start());
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Stack(
    children: [
      RootScreen(client: widget.client),
      if (kDebugMode)
        Align(
          alignment: Alignment.topCenter,
          child: ValueListenableBuilder(
            valueListenable: widget.client.unhandled,
            builder: (context, message, _) => message == null
                ? const SizedBox.shrink()
                : SafeArea(
                    child: Padding(
                      padding: EdgeInsets.all(widget.client.theme.screen),
                      child: Text(
                        message,
                        style: Texts.caption.copyWith(
                          color: widget.client.theme.refusal,
                        ),
                      ),
                    ),
                  ),
          ),
        ),
    ],
  );
}
