import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/kit/androidCards.dart' show pickTitle;
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/ui/models/bottomSheets/mediaListStatus.dart';
import 'package:kumaanime/ui/models/providers/infoProvider.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/ui/models/widgets/infoPageWidgets/continueBoxes.dart';
import 'package:kumaanime/ui/models/widgets/infoPageWidgets/detailHero.dart';

class CommonInfo extends StatelessWidget {
  final InfoProvider provider;
  final int splitWidth;
  const CommonInfo({
    super.key,
    required this.provider,
    required this.splitWidth,
  });

  void _showTracker(BuildContext context) {
    if (!provider.loggedIn) {
      AppNotification.warning('${AppLocalizations.of(context).loginSubmit} · AniList');
      return;
    }
    showDialog<void>(
      context: context,
      useRootNavigator: false,
      builder: (context) => Dialog(
        backgroundColor: AppTokens.sheet,
        child: Container(
          padding: const EdgeInsets.all(24),
          width: 480,
          child: MediaListStatusBottomSheet(provider: provider),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final data = provider.data;
    final loc = AppLocalizations.of(context);
    final status = switch (provider.mediaListStatus?.name) {
      'CURRENT' => loc.listsNavWatching,
      'PLANNING' => loc.listsNavPlanned,
      'COMPLETED' => loc.listsNavCompleted,
      'DROPPED' => loc.listsNavDropped,
      _ => provider.mediaListStatus?.name ?? loc.imStatus,
    };
    return DetailHero(
      title: pickTitle(data.title),
      subtitle: data.title['native'],
      poster: data.cover,
      banner: data.banner,
      rating: data.rating?.toStringAsFixed(1),
      metadata: [
        data.type,
        if (data.episodes != null) loc.isecEpisodesCount('${data.episodes}'),
        if (data.duration.isNotEmpty && data.duration != '0') loc.imDurationMinutes(data.duration),
        data.status?.replaceAll('_', ' '),
      ],
      actions: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        ContinueWatchingBodyBox(provider: provider),
        const SizedBox(height: 8),
        TextButton.icon(
          onPressed: () => _showTracker(context),
          style: TextButton.styleFrom(foregroundColor: context.appColors.text,
              minimumSize: const Size(48, 48), padding: const EdgeInsets.symmetric(horizontal: 8)),
          icon: Icon(InfoProvider.getTrackerIcon(provider.mediaListStatus), size: 20),
          label: Text('$status  ·  ${provider.trackerProgress} / ${data.episodes ?? '—'}'),
        ),
      ]),
    );
  }
}
