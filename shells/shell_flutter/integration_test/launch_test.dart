import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:myapp/main.dart' as app;
import 'package:myapp/ui/root_screen.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  // Scenario: the app launches on a device: the Rust core opens its
  // database in the app's support folder, and the root screen shows.
  testWidgets('the app launches onto its root screen', (tester) async {
    await app.main();
    await tester.pumpAndSettle();

    expect(find.byType(RootScreen), findsOneWidget);
  });
}
