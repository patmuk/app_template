import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:myapp/core/pulled_view.dart';

/// A view whose value is its bytes' first byte.
int _first(Uint8List bytes) => bytes.first;

ViewBytes _bytes(int value, int digest) =>
    (bytes: Uint8List.fromList([value]), digest: Uint8List.fromList([digest]));

void main() {
  // Scenario: notices while a pull runs make exactly one more pull follow,
  // which brings the newest value.
  test('notices during a pull make one more pull', () async {
    final source = _Source();
    final view = PulledView('count', 0, pull: source.next, read: _first);

    view.markDirty();
    await source.firstPullRuns.future;
    view.markDirty();
    view.markDirty();
    source.letTheFirstPullFinish.complete();
    final pulled = await view.current();

    expect(source.pulls, 2);
    expect(pulled, 2);
  });

  // Scenario: a pull sends the digest of the bytes the view holds; the core
  // answers that nothing changed, and the value stays, its listeners not
  // told.
  test('a pull sends the digest held and an unchanged view stays', () async {
    final held = <Uint8List?>[];
    final answers = [_bytes(7, 1), null];
    final view = PulledView(
      'count',
      0,
      pull: (digest) async {
        held.add(digest);
        return answers.removeAt(0);
      },
      read: _first,
    );
    var told = 0;
    view.addListener(() => told++);

    expect(await view.current(), 7);
    view.markDirty();
    expect(await view.current(), 7);

    expect(held, [
      null,
      Uint8List.fromList([1]),
    ]);
    expect(told, 1);
  });

  // Scenario: a pull that fails keeps the value; the view stays stale, so
  // the next asking pulls again and lands the new one.
  test('a failed pull keeps the value and the view stale', () async {
    var pulls = 0;
    final view = PulledView(
      'count',
      0,
      pull: (_) async => switch (++pulls) {
        1 => _bytes(1, 1),
        2 => throw StateError('the store failed'),
        _ => _bytes(3, 3),
      },
      read: _first,
    );

    expect(await view.current(), 1);
    view.markDirty();
    await Future<void>.delayed(Duration.zero);
    expect(pulls, 2);
    expect(view.value, 1);

    expect(await view.current(), 3);
  });

  // Scenario: a screen waits for the view to show what its command did:
  // `first` completes with the first pulled value that holds it.
  test('first waits for a value a later pull lands', () async {
    final values = [_bytes(1, 1), _bytes(2, 2)];
    final view = PulledView(
      'count',
      0,
      pull: (_) async => values.removeAt(0),
      read: _first,
    );
    expect(await view.current(), 1);

    final two = view.first((value) => value == 2);
    view.markDirty();

    expect(await two, 2);
  });
}

/// What a pull reads: one more each time; the first waits until the test
/// lets it finish.
final class _Source {
  int pulls = 0;
  final Completer<void> firstPullRuns = Completer();
  final Completer<void> letTheFirstPullFinish = Completer();

  Future<ViewBytes?> next(Uint8List? held) async {
    final pull = ++pulls;
    if (pull == 1) {
      firstPullRuns.complete();
      await letTheFirstPullFinish.future;
    }
    return _bytes(pull, pull);
  }
}
