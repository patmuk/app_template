import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:myapp/core/core_bridge.dart';
import 'package:myapp/core/core_client.dart';
import 'package:myapp/core/core_errors.dart';
import 'package:myapp/core/pulled_view.dart';
import 'package:myapp/i18n_generated/l10n/app_localizations.dart';
import 'package:myapp/schema/app.dart';
import 'package:myapp/schema/app_amboss_generated.dart' as flat;
import 'package:myapp/ui/todo_list_screen.dart';

/// `ViewKind.todoList`'s value.
final _list = ViewKind.todoList.value;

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

final _titleEmpty = TextPhrase_TitleEmpty(
  flat.TextPhraseTitleEmptyObjectBuilder().toBytes(),
);

typedef _Row = ({int id, String title, bool done});

const _milk = (id: 1, title: 'Milk', done: false);
const _eggs = (id: 2, title: 'Eggs', done: true);

/// A `TodoList` view's bytes as the core writes them.
Uint8List _listBytes(List<_Row> rows) => flat.TodoListObjectBuilder(
  todos: [
    for (final row in rows)
      flat.TodoRowObjectBuilder(
        id: row.id,
        title: row.title,
        state: row.done ? flat.TodoState.Done : flat.TodoState.Open,
        createdMs: 0,
      ),
  ],
  openCount: rows.where((row) => !row.done).length,
).toBytes();

/// The result of the shell function `title_refusal` as the core writes it.
Uint8List _titleRefusal({required bool empty}) =>
    flat.ShellFnResultTitleRefusalObjectBuilder(
      valueType: empty ? flat.TitleRefusalTypeId.TitleRefusal_Empty : null,
      value: empty ? flat.TitleRefusalEmptyObjectBuilder() : null,
    ).toBytes();

/// The core's title rule as the tests stand it in: a blank draft is
/// refused.
ShellFns _rule([List<String>? asked]) => ShellFns((_, args) {
  final draft = ShellFnArgs_TitleRefusal(args).draft;
  asked?.add(draft);
  return _titleRefusal(empty: draft.trim().isEmpty);
});

TodoListState _state(_FakeBridge core, {ShellFns? fns}) =>
    TodoListState(CoreClient(core, constants: _constants), fns: fns ?? _rule());

/// The screen over [core] in English.
Future<void> _shown(WidgetTester tester, _FakeBridge core) async {
  await tester.pumpWidget(
    MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: TodoListScreen(
        client: CoreClient(core, constants: _constants),
        fns: _rule(),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  // Scenario: the core tells the list stale; the client pulls it and the
  // screen's list holds the new todo.
  test('a stale notice pulls the list', () async {
    final core = _FakeBridge();
    final todos = _state(core);
    expect((await todos.list.current())?.todos, isEmpty);

    core.rows = [_milk];
    core.stale.add([_list]);

    final list = await todos.list.first((list) => list!.todos.isNotEmpty);
    expect(list?.todos.map((row) => row.title), ['Milk']);
    expect(list?.openCount, 1);
  });

  // Scenario: a blank title is refused: the screen shows the refusal's
  // phrase and the core got the event; the next event that goes through
  // takes the phrase away.
  test('a refused add shows its phrase until an event goes through', () async {
    final core = _FakeBridge()..refusal = Refused(_titleEmpty);
    final todos = _state(core);

    expect(await todos.add(' '), isFalse);
    expect(todos.refusal.value, _titleEmpty);
    expect(core.emitted, [TodoModelEvent.add(title: TodoTitle(' '))]);

    core.refusal = null;
    expect(await todos.add('Milk'), isTrue);
    expect(todos.refusal.value, isNull);
  });

  // Scenario: an event fails for what is no refusal – the store, a bug –:
  // logged, the add did not happen, the screen goes on without a phrase.
  test('a failed event is no refusal', () async {
    final core = _FakeBridge()..refusal = const NotMade('a panic');
    final todos = _state(core);

    expect(await todos.add('Milk'), isFalse);
    expect(todos.refusal.value, isNull);
  });

  // Scenario: the screen asks the title rule as the user types: each draft
  // reaches the core's function, a refused one is refused; an answer that
  // cannot be read is logged, the command stays offered.
  test('the title rule is asked through the shell functions', () {
    final asked = <String>[];
    final todos = _state(_FakeBridge(), fns: _rule(asked));

    expect(todos.refuses(' '), isTrue);
    expect(todos.refuses('Milk'), isFalse);
    expect(asked, [' ', 'Milk']);
    final unreadable = ShellFns((_, _) => Uint8List.fromList([1, 2, 3]));
    expect(_state(_FakeBridge(), fns: unreadable).refuses(' '), isFalse);
  });

  // Scenario: an empty list says so; "Clear done" and "Add" are off.
  testWidgets('an empty list says there is nothing to do', (tester) async {
    await _shown(tester, _FakeBridge());

    expect(find.text('Nothing to do.'), findsOneWidget);
    expect(find.text('0 open todos'), findsOneWidget);
    expect(_enabled(tester, 'Add'), isFalse);
    expect(_enabled(tester, 'Clear done'), isFalse);
  });

  // Scenario: a title is typed and added: "Add" is off while the rule
  // refuses the draft; the add is emitted and the field is empty again. A
  // refused one leaves its draft and shows the phrase.
  testWidgets('a todo is added as its title is typed', (tester) async {
    final core = _FakeBridge();
    await _shown(tester, core);

    await tester.enterText(find.byType(TextField), 'Milk');
    await tester.pump();
    core.refusal = Refused(_titleEmpty);
    await tester.tap(find.text('Add'));
    await tester.pumpAndSettle();
    expect(find.text('A todo needs a title.'), findsOneWidget);
    expect(find.widgetWithText(TextField, 'Milk'), findsOneWidget);

    core.refusal = null;
    await tester.tap(find.text('Add'));
    await tester.pumpAndSettle();
    expect(core.emitted.last, TodoModelEvent.add(title: TodoTitle('Milk')));
    expect(find.text('A todo needs a title.'), findsNothing);
    expect(find.widgetWithText(TextField, 'Milk'), findsNothing);
    expect(_enabled(tester, 'Add'), isFalse);
  });

  // Scenario: a line is tapped, its bin is tapped, the done ones are
  // cleared: each is the event of that todo.
  testWidgets('a line\'s actions emit its events', (tester) async {
    final core = _FakeBridge()..rows = [_milk, _eggs];
    await _shown(tester, core);

    await tester.tap(find.text('Milk'));
    await tester.tap(find.byTooltip('Delete').last);
    await tester.tap(find.text('Clear done'));
    await tester.pumpAndSettle();

    expect(core.emitted, [
      TodoModelEvent.toggleDone(id: TodoId(1)),
      TodoModelEvent.delete(id: TodoId(2)),
      TodoModelEvent.clearDone(),
    ]);
  });

  // Scenario: a todo is renamed in its dialog, which starts at its title:
  // "Save" is off while the rule refuses; cancelled, nothing is emitted.
  testWidgets('a todo is renamed in its dialog', (tester) async {
    final core = _FakeBridge()..rows = [_milk];
    await _shown(tester, core);
    final field = find.descendant(
      of: find.byType(AlertDialog),
      matching: find.byType(TextField),
    );

    await tester.tap(find.byTooltip('Rename'));
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(field).controller?.text, 'Milk');
    await tester.enterText(field, ' ');
    await tester.pump();
    expect(_enabled(tester, 'Save'), isFalse);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(core.emitted, isEmpty);

    await tester.tap(find.byTooltip('Rename'));
    await tester.pumpAndSettle();
    await tester.enterText(field, 'Oat milk');
    await tester.pump();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(core.emitted, [
      TodoModelEvent.rename(id: TodoId(1), title: TodoTitle('Oat milk')),
    ]);
  });
}

/// Whether the button labelled [label] can be tapped.
bool _enabled(WidgetTester tester, String label) => tester
    .widget<ButtonStyleButton>(
      find.ancestor(
        of: find.text(label),
        matching: find.bySubtype<ButtonStyleButton>(),
      ),
    )
    .enabled;

/// A core whose list is [rows]; it answers every event with [refusal].
final class _FakeBridge implements CoreBridge {
  final StreamController<List<int>> stale = StreamController();
  final StreamController<String> unhandled = StreamController();
  final List<Uint8List> emitted = [];
  List<_Row> rows = [];
  Object? refusal;

  @override
  Stream<List<int>> get staleViews => stale.stream;

  @override
  Stream<String> get unhandledErrors => unhandled.stream;

  @override
  void start() {}

  @override
  void resume() {}

  @override
  Future<void> background() async {}

  @override
  Future<void> emit(Uint8List event) async {
    emitted.add(event);
    if (refusal case final refusal?) throw refusal;
  }

  @override
  Future<ViewBytes?> pull(int kind, Uint8List args, Uint8List? held) async =>
      (bytes: _listBytes(rows), digest: Uint8List(16));

  @override
  Future<Uint8List> query(Uint8List query) async => query;
}
