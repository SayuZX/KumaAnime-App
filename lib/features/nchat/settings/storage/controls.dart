import 'package:flutter/services.dart' show PlatformException;
import 'package:intl/intl.dart' show NumberFormat;
import 'package:kumaanime/core/messages/deviceMediaService.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatSettingsKit.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatTokens.dart';
import 'package:material_ui/material_ui.dart';

import '../../media/preferences.dart';
import '../controllers/settings.dart';
import '../navigation/setting_anchor.dart';
import 'downloads.dart';
import 'media_policy.dart';

final _sizeFormats = <String, NumberFormat>{};

String formatTraffic(BuildContext context, int bytes) {
  const units = ['B', 'KiB', 'MiB', 'GiB', 'TiB'];
  var amount = bytes.toDouble();
  var unit = 0;
  while (amount >= 1024 && unit < units.length - 1) {
    amount /= 1024;
    unit++;
  }
  final language = Localizations.localeOf(context).languageCode;
  final number = _sizeFormats[language] ??= NumberFormat('#,##0.#', language);
  return '${number.format(amount)} ${units[unit]}';
}

/// A breakdown of a single total, not a capacity gauge. A zero-byte category
/// gets no pixels; even very small segments keep their measured proportion.
class NovaStorageIndicator extends StatelessWidget {
  const NovaStorageIndicator({super.key, required this.parts});
  final List<(int, Color)> parts;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final duration = NChatTokens.reduceMotion
        ? Duration.zero
        : NovaMotion.duration(context, NovaMotion.content);
    return ExcludeSemantics(
      child: ClipRRect(
        borderRadius: BorderRadius.circular(AppRadius.pill),
        child: SizedBox(
          height: AppSpacing.itemLoose,
          width: double.infinity,
          child: ColoredBox(
            color: colors.stroke,
            child: TweenAnimationBuilder<double>(
              tween: Tween(begin: duration == Duration.zero ? 1 : 0, end: 1),
              duration: duration,
              curve: Curves.easeOutCubic,
              builder: (context, value, child) => Transform.scale(
                alignment: AlignmentDirectional.centerStart,
                scaleX: value,
                child: child,
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final (amount, color) in parts)
                    if (amount > 0)
                      Expanded(
                        flex: amount,
                        child: ColoredBox(color: color),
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
  const UsageSection(
    this.label,
    this.rows, {
    super.key,
    this.note,
    this.dividerIndent = AppSpacing.lg,
  });
  final String label;
  final List<Widget> rows;
  final String? note;
  final double dividerIndent;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: AppSpacing.sectionGap),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsetsDirectional.only(
            start: AppSpacing.xs,
            bottom: AppSpacing.sm,
          ),
          child: Semantics(
            header: true,
            child: Text(label, style: context.appColors.typography.bodyStrong),
          ),
        ),
        FluentTileGroup(
          margin: EdgeInsets.zero,
          dividerIndent: dividerIndent,
          children: rows,
        ),
        if (note != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.xs,
              AppSpacing.sm,
              AppSpacing.xs,
              0,
            ),
            child: Text(note!, style: context.appColors.typography.bodySub),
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

class UploadPreferences extends StatelessWidget {
  const UploadPreferences({
    super.key,
    required this.settings,
    required this.gallerySupported,
  });

  final NChatSettings settings;
  final bool gallerySupported;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final owner = settings.owner;
    final levels = {
      0: loc.novaSettingsStandard,
      1: loc.ncmHd,
      2: loc.ncmNatural,
    };

    Future<void> save(Map<String, dynamic> patch) async {
      if (!context.mounted || owner != settings.owner) return;
      final ok = await settings.update(patch);
      if (!ok && context.mounted && owner == settings.owner) {
        AppNotification.error(loc.stateErrorGeneric);
      }
    }

    Future<void> saveGallery(bool enabled) async {
      if (enabled) {
        final media = DeviceMediaService.instance;
        final granted = await media.ensurePermission(force: true);
        if (!context.mounted || owner != settings.owner) return;
        if (!granted) {
          final open = await AppDialog.confirm(
            context,
            title: loc.statePermissionTitle,
            body: '${loc.ncGallerySave} · ${loc.statePermissionBody}',
            confirmLabel: loc.stateOpenSettings,
          );
          if (open && context.mounted && owner == settings.owner) {
            try {
              await media.openSettings();
            } on PlatformException {
              AppNotification.error(loc.ncActionFailed);
            }
          }
          return;
        }
      }
      await save({'saveToGallery': enabled});
    }

    Widget quality({required bool video}) {
      final current = MediaPreferences.resolveQuality(settings, '', video: video);
      final title = video ? loc.nstoreVideoQuality : loc.nstoreImageQuality;
      return SettingsAnchor(
        id: video ? 'videoUploadQuality' : 'compressImages',
        child: NChatSettingsRow(
          label: title,
          value: levels[current],
          onTap: () async {
            final next = await AppBottomSheet.choose<int>(
              context,
              title: title,
              selected: current,
              choices: levels,
            );
            if (next != null && next != current) {
              await save(MediaPreferences.qualityPatch(next, video: video));
            }
          },
        ),
      );
    }

    Widget toggle(String key, String label, ValueChanged<bool> change) =>
        SettingsAnchor(
          id: key,
          child: NChatSettingsToggle(
            label: label,
            value: settings.flag(key),
            onChanged: change,
          ),
        );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        UsageSection(loc.nstoreUploadQuality, [
          quality(video: false),
          quality(video: true),
          toggle('stripMetadata', loc.nstoreMetadata, (value) => save({'stripMetadata': value})),
        ], note: loc.ncmOriginalPrivacy),
        if (gallerySupported)
          UsageSection(loc.ncGallerySave, [
            toggle('saveToGallery', loc.nstoreGallery, saveGallery),
          ], note: loc.nstoreGalleryNote),
      ],
    );
  }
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
