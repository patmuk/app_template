import 'dart:io';
import 'dart:ui';

import 'package:flat_buffers/flat_buffers.dart' as fb;
import 'package:flutter_test/flutter_test.dart';
import 'package:myapp/i18n_generated/l10n/app_localizations.dart';
import 'package:myapp/i18n_generated/phrase_text.dart';
import 'package:myapp/schema/app.dart';

/// The bytes Rust wrote, as the bridge's tests keep them
/// (`app_wiring/myapp_shell_bridge/tests/bytes.rs`).
List<int> _writtenByRust(String name) =>
    File('test/fixtures/$name').readAsBytesSync();

void main() {
  // Scenario: the core answered three bytes that were no event with its
  // error: Dart reads it as `Malformed`, with the reader's reason.
  test('the error Rust wrote reads as the error it is', () {
    final error = ErrorMessage(_writtenByRust('error_malformed.bin')).error;

    expect(
      error,
      isA<ProcessingError_Malformed>().having(
        (error) => error.reason,
        'reason',
        isNotEmpty,
      ),
    );
  });

  // Scenario: the phrase `start-failed` Rust wrote reads with its reason
  // and is worded in each of the app's languages.
  test('the phrase Rust wrote is worded in each language', () {
    final phrase = PhraseMessage(_writtenByRust('phrase_start_failed.bin'))
        .phrase;

    expect(
      phrase,
      isA<TextPhrase_StartFailed>().having(
        (phrase) => phrase.reason,
        'reason',
        'the disk is full',
      ),
    );
    expect(
      phrase.text(lookupAppLocalizations(const Locale('en'))),
      'The app could not open its data: the disk is full',
    );
    expect(
      phrase.text(lookupAppLocalizations(const Locale('de'))),
      'Die App konnte ihre Daten nicht öffnen: the disk is full',
    );
  });

  // Scenario: bytes naming a phrase this build does not know – a newer
  // build's – fail when read: no phrase reaches `text` without its words.
  test('a phrase this build does not know fails when read', () {
    final b = fb.Builder();
    b.startTable(0);
    final member = b.endTable();
    b.startTable(2);
    b.addUint8(0, 255);
    b.addOffset(1, member);
    b.finish(b.endTable());

    expect(() => PhraseMessage(b.buffer).phrase, throwsFormatException);
  });
}
