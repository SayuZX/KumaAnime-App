import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/database/nova_store.dart';
import 'package:kumaanime/core/design_system/design_system.dart';
import 'package:kumaanime/core/social/socialService.dart';
import 'package:kumaanime/core/social/userFields.dart';
import 'package:kumaanime/core/social/userProfile.dart';
import 'package:kumaanime/ui/models/widgets/profile/profileAppearance.dart';

import 'actions.dart';
import 'content.dart';
import 'repository.dart';
import 'wishlist.dart';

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
    if (data.isEmpty || widget.document['shareActivity'] == false)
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
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.md),
      child: FluentTileGroup(margin: EdgeInsets.zero, children: rows),
    );
  }
}

class ProfileOverview extends StatelessWidget {
  const ProfileOverview({
    super.key,
    required this.repo,
    required this.document,
    required this.profile,
    required this.showFavorites,
  });
  final ProfileRepository repo;
  final ProfileData document;
  final UserProfile profile;
  final bool showFavorites;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final created = profileDate(document['createdAt']);
    final joined = profileDate(
      document['nchatJoinedAt'] ?? document['joinedAt'],
    );
    final date = DateFormat.yMMMd(loc.localeName);
    final connections = profile.showSocialLinks
        ? (document['connections'] as List? ?? const [])
              .whereType<Map>()
              .map(ProfileConnection.fromMap)
              .toList()
        : const <ProfileConnection>[];
    final badges = {
      ...profile.badges,
      if (profile.badge.isNotEmpty) profile.badge,
    };
    final roles = {
      ...UserRead.strList(document, const ['roles']),
      if (document['role'] != null) profile.role,
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ProfileActivity(document: document),
        NovaProfileCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (profile.bio.isNotEmpty) ...[
                FluentOverline(loc.msgProfileAbout, padding: EdgeInsets.zero),
                const SizedBox(height: AppSpacing.sm),
                ProfileBio(text: profile.bio),
                const Divider(),
              ],
              FluentTile(
                icon: AppIcons.userCircle,
                title: repo.uid,
                description: loc.accountUid,
                trailing: const AppIcon(AppIcons.copy01, size: AppIconSize.sm),
                onTap: () => copyProfileValue(context, repo.uid),
              ),
              if (created != null)
                FluentTile(
                  icon: AppIcons.calendar03,
                  title: date.format(created.toLocal()),
                  description: loc.profileMemberSince,
                ),
              if (joined != null && joined != created)
                FluentTile(
                  icon: AppIcons.message01,
                  title: date.format(joined.toLocal()),
                  description: loc.ncMemberSince,
                ),
              if (roles.isNotEmpty) ...[
                FluentOverline(loc.ncRoles, padding: EdgeInsets.zero),
                Wrap(
                  spacing: AppSpacing.xs,
                  runSpacing: AppSpacing.xs,
                  children: [for (final role in roles) FluentPill(label: role)],
                ),
              ],
              if (badges.isNotEmpty) ...[
                FluentOverline(loc.accountBadge),
                Wrap(
                  spacing: AppSpacing.xs,
                  runSpacing: AppSpacing.xs,
                  children: [
                    for (final badge in badges) FluentPill(label: badge),
                  ],
                ),
              ],
            ],
          ),
        ),
        if (connections.isNotEmpty ||
            profile.visibleSocialLinks.isNotEmpty) ...[
          FluentOverline(loc.profileConnections),
          NovaProfileCard(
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
                ProfileSocialLinks(profile: profile),
              ],
            ),
          ),
        ],
        if (showFavorites)
          ProfileFavorites(repo: repo, revision: document['socialRevision']),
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
