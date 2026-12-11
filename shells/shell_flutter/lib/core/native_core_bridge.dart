import 'dart:async';
import 'dart:convert';
import 'dart:ffi';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;

import '../schema/app.dart';
import 'core_bridge.dart';
import 'core_errors.dart';
import 'native_shell.dart';
import 'pulled_view.dart';

/// The Rust core through Amboss's native byte transport, by `dart:ffi`
/// (`native_shell.dart`): the bridge's calls as the client takes them,
/// their errors read by the schema's typed layer. Nothing blocks the UI
/// isolate: a call returns at once and its answer comes to a
/// `NativeCallable.listener`, which runs on this isolate's event loop.
/// The bytes a pull or a query hands are read where Rust wrote them, and
/// given back once the view over them is unreachable. A shell function's
/// call ([call]) is the one synchronous call that does work: a pure
/// function of the core, answered as it returns.
///
/// Why the calls are sound, by the header's contract: every input is read
/// or copied before its call returns (so it is freed right after); each
/// callback runs exactly once, with values and owned bytes only (so its
/// callable closes in it, and nothing it reads lives in a call's frame);
/// the handle is the runtime's `Arc`, which this bridge holds for the
/// process. It is never freed: the transport's free does not write what is
/// pending – [background] does, as the app leaves the foreground –, and the
/// process ends without one. Only a handle whose listener was refused is
/// given back, before anything ran on it.
final class NativeCoreBridge implements CoreBridge {
  NativeCoreBridge._(this._shell, this._stale, this._unhandled);

  /// Opens the core with [message] – its `OpenMessage`, which the typed
  /// layer's `ShellOpen.message` writes: the database's path (created when
  /// missing) – off the UI isolate, naming in [views] the views to show
  /// first (an `OpenViews`, `ShellOpen.views`; none for no views), and
  /// listens to it before the start or a command steps it. Answers with the
  /// bridge, the app's constants and the views named, each one's bytes and
  /// digest – where its `PulledView` starts. Throws [NotStarted] with the
  /// reason it could not – a message the core cannot read, a view it
  /// cannot pull among them – and the failed open's constants.
  static Future<NativeOpened> open(Uint8List message, {Uint8List? views}) {
    final opened = Completer<NativeOpened>();
    late final NativeCallable<AmbossShellOpened> answer;
    answer = NativeCallable<AmbossShellOpened>.listener((
      Pointer<Void> _,
      int status,
      Pointer<AmbossShell> shell,
      Pointer<Uint8> bytes,
      int len,
      Pointer<Void> token,
    ) {
      answer.close();
      if (status != ShellStatus.answered && status != ShellStatus.failed) {
        opened.completeError(NotStarted(_text(bytes, len, token)));
        return;
      }
      try {
        final (:constants, :outcome) = _answerOf(_handed(bytes, len, token));
        switch ((status, outcome)) {
          case (ShellStatus.answered, OpenOutcome_Opened(:final views)):
            opened.complete((
              bridge: _listening(shell),
              constants: constants,
              views: views,
            ));
          case (
            _,
            OpenOutcome_Failed(
              :final message,
              :final reason,
              :final mayOpenAgain,
            ),
          ):
            throw NotStarted(
              message,
              constants: constants,
              failure: reason,
              mayOpenAgain: mayOpenAgain,
            );
          case _:
            throw NotStarted(
              'an open answered $status with ${outcome.runtimeType}',
              constants: constants,
            );
        }
      } catch (error, stack) {
        // No call holds the handle yet: given back once, here (none for
        // a failed open).
        ambossShellFree(shell);
        opened.completeError(error, stack);
      }
    });
    _called(
      answer.close,
      () => _withBytes(
        message,
        (at, len) => _withBytes(
          views ?? Uint8List(0),
          (viewsAt, viewsLen) => ambossShellOpen(
            at,
            len,
            viewsAt,
            viewsLen,
            nullptr,
            answer.nativeFunction,
          ),
        ),
      ),
    );
    return opened.future;
  }

  /// Calls the shell function of [kind] (`ShellFnKind`'s value; the app's
  /// `#[amboss::shell_fn]`s) with the bytes of its arguments and returns
  /// the bytes of its result, copied – on this isolate's thread, as the
  /// call returns: a pure function of the core, which needs no open core
  /// and may be called once per frame. What the typed layer's `ShellFns`
  /// is made over: `ShellFns(NativeCoreBridge.call)`. Throws `CoreFailure`
  /// – an argument refused, the function's own error – or `NotMade`.
  static Uint8List call(int kind, Uint8List args) =>
      _call(kind, args, _callBuffer, _callCapacity);

  /// [call] without a buffer of the shell's: every answer is handed,
  /// copied out and given back – the way an answer longer than the buffer
  /// takes.
  @visibleForTesting
  static Uint8List callHanded(int kind, Uint8List args) =>
      _call(kind, args, nullptr, 0);

  static Uint8List _call(
    int kind,
    Uint8List args,
    Pointer<Uint8> buffer,
    int capacity,
  ) {
    final out = calloc<AmbossHandedBytes>();
    try {
      final status = _withBytes(
        args,
        (at, len) => ambossShellCall(kind, at, len, buffer, capacity, out),
      );
      final bytes = _copied(out.ref);
      return status == ShellStatus.answered
          ? bytes
          : throw _failure(status, bytes);
    } finally {
      calloc.free(out);
    }
  }

  /// Sets the app's state at [dbPath] – the open message's path – aside at
  /// [at] (now when none): the database and the files beside it renamed to
  /// `<name>.set-aside-<YYYYMMDDThhmmssZ>`, nothing deleted, so the next
  /// open there starts empty and the old state stays whole. Called after an
  /// open that failed, before the next open; needs no open core. Returns the
  /// set-aside database's path; throws [NotSetAside] with its kind.
  static String setAside(String dbPath, {DateTime? at}) {
    final out = calloc<AmbossHandedBytes>();
    try {
      final atMs = (at ?? DateTime.now()).millisecondsSinceEpoch;
      final status = _withBytes(
        utf8.encode(dbPath),
        (path, len) => ambossShellSetAside(path, len, atMs, out),
      );
      final text = _textOf(out.ref);
      return switch (status) {
        ShellStatus.answered => text,
        ShellStatus.noState => throw NotSetAside(NotSetAsideKind.noState, text),
        ShellStatus.noFreeName => throw NotSetAside(
          NotSetAsideKind.noFreeName,
          text,
        ),
        ShellStatus.notRenamed => throw NotSetAside(
          NotSetAsideKind.notRenamed,
          text,
        ),
        _ => throw NotSetAside(NotSetAsideKind.notMade, text),
      };
    } finally {
      calloc.free(out);
    }
  }

  final Pointer<AmbossShell> _shell;
  final StreamController<List<int>> _stale;
  final StreamController<String> _unhandled;

  @override
  Stream<List<int>> get staleViews => _stale.stream;

  @override
  Stream<String> get unhandledErrors => _unhandled.stream;

  @override
  void start() => _reported((error) => ambossShellStart(_shell, error));

  @override
  void resume() => _reported((error) => ambossShellResume(_shell, error));

  @override
  Future<void> background() =>
      _done((done) => ambossShellBackground(_shell, nullptr, done), _ended);

  /// The event is received – numbered – as [emit] is called, not when
  /// its answer is awaited.
  @override
  Future<void> emit(Uint8List event) => _done(
    (answered) => _withBytes(
      event,
      (at, len) => ambossShellEmit(_shell, at, len, nullptr, answered),
    ),
    _ended,
  );

  @override
  Future<ViewBytes?> pull(int kind, Uint8List args, Uint8List? held) {
    final answer = Completer<ViewBytes?>();
    late final NativeCallable<AmbossShellPulled> pulled;
    pulled = NativeCallable<AmbossShellPulled>.listener((
      Pointer<Void> _,
      int status,
      Pointer<Uint8> bytes,
      int len,
      Pointer<Void> token,
      int digestHigh,
      int digestLow,
    ) {
      pulled.close();
      final handed = _handed(bytes, len, token);
      _answer(
        answer,
        () => switch (status) {
          ShellStatus.answered => (
            bytes: handed,
            digest: _digest(digestHigh, digestLow),
          ),
          ShellStatus.unchanged => null,
          _ => throw _failure(status, handed),
        },
      );
    });
    final (:has, :high, :low) = _halves(held);
    _called(
      pulled.close,
      () => _withBytes(
        args,
        (at, len) => ambossShellPull(
          _shell,
          kind,
          at,
          len,
          has,
          high,
          low,
          nullptr,
          pulled.nativeFunction,
        ),
      ),
    );
    return answer.future;
  }

  @override
  Future<Uint8List> query(Uint8List query) => _done(
    (answered) => _withBytes(
      query,
      (at, len) => ambossShellQuery(_shell, at, len, nullptr, answered),
    ),
    (status, bytes) =>
        status == ShellStatus.answered ? bytes : throw _failure(status, bytes),
  );

  /// The bridge over [shell], its listener registered: a stale notice per
  /// kind, an unhandled error as text. The listener's callables live as
  /// long as the runtime, which tells their end (`release`); they keep no
  /// isolate alive.
  static NativeCoreBridge _listening(Pointer<AmbossShell> shell) {
    final stale = StreamController<List<int>>();
    final unhandled = StreamController<String>();
    late final NativeCallable<AmbossShellStale> onStale;
    late final NativeCallable<AmbossShellUnhandled> onUnhandled;
    late final NativeCallable<AmbossShellRelease> onRelease;
    onStale = NativeCallable<AmbossShellStale>.listener((
      Pointer<Void> _,
      int kind,
    ) {
      if (!stale.isClosed) stale.add([kind]);
    })..keepIsolateAlive = false;
    onUnhandled = NativeCallable<AmbossShellUnhandled>.listener((
      Pointer<Void> _,
      Pointer<Uint8> message,
      int len,
      Pointer<Void> token,
    ) {
      final text = _text(message, len, token);
      if (!unhandled.isClosed) unhandled.add(text);
    })..keepIsolateAlive = false;
    // Sound to close all three here: Rust calls `release` once, after its
    // last call of the other two – and before `listen` returns when it
    // refused. A notice still queued for them is of a runtime that ended.
    onRelease = NativeCallable<AmbossShellRelease>.listener((Pointer<Void> _) {
      onStale.close();
      onUnhandled.close();
      onRelease.close();
      stale.close();
      unhandled.close();
    })..keepIsolateAlive = false;
    final notListening = _notMade(
      (error) => ambossShellListen(
        shell,
        nullptr,
        onStale.nativeFunction,
        onUnhandled.nativeFunction,
        onRelease.nativeFunction,
        error,
      ),
    );
    if (notListening != null) throw NotStarted(notListening);
    return NativeCoreBridge._(shell, stale, unhandled);
  }
}

/// What an open answers with: the bridge, the app's constants and the
/// views named at the open, in the order named.
typedef NativeOpened = ({
  NativeCoreBridge bridge,
  AppConstants constants,
  List<OpenedView> views,
});

/// The open's answer read by the typed layer, each part read now; an
/// answer it cannot read is why the core did not start.
({AppConstants constants, OpenOutcome outcome}) _answerOf(Uint8List bytes) {
  try {
    final answer = OpenAnswer(bytes);
    return (constants: answer.constants, outcome: answer.outcome);
  } on FormatException catch (error) {
    throw NotStarted("the open's answer is unreadable: ${error.message}");
  }
}

/// How many bytes of a shell function's answer the call copies into
/// [_callBuffer]; a longer one is handed, and copied out here.
const _callCapacity = 256;

/// The buffer a shell function's answer is copied into: this isolate's, as
/// its calls are synchronous – one at a time –, for the process.
final Pointer<Uint8> _callBuffer = malloc<Uint8>(_callCapacity);

/// The transport's free, as the finalizer of the views over its bytes: it
/// takes the token, one pointer, as a native finalizer does.
final Pointer<NativeFinalizerFunction> _bytesFree =
    Native.addressOf<NativeFinalizerFunction>(ambossShellBytesFree);

/// A synchronous call that writes why it was not made through its
/// out-pointer: `null` when it was made, else the reason.
String? _notMade(int Function(Pointer<AmbossHandedBytes> error) call) {
  // Zeroed: "no bytes" until the call writes a reason.
  final error = calloc<AmbossHandedBytes>();
  try {
    return call(error) == ShellStatus.answered ? null : _textOf(error.ref);
  } finally {
    calloc.free(error);
  }
}

/// A lifecycle call: anything but answered is a bug in the core.
void _reported(int Function(Pointer<AmbossHandedBytes> error) call) {
  final reason = _notMade(call);
  if (reason != null) throw NotMade(reason);
}

/// [call], whose answer comes to a callable: a call that throws before it
/// reached the transport closes the callable ([close]) it will not answer.
void _called(void Function() close, void Function() call) {
  try {
    call();
  } catch (_) {
    close();
    rethrow;
  }
}

/// Makes a call that answers through an [AmbossShellDone] once: [read]
/// turns its status and bytes into the call's value, or throws its
/// failure.
Future<T> _done<T>(
  void Function(Pointer<NativeFunction<AmbossShellDone>> done) call,
  T Function(int status, Uint8List bytes) read,
) {
  final answer = Completer<T>();
  late final NativeCallable<AmbossShellDone> done;
  done = NativeCallable<AmbossShellDone>.listener((
    Pointer<Void> _,
    int status,
    Pointer<Uint8> bytes,
    int len,
    Pointer<Void> token,
  ) {
    done.close();
    final handed = _handed(bytes, len, token);
    _answer(answer, () => read(status, handed));
  });
  _called(done.close, () => call(done.nativeFunction));
  return answer.future;
}

/// Completes [answer] with [value]'s result, or with what it threw.
void _answer<T>(Completer<T> answer, T Function() value) {
  try {
    answer.complete(value());
  } catch (error, stack) {
    answer.completeError(error, stack);
  }
}

/// A call that hands no value: done, or its failure thrown.
void _ended(int status, Uint8List bytes) {
  if (status != ShellStatus.answered) throw _failure(status, bytes);
}

/// What a call that did not end answered stands for, read by the typed
/// layer.
Exception _failure(int status, Uint8List bytes) => switch (status) {
  ShellStatus.refused => Refused(PhraseMessage(bytes).phrase),
  ShellStatus.failed => _failed(ErrorMessage(bytes)),
  _ => NotMade(utf8.decode(bytes, allowMalformed: true)),
};

/// The failure an `ErrorMessage` stands for: the error and the core's text
/// of it.
CoreFailure _failed(ErrorMessage message) =>
    CoreFailure(message.error, message.message);

/// Bytes the transport handed, viewed where Rust wrote them: no copy.
/// Sound: the token is the box that holds the runtime's buffer, so the
/// bytes stay where they are until it is given back – once, by the view's
/// finalizer, when the view and every view the typed layer made of its
/// buffer are unreachable. Nothing else gives this token back.
Uint8List _handed(Pointer<Uint8> bytes, int len, Pointer<Void> token) {
  if (len == 0) {
    ambossShellBytesFree(token);
    return Uint8List(0);
  }
  return bytes.asTypedList(len, finalizer: _bytesFree, token: token);
}

/// Text the transport handed (a reason, a message), copied, and its token
/// given back at once: nothing reads the bytes after the copy.
String _text(Pointer<Uint8> bytes, int len, Pointer<Void> token) {
  final text = len == 0
      ? ''
      : utf8.decode(bytes.asTypedList(len), allowMalformed: true);
  ambossShellBytesFree(token);
  return text;
}

String _textOf(AmbossHandedBytes handed) =>
    _text(handed.ptr, handed.len, handed.token);

/// Bytes the transport handed – into the call's buffer, or with a token –
/// copied onto the Dart heap, and the token given back at once (a null one
/// frees nothing): the buffer is the next call's.
Uint8List _copied(AmbossHandedBytes handed) {
  final bytes = handed.len == 0
      ? Uint8List(0)
      : Uint8List.fromList(handed.ptr.asTypedList(handed.len));
  ambossShellBytesFree(handed.token);
  return bytes;
}

/// [bytes] in native memory for the length of [call]. Sound to free them
/// after it: the transport reads or copies every input before the call
/// returns. None for no bytes: a length of 0 reads no pointer.
T _withBytes<T>(List<int> bytes, T Function(Pointer<Uint8> at, int len) call) {
  if (bytes.isEmpty) return call(nullptr, 0);
  final at = malloc<Uint8>(bytes.length);
  try {
    at.asTypedList(bytes.length).setAll(0, bytes);
    return call(at, bytes.length);
  } finally {
    malloc.free(at);
  }
}

/// A view's digest as the pull hands it, its two halves each big-endian;
/// the signed 64-bit accessors keep the bits of a half above 2⁶³ as FFI's
/// `Uint64` hands them.
Uint8List _digest(int high, int low) =>
    (ByteData(16)
          ..setInt64(0, high)
          ..setInt64(8, low))
        .buffer
        .asUint8List();

/// The digest held, as a pull sends it; a viewer that holds none yet, or
/// no digest of 16 bytes, is handed the view.
({bool has, int high, int low}) _halves(Uint8List? held) {
  if (held == null || held.length != 16) return (has: false, high: 0, low: 0);
  final digest = ByteData.sublistView(held);
  return (has: true, high: digest.getInt64(0), low: digest.getInt64(8));
}
