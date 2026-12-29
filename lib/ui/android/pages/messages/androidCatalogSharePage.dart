import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/core/anime/providers/lk21Types.dart';
import 'package:kumaanime/core/database/handler/handler.dart';
import 'package:kumaanime/core/database/types.dart';
import 'package:kumaanime/core/messages/attachmentModels.dart';
import 'package:kumaanime/core/news/kaoriNews.dart';
import 'package:kumaanime/core/news/types.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/logic/filmRepository.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatTokens.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatRoutes.dart';

class AndroidCatalogSharePage extends StatefulWidget {
  const AndroidCatalogSharePage({
    super.key,
    this.discussion = false,
    this.title,
  });
  final bool discussion;
  final String? title;

  static Future<NChatShareData?> open(
    BuildContext context, {
    bool discussion = false,
    String? title,
  }) {
    return NChatRoutes.push(
      context,
      AndroidCatalogSharePage(discussion: discussion, title: title),
      fullscreenDialog: true,
    );
  }

  @override
  State<AndroidCatalogSharePage> createState() =>
      _AndroidCatalogSharePageState();
}

enum _CatalogTab { article, anime, film }

class _AndroidCatalogSharePageState extends State<AndroidCatalogSharePage> {
  final _controller = TextEditingController();
  final _db = DatabaseHandler();
  final NewsService _news = KaoriNews();

  _CatalogTab _tab = _CatalogTab.article;
  Timer? _debounce;
  String _query = '';
  bool _loading = false;
  bool _failed = false;
  List<NewsItem> _articles = const [];
  List<NewsItem> _allArticles = const [];
  List<DatabaseSearchResult> _anime = const [];
  List<Lk21Film> _films = const [];

  @override
  void initState() {
    super.initState();
    if (widget.discussion) {
      _tab = _CatalogTab.anime;
    } else {
      _loadArticles();
    }
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _controller.dispose();
    super.dispose();
  }

  void _onChanged(String value) {
    _debounce?.cancel();
    final query = value.trim();
    if (_tab == _CatalogTab.article) {
      _filterArticles(query);
      return;
    }
    if (query.isEmpty) {
      setState(() {
        _query = '';
        _loading = false;
        _failed = false;
        _anime = const [];
        _films = const [];
      });
      return;
    }
    _debounce = Timer(const Duration(milliseconds: 350), () => _search(query));
  }

  Future<void> _loadArticles() async {
    setState(() {
      _loading = true;
      _failed = false;
    });
    try {
      final items = await _news.getNewses();
      if (!mounted || _tab != _CatalogTab.article) return;
      _allArticles = items;
      _filterArticles(_controller.text.trim());
    } catch (_) {
      if (!mounted || _tab != _CatalogTab.article) return;
      setState(() {
        _loading = false;
        _failed = true;
        _articles = const [];
      });
    }
  }

  void _filterArticles(String query) {
    final normalized = query.toLowerCase();
    final items = normalized.isEmpty
        ? _allArticles
        : _allArticles
              .where((item) {
                return item.title.toLowerCase().contains(normalized) ||
                    (item.category ?? '').toLowerCase().contains(normalized) ||
                    (item.snippet ?? '').toLowerCase().contains(normalized);
              })
              .toList(growable: false);
    setState(() {
      _query = query;
      _loading = false;
      _failed = false;
      _articles = items;
    });
  }

  Future<void> _search(String query) async {
    final tab = _tab;
    if (tab == _CatalogTab.article) {
      _filterArticles(query);
      return;
    }
    setState(() {
      _query = query;
      _loading = true;
      _failed = false;
    });
    try {
      if (tab == _CatalogTab.anime) {
        final results = await _db.search(query);
        if (!mounted || _tab != tab || _controller.text.trim() != query) {
          return;
        }
        setState(() {
          _anime = results;
          _loading = false;
        });
      } else {
        final result = await FilmRepository.instance.search(query);
        if (!mounted || _tab != tab || _controller.text.trim() != query) {
          return;
        }
        setState(() {
          _films = result.items;
          _loading = false;
        });
      }
    } catch (_) {
      if (!mounted || _tab != tab || _controller.text.trim() != query) {
        return;
      }
      setState(() {
        _loading = false;
        _failed = true;
        _anime = const [];
        _films = const [];
      });
    }
  }

  void _switchTab(_CatalogTab tab) {
    if (tab == _tab) return;
    _debounce?.cancel();
    setState(() {
      _tab = tab;
      _query = _controller.text.trim();
      _articles = const [];
      _anime = const [];
      _films = const [];
      _failed = false;
      _loading = false;
    });
    if (tab == _CatalogTab.article) {
      if (_allArticles.isEmpty) {
        _loadArticles();
      } else {
        _filterArticles(_query);
      }
    } else if (_query.isNotEmpty) {
      _search(_query);
    }
  }

  String _animeTitle(DatabaseSearchResult item) =>
      item.title['english'] ??
      item.title['romaji'] ??
      item.title['native'] ??
      '';

  void _pickAnime(DatabaseSearchResult item) {
    final loc = AppLocalizations.of(context);
    final episodes = item.totalEpisodes ?? 0;
    Navigator.of(context).pop(
      NChatShareData(
        kind: NChatShareKind.anime,
        refId: '${item.id}',
        source: _db.db.name,
        title: _animeTitle(item),
        subtitle: episodes > 0
            ? '${loc.ncShareTabAnime} · $episodes ${loc.subIndoEpisodes}'
            : loc.ncShareTabAnime,
        poster: item.cover,
        series: episodes > 1,
      ),
    );
  }

  void _pickFilm(Lk21Film film) {
    final loc = AppLocalizations.of(context);
    final kindLabel = film.isSeries ? loc.ncShareSeries : loc.ncShareMovie;
    Navigator.of(context).pop(
      NChatShareData(
        kind: NChatShareKind.film,
        refId: film.filmId,
        title: film.title,
        subtitle: film.year == null ? kindLabel : '$kindLabel · ${film.year}',
        poster: film.poster,
        source: film.source,
        series: film.isSeries,
      ),
    );
  }

  void _pickArticle(NewsItem article) {
    final details = <String>[
      if (article.category?.trim().isNotEmpty == true) article.category!.trim(),
      if (article.date.trim().isNotEmpty) article.date.trim(),
      if (article.time.trim().isNotEmpty) article.time.trim(),
    ];
    Navigator.of(context).pop(
      NChatShareData(
        kind: NChatShareKind.article,
        refId: article.url,
        title: article.title,
        subtitle: details.join(' · '),
        poster: article.image ?? '',
        source: 'kaori',
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    return Scaffold(
      backgroundColor: context.appColors.background,
      appBar: FluentAppBar(
        title:
            widget.title ??
            (widget.discussion ? loc.ncDiscussion : loc.ncShareTitle),
      ),
      body: Column(
        children: [
          FluentSegmented<_CatalogTab>(
            values: [
              if (!widget.discussion) _CatalogTab.article,
              _CatalogTab.anime,
              _CatalogTab.film,
            ],
            selected: _tab,
            margin: const EdgeInsets.fromLTRB(
              AppSpacing.lg,
              0,
              AppSpacing.lg,
              AppSpacing.sm,
            ),
            pill: true,
            labelOf: (tab) => switch (tab) {
              _CatalogTab.article => loc.ncShareTabArticle,
              _CatalogTab.anime => loc.ncShareTabAnime,
              _CatalogTab.film => loc.ncShareTabFilm,
            },
            iconOf: (tab) => switch (tab) {
              _CatalogTab.article => AppIcons.news01,
              _CatalogTab.anime => AppIcons.playCircle,
              _CatalogTab.film => AppIcons.film01,
            },
            onChanged: _switchTab,
          ),
          AppSearchField(
            controller: _controller,
            hint: switch (_tab) {
              _CatalogTab.article => loc.ncShareSearchArticle,
              _CatalogTab.anime => loc.ncShareSearchAnime,
              _CatalogTab.film => loc.ncShareSearchFilm,
            },
            autofocus: true,
            margin: const EdgeInsets.fromLTRB(
              AppSpacing.lg,
              0,
              AppSpacing.lg,
              AppSpacing.sm,
            ),
            onChanged: _onChanged,
            onSubmitted: (value) {
              _debounce?.cancel();
              final query = value.trim();
              if (query.isNotEmpty) _search(query);
            },
          ),
          Expanded(child: _body(loc)),
        ],
      ),
    );
  }

  Widget _body(AppLocalizations loc) {
    if (_loading) {
      return Center(
        child: SizedBox(
          width: 22,
          height: 22,
          child: AppLoading(color: NChatTokens.accent),
        ),
      );
    }
    if (_tab != _CatalogTab.article && _query.isEmpty) {
      return _notice(loc.ncShareStart, AppIcons.search01);
    }
    if (_failed) {
      return _notice(loc.ncShareFailed, AppIcons.alert02);
    }

    final items = switch (_tab) {
      _CatalogTab.article => _articles.length,
      _CatalogTab.anime => _anime.length,
      _CatalogTab.film => _films.length,
    };
    if (items == 0) {
      return _notice(loc.ncShareEmpty, AppIcons.search01);
    }

    return ListView.separated(
      padding: EdgeInsets.fromLTRB(
        AppSpacing.lg,
        AppSpacing.xs,
        AppSpacing.lg,
        MediaQuery.paddingOf(context).bottom + AppSpacing.lg,
      ),
      itemCount: items,
      separatorBuilder: (_, __) => const SizedBox(height: AppSpacing.sm),
      itemBuilder: (context, index) {
        if (_tab == _CatalogTab.article) {
          final item = _articles[index];
          return _CatalogRow(
            poster: item.image ?? '',
            title: item.title,
            subtitle: [
              if (item.category?.trim().isNotEmpty == true)
                item.category!.trim(),
              if (item.date.trim().isNotEmpty) item.date.trim(),
            ].join(' · '),
            placeholderIcon: AppIcons.news01,
            onTap: () => _pickArticle(item),
          );
        }
        if (_tab == _CatalogTab.anime) {
          final item = _anime[index];
          final episodes = item.totalEpisodes ?? 0;
          return _CatalogRow(
            poster: item.cover,
            title: _animeTitle(item),
            subtitle: episodes > 0
                ? '$episodes ${loc.subIndoEpisodes}'
                : loc.ncShareTabAnime,
            rating: item.rating,
            onTap: () => _pickAnime(item),
          );
        }
        final film = _films[index];
        return _CatalogRow(
          poster: film.poster,
          title: film.title,
          subtitle: [
            film.isSeries ? loc.ncShareSeries : loc.ncShareMovie,
            if (film.year != null) '${film.year}',
            if (film.quality != null && film.quality!.isNotEmpty) film.quality!,
          ].join(' · '),
          rating: film.rating,
          onTap: () => _pickFilm(film),
        );
      },
    );
  }

  Widget _notice(String label, Object icon) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            AppIcon(icon, size: AppIconSize.xl, color: AppTokens.textSub),
            const SizedBox(height: AppSpacing.md),
            Text(
              label,
              textAlign: TextAlign.center,
              style: AppTypography.bodySub,
            ),
          ],
        ),
      ),
    );
  }
}

class _CatalogRow extends StatelessWidget {
  const _CatalogRow({
    required this.poster,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.rating,
    this.placeholderIcon = AppIcons.image01,
  });

  final String poster;
  final String title;
  final String subtitle;
  final double? rating;
  final Object placeholderIcon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = context.appColors;
    return Material(
      color: palette.layer,
      borderRadius: BorderRadius.circular(AppRadius.lg),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.sm),
          child: Row(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(AppRadius.md),
                child: SizedBox(
                  width: 48,
                  height: 68,
                  child: poster.isEmpty
                      ? ColoredBox(
                          color: palette.layerAlt,
                          child: AppIcon(
                            placeholderIcon,
                            size: AppIconSize.inline,
                            color: palette.textSub,
                          ),
                        )
                      : CachedNetworkImage(
                          imageUrl: poster,
                          fit: BoxFit.cover,
                          placeholder: (_, __) =>
                              ColoredBox(color: palette.layerAlt),
                          errorWidget: (_, __, ___) => ColoredBox(
                            color: palette.layerAlt,
                            child: AppIcon(
                              placeholderIcon,
                              size: AppIconSize.inline,
                              color: palette.textSub,
                            ),
                          ),
                        ),
                ),
              ),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: palette.typography.bodyStrong,
                    ),
                    const SizedBox(height: 3),
                    Row(
                      children: [
                        if (rating != null && rating! > 0) ...[
                          AppIcon(
                            AppIcons.star,
                            size: AppIconSize.xs,
                            color: palette.warning,
                          ),
                          const SizedBox(width: 3),
                          Text(
                            rating!.toStringAsFixed(1),
                            style: palette.typography.caption,
                          ),
                          const SizedBox(width: AppSpacing.sm),
                        ],
                        Flexible(
                          child: Text(
                            subtitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: palette.typography.caption,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              AppIcon(
                AppIcons.sent,
                size: AppIconSize.inline,
                color: NChatTokens.accent,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
