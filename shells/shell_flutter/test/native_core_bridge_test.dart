import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:myapp/core/core_errors.dart';
import 'package:myapp/core/native_core_bridge.dart';
import 'package:myapp/schema/app.dart';

/// A kind no view of the app has: views are numbered from 0, far fewer.
const _noView = 0xffff;

/// A kind no shell function of the app has: they are numbered from 0, far
/// fewer.
const _noShellFn = 0xffff;

/// A fresh temporary folder of the test's own.
Future<String> _folder() async =>
    (await Directory.systemTemp.createTemp('native_core_bridge')).path;

/// The open message of the database at [path].
Uint8List _opening(String path) => ShellOpen.message(open: OpenT(dbPath: path));

/// The real core through dart:ffi, on a database of the test's own: the
/// library the build hook built for this host.
Future<NativeCoreBridge> _fresh() async =>
    (await NativeCoreBridge.open(_opening('${await _folder()}/app.db'))).bridge;

/// A failed open's [NotStarted]: why, and the app's constants with it.
TypeMatcher<NotStarted> _notStartedWithTheConstants() => isA<NotStarted>()
    .having((error) => error.reason, 'reason', isNotEmpty)
    .having((error) => error.constants?.appName, 'constants.appName', 'MyApp');

void main() {
  // Scenario: the real core is called with a kind no shell function has,
  // as every app's dispatcher answers it: refused with the error, which
  // names the kind – copied out of the shell's buffer, and the same when
  // handed (no buffer: the way an answer longer than it takes).
  test('a call of no shell function is refused with its error', () {
    final named = 'no shell function is of the kind $_noShellFn';
    String refused(Uint8List Function(int, Uint8List) call) {
      try {
        call(_noShellFn, Uint8List(0));
      } on CoreFailure catch (failure) {
        return failure.message;
      }
      fail('a call of no shell function was answered');
    }

    expect(refused(NativeCoreBridge.call), contains(named));
    expect(
      refused(NativeCoreBridge.callHanded),
      refused(NativeCoreBridge.call),
    );
  });

  // Scenario: the core opens naming no views: its answer holds the app's
  // constants – the core's, which the shell's theme reads – and no view.
  test('the open is answered with the app\'s constants', () async {
    final opened = await NativeCoreBridge.open(
      _opening('${await _folder()}/app.db'),
    );

    expect(opened.constants.appName, 'MyApp');
    expect(opened.constants.screenSpacing, greaterThan(0));
    expect(opened.views, isEmpty);
  });

  // Scenario: the open names a view the core cannot pull: the open fails,
  // and says why with the app's constants.
  test('a view named at the open that cannot be pulled fails it', () async {
    await expectLater(
      NativeCoreBridge.open(
        _opening('${await _folder()}/app.db'),
        views: ShellOpen.views(
          views: const [OpenViewT(kind: _noView, args: [])],
        ),
      ),
      throwsA(_notStartedWithTheConstants()),
    );
  });

  // Scenario: bytes that are no event, a kind no view has and bytes that
  // are no query reach the core: each fails with the error's bytes, which
  // the typed layer reads – the error and the core's text of it.
  test('the core refuses what it cannot read, with its error', () async {
    final core = await _fresh();

    await expectLater(
      core.emit(Uint8List.fromList([1, 2, 3])),
      throwsA(
        isA<CoreFailure>()
            .having(
              (failure) => failure.error,
              'error',
              isA<ProcessingError_Malformed>(),
            )
            .having((failure) => failure.message, 'message', isNotEmpty),
      ),
    );
    await expectLater(
      core.pull(_noView, Uint8List(0), null),
      throwsA(isA<CoreFailure>()),
    );
    await expectLater(
      core.query(Uint8List.fromList([9])),
      throwsA(isA<CoreFailure>()),
    );
  });

  // Scenario: the app starts, leaves the foreground – the flush completes
  // once written – and comes back.
  test('the lifecycle reaches the core', () async {
    final core = await _fresh();

    core.start();
    await core.background();
    core.resume();
    await core.background();
  });

  // Scenario: a database whose folder is a file does not open: the core did
  // not start, and says why with the app's constants, which the
  // start-failed screen is padded by.
  test(
    'a database that cannot be opened is why the core did not start',
    () async {
      final file = File('${await _folder()}/not_a_folder')
        ..writeAsStringSync('a file');

      await expectLater(
        NativeCoreBridge.open(_opening('${file.path}/app.db')),
        throwsA(
          _notStartedWithTheConstants()
              .having((error) => error.failure, 'failure', OpenFailure.noAccess)
              .having((error) => error.mayOpenAgain, 'mayOpenAgain', isTrue),
        ),
      );
    },
  );

  // Scenario: the app's database holds other bytes – damaged –: the open
  // fails as unreadable, not to be tried again. Set aside, the damaged file
  // lies whole under its new name and nothing at the path; the next open
  // there starts empty and opens. With no state at the path, setting it
  // aside again says so by its kind.
  test('a damaged state set aside lets the next open start empty', () async {
    final path = '${await _folder()}/app.db';
    final damaged = Uint8List.fromList(List.filled(4096, 0xab));
    File(path).writeAsBytesSync(damaged);

    await expectLater(
      NativeCoreBridge.open(_opening(path)),
      throwsA(
        _notStartedWithTheConstants()
            .having((error) => error.failure, 'failure', OpenFailure.unreadable)
            .having((error) => error.mayOpenAgain, 'mayOpenAgain', isFalse),
      ),
    );

    final setAside = NativeCoreBridge.setAside(path);
    expect(File(setAside).readAsBytesSync(), damaged);
    expect(File(path).existsSync(), isFalse);

    final opened = await NativeCoreBridge.open(_opening(path));
    await opened.bridge.background();
    final none = '${await _folder()}/none.db';
    expect(
      () => NativeCoreBridge.setAside(none),
      throwsA(
        isA<NotSetAside>().having(
          (refused) => refused.kind,
          'kind',
          NotSetAsideKind.noState,
        ),
      ),
    );
  });
}
