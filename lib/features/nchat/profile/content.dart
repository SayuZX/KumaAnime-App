import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:kumaanime/core/app/runtimeDatas.dart';
import 'package:kumaanime/core/data/watch_history.dart';
import 'package:kumaanime/features/content/browse/browse.dart';
import 'package:kumaanime/features/content/tracking/tracking.dart';
import 'package:kumaanime/core/social/socialService.dart';
import 'package:kumaanime/core/music/catalog.dart';
import 'package:kumaanime/core/music/musicController.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/ui/android/logic/filmRepository.dart';
import 'package:kumaanime/ui/android/pages/film/androidFilmDetailPage.dart';
import 'package:kumaanime/ui/android/pages/library/libraryData.dart';
import 'package:kumaanime/ui/android/pages/messages/androidCatalogSharePage.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatRoutes.dart';
import 'package:kumaanime/ui/pages/info.dart';
import 'package:kumaanime/ui/pages/music/musicDetailPages.dart';

import 'repository.dart';

String contentType(AppLocalizations loc, String type) => switch (type) {
  'anime' => loc.ncShareTabAnime,
  'nova' => loc.trackingCatalog,
  'series' => loc.ncShareSeries,
  'movie' => loc.ncShareMovie,
  'music' => loc.navMusic,
  'youtube-playlist' => loc.ncmPlaylist,
  'manga' => loc.trackingManga,
  'manhwa' => loc.trackingManhwa,
  'manhua' => loc.trackingManhua,
  'comic' => loc.trackingComic,
  'novel' => loc.trackingNovel,
  'donghua' => loc.trackingDonghua,
  _ => loc.msgFilterAll,
};

String profileContentKind(ProfileData shared) {
  final type = shared['type'] as String;
  final source = shared['source'];
  if (type == 'nova' && source is String) return source;
  if (type == 'music' && source == 'youtube-playlist')
    return 'youtube-playlist';
  return type;
}

final _playlistId = RegExp(r'^[A-Za-z0-9_-]{1,128}$');

typedef ProfileSelection = ({ProfileData shared, int progress, int total});

ProfileSelection _item({
  required String type,
  required String ref,
  required String title,
  required String source,
  String poster = '',
  String url = '',
  int progress = 0,
  int total = 0,
}) => (
  shared: {
    'type': type,
    'ref': ref,
    'title': title,
    'source': source,
    'poster': poster.startsWith('https://') && poster.length <= 2048
        ? poster
        : '',
    'url': url,
  },
  progress: progress,
  total: total,
);

Future<ProfileSelection?> chooseContent(
  BuildContext context, {
  bool forPost = false,
}) async {
  final owner = SocialService.instance.memberUid;
  if (owner == null) return null;
  final repo = ProfileRepository(owner);
  final loc = AppLocalizations.of(context);
  final type = await AppBottomSheet.choose(
    context,
    title: loc.spNewWish,
    selected: '',
    choices: {
      if (forPost) 'tracked': loc.trackingLibrary,
      'library': loc.spLibrary,
      'catalog': loc.spCatalog,
      'music': loc.navMusic,
    },
  );
  if (!context.mounted || !repo.current || type == null) return null;
  if (type == 'catalog') {
    final item = await AndroidCatalogSharePage.open(
      context,
      discussion: true,
      title: loc.spCatalog,
    );
    if (item == null || !repo.current) return null;
    WatchHistoryEntry? watched;
    if (item.isAnime && !forPost) {
      try {
        watched = await WatchHistory.instance.find(
          WatchHistory.catalogKey(item.animeId),
        );
      } on Exception catch (error) {
        if (context.mounted && repo.current) {
          AppNotification.warning(profileReadFailure(context, error));
        }
      }
    }
    if (!repo.current) return null;
    return _item(
      type: item.isAnime
          ? 'anime'
          : item.series
          ? 'series'
          : 'movie',
      ref: item.refId,
      title: item.title,
      poster: item.poster,
      source: item.source,
      progress: watched?.watched ?? 0,
      total: watched?.totalEpisodes ?? (item.isAnime || item.series ? 0 : 1),
    );
  }
  return NChatRoutes.push<ProfileSelection>(
    context,
    ProfileSession(
      repo: repo,
      child: _LibraryPicker(source: type, owner: owner),
    ),
  );
}

class _LibraryPicker extends StatefulWidget {
  const _LibraryPicker({required this.source, required this.owner});
  final String source, owner;
  bool get music => source == 'music';
  @override
  State<_LibraryPicker> createState() => _LibraryPickerState();
}

class _LibraryPickerState extends State<_LibraryPicker> {
  String _query = '';
  late Future<List<ProfileSelection>> _results = _load();

  Future<List<ProfileSelection>> _load() async {
    if (widget.source == 'tracked') {
      final tracking = ContentTracking.instance;
      if (tracking.owner != widget.owner ||
          !tracking.ready ||
          tracking.diskError) {
        throw const FormatException('library_unavailable');
      }
      return [
        for (final item in tracking.library)
          if (!tracking.hidden(item.id) &&
              (tracking.listed(item.id) || tracking.favorite(item.id)))
            _item(
              type: 'nova',
              ref: item.id,
              title: item.title,
              source: item.kind.name,
              poster: item.poster,
            ),
      ];
    }
    if (!widget.music) {
      final list = await loadWatchlist(storedUserData?.name);
      return [
        for (final item in list)
          _item(
            type: 'anime',
            ref: '${item.id}',
            source: 'anilist',
            poster: item.coverImage,
            title:
                item.title.values
                    .whereType<String>()
                    .where((t) => t.isNotEmpty)
                    .firstOrNull ??
                '${item.id}',
            progress: item.watchProgress ?? 0,
            total: item.episodes ?? 0,
          ),
      ];
    }
    final music = context.read<MusicController>();
    final result = _query.isEmpty
        ? null
        : await music.repository.searchAll(_query);
    final Iterable<MusicTrack> tracks = result?.allTracks ?? music.favorites;
    return [
      if (result != null)
        for (final playlist in result.playlists)
          if (_playlistId.hasMatch(playlist.id))
            _item(
              type: 'music',
              ref: playlist.id,
              source: 'youtube-playlist',
              title: playlist.title,
              poster: playlist.thumbnail,
              url: Uri.https('www.youtube.com', '/playlist', {
                'list': playlist.id,
              }).toString(),
            ),
      for (final track in tracks.where((track) => track.isYouTube))
        _item(
          type: 'music',
          ref: track.id,
          source: track.provider,
          title: '${track.title} · ${track.artist}',
          poster: track.art,
          url: track.source.toString(),
          total: 1,
        ),
    ];
  }

  void _search(String value) {
    _query = value.trim();
    setState(() => _results = _load());
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    return Scaffold(
      appBar: FluentAppBar(
        title: switch (widget.source) {
          'music' => loc.navMusic,
          'tracked' => loc.trackingLibrary,
          _ => loc.spLibrary,
        },
      ),
      body: SafeArea(
        child: Column(
          children: [
            if (widget.music)
              Padding(
                padding: AppSpacing.cardInsets,
                child: TextField(
                  textInputAction: TextInputAction.search,
                  onSubmitted: _search,
                  maxLength: 100,
                  decoration: InputDecoration(
                    labelText: loc.spMusicSearch,
                    prefixIcon: const AppIcon(AppIcons.search01),
                  ),
                ),
              ),
            Expanded(
              child: FutureBuilder<List<ProfileSelection>>(
                future: _results,
                builder: (context, snapshot) {
                  if (snapshot.connectionState != ConnectionState.done)
                    return const Center(child: AppLoading());
                  if (snapshot.hasError)
                    return Center(
                      child: NovaFeedback(
                        message: widget.music
                            ? loc.musicListError
                            : profileReadFailure(context, snapshot.error),
                        error: true,
                        actionLabel: loc.retry,
                        onAction: () => _search(_query),
                      ),
                    );
                  final items = snapshot.requireData;
                  if (items.isEmpty)
                    return Center(
                      child: Text(
                        widget.music && _query.isEmpty
                            ? loc.spNoMusic
                            : loc.spEmptyList,
                      ),
                    );
                  return ListView.builder(
                    itemCount: items.length,
                    itemBuilder: (context, index) {
                      final item = items[index];
                      return ContentTile(
                        shared: item.shared,
                        onTap: () => Navigator.pop(context, item),
                      );
                    },
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

Future<void> openProfileUrl(BuildContext context, String value) async {
  final loc = AppLocalizations.of(context);
  final url = Uri.tryParse(value);
  if (url == null ||
      url.scheme != 'https' ||
      url.host.isEmpty ||
      url.userInfo.isNotEmpty) {
    AppNotification.warning(loc.ncLinkInvalid);
    return;
  }
  final open = await AppDialog.confirm(
    context,
    title: url.host,
    body: value,
    confirmLabel: loc.spViewDetails,
  );
  if (!open || !context.mounted) return;
  try {
    if (!await launchUrl(url, mode: LaunchMode.externalApplication))
      AppNotification.error(loc.ncLinkInvalid);
  } on Exception {
    AppNotification.error(loc.ncLinkInvalid);
  }
}

class ContentTile extends StatelessWidget {
  const ContentTile({
    super.key,
    required this.shared,
    this.trailing,
    this.subtitle,
    this.onTap,
  });
  final ProfileData shared;
  final Widget? trailing;
  final String? subtitle;
  final VoidCallback? onTap;

  static void open(BuildContext context, ProfileData shared) {
    final id = shared['ref'] as String;
    switch (shared['type']) {
      case 'nova':
        NChatRoutes.push(context, NovaContentDetailPage(id: id));
      case 'anime':
        NChatRoutes.push(context, Info(id: int.parse(id)));
      case 'movie' || 'series':
        NChatRoutes.push(
          context,
          AndroidFilmDetailPage(
            filmId: id,
            fallbackTitle: shared['title'] as String,
            sourceHint: FilmSource.values
                .where((s) => s.name == shared['source'])
                .firstOrNull,
          ),
        );
      case 'music':
        if (shared['source'] == 'youtube-playlist' &&
            _playlistId.hasMatch(id)) {
          NChatRoutes.push(
            context,
            MusicCollectionPage(
              browseId: id,
              initialTitle: shared['title'] as String,
              initialThumbnail: shared['poster'] as String,
            ),
          );
        } else if (shared['source'] == 'youtube' &&
            RegExp(r'^[A-Za-z0-9_-]{11}$').hasMatch(id)) {
          openProfileUrl(context, Uri.https('www.youtube.com', '/watch', {'v': id}).toString());
        } else {
          AppNotification.warning(AppLocalizations.of(context).musicApiUnavailable);
        }
    }
  }

  @override
  Widget build(BuildContext context) {
    final poster = shared['poster'] as String;
    final type = shared['type'] as String;
    return ListTile(
      leading: poster.isEmpty
          ? AppIcon(type == 'music' ? AppIcons.headphones : AppIcons.film01)
          : FluentPoster(
              url: poster,
              width: AppSpacing.touchTarget,
              height: AppSpacing.touchTarget,
              radius: AppRadius.sm,
            ),
      contentPadding: const EdgeInsets.symmetric(horizontal: AppSpacing.xs),
      title: Text(
        shared['title'] as String,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
      ),
      subtitle: Text(
        subtitle ??
            contentType(
              AppLocalizations.of(context),
              profileContentKind(shared),
            ),
      ),
      trailing:
          trailing ??
          const AppIcon(AppIcons.arrowRight01, size: AppIconSize.sm),
      onTap: onTap ?? () => open(context, shared),
    );
  }
}
