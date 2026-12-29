import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/commons/enums.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/ui/models/bottomSheets/serverSelectionSheet.dart';
import 'package:kumaanime/ui/models/providers/infoProvider.dart';

Future<void> showEpisodeServers(
  BuildContext context,
  InfoProvider provider,
  int index,
  ServerSheetType type,
) async {
  provider.selectedEpisodeToLoadStreams = index;
  await showDialog<bool>(
    context: context,
    useRootNavigator: false,
    builder: (context) => Dialog(
      backgroundColor: AppTokens.sheet,
      child: Container(
        width: 500,
        padding: const EdgeInsets.all(24),
        child: ServerSelectionBottomSheet(
          provider: provider,
          episodeIndex: index,
          type: type,
        ),
      ),
    ),
  );
}

class ContinueWatchingSideBox extends StatelessWidget {
  final InfoProvider provider;
  const ContinueWatchingSideBox({super.key, required this.provider});

  @override
  Widget build(BuildContext context) {
    final palette = context.appColors;
    if (provider.foundName == null || provider.epLinks.isEmpty)
      return const SizedBox.shrink();
    final loc = AppLocalizations.of(context);
    final index = provider.nextEpisode;
    final episode = provider.epLinks[index];
    final progress = provider.episodeFraction(index + 1);
    return AppCard(
      margin: const EdgeInsets.only(top: 16),
      onTap: () =>
          showEpisodeServers(context, provider, index, ServerSheetType.watch),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: 136,
            child: Stack(
              fit: StackFit.expand,
              children: [
                FluentPoster(
                  url:
                      episode.thumbnail ??
                      provider.data.banner ??
                      provider.data.cover,
                  radius: 0,
                ),
                const Center(
                  child: CircleAvatar(
                    radius: 24,
                    backgroundColor: Colors.black54,
                    child: Icon(
                      Icons.play_arrow_rounded,
                      color: Colors.white,
                      size: 28,
                    ),
                  ),
                ),
              ],
            ),
          ),
          if (progress > 0) FluentProgressBar(value: progress),
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  loc.cbEpisodeNumber(index + 1),
                  style: palette.typography.bodyStrong,
                ),
                const SizedBox(height: 4),
                Text(
                  '${loc.cbYourProgress}: ${(progress * 100).round()}%',
                  style: palette.typography.caption,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class ContinueWatchingBodyBox extends StatelessWidget {
  final InfoProvider provider;
  const ContinueWatchingBodyBox({super.key, required this.provider});

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final available = provider.foundName != null && provider.epLinks.isNotEmpty;
    final index = available ? provider.nextEpisode : 0;
    return AppButton.primary(
      icon: Icons.play_arrow_rounded,
      expand: true,
      loading: !available && !provider.epSearcherror,
      label: provider.epSearcherror
          ? loc.wsNoEpisodesFound
          : index == 0
          ? loc.imWatchNow
          : loc.cbContinueEpisode(index + 1),
      onPressed: available
          ? () => showEpisodeServers(
              context,
              provider,
              index,
              ServerSheetType.watch,
            )
          : null,
    );
  }
}
