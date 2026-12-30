import 'package:kumaanime/core/database/nova_store.dart' show Timestamp;

DateTime? profileDate(Object? value) => switch (value) {
  Timestamp timestamp => timestamp.toDate(),
  DateTime date => date,
  int epoch when epoch > 0 && epoch < 8640000000000000 =>
    DateTime.fromMillisecondsSinceEpoch(
      epoch < 100000000000 ? epoch * 1000 : epoch,
    ),
  String raw => DateTime.tryParse(raw),
  _ => null,
};

class UserFields {
  UserFields._();

  static const anonymous = 'anonymous';
  static const avatar = 'avatar';
  static const avatarDecorationId = 'avatarDecorationId';
  static const avatarFrameId = 'avatarFrameId';
  static const avatarUrl = 'avatarUrl';
  static const badge = 'badge';
  static const badges = 'badges';
  static const bannerUrl = 'bannerUrl';
  static const bannerSeed = 'bannerSeed';
  static const bio = 'bio';
  static const countryCode = 'countryCode';
  static const customStatus = 'customStatus';
  static const showStatus = 'showStatus';
  static const shareActivity = 'shareActivity';
  static const showSocialLinks = 'showSocialLinks';
  static const socialLinks = 'socialLinks';
  static const displayName = 'displayName';
  static const edition = 'edition';
  static const email = 'email';
  static const lastActive = 'lastActive';
  static const nickname = 'nickname';
  static const permissions = 'permissions';
  static const photoURL = 'photoURL';
  static const profileEffect = 'profileEffect';
  static const pronouns = 'pronouns';
  static const role = 'role';
  static const status = 'status';
  static const themeId = 'themeId';
  static const updatedAt = 'updatedAt';
  static const username = 'username';
  static const usernameChangedAt = 'usernameChangedAt';
  static const usernameEffect = 'usernameEffect';
  static const usernameEffectId = 'usernameEffectId';

  static const effectColor = 'color';
  static const effectType = 'effectType';
  static const effectFont = 'font';

  static const nameplate = 'nameplate';
  static const serverTag = 'serverTag';
  static const legacyUsername = 'legacyUsername';
  static const provider = 'provider';
  static const createdAt = 'createdAt';
  static const uid = 'uid';
  static const verified = 'verified';

  static const legacyBanner = 'banner';
  static const legacyAboutMe = 'aboutMe';
  static const legacyCountry = 'country';
  static const legacyStatus = 'status';
  static const legacyFontStyle = 'fontStyle';
  static const legacyDisplayNameStyle = 'displayNameStyle';
  static const legacyAccentColor = 'accentColor';
  static const legacyEffect = 'effect';
  static const legacyFrame = 'frame';
  static const legacyDecorations = 'decorations';
  static const legacyRoleBadge = 'roleBadge';
  static const legacyEditionBadge = 'editionBadge';

  static const identityKeys = <String>[
    anonymous,
    avatar,
    avatarDecorationId,
    avatarFrameId,
    avatarUrl,
    badge,
    badges,
    bannerUrl,
    bannerSeed,
    bio,
    countryCode,
    customStatus,
    showStatus,
    shareActivity,
    showSocialLinks,
    socialLinks,
    displayName,
    edition,
    email,
    lastActive,
    nickname,
    permissions,
    photoURL,
    profileEffect,
    pronouns,
    role,
    status,
    themeId,
    updatedAt,
    username,
    usernameEffect,
    usernameEffectId,
  ];
}

class UserDefaults {
  UserDefaults._();

  static const roleGuest = 'guest';
  static const roleMember = 'member';
  static const roleFounder = 'founder';

  static const editionGuest = 'Guest';
  static const editionMember = 'Member';

  static const statusUnverified = 'Unverified';
  static const statusVerified = 'Verified';

  static const badgeMember = 'MEMBER';

  static const decorationNone = 'none';
  static const frameDefault = 'default';
  static const effectNone = 'none';
  static const effectTypeNone = 'None';
  static const fontDefault = 'Default';

  static const themeId = 1;
}

class UserRead {
  UserRead._();

  static String str(
    Map<dynamic, dynamic> map,
    String key, [
    String fallback = '',
  ]) {
    final value = map[key];
    if (value == null) return fallback;
    final text = value.toString();
    return text.isEmpty ? fallback : text;
  }

  static String firstStr(
    Map<dynamic, dynamic> map,
    List<String> keys, [
    String fallback = '',
  ]) {
    for (final key in keys) {
      final value = map[key];
      if (value == null) continue;
      final text = value.toString();
      if (text.isNotEmpty) return text;
    }
    return fallback;
  }

  static bool flag(
    Map<dynamic, dynamic> map,
    String key, [
    bool fallback = false,
  ]) {
    final value = map[key];
    if (value is bool) return value;
    if (value is num) return value != 0;
    if (value is String) return value.toLowerCase() == 'true';
    return fallback;
  }

  static int integer(
    Map<dynamic, dynamic> map,
    String key, [
    int fallback = 0,
  ]) {
    final value = map[key];
    if (value is int) return value;
    if (value is num) return value.toInt();
    if (value is String) return int.tryParse(value) ?? fallback;
    return fallback;
  }

  static int? colorValue(Map<dynamic, dynamic> map, String key) {
    final value = map[key];
    int? raw;
    if (value is int) raw = value;
    if (value is num) raw = value.toInt();
    if (value is String) raw = int.tryParse(value);
    if (raw == null || raw == 0) return null;
    return raw & 0xFFFFFFFF;
  }

  static List<String> strList(Map<dynamic, dynamic> map, List<String> keys) {
    for (final key in keys) {
      final value = map[key];
      if (value is List) {
        return value
            .map((e) => e.toString())
            .where((e) => e.isNotEmpty)
            .toList();
      }
      if (value is String && value.isNotEmpty) return [value];
    }
    return const [];
  }

  static Map<dynamic, dynamic> nested(Map<dynamic, dynamic> map, String key) {
    final value = map[key];
    return value is Map ? value : const {};
  }

  static String avatarOf(Map<dynamic, dynamic> map) => firstStr(map, [
    UserFields.photoURL,
    UserFields.avatarUrl,
    UserFields.avatar,
  ]);

  static String nameOf(
    Map<dynamic, dynamic> map, [
    String fallback = 'Otaku',
  ]) => firstStr(map, [UserFields.displayName, UserFields.nickname], fallback);
}
