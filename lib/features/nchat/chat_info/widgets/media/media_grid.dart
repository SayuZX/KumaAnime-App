import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:intl/intl.dart' show DateFormat, NumberFormat;
import 'package:kumaanime/core/messages/messageModels.dart';
import 'package:kumaanime/core/messages/nchatModels.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/nchat/chat_info/widgets/media/media_index.dart';
import 'package:kumaanime/features/nchat/chat_info/widgets/media/media_viewport.dart';
import 'package:kumaanime/features/nchat/performance/performance.dart';
import 'package:kumaanime/features/nchat/media/preparation.dart';
import 'package:kumaanime/features/nchat/settings/appearance/appearance.dart';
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
        if (message.extras['viewOnce'] == true) {
          return NChatViewOnceCard(
            key: ValueKey(message.id),
            room: roomId,
            message: message,
            compact: true,
            onTap: selected.isEmpty ? () => onOpen(item) : null,
          );
        }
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
                            color: NChatTokens.mediaScrim,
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

/// The same privacy boundary applies to the room, pinned strips and the grid.
/// Never create a cache task, a Hero or media-specific semantics for this tile.
class NChatViewOnceCard extends StatelessWidget {
  const NChatViewOnceCard({
    super.key,
    required this.room,
    required this.message,
    this.uid = '',
    this.mine = false,
    this.compact = false,
    this.onTap,
    this.metadata,
  });

  final String room, uid;
  final ChatMessage message;
  final bool mine, compact;
  final VoidCallback? onTap;
  final Widget? metadata;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final owner = uid.isNotEmpty ? uid : downloadOwner(room) ?? '';
    final viewedBy = message.extras['viewedBy'];
    final viewed = viewedBy is List && viewedBy.contains(owner);
    final canOpen = !mine && !viewed && owner.isNotEmpty &&
        owner != message.senderId && !message.deleted &&
        !message.isHiddenFor(owner) && message.mediaUrl.isNotEmpty;
    final label = viewed ? l.ncmViewed : l.ncmViewOnce;
    final look = NChatLook.of(context);
    final colors = look.bubble(mine);
    final ink = compact ? look.onSurface : viewed ? colors.timestamp : colors.text;
    final icon = AppIcon(
      viewed ? AppIcons.viewOff : AppIcons.timer01,
      color: ink,
      size: AppIconSize.lg,
    );
    final open = canOpen ? onTap : null;
    return Semantics(
      label: compact ? label : null,
      button: open != null,
      child: Material(
        color: compact ? look.surface : Colors.transparent,
        child: InkWell(
          onTap: open,
          child: compact
              ? Tooltip(
                  message: label,
                  excludeFromSemantics: true,
                  child: Center(child: icon),
                )
              : Padding(
                  padding: const EdgeInsets.all(AppSpacing.md),
                  child: Row(
                    spacing: AppSpacing.md,
                    children: [
                      icon,
                      Expanded(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          spacing: AppSpacing.xs,
                          children: [
                            Text(label, style: context.appColors.typography.bodyStrong.copyWith(color: ink)),
                            if (metadata case final status?)
                              Align(alignment: AlignmentDirectional.centerEnd, child: status),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
        ),
      ),
    );
  }
}

class NChatMediaThumbnail extends StatelessWidget {
  const NChatMediaThumbnail({
    super.key,
    required this.room,
    required this.message,
    this.fit = BoxFit.cover,
    this.thumbnailOnly = false,
    this.bubble = false,
  });
  final String room;
  final ChatMessage message;
  final BoxFit fit;
  final bool thumbnailOnly, bubble;

  @override
  Widget build(BuildContext context) {
    if (message.extras['viewOnce'] == true) {
      return NChatViewOnceCard(room: room, message: message, compact: true);
    }
    return _ThumbnailImage(
      key: ValueKey((room, message.id, message.mediaUrl, message.type,
          message.extras['thumbnailUrl'], message.deleted, message.expiresAt,
          message.hiddenFor, thumbnailOnly)),
      source: this,
    );
  }
}

class _ThumbnailImage extends StatefulWidget {
  const _ThumbnailImage({super.key, required this.source});
  final NChatMediaThumbnail source;

  @override
  State<_ThumbnailImage> createState() => _ThumbnailImageState();
}

class _ThumbnailImageState extends State<_ThumbnailImage> {
  NChatMediaThumbnail get source => widget.source;
  late final NChatDownload _thumb, _full;
  bool _generating = false;
  Timer? _deferred;
  bool _brokenThumbnail = false;
  bool _active = false;
  bool get _video => source.message.type == MessageType.video;
  late final bool _gif = source.message.type == MessageType.gif ||
      mediaExtension(source.message) == 'gif';

  @override
  void initState() {
    super.initState();
    final manager = NChatDownloads.instance;
    _thumb = manager.task(source.room, source.message, thumbnail: true);
    _full = manager.task(source.room, source.message);
    _thumb.addListener(_changed);
    _full.addListener(_changed);
    _state = _snapshot;
  }

  // Byte notifications should only repaint the transfer ring, not the image.
  late (String?, String?, bool, bool, bool) _state;
  (String?, String?, bool, bool, bool) get _snapshot => (
    _thumb.file?.path, _full.file?.path, _full.running, _thumb.running,
    _thumb.failed || _full.failed,
  );

  void _changed() {
    final current = _snapshot;
    if (current == _state) return;
    final acquired = current.$2 != null && current.$2 != _state.$2;
    _state = current;
    if (!_active) return;
    setState(() {});
    if (acquired) unawaited(_fullChanged());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final active = NChatPerformance.active(context);
    if (_active == active) return;
    _active = active;
    _deferred?.cancel();
    if (!active || _thumb.file != null && !_brokenThumbnail) return;
    final delay = source.bubble || _full.file != null
        ? Duration.zero
        : switch (NChatPerformance.tier.value) {
      NChatTier.lite => const Duration(milliseconds: 90),
      NChatTier.balanced => const Duration(milliseconds: 40),
      NChatTier.high => Duration.zero,
    };
    if (delay == Duration.zero) {
      unawaited(_load());
    } else {
      _deferred = Timer(delay, _load);
    }
  }

  Future<void> _load() async {
    if (!_brokenThumbnail &&
        (_thumb.file != null || await _thumb.start(automatic: true) != null)) {
      return;
    }
    if (!mounted || !_active) return;
    if (_video || source.thumbnailOnly || _gif &&
        (NChatTokens.reduceMotion || MediaQuery.disableAnimationsOf(context) ||
         !NChatSettings.instance.flag('autoGif', room: source.room))) {
      await _fullChanged();
      return;
    }
    if (_full.file == null) await _full.start(automatic: true);
    if (mounted && _active) await _fullChanged();
  }

  void _decodeFailed(NChatDownload task) {
    if (task != _thumb || _brokenThumbnail) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _brokenThumbnail) return;
      setState(() => _brokenThumbnail = true);
      if (_active) unawaited(_load());
    });
  }

  @override
  void dispose() {
    _deferred?.cancel();
    _thumb.removeListener(_changed);
    _full.removeListener(_changed);
    super.dispose();
  }

  Future<void> _fullChanged() async {
    final original = _full.file;
    if (!_active ||
        _generating ||
        original == null ||
        _thumb.file != null ||
        _thumb.running || _brokenThumbnail ||
        source.message.type == MessageType.sticker)
      return;
    _generating = true;
    try {
      if (_full.original) {
        // `original` guarantees a local-only thumbnail. Offline gallery
        // access must not depend on Wi-Fi or automatic transfer policy.
        await _thumb.start();
        return;
      }
      final data = await MediaPreparation.thumbnail(original, source.message,
          NChatDownloads.instance.thumbnailWidth(source.room));
      if (data != null && mounted && _full.file?.path == original.path) {
        await _thumb.saveThumbnail(data);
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
    final tier = NChatPerformance.watch(context);
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final local = AppLocalizations.of(context);
    final animate = !gif ||
        !source.thumbnailOnly && !NChatTokens.reduceMotion &&
            !MediaQuery.disableAnimationsOf(context) &&
            NChatSettings.instance.flag('autoGif', room: source.room);
    Widget unavailable() => Center(
      child: AppIcon(
        _video ? AppIcons.videoOff : AppIcons.imageNotFound01,
        semanticLabel: local.roomNoPreview,
        size: AppIconSize.xl,
        color: colors.textSub,
      ),
    );
    if (!_active) return ColoredBox(color: colors.layer);
    if (source.message.deleted || source.message.isHiddenFor(_thumb.uid)) {
      return Semantics(label: local.ncmMissing, child: unavailable());
    }
    final sticker = source.message.type == MessageType.sticker;
    final preview = !_brokenThumbnail && _thumb.file != null &&
        !(gif && animate && _full.file != null) && !sticker;
    final task = preview ? _thumb : _full;
    final file = !preview && (_video || gif && !animate) ? null : task.file;
    if (file == null) {
      final failed = !_thumb.running && !_full.running &&
          (_brokenThumbnail || _thumb.failed || _full.failed);
      if (source.bubble && !sticker) {
        return DecoratedBox(
          decoration: BoxDecoration(
            gradient: RadialGradient(
              center: AlignmentDirectional.topStart,
              radius: 1.4,
              colors: [colors.accentSoft, colors.layerAlt, colors.layer],
            ),
          ),
          child: failed ? unavailable() : null,
        );
      }
      return ColoredBox(
        color: colors.layer,
        child: failed
            ? unavailable()
            : Center(
                child: AppIcon(
                  _video ? AppIcons.video01 : gif ? AppIcons.gif01 : AppIcons.image01,
                  size: AppIconSize.xl,
                  color: colors.muted,
                ),
              ),
      );
    }
    final blur = tier != NChatTier.lite && source.bubble && !sticker && !gif &&
        !NChatLook.of(context).noBlur && AppTokens.glassBlurEnabled;
    final pending = blur && preview && _full.running && _full.file == null;
    final soften = blur && !NChatTokens.reduceMotion && !AppAnimations.disabled(context);
    final cap = NChatDownloads.instance.thumbnailWidth(source.room);
    final height = source.message.extras['height'];
    final width = source.message.extras['width'];
    final constrainHeight = !sticker && height is num && width is num && height > width && width > 0;
    return ColoredBox(
      color: colors.layer,
      child: LayoutBuilder(builder: (_, bounds) {
        final edge = thumbnailDecodeWidth(
          constrainHeight ? bounds.maxHeight : bounds.maxWidth, dpr, cap, tier,
        );
        return Image.file(
        file,
        fit: sticker ? BoxFit.contain : source.fit,
        cacheWidth: constrainHeight ? null : edge,
        cacheHeight: constrainHeight ? edge : null,
        excludeFromSemantics: true,
        frameBuilder: !soften && !pending ? null : (_, child, frame, synchronous) {
          if (frame == null || synchronous && !pending) return child;
          if (pending) return _soften(child, AppSpacing.xs);
          return TweenAnimationBuilder<double>(
            tween: Tween<double>(begin: AppSpacing.xs, end: 0),
            duration: NChatTokens.fast,
            curve: AppAnimations.curve,
            child: child,
            builder: (_, sigma, image) => sigma == 0 ? image! : _soften(image!, sigma),
          );
        },
        errorBuilder: (_, _, _) {
          _decodeFailed(task);
          return unavailable();
        },
        );
      }),
    );
  }

  Widget _soften(Widget image, double sigma) => ClipRect(
    child: ImageFiltered(
      imageFilter: ui.ImageFilter.blur(
        sigmaX: sigma,
        sigmaY: sigma,
        tileMode: ui.TileMode.clamp,
      ),
      child: image,
    ),
  );
}
