import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:myapp/core/core_errors.dart';
import 'package:myapp/core/start_failure.dart';
import 'package:myapp/i18n_generated/l10n/app_localizations.dart';
import 'package:myapp/main.dart' show CoreNotStarted, CoreStart, MyApp;
import 'package:myapp/schema/app.dart';

final _english = lookupAppLocalizations(const Locale('en'));

/// A start that failed as unreadable, opening again possibly working: the
/// screen offers "Try again" and "Start fresh".
CoreStart _unreadable() => CoreNotStarted(
  StartFailure(
    reason: OpenFailure.unreadable,
    mayOpenAgain: true,
    message: "the core's text",
  ),
);

/// Taps "Start fresh" and confirms it.
Future<void> _startFresh(WidgetTester tester) async {
  await tester.tap(find.text(_english.startFresh));
  await tester.pumpAndSettle();
  await tester.tap(
    find.descendant(
      of: find.byType(AlertDialog),
      matching: find.text(_english.startFresh),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  // Scenario: "Start fresh" is confirmed and the state is being set aside:
  // taps on "Try again" meanwhile open nothing; once the state lies aside,
  // the app opens once.
  testWidgets('a tap while the state is set aside does nothing', (
    tester,
  ) async {
    final settingAside = Completer<void>();
    var opens = 0;
    await tester.pumpWidget(
      MyApp(
        start: _unreadable(),
        open: () async {
          opens += 1;
          return _unreadable();
        },
        setAside: () => settingAside.future,
      ),
    );
    await tester.pumpAndSettle();

    await _startFresh(tester);
    await tester.tap(find.text(_english.tryAgain));
    await tester.tap(find.text(_english.tryAgain));
    await tester.pump();
    expect(opens, 0);

    settingAside.complete();
    await tester.pumpAndSettle();
    expect(opens, 1);
  });

  // Scenario: the state is not set aside because a rename was refused: the
  // screen shows why and no longer offers "Start fresh" – the files the
  // text names may lie under their new names –, "Try again" stays.
  testWidgets('a refused rename takes "Start fresh" away', (tester) async {
    await tester.pumpWidget(
      MyApp(
        start: _unreadable(),
        open: () async => _unreadable(),
        setAside: () async => throw const NotSetAside(
          NotSetAsideKind.notRenamed,
          'myapp.db-wal lies as myapp.db-wal.set-aside',
        ),
      ),
    );
    await tester.pumpAndSettle();

    await _startFresh(tester);
    await tester.pumpAndSettle();

    expect(
      find.text(
        _english.notSetAside('myapp.db-wal lies as myapp.db-wal.set-aside'),
      ),
      findsOneWidget,
    );
    expect(find.text(_english.startFresh), findsNothing);
    expect(find.text(_english.tryAgain), findsOneWidget);
  });
}
