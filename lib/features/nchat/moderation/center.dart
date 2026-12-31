import 'dart:async';

import 'package:flutter/foundation.dart' show mapEquals;
import 'package:kumaanime/core/messages/nchatModels.dart';
import 'package:kumaanime/core/monetization/novaFunctions.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatChrome.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatRoutes.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatTokens.dart';
import 'package:material_ui/material_ui.dart';

import '../settings/navigation/components.dart';
import '../standing/presentation.dart';
import 'policy.dart';
import 'repository.dart';
import 'tools.dart';

part 'center_live.dart';
part 'center_dossier.dart';
part 'center_cases.dart';
part 'center_decision.dart';

extension _CenterCopy on AppLocalizations {
  bool get _id => localeName == 'id';
  String get standingManagement =>
      _id ? 'Kelola status akun' : 'Account Standing Management';
  String get joined => _id ? 'Bergabung' : 'Joined';
  String get overview => _id ? 'Ringkasan' : 'Overview';
  String get restrictionHistory =>
      _id ? 'Riwayat pembatasan' : 'Restriction history';
  String get appealHistory => _id ? 'Riwayat banding' : 'Appeal history';
  String get noRestrictions =>
      _id ? 'Tidak ada fitur yang dibatasi' : 'No features restricted';
  String get reportId => _id ? 'ID laporan' : 'Report ID';
  String get reviewedBy => _id ? 'Ditinjau oleh' : 'Reviewed by';
  String get revokedBy => _id ? 'Dicabut oleh' : 'Revoked by';
  String get revokeReason =>
      _id ? 'Alasan pencabutan' : 'Reason for revocation';
  String get earlierPage => _id ? 'Halaman sebelumnya' : 'Previous page';
  String get created => _id ? 'Dibuat' : 'Created';
  String get allReports => _id ? 'Semua' : 'All';
  String get caseStatus => _id ? 'Status kasus' : 'Case status';
  String get caseAction => _id ? 'Tindakan' : 'Action';
  String get requestedBy => _id ? 'Diajukan oleh' : 'Requested by';
  String get evidenceUnavailable => _id
      ? 'Bukti laporan tidak tersedia.'
      : 'The reported evidence is unavailable.';
  String get onlyAdmin => _id
      ? 'Hanya administrator yang dapat memutuskan permohonan ini.'
      : 'Only an administrator can decide this request.';
  String get unavailableCase => _id
      ? 'Kasus ini sudah berubah. Kembali dan periksa antrean terbaru.'
      : 'This case has changed. Go back to check the updated queue.';
  String get memberSearchHint => _id ? 'Cari pengguna' : 'Find a user';
  String get actionLog => _id ? 'Aktivitas moderator' : 'Moderator activity';
  String get internalNote => _id ? 'Catatan internal' : 'Internal note';
  String get applicant => _id ? 'Pemohon' : 'Applicant';
  String get roleName => _id ? 'Peran' : 'Role';
  String role(String value) => switch (value) {
    'user' || 'member' => modLabel('member'),
    'admin' || 'administrator' => 'Administrator',
    'moderator' => modLabel('moderator'),
    'owner' => _id ? 'Pemilik' : 'Owner',
    'developer' => _id ? 'Pengembang' : 'Developer',
    'founder' => _id ? 'Pendiri' : 'Founder',
    _ => value,
  };
}

const _reportQueues = [
  'pending',
  'under_review',
  'mine',
  'resolved',
  'dismissed',
  'escalated',
];

const _queueIcons = {
  'users': AppIcons.userMultiple,
  'reports': AppIcons.flag02,
  'violations': AppIcons.alertCircle,
  'restrictions': AppIcons.userLock01,
  'appeals': AppIcons.userQuestion01,
  'suspensions': AppIcons.userBlock01,
  'history': AppIcons.workHistory,
  'notes': AppIcons.stickyNote01,
  'statistics': AppIcons.chartBarLine,
  'pending': AppIcons.inbox,
  'under_review': AppIcons.clock01,
  'mine': AppIcons.userCheck01,
  'resolved': AppIcons.checkmarkCircle01,
  'dismissed': AppIcons.archive,
  'escalated': AppIcons.arrowUpRight01,
};

class ModeratorCenter extends StatelessWidget {
  const ModeratorCenter({super.key, required this.repository});
  final ModerationRepository repository;

  @override
  Widget build(BuildContext context) => _Dashboard(repository: repository);
}

class _Dashboard extends StatelessWidget {
  const _Dashboard({required this.repository, this.stats = false});
  final ModerationRepository repository;
  final bool stats;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final type = context.appColors.typography;
    void open(String queue) {
      final page = switch (queue) {
        'statistics' => _Dashboard(repository: repository, stats: true),
        'users' || 'standing' => _UserDirectory(repository, queue),
        'reports' => ModeratorReports(repository: repository),
        _ => _Work(repository: repository, initial: queue),
      };
      NChatRoutes.push<void>(context, page);
    }

    return _LiveView(
      repository: repository,
      action: 'dashboard',
      title: l.modLabel(stats ? 'statistics' : 'center'),
      builder: (context, feed, data) {
        final counts = data['counts'] as ModRow;
        HubRow row(String queue) => HubRow(
          key: ValueKey('queue.$queue'),
          icon: _queueIcons[queue]!,
          title: l.modLabel(queue),
          onTap: () => open(queue),
          trailing: counts[queue] == null
              ? null
              : ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 80),
                  child: Text('${counts[queue]}', style: type.bodyStrong),
                ),
        );
        return feed.hub([
          if (!stats)
            NovaSection(
              title: l.modLabel('dashboard'),
              child: AppSurface(
                child: LayoutBuilder(
                  builder: (context, box) {
                    final scale = MediaQuery.textScalerOf(context).scale(14);
                    final wide = box.maxWidth >= scale * 20;
                    return Wrap(
                      children: [
                        for (final key in ['pending', 'mine', 'escalated'])
                          SizedBox(
                            width: wide ? box.maxWidth / 3 : box.maxWidth,
                            child: Material(
                              color: Colors.transparent,
                              child: InkWell(
                                onTap: () => open(key),
                                child: Padding(
                                  padding: AppSpacing.cardInsetsCompact,
                                  child: Flex(
                                    direction: wide
                                        ? Axis.vertical
                                        : Axis.horizontal,
                                    spacing: AppSpacing.xs,
                                    children: [
                                      Text('${counts[key]}', style: type.title),
                                      if (wide)
                                        Text(
                                          l.modLabel(key),
                                          style: type.caption,
                                          textAlign: TextAlign.center,
                                        )
                                      else
                                        Expanded(
                                          child: Text(
                                            l.modLabel(key),
                                            style: type.body,
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                      ],
                    );
                  },
                ),
              ),
            ),
          HubSection(
            title: stats ? l.modLabel('reports') : l.modLabel('tools'),
            children: stats
                ? [for (final queue in _reportQueues) row(queue)]
                : [row('users'), row('reports'), row('statistics')],
          ),
          HubSection(
            title: l.standingManagement,
            children: [
              if (stats)
                row('users')
              else
                HubRow(
                  icon: AppIcons.shieldUser,
                  title: l.modLabel('viewStanding'),
                  onTap: () => open('standing'),
                ),
              row('violations'),
              row('restrictions'),
              row('appeals'),
              row('suspensions'),
            ],
          ),
          HubSection(
            title: l.actionLog,
            children: [row('history'), row('notes')],
          ),
        ]);
      },
    );
  }
}

class _UserDirectory extends StatefulWidget {
  const _UserDirectory(this.repository, this.titleKey);
  final ModerationRepository repository;
  final String titleKey;

  @override
  State<_UserDirectory> createState() => _UserDirectoryState();
}

class _UserDirectoryState extends State<_UserDirectory> {
  String _query = '';

  void _search(String raw) {
    final value = raw.trim();
    if (value != _query) setState(() => _query = value);
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    return _LiveView(
      repository: widget.repository,
      action: 'users',
      fields: {'query': _query},
      title: l.modLabel(widget.titleKey),
      header: AppFieldLabel(
        label: l.modLabel('search'),
        child: AppSearchField(
          key: const ValueKey('moderator.search'),
          hint: l.memberSearchHint,
          onChanged: _search,
          onSubmitted: _search,
          margin: EdgeInsets.zero,
        ),
      ),
      builder: (context, feed, data) {
        final users = (data['rows'] as List).cast<ModRow>();
        return feed.list(
          count: users.length,
          item: (index) {
            final user = users[index];
            final uid = user['uid'] as String;
            final level = nchatStandingFrom(user['standing']);
            return HubRow(
              key: ValueKey('member.$uid'),
              icon: NChatStandingTrack.iconOf(level),
              title: _memberName(user),
              detail: '$uid\n${standingLabel(l, level)}',
              onTap: () {
                FocusScope.of(context).unfocus();
                NChatRoutes.push<void>(
                  context,
                  ModeratorDossier(
                    repository: widget.repository,
                    targetUid: uid,
                  ),
                );
              },
            );
          },
        );
      },
    );
  }
}

String _memberName(ModRow user) {
  final parts = [
    if (user['displayName'] case final String name when name.isNotEmpty) name,
    if (user['username'] case final String handle when handle.isNotEmpty)
      '@$handle',
  ];
  return parts.isEmpty ? user['uid'] as String : parts.join(' · ');
}
