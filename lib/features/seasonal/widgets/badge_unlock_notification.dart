import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/badges/animations/badge_reveal.dart';
import 'package:kumaanime/features/badges/domain/badge_models.dart';
import 'package:kumaanime/features/badges/presentation/badge_labels.dart';
import 'package:kumaanime/features/badges/widgets/nova_badge.dart';
import 'package:material_ui/material_ui.dart';

/// The app-wide unlock host owns the entrance, foreground timer and receipt ack.
class BadgeUnlockNotification extends StatelessWidget {
  const BadgeUnlockNotification({
    super.key,
    required this.entries,
    required this.promotion,
    required this.dismiss,
  });

  final List<BadgeEntry> entries;
  final bool promotion;
  final VoidCallback dismiss;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final labels = BadgeLabels.of(context);
    final title = promotion
        ? labels.rankUp
        : labels.unlockedCount(entries.length);
    final name = entries.map((entry) => entry.name(labels.locale)).join(', ');
    const radius = BorderRadius.all(Radius.circular(AppRadius.sheet));
    return Semantics(
      container: true,
      liveRegion: true,
      onDismiss: dismiss,
      child: GestureDetector(
        onVerticalDragUpdate: (details) {
          if (details.localPosition.dy < 0) dismiss();
        },
        onVerticalDragEnd: (details) {
          if ((details.primaryVelocity ?? 0) < 0) dismiss();
        },
        child: Container(
          constraints: const BoxConstraints(maxWidth: 460),
          decoration: BoxDecoration(
            color: colors.isAmoled ? colors.background : colors.layer,
            borderRadius: radius,
            border: Border.all(color: colors.stroke, width: .8),
            boxShadow: AppTokens.shadow(2),
          ),
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              borderRadius: radius,
              enableFeedback: false,
              onTap: dismiss,
              child: Padding(
                padding: const EdgeInsetsDirectional.fromSTEB(12, 10, 20, 10),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  spacing: AppSpacing.md,
                  children: [
                    ExcludeSemantics(
                      child: NovaBadge(
                        id: entries.first.id,
                        size: AppSpacing.touchTarget,
                        motion: promotion
                            ? BadgeMotion.promotion
                            : BadgeMotion.unlock,
                      ),
                    ),
                    Flexible(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Flexible(
                            child: Text(
                              title,
                              style: colors.typography.bodySub,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          Flexible(
                            child: Text(
                              name,
                              style: colors.typography.subtitle,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
