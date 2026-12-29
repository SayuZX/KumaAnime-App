import 'package:intl/intl.dart' show NumberFormat;
import 'package:kumaanime/core/design_system/design_system.dart'
    show NovaSettingsCard;
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatSettingsKit.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatTokens.dart';
import 'package:material_ui/material_ui.dart';

import '../controllers/settings.dart';
import '../navigation/setting_anchor.dart';
import 'downloads.dart';
import 'media_policy.dart';

String formatTraffic(BuildContext context, int bytes) {
  const units = ['B', 'KiB', 'MiB', 'GiB', 'TiB'];
  var amount = bytes.toDouble();
  var unit = 0;
  while (amount >= 1024 && unit < units.length - 1) {
    amount /= 1024;
    unit++;
  }
  final number = NumberFormat(
    '#,##0.#',
    Localizations.localeOf(context).languageCode,
  );
  return '${number.format(amount)} ${units[unit]}';
}

class NChatStorageIndicator extends StatelessWidget {
  const NChatStorageIndicator({super.key, required this.parts});
  final List<(int, Color)> parts;

  @override
  Widget build(BuildContext context) {
    final sum = parts.fold<int>(0, (n, segment) => n + segment.$1);
    final track = context.appColors.layerAlt;
    final reduced =
        NChatTokens.reduceMotion || MediaQuery.disableAnimationsOf(context);
    return ExcludeSemantics(
      child: ClipRRect(
        borderRadius: BorderRadius.circular(AppRadius.pill),
        child: SizedBox(
          height: AppSpacing.itemLoose,
          child: ColoredBox(
            color: track,
            child: TweenAnimationBuilder<double>(
              tween: Tween(begin: reduced ? 1 : 0, end: 1),
              duration: reduced ? Duration.zero : NChatTokens.normal,
              builder: (_, value, child) => Align(
                alignment: AlignmentDirectional.centerStart,
                child: FractionallySizedBox(widthFactor: value, child: child),
              ),
              child: Row(
                children: [
                  if (sum > 0)
                    for (final (amount, color) in parts)
                      if (amount > 0)
                        Expanded(
                          flex: amount,
                          child: ColoredBox(
                            color: color,
                            child: const SizedBox.expand(),
                          ),
                        ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class UsageSection extends StatelessWidget {
  const UsageSection(this.label, this.rows, {super.key, this.note});
  final String label;
  final List<Widget> rows;
  final String? note;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: AppSpacing.sectionGap),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: AppSpacing.sm),
          child: Semantics(
            header: true,
            child: Text(label, style: NChatText.groupLabel),
          ),
        ),
        NovaSettingsCard(
          padding: EdgeInsets.zero,
          child: Column(children: rows),
        ),
        if (note != null)
          Padding(
            padding: const EdgeInsets.only(top: AppSpacing.sm),
            child: Text(note!, style: NChatText.helper),
          ),
      ],
    ),
  );
}

class UsageControls {
  UsageControls(this.context, {this.room}) : owner = storageOwner;
  final BuildContext context;
  final String? room;
  final String? owner;
  NChatSettings get settings => NChatSettings.instance;
  AppLocalizations get loc => AppLocalizations.of(context);

  Future<void> update(Map<String, dynamic> patch) async {
    if (owner == null || owner != storageOwner || owner != settings.owner)
      return;
    final ok = await settings.update(patch, room: room);
    if (!ok && context.mounted) AppNotification.error(loc.stateErrorGeneric);
  }

  Widget toggle(String key, String label) => SettingsAnchor(
    id: key,
    child: NChatSettingsToggle(
      label: label,
      value: settings.flag(key, room: room),
      onChanged: owner == null ? null : (value) => update({key: value}),
    ),
  );

  Widget choice(String key, String label, Map<int, String> options) {
    final current = settings.number(key, room: room);
    return SettingsAnchor(
      id: key,
      child: NChatSettingsRow(
        label: label,
        value: options[current],
        onTap: owner == null
            ? null
            : () async {
                final next = await AppBottomSheet.choose<int>(
                  context,
                  title: label,
                  selected: current,
                  choices: options,
                );
                if (next != null && next != current && context.mounted)
                  await update({key: next});
              },
      ),
    );
  }

  Widget autoDownloads() {
    final keys = [
      'autoWifi',
      'autoMobile',
      'autoRoaming',
      if (room != null) 'retentionDays',
    ];
    return UsageSection(loc.nstoreAuto, [
      toggle('autoWifi', loc.nstoreWifi),
      toggle('autoMobile', loc.nstoreMobile),
      toggle('autoRoaming', loc.nstoreRoaming),
      if (room == null)
        choice('maxDownloadMB', loc.nstoreFileLimit, {
          0: loc.nstoreNoLimit,
          for (final n in [1, 5, 10, 25, 50, 100])
            n: formatTraffic(context, n * mib),
        }),
      if (room != null) ...[
        retention(),
        if (keys.any((k) => settings.overridden(k, room: room)))
          NChatSettingsAction(
            label: loc.nstoreInherit,
            onTap: () => update({for (final k in keys) k: null}),
          ),
      ],
    ], note: loc.nstoreAutoNote);
  }

  Widget retention() => choice('retentionDays', loc.nstoreRetention, {
    0: loc.nstoreForever,
    3: loc.nstoreThreeDays,
    7: loc.nstoreWeek,
    30: loc.nstoreMonth,
    90: loc.nstoreQuarter,
  });
}

class UsageBody extends StatelessWidget {
  const UsageBody({super.key, required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => SafeArea(
    top: false,
    child: Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(
          maxWidth: NChatTokens.maxComposerWidth,
        ),
        child: SingleChildScrollView(
          padding: EdgeInsets.all(
            AppSpacing.gutter(MediaQuery.sizeOf(context).width),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: children,
          ),
        ),
      ),
    ),
  );
}
