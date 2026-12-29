part of '../../../ui/pages/music/musicFullPlayer.dart';

class _FavoriteButton extends StatefulWidget {
  const _FavoriteButton({super.key, required this.music, required this.track});
  final MusicController music;
  final MusicTrack track;

  @override
  State<_FavoriteButton> createState() => _FavoriteButtonState();
}

class _FavoriteButtonState extends State<_FavoriteButton>
    with SingleTickerProviderStateMixin {
  late final _burst = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 720),
  );
  late bool _liked = widget.music.liked(widget.track);

  @override
  void initState() {
    super.initState();
    widget.music.addListener(_changed);
  }

  void _changed() {
    final liked = widget.music.liked(widget.track);
    if (liked == _liked) return;
    setState(() => _liked = liked);
    if (liked && !AppAnimations.disabled(context)) {
      _burst.forward(from: 0);
    } else {
      _burst.reset();
    }
  }

  @override
  void dispose() {
    widget.music.removeListener(_changed);
    _burst.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final loc = AppLocalizations.of(context);
    return RepaintBoundary(
      child: CustomPaint(
        foregroundPainter: _LikeBurst(_burst, colors.danger),
        child: IconButton(
          tooltip: _liked ? loc.musicUnfavorite : loc.musicFavorite,
          isSelected: _liked,
          style: IconButton.styleFrom(
            backgroundColor: colors.text.withValues(alpha: .12),
            minimumSize: const Size.square(48),
          ),
          onPressed: () {
            widget.music.preferences.feedback();
            widget.music.favorite(widget.track);
          },
          icon: AnimatedBuilder(
            animation: _burst,
            builder: (context, child) => Transform.scale(
              scale:
                  1 +
                  .38 *
                      math.sin(_burst.value * math.pi * 4) *
                      math.exp(-5 * _burst.value),
              child: child,
            ),
            child: NovaIcon(
              NovaIcons.favorite,
              variant: _liked
                  ? NovaIconVariant.filled
                  : NovaIconVariant.outlined,
              color: _liked ? colors.danger : colors.text,
              size: 22,
            ),
          ),
        ),
      ),
    );
  }
}

class _LikeBurst extends CustomPainter {
  _LikeBurst(this.animation, this.color) : super(repaint: animation);
  final Animation<double> animation;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final t = animation.value;
    if (t == 0 || t == 1) return;
    final center = size.center(Offset.zero);
    final paint = Paint()..color = color.withValues(alpha: 1 - t);
    for (var i = 0; i < 10; i++) {
      final r = 12 + (i.isEven ? 21 : 16) * Curves.easeOut.transform(t);
      canvas.drawCircle(
        center + Offset.fromDirection(i * math.pi / 5, r),
        2.2 * (1 - t),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_LikeBurst old) =>
      color != old.color || animation != old.animation;
}
