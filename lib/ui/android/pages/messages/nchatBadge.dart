import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/database/nova_store.dart';
import 'package:kumaanime/core/social/socialService.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatTokens.dart';

Color nchatRoleColor(String role) {
  switch (role.trim().toLowerCase()) {
    case 'founder':
    case 'owner':
      return AppTokens.warning;
    case 'administrator':
    case 'admin':
      return AppTokens.danger;
    case 'moderator':
      return NChatTokens.verified;
    case 'guest':
      return AppTokens.textSub;
    default:
      return NChatTokens.accent;
  }
}

/// Canonical lowercase role name shared by every name site: aliases collapse
/// (administrator→admin, dev→developer, mod→moderator, beta tester→member)
/// and unknown or guest values come back empty so no badge renders.
String nchatNormalizeRole(String? raw) {
  final key = (raw ?? '').trim().toLowerCase().replaceAll(' ', '_');
  if (key.isEmpty || key == 'guest') return '';
  switch (key) {
    case 'administrator':
      return 'admin';
    case 'dev':
      return 'developer';
    case 'mod':
      return 'moderator';
    case 'beta_tester':
    case 'betatester':
      return 'member';
    case 'founder':
    case 'owner':
    case 'admin':
    case 'developer':
    case 'moderator':
    case 'contributor':
    case 'member':
      return key;
    default:
      return '';
  }
}

String nchatRoleLabel(String role) {
  final trimmed = role.trim();
  if (trimmed.isEmpty) return '';
  return trimmed[0].toUpperCase() + trimmed.substring(1).toLowerCase();
}

String nchatSubscriberRoleFrom(Map<String, dynamic>? data) {
  if (data == null) return '';
  if (!nchatSubscriptionActiveFrom(data)) return '';
  final role = (data['subscriberRole'] ?? '').toString().toLowerCase();
  return const ['supporter', 'premium', 'early_access'].contains(role)
      ? role
      : '';
}

bool nchatSubscriptionActiveFrom(Map<String, dynamic>? data) {
  if (data == null) return false;
  if (data['subscriptionLifetime'] == true) return true;
  // Visitors receive a server projection, not the owner's billing deadline.
  if (!data.containsKey('subscriptionActiveUntil')) {
    return data['subscriptionActive'] == true;
  }
  final expiry = data['subscriptionActiveUntil'];
  final until = expiry is Timestamp
      ? expiry.toDate()
      : expiry is DateTime
      ? expiry
      : null;
  return until?.isAfter(DateTime.now()) ?? false;
}

List<String> nchatSubscriberBadgeIdsFrom(Map<String, dynamic>? data) {
  if (!nchatSubscriptionActiveFrom(data)) return const [];
  final raw = data?['subscriptionBadgeIds'];
  if (raw is! List) return const [];
  final seen = <String>{};
  return raw
      .whereType<String>()
      .map((id) => id.trim().toUpperCase())
      .where((id) => RegExp(r'^[A-Z0-9_.:-]{1,64}$').hasMatch(id))
      .where(seen.add)
      .take(4)
      .toList(growable: false);
}

class NChatSubscriberBadge extends StatelessWidget {
  final String role;
  final double size;

  const NChatSubscriberBadge({super.key, required this.role, this.size = 15});

  @override
  Widget build(BuildContext context) {
    final palette = context.appColors;
    final icon = role == 'early_access'
        ? AppIcons.flash
        : role == 'premium'
        ? AppIcons.crown
        : AppIcons.favouriteCircle;
    final color = role == 'early_access' ? palette.warning : palette.accent;
    return Semantics(
      label: role.replaceAll('_', ' '),
      child: Container(
        padding: EdgeInsets.all(size * 0.17),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.16),
          shape: BoxShape.circle,
        ),
        child: AppIcon(icon, size: size, color: color),
      ),
    );
  }
}

class NChatSubscriptionBenefitBadge extends StatelessWidget {
  final String id;
  final double size;

  const NChatSubscriptionBenefitBadge({
    super.key,
    required this.id,
    this.size = 15,
  });

  @override
  Widget build(BuildContext context) {
    final palette = context.appColors;
    final normalized = id.trim().toUpperCase();
    final icon = normalized == 'EARLY_ACCESS'
        ? AppIcons.flash
        : normalized == 'PREMIUM'
        ? AppIcons.crown
        : normalized == 'SUPPORTER'
        ? AppIcons.favouriteCircle
        : AppIcons.award01;
    final color = normalized == 'EARLY_ACCESS'
        ? palette.warning
        : normalized == 'PREMIUM'
        ? NChatTokens.verified
        : palette.accent;
    return Semantics(
      label: normalized.replaceAll('_', ' '),
      child: Container(
        padding: EdgeInsets.all(size * 0.17),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.12),
          border: Border.all(color: color.withValues(alpha: 0.45)),
          borderRadius: BorderRadius.circular(size * 0.42),
        ),
        child: AppIcon(icon, size: size, color: color),
      ),
    );
  }
}

class NChatSubscriberBadgeForUser extends StatefulWidget {
  final String uid;
  final double size;

  const NChatSubscriberBadgeForUser({
    super.key,
    required this.uid,
    this.size = 13,
  });

  @override
  State<NChatSubscriberBadgeForUser> createState() => _SubscriberBadgeState();
}

class _SubscriberBadgeState extends State<NChatSubscriberBadgeForUser> {
  late Stream<Map<String, dynamic>?> _profile = SocialService.instance.watchProfileDocument(widget.uid);

  @override
  void didUpdateWidget(NChatSubscriberBadgeForUser oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.uid != oldWidget.uid) {
      _profile = SocialService.instance.watchProfileDocument(widget.uid);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (widget.uid.isEmpty || !TickerMode.valuesOf(context).enabled) return const SizedBox.shrink();
    final size = widget.size;
    return StreamBuilder<Map<String, dynamic>?>(
      key: ValueKey(widget.uid),
      stream: _profile,
      builder: (context, snapshot) {
        final data = snapshot.data;
        final role = nchatSubscriberRoleFrom(data);
        final badgeIds = nchatSubscriberBadgeIdsFrom(data).take(2).toList();
        if (role.isEmpty && badgeIds.isEmpty) return const SizedBox.shrink();
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (role.isNotEmpty) NChatSubscriberBadge(role: role, size: size),
            for (final id in badgeIds) ...[
              if (role.isNotEmpty || id != badgeIds.first)
                const SizedBox(width: 3),
              NChatSubscriptionBenefitBadge(id: id, size: size),
            ],
          ],
        );
      },
    );
  }
}

class NChatVerifiedBadge extends StatelessWidget {
  final double size;

  const NChatVerifiedBadge({super.key, this.size = 15});

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: AppLocalizations.of(context).ncVerifiedTooltip,
      child: AppIcon(
        AppIcons.checkmarkBadge01,
        size: size,
        color: NChatTokens.verified,
      ),
    );
  }
}

class NChatRoleBadge extends StatelessWidget {
  final String role;
  final double size;

  const NChatRoleBadge({super.key, required this.role, this.size = 15});

  static (HugeIconData, Color)? _styleFor(String role) {
    switch (nchatNormalizeRole(role)) {
      case 'founder':
        return (AppIcons.award01, AppTokens.warning);
      case 'owner':
        return (AppIcons.crown, AppTokens.warning);
      case 'admin':
        return (AppIcons.shield01, AppTokens.danger);
      case 'developer':
        return (AppIcons.sourceCode, NChatTokens.accent);
      case 'moderator':
        return (AppIcons.shieldUser, NChatTokens.verified);
      case 'contributor':
        return (AppIcons.star, AppTokens.success);
      case 'member':
        return (AppIcons.user, NChatTokens.accent);
      default:
        return null;
    }
  }

  static bool hasBadge(String? role) => role != null && _styleFor(role) != null;

  @override
  Widget build(BuildContext context) {
    final style = _styleFor(role);
    if (style == null) return const SizedBox.shrink();
    return Semantics(
      label: nchatRoleLabel(role),
      child: Container(
        padding: EdgeInsets.all(size * 0.17),
        decoration: BoxDecoration(
          color: style.$2.withValues(alpha: 0.16),
          shape: BoxShape.circle,
        ),
        child: AppIcon(style.$1, size: size, color: style.$2),
      ),
    );
  }
}

class NChatFounderBadge extends StatelessWidget {
  final double size;
  final String label;

  const NChatFounderBadge({super.key, this.size = 15, this.label = ''});

  @override
  Widget build(BuildContext context) {
    final color = context.appColors.warning;
    final icon = AppIcon(AppIcons.award01, size: size, color: color);
    if (label.isEmpty) {
      return Semantics(
        label: AppLocalizations.of(context).ncFounderTooltip,
        child: icon,
      );
    }
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(AppRadius.sm),
        border: Border.all(color: color.withValues(alpha: 0.28)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          icon,
          const SizedBox(width: AppSpacing.xs),
          Text(
            label,
            style: TextStyle(
              color: color,
              fontSize: size - 3,
              fontWeight: FontWeight.w600,
              height: 1.1,
            ),
          ),
        ],
      ),
    );
  }
}

class NChatClanTag extends StatelessWidget {
  final String tag;
  final double size;

  const NChatClanTag({super.key, required this.tag, this.size = 11});

  @override
  Widget build(BuildContext context) {
    if (tag.isEmpty) return const SizedBox.shrink();
    final color = context.appColors.accent;
    return Semantics(
      label: 'Clan $tag',
      child: Container(
        padding: EdgeInsets.symmetric(
          horizontal: size * 0.45,
          vertical: size * 0.12,
        ),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(size * 0.45),
          border: Border.all(color: color.withValues(alpha: 0.35)),
        ),
        child: Text(
          tag,
          maxLines: 1,
          style: TextStyle(
            color: color,
            fontSize: size,
            fontWeight: FontWeight.w700,
            letterSpacing: 0.6,
            height: 1.2,
          ),
        ),
      ),
    );
  }
}

/// The identity markers shown after a display name, always in the same
/// order: verified, account role, level, clan tag.
class NChatIdentityBadges extends StatelessWidget {
  final bool verified;
  final String role;
  final String subscriberRole;
  final List<String> subscriberBadgeIds;
  final int level;
  final String clanTag;
  final double size;

  const NChatIdentityBadges({
    super.key,
    this.verified = false,
    this.role = '',
    this.subscriberRole = '',
    this.subscriberBadgeIds = const [],
    this.level = 0,
    this.clanTag = '',
    this.size = 12,
  });

  static bool hasAny({
    bool verified = false,
    String role = '',
    String subscriberRole = '',
    List<String> subscriberBadgeIds = const [],
    int level = 0,
    String clanTag = '',
  }) =>
      verified ||
      NChatRoleBadge.hasBadge(role) ||
      subscriberRole.isNotEmpty ||
      subscriberBadgeIds.isNotEmpty ||
      level > 0 ||
      clanTag.isNotEmpty;

  @override
  Widget build(BuildContext context) {
    final items = <Widget>[
      if (verified) NChatVerifiedBadge(size: size + 2),
      if (NChatRoleBadge.hasBadge(role)) NChatRoleBadge(role: role, size: size),
      if (subscriberRole.isNotEmpty)
        NChatSubscriberBadge(role: subscriberRole, size: size),
      for (final id in subscriberBadgeIds)
        NChatSubscriptionBenefitBadge(id: id, size: size),
      if (level > 0) NChatLevelBadge(level: level, size: size + 4),
      if (clanTag.isNotEmpty) NChatClanTag(tag: clanTag, size: size - 1),
    ];
    if (items.isEmpty) return const SizedBox.shrink();
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < items.length; i++) ...[
          if (i > 0) const SizedBox(width: AppSpacing.xs),
          items[i],
        ],
      ],
    );
  }
}

class NChatLevelBadge extends StatelessWidget {
  final int level;
  final double size;

  const NChatLevelBadge({super.key, required this.level, this.size = 18});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: NChatTokens.accent.withValues(alpha: 0.16),
        shape: BoxShape.circle,
        border: Border.all(
          color: NChatTokens.accent.withValues(alpha: 0.4),
          width: 1,
        ),
      ),
      child: Center(
        child: Text(
          '$level',
          style: TextStyle(
            color: NChatTokens.accent,
            fontSize: size * 0.55,
            fontWeight: FontWeight.bold,
            height: 1.0,
          ),
        ),
      ),
    );
  }
}
