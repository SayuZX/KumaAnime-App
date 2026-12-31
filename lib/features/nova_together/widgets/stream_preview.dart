import 'dart:math' as math;

import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

class StreamPreview extends StatefulWidget {
  const StreamPreview({super.key, required this.child, required this.hide});
  final Widget child;
  final VoidCallback hide;

  @override
  State<StreamPreview> createState() => _StreamPreviewState();
}

class _StreamPreviewState extends State<StreamPreview> {
  Alignment _alignment = const Alignment(1, 1);

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    return LayoutBuilder(
      builder: (context, box) {
        if (box.maxHeight < 136 || box.maxWidth < 176)
          return const SizedBox.shrink();
        final width = (box.maxWidth * .32).clamp(96.0, 180.0);
        final height = math.min(
          width,
          (box.maxHeight * .32).clamp(76.0, 144.0),
        );
        final dx = box.maxWidth - width;
        final dy = box.maxHeight - height;
        return Align(
          alignment: _alignment,
          child: Semantics(
            container: true,
            label: loc.ntRoomPreview,
            child: GestureDetector(
              onPanUpdate: (event) => setState(() {
                _alignment = Alignment(
                  (_alignment.x + 2 * event.delta.dx / dx).clamp(-1.0, 1.0),
                  (_alignment.y + 2 * event.delta.dy / dy).clamp(-1.0, 1.0),
                );
              }),
              child: SizedBox(
                width: width,
                height: height,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    widget.child,
                    Align(
                      alignment: Alignment.topRight,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          AppIconButton(
                            tooltip: loc.directMove,
                            icon: AppIcons.arrowTurnBackward,
                            color: Colors.white,
                            backgroundColor: Colors.black54,
                            onPressed: () => setState(() {
                              _alignment = Alignment(
                                _alignment.y >= 0 ? -1 : 1,
                                _alignment.x >= 0 ? 1 : -1,
                              );
                            }),
                          ),
                          AppIconButton(
                            tooltip: loc.ntRoomHidePreview,
                            icon: AppIcons.cancel01,
                            color: Colors.white,
                            backgroundColor: Colors.black54,
                            onPressed: widget.hide,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
