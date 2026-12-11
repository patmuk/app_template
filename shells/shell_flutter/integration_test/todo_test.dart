import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:myapp/main.dart' as app;

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  // Scenario: a todo typed on a device, on the real core over the app's own
  // database, shows in the list, and is gone once deleted. The database
  // stays between runs: the title is new with each, and the list – oldest
  // first, built as far as it shows – is scrolled to it.
  testWidgets('a todo typed and added shows in the list', (tester) async {
    final title = 'Milk ${DateTime.now().millisecondsSinceEpoch}';
    await app.main();
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField), title);
    await tester.pump();
    await tester.tap(find.byType(FilledButton));
    await _until(tester, () => _typed(tester).isEmpty);
    final line = find.descendant(
      of: find.byType(ListView),
      matching: find.text(title),
    );
    await tester.scrollUntilVisible(
      line,
      200,
      scrollable: find.descendant(
        of: find.byType(ListView),
        matching: find.byType(Scrollable),
      ),
    );
    expect(line, findsOneWidget);

    final delete = find.descendant(
      of: find.ancestor(of: line, matching: find.byType(InkWell)).first,
      matching: find.byIcon(Icons.delete_outlined),
    );
    await tester.ensureVisible(delete);
    await tester.pumpAndSettle();
    await tester.tap(delete);
    await _until(tester, () => line.evaluate().isEmpty);
    expect(line, findsNothing);
  });
}

String _typed(WidgetTester tester) =>
    tester.widget<TextField>(find.byType(TextField)).controller?.text ?? '';

/// Pumps until [done], at most five seconds: the core answers on its own
/// threads.
Future<void> _until(WidgetTester tester, bool Function() done) async {
  for (var waited = 0; waited < 50 && !done(); waited++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}
