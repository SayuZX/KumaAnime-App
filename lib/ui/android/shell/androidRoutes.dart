import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/anime/providers/types.dart';
import 'package:kumaanime/core/commons/enums/contentKind.dart';
import 'package:kumaanime/core/database/types.dart';
import 'package:kumaanime/core/messages/nchatModels.dart';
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
      final standing = await NChatStandingService.instance
          .fetch()
          .timeout(const Duration(seconds: 4))
          .catchError((_) => NChatStanding.allGood);
      if (standing != NChatStanding.allGood) {
        await navigator.push(
          MaterialPageRoute<void>(
            builder: (_) => AndroidStandingRestrictionPage(standing: standing),
          ),
        );
        return;
      }

      final quota = await WatchQuotaService.instance.fetchStatus();
      if (quota.fromServer && !quota.allowed) {
        final retry = await navigator.push<bool>(
          MaterialPageRoute<bool>(
            builder: (_) => const AndroidWatchQuotaPage(),
          ),
        );
        if (retry != true) return;
      }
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

  static Future<bool> checkStanding(BuildContext context) async {
    final standing = await NChatStandingService.instance
        .fetch()
        .timeout(const Duration(seconds: 4))
        .catchError((_) => NChatStanding.allGood);
    if (standing == NChatStanding.allGood) return true;
    if (!context.mounted) return false;
    await push(context, AndroidStandingRestrictionPage(standing: standing));
    return false;
  }
}
