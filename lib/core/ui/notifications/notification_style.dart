part of 'app_notification.dart';

class _NotificationStyle {
  _NotificationStyle(AppColors colors, _Kind kind)
    : accent = switch (kind) {
        _Kind.success => colors.success,
        _Kind.error => colors.danger,
        _Kind.warning => colors.warning,
        _ => colors.accent,
      },
      surface = colors.isAmoled ? colors.background : colors.layer,
      border = colors.stroke,
      text = colors.typography.bodyStrong.copyWith(height: 1.3);

  final Color accent;
  final Color surface;
  final Color border;
  final TextStyle text;

  static const maxWidth = 460.0;
  static const radius = BorderRadius.all(Radius.circular(28));

  BoxDecoration get decoration => BoxDecoration(
    color: surface,
    borderRadius: radius,
    border: Border.all(color: border, width: .8),
    boxShadow: AppTokens.shadow(2),
  );
}
