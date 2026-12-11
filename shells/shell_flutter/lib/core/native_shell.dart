/// The C ABI of Amboss's native byte transport (`amboss_shell.h`, in the
/// Amboss repository's `runtime/shell_ffi`), which the app's Rust library
/// (`app_wiring/myapp_shell_bridge`) exports. Bound by symbol in the native
/// asset the build hook (`hook/build.dart`) builds under this library's
/// id; `NativeCoreBridge` is its one user. The header is the contract:
/// every call returns at once, and a call that does work answers through
/// its callback, exactly once, from one of the runtime's threads – so each
/// callback is a `NativeCallable.listener`. A shell function's call answers
/// as it returns, on the calling thread (`ambossShellCall`).
library;

import 'dart:ffi';

/// How a call ended, the header's numbers.
abstract final class ShellStatus {
  /// Done; the bytes, if the call hands any, are its answer.
  static const answered = 0;

  /// The runtime refused it: the bytes are an `ErrorMessage`.
  static const failed = 1;

  /// A pull whose view has the digest held: no bytes.
  static const unchanged = 2;

  /// An emitted event refused for a reason the user can answer: the bytes
  /// are the `PhraseMessage` to show.
  static const refused = 16;

  /// The call was not made: the bytes are the reason, UTF-8.
  static const notMade = 17;

  /// `amboss_shell_set_aside`'s own, why the state was not set aside – the
  /// bytes are the text, UTF-8: no state lies at the path, nor beside it
  /// (the next open starts empty all the same).
  static const noState = 32;

  /// Every name to set the state aside under is taken.
  static const noFreeName = 33;

  /// The file system refused a rename – the renames before it undone, but
  /// the files the text names.
  static const notRenamed = 34;
}

/// The app's runtime behind a handle.
final class AmbossShell extends Opaque {}

/// Bytes handed through an out-pointer: `len` bytes at `ptr`, the shell's
/// until it gives `token` back. None: all zero.
final class AmbossHandedBytes extends Struct {
  external Pointer<Uint8> ptr;

  @Size()
  external int len;

  external Pointer<Void> token;
}

/// The open's answer: the handle and the bytes of an `OpenAnswer`
/// (answered), no handle and a failed open's `OpenAnswer` (failed), or no
/// handle and why the open was not made (not made, the reason's bytes).
typedef AmbossShellOpened = Void Function(
  Pointer<Void> context,
  Int32 status,
  Pointer<AmbossShell> shell,
  Pointer<Uint8> bytes,
  Size len,
  Pointer<Void> token,
);

typedef AmbossShellDone = Void Function(
  Pointer<Void> context,
  Int32 status,
  Pointer<Uint8> bytes,
  Size len,
  Pointer<Void> token,
);

typedef AmbossShellPulled = Void Function(
  Pointer<Void> context,
  Int32 status,
  Pointer<Uint8> bytes,
  Size len,
  Pointer<Void> token,
  Uint64 digestHigh,
  Uint64 digestLow,
);

typedef AmbossShellStale = Void Function(Pointer<Void> context, Uint16 kind);

typedef AmbossShellUnhandled = Void Function(
  Pointer<Void> context,
  Pointer<Uint8> message,
  Size len,
  Pointer<Void> token,
);

typedef AmbossShellRelease = Void Function(Pointer<Void> context);

/// Gives back bytes the transport handed, by their token; a null token
/// frees nothing. Its address is the finalizer of the views over them.
@Native<Void Function(Pointer<Void>)>(symbol: 'amboss_shell_bytes_free')
external void ambossShellBytesFree(Pointer<Void> token);

@Native<
  Void Function(
    Pointer<Uint8>,
    Size,
    Pointer<Uint8>,
    Size,
    Pointer<Void>,
    Pointer<NativeFunction<AmbossShellOpened>>,
  )
>(symbol: 'amboss_shell_open')
external void ambossShellOpen(
  Pointer<Uint8> message,
  int messageLen,
  Pointer<Uint8> views,
  int viewsLen,
  Pointer<Void> context,
  Pointer<NativeFunction<AmbossShellOpened>> opened,
);

@Native<Void Function(Pointer<AmbossShell>)>(symbol: 'amboss_shell_free')
external void ambossShellFree(Pointer<AmbossShell> shell);

@Native<
  Int32 Function(
    Pointer<AmbossShell>,
    Pointer<Void>,
    Pointer<NativeFunction<AmbossShellStale>>,
    Pointer<NativeFunction<AmbossShellUnhandled>>,
    Pointer<NativeFunction<AmbossShellRelease>>,
    Pointer<AmbossHandedBytes>,
  )
>(symbol: 'amboss_shell_listen')
external int ambossShellListen(
  Pointer<AmbossShell> shell,
  Pointer<Void> context,
  Pointer<NativeFunction<AmbossShellStale>> stale,
  Pointer<NativeFunction<AmbossShellUnhandled>> unhandled,
  Pointer<NativeFunction<AmbossShellRelease>> release,
  Pointer<AmbossHandedBytes> outError,
);

@Native<Int32 Function(Pointer<AmbossShell>, Pointer<AmbossHandedBytes>)>(
  symbol: 'amboss_shell_start',
)
external int ambossShellStart(
  Pointer<AmbossShell> shell,
  Pointer<AmbossHandedBytes> outError,
);

@Native<Int32 Function(Pointer<AmbossShell>, Pointer<AmbossHandedBytes>)>(
  symbol: 'amboss_shell_resume',
)
external int ambossShellResume(
  Pointer<AmbossShell> shell,
  Pointer<AmbossHandedBytes> outError,
);

@Native<
  Void Function(
    Pointer<AmbossShell>,
    Pointer<Void>,
    Pointer<NativeFunction<AmbossShellDone>>,
  )
>(symbol: 'amboss_shell_background')
external void ambossShellBackground(
  Pointer<AmbossShell> shell,
  Pointer<Void> context,
  Pointer<NativeFunction<AmbossShellDone>> done,
);

@Native<
  Void Function(
    Pointer<AmbossShell>,
    Pointer<Uint8>,
    Size,
    Pointer<Void>,
    Pointer<NativeFunction<AmbossShellDone>>,
  )
>(symbol: 'amboss_shell_emit')
external void ambossShellEmit(
  Pointer<AmbossShell> shell,
  Pointer<Uint8> event,
  int eventLen,
  Pointer<Void> context,
  Pointer<NativeFunction<AmbossShellDone>> answered,
);

@Native<
  Void Function(
    Pointer<AmbossShell>,
    Uint16,
    Pointer<Uint8>,
    Size,
    Bool,
    Uint64,
    Uint64,
    Pointer<Void>,
    Pointer<NativeFunction<AmbossShellPulled>>,
  )
>(symbol: 'amboss_shell_pull')
external void ambossShellPull(
  Pointer<AmbossShell> shell,
  int kind,
  Pointer<Uint8> args,
  int argsLen,
  bool hasHeld,
  int heldHigh,
  int heldLow,
  Pointer<Void> context,
  Pointer<NativeFunction<AmbossShellPulled>> pulled,
);

@Native<
  Void Function(
    Pointer<AmbossShell>,
    Pointer<Uint8>,
    Size,
    Pointer<Void>,
    Pointer<NativeFunction<AmbossShellDone>>,
  )
>(symbol: 'amboss_shell_query')
external void ambossShellQuery(
  Pointer<AmbossShell> shell,
  Pointer<Uint8> query,
  int queryLen,
  Pointer<Void> context,
  Pointer<NativeFunction<AmbossShellDone>> answered,
);

/// A shell function's call: its answer's bytes written to [out] – copied
/// into [buffer] where they fit its [capacity] (a null token), else handed
/// with a token to give back. A leaf call: it calls no Dart and returns at
/// once.
@Native<
  Int32 Function(
    Uint16,
    Pointer<Uint8>,
    Size,
    Pointer<Uint8>,
    Size,
    Pointer<AmbossHandedBytes>,
  )
>(symbol: 'amboss_shell_call', isLeaf: true)
external int ambossShellCall(
  int kind,
  Pointer<Uint8> args,
  int argsLen,
  Pointer<Uint8> buffer,
  int capacity,
  Pointer<AmbossHandedBytes> out,
);

/// Sets the app's state at a path aside at a time (milliseconds since
/// 1970-01-01 UTC): the database and the files beside it renamed, nothing
/// deleted. Its answer's bytes are written to [out], handed with a token:
/// the set-aside database's path, why the state was not set aside, or why
/// the call was not made. Needs no handle; it calls no Dart.
@Native<
  Int32 Function(Pointer<Uint8>, Size, Int64, Pointer<AmbossHandedBytes>)
>(symbol: 'amboss_shell_set_aside')
external int ambossShellSetAside(
  Pointer<Uint8> dbPath,
  int dbPathLen,
  int atMs,
  Pointer<AmbossHandedBytes> out,
);
