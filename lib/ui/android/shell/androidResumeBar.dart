import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/core/data/resumeSession.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/shell/androidRoutes.dart';

class AndroidResumeBar extends StatelessWidget {
  final double bottomOffset;
  final double leftOffset;

  const AndroidResumeBar({
    super.key,
    required this.bottomOffset,
    this.leftOffset = 0,
  });

  static String formatMs(int ms) {
    final d = Duration(milliseconds: ms);
    final h = d.inHours;
    final m = d.inMinutes.remainder(60).toString().padLeft(h > 0 ? 2 : 1, '0');
    final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return h > 0 ? "$h:$m:$s" : "$m:$s";
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<Map<String, dynamic>?>(
      valueListenable: ResumeSession.notifier,
      builder: (context, session, _) {
        return AnimatedPositioned(
          duration: AppAnimations.disabled(context)
              ? Duration.zero
              : AppAnimations.normal,
          curve: AppAnimations.curve,
          left: 16 + leftOffset,
          right: 16,
          bottom: session == null ? -(120 + bottomOffset) : bottomOffset,
          child: AnimatedOpacity(
            duration: AppAnimations.disabled(context)
                ? Duration.zero
                : AppAnimations.fast,
            opacity: session == null ? 0 : 1,
            child: session == null
                ? const SizedBox.shrink()
                : GestureDetector(
                    onVerticalDragEnd: (d) {
                      if ((d.primaryVelocity ?? 0) < -250)
                        AndroidRoutes.openWatchFromSession(context, session);
                    },
                    child: _bar(context, session),
                  ),
          ),
        );
      },
    );
  }

  Widget _bar(BuildContext context, Map<String, dynamic> session) {
    final palette = context.appColors;
    final loc = AppLocalizations.of(context);
    final progress = ((session['progress'] ?? 0.0) as num).toDouble().clamp(
      0.0,
      1.0,
    );
    final cover = session['cover'] as String?;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: AppSurface(
          radius: AppRadius.xl,
          shadowLevel: 2,
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              onTap: () => AndroidRoutes.openWatchFromSession(context, session),
              borderRadius: BorderRadius.circular(AppRadius.xl),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(10, 8, 6, 8),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      children: [
                        FluentPoster(
                          url: cover,
                          width: 40,
                          height: 40,
                          radius: AppRadius.sm,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                session['title'] ?? '',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: palette.typography.bodyStrong.copyWith(
                                  fontSize: 13,
                                ),
                              ),
                              Text(
                                "${loc.episode} ${session['episodeNumber'] ?? '?'} · ${formatMs(((session['positionMs'] ?? 0) as num).toInt())} / ${formatMs(((session['durationMs'] ?? 0) as num).toInt())}",
                                maxLines: 1,
                                style: palette.typography.caption.copyWith(
                                  fontSize: 11.5,
                                ),
                              ),
                            ],
                          ),
                        ),
                        AppIconButton(
                          icon: AppIcons.play,
                          filled: true,
                          size: 38,
                          iconSize: AppIconSize.sm,
                          tooltip: loc.libResume,
                          onPressed: () => AndroidRoutes.openWatchFromSession(
                            context,
                            session,
                          ),
                        ),
                        AppIconButton(
                          icon: AppIcons.cancel01,
                          size: 38,
                          iconSize: AppIconSize.sm,
                          tooltip: loc.sheetClose,
                          onPressed: () => ResumeSession.clear(),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    FluentProgressBar(value: progress, height: 2.5),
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
