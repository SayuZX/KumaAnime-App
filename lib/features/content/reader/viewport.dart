import 'dart:math' as math;

import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

import 'controller.dart';
import 'page_image.dart';
import 'reading.dart';
import 'strip.dart';

class ReaderViewport extends StatefulWidget {
  const ReaderViewport({
    super.key,
    required this.reader,
    required this.budget,
    required this.onChrome,
    required this.onBoundary,
    required this.urls,
    required this.local,
  });
  final NovaReaderController reader;
  final ReaderBudget budget;
  final List<String> urls;
  final bool local;
  final VoidCallback onChrome;
  final ValueChanged<int> onBoundary;
  @override
  State<ReaderViewport> createState() => ReaderViewportState();
}

class ReaderViewportState extends State<ReaderViewport> {
  late final _settings = widget.reader.settings;
  late final _step = _settings.mode.step;
  late int _selected = widget.reader.index;
  late final _pager = PageController(
    initialPage: _selected ~/ _step,
    keepPage: false,
  );
  final _strip = GlobalKey<ReaderStripState>();
  final _transform = TransformationController();
  final _touches = <int, Offset>{};
  final _decoded = <int>{};
  bool _zoomed = false;
  double _pull = 0;
  Offset _doubleTap = Offset.zero;
  late Size _size;
  int get _last => widget.urls.length - 1;

  @override
  void dispose() {
    _transform.dispose();
    _pager.dispose();
    super.dispose();
  }

  void _zoom(double scale, Offset offset) {
    final value = scale.clamp(1.0, 4.0);
    final x = offset.dx.clamp(_size.width * (1 - value), 0.0);
    final y = offset.dy.clamp(_size.height * (1 - value), 0.0);
    _transform.value = Matrix4.identity()
      ..setEntry(0, 0, value)
      ..setEntry(1, 1, value)
      ..setTranslationRaw(x, y, 0);
    if (_zoomed != (value > 1.001)) setState(() => _zoomed = value > 1.001);
  }

  bool resetZoom() {
    if (!_zoomed) return false;
    _zoom(1, Offset.zero);
    return true;
  }

  void _move(PointerMoveEvent event) {
    final before = _touches[event.pointer];
    if (before == null) return;
    _touches[event.pointer] = event.localPosition;
    final scale = _transform.value.getMaxScaleOnAxis();
    if (_touches.length == 1 && _zoomed) {
      final old = _transform.value.getTranslation();
      _zoom(scale, Offset(old.x, old.y) + event.localPosition - before);
    } else if (_touches.length == 2) {
      final other = _touches.entries
          .firstWhere((v) => v.key != event.pointer)
          .value;
      final span = (before - other).distance;
      if (span < 1) return;
      final next = (scale * (event.localPosition - other).distance / span)
          .clamp(1.0, 4.0);
      final center = _transform.toScene((before + other) / 2);
      _zoom(next, (event.localPosition + other) / 2 - center * next);
    }
  }

  void step(int delta) {
    if (resetZoom()) return;
    if (!_settings.mode.paged) {
      if (!(_strip.currentState?.advance(delta) ?? false))
        widget.onBoundary(delta);
      return;
    }
    final page = (_selected ~/ _step + delta) * _step;
    if (page < 0 || page > _last) {
      widget.onBoundary(delta);
      return;
    }
    jump(page);
  }

  void jump(int index) {
    resetZoom();
    if (!_settings.mode.paged) {
      _strip.currentState?.jump(index);
      return;
    }
    if (!_pager.hasClients) return;
    final target = index ~/ _step;
    final current = _selected ~/ _step;
    if (target == current) {
      setState(() => _selected = index);
      _seen();
    } else if ((current - target).abs() == 1 &&
        !AppAnimations.disabled(context)) {
      _pager
          .animateToPage(
            target,
            duration: AppAnimations.normal,
            curve: AppAnimations.curve,
          )
          .then((_) {
            if (mounted && _selected ~/ _step == target && _selected != index) {
              setState(() => _selected = index);
              _seen();
            }
          });
    } else {
      _pager.jumpToPage(target);
      setState(() => _selected = index);
      _seen();
    }
  }

  void _seen() {
    if (!mounted || !_decoded.contains(_selected)) return;
    final first = _selected ~/ _step * _step;
    final done =
        first + _step > _last &&
        _decoded.contains(first) &&
        _decoded.contains(_last);
    widget.reader.viewed(_selected, 0, atEnd: done);
  }

  bool _scroll(ScrollNotification event) {
    if (event.depth != 0) return false;
    if (event is OverscrollNotification &&
        event.dragDetails != null &&
        !_zoomed &&
        _touches.length < 2) {
      _pull += event.overscroll;
    } else if (event is ScrollEndNotification) {
      if (_pull.abs() > 44) {
        final direction = _pull.sign.toInt();
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && !_zoomed) widget.onBoundary(direction);
        });
      }
      _pull = 0;
    } else if (event is ScrollStartNotification ||
        event is ScrollUpdateNotification) {
      _pull = 0;
    }
    return false;
  }

  Widget _page(int i) {
    final image = PageImage(
      url: widget.urls[i],
      local: widget.local,
      index: i,
      crop: _settings.crop,
      budget: widget.budget,
      onVisible: (index) {
        if (!mounted) return;
        _decoded.add(index);
        if (index ~/ _step == _selected ~/ _step) _seen();
      },
    );
    final caption = widget.reader.caption(i);
    if (caption.isEmpty) return image;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(child: image),
        ConstrainedBox(
          constraints: BoxConstraints(maxHeight: _size.height * .45),
          child: SingleChildScrollView(
            primary: false,
            child: ReaderCaption(caption),
          ),
        ),
      ],
    );
  }

  Widget _pages() => Directionality(
    textDirection: TextDirection.ltr,
    child: PageView.builder(
      controller: _pager,
      reverse: _settings.reverse,
      scrollDirection: _settings.mode.horizontalAxis
          ? Axis.horizontal
          : Axis.vertical,
      physics: _zoomed
          ? const NeverScrollableScrollPhysics()
          : const AlwaysScrollableScrollPhysics(
              parent: ClampingScrollPhysics(),
            ),
      allowImplicitScrolling: !widget.budget.compact,
      itemCount: _last ~/ _step + 1,
      onPageChanged: (group) {
        setState(() => _selected = group * _step);
        _decoded.removeWhere((i) => (i ~/ _step - group).abs() > 1);
        WidgetsBinding.instance.addPostFrameCallback((_) => _seen());
      },
      itemBuilder: (context, group) => Padding(
        padding: EdgeInsets.symmetric(
          horizontal: _settings.mode.horizontalAxis ? _settings.gap / 2 : 0,
          vertical: _settings.mode.horizontalAxis ? 0 : _settings.gap / 2,
        ),
        child: Row(
          textDirection: _settings.reverse
              ? TextDirection.rtl
              : TextDirection.ltr,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (
              var i = group * _step;
              i < math.min((group + 1) * _step, _last + 1);
              i++
            ) ...[
              if (i % _step != 0) SizedBox(width: _settings.gap),
              Expanded(child: _page(i)),
            ],
          ],
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      _size = box.biggest;
      final loc = AppLocalizations.of(context);
      return Semantics(
        label: loc.readerControls,
        onTap: widget.onChrome,
        onIncrease: () => step(1),
        onDecrease: () => step(-1),
        child: Listener(
          behavior: HitTestBehavior.opaque,
          onPointerDown: (event) =>
              _touches[event.pointer] = event.localPosition,
          onPointerUp: (event) => _touches.remove(event.pointer),
          onPointerCancel: (event) => _touches.remove(event.pointer),
          onPointerMove: _move,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            excludeFromSemantics: true,
            onDoubleTapDown: (details) => _doubleTap = details.localPosition,
            onDoubleTap: () {
              if (!resetZoom()) _zoom(2.5, _doubleTap * (-1.5));
            },
            onTapUp: (details) {
              final vertical = !_settings.mode.horizontalAxis;
              final pos = vertical
                  ? details.localPosition.dy / box.maxHeight
                  : details.localPosition.dx / box.maxWidth;
              if (_zoomed || (pos > .28 && pos < .72)) {
                widget.onChrome();
                return;
              }
              step((pos < .5) != _settings.reverse ? -1 : 1);
            },
            child: ClipRect(
              child: ValueListenableBuilder(
                valueListenable: _transform,
                builder: (context, matrix, child) =>
                    Transform(transform: matrix, child: child),
                child: NotificationListener<ScrollNotification>(
                  onNotification: _scroll,
                  child: _settings.mode.paged
                      ? _pages()
                      : ReaderStrip(
                          key: _strip,
                          reader: widget.reader,
                          budget: widget.budget,
                          width: box.maxWidth,
                          height: box.maxHeight,
                          zoomed: _zoomed,
                          urls: widget.urls,
                          local: widget.local,
                        ),
                ),
              ),
            ),
          ),
        ),
      );
    },
  );
}
