import 'dart:typed_data';

import 'pulled_view.dart';

/// What the client needs of the Rust core: the bridge's few calls, all in
/// bytes the schema's typed layer writes and reads. `NativeCoreBridge` is
/// the app's; a test fakes it.
abstract interface class CoreBridge {
  /// The kinds of the views each step made stale (`ViewKind`'s values).
  Stream<List<int>> get staleViews;

  /// Failures no domain code handled: a bug to fix with a failure path.
  Stream<String> get unhandledErrors;

  /// Reports the app's start, once: when the UI can take the start's work.
  void start();

  /// The app came back to the foreground.
  void resume();

  /// The app leaves the foreground: completes once everything pending
  /// is written.
  Future<void> background();

  /// Emits [event] (an `EventMessage`), received – numbered – before
  /// this returns if it is ordered; completes once its command's change
  /// was made. Throws
  /// `Refused` with the phrase to show, or `CoreFailure` or `NotMade`
  /// (`core_errors.dart`).
  Future<void> emit(Uint8List event);

  /// The view of [kind] (`ViewKind`'s value) with the bytes of its
  /// arguments: its bytes and their digest, or `null` when they have the
  /// digest [held]. Throws `CoreFailure` or `NotMade`.
  Future<ViewBytes?> pull(int kind, Uint8List args, Uint8List? held);

  /// The result's bytes of [query] (a `QueryMessage`). Throws `CoreFailure`
  /// or `NotMade`.
  Future<Uint8List> query(Uint8List query);
}
