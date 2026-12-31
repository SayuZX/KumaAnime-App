import 'dart:async';
import 'dart:io';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/gestures.dart' show DeviceGestureSettings;
import 'package:kumaanime/core/music/services/artwork_palette_service.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/nchat/chat_info/widgets/media/media_grid.dart';
import 'package:kumaanime/features/nchat/chat_info/widgets/media/transfer_control.dart';
import 'package:kumaanime/features/nchat/media/reference.dart';
import 'package:kumaanime/features/nchat/settings/storage/downloads.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatTokens.dart';
import 'package:material_ui/material_ui.dart';

/// Only the active photo owns a full-size decode and a transformation controller.
class NChatPhotoViewerPage extends StatefulWidget {
  const NChatPhotoViewerPage({
    super.key,
    required this.url,
    required this.onZoom,
    this.controls = true,
    this.download,
    this.viewOnceFile,
  });

  final String url;
  final ValueChanged<bool> onZoom;
  final bool controls;
  final NChatDownload? download;
  final File? viewOnceFile;

  @override
  State<NChatPhotoViewerPage> createState() => _NChatPhotoViewerPageState();
}

class _NChatPhotoViewerPageState extends State<NChatPhotoViewerPage> {
  final _zoom = TransformationController();
  final _cancelPalette = ValueNotifier<int>(0);
  Orientation? _orientation;
  Offset _focalPoint = Offset.zero;
  bool _zoomed = false;
  int _attempt = 0;
  File? _file;
  ImageProvider? _sampled;
  Color _backdrop = Colors.black;

  @override
  void initState() {
    super.initState();
    _zoom.addListener(_onTransform);
    _bind();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final orientation = MediaQuery.orientationOf(context);
    if (_zoomed && orientation != _orientation) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _zoom.value = Matrix4.identity();
      });
    }
    _orientation = orientation;
  }

  @override
  void didUpdateWidget(NChatPhotoViewerPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.download != oldWidget.download ||
        widget.viewOnceFile != oldWidget.viewOnceFile ||
        widget.url != oldWidget.url) {
      _unbind(oldWidget);
      _bind();
    }
  }

  void _bind() {
    final task = widget.download;
    if (widget.viewOnceFile != null ||
        task == null ||
        task.message.extras['viewOnce'] == true)
      return;
    _file = task.file;
    task.addListener(_onFileChanged);
    if (_file == null && !task.paused && !task.expired) unawaited(task.start());
  }

  void _onFileChanged() {
    final file = widget.download?.file;
    if (_file?.path == file?.path) return;
    if (file == null) {
      _sampled = null;
      _cancelPalette.value++;
    }
    setState(() => _file = file);
  }

  void _unbind(NChatPhotoViewerPage page) {
    page.download?.removeListener(_onFileChanged);
    final once = page.viewOnceFile;
    if (once != null) unawaited(FileImage(once).evict());
    _file = null;
    _sampled = null;
    _backdrop = Colors.black;
    _cancelPalette.value++;
  }

  @override
  void dispose() {
    _unbind(widget);
    _cancelPalette.dispose();
    _zoom.dispose();
    super.dispose();
  }

  void _onTransform() {
    final zoomed = _zoom.value.getMaxScaleOnAxis() > 1.01;
    if (_zoomed == zoomed) return;
    setState(() => _zoomed = zoomed);
    widget.onZoom(zoomed);
  }

  void _toggleZoom() {
    const factor = 2.6;
    final offset = _focalPoint * (1 - factor);
    _zoom.value = _zoomed
        ? Matrix4.identity()
        : (Matrix4.identity()
            ..translateByDouble(offset.dx, offset.dy, 0, 1)
            ..scaleByDouble(factor, factor, factor, 1));
  }

  Future<void> _sample(ImageProvider source) async {
    _sampled = source;
    final palette = await ArtworkPaletteService.instance.extractImage(
      source,
      cancel: _cancelPalette,
    );
    if (!mounted || palette == null || _sampled != source) return;
    setState(
      () => _backdrop = Color.alphaBlend(
        palette.primary.withValues(alpha: .20),
        Colors.black,
      ),
    );
  }

  Future<void> _retry() async {
    final task = widget.download;
    if (task == null) {
      await CachedNetworkImage.evictFromCache(widget.url);
    } else if (!task.original && task.file != null) {
      await task.clear();
    }
    if (!mounted || widget.download != task) return;
    setState(() => _attempt++);
    if (task != null) unawaited(task.start());
  }

  Widget _failure({bool retry = false}) {
    final l = AppLocalizations.of(context);
    return Center(
      child: retry
          ? Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  l.ncmLoadFailed,
                  textAlign: TextAlign.center,
                  style: AppTypography.body.copyWith(
                    color: AppTokens.overlayIcon,
                  ),
                ),
                TextButton.icon(
                  onPressed: _retry,
                  style: TextButton.styleFrom(
                    foregroundColor: AppTokens.overlayIcon,
                  ),
                  icon: const AppIcon(AppIcons.repeat),
                  label: Text(l.retry),
                ),
              ],
            )
          : Text(
              l.ncmMissing,
              style: AppTypography.body.copyWith(color: AppTokens.overlayIcon),
            ),
    );
  }

  Widget _image() {
    final once = widget.viewOnceFile;
    if (once != null) {
      return Image.file(
        once,
        fit: BoxFit.contain,
        errorBuilder: (_, _, _) => _failure(),
      );
    }
    final task = widget.download;
    if ((task == null && mediaIdOf(widget.url) != null) ||
        task?.message.extras['viewOnce'] == true) {
      return _failure();
    }
    Widget preview() => task == null
        ? const Center(
            child: AppIcon(
              AppIcons.image01,
              color: AppTokens.overlayIcon,
              size: AppIconSize.xl,
            ),
          )
        : NChatMediaThumbnail(
            room: task.room,
            message: task.message,
            fit: BoxFit.contain,
            thumbnailOnly: true,
          );
    final file = _file;
    if (task != null && file == null) return preview();
    final ImageProvider source = file == null
        ? CachedNetworkImageProvider(widget.url)
        : FileImage(file);
    // Fit both axes: a portrait panorama must not decode to an unbounded height.
    final physical =
        MediaQuery.sizeOf(context).longestSide *
        MediaQuery.devicePixelRatioOf(context);
    final edge = (physical * (_zoomed ? 2 : 1)).ceil().clamp(
      960,
      _zoomed ? 3584 : 2304,
    );
    return Image(
      key: ValueKey(_attempt),
      image: ResizeImage(
        source,
        width: edge,
        height: edge,
        policy: ResizeImagePolicy.fit,
      ),
      fit: BoxFit.contain,
      gaplessPlayback: true,
      frameBuilder: (_, child, frame, _) {
        if (frame == null && _sampled != source) return preview();
        if (_sampled != source) unawaited(_sample(source));
        return child;
      },
      errorBuilder: (_, _, _) => _failure(retry: true),
    );
  }

  @override
  Widget build(BuildContext context) {
    final reduced =
        NChatTokens.reduceMotion || MediaQuery.disableAnimationsOf(context);
    final task = widget.download;
    final media = MediaQuery.of(context);
    return AnimatedContainer(
      duration: reduced ? Duration.zero : NChatTokens.normal,
      color: _backdrop,
      child: Stack(
        fit: StackFit.expand,
        children: [
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onDoubleTapDown: (details) => _focalPoint = details.localPosition,
            onDoubleTap: _toggleZoom,
            // InteractiveViewer still competes for pans when panEnabled is
            // false. At fit scale, reserve one-finger drags for the parent;
            // pinch recognition uses span, not the pan slop.
            child: MediaQuery(
              data: _zoomed
                  ? media
                  : media.copyWith(
                      gestureSettings: const DeviceGestureSettings(
                        touchSlop: double.infinity,
                      ),
                    ),
              child: InteractiveViewer(
                transformationController: _zoom,
                panEnabled: _zoomed,
                maxScale: 5,
                child: MediaQuery(data: media, child: _image()),
              ),
            ),
          ),
          if (widget.controls &&
              task != null &&
              _file == null &&
              widget.viewOnceFile == null &&
              task.message.extras['viewOnce'] != true)
            NChatViewerTransfer(task: task, onStart: () => task.start()),
        ],
      ),
    );
  }
}
