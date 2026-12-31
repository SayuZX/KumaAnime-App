import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:kumaanime/core/messages/messageModels.dart';
import 'package:kumaanime/core/messages/nchatModels.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/nchat/chat_info/widgets/media/media_grid.dart'
    show NChatMediaThumbnail, NChatViewOnceCard;
import 'package:kumaanime/features/nchat/media/preparation.dart';
import 'package:kumaanime/features/nchat/media/reference.dart';
import 'package:kumaanime/features/nchat/media/upload_indicator.dart';
import 'package:kumaanime/features/nchat/media/widgets/media_album.dart';
import 'package:kumaanime/features/nchat/media/widgets/media_progress.dart';
import 'package:kumaanime/features/nchat/settings/controllers/settings.dart';
import 'package:kumaanime/features/nchat/settings/storage/downloads.dart';
import 'package:kumaanime/features/nchat/settings/storage/media_policy.dart';
import 'package:kumaanime/features/nchat/widgets/room_outbox.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatTokens.dart';
import 'package:material_ui/material_ui.dart';

class NChatMediaBubble extends StatefulWidget {
  const NChatMediaBubble({
    super.key,
    required this.room,
    required this.message,
    required this.size,
    this.pending,
    this.canRetry = false,
    this.onTap,
    this.onLongPress,
    this.onDoubleTap,
    this.hero = true,
    this.albumPosition,
    this.myUid = '',
  });

  final String room;
  final ChatMessage message;
  final Size size;
  final PendingText? pending;
  final bool canRetry;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final VoidCallback? onDoubleTap;
  final bool hero;
  final String? albumPosition;
  final String myUid;

  @override
  State<NChatMediaBubble> createState() => _MediaState();
}

class _MediaState extends State<NChatMediaBubble> {
  NChatDownload? _download;
  String? _path;
  Future<Uint8List?>? _cover;
  bool _active = false;
  bool get _once => widget.message.extras['viewOnce'] == true;
  bool get _video => widget.message.type == MessageType.video;
  bool get _gif =>
      widget.message.type == MessageType.gif ||
      mediaExtension(widget.message) == 'gif';
  bool get _sticker => widget.message.type == MessageType.sticker;

  @override
  void initState() {
    super.initState();
    _bind();
  }

  @override
  void didUpdateWidget(NChatMediaBubble oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.room != widget.room ||
        oldWidget.message.extras['viewOnce'] !=
            widget.message.extras['viewOnce'] ||
        widget.pending?.localPath != _path ||
        oldWidget.message.mediaUrl != widget.message.mediaUrl ||
        oldWidget.message.id != widget.message.id ||
        oldWidget.message.type != widget.message.type ||
        oldWidget.message.deleted != widget.message.deleted ||
        oldWidget.message.hiddenFor != widget.message.hiddenFor ||
        oldWidget.message.expiresAt != widget.message.expiresAt) {
      _bind();
    } else if (_active && _video && _path != null && _cover == null) {
      _load();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final active = TickerMode.valuesOf(context).enabled;
    if (active && !_active) _load();
    _active = active;
  }

  void _bind() {
    _cover = null;
    if (_once) {
      _path = null;
      _download = null;
      return;
    }
    _path = widget.pending?.localPath;
    _download = _path == null && widget.room.isNotEmpty
        ? NChatDownloads.instance.task(widget.room, widget.message)
        : null;
    if (_active) _load();
  }

  void _load() {
    if (_once) return;
    final task = _download;
    if (task != null &&
        !task.expired &&
        ((_video && mediaIdOf(widget.message.mediaUrl) != null) || _sticker)) {
      unawaited(task.start(automatic: true));
    }
    if (_video && _path != null && widget.pending?.saving != true) {
      _cover ??= MediaPreparation.thumbnail(
        File(_path!),
        widget.message,
        NChatDownloads.instance.thumbnailWidth(widget.room),
      );
    }
  }

  BoxFit get _fit {
    if (widget.albumPosition != null) return BoxFit.cover;
    final w = widget.message.extras['width'];
    final h = widget.message.extras['height'];
    // A panorama or long screenshot can hit the touch-target or height cap.
    // Preserve the whole original instead of cropping it to that safe frame.
    if (w is! num || h is! num || w <= 0 || h <= 0) return BoxFit.contain;
    final expected = widget.size.width * h / w;
    return (widget.size.height - expected).abs() < 1
        ? BoxFit.cover
        : BoxFit.contain;
  }

  Widget _preview(BuildContext context, bool animate) {
    final message = widget.message;
    if (_download != null) {
      return NChatMediaThumbnail(
        room: widget.room,
        message: message,
        fit: _fit,
        bubble: true,
      );
    }
    final palette = context.appColors;
    final fallback = ColoredBox(
      color: palette.layerAlt,
      child: Center(
        child: AppIcon(
          _video ? AppIcons.video01 : AppIcons.imageNotFound01,
          color: palette.textSub,
          semanticLabel: AppLocalizations.of(context).roomNoPreview,
        ),
      ),
    );
    if (_video) {
      final cover = _cover;
      if (cover == null) return fallback;
      return FutureBuilder<Uint8List?>(
        future: cover,
        builder: (_, snapshot) => snapshot.data == null
            ? fallback
            : Image.memory(
                snapshot.data!,
                fit: _fit,
                excludeFromSemantics: true,
              ),
      );
    }
    final path = _path;
    if (path == null &&
        (mediaIdOf(message.mediaUrl) != null ||
            mediaUri(message.mediaUrl) == null)) {
      return fallback;
    }
    final dpr = MediaQuery.devicePixelRatioOf(context);
    return TickerMode(
      enabled: animate,
      child: Image(
        key: ValueKey((widget.room, message.id)),
        gaplessPlayback: path != null,
        image: ResizeImage(
          path == null
              ? CachedNetworkImageProvider(message.mediaUrl)
              : FileImage(File(path)),
          width: math.max(1, (widget.size.width * dpr).ceil()),
          height: math.max(1, (widget.size.height * dpr).ceil()),
          policy: ResizeImagePolicy.fit,
        ),
        fit: _fit,
        excludeFromSemantics: true,
        errorBuilder: (_, _, _) => fallback,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final message = widget.message;
    if (_once) {
      return SizedBox.fromSize(
        size: widget.size,
        child: NChatViewOnceCard(
          room: widget.room,
          uid: widget.myUid,
          message: message,
          compact:
              widget.albumPosition != null ||
              widget.size.width < AppSpacing.touchTarget * 3 ||
              widget.size.height <
                  MediaQuery.textScalerOf(context)
                          .scale(AppSpacing.touchTarget) +
                      AppSpacing.xxxl,
          onTap: widget.pending == null ? widget.onTap : null,
        ),
      );
    }
    final loc = AppLocalizations.of(context);
    final reduced =
        MediaQuery.disableAnimationsOf(context) || NChatTokens.reduceMotion;
    final animate =
        !_gif ||
        !reduced && NChatSettings.instance.flag('autoGif', room: widget.room);
    final play = _video || !animate;
    final duration = nchatDurationOf(message);
    final bytes = nchatFileSizeOf(message);
    final details = [
      if (message.extras['mediaQuality'] == 'hd') loc.ncmHd,
      if (_video && duration > 0) nchatElapsedLabel(duration * 1000),
      if (_video && bytes > 0) nchatFileSizeLabel(bytes),
    ].join(' · ');
    final pending = widget.pending;
    final task = _download;
    final preview = _preview(context, animate);
    final interactive = pending == null && widget.onTap != null;
    return Semantics(
      image: true,
      button: interactive,
      label: [
        if (_video)
          loc.msgPreviewVideo
        else if (_gif)
          loc.msgPreviewGif
        else if (_sticker)
          loc.msgPreviewSticker
        else
          loc.msgPreviewPhoto,
        if (widget.albumPosition case final position?) position,
        if (details.isNotEmpty) details,
      ].join(' · '),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: interactive ? widget.onTap : null,
        onLongPress: widget.onLongPress,
        onSecondaryTap: widget.onLongPress,
        onDoubleTap: widget.onDoubleTap,
        child: SizedBox.fromSize(
          size: widget.size,
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (widget.hero && interactive && !reduced)
                Hero(tag: 'media:${widget.room}:${message.id}', child: preview)
              else
                preview,
              if (pending != null && pending.serverId == null)
                MediaUploadIndicator(
                  item: pending,
                  room: widget.room,
                  canRetry: widget.canRetry,
                  overlay: true,
                )
              else if (pending == null &&
                  (task != null || play || details.isNotEmpty))
                NChatMediaProgress(
                  task: task,
                  size: widget.size,
                  details: details,
                  play: play && interactive ? widget.onTap : null,
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class NChatAlbum extends StatelessWidget {
  const NChatAlbum({
    super.key,
    required this.items,
    required this.width,
    required this.room,
    this.myUid = '',
    this.pending = const [],
    this.canRetry = false,
    this.open,
    this.actions,
    this.onDoubleTap,
  });
  final List<ChatMessage> items;
  final String room;
  final String myUid;
  final double width;
  final List<PendingText> pending;
  final bool canRetry;
  final ValueChanged<ChatMessage>? open;
  final ValueChanged<ChatMessage>? actions;
  final ValueChanged<ChatMessage>? onDoubleTap;

  @override
  Widget build(BuildContext context) => NChatMediaAlbumLayout(
    items: items,
    width: width,
    cell: (index, size) => _cell(context, index, size),
  );

  Widget _cell(BuildContext context, int index, Size size) {
    final item = items[index];
    final staged = pending.isEmpty || item.mediaUrl.isNotEmpty
        ? null
        : pending.where((p) => p.message == item).firstOrNull;
    return NChatMediaBubble(
      key: ValueKey(item.id),
      room: room,
      myUid: myUid,
      albumPosition: AppLocalizations.of(context)
          .roomAlbumIndex(index + 1, items.length),
      message: item,
      size: size,
      pending: staged,
      canRetry: canRetry,
      onTap: staged != null || open == null ? null : () => open!(item),
      onLongPress: staged != null || actions == null
          ? null
          : () => actions!(item),
      onDoubleTap: staged != null || onDoubleTap == null
          ? null
          : () => onDoubleTap!(item),
    );
  }
}
