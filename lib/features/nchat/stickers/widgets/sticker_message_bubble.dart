import 'package:material_ui/material_ui.dart';
import 'package:visibility_detector/visibility_detector.dart';

import '../models/sticker_model.dart';
import 'animated_sticker.dart';

/// ListView also builds rows outside the viewport. Keep only their PNG until
/// the artwork is actually visible, not an active decoder per cached row.
class StickerMessageBubble extends StatefulWidget {
  const StickerMessageBubble({
    super.key,
    required this.sticker,
    required this.room,
    required this.size,
  });

  final StickerModel sticker;
  final String room;
  final double size;

  @override
  State<StickerMessageBubble> createState() => _StickerMessageBubbleState();
}

class _StickerMessageBubbleState extends State<StickerMessageBubble> {
  final _key = UniqueKey();
  bool _visible = false;

  void _onVisibility(VisibilityInfo info) {
    final visible = !info.visibleBounds.isEmpty;
    if (mounted && _visible != visible) setState(() => _visible = visible);
  }

  @override
  void dispose() {
    VisibilityDetectorController.instance.forget(_key);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final track = Scrollable.maybeOf(context) != null;
    final art = AnimatedSticker(
      key: ValueKey(widget.sticker.stickerId),
      sticker: widget.sticker,
      room: widget.room,
      size: widget.size,
      visible: !track || _visible,
    );
    if (!track) return art;
    return VisibilityDetector(
      key: _key,
      onVisibilityChanged: _onVisibility,
      child: art,
    );
  }
}
