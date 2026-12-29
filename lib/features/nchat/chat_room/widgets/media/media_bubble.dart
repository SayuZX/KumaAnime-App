import 'dart:async';

import 'package:kumaanime/core/messages/messageModels.dart';
import 'package:kumaanime/features/nchat/chat_info/widgets/media/media_grid.dart'
    show NChatMediaThumbnail;
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/nchat/settings/controllers/settings.dart';
import 'package:kumaanime/features/nchat/settings/storage/downloads.dart';
import 'package:kumaanime/features/nchat/settings/storage/media_policy.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatTokens.dart';
import 'package:material_ui/material_ui.dart';

class NChatMediaBubble extends StatefulWidget {
  const NChatMediaBubble({
    super.key,
    required this.room,
    required this.message,
    required this.size,
    this.onTap,
    this.onLongPress,
    this.hero = true,
  });
  final String room;
  final ChatMessage message;
  final Size size;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final bool hero;

  @override
  State<NChatMediaBubble> createState() => _MediaState();
}

class _MediaState extends State<NChatMediaBubble> {
  late NChatDownload _download;
  int _width = 0;
  bool get _video => widget.message.type == MessageType.video;
  bool get _gif => widget.message.type == MessageType.gif;

  @override
  void initState() {
    super.initState();
    _bind();
  }

  @override
  void didUpdateWidget(NChatMediaBubble oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.room != widget.room ||
        oldWidget.message.mediaUrl != widget.message.mediaUrl ||
        oldWidget.message.id != widget.message.id ||
        _width != NChatDownloads.instance.thumbnailWidth(widget.room))
      _bind();
  }

  void _bind() {
    final storage = NChatDownloads.instance;
    _width = storage.thumbnailWidth(widget.room);
    final thumbnail =
        !_gif && (_video || thumbnailUri(widget.message, _width) != null);
    final task = _download = storage.task(
      widget.room,
      widget.message,
      thumbnail: thumbnail,
    );
    if (_gif &&
        (!NChatSettings.instance.flag('autoGif', room: widget.room) ||
            NChatTokens.reduceMotion)) {
      unawaited(task.cached);
      return;
    }
    unawaited(
      task.start(automatic: true).then((file) {
        if (!mounted ||
            file != null ||
            task != _download ||
            !thumbnail ||
            _video ||
            task.paused ||
            !task.failed)
          return;
        setState(() => _download = storage.task(widget.room, widget.message));
        unawaited(_download.start(automatic: true));
      }),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final loc = AppLocalizations.of(context);
    final preview = ClipRRect(
      borderRadius: BorderRadius.circular(NChatTokens.mediaRadius),
      child: SizedBox.fromSize(
        size: widget.size,
        child: ColoredBox(
          color: colors.layerAlt,
          child: ListenableBuilder(
            listenable: _download,
            builder: (context, _) {
              final local = _download.file;
              final play =
                  _video ||
                  _gif &&
                      (MediaQuery.disableAnimationsOf(context) ||
                          NChatTokens.reduceMotion ||
                          !NChatSettings.instance.flag(
                            'autoGif',
                            room: widget.room,
                          ));
              return Stack(
                fit: StackFit.expand,
                children: [
                  if (_video && local == null)
                    NChatMediaThumbnail(
                      room: widget.room,
                      message: widget.message,
                    ),
                  if (local != null)
                    TickerMode(
                      enabled: !_gif || !play,
                      child: Image.file(
                        local,
                        fit: BoxFit.cover,
                        cacheWidth: _width,
                        errorBuilder: (_, _, _) => Center(
                          child: AppIcon(
                            AppIcons.imageNotFound01,
                            color: colors.textSub,
                          ),
                        ),
                      ),
                    ),
                  if (_download.running && local == null)
                    Center(
                      child: Stack(
                        alignment: Alignment.center,
                        children: [
                          CircularProgressIndicator(
                            value: _download.progress,
                            strokeWidth: 2,
                          ),
                          AppIconButton(
                            icon: AppIcons.pause,
                            tooltip: loc.dlPause,
                            onPressed: _download.pause,
                          ),
                        ],
                      ),
                    )
                  else if (play || local == null)
                    Center(
                      child: AppIconButton(
                        tonal: true,
                        icon: play ? AppIcons.play : AppIcons.download01,
                        tooltip: play
                            ? loc.musicPlay
                            : _download.failed
                            ? loc.retry
                            : loc.roomDownload,
                        onPressed: play
                            ? widget.onTap
                            : () => _download.start(),
                      ),
                    ),
                ],
              );
            },
          ),
        ),
      ),
    );
    return Semantics(
      image: true,
      button: widget.onTap != null,
      label: _video
          ? loc.msgPreviewVideo
          : _gif
          ? loc.msgPreviewGif
          : loc.msgPreviewPhoto,
      child: GestureDetector(
        onTap: widget.onTap,
        onLongPress: widget.onLongPress,
        child:
            widget.hero &&
                widget.onTap != null &&
                !MediaQuery.disableAnimationsOf(context) &&
                !NChatTokens.reduceMotion
            ? Hero(
                tag: 'media:${widget.room}:${widget.message.id}',
                child: preview,
              )
            : preview,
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
    this.open,
    this.actions,
  });
  final List<ChatMessage> items;
  final String room;
  final double width;
  final ValueChanged<ChatMessage>? open;
  final ValueChanged<ChatMessage>? actions;
  @override
  Widget build(BuildContext context) {
    final columns = items.length <= 4 ? 2 : 3;
    final extent = ((width - AppSpacing.xs * (columns - 1)) / columns).clamp(
      0.0,
      width,
    );
    return SizedBox(
      width: width,
      child: Wrap(
        spacing: AppSpacing.xs,
        runSpacing: AppSpacing.xs,
        children: [
          for (final item in items)
            NChatMediaBubble(
              key: ValueKey(item.id),
              room: room,
              message: item,
              size: Size.square(extent),
              onTap: open == null ? null : () => open!(item),
              onLongPress: actions == null ? null : () => actions!(item),
            ),
        ],
      ),
    );
  }
}
