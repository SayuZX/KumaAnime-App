import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

import 'images.dart';
import 'reading.dart';

/// Publisher text is separate from the illustration in some editions.
class ReaderCaption extends StatelessWidget {
  const ReaderCaption(this.text, {super.key});
  final String text;
  static const _padding = EdgeInsets.symmetric(horizontal: 20, vertical: 12);

  TextSpan _span(BuildContext context) => TextSpan(
    text: text,
    style: context.appColors.typography.body.copyWith(fontSize: 17, height: 1.5),
  );

  double height(BuildContext context, double width) {
    final painter = TextPainter(
      text: _span(context),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
    )..layout(maxWidth: math.max(0, width - _padding.horizontal));
    final extent = painter.height.ceilToDouble() + _padding.vertical;
    painter.dispose();
    return extent;
  }

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: context.appColors.background,
    child: Padding(
      padding: _padding,
      child: RichText(
        text: _span(context),
        textScaler: MediaQuery.textScalerOf(context),
      ),
    ),
  );
}

class PageImage extends StatefulWidget {
  const PageImage({
    super.key,
    required this.url,
    required this.local,
    required this.index,
    required this.crop,
    required this.budget,
    required this.onVisible,
    this.onMeasured,
    this.from = 0,
    this.to = 0,
    this.anchor,
    this.end = false,
    this.thumbnail = false,
  });
  final String url;
  final int index;
  final bool local, crop, end, thumbnail;
  final ReaderBudget budget;
  final ValueChanged<int>? onVisible;
  final ValueChanged<double>? onMeasured;
  final double from, to;
  final double? anchor;

  @override
  State<PageImage> createState() => _PageImageState();
}

class _PageImageState extends State<PageImage> {
  ReaderImage? _file;
  bool _error = false;
  Timer? _start;
  int _epoch = 0;

  @override
  void initState() {
    super.initState();
    _schedule();
  }

  @override
  void didUpdateWidget(PageImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.url != widget.url ||
        oldWidget.local != widget.local ||
        oldWidget.crop != widget.crop) {
      _epoch++;
      _start?.cancel();
      _file = null;
      _error = false;
      _schedule();
    }
  }

  void _schedule() {
    _start = Timer(Duration(milliseconds: widget.thumbnail ? 170 : 25), _open);
  }

  Future<void> _open({bool retry = false}) async {
    final epoch = ++_epoch;
    if (retry)
      setState(() {
        _error = false;
        _file = null;
      });
    try {
      final source = await ReaderImage.open(
        widget.url,
        local: widget.local,
        crop: widget.crop,
        visible: () => mounted && epoch == _epoch,
        retry: retry,
      );
      if (!mounted || epoch != _epoch || source == null) return;
      setState(() => _file = source);
      widget.onMeasured?.call(source.ratio);
    } on Exception {
      if (mounted && epoch == _epoch) setState(() => _error = true);
    }
  }

  @override
  void dispose() {
    _start?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final source = _file;
    final label = loc.readerPage(widget.index + 1);
    final loading = widget.thumbnail
        ? const SizedBox.shrink()
        : const Center(child: AppLoading(size: 22));
    final retry = widget.thumbnail
        ? const AppIcon(AppIcons.imageNotFound01)
        : Center(
            child: Material(
              color: context.appColors.layer,
              borderRadius: BorderRadius.circular(AppRadius.lg),
              child: TextButton.icon(
                onPressed: () => _open(retry: true),
                icon: const AppIcon(AppIcons.refresh),
                label: Text(loc.readerRetryPage(widget.index + 1)),
              ),
            ),
          );
    if (source == null) return _error ? retry : loading;
    return Semantics(
      image: true,
      label: label,
      child: LayoutBuilder(
        builder: (context, box) {
          final dpr = MediaQuery.devicePixelRatioOf(context);
          final area = source.region;
          final width = math.min(
            area.width,
            widget.budget.width(box.maxWidth * dpr),
          );
          if (widget.onMeasured == null) {
            return _Tile(
              key: ObjectKey(source),
              file: source,
              area: area,
              width: width,
              budget: widget.budget,
              loading: loading,
              retry: retry,
              fit: BoxFit.contain,
              onVisible: widget.onVisible == null
                  ? null
                  : () => widget.onVisible?.call(widget.index),
            );
          }
          final extent = widget.budget.tileHeight(area.width, width);
          final scale = box.maxWidth / area.width;
          final step = extent * scale;
          final last = (area.height - 1) ~/ extent;
          final firstVisible = (widget.from / step).floor().clamp(0, last);
          final lastVisible = (widget.to / step).floor().clamp(
            firstVisible,
            last,
          );
          final target = widget.end
              ? last
              : ((widget.anchor ?? 0) / step).floor().clamp(0, last);
          return Stack(
            children: [
              for (var tile = firstVisible; tile <= lastVisible; tile++)
                Positioned(
                  key: ValueKey((source, tile)),
                  left: 0,
                  right: 0,
                  top: tile * step,
                  height: math.min(step, (area.height - tile * extent) * scale),
                  child: _Tile(
                    file: source,
                    area: area.slice(tile * extent, extent),
                    width: width,
                    budget: widget.budget,
                    loading: loading,
                    retry: retry,
                    fit: BoxFit.fill,
                    onVisible: widget.anchor != null && tile == target
                        ? () => widget.onVisible?.call(widget.index)
                        : null,
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

/// Own each GPU handle for exactly as long as its region is near the viewport.
/// Do not insert decoded webtoon strips into Flutter's global image cache.
class _Tile extends StatefulWidget {
  const _Tile({
    super.key,
    required this.file,
    required this.area,
    required this.width,
    required this.budget,
    required this.loading,
    required this.retry,
    required this.fit,
    required this.onVisible,
  });
  final ReaderImage file;
  final Region area;
  final int width;
  final ReaderBudget budget;
  final Widget loading, retry;
  final BoxFit fit;
  final VoidCallback? onVisible;
  @override
  State<_Tile> createState() => _TileState();
}

class _TileState extends State<_Tile> {
  ui.Image? _image;
  bool _failed = false;
  int _epoch = 0;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void didUpdateWidget(_Tile oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.width != widget.width ||
        oldWidget.area != widget.area ||
        oldWidget.budget.pixels != widget.budget.pixels) {
      _failed = false;
      unawaited(_load());
    }
  }

  Future<void> _load() async {
    final epoch = ++_epoch;
    try {
      final image = await widget.file.load(
        widget.area,
        widget.width,
        widget.budget,
        () => mounted && epoch == _epoch,
      );
      if (!mounted || epoch != _epoch) {
        image?.dispose();
        return;
      }
      _image?.dispose();
      setState(() => _image = image);
    } on Exception {
      if (mounted && epoch == _epoch) setState(() => _failed = true);
    }
  }

  @override
  void dispose() {
    _image?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_failed) return widget.retry;
    if (_image == null) return widget.loading;
    final epoch = _epoch;
    if (widget.onVisible != null)
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && epoch == _epoch && !_failed) widget.onVisible?.call();
      });
    return RepaintBoundary(
      child: RawImage(
        image: _image,
        fit: widget.fit,
        filterQuality: FilterQuality.medium,
      ),
    );
  }
}
