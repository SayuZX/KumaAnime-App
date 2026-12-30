import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/anime/providers/types.dart';
import 'package:kumaanime/core/commons/enums/contentKind.dart';
import 'package:kumaanime/core/database/types.dart';
import 'package:kumaanime/features/nchat/standing/models.dart';
import 'package:kumaanime/features/nchat/standing/repository.dart';
import 'package:kumaanime/core/messages/nchatStandingService.dart';
import 'package:kumaanime/core/services/watchQuotaService.dart';
import 'package:kumaanime/ui/android/pages/watch/androidStandingRestrictionPage.dart';
import 'package:kumaanime/ui/android/pages/watch/androidWatchQuotaPage.dart';
import 'package:kumaanime/ui/models/playerControllers/betterPlayer.dart';
import 'package:kumaanime/ui/models/providers/playerDataProvider.dart';
import 'package:kumaanime/ui/models/providers/playerProvider.dart';
import 'package:kumaanime/ui/pages/watch.dart';
import 'package:provider/provider.dart';

class AndroidRoutes {
  static Future<T?> push<T>(
    BuildContext context,
    Widget page, {
    bool fullscreenDialog = false,
  }) {
    return Navigator.of(context).push<T>(
      MaterialPageRoute<T>(
        fullscreenDialog: fullscreenDialog,
        builder: (_) => page,
      ),
    );
  }

  static Future<void> openWatch(
    BuildContext context, {
    required List<VideoStream> streams,
    required VideoStream initialStream,
    required List<EpisodeDetails> epLinks,
    required String showTitle,
    String? coverImageUrl,
    required int showId,
    String? contentId,
    int? totalEpisodes,
    double? rating,
    required String selectedSource,
    required int startIndex,
    List<AlternateDatabaseId> altDatabases = const [],
    bool preferDubs = false,
    double? lastWatchDuration,
    ContentKind contentKind = ContentKind.unknown,
    bool localSource = false,
  }) async {
    final navigator = Navigator.of(context, rootNavigator: false);

    if (!localSource) {
      final service = NChatStandingService.instance;
      final owner = service.memberUid;
      while (true) {
        if (!context.mounted || service.memberUid != owner) return;
        if (!await checkStanding(context) || !context.mounted || service.memberUid != owner) return;
        final quota = await WatchQuotaService.instance.fetchStatus();
        if (!context.mounted || service.memberUid != owner) return;
        if (quota.standingIssue case final issue?) {
          if (owner == null) {
            final retry = await push<bool>(context, const AndroidWatchQuotaPage(unavailable: true));
            if (retry != true || !context.mounted || !await checkStanding(context)) return;
            break;
          }
          final retry = await push<bool>(context, AndroidStandingRestrictionPage(
            repository: StandingRepository.member(owner), issue: issue,
          ));
          if (retry != true) return;
          continue;
        }
        if (quota.fromServer && quota.allowed) break;
        final retry = await push<bool>(context, AndroidWatchQuotaPage(unavailable: !quota.fromServer));
        if (retry != true || !context.mounted) return;
        // The quota page can sign a guest in. Verify the new account too.
        if (!await checkStanding(context)) return;
        break;
      }
      if (!context.mounted || !navigator.mounted) return;
    }

    final controller = BetterPlayerWrapper();
    await navigator.push(
      MaterialPageRoute<void>(
        builder: (context) => MultiProvider(
          providers: [
            ChangeNotifierProvider(
              create: (context) => PlayerDataProvider(
                initialStreams: streams,
                initialStream: initialStream,
                epLinks: epLinks,
                showTitle: showTitle,
                coverImageUrl: coverImageUrl,
                showId: showId,
                contentId: contentId,
                totalEpisodes: totalEpisodes,
                rating: rating,
                selectedSource: selectedSource,
                startIndex: startIndex,
                altDatabases: altDatabases,
                preferDubs: preferDubs,
                lastWatchDuration: lastWatchDuration,
                contentKind: contentKind,
              ),
            ),
            ChangeNotifierProvider(
              create: (context) => PlayerProvider(controller, localSource),
            ),
          ],
          child: Watch(controller: controller, localSource: localSource),
        ),
      ),
    );
  }

  static Future<void> openWatchFromSession(
    BuildContext context,
    Map<String, dynamic> session,
  ) {
    final stream = VideoStream.fromMap(
      Map<String, dynamic>.from(session['stream']),
    );
    final epLinks = (session['epLinks'] as List)
        .map((e) => EpisodeDetails.fromMap(Map<String, dynamic>.from(e)))
        .toList();
    return openWatch(
      context,
      streams: [stream],
      initialStream: stream,
      epLinks: epLinks,
      showTitle: session['title'] ?? '',
      coverImageUrl: session['cover'],
      showId: session['showId'] ?? 0,
      contentId: session['contentId']?.toString(),
      totalEpisodes: session['totalEpisodes'] as int?,
      rating: (session['rating'] as num?)?.toDouble(),
      selectedSource: session['selectedSource'] ?? '',
      startIndex: session['episodeIndex'] ?? 0,
      preferDubs: session['preferDubs'] ?? false,
      contentKind: ContentKind.values.firstWhere(
        (kind) => kind.name == session['contentKind'],
        orElse: () => ContentKind.unknown,
      ),
      lastWatchDuration: ((session['progress'] ?? 0.0) as num).toDouble() * 100,
    );
  }

  static Future<void> openLocalFile(
    BuildContext context,
    String filepath,
    String title,
  ) {
    return openWatch(
      context,
      streams: const [],
      initialStream: VideoStream(
        quality: "default",
        url: filepath,
        server: "local",
        backup: false,
      ),
      epLinks: const [],
      showTitle: title,
      showId: 0,
      selectedSource: "default",
      startIndex: 0,
      lastWatchDuration: null,
      localSource: true,
    );
  }

  static Future<bool> checkStanding(BuildContext context, {StandingRepository? repository}) async {
    final owner = repository?.owner ?? NChatStandingService.instance.memberUid;
    if (owner == null) return true;
    final source = repository ?? StandingRepository.member(owner);
    while (context.mounted && source.current()) {
      WatchStandingIssue issue;
      try {
        final state = await source.fetch();
        if (!state.restricted.contains(StandingRestriction.watch)) return context.mounted && source.current();
        issue = WatchStandingIssue.restricted;
      } on Exception {
        issue = WatchStandingIssue.unavailable;
      }
      if (!context.mounted || !source.current()) return false;
      final retry = await push<bool>(context, AndroidStandingRestrictionPage(repository: source, issue: issue));
      if (retry != true) return false;
    }
    return false;
  }
}
