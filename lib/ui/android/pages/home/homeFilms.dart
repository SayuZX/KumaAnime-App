part of 'androidHomePage.dart';

class _HomeFilms extends StatefulWidget {
  const _HomeFilms({super.key, required this.width, required this.gutter});
  final double width;
  final double gutter;

  @override
  State<_HomeFilms> createState() => _HomeFilmsState();
}

class _HomeFilmsState extends State<_HomeFilms>
    with AutomaticKeepAliveClientMixin {
  List<Lk21Film> _films = const [];
  Object? _failure;
  Future<void>? _pending;
  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() => _pending ??= _load().whenComplete(() {
    if (mounted && _films.isEmpty) {
      setState(() => _pending = null);
    } else {
      _pending = null;
    }
  });

  Future<void> _load() async {
    if (_films.isEmpty) setState(() => _failure = null);
    try {
      final repo = FilmRepository.instance;
      if (_films.isEmpty) {
        final cached = await repo.cached(FilmSection.popular);
        if (!mounted) return;
        if (cached != null) {
          setState(
            () => _films = cached.items.take(15).toList(growable: false),
          );
        }
      }
      final fresh = await repo.fetch(FilmSection.popular);
      if (!mounted || fresh.items.isEmpty) return;
      setState(() => _films = fresh.items.take(15).toList(growable: false));
    } catch (error) {
      if (mounted && _films.isEmpty) _failure = error;
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final loc = AppLocalizations.of(context);
    final gutter = widget.gutter;
    final count = _films.length;
    if (count == 0) {
      if (_pending != null) {
        return _LoadingRail(gutter: gutter, width: widget.width);
      }
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AppSectionHeading(
            title: loc.homePopularFilms,
            gutter: gutter,
            actionLabel: loc.homeViewAll,
            onAction: () =>
                AndroidRoutes.push(context, const AndroidFilmPage()),
          ),
          if (_failure != null)
            AndroidStateView.error(
              compact: true,
              onAction: load,
              body: loc.filmSourceUnavailable,
            )
          else
            AndroidStateView.empty(
              compact: true,
              body: loc.filmEmpty,
              actionLabel: loc.retry,
              onAction: load,
            ),
        ],
      );
    }
    final size = _posterWidth(context, widget.width) * catalogScale;
    final height = size * 1.5 + posterCaptionHeight(context);
    return AppRail(
      title: loc.homePopularFilms,
      gutter: gutter,
      actionLabel: loc.homeViewAll,
      onAction: () => AndroidRoutes.push(context, const AndroidFilmPage()),
      height: height,
      itemCount: count,
      itemBuilder: (context, i) {
        final film = _films[i];
        return SizedBox(
          width: size,
          child: AndroidFilmCard(
            film: film,
            onTap: () => AndroidRoutes.push(
              context,
              AndroidFilmDetailPage(
                filmId: film.filmId,
                fallbackTitle: film.title,
                sourceHint: FilmRepository.sourceOf(film),
              ),
            ),
          ),
        );
      },
    );
  }
}
