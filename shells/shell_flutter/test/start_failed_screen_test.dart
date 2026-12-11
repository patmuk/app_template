import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:myapp/core/core_errors.dart';
import 'package:myapp/core/start_failure.dart';
import 'package:myapp/i18n_generated/l10n/app_localizations.dart';
import 'package:myapp/schema/app.dart';
import 'package:myapp/ui/start_failed_screen.dart';

final _english = lookupAppLocalizations(const Locale('en'));

StartFailure _failed(OpenFailure reason, {required bool mayOpenAgain}) =>
    StartFailure(
      reason: reason,
      mayOpenAgain: mayOpenAgain,
      message: "the core's text",
    );

/// The screen of [failure] in English, its taps counted.
Future<({List<String> taps})> _shown(
  WidgetTester tester,
  StartFailure failure, {
  NotSetAsideShown? notSetAside,
}) async {
  final taps = <String>[];
  await tester.pumpWidget(
    MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: StartFailedScreen(
        failure: failure,
        notSetAside: notSetAside,
        onTryAgain: () => taps.add('try again'),
        onStartFresh: () => taps.add('start fresh'),
      ),
    ),
  );
  return (taps: taps);
}

void main() {
  // Scenario: the open fails for a reason, with whether opening again may
  // work as the answer says it: the screen tells what the core's rule says
  // – its instruction worded, its actions – and the core's text as the
  // line under it, copied always; an open not made is a bug to report.
  testWidgets('the screen tells what the core\'s rule says', (tester) async {
    final cases = [
      (
        _failed(OpenFailure.storageFull, mayOpenAgain: true),
        StartInstruction.storageFull,
        [StartAction.tryAgain],
      ),
      (
        _failed(OpenFailure.unreadable, mayOpenAgain: false),
        StartInstruction.unreadable,
        [StartAction.startFresh],
      ),
      (
        _failed(OpenFailure.newerVersion, mayOpenAgain: false),
        StartInstruction.newerVersion,
        <StartAction>[],
      ),
      (
        StartFailure.notMade('no library'),
        StartInstruction.bug,
        <StartAction>[],
      ),
    ];
    for (final (failure, instruction, actions) in cases) {
      expect(failure.help?.instruction, instruction, reason: '$failure');
      expect(failure.help?.actions, actions, reason: '$failure');

      await _shown(tester, failure);
      expect(find.text(instruction.text(_english)), findsOneWidget);
      expect(find.text(_english.startFailed(failure.message)), findsOneWidget);
      expect(
        find.text(_english.tryAgain),
        actions.contains(StartAction.tryAgain) ? findsOneWidget : findsNothing,
      );
      expect(
        find.text(_english.startFresh),
        actions.contains(StartAction.startFresh)
            ? findsOneWidget
            : findsNothing,
      );
      expect(find.text(_english.copyError), findsOneWidget);
    }
  });

  // Scenario: the rule cannot be asked – the core's library refuses the
  // call –: the screen tells the error's line alone and offers copying it,
  // nothing to try.
  testWidgets('a rule not asked leaves the error line alone', (tester) async {
    final failure = StartFailure(
      reason: OpenFailure.unreadable,
      mayOpenAgain: true,
      message: "the core's text",
      fns: ShellFns((kind, args) => throw const NotMade('no library')),
    );

    await _shown(tester, failure);

    expect(failure.help, isNull);
    expect(find.text(_english.startFailed("the core's text")), findsOneWidget);
    expect(find.text(_english.startFailedUnreadable), findsNothing);
    expect(find.text(_english.tryAgain), findsNothing);
    expect(find.text(_english.startFresh), findsNothing);
    expect(find.text(_english.copyError), findsOneWidget);
  });

  // Scenario: every instruction has a phrase of its own.
  test('each instruction has a phrase of its own', () {
    final phrases = {
      for (final instruction in StartInstruction.values)
        instruction.text(_english),
    };
    expect(phrases, hasLength(StartInstruction.values.length));
  });

  // Scenario: the core's text is far longer than the screen: the screen
  // scrolls, nothing overflows, and copying it stays reachable.
  testWidgets('a long error text scrolls', (tester) async {
    final failure = StartFailure(
      reason: OpenFailure.other,
      mayOpenAgain: true,
      message: List.filled(400, 'the core could not open its state').join(' '),
    );

    await _shown(tester, failure);
    await tester.scrollUntilVisible(
      find.text(_english.copyError),
      200,
      scrollable: find
          .descendant(
            of: find.byType(SingleChildScrollView),
            matching: find.byType(Scrollable),
          )
          .first,
    );

    expect(tester.takeException(), isNull);
    expect(find.text(_english.copyError).hitTestable(), findsOneWidget);
  });

  // Scenario: "Start fresh" was refused because a rename was refused: the
  // screen shows why – the files the text names –, no longer offers
  // "Start fresh", and copies the core's text with why.
  testWidgets('after a refused rename starting fresh is not offered', (
    tester,
  ) async {
    await _shown(
      tester,
      _failed(OpenFailure.unreadable, mayOpenAgain: true),
      notSetAside: const NotSetAsideShown(
        'myapp.db-wal lies as myapp.db-wal.set-aside',
        mayStartFresh: false,
      ),
    );

    expect(
      find.text(
        _english.notSetAside('myapp.db-wal lies as myapp.db-wal.set-aside'),
      ),
      findsOneWidget,
    );
    expect(find.text(_english.startFresh), findsNothing);
    expect(find.text(_english.tryAgain), findsOneWidget);
  });

  // Scenario: "Start fresh" asks first, saying the data is kept aside, not
  // lost: cancelled, nothing is set aside; confirmed, it is.
  testWidgets('starting fresh is confirmed first', (tester) async {
    final (:taps) = await _shown(
      tester,
      _failed(OpenFailure.unreadable, mayOpenAgain: false),
    );

    await tester.tap(find.text(_english.startFresh));
    await tester.pumpAndSettle();
    expect(find.text(_english.startFreshConfirm), findsOneWidget);
    await tester.tap(find.text(_english.cancel));
    await tester.pumpAndSettle();
    expect(taps, isEmpty);

    await tester.tap(find.text(_english.startFresh));
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.text(_english.startFresh),
      ),
    );
    await tester.pumpAndSettle();
    expect(taps, ['start fresh']);
    expect(find.byType(AlertDialog), findsNothing);
  });

  // Scenario: "Try again" opens again; a state not set aside says why.
  testWidgets('trying again is asked, a refusal to set aside shown', (
    tester,
  ) async {
    final (:taps) = await _shown(
      tester,
      _failed(OpenFailure.noAccess, mayOpenAgain: true),
      notSetAside: const NotSetAsideShown(
        'every name is taken',
        mayStartFresh: true,
      ),
    );

    expect(
      find.text(_english.notSetAside('every name is taken')),
      findsOneWidget,
    );
    await tester.tap(find.text(_english.tryAgain));
    expect(taps, ['try again']);
  });
}
