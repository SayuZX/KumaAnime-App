part of 'admin.dart';

const _states = ['open', 'working', 'resolved', 'dismissed'];

String _stateLabel(AppLocalizations loc, String state) => switch (state) {
  'working' => loc.caWorking,
  'resolved' => loc.caResolved,
  'dismissed' => loc.caDismissed,
  _ => loc.caPending,
};

String _issueLabel(AppLocalizations loc, String issue) => switch (issue) {
  'brokenEpisode' => loc.caBrokenEpisode,
  'missingEpisode' => loc.caMissingEpisode,
  'missingChapter' => loc.caMissingChapter,
  'missingSubtitle' => loc.caMissingSubtitle,
  'metadata' => loc.caMetadata,
  'duplicate' => loc.caDuplicate,
  _ => loc.caOther,
};

Future<void> reportContent(
  BuildContext context,
  ContentItem item, {
  ContentUnit? unit,
}) async {
  final owner = _account;
  if (owner == null) {
    AppNotification.error(AppLocalizations.of(context).caReportLogin);
    return;
  }
  await _form(context, _FormMode.report, {
    'contentId': item.id,
    'title': item.title,
    'reading': item.readable,
    'unitId': unit?.id ?? '',
    'unitTitle': unit?.title ?? '',
    'number': unit?.number ?? 0,
  }, owner);
}

void _openId(BuildContext context, String id) {
  openBrowsePage(context, NovaContentDetailPage(id: id));
}

class _Report extends StatelessWidget {
  const _Report({
    required this.row,
    required this.review,
    required this.moderate,
  });
  final ContentData row;
  final VoidCallback review, moderate;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final styles = context.appColors.typography;
    final duplicate = row['duplicateOf'] as String?;
    final issue = _issueLabel(loc, row['issue']);
    return NovaCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            [issue, if (row['detected'] == true) loc.caDetected].join(' · '),
            style: styles.bodyStrong,
          ),
          Text(row['title'], style: styles.subtitle),
          SelectableText(
            [
              row['contentId'],
              row['unitId'],
              row['location'],
            ].whereType<String>().where((s) => s.isNotEmpty).join(' · '),
            style: styles.caption,
          ),
          if (duplicate != null)
            SelectableText(loc.caDuplicateOf(duplicate), style: styles.caption),
          if (row['note'] case String note when note.isNotEmpty) ...[
            const SizedBox(height: AppSpacing.sm),
            Text(note, style: styles.body),
          ],
          if (row['resolution'] case String message when message.isNotEmpty)
            Text('${loc.caResolution}: $message', style: styles.bodyStrong),
          Text(_date(context, row['updatedAt']), style: styles.caption),
          const SizedBox(height: AppSpacing.sm),
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.xs,
            children: [
              AppButton.secondary(
                label: loc.caReview,
                icon: AppIcons.checkList,
                onPressed: review,
              ),
              AppButton.subtle(label: loc.caModerate, onPressed: moderate),
              AppButton.subtle(
                label: loc.caOpen,
                onPressed: () => _openId(context, row['contentId']),
              ),
              if (duplicate != null)
                AppButton.subtle(
                  label: loc.caCompare,
                  onPressed: () => _openId(context, duplicate),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _Rule extends StatelessWidget {
  const _Rule({required this.row, required this.edit});
  final ContentData row;
  final VoidCallback edit;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final styles = context.appColors.typography;
    final duplicate = row['duplicateOf'] as String;
    return NovaCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            duplicate.isNotEmpty
                ? loc.caDuplicateOf(duplicate)
                : row['hidden'] == true
                ? loc.caHidden
                : loc.caCorrected,
            style: styles.bodyStrong,
          ),
          SelectableText(row['contentId'], style: styles.body),
          if (row['title'] case String title when title.isNotEmpty)
            Text(title, style: styles.subtitle),
          Text(
            '${loc.caVersion(row['version'])} · ${_date(context, row['updatedAt'])}',
            style: styles.caption,
          ),
          AppButton.subtle(
            label: loc.caModerate,
            icon: AppIcons.edit02,
            onPressed: edit,
          ),
        ],
      ),
    );
  }
}
