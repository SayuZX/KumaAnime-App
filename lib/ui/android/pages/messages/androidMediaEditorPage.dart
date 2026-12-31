import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/core/social/imageCompressor.dart';
import 'package:kumaanime/features/nchat/stickers/models/sticker_model.dart';
import 'package:kumaanime/features/nchat/stickers/services/sticker_registry.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:kumaanime/core/app/logging.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/mediaEditorKit.dart';
import 'package:path_provider/path_provider.dart';

class AndroidMediaEditorPage extends StatefulWidget {
  const AndroidMediaEditorPage({
    super.key,
    required this.sourcePath,
  });

  final String sourcePath;

  static Future<String?> open(BuildContext context, {required String sourcePath}) {
    return Navigator.of(context).push<String>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => AndroidMediaEditorPage(sourcePath: sourcePath),
      ),
    );
  }

  @override
  State<AndroidMediaEditorPage> createState() => _AndroidMediaEditorPageState();
}

class _AndroidMediaEditorPageState extends State<AndroidMediaEditorPage> {
  final GlobalKey _captureKey = GlobalKey();

  ui.Image? _image;
  bool _busy = false;
  bool _exporting = false;

  EditorTool _tool = EditorTool.none;

  Rect _crop = const Rect.fromLTWH(0, 0, 1, 1);
  Rect _cropDraft = const Rect.fromLTWH(0, 0, 1, 1);
  int _quarterTurns = 0;
  bool _flipH = false;
  double? _cropAspect;

  final List<DrawStroke> _strokes = [];
  final List<BlurStroke> _blurs = [];
  final List<TextLayer> _texts = [];
  int _textSeq = 0;
  int? _activeTextId;

  Color _brushColor = TgEditor.accent;
  double _brushWidth = 0.012;
  bool _eraser = false;
  double _blurRadius = 0.06;

  int _filterIndex = 0;
  final ImageAdjust _adjust = ImageAdjust();
  int _adjustTab = 0;

  double _startScale = 1;
  double _startRotation = 0;
  int _initialTurns = 0;
  bool _initialFlip = false;
  AppLocalizations get _loc => AppLocalizations.of(context);

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    for (final layer in _texts) {
      layer.sticker?.dispose();
    }
    _image?.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final file = File(widget.sourcePath);
      if (await file.length() > ImageCompressor.maxSourceBytes) {
        throw const FormatException('invalid_size');
      }
      final buffer = await ui.ImmutableBuffer.fromFilePath(file.path);
      try {
        final descriptor = await ui.ImageDescriptor.encoded(buffer);
        try {
          final scale = math.min(
            1.0,
            2560 / math.max(descriptor.width, descriptor.height),
          );
          final codec = await descriptor.instantiateCodec(
            targetWidth: math.max(1, (descriptor.width * scale).round()),
            targetHeight: math.max(1, (descriptor.height * scale).round()),
          );
          try {
            final frame = await codec.getNextFrame();
            if (!mounted) {
              frame.image.dispose();
              return;
            }
            setState(() => _image = frame.image);
          } finally {
            codec.dispose();
          }
        } finally {
          descriptor.dispose();
        }
      } finally {
        buffer.dispose();
      }
    } catch (err) {
      Logs.messages.log('media editor decode failed: $err');
      if (mounted) {
        AppNotification.error(_loc.ncFilePickFailed);
        Navigator.of(context).pop();
      }
    }
  }

  // ── geometry ──────────────────────────────────────────────────────────────

  double get _orientedW {
    final img = _image;
    if (img == null) return 1;
    return _quarterTurns.isEven ? img.width.toDouble() : img.height.toDouble();
  }

  double get _orientedH {
    final img = _image;
    if (img == null) return 1;
    return _quarterTurns.isEven ? img.height.toDouble() : img.width.toDouble();
  }

  double get _viewAspect {
    final rect = _tool == EditorTool.crop
        ? const Rect.fromLTWH(0, 0, 1, 1)
        : _crop;
    final w = rect.width * _orientedW;
    final h = rect.height * _orientedH;
    if (w <= 0 || h <= 0) return 1;
    return w / h;
  }

  List<double> get _matrix =>
      ColorMatrices.compose(kPhotoFilters[_filterIndex], _adjust);

  // ── canvas ────────────────────────────────────────────────────────────────

  // Redactions, ink, stickers and the photo share the same coordinate space.
  // Crop only the outer viewport: changing a crop must not move a blur mask.
  Widget _artwork(Size full) {
    final matrix = _matrix;
    Widget base() {
      final image = orientedImage(_image!, _quarterTurns, _flipH);
      if (_filterIndex == 0 && _adjust.isNeutral) return image;
      return ColorFiltered(colorFilter: ColorFilter.matrix(matrix), child: image);
    }
    return Stack(fit: StackFit.expand, children: [
      RepaintBoundary(child: base()),
      if (_blurs.isNotEmpty)
        ClipPath(
          clipper: BlurMaskClipper(_blurs),
          child: ImageFiltered(
            imageFilter: ui.ImageFilter.blur(sigmaX: 16, sigmaY: 16, tileMode: TileMode.decal),
            child: base(),
          ),
        ),
      if (_strokes.isNotEmpty) CustomPaint(painter: StrokePainter(_strokes)),
      for (final layer in _texts) _textLayer(layer, full),
    ]);
  }

  void _transformLayers(Offset Function(Offset) map, {double rotation = 0}) {
    void transform(List<Offset> points) {
      for (var i = 0; i < points.length; i++) {
        points[i] = map(points[i]);
      }
    }
    for (final stroke in _strokes) { transform(stroke.points); }
    for (final stroke in _blurs) { transform(stroke.points); }
    for (final text in _texts) {
      text.center = map(text.center);
      text.rotation += rotation;
    }
  }

  void _rotateLeft() {
    _transformLayers((point) => Offset(point.dy, 1 - point.dx), rotation: -math.pi / 2);
    _quarterTurns = (_quarterTurns + 3) % 4;
    _cropDraft = Rect.fromLTWH(_cropDraft.top, 1 - _cropDraft.right, _cropDraft.height, _cropDraft.width);
    _cropAspect = null;
  }

  void _mirror() {
    _transformLayers((point) => Offset(1 - point.dx, point.dy));
    if (_quarterTurns.isOdd) _quarterTurns = (_quarterTurns + 2) % 4;
    _flipH = !_flipH;
    _cropDraft = Rect.fromLTWH(1 - _cropDraft.right, _cropDraft.top, _cropDraft.width, _cropDraft.height);
  }

  Widget _canvas() {
    final cropping = _tool == EditorTool.crop;
    final crop = cropping ? const Rect.fromLTWH(0, 0, 1, 1) : _crop;

    return AspectRatio(
      aspectRatio: _viewAspect,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final box = constraints.biggest;
          final full = Size(box.width / crop.width, box.height / crop.height);
          return Stack(
            fit: StackFit.expand,
            children: [
              RepaintBoundary(
                key: _captureKey,
                child: ClipRect(
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      Positioned(
                        left: -crop.left * full.width,
                        top: -crop.top * full.height,
                        width: full.width,
                        height: full.height,
                        child: _artwork(full),
                      ),
                    ],
                  ),
                ),
              ),
              if (cropping)
                Positioned.fill(
                  child: _CropSurface(
                    rect: _cropDraft,
                    aspect: _cropAspect == null ? null : _cropAspect! * _orientedH / _orientedW,
                    onChanged: (r) => setState(() => _cropDraft = r),
                  ),
                ),
              if (_tool == EditorTool.draw || _tool == EditorTool.blur)
                Positioned.fill(
                  child: _PaintSurface(
                    onStart: (point) => _onPaintStart(_uncrop(point)),
                    onUpdate: (point) => _onPaintUpdate(_uncrop(point)),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }

  // ── painting ──────────────────────────────────────────────────────────────

  double get _cropScale => math.min(_crop.width * _orientedW, _crop.height * _orientedH) /
      math.min(_orientedW, _orientedH);

  Offset _uncrop(Offset point) => Offset(
    _crop.left + point.dx * _crop.width, _crop.top + point.dy * _crop.height,
  );

  void _onPaintStart(Offset normalized) {
    setState(() {
      if (_tool == EditorTool.blur) {
        _blurs.add(BlurStroke(radius: _blurRadius * _cropScale, points: [normalized]));
      } else {
        _strokes.add(
          DrawStroke(
            color: _brushColor,
            width: _brushWidth * _cropScale,
            eraser: _eraser,
            points: [normalized],
          ),
        );
      }
    });
  }

  void _onPaintUpdate(Offset normalized) {
    setState(() {
      if (_tool == EditorTool.blur) {
        if (_blurs.isNotEmpty) _blurs.last.points.add(normalized);
      } else {
        if (_strokes.isNotEmpty) _strokes.last.points.add(normalized);
      }
    });
  }

  void _undo() {
    setState(() {
      switch (_tool) {
        case EditorTool.blur:
          if (_blurs.isNotEmpty) _blurs.removeLast();
          break;
        case EditorTool.text:
          if (_texts.isNotEmpty) _texts.removeLast().sticker?.dispose();
          _activeTextId = null;
          break;
        default:
          if (_strokes.isNotEmpty) _strokes.removeLast();
      }
    });
  }

  // ── text layers ───────────────────────────────────────────────────────────

  Widget _textLayer(TextLayer layer, Size box) {
    final selected =
        !_exporting && _tool == EditorTool.text && _activeTextId == layer.id;

    final sticker = layer.sticker;
    final shortest = box.shortestSide;
    Widget label = sticker != null ? RawImage(
      image: sticker,
      width: shortest * .32,
      height: shortest * .32,
      fit: BoxFit.contain,
      filterQuality: FilterQuality.medium,
    ) : Text(
      layer.text,
      textAlign: TextAlign.center,
      style: TextStyle(
        color: switch (layer.style) {
          TextLayerStyle.filled => _contrastOn(layer.color),
          TextLayerStyle.plain => layer.color,
          TextLayerStyle.outlined => null,
        },
        fontSize: layer.fontSize,
        fontWeight: FontWeight.w700,
        height: 1.15,
        shadows: layer.style == TextLayerStyle.plain
            ? const [Shadow(color: Color(0x66000000), blurRadius: 6)]
            : null,
        foreground: layer.style == TextLayerStyle.outlined
            ? (Paint()
                ..style = PaintingStyle.stroke
                ..strokeWidth = 2
                ..color = layer.color)
            : null,
      ),
    );

    if (sticker == null && layer.style == TextLayerStyle.filled) {
      label = Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: layer.color,
          borderRadius: BorderRadius.circular(10),
        ),
        child: label,
      );
    }

    return Positioned(
      left: layer.center.dx * box.width,
      top: layer.center.dy * box.height,
      child: FractionalTranslation(
        translation: const Offset(-0.5, -0.5),
        child: Transform.rotate(
          angle: layer.rotation,
          child: Transform.scale(
            scale: layer.scale,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () {
                if (_tool != EditorTool.text) return;
                setState(() => _activeTextId = layer.id);
                if (sticker == null) _editText(layer);
              },
              onScaleStart: (_) {
                if (_tool != EditorTool.text) return;
                _startScale = layer.scale;
                _startRotation = layer.rotation;
                setState(() => _activeTextId = layer.id);
              },
              onScaleUpdate: (details) {
                if (_tool != EditorTool.text) return;
                setState(() {
                  layer.center = Offset(
                    (layer.center.dx + details.focalPointDelta.dx / box.width).clamp(_crop.left, _crop.right),
                    (layer.center.dy + details.focalPointDelta.dy / box.height).clamp(_crop.top, _crop.bottom),
                  );
                  if (details.pointerCount > 1) {
                    layer.scale = (_startScale * details.scale).clamp(0.3, 6.0);
                    layer.rotation = _startRotation + details.rotation;
                  }
                });
              },
              child: Container(
                foregroundDecoration: selected
                    ? BoxDecoration(
                        border: Border.all(color: const Color(0x99FFFFFF)),
                        borderRadius: BorderRadius.circular(AppRadius.sm),
                      )
                    : null,
                padding: const EdgeInsets.all(4),
                child: ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: box.width * .9),
                  child: label,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Color _contrastOn(Color background) =>
      background.computeLuminance() > 0.55 ? Colors.black : Colors.white;

  Future<void> _addSticker() async {
    final selected = await AppBottomSheet.show<StickerModel>(
      context,
      title: _loc.ncmStickers,
      child: Builder(builder: (sheet) => Wrap(
        alignment: WrapAlignment.center,
        spacing: AppSpacing.sm,
        children: [
          for (final sticker in StickerRegistry.greetings)
            Tooltip(
              message: sticker.label(_loc),
              child: InkWell(
                onTap: () => Navigator.pop(sheet, sticker),
                child: Image.asset(sticker.still, width: 64, height: 64, cacheWidth: 144),
              ),
            ),
        ],
      )),
    );
    if (!mounted || selected == null) return;
    setState(() => _busy = true);
    try {
      final bytes = await rootBundle.load(selected.still);
      final codec = await ui.instantiateImageCodec(bytes.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes),
          targetWidth: 512, allowUpscaling: false);
      try {
        final image = (await codec.getNextFrame()).image;
        if (!mounted) {
          image.dispose();
          return;
        }
        final layer = TextLayer(id: ++_textSeq, text: selected.label(_loc),
            center: _crop.center, sticker: image, scale: _cropScale);
        setState(() {
          _tool = EditorTool.text;
          _texts.add(layer);
          _activeTextId = layer.id;
        });
      } finally {
        codec.dispose();
      }
    } on Exception {
      if (mounted) AppNotification.error(_loc.epImageFailed);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _editText([TextLayer? existing]) async {
    var draft = existing?.text ?? '';
    var color = existing?.color ?? Colors.white;
    var style = existing?.style ?? TextLayerStyle.plain;

    final saved = await showDialog<bool>(
      context: context,
      barrierColor: const Color(0xE6000000),
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setLocal) => Scaffold(
          backgroundColor: Colors.transparent,
          body: SafeArea(
            child: Column(
              children: [
                Row(
                  children: [
                    TextButton(
                      onPressed: () => Navigator.of(dialogContext).pop(false),
                      child: Text(
                        _loc.ncCancel,
                        style: const TextStyle(color: Colors.white),
                      ),
                    ),
                    const Spacer(),
                    _styleToggle(style, (next) => setLocal(() => style = next)),
                    const Spacer(),
                    TextButton(
                      onPressed: () => Navigator.of(dialogContext).pop(true),
                      child: Text(
                        MaterialLocalizations.of(context).okButtonLabel,
                        style: TextStyle(
                          color: TgEditor.accent,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
                Expanded(
                  child: Center(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 24),
                      child: TextFormField(
                        initialValue: draft,
                        onChanged: (value) => draft = value,
                        autofocus: true,
                        maxLines: null,
                        textAlign: TextAlign.center,
                        cursorColor: TgEditor.accent,
                        style: TextStyle(
                          color: color,
                          fontSize: 30,
                          fontWeight: FontWeight.w700,
                        ),
                        decoration: InputDecoration(
                          border: InputBorder.none,
                          hintText: _loc.ncmAddText,
                          hintStyle: const TextStyle(color: TgEditor.iconDim),
                        ),
                      ),
                    ),
                  ),
                ),
                _colorStrip(color, (c) => setLocal(() => color = c)),
                const SizedBox(height: 12),
              ],
            ),
          ),
        ),
      ),
    );

    final text = draft.trim();
    if (saved != true || !mounted) return;

    setState(() {
      if (text.isEmpty) {
        if (existing != null) {
          _texts.remove(existing);
          _activeTextId = null;
        }
        return;
      }
      if (existing != null) {
        existing
          ..text = text
          ..color = color
          ..style = style;
      } else {
        final layer = TextLayer(
          id: ++_textSeq,
          text: text,
          center: _crop.center,
          color: color,
          style: style,
        );
        _texts.add(layer);
        _activeTextId = layer.id;
      }
    });
  }

  Widget _styleToggle(
    TextLayerStyle current,
    ValueChanged<TextLayerStyle> onPick,
  ) {
    const labels = {
      TextLayerStyle.plain: Icons.format_color_text,
      TextLayerStyle.filled: Icons.format_color_fill,
      TextLayerStyle.outlined: Icons.border_color,
    };
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: labels.entries.map((e) {
        final active = current == e.key;
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: GestureDetector(
            onTap: () => onPick(e.key),
            child: Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: active ? const Color(0x33FFFFFF) : Colors.transparent,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Icon(
                e.value,
                size: 20,
                color: active ? Colors.white : TgEditor.iconDim,
              ),
            ),
          ),
        );
      }).toList(),
    );
  }

  // ── export ────────────────────────────────────────────────────────────────

  Future<void> _send() async {
    if (_busy || _image == null) return;
    setState(() {
      _busy = true;
      _exporting = true;
      _activeTextId = null;
      if (_tool == EditorTool.crop) {
        _crop = _cropDraft;
        _tool = EditorTool.none;
      }
    });
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted) return;
    final edited =
        _crop != const Rect.fromLTWH(0, 0, 1, 1) ||
        _quarterTurns != 0 ||
        _flipH ||
        _filterIndex != 0 ||
        !_adjust.isNeutral ||
        _strokes.isNotEmpty ||
        _blurs.isNotEmpty ||
        _texts.isNotEmpty;
    String? path;
    try {
      path = edited ? await _capture() : widget.sourcePath;
    } catch (err) {
      Logs.messages.log('media editor export failed: $err');
    }

    if (!mounted || ModalRoute.of(context)?.isCurrent != true) {
      if (path != null && path != widget.sourcePath) await File(path).delete();
      return;
    }
    setState(() {
      _busy = false;
      _exporting = false;
    });
    if (path == null) {
      // Never send the unredacted source when exporting a crop or blur failed.
      AppNotification.error(_loc.epImageFailed);
      return;
    }
    Navigator.of(context).pop(path);
  }

  Future<String?> _capture() async {
    final boundary = _captureKey.currentContext?.findRenderObject();
    if (boundary is! RenderRepaintBoundary) return null;

    final displayed = boundary.size.width;
    if (displayed <= 0) return null;

    final targetWidth = _crop.width * _orientedW;
    var ratio = targetWidth / displayed;
    final longSide = math.max(displayed, boundary.size.height);
    ratio = math.min(ratio, 2560 / longSide);
    final image = await boundary.toImage(pixelRatio: ratio);
    final ByteData? data;
    try {
      data = await image.toByteData(format: ui.ImageByteFormat.png);
    } finally {
      image.dispose();
    }
    if (data == null) return null;

    final dir = await getTemporaryDirectory();
    final file = File(
      '${dir.path}/kuma_edit_${DateTime.now().microsecondsSinceEpoch}.png',
    );
    await file.create(exclusive: true);
    try {
      await file.writeAsBytes(data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes), flush: true);
      return file.path;
    } on FileSystemException {
      if (await file.exists()) await file.delete();
      rethrow;
    }
  }

  // ── chrome ────────────────────────────────────────────────────────────────

  void _selectTool(EditorTool tool) {
    setState(() {
      if (_tool == EditorTool.crop) _crop = _cropDraft;
      if (tool == EditorTool.text && _tool != tool && _texts.isEmpty) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && _tool == EditorTool.text) _editText();
        });
      }
      if (_tool == tool) {
        _tool = EditorTool.none;
        return;
      }
      _tool = tool;
      if (tool == EditorTool.crop) {
        _initialTurns = _quarterTurns;
        _initialFlip = _flipH;
        _cropAspect = null;
        _cropDraft = _crop;
      }
    });
  }

  Widget _topBar() {
    final cropping = _tool == EditorTool.crop;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xB3000000), Colors.transparent],
        ),
      ),
      child: Row(
        children: [
          AppIconButton(
            icon: AppIcons.arrowLeft01,
            color: TgEditor.icon,
            tooltip: MaterialLocalizations.of(context).backButtonTooltip,
            onPressed: () {
              if (cropping) {
                setState(() {
                  if (_flipH != _initialFlip) _mirror();
                  while (_quarterTurns != _initialTurns) { _rotateLeft(); }
                  _tool = EditorTool.none;
                });
              } else {
                Navigator.of(context).pop();
              }
            },
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  _loc.ncmEdit,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 17,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                if (cropping) Text(
                  _loc.ncmCropHint,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Color(0xB3FFFFFF),
                    fontSize: 12,
                  ),
                ),
              ],
            ),
          ),
          if (cropping) ...[
            IconButton(
              tooltip: _loc.ncmRotate,
              icon: const Icon(
                Icons.rotate_90_degrees_ccw,
                color: Colors.white,
              ),
              onPressed: () => setState(_rotateLeft),
            ),
            IconButton(
              tooltip: _loc.ncmFlip,
              icon: const Icon(Icons.flip, color: Colors.white),
              onPressed: () => setState(_mirror),
            ),
            _roundCheck(
              () => setState(() {
                _crop = _cropDraft;
                _tool = EditorTool.none;
              }),
            ),
          ] else ...[
            AppIconButton(icon: AppIcons.smile, tooltip: _loc.ncmStickers,
              color: TgEditor.icon, onPressed: _addSticker),
            TextButton(onPressed: _busy ? null : _send,
              child: Text(_loc.ncSave, style: AppTypography.bodyStrong.copyWith(color: TgEditor.accent))),
          ],
          const SizedBox(width: 6),
        ],
      ),
    );
  }

  Widget _roundCheck(VoidCallback onTap) => AppIconButton(
    icon: AppIcons.checkmarkCircle01,
    tooltip: MaterialLocalizations.of(context).okButtonLabel,
    color: TgEditor.accent,
    iconSize: AppIconSize.lg,
    onPressed: _busy ? null : onTap,
  );

  Widget _toolPanel() {
    switch (_tool) {
      case EditorTool.draw:
        return _drawPanel();
      case EditorTool.blur:
        return _blurPanel();
      case EditorTool.filter:
        return _filterPanel();
      case EditorTool.adjust:
        return _adjustPanel();
      case EditorTool.crop:
        return _cropPanel();
      case EditorTool.text:
        return _textPanel();
      case EditorTool.none:
        return const SizedBox.shrink();
    }
  }

  Widget _panelShell({required Widget child}) {
    return Container(
      margin: const EdgeInsets.fromLTRB(10, 0, 10, 8),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: TgEditor.panel,
        borderRadius: BorderRadius.circular(18),
      ),
      child: child,
    );
  }

  Widget _colorStrip(Color current, ValueChanged<Color> onPick) {
    final palette = TgEditor.palette;
    return SizedBox(
      height: AppSpacing.touchTarget,
      child: ListView.builder(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm),
        itemCount: palette.length,
        itemBuilder: (context, i) {
          final color = palette[i];
          final active = color.toARGB32() == current.toARGB32();
          return GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => onPick(color),
            child: Container(
              margin: const EdgeInsets.all(AppSpacing.sm),
              width: AppSpacing.largeGap,
              height: AppSpacing.largeGap,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(
                  color: active ? Colors.white : const Color(0x33FFFFFF),
                  width: active ? 3 : 1,
                ),
              ),
              child: Container(
                width: 20,
                height: 20,
                decoration: BoxDecoration(color: color, shape: BoxShape.circle),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _drawPanel() {
    return _panelShell(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              _panelIcon(
                Icons.auto_fix_normal,
                active: _eraser,
                onTap: () => setState(() => _eraser = !_eraser),
              ),
              Expanded(
                child: Slider(
                  value: _brushWidth,
                  min: 0.004,
                  max: 0.05,
                  activeColor: TgEditor.accent,
                  inactiveColor: const Color(0x33FFFFFF),
                  onChanged: (v) => setState(() => _brushWidth = v),
                ),
              ),
              AppIconButton(icon: AppIcons.arrowTurnBackward, tooltip: _loc.homeUndo,
                  color: TgEditor.icon, onPressed: _undo),
            ],
          ),
          _colorStrip(_brushColor, (c) {
            setState(() {
              _brushColor = c;
              _eraser = false;
            });
          }),
        ],
      ),
    );
  }

  Widget _blurPanel() {
    return _panelShell(
      child: Row(
        children: [
          const Icon(Icons.blur_circular, color: Colors.white, size: 20),
          Expanded(
            child: Slider(
              value: _blurRadius,
              min: 0.02,
              max: 0.16,
              activeColor: TgEditor.accent,
              inactiveColor: const Color(0x33FFFFFF),
              onChanged: (v) => setState(() => _blurRadius = v),
            ),
          ),
          AppIconButton(icon: AppIcons.arrowTurnBackward, tooltip: _loc.homeUndo,
              color: TgEditor.icon, onPressed: _undo),
          AppIconButton(icon: AppIcons.delete02, tooltip: _loc.ncDelete,
              color: TgEditor.icon, onPressed: () => setState(_blurs.clear)),
        ],
      ),
    );
  }

  Widget _textPanel() {
    return _panelShell(
      child: Row(
        children: [
          AppIconButton(icon: AppIcons.add01, tooltip: _loc.ncmAddText, color: TgEditor.icon,
            onPressed: () => _editText()),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              _loc.ncmMoveText,
              style: const TextStyle(color: TgEditor.iconDim, fontSize: 12),
            ),
          ),
          if (_activeTextId != null)
            AppIconButton(icon: AppIcons.delete02, tooltip: _loc.ncDelete, color: TgEditor.icon,
              onPressed: () => setState(() {
                final index = _texts.indexWhere((layer) => layer.id == _activeTextId);
                if (index >= 0) _texts.removeAt(index).sticker?.dispose();
                _activeTextId = null;
              })),
          AppIconButton(icon: AppIcons.arrowTurnBackward, tooltip: _loc.homeUndo,
            color: TgEditor.icon, onPressed: _undo),
        ],
      ),
    );
  }

  Widget _cropPanel() {
    final presets = <String, double?>{
      _loc.ncmFree: null,
      '1:1': 1,
      '4:5': 4 / 5,
      '16:9': 16 / 9,
      '9:16': 9 / 16,
    };
    return _panelShell(
      child: SizedBox(
        height: AppSpacing.touchTarget,
        child: ListView(
          scrollDirection: Axis.horizontal,
          children: presets.entries.map((e) {
            final active = _cropAspect == e.value;
            return Padding(
              padding: const EdgeInsets.only(right: 8),
              child: GestureDetector(
                onTap: () => setState(() {
                  _cropAspect = e.value;
                  if (e.value != null) {
                    _cropDraft = _fitAspect(e.value!);
                  }
                }),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: active ? TgEditor.accent : const Color(0x1FFFFFFF),
                    borderRadius: BorderRadius.circular(17),
                  ),
                  child: Text(
                    e.key,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            );
          }).toList(),
        ),
      ),
    );
  }

  Rect _fitAspect(double aspect) {
    final viewAspect = _orientedW / _orientedH;
    var w = 1.0;
    var h = 1.0;
    if (aspect > viewAspect) {
      h = viewAspect / aspect;
    } else {
      w = aspect / viewAspect;
    }
    return Rect.fromCenter(center: const Offset(0.5, 0.5), width: w, height: h);
  }

  Widget _filterPanel() {
    return _panelShell(
      child: SizedBox(
        height: 56 + MediaQuery.textScalerOf(context).scale(16),
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          itemCount: kPhotoFilters.length,
          separatorBuilder: (_, __) => const SizedBox(width: 10),
          itemBuilder: (context, i) {
            final filter = kPhotoFilters[i];
            final active = i == _filterIndex;
            return GestureDetector(
              onTap: () => setState(() => _filterIndex = i),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 48,
                    height: 48,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: active ? TgEditor.accent : Colors.transparent,
                        width: 2,
                      ),
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: _image == null
                          ? const SizedBox.shrink()
                          : ColorFiltered(
                              colorFilter: ColorFilter.matrix(filter.matrix),
                              child: RawImage(
                                image: _image,
                                fit: BoxFit.cover,
                                filterQuality: FilterQuality.low,
                              ),
                            ),
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    switch (filter.name) {
                      'Original' => _loc.ncmNatural,
                      'Vivid' => _loc.ncmVivid,
                      'Warm' => _loc.ncmWarm,
                      'Cool' => _loc.ncmCool,
                      'Mono' => _loc.ncmMono,
                      'Sepia' => _loc.ncmSepia,
                      'Fade' => _loc.ncmFade,
                      _ => _loc.ncmNoir,
                    },
                    style: TextStyle(
                      color: active ? Colors.white : TgEditor.iconDim,
                      fontSize: 11,
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _adjustPanel() {
    final tabs = [
      _loc.ncmBrightness,
      _loc.ncmContrast,
      _loc.ncmSaturation,
      _loc.ncmWarm,
    ];
    double value() {
      switch (_adjustTab) {
        case 0:
          return _adjust.brightness;
        case 1:
          return _adjust.contrast;
        case 2:
          return _adjust.saturation;
        default:
          return _adjust.warmth;
      }
    }

    void setValue(double v) {
      setState(() {
        switch (_adjustTab) {
          case 0:
            _adjust.brightness = v;
            break;
          case 1:
            _adjust.contrast = v;
            break;
          case 2:
            _adjust.saturation = v;
            break;
          default:
            _adjust.warmth = v;
        }
      });
    }

    return _panelShell(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Expanded(
                child: Slider(
                  value: value(),
                  min: -1,
                  max: 1,
                  activeColor: TgEditor.accent,
                  inactiveColor: const Color(0x33FFFFFF),
                  onChanged: setValue,
                ),
              ),
              _panelIcon(
                Icons.restart_alt,
                onTap: () => setState(_adjust.reset),
              ),
            ],
          ),
          Wrap(
            alignment: WrapAlignment.center,
            children: List.generate(tabs.length, (i) {
              final active = i == _adjustTab;
              return GestureDetector(
                onTap: () => setState(() => _adjustTab = i),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  child: Text(
                    tabs[i],
                    style: TextStyle(
                      color: active ? Colors.white : TgEditor.iconDim,
                      fontSize: 12,
                      fontWeight: active ? FontWeight.w700 : FontWeight.w400,
                    ),
                  ),
                ),
              );
            }),
          ),
        ],
      ),
    );
  }

  Widget _panelIcon(
    IconData icon, {
    bool active = false,
    required VoidCallback onTap,
  }) {
    return IconButton(
      onPressed: onTap,
      icon: Icon(
        icon,
        size: 20,
        color: active ? TgEditor.accent : Colors.white,
      ),
    );
  }

  Widget _toolBar() {
    const tools = <EditorTool, IconData>{
      EditorTool.crop: Icons.crop_rotate,
      EditorTool.draw: Icons.brush,
      EditorTool.text: Icons.text_fields,
      EditorTool.filter: Icons.auto_awesome,
      EditorTool.adjust: Icons.tune,
      EditorTool.blur: Icons.blur_on,
    };

    return Container(
      margin: const EdgeInsets.fromLTRB(AppSpacing.sm, 0, AppSpacing.sm, AppSpacing.sm),
      padding: const EdgeInsets.symmetric(vertical: 2),
      decoration: BoxDecoration(
        color: TgEditor.pill,
        borderRadius: BorderRadius.circular(26),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
        children: [
          ...tools.entries.map((e) {
            final active = _tool == e.key;
            return Flexible(
              child: IconButton(
                tooltip: switch (e.key) {
                  EditorTool.crop => _loc.ncmCrop,
                  EditorTool.draw => _loc.ncmDraw,
                  EditorTool.text => _loc.ncmAddText,
                  EditorTool.filter => _loc.ncmFilter,
                  EditorTool.adjust => _loc.ncmAdjust,
                  EditorTool.blur => _loc.ncmBlur,
                  EditorTool.none => _loc.ncmEdit,
                },
                onPressed: () => _selectTool(e.key),
                icon: Icon(
                  e.value,
                  color: active ? TgEditor.accent : Colors.white,
                  size: 23,
                ),
              ),
            );
          }),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: TgEditor.bg,
        resizeToAvoidBottomInset: true,
        body: SafeArea(
          child: _image == null
              ? const Center(child: AppLoading(color: Colors.white))
              : AbsorbPointer(
                  absorbing: _busy,
                  child: LayoutBuilder(builder: (context, bounds) => Column(
                    children: [
                      _topBar(),
                      Expanded(child: Center(child: Padding(
                        padding: const EdgeInsets.all(AppSpacing.sm), child: _canvas(),
                      ))),
                      ConstrainedBox(
                        constraints: BoxConstraints(maxHeight: bounds.maxHeight * .48),
                        child: SingleChildScrollView(reverse: true, child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [_toolPanel(), _toolBar()],
                        )),
                      ),
                    ],
                  )),
                ),
        ),
      ),
    );
  }
}

/// Transparent surface that converts drags into normalised canvas points.
class _PaintSurface extends StatelessWidget {
  const _PaintSurface({required this.onStart, required this.onUpdate});

  final ValueChanged<Offset> onStart;
  final ValueChanged<Offset> onUpdate;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final size = constraints.biggest;
        Offset norm(Offset local) => Offset(
          (local.dx / size.width).clamp(0.0, 1.0),
          (local.dy / size.height).clamp(0.0, 1.0),
        );
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapUp: (d) => onStart(norm(d.localPosition)),
          onPanStart: (d) => onStart(norm(d.localPosition)),
          onPanUpdate: (d) => onUpdate(norm(d.localPosition)),
        );
      },
    );
  }
}

/// Crop rectangle with draggable corners/edges, drawn Telegram-style.
class _CropSurface extends StatefulWidget {
  const _CropSurface({
    required this.rect,
    required this.aspect,
    required this.onChanged,
  });

  final Rect rect;
  final double? aspect;
  final ValueChanged<Rect> onChanged;

  @override
  State<_CropSurface> createState() => _CropSurfaceState();
}

class _CropSurfaceState extends State<_CropSurface> {
  static const double _handle = 0.08;
  static const double _minSize = 0.12;

  int _grab = 0; // bitmask: 1 left, 2 top, 4 right, 8 bottom, 15 move

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final size = constraints.biggest;
        Offset norm(Offset local) => Offset(
          (local.dx / size.width).clamp(0.0, 1.0),
          (local.dy / size.height).clamp(0.0, 1.0),
        );

        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onPanStart: (d) {
            final p = norm(d.localPosition);
            final r = widget.rect;
            var mask = 0;
            if ((p.dx - r.left).abs() < _handle) mask |= 1;
            if ((p.dy - r.top).abs() < _handle) mask |= 2;
            if ((p.dx - r.right).abs() < _handle) mask |= 4;
            if ((p.dy - r.bottom).abs() < _handle) mask |= 8;
            if (mask == 0 && r.contains(p)) mask = 15;
            _grab = mask;
          },
          onPanUpdate: (d) {
            if (_grab == 0) return;
            final delta = Offset(
              d.delta.dx / size.width,
              d.delta.dy / size.height,
            );
            widget.onChanged(_apply(widget.rect, delta));
          },
          onPanEnd: (_) => _grab = 0,
          child: CustomPaint(painter: CropOverlayPainter(widget.rect)),
        );
      },
    );
  }

  Rect _apply(Rect rect, Offset delta) {
    var l = rect.left;
    var t = rect.top;
    var r = rect.right;
    var b = rect.bottom;

    if (_grab == 15) {
      final dx = delta.dx.clamp(-l, 1 - r);
      final dy = delta.dy.clamp(-t, 1 - b);
      return Rect.fromLTRB(l + dx, t + dy, r + dx, b + dy);
    }

    final minWidth = math.min(_minSize, rect.width);
    final minHeight = math.min(_minSize, rect.height);
    if (_grab & 1 != 0) l = (l + delta.dx).clamp(0.0, math.max(0.0, r - minWidth));
    if (_grab & 2 != 0) t = (t + delta.dy).clamp(0.0, math.max(0.0, b - minHeight));
    if (_grab & 4 != 0) r = (r + delta.dx).clamp(math.min(1.0, l + minWidth), 1.0);
    if (_grab & 8 != 0) b = (b + delta.dy).clamp(math.min(1.0, t + minHeight), 1.0);

    var next = Rect.fromLTRB(l, t, r, b);

    final aspect = widget.aspect;
    if (aspect != null) {
      final center = next.center;
      var w = _grab & 5 == 0 ? math.min(1.0, next.height * aspect) : next.width;
      var h = w / aspect;
      if (h > 1) {
        h = 1;
        w = h * aspect;
      }
      next = Rect.fromCenter(center: center, width: w, height: h);
      final dx = next.left < 0
          ? -next.left
          : (next.right > 1 ? 1 - next.right : 0.0);
      final dy = next.top < 0
          ? -next.top
          : (next.bottom > 1 ? 1 - next.bottom : 0.0);
      next = next.shift(Offset(dx, dy));
    }
    return next;
  }
}
