part of 'app_notification.dart';

class _Capsule extends StatefulWidget {
  const _Capsule({
    super.key,
    required this.notice,
    required this.motion,
    required this.dismiss,
    required this.activate,
  });

  final _Notice notice;
  final Animation<double> motion;
  final VoidCallback dismiss;
  final VoidCallback activate;

  @override
  State<_Capsule> createState() => _CapsuleState();
}

class _CapsuleState extends State<_Capsule> {
  double _drag = 0;

  @override
  Widget build(BuildContext context) {
    final notice = widget.notice;
    final colors = context.appColors;
    final style = _NotificationStyle(colors, notice.kind);
    final progress = notice.progress;
    final label = notice.actionLabel;
    final message = progress == null
        ? notice.message
        : '${notice.message} · ${(progress * 100).round()}%';
    final compact =
        MediaQuery.textScalerOf(context).scale(15) > 20 ||
        MediaQuery.sizeOf(context).width < 360;
    final action = label == null
        ? null
        : TextButton(
            onPressed: widget.activate,
            style: TextButton.styleFrom(
              foregroundColor: colors.accent,
              minimumSize: const Size.square(AppSpacing.touchTarget),
              padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
            ),
            child: Text(label, maxLines: 2, overflow: TextOverflow.ellipsis),
          );
    return Semantics(
      container: true,
      liveRegion: true,
      onDismiss: widget.dismiss,
      child: GestureDetector(
        dragStartBehavior: DragStartBehavior.down,
        onVerticalDragStart: (_) => _drag = 0,
        onVerticalDragUpdate: (details) => _drag += details.delta.dy,
        onVerticalDragEnd: (details) {
          if (_drag < -16 || (details.primaryVelocity ?? 0) < -280) {
            widget.dismiss();
          }
        },
        child: Container(
          constraints: const BoxConstraints(
            maxWidth: _NotificationStyle.maxWidth,
          ),
          decoration: style.decoration,
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              borderRadius: _NotificationStyle.radius,
              onTap: widget.dismiss,
              child: Padding(
                padding: EdgeInsetsDirectional.fromSTEB(
                  10,
                  3,
                  action == null ? 20 : 8,
                  3,
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    ExcludeSemantics(child: _indicator(style)),
                    const SizedBox(width: AppSpacing.md),
                    Flexible(
                      flex: 2,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          vertical: AppSpacing.sm,
                        ),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              message,
                              maxLines: 4,
                              overflow: TextOverflow.ellipsis,
                              style: style.text,
                            ),
                            if (compact && action != null) action,
                          ],
                        ),
                      ),
                    ),
                    if (!compact && action != null) Flexible(child: action),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _indicator(_NotificationStyle style) {
    final kind = widget.notice.kind;
    final color = style.accent;
    final symbol = switch (kind) {
      _Kind.success || _Kind.error => CustomPaint(
        size: const Size.square(20),
        painter: _MarkPainter(widget.motion, color, kind == _Kind.success),
      ),
      _Kind.info => AppIcon(AppIcons.informationCircle, color: color),
      _Kind.warning => AppIcon(AppIcons.alert02, color: color),
      _Kind.loading => AppLoading(size: 22, color: color),
      _Kind.progress => SizedBox.square(
        dimension: 22,
        child: CircularProgressIndicator(
          value: widget.notice.progress,
          color: color,
          strokeWidth: 2.5,
          strokeCap: StrokeCap.round,
          backgroundColor: color.withValues(alpha: .2),
        ),
      ),
    };
    return SizedBox(
      height: AppSpacing.touchTarget,
      child: Center(
        widthFactor: 1,
        child: DecoratedBox(
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: color.withValues(alpha: .12),
          ),
          child: SizedBox.square(dimension: 34, child: Center(child: symbol)),
        ),
      ),
    );
  }
}
