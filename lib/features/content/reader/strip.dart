import 'dart:async';
import 'dart:math' as math;

import 'package:kumaanime/core/ui/ui.dart';
import 'package:material_ui/material_ui.dart';

import 'controller.dart';
import 'page_image.dart';
import 'reading.dart';

class ReaderStrip extends StatefulWidget {
  const ReaderStrip({
    super.key,
    required this.reader,
    required this.width,
    required this.height,
    required this.zoomed,
    required this.budget,
    required this.urls,
    required this.local,
  });
  final NovaReaderController reader;
  final ReaderBudget budget;
  final double width, height;
  final bool zoomed, local;
  final List<String> urls;
  @override
  State<ReaderStrip> createState() => ReaderStripState();
}

class ReaderStripState extends State<ReaderStrip> {
  late final _layout = StripLayout(widget.urls.length, widget.width * 1.45);
  late final _scroll = ScrollController(
    initialScrollOffset: _layout.starts[widget.reader.index],
    keepScrollOffset: false,
  );
  late int _initial = widget.reader.index;
  late double _fraction = widget.reader.fraction;
  bool _restoring = true;
  final _ratios = <int, double>{};
  final _captions = <int, ReaderCaption>{};
  double? _pending;
  bool _scheduled = false;

  double _height(int page) =>
      _layout.extent(page) -
      (page == widget.urls.length - 1 ? 0 : widget.reader.settings.gap);

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  bool advance(int delta) {
    if (!_scroll.hasClients) return false;
    final pos = _scroll.position;
    final next = (pos.pixels + widget.height * .88 * delta).clamp(
      0.0,
      pos.maxScrollExtent,
    );
    if ((next - pos.pixels).abs() < .5) return false;
    _restoring = false;
    _pending = null;
    if (AppAnimations.disabled(context)) {
      _scroll.jumpTo(next);
    } else {
      unawaited(
        _scroll.animateTo(
          next,
          duration: AppAnimations.normal,
          curve: AppAnimations.curve,
        ),
      );
    }
    return true;
  }

  void jump(int index) {
    _initial = index;
    _fraction = 0;
    _restoring = !_ratios.containsKey(index);
    _pending = null;
    if (_scroll.hasClients)
      _scroll.jumpTo(
        math.min(_layout.starts[index], _scroll.position.maxScrollExtent),
      );
  }

  void _measure(int page, double ratio) {
    if (!_scroll.hasClients || _ratios[page] == ratio) return;
    _ratios[page] = ratio;
    final text = widget.reader.caption(page);
    final caption = text.isEmpty ? null : ReaderCaption(text);
    if (caption != null) _captions[page] = caption;
    final measured = widget.width * ratio +
        (caption?.height(context, widget.width) ?? 0);
    final size =
        measured +
        (page == widget.urls.length - 1 ? 0 : widget.reader.settings.gap);
    final before = _pending ?? _scroll.offset;
    var after = _layout.measure(page, size, before);
    if (page == _initial && _restoring) {
      _restoring = false;
      after = _layout.starts[page] + _fraction * measured;
    }
    if ((after - before).abs() > .1) _pending = after;
    setState(() {});
    if (_scheduled) return;
    _scheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _scheduled = false;
      final target = _pending;
      _pending = null;
      if (!mounted || !_scroll.hasClients) return;
      final next = (target ?? _scroll.offset).clamp(
        0.0,
        _scroll.position.maxScrollExtent,
      );
      if (next != _scroll.offset) {
        _scroll.jumpTo(next);
      } else if (target != null || _scroll.position.atEdge) {
        // A dimension correction at the trailing edge can be silent.
        setState(() {});
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final settings = widget.reader.settings;
    final buffer = widget.height * widget.budget.buffer;
    return NotificationListener<ScrollStartNotification>(
      onNotification: (n) {
        if (n.dragDetails != null) {
          _restoring = false;
          _pending = null;
        }
        return false;
      },
      child: SingleChildScrollView(
        controller: _scroll,
        physics: widget.zoomed
            ? const NeverScrollableScrollPhysics()
            : const AlwaysScrollableScrollPhysics(
                parent: ClampingScrollPhysics(),
              ),
        child: SizedBox(
          height: _layout.height,
          width: widget.width,
          child: AnimatedBuilder(
            animation: _scroll,
            builder: (context, _) {
              final y =
                  _pending ??
                  (_scroll.hasClients
                      ? _scroll.offset
                      : _scroll.initialScrollOffset);
              final end = y + widget.height;
              final start = _layout.pageAt(y - buffer),
                  last = _layout.pageAt(end + buffer);
              final atEnd = end >= _layout.height - .5;
              final anchor = atEnd
                  ? _layout.height - .1
                  : y + math.min(widget.height * .18, 72.0);
              final current = _layout.pageAt(anchor);
              return Stack(
                children: [
                  for (var page = start; page <= last; page++) ...[
                    Positioned(
                      key: ValueKey(page),
                      top: _layout.starts[page],
                      width: widget.width,
                      height: _ratios.containsKey(page)
                          ? _ratios[page]! * widget.width
                          : _layout.extent(page),
                      child: PageImage(
                        url: widget.urls[page],
                        local: widget.local,
                        index: page,
                        crop: settings.crop,
                        budget: widget.budget,
                        from: y - buffer - _layout.starts[page],
                        to: end + buffer - _layout.starts[page],
                        anchor: current == page
                            ? anchor - _layout.starts[page]
                            : null,
                        end: atEnd,
                        onMeasured: (ratio) => _measure(page, ratio),
                        onVisible: (index) {
                          if (!mounted ||
                              _pending != null ||
                              _restoring ||
                              index != current ||
                              !_scroll.hasClients ||
                              (_scroll.offset - y).abs() > .5)
                            return;
                          final fraction =
                              ((y - _layout.starts[index]) / _height(index))
                                  .clamp(0.0, 1.0);
                          widget.reader.viewed(index, fraction, atEnd: atEnd);
                        },
                      ),
                    ),
                    if (_captions[page] case final caption?)
                      Positioned(
                        top: _layout.starts[page] + _ratios[page]! * widget.width,
                        width: widget.width,
                        child: caption,
                      ),
                  ],
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}
