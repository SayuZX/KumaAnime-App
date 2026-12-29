import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/auth/models/user_badge.dart';
import 'package:kumaanime/features/content/tracking/tracking.dart' show NovaContentLibraryPage;
import 'package:kumaanime/core/social/rankSystem.dart';
import 'package:kumaanime/core/social/socialService.dart';
import 'package:kumaanime/core/social/userFields.dart';
import 'package:kumaanime/core/social/userProfile.dart';
import 'package:kumaanime/core/social/xpService.dart';
import 'package:kumaanime/ui/android/pages/messages/nchatBadge.dart';
import 'package:kumaanime/ui/models/widgets/badges/badge_chip.dart';
import 'package:kumaanime/ui/models/widgets/profile/profileAppearance.dart';

import 'actions.dart';
import 'content.dart';
import 'repository.dart';
import 'wishlist.dart';

export 'package:kumaanime/core/social/userFields.dart' show profileDate;

class ProfileActivity extends StatefulWidget {
  const ProfileActivity({super.key, required this.document});
  final ProfileData document;
  @override
  State<ProfileActivity> createState() => _ProfileActivityState();
}

class _ProfileActivityState extends State<ProfileActivity> {
  Timer? _expiry;
  @override
  void dispose() {
    _expiry?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    _expiry?.cancel();
    final data = UserRead.nested(widget.document, 'liveActivity');
    if (data.isEmpty || widget.document['shareActivity'] == false ||
        UserRead.nested(widget.document, 'nchatPrefs')['presence'] == 'offline')
      return const SizedBox.shrink();
    final loc = AppLocalizations.of(context);
    final now = DateTime.now().millisecondsSinceEpoch;
    int? earliest;
    final rows = <Widget>[];
    for (final (key, icon, label) in [
      ('watching', AppIcons.tv01, loc.spWatching),
      ('reading', AppIcons.bookmark01, loc.trackingReading),
      ('listening', AppIcons.headphones, loc.spListening),
      ('world', AppIcons.gameController03, loc.spPlaying),
    ]) {
      final item = UserRead.nested(data, key);
      final until = UserRead.integer(item, 'until');
      final title = UserRead.str(item, 'title');
      if (title.isEmpty || until <= now) continue;
      if (earliest == null || until < earliest) earliest = until;
      rows.add(FluentTile(icon: icon, title: title, description: label));
    }
    if (earliest == null) return const SizedBox.shrink();
    if (TickerMode.valuesOf(context).enabled) {
      _expiry = Timer(Duration(milliseconds: earliest - now), () {
        if (mounted) setState(() {});
      });
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FluentOverline(loc.spMyActivity, padding: _sectionInsets),
        FluentTileGroup(margin: EdgeInsets.zero, children: rows),
      ],
    );
  }
}

const _sectionInsets = EdgeInsets.only(
  top: AppSpacing.lg,
  bottom: AppSpacing.sm,
);

class ProfileOverview extends StatelessWidget {
  const ProfileOverview({
    super.key,
    required this.repo,
    required this.document,
    required this.profile,
    required this.showFavorites,
    this.hasAccountTools = false,
    this.ownerRole,
    this.createdAt,
    this.onRank,
  });
  final ProfileRepository repo;
  final ProfileData document;
  final UserProfile profile;
  final bool showFavorites, hasAccountTools;
  final String? ownerRole;
  final DateTime? createdAt;
  final VoidCallback? onRank;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final created = createdAt ?? profileDate(document['createdAt']);
    final joined = profileDate(
      document['nchatJoinedAt'] ?? document['joinedAt'],
    );
    final date = DateFormat.yMMMd(loc.localeName);
    final rawConnections = document['connections'];
    final connections =
        !hasAccountTools && profile.showSocialLinks && rawConnections is List
        ? rawConnections
              .whereType<Map>()
              .map(ProfileConnection.fromMap)
              .toList()
        : const <ProfileConnection>[];
    final roles = {
      for (final role in [
        ...UserRead.strList(document, const ['roles']),
        if (ownerRole != null && ownerRole!.isNotEmpty)
          ownerRole!
        else if (document['role'] != null)
          profile.role,
      ])
        if (role.trim().isNotEmpty) role.trim().toLowerCase(),
    };
    final subscriber = nchatSubscriberRoleFrom(document);
    final badges = <String, String>{};
    void addBadge(String id, String name) {
      final key = id.trim().toLowerCase();
      if (key.isEmpty || roles.contains(key)) return;
      badges[key] = name;
    }

    for (final id in [profile.badge, ...profile.badges]) {
      final badge = UserBadge.fromString(id.toUpperCase());
      addBadge(id, badge?.displayLabel ?? id.replaceAll('_', ' '));
    }
    if ((repo.self || hasAccountTools || document['achievementsVisible'] == true) &&
        created != null) {
      for (final badge in RankSystem.earnedBadges(
        ageDays: DateTime.now().difference(created).inDays,
        granted: profile.badges.toSet(),
      )) {
        addBadge(badge.id, badge.label(loc));
      }
    }
    final benefits = nchatSubscriberBadgeIdsFrom(document);
    final showSubscription =
        subscriber.isNotEmpty && !benefits.contains(subscriber.toUpperCase());
    for (final id in benefits) {
      addBadge(id, RankSystem.subscriptionBadge(id).name);
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (profile.bio.isNotEmpty) ...[
          FluentOverline(loc.msgProfileAbout, padding: _sectionInsets),
          ProfileBio(text: profile.bio),
        ],
        ProfileSocialLinks(profile: profile),
        if (document['xp'] is num || document['level'] is num)
          _LevelProgress(document: document),
        if (showFavorites)
          ProfileFavorites(repo: repo, revision: document['socialRevision']),
        ProfileActivity(document: document),
        if (repo.self && repo.current)
          FluentTile(
            icon: AppIcons.clock01,
            title: loc.nciHistory,
            description: '${loc.trackingWatched} · ${loc.trackingRead}',
            trailing: const AppIcon(AppIcons.arrowRight01, size: AppIconSize.sm),
            onTap: () => Navigator.of(context).push<void>(
              MaterialPageRoute(
                builder: (_) => ProfileSession(
                  repo: repo,
                  child: const NovaContentLibraryPage.history(),
                ),
              ),
            ),
          ),
        if (roles.isNotEmpty || showSubscription) ...[
          FluentOverline(loc.ncRoles, padding: _sectionInsets),
          Wrap(
            spacing: AppSpacing.md,
            runSpacing: AppSpacing.sm,
            children: [
              for (final role in roles)
                _Marker(
                  label: nchatRoleLabel(role),
                  icon: NChatRoleBadge.hasBadge(role)
                      ? NChatRoleBadge(role: role)
                      : const AppIcon(
                          AppIcons.userCircle,
                          size: AppIconSize.sm,
                        ),
                ),
              if (showSubscription)
                _Marker(
                  label: RankSystem.subscriptionBadge(subscriber).name,
                  icon: NChatSubscriberBadge(role: subscriber),
                ),
            ],
          ),
        ],
        if (badges.isNotEmpty)
          _Badges(badges: badges, benefits: benefits)
        else if (hasAccountTools) ...[
          FluentOverline(loc.accountBadge, padding: _sectionInsets),
          Text(
            loc.profileBoardEmpty,
            style: context.appColors.typography.bodySub,
          ),
        ],
        if (onRank != null)
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton.icon(
              style: TextButton.styleFrom(
                minimumSize: const Size.square(AppSpacing.touchTarget),
                padding: EdgeInsets.zero,
              ),
              icon: const AppIcon(AppIcons.star, size: AppIconSize.sm),
              label: Text(loc.accountRankEntry),
              onPressed: onRank,
            ),
          ),
        if (created != null || joined != null) ...[
          FluentOverline(loc.profileMemberSince, padding: _sectionInsets),
          Wrap(
            spacing: AppSpacing.lg,
            runSpacing: AppSpacing.sm,
            children: [
              if (created != null)
                _Marker(
                  icon: const AppIcon(
                    AppIcons.calendar03,
                    size: AppIconSize.sm,
                  ),
                  label: date.format(created.toLocal()),
                ),
              if (joined != null && joined != created)
                _Marker(
                  icon: const AppIcon(AppIcons.message01, size: AppIconSize.sm),
                  label: 'NChat · ${date.format(joined.toLocal())}',
                ),
            ],
          ),
        ],
        if (connections.isNotEmpty) ...[
          FluentOverline(loc.profileConnections, padding: _sectionInsets),
          AppSurface(
            border: false,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final connection in connections)
                  FluentTile(
                    icon: connection.verified
                        ? AppIcons.checkmarkBadge01
                        : AppIcons.link02,
                    title: connection.label,
                    description: connection.type,
                    onTap: connection.url.isEmpty
                        ? null
                        : () => openProfileUrl(context, connection.url),
                  ),
              ],
            ),
          ),
        ],
        if (!hasAccountTools)
          Padding(
            padding: const EdgeInsets.only(top: AppSpacing.lg),
            child: FluentTileGroup(
              margin: EdgeInsets.zero,
              children: [
                if (repo.self && profile.username.isNotEmpty)
                  FluentTile(
                    icon: AppIcons.at,
                    title: loc.ncCopyUsername,
                    description: '@${profile.username}',
                    onTap: () => copyProfileValue(context, profile.username),
                  ),
                if (repo.self)
                  FluentTile(
                    icon: AppIcons.link02,
                    title: loc.spLink,
                    onTap: () => copyProfileValue(
                      context,
                      novaProfileLink(repo.uid).toString(),
                    ),
                  ),
                FluentTile(
                  icon: AppIcons.userCircle,
                  title: loc.accountUid,
                  description: repo.uid,
                  trailing: const AppIcon(
                    AppIcons.copy01,
                    size: AppIconSize.sm,
                  ),
                  onTap: () => copyProfileValue(context, repo.uid),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

class _LevelProgress extends StatelessWidget {
  const _LevelProgress({required this.document});
  final ProfileData document;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final type = context.appColors.typography;
    final service = XpService.instance;
    final xp = UserRead.integer(document, 'xp', -1);
    if (xp < 0 && document['level'] is! num) return const SizedBox.shrink();
    final level = xp >= 0
        ? service.calculateLevel(xp)
        : UserRead.integer(document, 'level');
    return Padding(
      padding: const EdgeInsets.only(top: AppSpacing.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: AppSpacing.sm,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(loc.ncLevel(level), style: type.bodyStrong),
              if (xp >= 0)
                Text(
                  loc.ncXpProgress(xp, service.getXpForLevel(level + 1)),
                  style: type.caption,
                ),
            ],
          ),
          if (xp >= 0) ...[
            const SizedBox(height: AppSpacing.sm),
            FluentProgressBar(value: service.getLevelProgress(xp), height: 6),
          ],
        ],
      ),
    );
  }
}

class _Marker extends StatelessWidget {
  const _Marker({required this.icon, required this.label});
  final Widget icon;
  final String label;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      ExcludeSemantics(child: icon),
      const SizedBox(width: AppSpacing.itemTight),
      Flexible(child: Text(label, style: context.appColors.typography.body)),
    ],
  );
}

class _Badges extends StatefulWidget {
  const _Badges({required this.badges, required this.benefits});
  final Map<String, String> badges;
  final List<String> benefits;

  @override
  State<_Badges> createState() => _BadgesState();
}

class _BadgesState extends State<_Badges> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final badges = widget.badges;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FluentOverline(loc.accountBadge, padding: _sectionInsets),
        Wrap(
          spacing: AppSpacing.md,
          runSpacing: AppSpacing.sm,
          children: [
            for (final badge in badges.entries.take(
              _expanded ? badges.length : 3,
            ))
              _Marker(
                label: badge.value,
                icon: switch (UserBadge.fromString(badge.key.toUpperCase())) {
                  final earned? => BadgeChip(badge: earned, showLabel: false),
                  _ when widget.benefits.contains(badge.key.toUpperCase()) =>
                    NChatSubscriptionBenefitBadge(id: badge.key),
                  _ => AppIcon(
                    AppIcons.award01,
                    size: AppIconSize.sm,
                    color: context.appColors.warning,
                  ),
                },
              ),
          ],
        ),
        if (badges.length > 3)
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: Semantics(
              expanded: _expanded,
              child: TextButton(
                style: TextButton.styleFrom(
                  minimumSize: const Size.square(AppSpacing.touchTarget),
                  padding: EdgeInsets.zero,
                ),
                onPressed: () => setState(() => _expanded = !_expanded),
                child: Text(
                  _expanded
                      ? loc.showLess
                      : '${loc.showMore} (+${badges.length - 3})',
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class ProfileBio extends StatefulWidget {
  const ProfileBio({super.key, required this.text});
  final String text;
  @override
  State<ProfileBio> createState() => _ProfileBioState();
}

class _ProfileBioState extends State<ProfileBio> {
  static final _link = RegExp(r'https://[^\s]+');
  static final _bullet = RegExp(r'^\s*[-*•]\s+', multiLine: true);
  final _links = <String, TapGestureRecognizer>{};

  @override
  void didUpdateWidget(ProfileBio oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.text != widget.text) _clear();
  }

  void _clear() {
    for (final link in _links.values) {
      link.dispose();
    }
    _links.clear();
  }

  @override
  void dispose() {
    _clear();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final spans = <InlineSpan>[];
    final text = widget.text.replaceAll(_bullet, '• ');
    var offset = 0;
    for (final match in _link.allMatches(text)) {
      if (match.start > offset)
        spans.add(TextSpan(text: text.substring(offset, match.start)));
      final url = match.group(0)!;
      final recognizer = _links.putIfAbsent(
        url,
        () =>
            TapGestureRecognizer()..onTap = () => openProfileUrl(context, url),
      );
      spans.add(
        TextSpan(
          text: url,
          recognizer: recognizer,
          style: TextStyle(
            color: context.appColors.accent,
            decoration: TextDecoration.underline,
          ),
        ),
      );
      offset = match.end;
    }
    if (offset < text.length) spans.add(TextSpan(text: text.substring(offset)));
    return Text.rich(
      TextSpan(children: spans),
      style: context.appColors.typography.body,
    );
  }
}
