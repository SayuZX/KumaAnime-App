import 'dart:io';

import 'package:hive/hive.dart';
import 'package:kumaanime/core/design_system/design_system.dart'
    show NovaSettingsCard;
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatSettingsKit.dart';
import 'package:material_ui/material_ui.dart';

import '../controllers/settings.dart';
import '../navigation/setting_anchor.dart';
import 'controls.dart';
import 'downloads.dart';
import 'usage.dart';

class NChatDataPage extends StatefulWidget {
  const NChatDataPage({super.key});

  @override
  State<NChatDataPage> createState() => _NChatDataPageState();
}

class _NChatDataPageState extends State<NChatDataPage> {
  int _days = 0;
  bool _resetting = false;
  final String? _owner = storageOwner;
  final _usage = NChatUsage.instance;

  Future<void> _reset() async {
    final loc = AppLocalizations.of(context);
    final uid = _owner;
    if (_resetting || uid == null) return;
    final ok = await AppDialog.confirm(
      context,
      title: loc.nstoreReset,
      body: loc.nstoreResetBody,
      confirmLabel: loc.nstoreReset,
      danger: true,
    );
    if (!ok || !mounted || storageOwner != uid) return;
    setState(() => _resetting = true);
    try {
      await _usage.reset(uid);
      if (mounted) AppNotification.success(loc.nstoreResetDone);
    } on HiveError catch (error) {
      AppNotification.error(novaErrorText(loc, error, fallback: loc.nsUsageResetFailed));
    } on FileSystemException catch (error) {
      AppNotification.error(novaErrorText(loc, error, fallback: loc.nsUsageResetFailed));
    } finally {
      if (mounted) setState(() => _resetting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    return Scaffold(
      backgroundColor: context.appColors.background,
      appBar: FluentAppBar(title: loc.nstoreData),
      body: ListenableBuilder(
        listenable: Listenable.merge([
          NChatSettings.instance,
          NChatDownloads.instance,
        ]),
        builder: (context, _) {
          if (_owner == null || _owner != storageOwner || _owner != NChatSettings.instance.owner)
            return Center(child: Text(loc.nstoreAccount));
          final controls = UsageControls(context);
          final quality = {
            0: loc.nstoreAdaptive,
            1: loc.nstoreLow,
            2: loc.nstoreHigh,
          };
          return UsageBody(
            children: [
              ListenableBuilder(
                listenable: _usage,
                builder: (context, _) => _summary(loc),
              ),
              UsageSection(loc.nstoreSavings, [
                controls.toggle('dataSaver', loc.nstoreSaver),
                controls.toggle('lowBandwidth', loc.nstoreLowBandwidth),
                controls.toggle('reduceCallData', loc.nstoreReduceCalls),
                controls.toggle(
                  'disableBackgroundDownloads',
                  loc.nstoreStopDownloads,
                ),
                controls.toggle('backgroundSync', loc.nstoreBackgroundSync),
              ], note: loc.nstoreSaverNote),
              SettingsAnchor(
                id: 'automaticDownloads',
                child: controls.autoDownloads(),
              ),
              SettingsAnchor(
                id: 'uploadQuality',
                child: UploadPreferences(
                  settings: NChatSettings.instance,
                  gallerySupported: Platform.isAndroid || Platform.isIOS,
                ),
              ),
              UsageSection(loc.nstoreMedia, [
                controls.choice(
                  'thumbnailQuality',
                  loc.nstoreThumbQuality,
                  quality,
                ),
                controls.toggle(
                  'disableDecorations',
                  loc.nstoreDisableDecorations,
                ),
                controls.toggle('autoGif', loc.nstoreAutoPlay),
                controls.toggle('autoVoice', loc.nstoreAutoVoice),
              ]),
            ],
          );
        },
      ),
    );
  }

  Widget _summary(AppLocalizations loc) {
    final counters = _usage.totals(_owner!, days: _days);
    int count(String key) => counters[key] ?? 0;
    final up = count('up');
    final down = count('down');
    final mobile = count('mobile') + count('roaming') + count('cellular');
    final periods = {
      0: loc.nstoreAllTime,
      1: loc.nstoreToday,
      7: loc.nstoreWeek,
      30: loc.nstoreMonth,
    };
    Widget stat(String title, int value, [Object? icon]) => NChatSettingsRow(
      label: title,
      icon: icon,
      value: formatTraffic(context, value),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        NovaSettingsCard(
          padding: const EdgeInsets.all(AppSpacing.lg),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Wrap(
                spacing: AppSpacing.sm,
                children: [
                  for (final period in periods.entries)
                    ChoiceChip(
                      label: Text(period.value),
                      selected: _days == period.key,
                      showCheckmark: false,
                      onSelected: (_) => setState(() => _days = period.key),
                    ),
                ],
              ),
              const SizedBox(height: AppSpacing.md),
              Text(loc.nstoreTotalData, style: AppTypography.bodySub),
              Text(
                formatTraffic(context, up + down),
                style: AppTypography.display,
              ),
              const SizedBox(height: AppSpacing.md),
              NovaStorageIndicator(
                parts: [(up, AppTokens.iris), (down, AppTokens.sky)],
              ),
              const SizedBox(height: AppSpacing.sm),
              Wrap(
                spacing: AppSpacing.lg,
                runSpacing: AppSpacing.xs,
                children: [
                  for (final (text, value, color) in [
                    (loc.nstoreUpload, up, AppTokens.iris),
                    (loc.nstoreDownload, down, AppTokens.sky),
                  ])
                    Text.rich(
                      TextSpan(
                        style: AppTypography.body,
                        children: [
                          WidgetSpan(
                            alignment: PlaceholderAlignment.middle,
                            child: SizedBox.square(
                              dimension: AppSpacing.sm,
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: color,
                                ),
                              ),
                            ),
                          ),
                          TextSpan(
                            text: ' $text  ${formatTraffic(context, value)}',
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
        UsageSection(loc.nstoreNetwork, [
          stat(loc.nstoreMobile, mobile),
          stat(loc.nstoreWifi, count('wifi')),
          if (count('unknown') > 0) stat(loc.nstoreOther, count('unknown')),
        ]),
        UsageSection(loc.nstoreByUse, [
          stat(loc.nstoreMessages, count('messages'), AppIcons.bubbleChat),
          stat(loc.nstoreMedia, count('media'), AppIcons.image01),
          stat(loc.nstoreStreaming, count('streaming'), AppIcons.playCircle),
          stat(loc.nstoreVoiceCalls, count('voice'), AppIcons.mic01),
          stat(loc.nstoreVideoCalls, count('video'), AppIcons.video01),
          stat(loc.nstoreBackground, count('background'), AppIcons.clock01),
          SettingsAnchor(
            id: 'resetStats',
            child: NChatSettingsAction(
              label: loc.nstoreReset,
              icon: AppIcons.refresh,
              busy: _resetting,
              destructive: true,
              onTap: _reset,
            ),
          ),
        ], note: loc.nstoreScope),
      ],
    );
  }
}
