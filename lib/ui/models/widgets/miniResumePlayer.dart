import 'dart:io';

import 'package:kumaanime/core/anime/providers/types.dart';
import 'package:kumaanime/core/app/runtimeDatas.dart';
import 'package:kumaanime/core/data/resumeSession.dart';
import 'package:kumaanime/core/commons/enums/contentKind.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/models/playerControllers/betterPlayer.dart';
import 'package:kumaanime/ui/models/playerControllers/fvp.dart';
import 'package:kumaanime/ui/models/providers/playerDataProvider.dart';
import 'package:kumaanime/ui/models/providers/playerProvider.dart';
import 'package:kumaanime/ui/models/widgets/player/squigglySlider.dart';
import 'package:kumaanime/ui/pages/watch.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

class MiniResumePlayer extends StatelessWidget {
  final double bottomOffset;

  const MiniResumePlayer({super.key, required this.bottomOffset});

  static void resume(BuildContext context, Map<String, dynamic> session) =>
      _resume(context, session);

  static void _resume(BuildContext context, Map<String, dynamic> session) {
    final stream = VideoStream.fromMap(
      Map<String, dynamic>.from(session['stream']),
    );
    final epLinks = (session['epLinks'] as List)
        .map((e) => EpisodeDetails.fromMap(Map<String, dynamic>.from(e)))
        .toList();
    final controller = Platform.isAndroid
        ? BetterPlayerWrapper()
        : FvpWrapper();

    Navigator.of(context).push(
      PageRouteBuilder(
        transitionDuration: AppAnimations.page,
        reverseTransitionDuration: AppAnimations.pageReverse,
        pageBuilder: (context, animation, secondaryAnimation) => MultiProvider(
          providers: [
            ChangeNotifierProvider(
              create: (context) => PlayerDataProvider(
                initialStreams: [stream],
                initialStream: stream,
                epLinks: epLinks,
                showTitle: session['title'] ?? '',
                coverImageUrl: session['cover'],
                showId: session['showId'] ?? 0,
                contentId: session['contentId']?.toString(),
                totalEpisodes: session['totalEpisodes'] as int?,
                rating: (session['rating'] as num?)?.toDouble(),
                contentKind: ContentKind.values.firstWhere(
                  (kind) => kind.name == session['contentKind'],
                  orElse: () => ContentKind.unknown,
                ),
                selectedSource: session['selectedSource'] ?? '',
                startIndex: session['episodeIndex'] ?? 0,
                altDatabases: const [],
                preferDubs: session['preferDubs'] ?? false,
                lastWatchDuration:
                    ((session['progress'] ?? 0.0) as num).toDouble() * 100,
              ),
            ),
            ChangeNotifierProvider(
              create: (context) => PlayerProvider(
                controller,
                !(stream.url.startsWith('http://') ||
                    stream.url.startsWith('https://')),
              ),
            ),
          ],
          child: Watch(controller: controller),
        ),
        transitionsBuilder: (context, animation, secondaryAnimation, child) {
          final curved = CurvedAnimation(
            parent: animation,
            curve: Curves.easeOutCubic,
            reverseCurve: Curves.easeInCubic,
          );
          return SlideTransition(
            position: Tween(
              begin: const Offset(0, 1),
              end: Offset.zero,
            ).animate(curved),
            child: FadeTransition(
              opacity: curved,
              child: ScaleTransition(
                scale: Tween<double>(begin: 0.96, end: 1.0).animate(curved),
                child: child,
              ),
            ),
          );
        },
      ),
    );
  }

  static String _formatMs(int ms) {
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
          curve: Curves.easeOutCubic,
          left: 16,
          right: 16,
          bottom: session == null ? -(90 + bottomOffset) : bottomOffset,
          child: AnimatedOpacity(
            duration: AppAnimations.disabled(context)
                ? Duration.zero
                : AppAnimations.fast,
            opacity: session == null ? 0 : 1,
            child: session == null
                ? const SizedBox.shrink()
                : GestureDetector(
                    onVerticalDragEnd: (details) {
                      if ((details.primaryVelocity ?? 0) < -250)
                        _resume(context, session);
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
        child: AppCard(
          shadowLevel: 2,
          radius: AppRadius.xl,
          padding: const EdgeInsets.all(AppSpacing.md),
          onTap: () => _resume(context, session),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  FluentPoster(
                    url: cover,
                    width: 44,
                    height: 44,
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
                          style: palette.typography.bodyStrong,
                        ),
                        Text(
                          "${loc.episode} ${session['episodeNumber'] ?? '?'}",
                          maxLines: 1,
                          style: palette.typography.caption,
                        ),
                      ],
                    ),
                  ),
                  AppIconButton(
                    onPressed: () => _resume(context, session),
                    tooltip: loc.libResume,
                    filled: true,
                    icon: AppIcons.play,
                  ),
                  AppIconButton(
                    onPressed: () => ResumeSession.clear(),
                    tooltip: MaterialLocalizations.of(context)
                        .closeButtonTooltip,
                    icon: AppIcons.cancel01,
                  ),
                ],
              ),
              Padding(
                padding: const EdgeInsets.only(top: 2, left: 2, right: 2),
                child: Row(
                  children: [
                    Text(
                      _formatMs(((session['positionMs'] ?? 0) as num).toInt()),
                      style: palette.typography.caption,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: SeekbarProgressBar(
                        style: seekbarStyleFromString(
                          currentUserSettings?.seekbarStyle,
                        ),
                        value: progress,
                        activeColor: palette.accent,
                        height: 18,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      _formatMs(((session['durationMs'] ?? 0) as num).toInt()),
                      style: palette.typography.caption,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
