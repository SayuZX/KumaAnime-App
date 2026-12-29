import 'package:kumaanime/core/app/kumaSecureAssetBundle.dart';
import 'package:kumaanime/core/anime/downloader/downloadManager.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/ui/models/widgets/infoPageWidgets/detailHero.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import 'package:kumaanime/core/app/runtimeDatas.dart';
import 'package:kumaanime/core/commons/enums.dart';
import 'package:kumaanime/core/database/types.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/models/bottomSheets/mediaListStatus.dart';
import 'package:kumaanime/ui/models/bottomSheets/serverSelectionSheet.dart';
import 'package:kumaanime/ui/models/providers/infoProvider.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/ui/models/widgets/cards.dart';
import 'package:kumaanime/ui/models/widgets/skeletons/skeletons.dart';
import 'package:kumaanime/ui/pages/info.dart';

class InfoMobile extends StatefulWidget {
  const InfoMobile({super.key});

  @override
  State<InfoMobile> createState() => _InfoMobileState();
}

class _InfoMobileState extends State<InfoMobile> {
  late InfoProvider provider;

  bool infoPage = true;
  final useNativeTitle = currentUserSettings?.nativeTitle ?? false;

  // just a small helper function to get the title based on preference!
  String getTitle(Map<String, String?> titles) {
    final normalTitle = titles['english'] ?? titles['romaji'] ?? '';
    final customizedTitle =
        useNativeTitle ? titles['native'] ?? normalTitle : normalTitle;
    return customizedTitle;
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.appColors;
    provider = context.watch<InfoProvider>();
    final loc = AppLocalizations.of(context);
    return Scaffold(
      backgroundColor: palette.background,
      body: provider.infoLoadError
          ? Center(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.center,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Image(
                    image: KumaAssetImage('lib/assets/images/broken_heart.png', scale: 7.5),
                    height: 48,
                  ),
                  Padding(
                    padding: const EdgeInsets.only(
                        top: 15, left: 30, right: 30, bottom: 15),
                    child: Text(
                      loc.imError,
                      style: palette.typography.title,
                      textAlign: TextAlign.center,
                    ),
                  ),
                  ElevatedButton(
                      onPressed: () {
                        Navigator.pop(context);
                      },
                      style: ElevatedButton.styleFrom(
                        backgroundColor: palette.accent,
                      ),
                      child: Text(
                        loc.imGoBack,
                        style: TextStyle(
                            color: palette.background,
                            fontWeight: FontWeight.bold),
                      )),
                ],
              ),
            )
          : provider.dataLoaded
              ? _detail(context, loc)
              : const InfoPageMobileSkeleton(),
    );
  }

  Widget _detail(BuildContext context, AppLocalizations loc) {
    final data = provider.data;
    final title = getTitle(data.title);
    return DetailView(
      title: title,
      onSaveBanner: _bannerSheet,
      hero: DetailHero(
        title: title,
        subtitle: data.title['native'],
        poster: data.cover,
        banner: data.banner,
        onLongPress: _bannerSheet,
        rating: data.rating?.toStringAsFixed(1),
        metadata: [
          data.type,
          if (data.status != null) _capitalize(data.status!.replaceAll('_', ' ')),
          if (data.duration.isNotEmpty && data.duration != '0') loc.imDurationMinutes(data.duration),
          if (data.episodes != null) loc.isecEpisodesCount('${data.episodes}'),
        ],
        actions: _actionRow(context),
      ),
      slivers: [
        if (data.genres.isNotEmpty)
          SliverToBoxAdapter(child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0), child: _genreChipsRow(),
          )),
        if (infoPage && (data.synopsis?.isNotEmpty ?? false))
          SliverToBoxAdapter(child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
            child: DetailSynopsis(text: data.synopsis!, title: loc.imSynopsis),
          )),
        SliverToBoxAdapter(child: infoPage ? _infoItems(context) : _watchItems(context)),
      ],
    );
  }

  String _capitalize(String s) =>
      s.isEmpty ? s : "${s[0].toUpperCase()}${s.substring(1).toLowerCase()}";

  Widget _genreChipsRow() {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: provider.data.genres
          .map((g) => Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                decoration: BoxDecoration(
                    color: AppTokens.layer,
                    borderRadius: BorderRadius.circular(20)),
                child: Text(g,
                    style:
                        TextStyle(color: AppTokens.text, fontSize: 12)),
              ))
          .toList(),
    );
  }

  Widget _actionRow(BuildContext context) {
    final palette = context.appColors;
    final loc = AppLocalizations.of(context);
    return Row(
      children: [
        Expanded(
          child: ElevatedButton.icon(
            onPressed: () => setState(() => infoPage = !infoPage),
            style: ElevatedButton.styleFrom(
              backgroundColor: palette.accent,
              foregroundColor: palette.onAccent,
              padding: const EdgeInsets.symmetric(vertical: 15),
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12)),
            ),
            icon: Icon(infoPage ? Icons.play_arrow_rounded : Icons.info_rounded,
                size: 24),
            label: Text(
              infoPage ? loc.imWatchNow : loc.imInfo,
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
            ),
          ),
        ),
        if (provider.loggedIn) ...[
          const SizedBox(width: 10),
          _outlineCircle(
            loc.mlsUpdateProgress, InfoProvider.getTrackerIcon(provider.mediaListStatus),
            () => showModalBottomSheet(
              context: context,
              backgroundColor: palette.background,
              showDragHandle: true,
              isScrollControlled: true,
              builder: (context) =>
                  MediaListStatusBottomSheet(provider: provider),
            ),
          ),
        ],
        if (provider.started) ...[
          const SizedBox(width: 10),
          _outlineCircle(
              loc.adRemoveTitle, Icons.delete_outline_rounded, () => _confirmRemove(context)),
        ],
      ],
    );
  }

  Widget _outlineCircle(String tooltip, IconData icon, VoidCallback onTap) {
    return Container(
      width: 52,
      height: 52,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(color: AppTokens.accent),
      ),
      child: IconButton(
        onPressed: onTap,
        tooltip: tooltip,
        icon: Icon(icon, color: AppTokens.accent, size: 26),
      ),
    );
  }

  void _confirmRemove(BuildContext context) {
    final loc = AppLocalizations.of(context);
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        actions: [
          TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: Text(loc.imNo)),
          TextButton(
            onPressed: () async {
              await provider.removeHistory();
              if (context.mounted) Navigator.pop(context);
            },
            style: TextButton.styleFrom(
                backgroundColor: AppTokens.accent,
                foregroundColor: AppTokens.onAccent),
            child: Text(loc.imYes),
          ),
        ],
        content: Padding(
          padding: const EdgeInsets.all(10),
          child: Text.rich(
            TextSpan(
                text: loc.imRemovePrefix,
                style: TextStyle(fontSize: 15),
                children: [
                  TextSpan(
                      text: getTitle(provider.data.title),
                      style:
                          TextStyle(fontSize: 15, fontWeight: FontWeight.bold)),
                  TextSpan(
                      text: loc.imRemoveSuffix, style: TextStyle(fontSize: 15)),
                ]),
          ),
        ),
      ),
    );
  }

  Column _watchItems(BuildContext context) {
    final loc = AppLocalizations.of(context);
    return Column(
      children: [
        Container(
          margin: EdgeInsets.only(
              top: 25,
              left: 20 + MediaQuery.of(context).padding.left,
              right: 20 + MediaQuery.of(context).padding.right),
          padding: EdgeInsets.only(top: 15, bottom: 20),
          decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(20),
              color: AppTokens.layer),
          child: Column(
            children: [
              Container(
                height: 45,
                margin: EdgeInsets.only(bottom: 10),
                padding: EdgeInsets.only(left: 20, right: 20),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      loc.imEpisodes,
                      style: TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.bold,
                        color: AppTokens.text,
                      ),
                    ),
                    if (provider.foundName != null &&
                        provider.epLinks.isNotEmpty)
                      _dubToggle(),
                  ],
                ),
              ),
              provider.epSearcherror
                  ? Container(
                      width: 350,
                      height: 120,
                      child: Center(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Image(
                              image: KumaAssetImage('lib/assets/images/broken_heart.png', scale: 7.5),
                              height: 48,
                            ),
                            Text(
                              loc.imNoResults,
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 16,
                              ),
                            ),
                          ],
                        ),
                      ),
                    )
                  : (provider.foundName == null || provider.epLinks.isEmpty)
                      ? const Padding(
                          padding: EdgeInsets.symmetric(vertical: 10),
                          child: EpisodeChipsSkeleton(),
                        )
                      : _episodeChipGrid(context),
            ],
          ),
        ),
      ],
    );
  }

  Widget _dubToggle() {
    final loc = AppLocalizations.of(context);
    return InkWell(
      onTap: () => provider.preferDubs = !provider.preferDubs,
      child: Container(
        margin: EdgeInsets.all(2),
        width: 40,
        height: 25,
        alignment: Alignment.center,
        padding: EdgeInsets.symmetric(horizontal: 5, vertical: 2),
        decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(6),
            color: AppTokens.text),
        child: Text(provider.preferDubs ? loc.imDub : loc.imSub,
            style: TextStyle(
                color: AppTokens.background, fontWeight: FontWeight.bold)),
      ),
    );
  }

  Widget _episodeChipGrid(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14),
      child: Wrap(
        spacing: 10,
        runSpacing: 10,
        children: List.generate(provider.epLinks.length, (index) {
          final number = index + 1;
          final isWatched = number <= provider.watched;
          final isLast = number == provider.watched;
          return EpisodeButton(
            number: number,
            watched: isWatched,
            selected: isLast,
            onPressed: () {
              showModalBottomSheet(
                showDragHandle: true,
                context: context,
                isScrollControlled: true,
                backgroundColor: context.appColors.sheet,
                builder: (context) {
                  return ServerSelectionBottomSheet(
                    provider: provider,
                    episodeIndex: index,
                    type: ServerSheetType.watch,
                  );
                },
              );
            },
          );
        }),
      ),
    );
  }

  Container _infoItems(BuildContext context) {
    final loc = AppLocalizations.of(context);
    return Container(
      child: Column(
        children: [
          Container(
            margin: const EdgeInsets.only(top: 24),
            child: Column(
              children: [
                _buildInfoItems(
                  _infoLeft(loc.imType),
                  _infoRight(provider.data.type.toLowerCase()),
                ),
                _buildInfoItems(
                  _infoLeft(loc.imStatus),
                  _infoRight('${provider.data.status ?? '??'}'
                      .toLowerCase()
                      .replaceAll("_", ' ')),
                ),
                _buildInfoItems(
                  _infoLeft(loc.imRating),
                  _infoRight('${provider.data.rating ?? '??'}/10'),
                ),
                _buildInfoItems(
                  _infoLeft(loc.imEpisodes),
                  _infoRight('${provider.data.episodes ?? '??'}'),
                ),
                _buildInfoItems(
                  _infoLeft(loc.imDuration),
                  _infoRight('${provider.data.duration}'),
                ),
                _buildInfoItems(_infoLeft(loc.imStartDate),
                    _infoRight("${provider.data.aired['start']}")),
                _buildInfoItems(
                  _infoLeft(loc.imStudios),
                  _infoRight(provider.data.studios.isEmpty
                      ? '??'
                      : provider.data.studios[0] ?? '??'),
                ),
              ],
            ),
          ),
          if (provider.data.tags != null)
            Container(
              margin: EdgeInsets.only(top: 30),
              padding: EdgeInsets.only(left: 15, right: 15),
              child: Column(
                children: [
                  _categoryTitle(loc.imTags),
                  SizedBox(
                    height: 45,
                    child: ListView.builder(
                      scrollDirection: Axis.horizontal,
                      itemCount: provider.data.tags!.length,
                      itemBuilder: (context, index) {
                        return Container(
                          alignment: Alignment.center,
                          margin: EdgeInsets.all(5),
                          padding: EdgeInsets.only(left: 15, right: 15),
                          decoration: BoxDecoration(
                              color: AppTokens.layer,
                              borderRadius: BorderRadius.circular(5)),
                          child: Text(
                            provider.data.tags![index],
                            style: TextStyle(
                              color: AppTokens.text,
                              fontSize: 15,
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
          Container(
            margin: EdgeInsets.only(top: 30),
            child: Column(
              children: [
                _categoryTitle(loc.imCharacters),
                SizedBox(
                  height: 260,
                  child: ListView.builder(
                    itemCount: provider.data.characters.length,
                    scrollDirection: Axis.horizontal,
                    itemBuilder: (context, index) {
                      final character = provider.data.characters[index];
                      return Container(
                        width: 130,
                        child: Cards.characterCard(
                          character['name'],
                          character['role'],
                          character['image'],
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
          Container(
            margin: EdgeInsets.only(top: 20),
            child: Column(
              children: [
                _categoryTitle(loc.imRelated),
                _buildRecAndRel(provider.data.related, false, context),
              ],
            ),
          ),
          Container(
            margin: EdgeInsets.only(top: 20),
            child: Column(
              children: [
                _categoryTitle(loc.imRecommended),
                _buildRecAndRel(provider.data.recommended, true, context),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Container _buildInfoItems(Widget itemLeft, Widget itemRight) {
    return Container(
      padding: EdgeInsets.only(left: 15, right: 15),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(child: itemLeft),
          const SizedBox(width: 12),
          Expanded(child: itemRight),
        ],
      ),
    );
  }

  SizedBox _buildRecAndRel(List<DatabaseRelatedRecommendation> data,
      bool recommended, BuildContext context) {
    final loc = AppLocalizations.of(context);
    if (data.isEmpty)
      return SizedBox(
        height: 240,
        child: Center(
          child: Text(
            loc.imNothingHere,
            style: const TextStyle(
              fontSize: 18,
              color: const Color.fromARGB(255, 255, 255, 255),
            ),
          ),
        ),
      );
    return SizedBox(
      height: 260,
      child: ListView.builder(
        scrollDirection: Axis.horizontal,
        itemCount: data.length,
        itemBuilder: (context, index) {
          final item = data[index];
          return GestureDetector(
            onTap: () {
              if (item.type.toLowerCase() != "anime") {
                return AppNotification.warning(loc.imMangaNotSupported);
              }

              //only navigate if the list is being built by characterCard method.
              //since the animeCard has inbuilt navigation
              if (!recommended)
                Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (context) => Info(
                      id: item.id,
                    ),
                  ),
                );
            },
            child: Container(
                width: 130,
                child: recommended
                    ? Cards.animeCard(item.id, getTitle(item.title), item.cover,
                        rating: item.rating)
                    : Cards.characterCard(
                        getTitle(item.title),
                        recommended ? item.type : item.relationType!,
                        item.cover,
                      )),
          );
        },
      ),
    );
  }

  Padding _categoryTitle(String title) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Text(
        title,
        style: TextStyle(
          color: AppTokens.text,
          fontWeight: FontWeight.bold,
          fontSize: 20,
        ),
        textAlign: TextAlign.center,
      ),
    );
  }

  Padding _infoLeft(String text) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 5),
      child: Text(
        text,
        style: TextStyle(
            color: const Color.fromARGB(255, 141, 141, 141),
            fontSize: 17,
            fontWeight: FontWeight.bold),
      ),
    );
  }

  Padding _infoRight(String text) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 5),
      child: Text(
        text,
        style: TextStyle(
          color: AppTokens.text,
          fontSize: 17,
          fontWeight: FontWeight.bold,
        ),
        textAlign: TextAlign.end,
      ),
    );
  }

  void _bannerSheet() {
    final loc = AppLocalizations.of(context);
    final data = provider.data;
    final img = (data.banner?.isNotEmpty ?? false) ? data.banner! : data.cover;
    final title = getTitle(data.title);
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      backgroundColor: AppTokens.sheet,
      builder: (context) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(children: [
            Text(loc.imBannerTitle(title), style: AppTypography.subtitle),
            const SizedBox(height: 12),
            Image.network(img, height: 250),
            const SizedBox(height: 16),
            ElevatedButton(
              onPressed: () async {
                try {
                  await DownloadManager().addDownloadTask(img, '${title}_Banner');
                  AppNotification.success(loc.imBannerSaved);
                  if (context.mounted) Navigator.of(context).pop();
                } catch (_) {
                  AppNotification.error(loc.imBannerSaveError);
                }
              },
              child: Text(loc.imSave),
            ),
          ]),
        ),
      ),
    );
  }
}
