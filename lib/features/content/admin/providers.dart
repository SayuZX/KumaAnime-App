part of 'admin.dart';

String _healthLabel(AppLocalizations loc, Object? status) => switch (status) {
  'online' || 'ok' || 'success' => loc.caOnline,
  'degraded' => loc.caDegraded,
  'offline' || 'error' || 'failed' => loc.caOffline,
  'maintenance' => loc.caMaintenance,
  'rateLimited' => loc.caLimited,
  'disabled' => loc.caDisabled,
  _ => status is String && status.isNotEmpty ? status : loc.caUnknown,
};

String _sourceError(AppLocalizations loc, Object? code) => switch (code) {
  'rate_limited' => loc.caLimited,
  'timeout' => loc.caTimeout,
  'invalid_response' => loc.caBadResponse,
  null || '' => '',
  _ => loc.caOutage,
};

class _Provider extends StatelessWidget {
  const _Provider({
    required this.row,
    required this.busy,
    required this.edit,
    required this.operate,
  });
  final ContentData row;
  final bool busy;
  final VoidCallback edit;
  final ValueChanged<String> operate;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final palette = context.appColors;
    final text = palette.typography;
    final enabled = row['enabled'] == true;
    final scheduled =
        enabled && row['scheduled'] != false && row['status'] != 'maintenance';
    final status = enabled ? row['status'] : 'disabled';
    final successes = row['successes'] as int? ?? 0;
    final failures = row['failures'] as int? ?? 0;
    final count = successes + failures;
    final percent = NumberFormat.decimalPercentPattern(
      locale: loc.localeName,
      decimalDigits: 1,
    );
    final health = switch (status) {
      'online' => palette.success,
      'offline' || 'rateLimited' => palette.danger,
      _ => palette.textSub,
    };
    final error = _sourceError(loc, row['error']);
    final provider = row['name'] as String;
    return NovaCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(provider, style: text.subtitle),
                    Text(
                      [
                        _healthLabel(loc, status),
                        if (row['latencyMs'] is int && count > 0)
                          loc.caLatency(row['latencyMs']),
                      ].join(' · '),
                      style: text.bodyStrong.copyWith(color: health),
                    ),
                  ],
                ),
              ),
              AppIconButton(
                icon: AppIcons.settings02,
                tooltip: loc.caConfigure(provider),
                onPressed: busy ? null : edit,
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          if (count > 0) ...[
            Text(
              loc.caRates(
                percent.format(successes / count),
                percent.format(failures / count),
              ),
              style: text.body,
            ),
            Text(loc.caTotals(successes, failures), style: text.caption),
          ] else
            Text(loc.caNoSamples, style: text.bodySub),
          if (error.isNotEmpty)
            Text(error, style: text.body.copyWith(color: palette.danger)),
          const Divider(),
          Text(
            loc.caLastSync(_date(context, row['lastSync'])),
            style: text.bodyStrong,
          ),
          Text(
            [
              loc.caOrder(row['priority']),
              loc.caVersion(row['version']),
            ].join(' · '),
            style: text.bodySub,
          ),
          Text(
            [
              scheduled
                  ? loc.caSchedule(row['intervalMinutes'])
                  : loc.caUnscheduled,
              loc.caExpiry(row['ttlMinutes']),
            ].join(' · '),
            style: text.bodySub,
          ),
          if (scheduled && row['nextSync'] != null)
            Text(
              loc.caNextSync(_date(context, row['nextSync'])),
              style: text.bodySub,
            ),
          const SizedBox(height: AppSpacing.sm),
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.sm,
            children: [
              AppButton.secondary(
                icon: AppIcons.refresh,
                label: loc.caSync,
                onPressed: scheduled && !busy
                    ? () => operate('admin.refresh')
                    : null,
              ),
              AppButton.subtle(
                icon: AppIcons.delete02,
                label: loc.caClear,
                onPressed: busy ? null : () => operate('admin.clear'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _SyncLog extends StatelessWidget {
  const _SyncLog({required this.row});
  final ContentData row;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final palette = context.appColors;
    final text = palette.typography;
    final error = _sourceError(loc, row['error']);
    return NovaCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '${row['provider']} · ${_healthLabel(loc, row['status'])}',
            style: text.bodyStrong,
          ),
          Text(_date(context, row['at']), style: text.caption),
          Text(
            [
              if (row['count'] is int) loc.caRecords(row['count']),
              if (row['latencyMs'] is int) loc.caLatency(row['latencyMs']),
            ].join(' · '),
            style: text.body,
          ),
          if (error.isNotEmpty)
            SelectableText(
              error,
              style: text.body.copyWith(color: palette.danger),
            ),
        ],
      ),
    );
  }
}
