import 'package:flutter_test/flutter_test.dart';
import 'package:kumaanime/core/auth/services/username_policy.dart';

void main() {
  group('DisplayNamePolicy.sanitize', () {
    test('strips zero-width and bidi override characters', () {
      expect(DisplayNamePolicy.sanitize('Ray​han'), 'Rayhan');
      expect(DisplayNamePolicy.sanitize('Ray\u202Ehan'), 'Rayhan');
      expect(DisplayNamePolicy.sanitize('Ray﻿han'), 'Rayhan');
    });

    test('strips control characters that break downstream rendering', () {
      expect(DisplayNamePolicy.sanitize('Ray\u0000han'), 'Rayhan');
      expect(DisplayNamePolicy.sanitize('Ray\u001Bhan'), 'Rayhan');
    });

    test('collapses runs of whitespace instead of preserving layout tricks', () {
      expect(DisplayNamePolicy.sanitize('Ray        han'), 'Ray han');
      expect(DisplayNamePolicy.sanitize('  Rayhan  '), 'Rayhan');
      expect(DisplayNamePolicy.sanitize('Ray\nhan'), 'Ray han');
    });

    test('keeps ordinary non-Latin scripts intact', () {
      expect(DisplayNamePolicy.sanitize('ハンター'), 'ハンター');
      expect(DisplayNamePolicy.sanitize('Ραϊχάν'), 'Ραϊχάν');
    });
  });

  group('DisplayNamePolicy.validate', () {
    test('accepts an ordinary name', () {
      expect(DisplayNamePolicy.validate('Rayhan').ok, isTrue);
      expect(DisplayNamePolicy.validate('HunterX80').ok, isTrue);
    });

    test('accepts non-Latin scripts', () {
      expect(DisplayNamePolicy.validate('ハンター').ok, isTrue);
      expect(DisplayNamePolicy.validate('Азазель').ok, isTrue);
    });

    test('rejects a name that is only invisible characters', () {
      final check = DisplayNamePolicy.validate('​​​');
      expect(check.ok, isFalse);
      expect(check.issue, DisplayNameIssue.empty);
    });

    test('rejects a whitespace-only name', () {
      expect(DisplayNamePolicy.validate('     ').issue, DisplayNameIssue.empty);
    });

    test('rejects a name past the length ceiling', () {
      final check = DisplayNamePolicy.validate('a' * 25);
      expect(check.ok, isFalse);
      expect(check.issue, DisplayNameIssue.tooLong);
    });

    test('measures length in characters, not UTF-16 code units', () {
      // Emoji are surrogate pairs: counting .length would reject this wrongly.
      expect(DisplayNamePolicy.validate('😀' * 20).ok, isTrue);
      expect(DisplayNamePolicy.validate('😀' * 25).issue, DisplayNameIssue.tooLong);
    });

    test('rejects zalgo-style stacked combining marks', () {
      final zalgo = 'a${'́' * 12}';
      expect(DisplayNamePolicy.validate(zalgo).issue, DisplayNameIssue.invalidChars);
    });

    test('rejects slurs the username policy already blocks', () {
      expect(
        DisplayNamePolicy.validate('nigger').issue,
        DisplayNameIssue.inappropriate,
      );
    });

    test('length is judged after sanitising, not before', () {
      final padded = 'Rayhan${'​' * 40}';
      expect(DisplayNamePolicy.validate(padded).ok, isTrue);
    });
  });
}
