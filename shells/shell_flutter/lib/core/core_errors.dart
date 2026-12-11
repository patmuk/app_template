import '../schema/app.dart';

/// An event the core refused for a reason the user can answer: the phrase
/// to show where they acted (`phrase.text(l)`, `phrase_text.dart`).
final class Refused implements Exception {
  const Refused(this.phrase);

  final TextPhrase phrase;

  @override
  String toString() => 'Refused: ${phrase.runtimeType}';
}

/// Anything else the core answered an event, a pull or a query with: a
/// bug, or the outside failing (the store).
final class CoreFailure implements Exception {
  const CoreFailure(this.error, this.message);

  final ProcessingError error;

  /// The core's text of [error], which a log shows.
  final String message;

  @override
  String toString() => 'CoreFailure: $message';
}

/// A call the transport did not make – a panic in the core, an input
/// missing: a bug, with its reason.
final class NotMade implements Exception {
  const NotMade(this.reason);

  final String reason;

  @override
  String toString() => 'NotMade: $reason';
}

/// Why the core did not open – its store not opened or its state not
/// loaded: the app words [reason] inside its `start-failed` text, shown
/// with the app's [constants] of a failed open's answer.
final class NotStarted implements Exception {
  const NotStarted(
    this.reason, {
    this.constants,
    this.failure,
    this.mayOpenAgain = false,
  });

  /// The core's text of the error, or why the open was not made.
  final String reason;

  /// The app's constants a failed open answered with; none when the open
  /// was not made at all.
  final AppConstants? constants;

  /// Why, as Amboss read it off what failed; none for an open not made, or
  /// one whose answer was not a failed open's.
  final OpenFailure? failure;

  /// Whether opening again may work, as the failed open's answer says it.
  final bool mayOpenAgain;

  @override
  String toString() => 'NotStarted: $reason';
}

/// Why the app's state was not set aside (`NativeCoreBridge.setAside`):
/// its [kind], which the start-failed screen tells by, and the text to show
/// and to copy for a report.
final class NotSetAside implements Exception {
  const NotSetAside(this.kind, this.reason);

  final NotSetAsideKind kind;

  final String reason;

  @override
  String toString() => 'NotSetAside(${kind.name}): $reason';
}

/// The kinds, each a status of `amboss_shell_set_aside`.
enum NotSetAsideKind {
  /// No state lies at the path, nor beside it: nothing to set aside – the
  /// next open there starts empty all the same.
  noState,

  /// Every name to set the state aside under is taken.
  noFreeName,

  /// The file system refused a rename: the renames before it undone – but
  /// the files the text names, which may lie under their new names.
  notRenamed,

  /// The call was not made: a path that is no text, a time out of range.
  notMade,
}
