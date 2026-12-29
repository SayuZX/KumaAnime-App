import 'package:flutter_test/flutter_test.dart';
import 'package:kumaanime/core/data/types.dart';
import 'package:kumaanime/core/social/userProfile.dart';

void main() {
  group('SettingsModal themeMode', () {
    test('round-trips system/light/dark/amoled through toMap/fromMap', () {
      for (final mode in ['system', 'light', 'dark', 'amoled']) {
        final map = SettingsModal(themeMode: mode).toMap();
        final back = SettingsModal.fromMap(map);
        expect(back.themeMode, mode);
      }
    });

    test('defaults to null when absent (legacy uses darkMode)', () {
      final back = SettingsModal.fromMap({});
      expect(back.themeMode, isNull);
      expect(back.darkMode, isTrue);
    });
  });

  group('UserProfile cosmetics fields', () {
    test('round-trips frame/nameplate/serverTag/legacyUsername', () {
      final profile = UserProfile(
        nickname: 'Kuma',
        avatarFrameId: 'gold',
        nameplate: 'gothic',
        serverTag: 'ruby',
        legacyUsername: true,
      );
      final back = UserProfile.fromMap(profile.toMap());
      expect(back.frame, 'gold');
      expect(back.nameplate, 'gothic');
      expect(back.serverTag, 'ruby');
      expect(back.legacyUsername, isTrue);
    });

    test('defaults are schema defaults for a bare profile', () {
      final back = UserProfile.fromMap({});
      expect(back.avatarFrameId, 'default');
      expect(back.avatarDecorationId, 'none');
      expect(back.usernameEffectId, 'none');
      expect(back.nameplate, '');
      expect(back.serverTag, '');
      expect(back.legacyUsername, isFalse);
    });
  });
}
