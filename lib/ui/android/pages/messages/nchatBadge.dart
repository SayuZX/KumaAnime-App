import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/database/nova_store.dart';
import 'package:kumaanime/features/badges/badges.dart';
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

/// Account roles come from membership metadata, never cosmetic ownership.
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

class NChatVerifiedBadge extends StatelessWidget {
  final double size;

  const NChatVerifiedBadge({super.key, this.size = 18});

  @override
  Widget build(BuildContext context) => Semantics(
    label: AppLocalizations.of(context).ncVerifiedTooltip,
    excludeSemantics: true,
    child: NovaBadge(id: 'nova_profile_verified', size: size),
  );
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
          overflow: TextOverflow.ellipsis,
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

/// The badge strip shrink-wraps its actual contents. The name takes all
/// unused space, including when a private profile has no visible badges.
class NovaIdentityName extends StatelessWidget {
  const NovaIdentityName({
    super.key,
    required this.uid,
    required this.child,
    this.verified = false,
    this.clanTag = '',
    this.size = 18,
    this.reveal = false,
  });

  final String? uid;
  final Widget child;
  final bool verified, reveal;
  final String clanTag;
  final double size;

  @override
  Widget build(BuildContext context) {
    final id = uid ?? '';
    if (id.isEmpty && !verified && clanTag.isEmpty) return child;
    return LayoutBuilder(
      builder: (context, box) {
        final showTag = clanTag.isNotEmpty && box.maxWidth >= 124;
        final budget = box.maxWidth * (showTag ? .29 : .48);
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(child: child),
            if ((id.isNotEmpty || verified) && budget >= size + AppSpacing.xs)
              ConstrainedBox(
                constraints: BoxConstraints(maxWidth: budget),
                child: Padding(
                  padding: const EdgeInsetsDirectional.only(start: AppSpacing.xs),
                  child: id.isEmpty
                      ? NChatVerifiedBadge(size: size)
                      : NovaBadgeRow(
                          uid: id,
                          verified: verified,
                          size: size,
                          reveal: reveal,
                        ),
                ),
              ),
            if (showTag)
              ConstrainedBox(
                constraints: BoxConstraints(maxWidth: box.maxWidth * .25),
                child: Padding(
                  padding: const EdgeInsetsDirectional.only(start: AppSpacing.xs),
                  child: NChatClanTag(tag: clanTag),
                ),
              ),
          ],
        );
      },
    );
  }
}
