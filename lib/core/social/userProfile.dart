import 'package:flutter/foundation.dart' show listEquals, mapEquals;
import 'package:kumaanime/core/social/profile_effect.dart';
import 'package:kumaanime/core/social/userFields.dart';
import 'package:kumaanime/core/social/usernameEffect.dart';
import 'package:kumaanime/features/avatar_decoration/models/decoration_model.dart';

abstract final class ProfileLinks {
  static const limit = 3;
  static const maxLength = 256;
  static final _invalid = RegExp(
    r'[\s\\\x00-\x1F\x7F\u202A-\u202E\u2066-\u2069]',
  );
  static final _authorityEnd = RegExp(r'[/#?]');
  static final _host = RegExp(
    r'^(?:[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?\.)+[a-z]{2,63}$',
  );

  static Uri? parse(String input) {
    if (!input.startsWith('https://') ||
        input.length > maxLength ||
        _invalid.hasMatch(input))
      return null;
    final end = input.indexOf(_authorityEnd, 8);
    final host = input.substring(8, end == -1 ? null : end).toLowerCase();
    if (!_host.hasMatch(host)) return null;
    final uri = Uri.tryParse(input);
    if (uri == null || uri.host != host) return null;
    return uri;
  }

  static List<String> read(Object? value) {
    if (value is! List || value.isEmpty) return const [];
    return value
        .whereType<String>()
        .where((link) => parse(link) != null)
        .take(limit)
        .toSet()
        .toList(growable: false);
  }
}

class UserProfile {
  String displayName;
  String nickname;
  String username;
  String avatarUrl;
  String bannerUrl;
  int bannerSeed;
  String bio;
  String customStatus;
  bool showStatus;
  bool shareActivity;
  bool showSocialLinks;
  List<String> socialLinks;
  String pronouns;
  String countryCode;
  String badge;
  List<String> badges;
  String edition;
  String role;
  String status;
  List<String> permissions;
  int themeId;
  bool anonymous;
  String avatarDecorationId;
  String avatarFrameId;
  String usernameEffectId;
  UsernameEffect usernameEffect;
  ProfileEffectSettings profileEffect;
  String nameplate;
  String serverTag;
  bool legacyUsername;

  UserProfile({
    this.displayName = '',
    String? nickname,
    this.username = '',
    this.avatarUrl = '',
    this.bannerUrl = '',
    this.bannerSeed = 0,
    this.bio = '',
    this.customStatus = '',
    this.showStatus = true,
    this.shareActivity = false,
    this.showSocialLinks = true,
    this.socialLinks = const [],
    this.pronouns = '',
    this.countryCode = '',
    this.badge = '',
    List<String>? badges,
    this.edition = '',
    this.role = UserDefaults.roleGuest,
    this.status = '',
    List<String>? permissions,
    this.themeId = UserDefaults.themeId,
    this.anonymous = true,
    String avatarDecorationId = UserDefaults.decorationNone,
    this.avatarFrameId = UserDefaults.frameDefault,
    this.usernameEffectId = UserDefaults.effectNone,
    this.usernameEffect = const UsernameEffect(),
    this.profileEffect = const ProfileEffectSettings(),
    this.nameplate = '',
    this.serverTag = '',
    this.legacyUsername = false,
  }) : avatarDecorationId = activeDecorationId(avatarDecorationId),
       nickname = nickname ?? displayName,
       badges = badges ?? [],
       permissions = permissions ?? [];

  String get avatar => avatarUrl;
  set avatar(String value) => avatarUrl = value;

  String get banner => bannerUrl;
  set banner(String value) => bannerUrl = value;

  String get aboutMe => bio;
  set aboutMe(String value) => bio = value;

  String get country => countryCode;
  set country(String value) => countryCode = value;

  String get roleBadge => badge;
  set roleBadge(String value) => badge = value;

  String get editionBadge => edition;
  set editionBadge(String value) => edition = value;

  String get effect => usernameEffectId;
  set effect(String value) => usernameEffectId = value;

  String get frame => avatarFrameId;
  set frame(String value) => avatarFrameId = value;

  List<String> get decorations =>
      avatarDecorationId.isEmpty ||
          avatarDecorationId == UserDefaults.decorationNone
      ? const []
      : [avatarDecorationId];

  set decorations(List<String> value) => avatarDecorationId = value.isEmpty
      ? UserDefaults.decorationNone
      : activeDecorationId(value.first);

  String get visibleStatus => showStatus ? customStatus : '';
  List<String> get visibleSocialLinks =>
      showSocialLinks ? socialLinks : const [];

  int? get accentColor => usernameEffect.color;
  set accentColor(int? value) => usernameEffect = usernameEffect.copyWith(
    color: value,
    clearColor: value == null,
  );

  String get fontStyle => usernameEffect.font == UserDefaults.fontDefault
      ? ''
      : usernameEffect.font;
  set fontStyle(String value) => usernameEffect = usernameEffect.copyWith(
    font: value.isEmpty ? UserDefaults.fontDefault : value,
  );

  String get displayNameStyle =>
      usernameEffect.effectType == UserDefaults.effectTypeNone
      ? ''
      : usernameEffect.effectType;
  set displayNameStyle(String value) =>
      usernameEffect = usernameEffect.copyWith(
        effectType: value.isEmpty ? UserDefaults.effectTypeNone : value,
      );

  String get resolvedName => displayName.isNotEmpty
      ? displayName
      : (nickname.isNotEmpty ? nickname : username);

  Map<String, dynamic> toMap() {
    return {
      UserFields.anonymous: anonymous,
      UserFields.avatar: avatarUrl,
      UserFields.avatarDecorationId: activeDecorationId(avatarDecorationId),
      UserFields.avatarFrameId: avatarFrameId,
      UserFields.avatarUrl: avatarUrl,
      UserFields.badge: badge,
      UserFields.badges: badges,
      UserFields.bannerUrl: bannerUrl,
      UserFields.bannerSeed: bannerUrl.isEmpty ? bannerSeed : 0,
      UserFields.bio: bio,
      UserFields.countryCode: countryCode,
      UserFields.customStatus: customStatus,
      UserFields.showStatus: showStatus,
      UserFields.shareActivity: shareActivity,
      UserFields.showSocialLinks: showSocialLinks,
      UserFields.socialLinks: socialLinks,
      UserFields.displayName: displayName,
      UserFields.edition: edition,
      UserFields.nickname: nickname,
      UserFields.permissions: permissions,
      UserFields.photoURL: avatarUrl,
      UserFields.profileEffect: profileEffect.toMap(),
      UserFields.pronouns: pronouns,
      UserFields.role: role,
      UserFields.status: status,
      UserFields.themeId: themeId,
      UserFields.username: username,
      UserFields.usernameEffect: usernameEffect.toMap(),
      UserFields.usernameEffectId: activeDecorationId(usernameEffectId),
      UserFields.nameplate: nameplate,
      UserFields.serverTag: serverTag,
      UserFields.legacyUsername: legacyUsername,
    };
  }

  Map<String, dynamic> toEditableMap() {
    final map = toMap();
    map.remove(UserFields.role);
    map.remove(UserFields.edition);
    map.remove(UserFields.badge);
    map.remove(UserFields.badges);
    map.remove(UserFields.permissions);
    map.remove(UserFields.status);
    map.remove(UserFields.anonymous);
    map.remove(UserFields.avatarDecorationId);
    map.remove(UserFields.nameplate);
    map[UserFields.customStatus] = visibleStatus;
    map[UserFields.socialLinks] = visibleSocialLinks;
    return map;
  }

  /// Only the owner editor reads this document. Never hydrate public notifiers
  /// or shared caches with its contents.
  Map<String, dynamic> toPrivateMap() => {
    UserFields.customStatus: showStatus ? '' : customStatus,
    UserFields.socialLinks: showSocialLinks ? const <String>[] : socialLinks,
  };

  void restorePrivate(Map<String, dynamic> data) {
    if (!showStatus) customStatus = UserRead.str(data, UserFields.customStatus);
    if (!showSocialLinks)
      socialLinks = ProfileLinks.read(data[UserFields.socialLinks]);
  }

  Map<String, dynamic> publicChangesSince(UserProfile original) {
    final prior = original.toEditableMap();
    final changes = toEditableMap();
    final coverChanged =
        bannerUrl != original.bannerUrl ||
        changes[UserFields.bannerSeed] != prior[UserFields.bannerSeed];
    changes.removeWhere((key, value) {
      // Compare and write the pair atomically. A simultaneous photo upload
      // must conflict with a regenerated banner on a different device.
      if (key == UserFields.bannerSeed || key == UserFields.bannerUrl) {
        return !coverChanged;
      }
      final old = prior[key];
      if (value is List && old is List) return listEquals(value, old);
      if (value is Map && old is Map) return mapEquals(value, old);
      return value == old;
    });
    // Nova applies updates per field. A visibility change must always
    // publish or redact the matching value, even if both were empty locally.
    if (showStatus != original.showStatus) {
      changes[UserFields.customStatus] = visibleStatus;
    }
    if (showSocialLinks != original.showSocialLinks) {
      changes[UserFields.socialLinks] = visibleSocialLinks;
    }
    return changes;
  }

  Map<String, dynamic> privateChangesSince(UserProfile original) {
    final changes = toPrivateMap();
    if (showStatus == original.showStatus &&
        (showStatus || customStatus == original.customStatus)) {
      changes.remove(UserFields.customStatus);
    }
    if (showSocialLinks == original.showSocialLinks &&
        (showSocialLinks || listEquals(socialLinks, original.socialLinks))) {
      changes.remove(UserFields.socialLinks);
    }
    return changes;
  }

  static String _customStatus(Map<dynamic, dynamic> data) {
    if (data.containsKey(UserFields.customStatus)) {
      return UserRead.str(data, UserFields.customStatus);
    }
    final legacy = UserRead.str(data, UserFields.legacyStatus);
    return switch (legacy.trim().toLowerCase()) {
      'verified' || 'unverified' => '',
      _ => legacy,
    };
  }

  factory UserProfile.fromMap(Map<dynamic, dynamic>? map) {
    final m = map ?? const {};
    final avatar = UserRead.avatarOf(m);
    final display = UserRead.firstStr(m, [
      UserFields.displayName,
      UserFields.nickname,
    ]);
    final nick = UserRead.firstStr(m, [
      UserFields.nickname,
      UserFields.displayName,
    ]);
    return UserProfile(
      displayName: display,
      nickname: nick,
      username: UserRead.str(m, UserFields.username),
      avatarUrl: avatar,
      bannerSeed: switch (m[UserFields.bannerSeed]) {
        final int seed when seed > 0 && seed <= 0x7fffffff => seed,
        _ => 0,
      },
      bannerUrl: UserRead.str(
        m,
        m.containsKey(UserFields.bannerUrl)
            ? UserFields.bannerUrl
            : UserFields.legacyBanner,
      ),
      bio: UserRead.str(
        m,
        m.containsKey(UserFields.bio)
            ? UserFields.bio
            : UserFields.legacyAboutMe,
      ),
      customStatus: _customStatus(m),
      showStatus: UserRead.flag(m, UserFields.showStatus, true),
      shareActivity: m[UserFields.shareActivity] == true,
      showSocialLinks: UserRead.flag(m, UserFields.showSocialLinks, true),
      socialLinks: ProfileLinks.read(m[UserFields.socialLinks]),
      profileEffect: ProfileEffectSettings.fromMap(m[UserFields.profileEffect]),
      pronouns: UserRead.str(m, UserFields.pronouns),
      countryCode: UserRead.str(
        m,
        m.containsKey(UserFields.countryCode)
            ? UserFields.countryCode
            : UserFields.legacyCountry,
      ),
      badge: UserRead.firstStr(m, [
        UserFields.badge,
        UserFields.legacyRoleBadge,
      ]),
      badges: UserRead.strList(m, [UserFields.badges]),
      edition: UserRead.firstStr(m, [
        UserFields.edition,
        UserFields.legacyEditionBadge,
      ]),
      role: UserRead.str(
        m,
        UserFields.role,
        UserDefaults.roleGuest,
      ).toLowerCase(),
      status: UserRead.str(m, UserFields.status),
      permissions: UserRead.strList(m, [UserFields.permissions]),
      themeId: UserRead.integer(m, UserFields.themeId, UserDefaults.themeId),
      anonymous: UserRead.flag(m, UserFields.anonymous, true),
      avatarDecorationId: _decorationOf(m),
      avatarFrameId: UserRead.firstStr(m, [
        UserFields.avatarFrameId,
        UserFields.legacyFrame,
      ], UserDefaults.frameDefault),
      usernameEffectId: activeDecorationId(
        UserRead.firstStr(m, [
          UserFields.usernameEffectId,
          UserFields.legacyEffect,
        ], UserDefaults.effectNone),
      ),
      usernameEffect: _effectOf(m),
      nameplate: UserRead.str(m, UserFields.nameplate),
      serverTag: UserRead.str(m, UserFields.serverTag),
      legacyUsername: UserRead.flag(m, UserFields.legacyUsername),
    );
  }

  static String _decorationOf(Map<dynamic, dynamic> m) {
    final direct = UserRead.str(m, UserFields.avatarDecorationId);
    if (direct.isNotEmpty) return direct;
    final legacy = UserRead.strList(m, [UserFields.legacyDecorations]);
    return legacy.isEmpty ? UserDefaults.decorationNone : legacy.first;
  }

  static UsernameEffect _effectOf(Map<dynamic, dynamic> m) {
    final nested = UserRead.nested(m, UserFields.usernameEffect);
    if (nested.isNotEmpty) return UsernameEffect.fromMap(nested);
    final legacyColor = UserRead.colorValue(m, UserFields.legacyAccentColor);
    final legacyFont = UserRead.str(m, UserFields.legacyFontStyle);
    final legacyType = UserRead.str(m, UserFields.legacyDisplayNameStyle);
    if (legacyColor == null && legacyFont.isEmpty && legacyType.isEmpty) {
      return const UsernameEffect();
    }
    return UsernameEffect(
      color: legacyColor,
      effectType: legacyType.isEmpty ? UserDefaults.effectTypeNone : legacyType,
      font: legacyFont.isEmpty ? UserDefaults.fontDefault : legacyFont,
    );
  }

  UserProfile copy() => UserProfile.fromMap(toMap());
}
