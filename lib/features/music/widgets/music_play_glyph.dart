import 'package:kumaanime/core/ui/ui.dart';
import 'package:material_ui/material_ui.dart';

class MusicPlayGlyph extends StatefulWidget {
  const MusicPlayGlyph({
    super.key,
    required this.pausing,
    required this.size,
    this.color,
  });

  final bool pausing;
  final double size;
  final Color? color;

  @override
  State<MusicPlayGlyph> createState() => _MusicPlayGlyphState();
}

class _MusicPlayGlyphState extends State<MusicPlayGlyph>
    with SingleTickerProviderStateMixin {
  double get _target => widget.pausing ? 1 : 0;
  late final _progress = AnimationController(vsync: this, value: _target);

  @override
  void didUpdateWidget(MusicPlayGlyph oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.pausing == widget.pausing) return;
    _progress.animateTo(
      _target,
      duration: AppAnimations.disabled(context)
          ? Duration.zero
          : AppAnimations.normal,
      curve: AppAnimations.curve,
    );
  }

  @override
  void dispose() {
    _progress.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedIcon(
    icon: AnimatedIcons.play_pause,
    progress: _progress,
    color: widget.color ?? context.appColors.text,
    size: widget.size,
  );
}
