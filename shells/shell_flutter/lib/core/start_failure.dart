import 'dart:developer' as developer;

import '../i18n_generated/l10n/app_localizations.dart';
import '../schema/app.dart';
import 'core_errors.dart';
import 'native_core_bridge.dart';

/// Why the core did not start, as the open's answer says it – why and
/// whether opening again may work are the answer's, never the shell's
/// guess –, or as the platform said it when the open was not made; and
/// what the screen tells and offers for it, the core's start-failed rule
/// ([help]).
final class StartFailure {
  /// The failure, its help asked of the core's rule through [fns] – its
  /// shell function, which needs no open core.
  StartFailure({
    required this.reason,
    required this.mayOpenAgain,
    required this.message,
    this.constants,
    ShellFns fns = const ShellFns(NativeCoreBridge.call),
  }) : help = _help(fns, reason, mayOpenAgain);

  /// An open not made at all, and why.
  StartFailure.notMade(
    String message, {
    ShellFns fns = const ShellFns(NativeCoreBridge.call),
  }) : this(reason: null, mayOpenAgain: false, message: message, fns: fns);

  /// The failure the open threw.
  StartFailure.of(
    NotStarted error, {
    ShellFns fns = const ShellFns(NativeCoreBridge.call),
  }) : this(
         reason: error.failure,
         mayOpenAgain: error.mayOpenAgain,
         message: error.reason,
         constants: error.constants,
         fns: fns,
       );

  /// Why, as Amboss read it off what failed; none for an open not made at
  /// all (a bug: the core was not reached).
  final OpenFailure? reason;

  /// Whether opening again may work, as the answer says it.
  final bool mayOpenAgain;

  /// The core's text of the error, or why the open was not made: shown and
  /// copied for a report.
  final String message;

  /// The app's constants of a failed open's answer; none for an open not
  /// made.
  final AppConstants? constants;

  /// What the screen tells and offers, the core's rule; none where it could
  /// not be asked – the app's library not loaded, the call failed
  /// (logged) –: the screen then tells the error's line alone.
  final StartHelp? help;

  /// The line under the instruction – the only line where the rule could
  /// not be asked –: the core's text of the error, in the catalog's
  /// `start-failed`.
  String errorLine(AppLocalizations l) => l.startFailed(message);

  @override
  String toString() => 'StartFailure($reason, $mayOpenAgain, $message)';
}

/// The core's start-failed rule for [reason]; none (logged) for whatever
/// the call throws – a library not loaded, the core's failure, an answer
/// the typed layer refuses.
StartHelp? _help(ShellFns fns, OpenFailure? reason, bool mayOpenAgain) {
  try {
    return fns.startHelp(reason: reason, mayOpenAgain: mayOpenAgain);
  } catch (error, stack) {
    developer.log(
      'the start-failed rule could not be asked',
      name: 'app',
      error: error,
      stackTrace: stack,
    );
    return null;
  }
}

/// The phrase each instruction is worded with: the catalog's
/// `start-failed-<instruction>`.
extension StartInstructionText on StartInstruction {
  String text(AppLocalizations l) => switch (this) {
    StartInstruction.storageFull => l.startFailedStorageFull,
    StartInstruction.noAccess => l.startFailedNoAccess,
    StartInstruction.unreadable => l.startFailedUnreadable,
    StartInstruction.newerVersion => l.startFailedNewerVersion,
    StartInstruction.bug => l.startFailedBug,
    StartInstruction.other => l.startFailedOther,
  };
}

/// Why "Start fresh" did not set the state aside, as the screen shows it.
final class NotSetAsideShown {
  const NotSetAsideShown(this.reason, {required this.mayStartFresh});

  /// Why, and – for a rename refused – the files that may lie under their
  /// new names.
  final String reason;

  /// Whether "Start fresh" stays offered: not after a rename was refused,
  /// which may have left files renamed.
  final bool mayStartFresh;
}
