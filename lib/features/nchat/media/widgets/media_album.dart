import 'dart:math' as math;

import 'package:kumaanime/core/messages/messageModels.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:material_ui/material_ui.dart';

/// Justified rows keep the media in send order. Each cell gets the size it
/// will actually paint, so the image decoder need not target the whole album.
class NChatMediaAlbumLayout extends StatelessWidget {
  const NChatMediaAlbumLayout({
    super.key,
    required this.items,
    required this.width,
    required this.cell,
  });

  final List<ChatMessage> items;
  final double width;
  final Widget Function(int index, Size size) cell;

  static const _gap = AppSpacing.xs / 2;
  static const _target = AppSpacing.touchTarget;
  static const _minHeight = _target * 2;

  double _aspect(int index) {
    final extras = items[index].extras;
    if (extras['viewOnce'] == true) return 1;
    final w = extras['width'];
    final h = extras['height'];
    if (w is! num ||
        h is! num ||
        !w.isFinite ||
        !h.isFinite ||
        w <= 0 ||
        h <= 0) {
      return 1;
    }
    // Extreme screenshots and panoramas must not squeeze out their siblings.
    return (w / h).clamp(.6, 1.8);
  }

  @override
  Widget build(BuildContext context) => SizedBox(
    width: width,
    child: LayoutBuilder(
      builder: (context, constraints) {
        final extent = constraints.maxWidth;
        final count = items.length;
        if (count == 0 || extent <= 0) return const SizedBox.shrink();
        final ratios = List<double>.generate(count, _aspect, growable: false);
        final canPair = extent >= _target * 2 + _gap;
        if (count == 3 && canPair && ratios.first < .9) {
          final rightRatio = 1 / (1 / ratios[1] + 1 / ratios[2]);
          final usable = extent - _gap;
          final left = (usable * ratios.first / (ratios.first + rightRatio))
              .clamp(
                math.max(_target, usable * .42),
                math.min(usable - _target, usable * .62),
              )
              .toDouble();
          final right = usable - left;
          final height = math.max(_minHeight * 2 + _gap, left / ratios.first);
          final upper = ((height - _gap) * ratios[2] / (ratios[1] + ratios[2]))
              .clamp(_minHeight, height - _gap - _minHeight);
          return Row(
            spacing: _gap,
            children: [
              cell(0, Size(left, height)),
              Column(
                mainAxisSize: MainAxisSize.min,
                spacing: _gap,
                children: [
                  cell(1, Size(right, upper)),
                  cell(2, Size(right, height - _gap - upper)),
                ],
              ),
            ],
          );
        }
        final stackWidePair = count == 2 && ratios.every((r) => r >= 1.5);
        final columns = !canPair || stackWidePair
            ? 1
            : count > 4 && extent >= 3 * (_target + AppSpacing.xxxl) + _gap * 2
            ? 3
            : 2;
        final rows = <Widget>[];
        var offset = 0;
        for (var left = (count / columns).ceil(); left > 0; left--) {
          final n = (count - offset) ~/ left;
          final usable = extent - _gap * (n - 1);
          var sum = 0.0;
          for (var i = 0; i < n; i++) {
            sum += ratios[offset + i];
          }
          final average = usable / n;
          final height = math.max(
            _minHeight,
            math.min(usable / sum, average * (n == 1 ? .72 : 1.45)),
          );
          final cells = <Widget>[];
          var remaining = usable;
          for (var i = 0; i < n; i++) {
            final ratio = ratios[offset];
            final w = i == n - 1
                ? remaining
                : (remaining * ratio / sum).clamp(
                    _target,
                    remaining - _target * (n - i - 1),
                  );
            cells.add(cell(offset++, Size(w, height)));
            remaining -= w;
            sum -= ratio;
          }
          rows.add(Row(spacing: _gap, children: cells));
        }
        return Column(
          mainAxisSize: MainAxisSize.min,
          spacing: _gap,
          children: rows,
        );
      },
    ),
  );
}
