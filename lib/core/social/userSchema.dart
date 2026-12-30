import 'package:kumaanime/core/database/nova_store.dart';
import 'package:kumaanime/core/social/profile_effect.dart';
import 'package:kumaanime/core/social/userFields.dart';
import 'package:kumaanime/core/social/usernameEffect.dart';

class UserSchema {
  UserSchema._();

  static Map<String, dynamic> newDocument({
    required String email,
    required String displayName,
    required String username,
    bool anonymous = false,
    String avatarUrl = '',
    String bannerUrl = '',
    String role = UserDefaults.roleMember,
    String edition = UserDefaults.editionMember,
    String status = UserDefaults.statusUnverified,
    String badge = '',
    List<String>? badges,
    List<String>? permissions,
    int themeId = UserDefaults.themeId,
  }) {
    final name = displayName.trim();
    final handle = username.trim();
    return {
      UserFields.anonymous: anonymous,
      UserFields.avatar: avatarUrl,
      UserFields.avatarDecorationId: UserDefaults.decorationNone,
      UserFields.avatarFrameId: UserDefaults.frameDefault,
      UserFields.avatarUrl: avatarUrl,
      UserFields.badge: badge,
      UserFields.badges: badges ?? const [UserDefaults.badgeMember],
      UserFields.bannerUrl: bannerUrl,
      UserFields.bannerSeed: 0,
      UserFields.bio: '',
      UserFields.countryCode: '',
      UserFields.customStatus: '',
      UserFields.showStatus: true,
      UserFields.shareActivity: false,
      UserFields.showSocialLinks: true,
      UserFields.socialLinks: const <String>[],
      UserFields.displayName: name,
      UserFields.edition: edition,
      UserFields.email: email.trim(),
      UserFields.lastActive: NovaField.serverTimestamp(),
      UserFields.nickname: name,
      UserFields.permissions: permissions ?? const <String>[],
      UserFields.photoURL: avatarUrl,
      UserFields.profileEffect: const ProfileEffectSettings().toMap(),
      UserFields.pronouns: '',
      UserFields.role: role,
      UserFields.status: status,
      UserFields.themeId: themeId,
      UserFields.updatedAt: NovaField.serverTimestamp(),
      UserFields.username: handle,
      UserFields.usernameEffect: const UsernameEffect().toMap(),
      UserFields.usernameEffectId: UserDefaults.effectNone,
      UserFields.createdAt: NovaField.serverTimestamp(),
    };
  }

  static Map<String, dynamic> guestDocument({required String uid}) {
    final short = uid.length < 4 ? uid : uid.substring(0, 4);
    return newDocument(
      email: '',
      displayName: 'Otaku-$short',
      username: '',
      anonymous: true,
      role: UserDefaults.roleGuest,
      edition: UserDefaults.editionGuest,
      status: UserDefaults.statusUnverified,
      badges: const <String>[],
    );
  }

  static Map<String, dynamic> backfill(Map<String, dynamic> existing) {
    final patch = <String, dynamic>{};
    void ensure(String key, dynamic value) {
      if (!existing.containsKey(key) || existing[key] == null) {
        patch[key] = value;
      }
    }

    ensure(UserFields.avatar, '');
    ensure(UserFields.avatarDecorationId, UserDefaults.decorationNone);
    ensure(UserFields.avatarFrameId, UserDefaults.frameDefault);
    ensure(UserFields.avatarUrl, '');
    if (!existing.containsKey(UserFields.legacyBanner))
      ensure(UserFields.bannerUrl, '');
    if (!existing.containsKey(UserFields.legacyAboutMe))
      ensure(UserFields.bio, '');
    if (!existing.containsKey(UserFields.legacyCountry))
      ensure(UserFields.countryCode, '');
    ensure(UserFields.customStatus, '');
    ensure(UserFields.showStatus, true);
    ensure(UserFields.shareActivity, false);
    ensure(UserFields.showSocialLinks, true);
    ensure(UserFields.socialLinks, const <String>[]);
    ensure(UserFields.displayName, '');
    ensure(UserFields.nickname, '');
    ensure(UserFields.photoURL, '');
    if (existing[UserFields.profileEffect] == null) {
      patch[UserFields.profileEffect] = const ProfileEffectSettings().toMap();
    }
    ensure(UserFields.pronouns, '');
    ensure(UserFields.themeId, UserDefaults.themeId);
    ensure(UserFields.username, '');
    ensure(UserFields.usernameEffect, const UsernameEffect().toMap());
    ensure(UserFields.usernameEffectId, UserDefaults.effectNone);
    return patch;
  }

  static Map<String, dynamic> touchActive() => {
    UserFields.lastActive: NovaField.serverTimestamp(),
  };

  static Map<String, dynamic> avatarPatch(String url) => {
    UserFields.avatar: url,
    UserFields.avatarUrl: url,
    UserFields.photoURL: url,
  };
}
