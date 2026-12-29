import 'dart:math';

import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/ui/ui.dart';

enum SeekbarStyle { standard, wavy, thick, circular, simple }

SeekbarStyle seekbarStyleFromString(String? value) {
  switch (value) {
    case 'wavy':
      return SeekbarStyle.wavy;
    case 'thick':
      return SeekbarStyle.thick;
    case 'circular':
      return SeekbarStyle.circular;
    case 'simple':
      return SeekbarStyle.simple;
    default:
      return SeekbarStyle.standard;
  }
}

class StyledSeekBar extends StatefulWidget {
  final SeekbarStyle style;
  final double value;
  final double max;
  final double? secondaryValue;
  final bool isPlaying;
  final bool showThumb;
  final Color activeColor;
  final ValueChanged<double>? onChanged;
  final ValueChanged<double>? onChangeStart;
  final ValueChanged<double>? onChangeEnd;
  final VoidCallback? onChangeCancel;

  const StyledSeekBar({
    super.key,
    required this.style,
    required this.value,
    required this.max,
    required this.activeColor,
    this.secondaryValue,
    this.isPlaying = true,
    this.showThumb = true,
    this.onChanged,
    this.onChangeStart,
    this.onChangeEnd,
    this.onChangeCancel,
  });

  @override
  State<StyledSeekBar> createState() => _StyledSeekBarState();
}

class _StyledSeekBarState extends State<StyledSeekBar>
    with TickerProviderStateMixin {
  late final AnimationController _phase;
  late final AnimationController _amplitude;
  double? _dragValue;
  double _width = 0;
  bool _reduced = false;
  late final _animation = Listenable.merge([_phase, _amplitude]);

  bool get _wavy =>
      widget.style == SeekbarStyle.wavy ||
      widget.style == SeekbarStyle.circular;

  @override
  void initState() {
    super.initState();
    _phase = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1100),
    );
    _amplitude = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 350),
      value: widget.isPlaying ? 1 : 0,
    );
    _amplitude.addStatusListener((status) {
      if (status == AnimationStatus.dismissed) _phase.stop();
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduced = MediaQuery.disableAnimationsOf(context) || AppAnimations.reduce;
    _syncPhase();
  }

  void _syncPhase() {
    if (_reduced || !_wavy) {
      if (_phase.isAnimating) _phase.stop();
      if (_amplitude.isAnimating) _amplitude.stop();
      if (_reduced) _amplitude.value = widget.isPlaying ? 1 : 0;
    } else if (widget.isPlaying) {
      if (!_phase.isAnimating) _phase.repeat();
    } else if (_amplitude.value == 0 && _phase.isAnimating) {
      _phase.stop();
    }
  }

  @override
  void didUpdateWidget(covariant StyledSeekBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    _reduced = AppAnimations.reduce || MediaQuery.disableAnimationsOf(context);
    if (widget.isPlaying != oldWidget.isPlaying ||
        widget.style != oldWidget.style) {
      if (_reduced || !_wavy) {
        _amplitude.value = widget.isPlaying ? 1 : 0;
      } else {
        widget.isPlaying ? _amplitude.forward() : _amplitude.reverse();
      }
    }
    _syncPhase();
  }

  @override
  void dispose() {
    _phase.dispose();
    _amplitude.dispose();
    super.dispose();
  }

  double _valueFromDx(double dx) {
    if (_width <= 0 || widget.max <= 0) return 0;
    return (dx / _width).clamp(0.0, 1.0) * widget.max;
  }

  void _seek(double value) {
    widget.onChangeStart?.call(value);
    widget.onChanged?.call(value);
    widget.onChangeEnd?.call(value);
  }

  void _cancelDrag() {
    if (_dragValue == null) return;
    setState(() => _dragValue = null);
    widget.onChangeCancel?.call();
  }

  void _finishDrag() {
    if (_dragValue == null) return;
    widget.onChangeEnd?.call(_dragValue!);
    setState(() => _dragValue = null);
  }

  @override
  Widget build(BuildContext context) {
    final enabled = widget.max > 0 && widget.onChanged != null;
    final current = (_dragValue ?? widget.value)
        .clamp(0.0, max(0.0, widget.max))
        .toDouble();
    final next = min(widget.max, current + 10);
    final previous = max(0.0, current - 10);
    String timestamp(double value) {
      final seconds = value.round();
      return '${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}';
    }

    return Semantics(
      slider: true,
      enabled: enabled,
      value: timestamp(current),
      increasedValue: enabled ? timestamp(next) : null,
      decreasedValue: enabled ? timestamp(previous) : null,
      onIncrease: enabled ? () => _seek(next) : null,
      onDecrease: enabled ? () => _seek(previous) : null,
      child: LayoutBuilder(
        builder: (context, constraints) {
          _width = constraints.maxWidth;
          return Listener(
            onPointerCancel: (_) => _cancelDrag(),
            child: GestureDetector(
            excludeFromSemantics: true,
            behavior: HitTestBehavior.opaque,
            onHorizontalDragStart: !enabled
                ? null
                : (d) {
                    final value = _valueFromDx(d.localPosition.dx);
                    setState(() => _dragValue = value);
                    widget.onChangeStart?.call(value);
                  },
            onHorizontalDragUpdate: !enabled
                ? null
                : (d) {
                    final value = _valueFromDx(d.localPosition.dx);
                    setState(() => _dragValue = value);
                    widget.onChanged?.call(value);
                  },
            onHorizontalDragEnd: !enabled ? null : (_) => _finishDrag(),
            onHorizontalDragCancel: !enabled ? null : _cancelDrag,
            onTapUp: !enabled
                ? null
                : (d) => _seek(_valueFromDx(d.localPosition.dx)),
            child: CustomPaint(
              size: const Size(double.infinity, 24),
              painter: _SeekBarPainter(
                style: widget.style,
                value: current,
                max: widget.max <= 0 ? 1 : widget.max,
                buffered: widget.secondaryValue,
                phase: _phase,
                amplitude: _wavy ? 2.5 : 0,
                amplitudeAnimation: _amplitude,
                repaint: _animation,
                showThumb: widget.showThumb,
                activeColor: widget.activeColor,
              ),
            ),
          ));
        },
      ),
    );
  }
}

class SeekbarProgressBar extends StatelessWidget {
  final SeekbarStyle style;
  final double value;
  final Color activeColor;
  final double height;

  const SeekbarProgressBar({
    super.key,
    required this.style,
    required this.value,
    required this.activeColor,
    this.height = 16,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: height,
      width: double.infinity,
      child: CustomPaint(
        painter: _SeekBarPainter(
          style: style,
          value: value.clamp(0.0, 1.0),
          max: 1,
          buffered: null,
          amplitude:
              (style == SeekbarStyle.wavy || style == SeekbarStyle.circular)
              ? 2.0
              : 0,
          showThumb: true,
          activeColor: activeColor,
        ),
      ),
    );
  }
}

class SeekbarStylePreview extends StatefulWidget {
  final SeekbarStyle style;
  final Color activeColor;

  const SeekbarStylePreview({
    super.key,
    required this.style,
    required this.activeColor,
  });

  @override
  State<SeekbarStylePreview> createState() => _SeekbarStylePreviewState();
}

class _SeekbarStylePreviewState extends State<SeekbarStylePreview>
    with SingleTickerProviderStateMixin {
  late final AnimationController _phase;

  bool get _wavy =>
      widget.style == SeekbarStyle.wavy ||
      widget.style == SeekbarStyle.circular;

  @override
  void initState() {
    super.initState();
    _phase = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1100),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncAnimation();
  }

  @override
  void didUpdateWidget(covariant SeekbarStylePreview oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncAnimation();
  }

  void _syncAnimation() {
    if (_wavy &&
        !AppAnimations.reduce &&
        !MediaQuery.disableAnimationsOf(context)) {
      if (!_phase.isAnimating) _phase.repeat();
    } else {
      _phase.stop();
    }
  }

  @override
  void dispose() {
    _phase.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final preview = CustomPaint(
      size: const Size(64, 24),
      painter: _SeekBarPainter(
        style: widget.style,
        value: 0.5,
        max: 1,
        buffered: null,
        phase: _phase,
        repaint: _phase,
        amplitude: _wavy ? 2.5 : 0,
        showThumb: true,
        activeColor: widget.activeColor,
      ),
    );
    return _phase.isAnimating ? RepaintBoundary(child: preview) : preview;
  }
}

class _SeekBarPainter extends CustomPainter {
  final SeekbarStyle style;
  final double value;
  final double max;
  final double? buffered;
  final Animation<double>? phase;
  final Animation<double>? amplitudeAnimation;
  final double amplitude;
  final bool showThumb;
  final Color activeColor;

  _SeekBarPainter({
    required this.style,
    required this.value,
    required this.max,
    required this.buffered,
    this.phase,
    this.amplitudeAnimation,
    super.repaint,
    required this.amplitude,
    required this.showThumb,
    required this.activeColor,
  });

  double get _trackStroke {
    switch (style) {
      case SeekbarStyle.thick:
        return 12;
      case SeekbarStyle.simple:
        return 3;
      default:
        return 3.5;
    }
  }

  double get _activeStroke {
    switch (style) {
      case SeekbarStyle.wavy:
      case SeekbarStyle.circular:
        return 5;
      case SeekbarStyle.thick:
        return 12;
      case SeekbarStyle.simple:
        return 3;
      case SeekbarStyle.standard:
        return 4;
    }
  }

  double get _inactiveAlpha {
    switch (style) {
      case SeekbarStyle.thick:
        return 0.2;
      case SeekbarStyle.simple:
        return 0.1;
      default:
        return 0.15;
    }
  }

  Color get _activeEffective => style == SeekbarStyle.simple
      ? activeColor.withValues(alpha: 0.8)
      : activeColor;

  bool get _hasThumb =>
      style == SeekbarStyle.standard || style == SeekbarStyle.circular;

  @override
  void paint(Canvas canvas, Size size) {
    final centerY = size.height / 2;
    final width = size.width;
    final valueX = (value / max).clamp(0.0, 1.0) * width;

    canvas.drawLine(
      Offset(valueX, centerY),
      Offset(width, centerY),
      Paint()
        ..color = Colors.white.withValues(alpha: _inactiveAlpha)
        ..strokeWidth = _trackStroke
        ..strokeCap = StrokeCap.round
        ..style = PaintingStyle.stroke,
    );

    if (buffered != null) {
      final bufferedX = (buffered! / max).clamp(0.0, 1.0) * width;
      if (bufferedX > valueX) {
        canvas.drawLine(
          Offset(valueX, centerY),
          Offset(bufferedX, centerY),
          Paint()
            ..color = Colors.white.withValues(alpha: _inactiveAlpha + 0.15)
            ..strokeWidth = _trackStroke
            ..strokeCap = StrokeCap.round
            ..style = PaintingStyle.stroke,
        );
      }
    }

    final activePaint = Paint()
      ..color = _activeEffective
      ..strokeWidth = _activeStroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..style = PaintingStyle.stroke;

    final waveHeight = amplitude * (amplitudeAnimation?.value ?? 1);
    if (waveHeight >= 0.15 && valueX > 1) {
      final angle = (phase?.value ?? 0) * 2 * pi;
      const wavelength = 22.0;
      final path = Path()..moveTo(0, centerY);
      for (double x = 0; x <= valueX; x += 2) {
        final y = centerY + waveHeight * sin((x / wavelength) * 2 * pi + angle);
        path.lineTo(x, y);
      }
      canvas.drawPath(path, activePaint);
    } else {
      canvas.drawLine(Offset(0, centerY), Offset(valueX, centerY), activePaint);
    }

    if (showThumb && _hasThumb) {
      canvas.drawCircle(
        Offset(valueX, centerY),
        7,
        Paint()..color = activeColor,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _SeekBarPainter old) {
    return old.value != value ||
        old.phase != phase ||
        old.amplitudeAnimation != amplitudeAnimation ||
        old.amplitude != amplitude ||
        old.buffered != buffered ||
        old.max != max ||
        old.style != style ||
        old.showThumb != showThumb ||
        old.activeColor != activeColor;
  }
}
