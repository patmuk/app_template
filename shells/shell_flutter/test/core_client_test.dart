import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:myapp/core/background_time.dart';
import 'package:myapp/core/core_bridge.dart';
import 'package:myapp/core/core_client.dart';
import 'package:myapp/core/pulled_view.dart';
import 'package:myapp/schema/app.dart';
import 'package:myapp/schema/app_amboss_generated.dart' as flat;

/// Two kinds of view the fake core has.
const _counter = 0;
const _other = 1;

int _first(Uint8List bytes) => bytes.first;

/// The app's constants as the tests stand them in: the core's own come
/// with an open's answer.
final _constants = AppConstants(
  flat.AppConstantsObjectBuilder(
    appName: 'Test',
    palette: flat.PaletteObjectBuilder(
      refusal: flat.SwatchObjectBuilder(red: 1, green: 2, blue: 3),
      seed: flat.SwatchObjectBuilder(red: 4, green: 5, blue: 6),
    ),
    screenSpacing: 16,
  ).toBytes(),
);

/// The view of [kind] named at an open, and its answer: one byte, [value],
/// at a digest of its own.
(OpenViewT, OpenedView) _answered(int kind, int value) => (
  OpenViewT(kind: kind, args: const []),
  OpenedView(
    flat.OpenedViewObjectBuilder(
      kind: kind,
      bytes: [value],
      digest: List.filled(16, 7),
    ).toBytes(),
  ),
);

void main() {
  // Scenario: a view the screen asks for is pulled at once; a stale notice
  // of its kind pulls it again, one of another kind does not.
  test('a view is pulled at once and again on its stale notice', () async {
    final core = _FakeBridge();
    final client = CoreClient(core, constants: _constants);

    final view = client.view(_counter, 0, _first);
    expect(await view.current(), 1);
    core.stale.add([_other]);
    await Future<void>.delayed(Duration.zero);
    expect(core.pulls[_counter], 1);
    core.stale.add([_other, _counter]);

    expect(await view.first((value) => value == 2), 2);
    await client.dispose();
  });

  // Scenario: a view named at the open starts from the bytes its answer
  // holds, without a pull; its kind's stale notice pulls it.
  test('a view named at the open starts from its answer', () async {
    final core = _FakeBridge();
    final client = CoreClient(
      core,
      constants: _constants,
      opened: [_answered(_counter, 9)],
    );

    final view = client.view(_counter, 0, _first);
    expect(view.value, 9);
    await Future<void>.delayed(Duration.zero);
    expect(core.pulls[_counter], isNull);
    core.stale.add([_counter]);

    expect(await view.first((value) => value == 1), 1);
    await client.dispose();
  });

  // Scenario: a view whose value may be none is named at the open, and its
  // answer reads as none: the view starts at none – not at its initial
  // value – without a pull.
  test('a view answered none starts at none', () async {
    final core = _FakeBridge();
    final client = CoreClient(
      core,
      constants: _constants,
      opened: [_answered(_counter, 0)],
    );

    final view = client.view<int?>(
      _counter,
      5,
      (bytes) => bytes.first == 0 ? null : bytes.first,
    );
    expect(view.value, isNull);
    await Future<void>.delayed(Duration.zero);
    expect(core.pulls[_counter], isNull);
    await client.dispose();
  });

  // Scenario: the reader of a view named at the open throws something no
  // format error – a bug of the reader –: logged, the view starts at its
  // initial value and pulls.
  test('a reader that throws at the open leaves the view to pull', () async {
    final core = _FakeBridge();
    final client = CoreClient(
      core,
      constants: _constants,
      opened: [_answered(_counter, 9)],
    );
    var reads = 0;

    final view = client.view(_counter, 0, (bytes) {
      reads += 1;
      if (reads == 1) throw StateError('a reader that fails');
      return bytes.first;
    });

    expect(view.value, 0);
    expect(await view.first((value) => value == 1), 1);
    expect(core.pulls[_counter], 1);
    await client.dispose();
  });

  // Scenario: a stale notice of a view's kind comes before a screen asks
  // for the view named at the open: its answer is stale, so the view is
  // pulled at once.
  test('a stale notice before the view is asked drops its answer', () async {
    final core = _FakeBridge();
    final client = CoreClient(
      core,
      constants: _constants,
      opened: [_answered(_counter, 9)],
    );
    core.stale.add([_counter]);
    await Future<void>.delayed(Duration.zero);

    final view = client.view(_counter, 0, _first);

    expect(await view.current(), 1);
    expect(core.pulls[_counter], 1);
    await client.dispose();
  });

  // Scenario: the same view asked twice is the same view; its arguments
  // tell two views of one kind apart.
  test('a view is one per kind and arguments', () async {
    final client = CoreClient(_FakeBridge(), constants: _constants);

    final view = client.view(_counter, 0, _first);

    expect(identical(client.view(_counter, 0, _first), view), isTrue);
    expect(
      identical(
        client.view(_counter, 0, _first, args: Uint8List.fromList([5])),
        view,
      ),
      isFalse,
    );
    await client.dispose();
  });

  // Scenario: an event's bytes go to the core as they are; its refusal
  // reaches the screen that emitted it.
  test('an event goes to the core and its refusal comes back', () async {
    final core = _FakeBridge();
    final client = CoreClient(core, constants: _constants);
    final event = Uint8List.fromList([4, 2]);

    await client.emit(event);
    core.refusal = StateError('refused');

    await expectLater(client.emit(event), throwsStateError);
    expect(core.emitted, [event, event]);
    await client.dispose();
  });

  // Scenario: a failure no domain code handled is shown in development
  // builds, which the tests are.
  test('an unhandled failure is shown', () async {
    final core = _FakeBridge();
    final client = CoreClient(core, constants: _constants);

    core.unhandled.add('a bug');
    await Future<void>.delayed(Duration.zero);

    expect(client.unhandled.value, 'a bug');
    await client.dispose();
  });

  // Scenario: the lifecycle the app reports reaches the core in order.
  test('the lifecycle reaches the core', () async {
    final core = _FakeBridge();
    final client = CoreClient(core, constants: _constants);

    client.start();
    client.background();
    client.resume();

    expect(core.lifecycle, ['start', 'background', 'resume']);
    await client.dispose();
  });

  // Scenario: the app leaves the foreground – the background time the
  // platform holds is released only once the core answered that
  // everything is written.
  test('the background time is released once the core answers', () async {
    final core = _FakeBridge()..backgroundAnswer = Completer();
    final time = _FakeBackgroundTime();
    final client = CoreClient(
      core,
      constants: _constants,
      backgroundTime: time,
    );

    final written = client.background();
    await Future<void>.delayed(Duration.zero);
    expect(core.lifecycle, ['background']);
    expect(time.released, 0);

    core.backgroundAnswer!.complete();
    await written;

    expect(time.released, 1);
    await client.dispose();
  });

  // Scenario: the core's write on the way out fails – the background time
  // is released all the same, the failure the caller's.
  test('the background time is released when the write fails', () async {
    final core = _FakeBridge()..backgroundAnswer = Completer();
    final time = _FakeBackgroundTime();
    final client = CoreClient(
      core,
      constants: _constants,
      backgroundTime: time,
    );

    final written = client.background();
    core.backgroundAnswer!.completeError(StateError('the store is gone'));

    await expectLater(written, throwsStateError);
    expect(time.released, 1);
    await client.dispose();
  });
}

/// The platform's background time as a count of its releases.
final class _FakeBackgroundTime implements BackgroundTime {
  int released = 0;

  @override
  void release() => released++;
}

/// A core whose every view is a counter: each pull hands one more, and a
/// fresh digest with it.
final class _FakeBridge implements CoreBridge {
  final StreamController<List<int>> stale = StreamController();
  final StreamController<String> unhandled = StreamController();
  final Map<int, int> pulls = {};
  final List<Uint8List> emitted = [];
  final List<String> lifecycle = [];
  Object? refusal;

  /// When set, `background` completes with it.
  Completer<void>? backgroundAnswer;

  @override
  Stream<List<int>> get staleViews => stale.stream;

  @override
  Stream<String> get unhandledErrors => unhandled.stream;

  @override
  void start() => lifecycle.add('start');

  @override
  void resume() => lifecycle.add('resume');

  @override
  Future<void> background() async {
    lifecycle.add('background');
    await backgroundAnswer?.future;
  }

  @override
  Future<void> emit(Uint8List event) async {
    emitted.add(event);
    if (refusal case final refusal?) throw refusal;
  }

  @override
  Future<ViewBytes?> pull(int kind, Uint8List args, Uint8List? held) async {
    final pull = pulls[kind] = (pulls[kind] ?? 0) + 1;
    return (
      bytes: Uint8List.fromList([pull]),
      digest: Uint8List.fromList([pull]),
    );
  }

  @override
  Future<Uint8List> query(Uint8List query) async => query;
}
