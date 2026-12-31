part of 'center.dart';

class ModeratorReports extends StatelessWidget {
  const ModeratorReports({super.key, required this.repository, this.targetUid});
  final ModerationRepository repository;
  final String? targetUid;

  @override
  Widget build(BuildContext context) => _Work(
    repository: repository,
    initial: targetUid == null ? 'pending' : 'reports',
    targetUid: targetUid,
  );
}

class _Work extends StatefulWidget {
  const _Work({
    required this.repository,
    required this.initial,
    this.targetUid,
  });
  final ModerationRepository repository;
  final String initial;
  final String? targetUid;

  @override
  State<_Work> createState() => _WorkState();
}

class _WorkState extends State<_Work> {
  late String _queue = widget.initial;
  final _pages = <String>[];

  void _select(String queue) {
    if (queue == _queue && _pages.isEmpty) return;
    setState(() {
      _pages.clear();
      _queue = queue;
    });
  }

  @override
  void didUpdateWidget(_Work oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.targetUid != oldWidget.targetUid ||
        widget.repository != oldWidget.repository) {
      _queue = widget.initial;
      _pages.clear();
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final reports = _isReport(_queue);
    final target = widget.targetUid;
    return _LiveView(
      repository: widget.repository,
      action: 'work',
      fields: {
        'queue': _queue,
        'targetUid': ?target,
        'cursor': ?_pages.lastOrNull,
      },
      title: l.modLabel(reports ? 'reports' : _queue),
      header: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (target != null)
            Text(
              '${l.ahUid} · $target',
              style: context.appColors.typography.bodySub,
            ),
          if (reports)
            NovaTabBar<String>(
              values: [if (target != null) 'reports', ..._reportQueues],
              selected: _queue,
              labelOf: (queue) =>
                  queue == 'reports' ? l.allReports : l.modLabel(queue),
              onChanged: _select,
            ),
          if (_pages.isNotEmpty)
            AppButton.text(
              icon: AppIcons.previous,
              label: l.earlierPage,
              expand: true,
              onPressed: () => setState(() => _pages.removeLast()),
            ),
        ],
      ),
      builder: (context, feed, data) {
        final rows = (data['rows'] as List).cast<ModRow>();
        final next = data['next'] as String?;
        return feed.list(
          count: rows.length,
          item: (i) => _CaseRow(
            feed: feed,
            row: rows[i],
            queue: _queue,
            onClaim: () {
              if (mounted) _select('mine');
            },
          ),
          footer: next == null
              ? null
              : AppButton.secondary(
                  key: const ValueKey('moderator.next'),
                  label: l.reqNextPage,
                  icon: AppIcons.next,
                  expand: true,
                  onPressed: () => setState(() => _pages.add(next)),
                ),
        );
      },
    );
  }
}

bool _isReport(String queue) =>
    queue == 'reports' || _reportQueues.contains(queue);

String _rowKey(ModRow row) => (row['eventId'] ?? row['id']) as String;

String _title(AppLocalizations l, String queue, ModRow row) {
  if (_isReport(queue)) return l.modLabel(row['type']);
  if (row['operation'] == 'note') return l.internalNote;
  if (row['operation'] == 'requestSuspension') return l.modLabel('suspensions');
  if (row['level'] != null)
    return standingLabel(l, nchatStandingFrom(row['level']));
  return l.modLabel(row['operation'] ?? queue);
}

class _CaseRow extends StatelessWidget {
  const _CaseRow({
    required this.feed,
    required this.row,
    required this.queue,
    this.onClaim,
  });
  final _LiveViewState feed;
  final ModRow row;
  final String queue;
  final VoidCallback? onClaim;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final reason = row['reason'] as String? ?? '';
    final id = _rowKey(row);
    final dossier = feed.request.action == 'dossier';
    return HubRow(
      key: ValueKey('case.$id'),
      icon: _isReport(queue) ? AppIcons.flag02 : _queueIcons[queue]!,
      title: [
        _title(l, queue, row),
        if (row['status'] case final String status) l.modLabel(status),
      ].join(' · '),
      detail: [
        if (row['uid'] case final String uid when !dossier && uid.isNotEmpty)
          uid,
        if (reason.isNotEmpty)
          reason.length > 120 ? '${reason.characters.take(120)}…' : reason,
        if (row['features'] case final List features when features.isNotEmpty)
          _features(l, features),
        if (row['appeal'] case {'status': final String status})
          '${l.ncStandingAppeal}: ${l.modLabel(status)}',
        if (row['createdAt'] case final int date) _date(context, date),
        if (row['assignedTo'] case final String user when user.isNotEmpty)
          '${l.modLabel('assigned')}: $user',
      ].join('\n'),
      onTap: () async {
        final result = await NChatRoutes.push<String>(
          context,
          _CaseDetails(
            repository: feed.request.repository,
            action: feed.request.action,
            fields: feed.request.fields,
            id: id,
            queue: queue,
          ),
        );
        if (result == 'claim') onClaim?.call();
      },
    );
  }
}

class _CaseDetails extends StatelessWidget {
  const _CaseDetails({
    required this.repository,
    required this.action,
    required this.fields,
    required this.id,
    required this.queue,
  });
  final ModerationRepository repository;
  final String action, id, queue;
  final ModRow fields;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    return _LiveView(
      repository: repository,
      title: l.modLabel('details'),
      action: action,
      fields: fields,
      builder: (context, feed, data) {
        final rows = data[action == 'dossier' ? 'violations' : 'rows'] as List;
        final row = rows
            .cast<ModRow>()
            .where((item) => _rowKey(item) == id)
            .firstOrNull;
        if (row == null)
          return feed.hub([NovaFeedback(message: l.unavailableCase)]);
        final uid = row['uid'] as String;
        final source = row['source'] as ModRow?;
        final canAct =
            uid.isNotEmpty &&
            uid != repository.owner &&
            row['canAct'] == true &&
            row['canDecide'] == true;
        final report = _isReport(queue);
        final canReview =
            row['canReview'] == true &&
            row['actorUid'] != repository.owner &&
            row['requestedBy'] != repository.owner;
        final choices = <String, String>{
          if (report && row['canClaim'] == true) 'claim': 'decide',
          if (report && row['canDecide'] == true) ...{
            'resolve': 'decide',
            'dismiss': 'decide',
            if (row['status'] != 'escalated' && row['escalated'] != true)
              'escalate': 'decide',
          },
          if (queue == 'suspensions' &&
              data['admin'] == true &&
              row['status'] == 'pending' &&
              uid != repository.owner) ...{
            'suspend': 'suspension',
            'ban': 'suspension',
            'reject': 'suspension',
          },
          if (canReview) ...{'approved': 'review', 'rejected': 'review'},
          if (row['canRevoke'] == true) 'revoke': 'revoke',
        };
        Future<void> onReport(String operation) async {
          final saved = await openModerationAction(
            context,
            repository,
            targetUid: uid,
            operation: operation,
            reportId: row['id'],
            postId: operation == 'removePost'
                ? source!['postId'] as String
                : null,
            preview: source?['text'] as String?,
          );
          if (saved &&
              context.mounted &&
              ModalRoute.isCurrentOf(context) == true) {
            Navigator.pop(context);
          }
        }

        return feed.hub([
          _SectionLabel(_title(l, queue, row)),
          _CaseRecord(row: row),
          if (report && source == null)
            NovaFeedback(
              message: l.evidenceUnavailable,
              icon: AppIcons.informationCircle,
              compact: true,
            ),
          if (queue == 'suspensions' && data['admin'] != true)
            NovaFeedback(
              message: l.onlyAdmin,
              icon: AppIcons.lock,
              compact: true,
            ),
          if (uid.isNotEmpty && action != 'dossier')
            AppButton.secondary(
              key: const ValueKey('case.standing'),
              label: l.modLabel('viewStanding'),
              expand: true,
              icon: AppIcons.shieldUser,
              onPressed: () => NChatRoutes.push<void>(
                context,
                ModeratorDossier(repository: repository, targetUid: uid),
              ),
            ),
          if (report && canAct) ...[
            AppButton.primary(
              key: const ValueKey('case.violation'),
              label: l.modLabel('violation'),
              expand: true,
              icon: AppIcons.add01,
              onPressed: () => onReport('violation'),
            ),
            if (source
                case {
                  'type': 'profile_post' || 'board_post',
                  'postId': final String post,
                }
                when post.isNotEmpty)
              AppButton.subtleDanger(
                label: l.modLabel('removePost'),
                expand: true,
                onPressed: () => onReport('removePost'),
              ),
          ],
          if (choices.isNotEmpty)
            _Decision(feed: feed, choices: choices, id: row['id'], uid: uid),
        ]);
      },
    );
  }
}

class _CaseRecord extends StatelessWidget {
  const _CaseRecord({required this.row});
  final ModRow row;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final violation = row['level'] != null;
    final start = row['createdAt'] as int?;
    final end = row['expiresAt'] as int?;
    final source = row['source'] as ModRow?;
    final appeal = row['appeal'] as ModRow?;
    final duration = !violation || start == null || row['legacy'] == true
        ? l.ncStandingUnknown
        : end == null
        ? l.ncStandingPermanent
        : standingDuration(l, Duration(milliseconds: end - start).inMinutes);
    return AppSurface(
      margin: const EdgeInsets.symmetric(vertical: AppSpacing.md),
      padding: AppSpacing.cardInsets,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: AppSpacing.md,
        children: [
          _Info(l.modLabel('caseId'), row['id'], selectable: true),
          if (row['uid'] case final String uid when uid.isNotEmpty)
            _Info(l.ahUid, uid),
          if (row['reportId'] case final String id) _Info(l.reportId, id),
          if (row['status'] case final String status)
            _Info(l.caseStatus, l.modLabel(status)),
          if (row['operation'] case final String op when violation)
            _Info(l.caseAction, l.modLabel(op)),
          for (final key in ['category', 'severity'])
            if (row[key] case final String value)
              _Info(l.modLabel(key), l.modLabel(value)),
          if (row['reason'] case final String reason when reason.isNotEmpty)
            _Info(l.modLabel('reason'), reason)
          else if (row['legacy'] == true)
            Text(l.ncStandingLegacy),
          if (row['evidence'] case final String evidence
              when evidence.isNotEmpty)
            _Info(l.modLabel('evidence'), evidence),
          if (source != null) ...[
            if (source['text'] case final String text when text.isNotEmpty)
              _Info(l.modLabel('evidence'), text),
            _Info(
              l.modLabel(source['type']),
              [
                if (source['createdAt'] case final int date)
                  _date(context, date),
                if (source['roomId'] case final String room)
                  '${l.modLabel('room')}: $room',
                if (source['messageId'] case final String message)
                  '${l.modLabel('message')}: $message',
                if (source['postId'] case final String post)
                  '${l.modLabel('board')}: $post',
              ].join('\n'),
            ),
          ],
          if (row['features'] case final List features)
            _Info(l.modLabel('features'), _features(l, features)),
          _Info(
            violation ? l.ncStandingIssued : l.created,
            start == null ? l.ncStandingUnknown : _date(context, start),
          ),
          if (violation) ...[
            _Info(l.ncStandingDuration, duration),
            if (end != null) _Info(l.ncStandingEnds, _date(context, end)),
            if (row['endedAt'] case final int ended)
              _Info(l.ncStandingEnded, _date(context, ended)),
          ],
          if (row['actorUid'] case final String actor when actor.isNotEmpty)
            _Info(
              row['operation'] == 'appeal'
                  ? l.applicant
                  : l.modLabel('moderator'),
              actor,
            ),
          if (row['assignedTo'] case final String user when user.isNotEmpty)
            _Info(l.modLabel('assigned'), user),
          if (row['requestedBy'] case final String user when user.isNotEmpty)
            _Info(l.requestedBy, user),
          if (row['decision'] case final String decision
              when decision.isNotEmpty)
            _Info(l.modLabel('decision'), decision),
          if (row['revokedBy'] case final String user) _Info(l.revokedBy, user),
          if (row['revokeReason'] case final String reason)
            _Info(l.revokeReason, reason),
          if (appeal != null) ...[
            Divider(height: 1, color: context.appColors.divider),
            _Info(
              '${l.ncStandingAppeal} · ${l.modLabel(appeal['status'])}',
              appeal['text'],
            ),
            _Info(l.ncStandingSubmitted, _date(context, appeal['submittedAt'])),
            if (appeal['reviewedAt'] case final int date)
              _Info(l.ncStandingReviewed, _date(context, date)),
            if (row['reviewedBy'] case final String reviewer)
              _Info(l.reviewedBy, reviewer),
            if (appeal['reason'] case final String reason)
              _Info(l.ncStandingDecision, reason),
          ],
        ],
      ),
    );
  }
}
