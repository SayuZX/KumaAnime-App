import 'dart:io';

import 'package:kumaanime/core/messages/messageModels.dart';
import 'package:kumaanime/core/messages/nchatModels.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/nchat/chat_info/widgets/media/media_index.dart';
import 'package:kumaanime/features/nchat/settings/controllers/settings.dart';
import 'package:kumaanime/features/nchat/settings/storage/downloads.dart';
import 'package:kumaanime/features/nchat/settings/storage/media_policy.dart'
    show mediaExtension;
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatTokens.dart';
import 'package:material_ui/material_ui.dart';
import 'package:video_compress/video_compress.dart';

class NChatSharedMediaGrid extends StatelessWidget {
  const NChatSharedMediaGrid({
    super.key,
    required this.roomId,
    required this.items,
    required this.columns,
    required this.onOpen,
    required this.onSelect,
    required this.selected,
    required this.tag,
    required this.onPointerDown,
    required this.onPointerMove,
    required this.onPointerEnd,
  });
  final ValueChanged<PointerDownEvent> onPointerDown;
  final ValueChanged<PointerMoveEvent> onPointerMove;
  final ValueChanged<PointerEvent> onPointerEnd;
  final String roomId;
  final List<SpaceAttachment> items;
  final int columns;
  final ValueChanged<SpaceAttachment> onOpen, onSelect;
  final Set<String> selected;
  final Object Function(ChatMessage) tag;

  @override
  Widget build(BuildContext context) => SliverGrid.builder(
    gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
      crossAxisCount: columns,
      mainAxisSpacing: AppSpacing.xs,
      crossAxisSpacing: AppSpacing.xs,
    ),
    itemCount: items.length,
    itemBuilder: (context, i) {
      final item = items[i];
      final message = item.message;
      final checked = selected.contains(message.id);
      final l = AppLocalizations.of(context);
      final colors = context.appColors;
      final reduced =
          AppAnimations.disabled(context) || NChatTokens.reduceMotion;
      final video = message.type == MessageType.video;
      final gif =
          message.type == MessageType.gif || mediaExtension(message) == 'gif';
      final label = video
          ? l.ncmVideos
          : gif
          ? l.ncmGifs
          : l.ncmPhotos;
      final duration = nchatDurationOf(message);
      final showDuration =
          video &&
          duration > 0 &&
          columns <= 4 &&
          MediaQuery.textScalerOf(context).scale(12) < 16;
      return TweenAnimationBuilder<double>(
        key: ValueKey(message.id),
        tween: Tween(begin: reduced ? 1 : 0, end: 1),
        duration: reduced
            ? Duration.zero
            : NChatTokens.fast + Duration(milliseconds: (i % columns) * 18),
        builder: (_, value, child) => Opacity(opacity: value, child: child),
        child: Semantics(
          button: true,
          selected: checked,
          label: '$label ${message.text}',
          child: ClipRRect(
            borderRadius: BorderRadius.circular(AppRadius.sm),
            child: Stack(
              fit: StackFit.expand,
              children: [
                Hero(
                  tag: tag(message),
                  child: NChatMediaThumbnail(room: roomId, message: message),
                ),
                if (video || gif)
                  PositionedDirectional(
                    start: AppSpacing.xs,
                    bottom: AppSpacing.xs,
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
                                nchatElapsedLabel(duration * 1000),
                                style: colors.typography.caption.copyWith(
                                  color: AppTokens.overlayIcon,
                                ),
                              ),
                          ],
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

class NChatMediaThumbnail extends StatefulWidget {
  const NChatMediaThumbnail({
    super.key,
    required this.room,
    required this.message,
  });
  final String room;
  final ChatMessage message;

  @override
  State<NChatMediaThumbnail> createState() => _NChatMediaThumbnailState();
}

class _NChatMediaThumbnailState extends State<NChatMediaThumbnail> {
  late NChatDownload _thumb, _full;
  bool _generating = false;
  bool get _video => widget.message.type == MessageType.video;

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
        oldWidget.message.mediaUrl != widget.message.mediaUrl) {
      _full.removeListener(_fullChanged);
      _bind();
    }
  }

  void _bind() {
    final manager = NChatDownloads.instance;
    _thumb = manager.task(widget.room, widget.message, thumbnail: true);
    _full = manager.task(widget.room, widget.message);
    if (_video) _full.addListener(_fullChanged);
    _load(_thumb, _full);
  }

  Future<void> _load(NChatDownload thumb, NChatDownload full) async {
    if (await thumb.start(automatic: true) != null ||
        !mounted ||
        _thumb != thumb)
      return;
    // A grid must never fetch a complete video to draw a thumbnail.
    if (!_video) {
      if (widget.message.type == MessageType.gif &&
          !NChatSettings.instance.flag('autoGif', room: widget.room))
        return;
      await full.start(automatic: true);
      return;
    }
    _fullChanged();
  }

  @override
  void dispose() {
    _full.removeListener(_fullChanged);
    super.dispose();
  }

  Future<void> _fullChanged() async {
    final original = _full.file;
    if (_generating ||
        original == null ||
        _thumb.file != null ||
        _thumb.running ||
        !(Platform.isIOS || Platform.isAndroid))
      return;
    _generating = true;
    final thumb = _thumb;
    try {
      final data = await VideoCompress.getByteThumbnail(
        original.path,
        quality: 70,
      );
      if (data != null && mounted && _thumb == thumb)
        await thumb.saveThumbnail(data);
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
    final fallback = Center(
      child: AppIcon(
        _video ? AppIcons.playCircle02 : AppIcons.image01,
        size: AppIconSize.xl,
        color: colors.textSub,
      ),
    );
    return ColoredBox(
      color: colors.layerAlt,
      child: ListenableBuilder(
        listenable: Listenable.merge([_thumb, _full]),
        builder: (_, _) {
          final file = _thumb.file ?? (_video ? null : _full.file);
          if (file == null) return fallback;
          final gif =
              widget.message.type == MessageType.gif ||
              mediaExtension(widget.message) == 'gif';
          final animate =
              !gif ||
              !NChatTokens.reduceMotion &&
                  !MediaQuery.disableAnimationsOf(context) &&
                  NChatSettings.instance.flag('autoGif', room: widget.room);
          return TickerMode(
            enabled: animate,
            child: Image.file(
              file,
              fit: BoxFit.cover,
              cacheWidth: NChatDownloads.instance.thumbnailWidth(widget.room),
              errorBuilder: (_, _, _) => fallback,
            ),
          );
        },
      ),
    );
  }
}
