part of 'center.dart';

class ModeratorDossier extends StatefulWidget {
  const ModeratorDossier({
    super.key,
    required this.repository,
    required this.targetUid,
    this.section,
  });
  final ModerationRepository repository;
  final String targetUid;
  final String? section;

  @override
  State<ModeratorDossier> createState() => _ModeratorDossierState();
}

class _ModeratorDossierState extends State<ModeratorDossier> {
  late String _tab = widget.section ?? 'overview';

  @override
  void didUpdateWidget(ModeratorDossier oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.section != oldWidget.section ||
        widget.targetUid != oldWidget.targetUid) {
      _tab = widget.section ?? 'overview';
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final labels = {
      'overview': l.overview,
      'history': l.modLabel('violationHistory'),
      'restrictions': l.restrictionHistory,
      'appeals': l.appealHistory,
    };
    return _LiveView(
      repository: widget.repository,
      action: 'dossier',
      title: l.modLabel('standing'),
      fields: {'targetUid': widget.targetUid},
      header: NovaTabBar<String>(
        values: labels.keys.toList(growable: false),
        selected: _tab,
        labelOf: (tab) => labels[tab]!,
        onChanged: (value) => setState(() => _tab = value),
      ),
      builder: (context, feed, data) {
        final user = data['user'] as ModRow;
        if (user['uid'] != widget.targetUid) {
          return feed.list(
            feedback: NovaFeedback(message: l.reqDenied, error: true),
          );
        }
        final violations = (data['violations'] as List).cast<ModRow>();
        final overview = _tab == 'overview';
        final current = <ModRow>[];
        final past = <ModRow>[];
        for (final row in violations) {
          if (_tab == 'restrictions' && (row['features'] as List).isEmpty)
            continue;
          if (_tab == 'appeals' && row['appeal'] == null) continue;
          if (row['status'] == 'active') {
            current.add(row);
          } else if (!overview) {
            past.add(row);
          }
        }
        final active = current.length;
        return feed.list(
          section: _tab,
          count: active + past.length,
          footer: overview
              ? _AccountTools(repository: widget.repository, user: user)
              : null,
          intro: overview
              ? _AccountSummary(repository: widget.repository, data: data)
              : _SectionLabel('${_memberName(user)} · ${widget.targetUid}'),
          item: (i) {
            final row = i < active ? current[i] : past[i - active];
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (!overview && i == 0 && active > 0)
                  _SectionLabel(l.modLabel('violations')),
                if (!overview && i == active)
                  _SectionLabel(l.modLabel('previous')),
                _CaseRow(feed: feed, row: row, queue: 'violations'),
              ],
            );
          },
        );
      },
    );
  }
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel(this.title);
  final String title;

  @override
  Widget build(BuildContext context) => Semantics(
    header: true,
    child: Padding(
      padding: const EdgeInsets.only(top: AppSpacing.lg, bottom: AppSpacing.xs),
      child: Text(title, style: context.appColors.typography.bodyStrong),
    ),
  );
}

class _AccountSummary extends StatelessWidget {
  const _AccountSummary({required this.repository, required this.data});
  final ModerationRepository repository;
  final ModRow data;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final type = context.appColors.typography;
    final user = data['user'] as ModRow;
    final uid = user['uid'] as String;
    final level = nchatStandingFrom(data['standing']);
    final canAct = user['canAct'] == true && uid != repository.owner;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: AppSpacing.sm),
        AppSurface(
          padding: AppSpacing.cardInsets,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: AppSpacing.sm,
            children: [
              Text(_memberName(user), style: type.title),
              SelectableText('${l.ahUid} · $uid', style: type.bodySub),
              Text(
                [
                  if (user['role'] case final String role when role.isNotEmpty)
                    '${l.roleName}: ${l.role(role)}',
                  if (user['createdAt'] case final int joined)
                    '${l.joined}: ${_date(context, joined)}',
                ].join('\n'),
                style: type.caption,
              ),
              Divider(height: 1, color: context.appColors.divider),
              Semantics(
                liveRegion: true,
                child: Text(standingLabel(l, level), style: type.bodyStrong),
              ),
              NChatStandingTrack(
                standing: level,
                labels: [
                  for (final step in NChatStanding.values)
                    standingLabel(l, step),
                ],
              ),
              _Info(
                l.modLabel('restrictions'),
                _features(l, data['restricted']),
              ),
              if (canAct)
                AppButton.primary(
                  key: const ValueKey('dossier.violation'),
                  label: l.modLabel('violation'),
                  onPressed: () => openModerationAction(
                    context,
                    repository,
                    targetUid: uid,
                    operation: 'violation',
                  ),
                  expand: true,
                  icon: AppIcons.add01,
                ),
            ],
          ),
        ),
        _SectionLabel(l.modLabel('violations')),
      ],
    );
  }
}

class _AccountTools extends StatelessWidget {
  const _AccountTools({required this.repository, required this.user});
  final ModerationRepository repository;
  final ModRow user;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final uid = user['uid'] as String;
    void view(String queue) {
      NChatRoutes.push<void>(
        context,
        queue == 'reports'
            ? ModeratorReports(repository: repository, targetUid: uid)
            : _Work(repository: repository, initial: queue, targetUid: uid),
      );
    }

    return HubSection(
      title: l.modLabel('tools'),
      children: [
        if (user['canAct'] == true && uid != repository.owner)
          for (final (key, icon) in const [
            ('warning', AppIcons.flag02),
            ('timeout', AppIcons.timer01),
            ('restriction', AppIcons.userLock01),
            ('note', AppIcons.stickyNote01),
            ('requestSuspension', AppIcons.userBlock01),
          ])
            HubRow(
              icon: icon,
              title: l.modLabel(key),
              onTap: () => openModerationAction(
                context,
                repository,
                targetUid: uid,
                operation: key,
              ),
            ),
        for (final key in ['reports', 'history', 'notes'])
          HubRow(
            icon: _queueIcons[key]!,
            title: l.modLabel(key),
            onTap: () => view(key),
          ),
      ],
    );
  }
}

String _date(BuildContext context, int ms) =>
    standingDate(context, DateTime.fromMillisecondsSinceEpoch(ms));

String _features(AppLocalizations l, List<dynamic> features) => features.isEmpty
    ? l.noRestrictions
    : features.cast<String>().map(l.modLabel).join(' · ');

class _Info extends StatelessWidget {
  const _Info(this.label, this.value, {this.selectable = false});
  final String label, value;
  final bool selectable;

  @override
  Widget build(BuildContext context) {
    final type = context.appColors.typography;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(label, style: type.caption),
        if (selectable)
          SelectableText(value, style: type.body)
        else
          Text(value, style: type.body),
      ],
    );
  }
}
