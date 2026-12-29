import 'package:flutter_test/flutter_test.dart';
import 'package:kumaanime/core/auth/services/username_policy.dart';

void main() {
  group('normalize', () {
    test('lowercases and trims', () {
      expect(UsernamePolicy.normalize('  RayH4ze '), 'rayh4ze');
    });
    test('strips zero-width and whitespace', () {
      expect(UsernamePolicy.normalize('ray\u200Bh4ze'), 'rayh4ze');
      expect(UsernamePolicy.normalize('ray h4ze'), 'rayh4ze');
    });
  });

  group('validateFormat', () {
    test('accepts a normal handle', () {
      expect(UsernamePolicy.validateFormat('otaku_99').ok, isTrue);
    });
    test('rejects too short', () {
      expect(UsernamePolicy.validateFormat('ab').issue, UsernameIssue.tooShort);
    });
    test('rejects invalid chars', () {
      expect(UsernamePolicy.validateFormat('ray-haze').issue,
          UsernameIssue.invalidChars);
    });
    test('rejects reserved brand names and leet variants', () {
      expect(UsernamePolicy.validateFormat('kumanime').issue,
          UsernameIssue.reserved);
      expect(UsernamePolicy.validateFormat('kum4nime').issue,
          UsernameIssue.reserved);
      expect(UsernamePolicy.validateFormat('official_nchat').issue,
          UsernameIssue.reserved);
      expect(
          UsernamePolicy.validateFormat('adm1n').issue, UsernameIssue.reserved);
    });
    test('rejects inappropriate words including separators', () {
      expect(UsernamePolicy.validateFormat('k0nt0l').issue,
          UsernameIssue.inappropriate);
      expect(UsernamePolicy.validateFormat('f.u.c.k').issue,
          UsernameIssue.inappropriate);
    });
    test('allows an ordinary handle that merely contains letters', () {
      expect(UsernamePolicy.validateFormat('rayh4ze').ok, isTrue);
    });
  });

  group('fallbackFrom', () {
    test('derives from email local part', () {
      expect(UsernamePolicy.fallbackFrom('Ray.Haze@mail.com', 'abcdef12'),
          'ray.haze');
    });
    test('falls back to otaku prefix when unusable', () {
      expect(UsernamePolicy.fallbackFrom('admin@mail.com', 'abcdef12'),
          'otakuabcdef');
    });
  });

  group('sanitizeForExport', () {
    test('neutralizes leading formula injection characters', () {
      expect(UsernamePolicy.sanitizeForExport('=cmd|'), "'=cmd|");
      expect(UsernamePolicy.sanitizeForExport('+123'), "'+123");
      expect(UsernamePolicy.sanitizeForExport('-20'), "'-20");
      expect(UsernamePolicy.sanitizeForExport('@SUM(1)'), "'@SUM(1)");
      expect(UsernamePolicy.sanitizeForExport('regular_user'), 'regular_user');
      expect(UsernamePolicy.sanitizeForExport(''), '');
    });
  });
}
