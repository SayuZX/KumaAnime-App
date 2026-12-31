import 'package:kumaanime/core/data/resumeSession.dart';
import 'package:kumaanime/core/design_system/cards/nova_card.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

class ResumeBanner extends StatelessWidget {
  final ValueChanged<Map<String, dynamic>> onResume;
  const ResumeBanner({super.key, required this.onResume});

  @override
  Widget build(BuildContext context) {
    final gutter = AppSpacing.gutter(MediaQuery.sizeOf(context).width);
    return ValueListenableBuilder<Map<String, dynamic>?>(
      valueListenable: ResumeSession.notifier,
      builder: (context, session, _) {
        if (session == null) return const SizedBox.shrink();
        return Padding(
          padding: EdgeInsets.fromLTRB(
            gutter,
            AppSpacing.xs,
            gutter,
            AppSpacing.md,
          ),
          child: SizedBox(
            height: ResumeCard.height(context),
            child: ResumeCard.session(
              context,
              session: session,
              onTap: () => onResume(session),
            ),
          ),
        );
      },
    );
  }
}

class ResumeCard extends StatelessWidget {
  const ResumeCard({
    super.key,
    required this.cover,
    required this.title,
    required this.subtitle,
    required this.progress,
    required this.onTap,
    this.resume = false,
  });

  factory ResumeCard.session(
    BuildContext context, {
    required Map<String, dynamic> session,
    required VoidCallback onTap,
  }) {
    final loc = AppLocalizations.of(context);
    final episode =
        session['episodeNumber'] ?? (session['episodeIndex'] as int) + 1;
    return ResumeCard(
      cover: session['cover'] as String?,
      title: session['title'] as String? ?? loc.libResume,
      subtitle: '${loc.libResume} · ${loc.episode} $episode',
      progress: (session['progress'] as num).toDouble(),
      onTap: onTap,
      resume: true,
    );
  }

  final String? cover;
  final String title;
  final String subtitle;
  final double? progress;
  final VoidCallback onTap;
  final bool resume;

  static double height(BuildContext context, {bool banner = true}) {
    final scaler = MediaQuery.textScalerOf(context);
    final lines =
        2 * (scaler.scale(14) * 1.25).ceil() + (scaler.scale(12) * 1.25).ceil();
    final content =
        AppSpacing.cardInsetsCompact.vertical +
        lines +
        AppSpacing.xs +
        AppSpacing.itemTight +
        3;
    if (!banner) return content;
    final poster = 54 * catalogScale + AppSpacing.sm;
    return content < poster ? poster : content;
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.appColors;
    final content = Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsetsDirectional.only(start: AppSpacing.sm),
          child: Align(
            child: ExcludeSemantics(
              child: FluentPoster(
                url: cover,
                width: 96 * catalogScale,
                height: 54 * catalogScale,
                radius: AppRadius.sm,
                alignment: const Alignment(0, -.48),
              ),
            ),
          ),
        ),
        Expanded(
          child: Padding(
            padding: AppSpacing.cardInsetsCompact,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: palette.typography.bodyStrong.copyWith(
                    fontSize: 14,
                    height: 1.25,
                  ),
                ),
                const SizedBox(height: AppSpacing.xs),
                Text(
                  subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: palette.typography.caption.copyWith(
                    fontSize: 12,
                    height: 1.25,
                  ),
                ),
                if (progress != null) ...[
                  const SizedBox(height: AppSpacing.itemTight),
                  FluentProgressBar(
                    value: progress!.clamp(0.0, 1.0),
                    height: 3,
                  ),
                ],
              ],
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsetsDirectional.only(end: AppSpacing.md),
          child: Center(
            child: AppIcon(
              resume ? AppIcons.playCircle : AppIcons.arrowRight01,
              size: resume ? AppIconSize.lg : AppIconSize.sm,
              color: resume ? palette.accent : palette.textSub,
            ),
          ),
        ),
      ],
    );
    return NovaCard(
      variant: NovaCardVariant.media,
      onTap: onTap,
      child: content,
    );
  }
}
