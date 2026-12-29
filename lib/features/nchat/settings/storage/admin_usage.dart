import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

import '../../media/gateway.dart';
import 'controls.dart';
import 'downloads.dart';

class MediaUsagePage extends StatefulWidget {
  const MediaUsagePage({super.key, required this.owner});
  final String owner;
  @override
  State<MediaUsagePage> createState() => _MediaUsageState();
}

class _MediaUsageState extends State<MediaUsagePage> {
  late Future<Map<String, dynamic>> _metrics = _fetch();
  Map<String, dynamic>? _previous;
  Future<Map<String, dynamic>> _fetch() async =>
      MediaGateway(widget.owner).call('monitor');
  Future<void> _refresh() async {
    setState(() => _metrics = _fetch());
    await _metrics.then<void>((_) {}, onError: (Object _) {});
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(loc.nxServer)),
      body: SafeArea(
        child: FutureBuilder<Map<String, dynamic>>(
          future: _metrics,
          builder: (context, snapshot) {
            if (storageOwner != widget.owner) {
              return Center(child: NovaFeedback(message: loc.nstoreAccount));
            }
            final loading = snapshot.connectionState != ConnectionState.done;
            if (snapshot.hasData) _previous = snapshot.data;
            final metrics = _previous;
            if (metrics == null) {
              return Center(
                child: loading ? const AppLoading() : NovaErrorState(error: snapshot.error!, onRetry: _refresh),
              );
            }
            String bytes(String field) =>
                formatTraffic(context, metrics[field] as int);
            Widget row(String label, String value) => Padding(
              padding: const EdgeInsetsDirectional.symmetric(
                horizontal: AppSpacing.lg,
                vertical: AppSpacing.md,
              ),
              child: Row(
                children: [
                  Expanded(child: Text(label)),
                  const SizedBox(width: AppSpacing.sm),
                  Flexible(
                    child: Text(
                      value,
                      textAlign: TextAlign.end,
                      style: context.appColors.typography.bodySub,
                    ),
                  ),
                ],
              ),
            );
            return RefreshIndicator(
              onRefresh: _refresh,
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.all(AppSpacing.lg),
                children: [
                  NovaSyncIndicator(syncing: loading, error: snapshot.error, onRetry: _refresh),
                  UsageSection(
                    loc.nxCapacity,
                    [
                      row(loc.nxCapacity, bytes('capacityBytes')),
                      row(loc.nxSpace, bytes('freeBytes')),
                      row(loc.nxQuota, bytes('quotaBytes')),
                      row(loc.nxReserved, bytes('reservedBytes')),
                      row(loc.nxStored, bytes('storedBytes')),
                    ],
                    note: metrics['diskPressure'] == true
                        ? loc.nxDiskBusy
                        : null,
                  ),
                  UsageSection(loc.nxActive, [
                    row(
                      loc.nxActive,
                      "${metrics['active']} / ${metrics['maxParallel']}",
                    ),
                    row(loc.nxWaiting, '${metrics['pending']}'),
                    row(loc.nxUp, bytes('uploadedBytes')),
                    row(loc.nxDown, bytes('downloadedBytes')),
                    row(loc.nxSweep, '${metrics['cleanupErrors']}'),
                  ]),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}
