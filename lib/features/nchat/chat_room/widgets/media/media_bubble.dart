import 'dart:async';
import 'dart:math' as math;

import 'package:kumaanime/core/messages/messageModels.dart';
import 'package:kumaanime/core/messages/nchatModels.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/nchat/chat_info/widgets/media/media_grid.dart' show NChatMediaThumbnail;
import 'package:kumaanime/features/nchat/chat_info/widgets/media/transfer_control.dart';
import 'package:kumaanime/features/nchat/media/reference.dart';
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
  bool get _video => widget.message.type == MessageType.video;
  bool get _gif => widget.message.type == MessageType.gif || mediaExtension(widget.message) == 'gif';
  bool get _sticker => widget.message.type == MessageType.sticker;
  bool _active = false;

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
        oldWidget.message.deleted != widget.message.deleted ||
        oldWidget.message.hiddenFor != widget.message.hiddenFor ||
        oldWidget.message.expiresAt != widget.message.expiresAt) {
      _bind();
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
    _download = NChatDownloads.instance.task(widget.room, widget.message);
    if (_active) _load();
  }

  void _load() {
    if (!_download.expired && ((_video && mediaIdOf(widget.message.mediaUrl) != null) || _sticker)) {
      unawaited(_download.start(automatic: true));
    }
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final message = widget.message;
    final reduced = MediaQuery.disableAnimationsOf(context) || NChatTokens.reduceMotion;
    final play = _video || _gif && (reduced || !NChatSettings.instance.flag('autoGif', room: widget.room));
    final duration = nchatDurationOf(message);
    final bytes = nchatFileSizeOf(message);
    final details = [
      if (message.extras['mediaQuality'] == 'hd') loc.ncmHd,
      if (_video && duration > 0) nchatElapsedLabel(duration * 1000),
      if (_video && bytes > 0) nchatFileSizeLabel(bytes),
    ].join(' · ');
    final preview = ClipRRect(
      borderRadius: BorderRadius.circular(NChatTokens.mediaRadius),
      child: SizedBox.fromSize(
        size: widget.size,
        child: Stack(
          fit: StackFit.expand,
          children: [
            NChatMediaThumbnail(room: widget.room, message: message),
            ListenableBuilder(
              listenable: _download,
              builder: (context, _) {
                final expired = _download.expired && _download.file == null;
                final downloadable = _download.file == null;
                final label = expired ? loc.ncmExpired : details;
                final cancel = _download.running || _download.paused;
                return Stack(
                  alignment: Alignment.center,
                  children: [
                    if (label.isNotEmpty && widget.size.height >= 88)
                      PositionedDirectional(
                        start: AppSpacing.xs, top: AppSpacing.xs, end: AppSpacing.xs,
                        child: Align(
                          alignment: AlignmentDirectional.topStart,
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                color: Colors.black.withValues(alpha: .75),
                                borderRadius: BorderRadius.circular(NChatTokens.metaChipRadius),
                              ),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm, vertical: AppSpacing.xs),
                                child: Text(label, style: AppTypography.caption.copyWith(color: AppTokens.overlayIcon, fontWeight: FontWeight.w600)),
                              ),
                            ),
                          ),
                        ),
                      ),
                    AnimatedSwitcher(
                      duration: reduced ? Duration.zero : NChatTokens.fast,
                      child: !downloadable && !play ? const SizedBox.shrink() : Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          NChatTransferControl(
                            task: _download,
                            readyIcon: AppIcons.play,
                            readyLabel: loc.ncmPlay,
                            onReady: play ? widget.onTap : null,
                            overlay: true,
                          ),
                          if (cancel && widget.size.width >= AppSpacing.touchTarget * 2 + AppSpacing.sm) ...[
                            const SizedBox(width: AppSpacing.sm),
                            AppIconButton(
                              icon: AppIcons.cancel01,
                              tooltip: loc.ncCancel,
                              color: AppTokens.overlayIcon,
                              backgroundColor: Colors.black.withValues(alpha: .75),
                              onPressed: _download.cancel,
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                );
              },
            ),
          ],
        ),
      ),
    );
    return Semantics(
      image: true,
      button: widget.onTap != null,
      label: [
        if (_video) loc.msgPreviewVideo else if (_gif) loc.msgPreviewGif else if (_sticker) loc.msgPreviewSticker else loc.msgPreviewPhoto,
        if (details.isNotEmpty) details,
      ].join(' · '),
      child: GestureDetector(
        onTap: widget.onTap,
        onLongPress: widget.onLongPress,
        child: widget.hero && widget.onTap != null && !reduced
            ? Hero(tag: 'media:${widget.room}:${message.id}', child: preview)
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
  Widget build(BuildContext context) => SizedBox(
    width: width,
    child: LayoutBuilder(builder: (context, constraints) {
      final actualWidth = math.min(width, constraints.maxWidth);
      final maxColumns = ((actualWidth + AppSpacing.xs) / (AppSpacing.touchTarget + AppSpacing.xs))
          .floor().clamp(1, items.length <= 4 ? 2 : 3);
      final count = (items.length / maxColumns).ceil();
      final rows = <Widget>[];
      var offset = 0;
      for (var row = 0; row < count; row++) {
        final columns = (items.length - offset) ~/ (count - row);
        final extent = (actualWidth - AppSpacing.xs * (columns - 1)) / columns;
        final height = columns == 1 ? actualWidth * .58 : extent;
        if (row > 0) rows.add(const SizedBox(height: AppSpacing.xs));
        rows.add(Row(children: [
          for (var i = 0; i < columns; i++) ...[
            if (i > 0) const SizedBox(width: AppSpacing.xs),
            Expanded(child: _cell(items[offset + i], Size(extent, height))),
          ],
        ]));
        offset += columns;
      }
      return Column(mainAxisSize: MainAxisSize.min, children: rows);
    }),
  );

  Widget _cell(ChatMessage item, Size size) => NChatMediaBubble(
    key: ValueKey(item.id),
    room: room,
    message: item,
    size: size,
    onTap: open == null ? null : () => open!(item),
    onLongPress: actions == null ? null : () => actions!(item),
  );
}
