import 'package:flutter_test/flutter_test.dart';
import 'package:kumaanime/core/auth/services/username_policy.dart';

/// Regression tests for the three auth bugs fixed together:
///  1. login by username failed for accounts that exist
///  2. register was silently handled as login
///  3. display name and username were swapped on write
///
/// These lock the *normalization contract* that the fixes depend on. The
/// Firestore round trip itself needs an emulator, so what is pinned here is the
/// pure logic: whatever a user types must collapse to the same stored key.
void main() {
  group('stored handle vs typed handle', () {
    test('a handle typed in any casing resolves to the stored document id', () {
      const stored = 'rayh4ze';
      for (final typed in ['RayH4ze', 'RAYH4ZE', 'rayh4ze', '  RayH4ze  ']) {
        expect(
          UsernamePolicy.normalize(typed),
          stored,
          reason: '"$typed" must resolve to the same key as the stored handle',
        );
      }
    });

    test('legacy mixed-case docs normalize to the same key on migration', () {
      // Docs written before the fix stored the raw casing.
      const legacyStored = 'RayH4ze';
      expect(UsernamePolicy.normalize(legacyStored), 'rayh4ze');
      expect(
        UsernamePolicy.normalize(legacyStored),
        UsernamePolicy.normalize('rayh4ze'),
      );
    });

    test('invisible characters pasted from chat do not break the lookup', () {
      expect(UsernamePolicy.normalize('rayh4ze​'), 'rayh4ze');
      expect(UsernamePolicy.normalize('﻿rayh4ze'), 'rayh4ze');
      expect(UsernamePolicy.normalize('ray­h4ze'), 'rayh4ze');
    });

    test('normalize is idempotent so re-saving never shifts the key', () {
      final once = UsernamePolicy.normalize('  RayH4ze ');
      expect(UsernamePolicy.normalize(once), once);
    });
  });

  group('display name is independent of username', () {
    test('a display name is never stored verbatim as a username', () {
      // Guards bug 3: the two fields hold different shapes of value, so a
      // display name cannot round-trip unchanged into the username slot.
      const displayName = 'Ray Haze';
      final asHandle = UsernamePolicy.normalize(displayName);
      expect(asHandle, isNot(displayName));
      expect(asHandle, isNot(contains(' ')));
      expect(asHandle, equals(asHandle.toLowerCase()));
    });

    test('deriving a fallback handle never returns the display name verbatim',
        () {
      const displayName = 'Ray Haze';
      final derived = UsernamePolicy.fallbackFrom(displayName, 'abcdef12');
      expect(derived, isNot(displayName));
      expect(UsernamePolicy.validateFormat(derived).ok, isTrue);
    });
  });

  group('impersonation guard', () {
    test('brand and staff handles stay blocked across obfuscations', () {
      const attempts = [
        'kumanime',
        'KumaNime',
        'kum4nime',
        'kuma.nime',
        'official',
        'official_nchat',
        'admin',
        'adm1n',
        'moderator',
        'support',
      ];
      for (final attempt in attempts) {
        expect(
          UsernamePolicy.validateFormat(attempt).ok,
          isFalse,
          reason: '"$attempt" must not be claimable by a normal user',
        );
      }
    });

    test('the founder handle itself remains valid', () {
      expect(UsernamePolicy.validateFormat('rayh4ze').ok, isTrue);
    });

    test('ordinary handles are not caught by the guard', () {
      for (final ok in ['otaku_99', 'ray.haze', 'nime_fan', 'kumaru']) {
        expect(
          UsernamePolicy.validateFormat(ok).ok,
          isTrue,
          reason: '"$ok" is a legitimate handle and must be allowed',
        );
      }
    });
  });
}
