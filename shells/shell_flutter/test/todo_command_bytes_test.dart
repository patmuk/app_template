import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:myapp/schema/app.dart';

/// What to do when the schema changed: the golden is written again.
const _stale = 'the schema changed: run this test with --update-goldens';

void main() {
  // Scenario: an add of "Milk" as the typed layer writes it: it reads back
  // as that event, and its bytes are the fixture the bridge's test emits
  // (`app_wiring/myapp_shell_bridge/tests/todo_from_dart.rs`);
  // `flutter test --update-goldens` writes it there.
  test('an add is written as the bytes Rust reads', () {
    final bytes = TodoModelEvent.add(title: TodoTitle('Milk'));
    final fixture = File('test/fixtures/todo_add.bin');
    if (autoUpdateGoldenFiles) fixture.writeAsBytesSync(bytes);

    final event = EventMessage(bytes).event;

    expect(
      event,
      isA<Event_TodoModel>().having(
        (model) => model.command,
        'command',
        isA<TodoModelCommand_Add>().having(
          (add) => add.title,
          'title',
          TodoTitle('Milk'),
        ),
      ),
    );
    expect(bytes, fixture.readAsBytesSync(), reason: _stale);
  });
}
