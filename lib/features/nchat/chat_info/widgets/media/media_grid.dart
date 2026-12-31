import 'dart:async';

import 'package:flutter/rendering.dart';
import 'package:intl/intl.dart' show DateFormat, NumberFormat;
import 'package:kumaanime/core/messages/messageModels.dart';
import 'package:kumaanime/core/messages/nchatModels.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/nchat/chat_info/widgets/media/media_index.dart';
import 'package:kumaanime/features/nchat/chat_info/widgets/media/media_viewport.dart';
import 'package:kumaanime/features/nchat/performance/performance.dart';
import 'package:kumaanime/features/nchat/media/preparation.dart';
import 'package:kumaanime/features/nchat/settings/controllers/settings.dart';
import 'package:kumaanime/features/nchat/settings/storage/downloads.dart';
import 'package:kumaanime/features/nchat/settings/storage/media_policy.dart'
    show mediaExtension;
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatTokens.dart';
import 'package:material_ui/material_ui.dart';

class NovaMediaGrid extends StatelessWidget {
  const NovaMediaGrid({
    super.key,
    required this.roomId,
    required this.items,
    this.columns,
    this.period = MediaPeriod.month,
    required this.onOpen,
    required this.onSelect,
    required this.selected,
    required this.tag,
    this.onPointerDown,
    this.onPointerMove,
    this.onPointerEnd,
  });
  final ValueChanged<PointerDownEvent>? onPointerDown;
  final ValueChanged<PointerMoveEvent>? onPointerMove;
  final ValueChanged<PointerEvent>? onPointerEnd;
  final String roomId;
  final List<SpaceAttachment> items;
  final int? columns;
  final MediaPeriod period;
  final ValueChanged<SpaceAttachment> onOpen, onSelect;
  final Set<String> selected;
  final Object Function(ChatMessage) tag;

  static int maxColumns(double width) =>
      ((width + AppSpacing.xs) / (AppSpacing.touchTarget + AppSpacing.xs))
          .floor()
          .clamp(2, 8);

  static int columnsFor(double width, int? preferred) =>
      (preferred ?? (width / 112).round().clamp(3, 8)).clamp(
        2,
        maxColumns(width),
      );

  @override
  Widget build(BuildContext context) {
    final locale = AppLocalizations.of(context).localeName;
    final colors = context.appColors;
    final dates = switch (period) {
      MediaPeriod.day => DateFormat.yMMMMd(locale),
      MediaPeriod.month => DateFormat.yMMMM(locale),
      MediaPeriod.year => DateFormat.y(locale),
    };
    final numbers = NumberFormat.decimalPattern(locale);
    final groups = <DateTime?, List<SpaceAttachment>>{};
    for (final item in items) {
      (groups[periodOf(item.message, period)] ??= []).add(item);
    }
    return SliverMainAxisGroup(
      slivers: [
        for (final group in groups.entries) ...[
          if (group.key case final date?)
            SliverToBoxAdapter(
              child: Semantics(
                header: true,
                child: Padding(
                  padding: const EdgeInsets.only(
                    top: AppSpacing.md,
                    bottom: AppSpacing.sm,
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          dates.format(date),
                          style: colors.typography.bodyStrong,
                        ),
                      ),
                      const SizedBox(width: AppSpacing.sm),
                      Text(
                        numbers.format(group.value.length),
                        style: colors.typography.caption,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          _group(context, group.value),
        ],
      ],
    );
  }

  Widget _group(BuildContext context, List<SpaceAttachment> group) {
    final l = AppLocalizations.of(context);
    final colors = context.appColors;
    final reduced = NChatTokens.reduceMotion || AppAnimations.disabled(context);
    final scaler = MediaQuery.textScalerOf(context);
    return SliverGrid.builder(
      gridDelegate: _AdaptiveGrid(columns),
      itemCount: group.length,
      itemBuilder: (context, i) {
        final item = group[i];
        final message = item.message;
        final checked = selected.contains(message.id);
        final video = message.type == MessageType.video;
        final gif =
            !video &&
            (message.type == MessageType.gif ||
                mediaExtension(message) == 'gif');
        final label = video
            ? l.ncmVideos
            : gif
            ? l.ncmGifs
            : l.ncmPhotos;
        final duration = video ? nchatDurationOf(message) : 0;
        final elapsed = duration > 0 ? nchatElapsedLabel(duration * 1000) : '';
        final thumbnail = NChatMediaThumbnail(room: roomId, message: message);
        final showDuration = elapsed.isNotEmpty && scaler.scale(12) < 16;
        return MediaViewportItem(
          key: ValueKey(message.id),
          id: message.id,
          child: Semantics(
          button: true,
          selected: checked,
          label: [
            label,
            if (elapsed.isNotEmpty) elapsed,
            if (message.text.isNotEmpty) message.text,
          ].join(' · '),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(AppRadius.sm),
            child: Stack(
              fit: StackFit.expand,
              children: [
                if (reduced)
                  thumbnail
                else
                  Hero(tag: tag(message), child: thumbnail),
                if (video || gif)
                  PositionedDirectional(
                    start: AppSpacing.xs,
                    bottom: AppSpacing.xs,
                    end: AppSpacing.xs,
                    child: Align(
                      alignment: AlignmentDirectional.bottomStart,
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: Colors.black.withValues(alpha: .72),
                            borderRadius: BorderRadius.circular(AppRadius.sm),
                          ),
                          child: Padding(
                            padding: const EdgeInsets.all(AppSpacing.xs),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                AppIcon(
                                  video ? AppIcons.play : AppIcons.gif01,
                                  size: AppIconSize.sm,
                                  color: AppTokens.overlayIcon,
                                ),
                                if (showDuration)
                                  Text(
                                    elapsed,
                                    style: colors.typography.caption.copyWith(
                                      color: AppTokens.overlayIcon,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                if (selected.isNotEmpty)
                  ColoredBox(
                    color: checked
                        ? colors.accent.withValues(alpha: .3)
                        : Colors.transparent,
                    child: Align(
                      alignment: AlignmentDirectional.topEnd,
                      child: Padding(
                        padding: const EdgeInsets.all(AppSpacing.xs),
                        child: CircleAvatar(
                          radius: AppSpacing.md,
                          backgroundColor: checked
                              ? colors.accent
                              : colors.sheet,
                          child: AppIcon(
                            checked
                                ? AppIcons.checkmarkCircle01
                                : AppIcons.circle,
                            color: checked ? colors.onAccent : colors.text,
                          ),
                        ),
                      ),
                    ),
                  ),
                Listener(
                  onPointerDown: onPointerDown,
                  onPointerMove: onPointerMove,
                  onPointerUp: onPointerEnd,
                  onPointerCancel: onPointerEnd,
                  child: Material(
                    color: Colors.transparent,
                    child: InkWell(
                      onTap: () =>
                          selected.isEmpty ? onOpen(item) : onSelect(item),
                      onLongPress: () => onSelect(item),
                    ),
                  ),
                ),
              ],
            ),
          ),
          ),
        );
      },
    );
  }
}

class _AdaptiveGrid extends SliverGridDelegate {
  const _AdaptiveGrid(this.preferred);
  final int? preferred;

  @override
  SliverGridLayout getLayout(SliverConstraints constraints) =>
      SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: NovaMediaGrid.columnsFor(
          constraints.crossAxisExtent,
          preferred,
        ),
        mainAxisSpacing: AppSpacing.xs,
        crossAxisSpacing: AppSpacing.xs,
      ).getLayout(constraints);

  @override
  bool shouldRelayout(_AdaptiveGrid oldDelegate) =>
      preferred != oldDelegate.preferred;
}

class NChatMediaThumbnail extends StatefulWidget {
  const NChatMediaThumbnail({
    super.key,
    required this.room,
    required this.message,
    this.fit = BoxFit.cover,
  });
  final String room;
  final ChatMessage message;
  final BoxFit fit;

  @override
  State<NChatMediaThumbnail> createState() => _NChatMediaThumbnailState();
}

class _NChatMediaThumbnailState extends State<NChatMediaThumbnail> {
  late NChatDownload _thumb, _full;
  bool _generating = false;
  bool _brokenThumbnail = false;
  bool _active = false;
  bool get _video => widget.message.type == MessageType.video;
  bool get _gif =>
      widget.message.type == MessageType.gif ||
      mediaExtension(widget.message) == 'gif';

  @override
  void initState() {
    super.initState();
    _bind();
  }

  @override
  void didUpdateWidget(NChatMediaThumbnail oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.room != widget.room ||
        oldWidget.message.id != widget.message.id ||
        oldWidget.message.mediaUrl != widget.message.mediaUrl ||
        oldWidget.message.type != widget.message.type ||
        oldWidget.message.extras['thumbnailUrl'] !=
            widget.message.extras['thumbnailUrl'] ||
        oldWidget.message.deleted != widget.message.deleted ||
        oldWidget.message.expiresAt != widget.message.expiresAt ||
        oldWidget.message.hiddenFor != widget.message.hiddenFor) {
      _full.removeListener(_fullChanged);
      _bind();
    }
  }

  void _bind() {
    final manager = NChatDownloads.instance;
    _thumb = manager.task(widget.room, widget.message, thumbnail: true);
    _full = manager.task(widget.room, widget.message);
    _brokenThumbnail = false;
    if (_video || !_gif && widget.message.type == MessageType.image) _full.addListener(_fullChanged);
    if (_active) _load(_thumb, _full);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final active = NChatPerformance.active(context);
    if (_active == active) return;
    _active = active;
    if (active) _load(_thumb, _full);
  }

  Future<void> _load(NChatDownload thumb, NChatDownload full) async {
    if (!_brokenThumbnail &&
        (thumb.file != null || await thumb.start(automatic: true) != null))
      return;
    if (!mounted || !_active || _thumb != thumb) return;
    if (_video) {
      _fullChanged();
      return;
    }
    if (_gif && (NChatTokens.reduceMotion || MediaQuery.disableAnimationsOf(context) ||
        !NChatSettings.instance.flag('autoGif', room: widget.room))) return;
    if (full.file == null) await full.start(automatic: true);
    if (mounted && _active && thumb == _thumb && !_gif && !_brokenThumbnail) {
      unawaited(_fullChanged());
    }
  }

  void _decodeFailed(NChatDownload task) {
    if (task != _thumb || _brokenThumbnail) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _thumb != task || _brokenThumbnail) return;
      setState(() => _brokenThumbnail = true);
      if (_active) _load(task, _full);
    });
  }

  @override
  void dispose() {
    _full.removeListener(_fullChanged);
    super.dispose();
  }

  Future<void> _fullChanged() async {
    final original = _full.file;
    if (!_active ||
        _generating ||
        original == null ||
        _thumb.file != null ||
        _thumb.running || _brokenThumbnail || _gif ||
        widget.message.type == MessageType.sticker)
      return;
    _generating = true;
    final thumb = _thumb;
    try {
      if (_full.original) {
        // `original` guarantees a local-only thumbnail. Offline gallery
        // access must not depend on Wi-Fi or automatic transfer policy.
        await thumb.start();
        return;
      }
      final data = await MediaPreparation.thumbnail(original, widget.message,
          NChatDownloads.instance.thumbnailWidth(widget.room));
      if (data != null && mounted && _thumb == thumb && _full.file?.path == original.path) {
        await thumb.saveThumbnail(data);
      }
    } on Exception {
      // Unsupported codecs still have an actionable play affordance.
      return;
    } finally {
      _generating = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final gif = !_video && _gif;
    final local = AppLocalizations.of(context);
    final animate =
        !gif ||
        !NChatTokens.reduceMotion &&
            !MediaQuery.disableAnimationsOf(context) &&
            NChatSettings.instance.flag('autoGif', room: widget.room);
    final fallback = Center(
      child: AppIcon(
        _video
            ? AppIcons.video01
            : gif
            ? AppIcons.gif01
            : AppIcons.image01,
        size: AppIconSize.xl,
        color: colors.muted,
      ),
    );
    final unavailable = Center(
      child: AppIcon(
        _video ? AppIcons.videoOff : AppIcons.imageNotFound01,
        semanticLabel: local.roomNoPreview,
        size: AppIconSize.xl,
        color: colors.textSub,
      ),
    );
    return ColoredBox(
      color: colors.layer,
      child: ListenableBuilder(
        listenable: Listenable.merge([_thumb, _full]),
        builder: (_, _) {
          if (!_active) return fallback;
          if (widget.message.deleted ||
              widget.message.isHiddenFor(_thumb.uid)) {
            return Semantics(label: local.ncmMissing, child: unavailable);
          }
          final preview = !_brokenThumbnail && _thumb.file != null &&
              !(gif && animate && _full.file != null) && widget.message.type != MessageType.sticker;
          final task = preview ? _thumb : _full;
          final file = _video && !preview ? null : task.file;
          if (file == null) {
            if (_thumb.running || _full.running) return fallback;
            return _brokenThumbnail || _thumb.failed || _full.failed
                ? unavailable
                : fallback;
          }
          return TickerMode(
            enabled: animate,
            child: Image.file(
              file,
              fit: widget.message.type == MessageType.sticker ? BoxFit.contain : widget.fit,
              cacheWidth: NChatDownloads.instance.thumbnailWidth(widget.room),
              errorBuilder: (_, _, _) {
                _decodeFailed(task);
                return unavailable;
              },
            ),
          );
        },
      ),
    );
  }
}
