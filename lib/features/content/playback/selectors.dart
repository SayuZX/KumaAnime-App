import 'dart:async';
import 'dart:io';

import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/nchat/settings/storage/controls.dart'
    show formatTraffic;
import 'package:kumaanime/features/player/player.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart' show AudioTrack;

import '../admin/admin.dart' show reportContent;
import '../content.dart';
import 'caption_view.dart';
import 'session.dart';

class NovaProviderSelector extends StatelessWidget {
  const NovaProviderSelector({
    super.key,
    required this.sources,
    required this.active,
    required this.providerName,
    required this.onSelected,
  });
  final List<ContentSource> sources;
  final ContentSource? active;
  final String providerName;
  final ValueChanged<ContentSource> onSelected;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      for (final row in sources)
        AppSheetOption(
          icon: AppIcons.serverStack01,
          label: [
            providerName,
            if (row.label.isNotEmpty)
              row.label
            else if (row.height > 0)
              '${row.height}p',
            if (!row.label.toLowerCase().contains(row.format.toLowerCase()))
              row.format.toUpperCase(),
            if (row.bytes > 0) formatTraffic(context, row.bytes),
          ].join(' · '),
          description: row.license,
          selected: active?.url == row.url,
          onTap: () => onSelected(row),
        ),
    ],
  );
}

class NovaQualitySelector extends StatelessWidget {
  const NovaQualitySelector({
    super.key,
    required this.options,
    required this.onSelected,
  });
  final List<NovaQualityOption> options;
  final ValueChanged<NovaQualityOption> onSelected;
  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      for (final choice in options)
        AppSheetOption(
          label: choice.label,
          selected: choice.isSelected,
          description: choice.bitrate != null
              ? '${(choice.bitrate! / 1000).round()} kb/s'
              : null,
          icon: choice.isAuto ? AppIcons.flash : AppIcons.video01,
          onTap: () => onSelected(choice),
        ),
    ],
  );
}

enum PlayerMenu {
  options,
  subtitles,
  audio,
  quality,
  source,
  episodes,
  rate,
  fit,
  report,
}

extension PlayerSheets on CatalogSession {
  List<NovaQualityOption> get resolutions {
    final variants = engine.adaptive.variants;
    return [
      if (variants.length > 1) ...[
        NovaQualityOption(
          id: 'auto',
          label: strings.nsAuto,
          isAuto: true,
          isSelected: engine.automatic,
        ),
        for (final track in variants)
          NovaQualityOption(
            id: track.id,
            label: track.h != null
                ? '${track.h}p'
                : track.title ?? '${strings.pcQuality} ${track.id}',
            width: track.w,
            height: track.h,
            bitrate: track.bitrate,
            isSelected: !engine.automatic && qualityId == track.id,
          ),
      ],
      for (final (idx, source) in choices.indexed)
        if (source != active || variants.length <= 1)
          NovaQualityOption(
            id: 'source:$idx',
            url: source.url,
            label: qualityLabel(source),
            height: source.height,
            bitrate: source.integer('bitrate') > 0
                ? source.integer('bitrate')
                : null,
            isSelected: source == active,
          ),
    ];
  }

  Future<void> _quality(NovaQualityOption selected) async {
    if (selected.isSelected || !engine.ready) return;
    if (selected.url != null) {
      final chosen = choices.where((s) => s.url == selected.url).firstOrNull;
      if (chosen != null) await open(unit, selected: chosen);
      return;
    }
    if (!selected.isAuto &&
        !engine.adaptive.variants.any((track) => track.id == selected.id))
      return;
    try {
      final source = active;
      await engine.setQuality(selected);
      if (!isCurrent || !engine.ready || !identical(source, active)) return;
      qualityId = selected.id;
      controls.updateCatalog(
        source: controls.source.copyWith(qualityLabel: selected.label),
      );
    } on Exception {
      if (engine.ready) AppNotification.warning(strings.nvpQualityFailed);
    }
  }

  List<AudioTrack> get audioTracks => engine.tracks.value.audio
      .where((t) => t.id != 'no' && t.id != 'auto')
      .toList(growable: false);

  Future<void> showMenu(BuildContext context, PlayerMenu menu) async {
    final ctrl = controls;
    ctrl.setSheetOpen(true);
    final showing = unit.id;
    final sourceAtOpen = active;
    bool stillCurrent() =>
        isCurrent &&
        !loading &&
        showing == unit.id &&
        identical(active, sourceAtOpen);
    try {
      if (menu == PlayerMenu.options) {
        final next = await AppBottomSheet.show<PlayerMenu>(
          context,
          title: strings.nvpOptions,
          child: _Options(this),
        );
        if (!context.mounted || !stillCurrent() || next == null) return;
        menu = next;
      }
      if (menu == PlayerMenu.report) {
        await reportContent(context, item, unit: unit);
        return;
      }
      if (menu == PlayerMenu.subtitles) {
        await AppBottomSheet.show<void>(
          context,
          title: strings.pcSubtitles,
          child: CaptionSheet(captions),
        );
        return;
      }
      if (menu == PlayerMenu.episodes) {
        final selected = await AppBottomSheet.show<ContentUnit>(
          context,
          title: strings.pcEpisodes,
          scrollable: false,
          heightFactor: .75,
          child: ListenableBuilder(
            listenable: this,
            builder: (ctx, _) => ListView.builder(
              itemCount: units.length + (hasMoreEpisodes ? 1 : 0),
              itemBuilder: (_, i) {
                if (i == units.length) {
                  return AppButton.secondary(
                    label: strings.cbMore,
                    loading: fetchingEpisodes,
                    onPressed: loadMoreEpisodes,
                  );
                }
                final row = units[i];
                final label = [
                  if (row.season > 0) strings.cbSeasonNumber(row.season),
                  if (row.number > 0) strings.dcEpisodeNumber(row.number),
                  if (row.title.isNotEmpty) row.title,
                ].join(' · ');
                return AppSheetOption(
                  label: label.isEmpty ? item.title : label,
                  icon: i < ctrl.episodes.length && ctrl.episodes[i].isWatched
                      ? AppIcons.checkmarkCircle01
                      : AppIcons.playCircle,
                  selected: row.id == unit.id,
                  onTap: () => Navigator.pop(ctx, row),
                );
              },
            ),
          ),
        );
        if (selected != null && selected.id != unit.id && stillCurrent())
          await open(selected);
        return;
      }
      if (menu == PlayerMenu.source) {
        final source = await AppBottomSheet.show<ContentSource>(
          context,
          title: strings.nvpSource,
          child: Builder(
            builder: (ctx) => NovaProviderSelector(
              sources: choices,
              active: active,
              providerName: providerName,
              onSelected: (s) => Navigator.pop(ctx, s),
            ),
          ),
        );
        if (source != null &&
            (source != active || failure != null) &&
            stillCurrent())
          await open(unit, selected: source);
        return;
      }
      if (menu == PlayerMenu.quality) {
        final quality = await AppBottomSheet.show<NovaQualityOption>(
          context,
          title: strings.pcQuality,
          child: Builder(
            builder: (ctx) => NovaQualitySelector(
              options: resolutions,
              onSelected: (q) => Navigator.pop(ctx, q),
            ),
          ),
        );
        if (quality != null && stillCurrent()) await _quality(quality);
        return;
      }
      if (menu == PlayerMenu.audio) {
        final selected = await AppBottomSheet.choose<AudioTrack>(
          context,
          title: strings.pcAudioTracks,
          selected: engine.audio.value,
          choices: {
            AudioTrack.auto(): strings.nsAuto,
            for (final t in audioTracks)
              t: [
                t.title ?? '${strings.pcAudioFx} ${t.id}',
                if (t.language != null) t.language,
                if (t.codec != null) t.codec!.toUpperCase(),
                if (t.channels != null) t.channels,
              ].join(' · '),
          },
        );
        if (selected != null && engine.ready && stillCurrent()) {
          try {
            await engine.selectAudio(selected);
          } on Exception {
            if (engine.ready)
              AppNotification.warning(strings.pcAudioTrackFailed);
          }
        }
        return;
      }
      if (menu == PlayerMenu.rate) {
        final speed = await AppBottomSheet.choose<double>(
          context,
          title: strings.bcPlaybackSpeed,
          selected: ctrl.snapshot.speed,
          choices: {for (final speed in ctrl.availableSpeeds) speed: '$speed×'},
        );
        if (speed != null && stillCurrent()) await ctrl.setSpeed(speed);
        return;
      }
      if (menu == PlayerMenu.fit) {
        final fit = await AppBottomSheet.choose<NovaVideoFit>(
          context,
          title: strings.pcFit,
          selected: ctrl.snapshot.fit,
          choices: {
            NovaVideoFit.contain: strings.pcFitContain,
            NovaVideoFit.cover: strings.pcFitCover,
            NovaVideoFit.fill: strings.pcFitFill,
          },
        );
        if (fit != null && stillCurrent()) await engine.setFit(fit);
      }
    } finally {
      ctrl.setSheetOpen(false);
    }
  }
}

class _Options extends StatefulWidget {
  const _Options(this.session);
  final CatalogSession session;
  @override
  State<_Options> createState() => _OptionsState();
}

class _OptionsState extends State<_Options> {
  late double volume, brightness;
  @override
  void initState() {
    super.initState();
    final controls = widget.session.controls;
    volume = controls.snapshot.volume;
    brightness = controls.brightness;
    if (Platform.isAndroid || Platform.isIOS) {
      unawaited(
        controls.orientationService.readBrightness(brightness).then((value) {
          if (mounted) setState(() => brightness = value);
        }),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.session;
    final l = AppLocalizations.of(context);
    final c = s.controls;
    final colors = context.appColors;
    Widget option(
      PlayerMenu menu,
      String label,
      Object icon, [
      String? value,
    ]) => AppSheetOption(
      label: label,
      icon: icon,
      description: value,
      selected: false,
      onTap: () => Navigator.pop(context, menu),
      trailing: AppIcon(AppIcons.arrowRight01, color: colors.textSub),
    );
    Widget level(String label, double value, ValueChanged<double> change) =>
        Row(
          children: [
            Flexible(child: Text(label, style: colors.typography.bodyStrong)),
            Expanded(
              flex: 2,
              child: Semantics(
                label: label,
                child: Slider(value: value.clamp(0.0, 1.0), onChanged: change),
              ),
            ),
            Text('${(value * 100).round()}%', style: colors.typography.caption),
          ],
        );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (s.units.length > 1 || s.hasMoreEpisodes)
          option(
            PlayerMenu.episodes,
            l.pcEpisodes,
            AppIcons.listView,
            s.unit.title,
          ),
        option(PlayerMenu.subtitles, l.pcSubtitles, AppIcons.closedCaption),
        if (s.audioTracks.isNotEmpty)
          option(PlayerMenu.audio, l.pcAudioTracks, AppIcons.audioWave01)
        else
          Padding(
            padding: AppSpacing.cardInsets,
            child: Text(l.nvpAudioEmpty, style: colors.typography.caption),
          ),
        option(
          PlayerMenu.quality,
          l.pcQuality,
          AppIcons.video01,
          c.source.qualityLabel,
        ),
        option(
          PlayerMenu.source,
          l.nvpSource,
          AppIcons.serverStack01,
          c.source.serverLabel,
        ),
        if (!s.party)
          option(
            PlayerMenu.rate,
            l.bcPlaybackSpeed,
            AppIcons.timer01,
            '${c.snapshot.speed}×',
          ),
        option(PlayerMenu.fit, l.pcFit, AppIcons.fitToScreen),
        if (s.audioTracks.isNotEmpty)
          level(l.pcVolume, volume, (v) {
            setState(() => volume = v);
            unawaited(c.updateVolume(v));
          }),
        if (Platform.isAndroid || Platform.isIOS)
          level(l.nvpBrightness, brightness, (v) {
            setState(() => brightness = v);
            c.updateBrightness(v);
          }),
        if (s.active?.background == true && !s.party)
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(l.nvpBackground),
            value: s.engine.backgroundEnabled,
            onChanged: (v) => setState(() => s.engine.backgroundEnabled = v),
          ),
        if (!s.offlineOnly)
          option(PlayerMenu.report, l.ahIssues, AppIcons.flag02),
        if (s.active != null)
          SelectableText(s.active!.license, style: colors.typography.caption),
      ],
    );
  }
}
