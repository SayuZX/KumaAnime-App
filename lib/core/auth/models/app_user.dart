import 'package:kumaanime/core/database/nova_store.dart';
import 'package:kumaanime/core/social/userFields.dart';
import 'user_badge.dart';
import 'user_role.dart';

class AppUser {
  final String uid;
  final bool anonymous;
  final String displayName;
  final String nickname;
  final String username;
  final String? avatar;
  final String? bannerUrl;
  final String? email;
  final String? provider;
  final UserRole role;
  final String rawRole;
  final String badge;
  final List<UserBadge> badges;
  final List<String> rawBadges;
  final List<String> permissions;
  final String edition;
  final String status;
  final int themeId;
  final DateTime createdAt;
  final DateTime updatedAt;
  final DateTime? lastActive;

  const AppUser({
    required this.uid,
    required this.anonymous,
    this.displayName = '',
    required this.nickname,
    this.username = '',
    this.avatar,
    this.bannerUrl,
    this.email,
    this.provider,
    required this.role,
    this.rawRole = UserDefaults.roleGuest,
    this.badge = '',
    required this.badges,
    this.rawBadges = const [],
    this.permissions = const [],
    this.edition = '',
    this.status = '',
    this.themeId = UserDefaults.themeId,
    required this.createdAt,
    required this.updatedAt,
    this.lastActive,
  });

  String get resolvedName => displayName.isNotEmpty
      ? displayName
      : (nickname.isNotEmpty ? nickname : username);

  bool get isVerified =>
      status.toLowerCase() == UserDefaults.statusVerified.toLowerCase();

  bool hasPermission(String permission) => permissions
      .any((p) => p.toLowerCase() == permission.toLowerCase());

  AppUser copyWith({
    String? uid,
    bool? anonymous,
    String? displayName,
    String? nickname,
    String? username,
    String? avatar,
    String? bannerUrl,
    String? email,
    String? provider,
    UserRole? role,
    String? rawRole,
    String? badge,
    List<UserBadge>? badges,
    List<String>? rawBadges,
    List<String>? permissions,
    String? edition,
    String? status,
    int? themeId,
    DateTime? createdAt,
    DateTime? updatedAt,
    DateTime? lastActive,
  }) {
    return AppUser(
      uid: uid ?? this.uid,
      anonymous: anonymous ?? this.anonymous,
      displayName: displayName ?? this.displayName,
      nickname: nickname ?? this.nickname,
      username: username ?? this.username,
      avatar: avatar ?? this.avatar,
      bannerUrl: bannerUrl ?? this.bannerUrl,
      email: email ?? this.email,
      provider: provider ?? this.provider,
      role: role ?? this.role,
      rawRole: rawRole ?? this.rawRole,
      badge: badge ?? this.badge,
      badges: badges ?? this.badges,
      rawBadges: rawBadges ?? this.rawBadges,
      permissions: permissions ?? this.permissions,
      edition: edition ?? this.edition,
      status: status ?? this.status,
      themeId: themeId ?? this.themeId,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      lastActive: lastActive ?? this.lastActive,
    );
  }

  factory AppUser.fromMap(String uid, Map<dynamic, dynamic> data) {
    final rawRole =
        UserRead.str(data, UserFields.role, UserDefaults.roleGuest).toLowerCase();
    final rawBadges = UserRead.strList(data, [UserFields.badges]);
    return AppUser(
      uid: uid,
      anonymous: UserRead.flag(data, UserFields.anonymous, true),
      displayName: UserRead.firstStr(data, [
        UserFields.displayName,
        UserFields.nickname,
      ]),
      nickname: UserRead.nameOf(data),
      username: UserRead.str(data, UserFields.username),
      avatar: UserRead.avatarOf(data),
      bannerUrl: UserRead.firstStr(data, [
        UserFields.bannerUrl,
        UserFields.legacyBanner,
      ]),
      email: UserRead.str(data, UserFields.email),
      provider: UserRead.str(data, UserFields.provider),
      role: UserRole.fromString(rawRole),
      rawRole: rawRole,
      badge: UserRead.str(data, UserFields.badge),
      badges: UserBadge.fromList(rawBadges),
      rawBadges: rawBadges,
      permissions: UserRead.strList(data, [UserFields.permissions]),
      edition: UserRead.str(data, UserFields.edition),
      status: UserRead.str(data, UserFields.status),
      themeId: UserRead.integer(data, UserFields.themeId, UserDefaults.themeId),
      createdAt: _date(data[UserFields.createdAt]) ?? DateTime.now(),
      updatedAt: _date(data[UserFields.updatedAt]) ?? DateTime.now(),
      lastActive: _date(data[UserFields.lastActive]),
    );
  }

  static DateTime? _date(dynamic value) {
    if (value is Timestamp) return value.toDate();
    if (value is DateTime) return value;
    if (value is String) return DateTime.tryParse(value);
    return null;
  }
}
