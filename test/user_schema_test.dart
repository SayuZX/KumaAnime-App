import 'package:flutter_test/flutter_test.dart';
import 'package:kumaanime/core/auth/models/user_role.dart';
import 'package:kumaanime/core/social/profile_effect.dart';
import 'package:kumaanime/core/social/userFields.dart';
import 'package:kumaanime/core/social/userProfile.dart';
import 'package:kumaanime/core/social/userSchema.dart';
import 'package:kumaanime/core/social/usernameEffect.dart';

void main() {
  group('ProfileEffectSettings', () {
    test(
      'copy, save and login preserve motion independently of name styling',
      () {
        const effect = ProfileEffectSettings(
          seconds: 3,
          intensity: 0.25,
          parallax: false,
          reducedMotion: true,
        );
        final profile = UserProfile(
          profileEffect: effect,
          usernameEffectId: 'neon',
        );
        final draft = profile.copy();
        draft.profileEffect = draft.profileEffect.copyWith(seconds: 2);
        final saved = draft.toEditableMap();
        expect(profile.profileEffect.seconds, 3);
        expect(saved['profileEffect'], {...effect.toMap(), 'seconds': 2});
        expect(UserSchema.backfill(saved), isNot(contains('profileEffect')));
        final restored = UserProfile.fromMap(saved);
        expect(restored.usernameEffectId, 'neon');
        expect(restored.profileEffect.toMap(), saved['profileEffect']);
      },
    );

    test('legacy username styles leave motion preferences at defaults', () {
      final data = {'effect': 'sakura'};
      expect(
        UserProfile.fromMap(data).profileEffect.toMap(),
        const ProfileEffectSettings().toMap(),
      );
      expect(
        UserSchema.backfill(data)['profileEffect'],
        const ProfileEffectSettings().toMap(),
      );
    });

    test('malformed peer settings degrade field by field', () {
      final effect = ProfileEffectSettings.fromMap({
        'id': 'tide',
        'seconds': 99,
        'intensity': double.nan,
        'reducedMotion': true,
        'parallax': 'false',
      });
      expect(effect.toMap(), isNot(contains('id')));
      expect(effect.seconds, 6);
      expect(ProfileEffectSettings.fromMap({'seconds': 1}).seconds, 2);
      expect(ProfileEffectSettings.fromMap({'keepFrame': true}).toMap()['keepFrame'], isFalse);
      expect(effect.intensity, 1);
      expect(effect.reducedMotion, isTrue);
      expect(effect.parallax, isTrue);
      expect(
        ProfileEffectSettings.fromMap('neon').toMap(),
        const ProfileEffectSettings().toMap(),
      );
    });
  });

  group('profile editor', () {
    test('redacts hidden values while preserving them for the owner', () {
      final original = UserProfile(
        customStatus: 'Watching',
        socialLinks: ['https://example.org/user'],
      );
      final hidden = original.copy()
        ..showStatus = false
        ..showSocialLinks = false;
      final shared = hidden.publicChangesSince(original);
      expect(shared, {
        'customStatus': '',
        'socialLinks': <String>[],
        'showStatus': false,
        'showSocialLinks': false,
      });
      final owner = UserProfile.fromMap(shared)
        ..restorePrivate(hidden.privateChangesSince(original));
      expect(owner.visibleStatus, isEmpty);
      expect(owner.visibleSocialLinks, isEmpty);
      expect(owner.customStatus, 'Watching');
      expect(owner.socialLinks, original.socialLinks);
      final unrelated = owner.copy()..bio = 'Music';
      expect(unrelated.privateChangesSince(owner), isEmpty);
      expect(unrelated.publicChangesSince(owner), {'bio': 'Music'});
      final published = owner.copy()..showSocialLinks = true;
      expect(published.privateChangesSince(owner), {'socialLinks': <String>[]});
      expect(published.publicChangesSince(owner), {
        'showSocialLinks': true,
        'socialLinks': original.socialLinks,
      });
    });

    test('rejects unsafe or malformed links and caps remote lists', () {
      const valid = 'https://example.com/nova?tab=music';
      expect(
        ProfileLinks.read([
          'javascript:alert(0)',
          'http://example.com',
          'https://name@example.com',
          'https://example.com\\@other.com',
          'https://@example.com',
          'https://localhost',
          'https://127.0.0.1',
          'https://x.test/has space',
          'https://example.com/${'a' * 256}',
          42,
          null,
          valid,
          'https://example.net',
          'https://example.org',
          'https://fourth.net',
        ]),
        [valid, 'https://example.net', 'https://example.org'],
      );
    });

    test('clearing canonical fields cannot restore old bio, banner or verification status', () {
      for (final account in ['Verified', 'Unverified']) {
        final profile = UserProfile.fromMap({
          'status': account,
          'customStatus': '',
          'bio': '',
          'aboutMe': 'old',
          'bannerUrl': '',
          'banner': 'old',
        });
        expect(profile.visibleStatus, isEmpty);
        expect(profile.bio, isEmpty);
        expect(profile.banner, isEmpty);
        expect(UserProfile.fromMap({'status': account}).visibleStatus, isEmpty);
      }
    });

    test(
      'retired decorations and server selections cannot leak into edits',
      () {
        final profile = UserProfile.fromMap({
          'avatarDecorationId': 'nova_fern',
          'nameplate': 'nameplate_legacy',
        });
        expect(profile.avatarDecorationId, 'none');
        expect(profile.toEditableMap(), isNot(contains('nameplate')));
        expect(profile.toEditableMap(), isNot(contains('avatarDecorationId')));
        expect(
          UserProfile.fromMap({
            'decorations': ['nova_lagoon'],
          }).decorations,
          isEmpty,
        );
        expect(UserProfile.fromMap({'effect': 'effect_kyoto'}).effect, 'none');
      },
    );
  });
  group('UsernameEffect', () {
    test('parses int64 ARGB colour without overflow', () {
      final effect = UsernameEffect.fromMap({
        'color': 4280526170,
        'effectType': 'Neon',
        'font': 'Gg',
      });
      expect(effect.color, 4280526170);
      expect(effect.colorValue, isNotNull);
      expect(effect.colorValue!.toARGB32(), 4280526170);
      expect(effect.effectType, 'Neon');
      expect(effect.font, 'Gg');
    });

    test('falls back to safe defaults for empty or broken maps', () {
      expect(UsernameEffect.fromMap(null).color, isNull);
      expect(UsernameEffect.fromMap({}).effectType, 'None');
      expect(UsernameEffect.fromMap({'color': 0}).color, isNull);
      expect(UsernameEffect.fromMap({'color': 'nope'}).color, isNull);
      expect(UsernameEffect.fromMap({'color': '4280526170'}).color, 4280526170);
    });
  });

  group('avatar single source of truth', () {
    test('photoURL wins, then avatarUrl, then avatar', () {
      expect(
        UserRead.avatarOf({'photoURL': 'a', 'avatarUrl': 'b', 'avatar': 'c'}),
        'a',
      );
      expect(UserRead.avatarOf({'avatarUrl': 'b', 'avatar': 'c'}), 'b');
      expect(UserRead.avatarOf({'avatar': 'c'}), 'c');
      expect(UserRead.avatarOf({}), '');
    });

    test('empty strings are skipped rather than winning', () {
      expect(UserRead.avatarOf({'photoURL': '', 'avatarUrl': 'real'}), 'real');
    });

    test('writes all three mirrors so legacy readers stay correct', () {
      final map = UserProfile(avatarUrl: 'https://x/a.png').toMap();
      expect(map[UserFields.photoURL], 'https://x/a.png');
      expect(map[UserFields.avatarUrl], 'https://x/a.png');
      expect(map[UserFields.avatar], 'https://x/a.png');
    });
  });

  group('editable map keeps server-owned fields out', () {
    test('role, edition, badge(s), permissions and status are stripped', () {
      final profile = UserProfile(
        displayName: 'Kuma',
        role: 'founder',
        edition: 'Member',
        badge: 'Founder',
        badges: ['MEMBER'],
        permissions: ['Admin'],
        status: 'Verified',
        anonymous: false,
      );
      final editable = profile.toEditableMap();
      for (final key in [
        UserFields.role,
        UserFields.edition,
        UserFields.badge,
        UserFields.badges,
        UserFields.permissions,
        UserFields.status,
        UserFields.anonymous,
      ]) {
        expect(
          editable.containsKey(key),
          isFalse,
          reason: '$key must not be client-writable',
        );
      }
      expect(editable[UserFields.displayName], 'Kuma');
    });
  });

  group('displayName vs nickname', () {
    test('each falls back to the other when one is missing', () {
      final onlyNick = UserProfile.fromMap({'nickname': 'N'});
      expect(onlyNick.displayName, 'N');
      expect(onlyNick.nickname, 'N');

      final onlyDisplay = UserProfile.fromMap({'displayName': 'D'});
      expect(onlyDisplay.nickname, 'D');
      expect(onlyDisplay.displayName, 'D');
    });

    test('distinct values are both preserved', () {
      final both = UserProfile.fromMap({'displayName': 'D', 'nickname': 'N'});
      expect(both.displayName, 'D');
      expect(both.nickname, 'N');
      expect(both.resolvedName, 'D');
    });
  });

  group('customStatus is not the verification status', () {
    test('status stays the account state and customStatus the bubble text', () {
      final profile = UserProfile.fromMap({
        'status': 'Verified',
        'customStatus': 'watching anime',
      });
      expect(profile.status, 'Verified');
      expect(profile.customStatus, 'watching anime');
    });
  });

  group('themeId is an int', () {
    test('parses ints, numeric strings and bad values safely', () {
      expect(UserProfile.fromMap({'themeId': 3}).themeId, 3);
      expect(UserProfile.fromMap({'themeId': '4'}).themeId, 4);
      expect(UserProfile.fromMap({'themeId': 'x'}).themeId, 1);
      expect(UserProfile.fromMap({}).themeId, 1);
    });
  });

  group('UserRole', () {
    test('resolves founder and admin aliases instead of demoting to guest', () {
      expect(UserRole.fromString('founder'), UserRole.founder);
      expect(UserRole.fromString('Founder'), UserRole.founder);
      expect(UserRole.fromString('administrator'), UserRole.admin);
      expect(UserRole.fromString('moderator'), UserRole.moderator);
      expect(UserRole.fromString('nonsense'), UserRole.guest);
      expect(UserRole.fromString(null), UserRole.guest);
    });

    test('founder outranks every other role', () {
      expect(UserRole.founder.hasAtLeast(UserRole.moderator), isTrue);
      expect(UserRole.member.hasAtLeast(UserRole.moderator), isFalse);
    });
  });

  group('defensive parsing', () {
    test('a document with nulls everywhere does not throw', () {
      final profile = UserProfile.fromMap({
        'displayName': null,
        'avatar': null,
        'badges': null,
        'permissions': null,
        'usernameEffect': null,
        'themeId': null,
        'anonymous': null,
      });
      expect(profile.displayName, '');
      expect(profile.badges, isEmpty);
      expect(profile.permissions, isEmpty);
      expect(profile.themeId, 1);
      expect(profile.anonymous, isTrue);
    });

    test('wrongly typed collections degrade instead of crashing', () {
      final profile = UserProfile.fromMap({
        'badges': 'MEMBER',
        'permissions': 42,
        'usernameEffect': 'not-a-map',
      });
      expect(profile.badges, ['MEMBER']);
      expect(profile.permissions, isEmpty);
      expect(profile.usernameEffect.color, isNull);
    });
  });
}
