import 'dart:io';

import 'package:kumaanime/core/anime/providers/animeLangSource.dart';
import 'package:kumaanime/core/anime/providers/englishSource.dart';
import 'package:kumaanime/core/anime/providers/multiSubIndoSource.dart';
import 'package:kumaanime/core/data/resumeSession.dart';
import 'package:kumaanime/core/data/watch_history.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/lang/androidLangDetailPage.dart';
import 'package:kumaanime/ui/android/shell/androidRoutes.dart';
import 'package:kumaanime/ui/models/sources.dart';
import 'package:kumaanime/ui/models/widgets/miniResumePlayer.dart';
import 'package:kumaanime/ui/pages/info.dart';
import 'package:kumaanime/ui/pages/subIndoDetail.dart';
import 'package:material_ui/material_ui.dart';

Future<void> removeHistoryItem(
  BuildContext context,
  WatchHistoryEntry item,
) async {
  final loc = AppLocalizations.of(context);
  final confirmed = await AppDialog.confirm(
    context,
    title: loc.dlDeleteTitle,
    body: item.title,
    confirmLabel: loc.dlDelete,
    danger: true,
  );
  if (confirmed) await WatchHistory.instance.remove(item);
}

void openHistoryItem(BuildContext context, WatchHistoryEntry item) {
  final session = ResumeSession.notifier.value;
  if (session != null && item.matchesSession(session)) {
    if (Platform.isAndroid) {
      AndroidRoutes.openWatchFromSession(context, session);
    } else {
      MiniResumePlayer.resume(context, session);
    }
    return;
  }
  if (item.id > 0) {
    AndroidRoutes.push(context, Info(id: item.id, history: item));
    return;
  }
  final key = item.sourceKey;
  if (key == null) return;
  final id = key.substring(key.indexOf(':') + 1);
  final AnimeLangSource? source = switch (item.sourceId) {
    EnglishSource.sourceId => EnglishSource(),
    MultiSubIndoSource.sourceId => MultiSubIndoSource(),
    final provider? =>
      SourceManager.instance.registry.getEntry(provider)?.langSource,
    _ => null,
  };
  if (source == null) return;
  AndroidRoutes.push(
    context,
    Platform.isAndroid
        ? AndroidLangDetailPage(animeId: id, source: source)
        : SubIndoDetailPage(animeId: id, source: source),
  );
}

String historyLabel(AppLocalizations loc, WatchHistoryEntry item) {
  final episode = item.displayEpisode;
  final total = item.totalEpisodes ?? 0;
  if (episode <= 0) return loc.libResume;
  if (total <= 0) return '${loc.episode} $episode';
  if (!item.canResume && episode >= total) return loc.listsNavCompleted;
  return loc.homeEpisodeOf(episode, total);
}

class HistoryPoster extends StatelessWidget {
  const HistoryPoster({super.key, required this.item, this.width});
  final WatchHistoryEntry item;
  final double? width;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: width,
    child: AppContentCard(
      title: item.title,
      artwork: LayoutBuilder(
        builder: (_, box) =>
            FluentPoster(url: item.coverImage, width: box.maxWidth, radius: 0),
      ),
      rating: (item.rating ?? 0) > 0 ? item.rating!.toStringAsFixed(1) : null,
      metadata: historyLabel(AppLocalizations.of(context), item),
      progress: item.progress,
      onTap: item.id > 0 || item.sourceKey != null
          ? () => openHistoryItem(context, item)
          : null,
      onLongPress: () => removeHistoryItem(context, item),
    ),
  );
}
