import 'package:kumaanime/core/ui/ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';

class ComingSoonOverlay extends StatelessWidget {
  final Widget child;
  final String? title;
  final String? message;
  final IconData icon;

  const ComingSoonOverlay({
    super.key,
    required this.child,
    this.title,
    this.message,
    this.icon = Icons.auto_awesome_rounded,
  });

  factory ComingSoonOverlay.manga({
    required BuildContext context,
    required Widget child,
  }) {
    final loc = AppLocalizations.of(context);
    return ComingSoonOverlay(
      title: loc.tabTerbaruManga,
      message: loc.plgComingSoon,
      icon: Icons.menu_book_rounded,
      child: child,
    );
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.appColors;
    return Stack(
      children: [
        ExcludeSemantics(child: IgnorePointer(child: child)),
        Positioned.fill(
          child: Container(
            color: palette.background.withValues(alpha: 0.94),
            child: Center(
              child: Padding(
                padding: const EdgeInsets.all(24.0),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: palette.layer,
                        shape: BoxShape.circle,
                      ),
                      child: AppIcon(
                        icon,
                        size: AppIconSize.xl,
                        color: palette.accent,
                      ),
                    ),
                    const SizedBox(height: 16),
                    if (title != null) ...[
                      Text(
                        title!,
                        style: TextStyle(
                          color: palette.text,
                          fontSize: 22,
                          fontWeight: FontWeight.bold,
                        ),
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 8),
                    ],
                    Text(
                      message ?? "Coming Soon",
                      style: TextStyle(color: palette.textSub, fontSize: 14),
                      textAlign: TextAlign.center,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
