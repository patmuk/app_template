import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:myapp/core/core_errors.dart';
import 'package:myapp/core/native_core_bridge.dart';
import 'package:myapp/schema/app.dart';

/// `ViewKind.todoList`'s value.
final _todoList = ViewKind.todoList.value;

/// The real core through dart:ffi, on a database of the test's own, opened
/// naming [views].
Future<NativeOpened> _opened({List<OpenViewT> views = const []}) async {
  final folder = await Directory.systemTemp.createTemp('todo_native_core');
  return NativeCoreBridge.open(
    ShellOpen.message(open: OpenT(dbPath: '${folder.path}/app.db')),
    views: ShellOpen.views(views: views),
  );
}

Future<NativeCoreBridge> _fresh() async => (await _opened()).bridge;

List<String> _titles(Uint8List bytes) =>
    TodoList(bytes).todos.map((todo) => todo.title).toList();

void main() {
  // Scenario: the list pulled through dart:ffi hands its bytes – read where
  // Rust wrote them – and its digest; pulled with that digest, nothing. An
  // add the typed layer writes is emitted: the core tells the list stale, and
  // its pull hands the list with the add and a new digest.
  test('an add makes the list stale and the pull hands it changed', () async {
    final core = await _fresh();
    final none = Uint8List(0);
    final first = (await core.pull(_todoList, none, null))!;
    expect(first.digest, hasLength(16));
    expect(_titles(first.bytes), isEmpty);
    expect(await core.pull(_todoList, none, first.digest), isNull);
    final listStale = core.staleViews.firstWhere(
      (kinds) => kinds.contains(_todoList),
    );

    await core.emit(TodoModelEvent.add(title: TodoTitle('Milk')));

    await listStale;
    final changed = (await core.pull(_todoList, none, first.digest))!;
    expect(changed.digest, isNot(first.digest));
    expect(_titles(changed.bytes), ['Milk']);
    expect(await core.pull(_todoList, none, changed.digest), isNull);
  });

  // Scenario: the open names the list: its answer holds the list's bytes
  // and their digest, where the screen's view starts – a pull with that
  // digest hands nothing.
  test('the list named at the open is answered with its digest', () async {
    final opened = await _opened(
      views: [OpenViewT(kind: _todoList, args: const [])],
    );

    final [list] = opened.views;
    expect(list.kind, _todoList);
    expect(_titles(Uint8List.fromList(list.bytes)), isEmpty);
    final digest = Uint8List.fromList(list.digest);
    expect(await opened.bridge.pull(_todoList, Uint8List(0), digest), isNull);
  });

  // Scenario: the title rule is called as a screen asks it while the user
  // types – synchronously through dart:ffi, no core opened: a blank or too
  // long draft is refused, a title is not.
  test('the title rule is the core\'s, called synchronously', () {
    const fns = ShellFns(NativeCoreBridge.call);

    expect(fns.titleRefusal(draft: '   '), isA<TitleRefusal_Empty>());
    expect(
      fns.titleRefusal(draft: 'x' * 201),
      isA<TitleRefusal_TooLong>().having((refusal) => refusal.max, 'max', 200),
    );
    expect(fns.titleRefusal(draft: ' Milk '), isNull);
  });

  // Scenario: an add of a blank title is refused as the core reads its
  // `TodoTitle`: the phrase to show crosses as the core wrote it, read by
  // the typed layer.
  test('a refused add throws its phrase', () async {
    final core = await _fresh();

    await expectLater(
      core.emit(TodoModelEvent.add(title: TodoTitle('   '))),
      throwsA(
        isA<Refused>().having(
          (refused) => refused.phrase,
          'phrase',
          isA<TextPhrase_TitleEmpty>(),
        ),
      ),
    );
  });
}
