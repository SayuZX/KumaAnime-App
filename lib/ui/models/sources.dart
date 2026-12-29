import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/core/anime/providers/anidb.dart';
import 'package:kumaanime/core/anime/providers/anikoto.dart';
import 'package:kumaanime/core/anime/providers/animeIndo.dart';
import 'package:kumaanime/core/anime/providers/animeProvider.dart';
import 'package:kumaanime/core/anime/providers/animegg.dart';
import 'package:kumaanime/core/anime/providers/animeonsen.dart';
import 'package:kumaanime/core/anime/providers/animepahe.dart';
import 'package:kumaanime/core/anime/providers/anizone.dart';
import 'package:kumaanime/core/anime/providers/archiveCinema.dart';
import 'package:kumaanime/core/anime/providers/cyberfort.dart';
import 'package:kumaanime/core/anime/providers/englishSource.dart';
import 'package:kumaanime/core/anime/providers/multiSubIndoSource.dart';
import 'package:kumaanime/core/anime/providers/lk21.dart';
import 'package:kumaanime/core/anime/providers/otakudesu.dart';
import 'package:kumaanime/core/anime/providers/pencuriMovie.dart';
import 'package:kumaanime/core/anime/providers/providerDetails.dart';
import 'package:kumaanime/core/anime/providers/providerManager.dart';
import 'package:kumaanime/core/anime/providers/providerPlugin.dart';
import 'package:kumaanime/core/anime/providers/samehadaku.dart';
import 'package:kumaanime/core/anime/providers/types.dart';
import 'package:kumaanime/core/anime/registry/registry.dart';
import 'package:kumaanime/core/app/runtimeDatas.dart';
import 'package:material_ui/material_ui.dart';

void _bootstrapProviderRegistry() {
  final reg = ProviderRegistry.instance;
  if (reg.all.isNotEmpty) return;

  final otakudesu = OtakuDesu();
  final samehadaku = SamehadakuProvider();
  final animeIndo = AnimeIndoProvider();
  final anizone = AniZone();
  final anikoto = Anikoto();
  final animegg = Animegg();
  final animepahe = AnimePahe();
  final animeonsen = AnimeOnsen();
  final anidb = AniDB();
  final lk21 = Lk21Provider();
  final pencuri = PencuriMovieProvider();
  final cyberfort = CyberfortProvider();
  final archive = ArchiveCinemaProvider();

  reg.register(RegisteredProvider(
    id: 'anizone',
    name: 'AniZone',
    kind: ProviderKind.anime,
    language: ProviderLanguage.en,
    priority: 95,
    mirrors: const ['https://anizone.to'],
    provider: anizone,
  ));
  reg.register(RegisteredProvider(
    id: 'anikoto',
    name: 'Anikoto',
    kind: ProviderKind.anime,
    language: ProviderLanguage.en,
    priority: 90,
    mirrors: const ['https://anikototv.bz', 'https://anikototv.to'],
    provider: anikoto,
  ));
  reg.register(RegisteredProvider(
    id: 'animegg',
    name: 'Animegg',
    kind: ProviderKind.anime,
    language: ProviderLanguage.en,
    priority: 85,
    mirrors: const ['https://www.animegg.org'],
    provider: animegg,
  ));
  reg.register(RegisteredProvider(
    id: 'otakudesu',
    name: 'Otakudesu',
    kind: ProviderKind.anime,
    language: ProviderLanguage.id,
    priority: 95,
    mirrors: const [
      'https://otakudesu.show',
      'https://otakudesu.best',
      'https://otakudesu.blog',
    ],
    provider: otakudesu,
    langSource: otakudesu,
  ));
  reg.register(RegisteredProvider(
    id: 'samehadaku',
    name: 'Samehadaku',
    kind: ProviderKind.anime,
    language: ProviderLanguage.id,
    priority: 92,
    mirrors: SamehadakuProvider.mirrors,
    provider: samehadaku,
    langSource: samehadaku,
  ));
  reg.register(RegisteredProvider(
    id: 'animeindo',
    name: 'AnimeIndo',
    kind: ProviderKind.anime,
    language: ProviderLanguage.id,
    priority: 90,
    mirrors: AnimeIndoProvider.mirrors,
    provider: animeIndo,
    langSource: animeIndo,
  ));
  reg.register(RegisteredProvider(
    id: 'animepahe',
    name: 'AnimePahe',
    kind: ProviderKind.anime,
    language: ProviderLanguage.en,
    priority: 65,
    mirrors: const [
      'https://animepahe.ru',
      'https://animepahe.su',
      'https://animepahe.pw',
    ],
    provider: animepahe,
  ));
  reg.register(RegisteredProvider(
    id: 'animeonsen',
    name: 'AnimeOnsen',
    kind: ProviderKind.anime,
    language: ProviderLanguage.en,
    priority: 40,
    supportDownloads: false,
    allowFallback: false,
    provider: animeonsen,
  ));
  reg.register(RegisteredProvider(
    id: 'anidb',
    name: 'AniDB',
    kind: ProviderKind.anime,
    language: ProviderLanguage.en,
    priority: 20,
    allowFallback: false,
    provider: anidb,
  ));
  reg.register(RegisteredProvider(
    id: 'lk21',
    name: 'Lk21',
    kind: ProviderKind.movie,
    language: ProviderLanguage.id,
    priority: 95,
    mirrors: const ['https://tv13.lk21official.cc', 'https://lk21.de'],
    provider: lk21,
    langSource: lk21,
  ));
  reg.register(RegisteredProvider(
    id: 'pencurimovie',
    name: 'PencuriMovie',
    kind: ProviderKind.movie,
    language: ProviderLanguage.id,
    priority: 90,
    mirrors: const ['https://ww44.pencurimovie.baby'],
    provider: pencuri,
    langSource: pencuri,
  ));
  reg.register(RegisteredProvider(
    id: 'archive',
    name: 'Archive Cinema',
    kind: ProviderKind.movie,
    language: ProviderLanguage.multi,
    priority: 88,
    mirrors: const ['https://archive.org'],
    provider: archive,
  ));
  reg.register(RegisteredProvider(
    id: 'cyberfort',
    name: 'Cyberfort',
    kind: ProviderKind.movie,
    language: ProviderLanguage.id,
    priority: 55,
    mirrors: const ['https://cyberfortsoftware.com'],
    provider: cyberfort,
  ));
}

class SourceManager {
  SourceManager._() {
    _bootstrapProviderRegistry();
  }

  static final SourceManager instance = SourceManager._();

  ProviderRegistry get registry {
    _bootstrapProviderRegistry();
    return ProviderRegistry.instance;
  }

  List<ProviderDetails> get inbuiltSources {
    _bootstrapProviderRegistry();
    return ProviderRegistry.instance.all
        .map((e) => e.toProviderDetails())
        .toList(growable: false);
  }

  bool _useInbuiltProviders = true;

  bool get useInbuiltProviders => _useInbuiltProviders;

  set useInbuiltProviders(bool val) => _useInbuiltProviders = val;

  final List<ProviderDetails> _sources = [];
  final Map<String, AnimeProvider> _runtimeProviders = {};

  final ProviderPlugin _plugin = ProviderPlugin();

  List<ProviderDetails> get sources => _sources;

  void addSource(ProviderDetails source) {
    _sources.add(source);
  }

  void addSources(List<ProviderDetails> sources) {
    _sources.addAll(sources);
  }

  void removeSource(String identifier) {
    _sources.removeWhere((e) => e.identifier == identifier);
  }

  void registerRuntimeProvider(String identifier, AnimeProvider provider) {
    _runtimeProviders[identifier] = provider;
  }

  Future<void> loadProviders({bool clearBeforeLoading = true}) async {
    final providers = await ProviderManager().getSavedProviders();
    if (clearBeforeLoading) _sources.clear();
    _sources.addAll(providers);
  }

  Future<List<Map<String, String?>>> searchInSource(
      String source, String query) async {
    if (query.isEmpty) throw Exception("ERR_EMPTY_QUERY");
    final norm = ProviderRegistry.normalizeId(source);
    if (registry.contains(norm) && !_runtimeProviders.containsKey(source)) {
      return registry.searchProvider(norm, query);
    }
    return ProviderHealthMonitor.instance.track(
      norm,
      () async => (await _getProvider(source)).search(query),
    );
  }

  Future<List<EpisodeDetails>> getAnimeEpisodes(String source, String link,
      {bool dub = false}) async {
    final norm = ProviderRegistry.normalizeId(source);
    if (registry.contains(norm) && !_runtimeProviders.containsKey(source)) {
      return registry.getEpisodes(norm, link, dub: dub);
    }
    final info = await ProviderHealthMonitor.instance.track(
      norm,
      () async => (await _getProvider(source)).getAnimeEpisodeLink(link, dub: dub),
    );
    return info
        .map((e) => EpisodeDetails.fromMap(e).withProvenance(
              sourceId: source,
              animeId: link,
            ))
        .toList();
  }

  Future<void> getDownloadSources(String source, String episodeUrl,
      Function(List<VideoStream>, bool) updateFunction,
      {bool dub = false, String? metadata, AnimeStreamContext? context}) async {
    _validateContextSource(source, context);
    await (await _getProvider(source)).getDownloadSources(
      episodeUrl,
      (List<VideoStream> streams, bool finished) {
        updateFunction(
            _bindStreams(streams, source, episodeUrl, context), finished);
      },
      dub: dub,
      metadata: metadata,
    );
  }

  Future<void> getStreams(String source, String episodeId,
      void Function(List<VideoStream>, bool) updateFunction,
      {bool dub = false, String? metadata, AnimeStreamContext? context}) async {
    _validateContextSource(source, context);
    final norm = ProviderRegistry.normalizeId(source);
    final sw = Stopwatch()..start();
    var emittedAny = false;
    try {
      await (await _getProvider(source)).getStreams(
        episodeId,
        (List<VideoStream> streams, bool finished) {
          final bound = MetadataNormalizer.normalizeAndDeduplicateStreams(
            _bindStreams(streams, source, episodeId, context),
          );
          if (bound.isNotEmpty) emittedAny = true;
          updateFunction(bound, finished);
        },
        dub: dub,
        metadata: metadata,
      );
      sw.stop();
      if (emittedAny) {
        ProviderHealthMonitor.instance.recordSuccess(norm, sw.elapsed);
      }
    } catch (e) {
      sw.stop();
      ProviderHealthMonitor.instance.recordFailure(norm, e, latency: sw.elapsed);
      rethrow;
    }
  }

  void _validateContextSource(String source, AnimeStreamContext? context) {
    if (context == null) return;
    if (AnimeStreamContext.normalizeId(source) !=
        AnimeStreamContext.normalizeId(context.sourceId)) {
      throw StateError('Episode context does not belong to source $source.');
    }
  }

  List<VideoStream> _bindStreams(
    List<VideoStream> streams,
    String source,
    String episodeId,
    AnimeStreamContext? context,
  ) {
    if (context != null) {
      return streams
          .where((stream) => stream.canBindTo(context))
          .map((stream) => stream.withContext(context))
          .toList(growable: false);
    }
    return streams
        .map((stream) => VideoStream(
              quality: stream.quality,
              url: stream.url,
              server: stream.server,
              backup: stream.backup,
              subtitle: stream.subtitle,
              subtitleFormat: stream.subtitleFormat,
              customHeaders: stream.customHeaders,
              sourceId: stream.sourceId ?? source,
              animeId: stream.animeId,
              episodeId: stream.episodeId ?? episodeId,
              episodeNumber: stream.episodeNumber,
              serverId: stream.serverId,
            ))
        .toList(growable: false);
  }

  Future<AnimeProvider> _getProvider(String identifier) async {
    final runtimeProvider = _runtimeProviders[identifier];
    if (runtimeProvider != null) return runtimeProvider;
    // A cold resume may precede the first visit to the source's catalog tab.
    if (identifier == EnglishSource.sourceId) return EnglishSource();
    if (identifier == MultiSubIndoSource.sourceId) return MultiSubIndoSource();
    final isExplicitInbuilt = identifier.endsWith('_inbuilt') ||
        inbuiltSources.any((source) => source.identifier == identifier);
    final isInstalledPlugin =
        _sources.any((source) => source.identifier == identifier);
    final hasInbuiltImplementation =
        hasInbuiltProvider(identifier);
    final AnimeProvider? provider;
    if (isExplicitInbuilt ||
        (!isInstalledPlugin &&
            (hasInbuiltImplementation || _useInbuiltProviders))) {
      provider = getClass(identifier);
    } else {
      provider = await _plugin.getProvider(identifier);
    }
    if (provider == null) throw Exception("$identifier Provider doesnt exist!");
    return provider;
  }
}

Map<String, AnimeProvider> get sources {
  _bootstrapProviderRegistry();
  return {
    for (final entry in ProviderRegistry.instance.all) entry.id: entry.provider,
  };
}

bool hasInbuiltProvider(String identifier) {
  _bootstrapProviderRegistry();
  return ProviderRegistry.instance.contains(identifier);
}

AnimeProvider getClass(String source) {
  _bootstrapProviderRegistry();
  final match = ProviderRegistry.instance.getProvider(source);
  if (match == null) {
    throw Exception("Invalid Source!");
  }
  return match;
}

List<DropdownMenuEntry> getSourceDropdownList() {
  List<DropdownMenuEntry> widget = [];
  final sources = SourceManager.instance.sources;
  for (final source in sources) {
    widget.add(
      DropdownMenuEntry(
        value: source,
        label:
            "${source.name}${source.version == "0.0.0.0" ? "" : " [Plugin]"}",
        trailingIcon:
            source.identifier == currentUserSettings?.preferredProvider
                ? const Icon(Icons.star_border_rounded)
                : null,
        style: ButtonStyle(
          foregroundColor: WidgetStatePropertyAll(AppTokens.text),
          textStyle: WidgetStatePropertyAll(
            TextStyle(
              color: AppTokens.text,
              fontSize: 18,
            ),
          ),
        ),
      ),
    );
  }
  return widget;
}
