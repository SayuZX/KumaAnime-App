import 'dart:async';

import 'package:collection/collection.dart' show DeepCollectionEquality;
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/requests/requests.dart'
    show AndroidRequestFormPage, RequestCategory;
import 'package:kumaanime/features/seasonal/seasonal.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/models/widgets/cards/catalogSpotlight.dart';
import 'package:material_ui/material_ui.dart';

import '../content.dart';
import '../downloads/downloads.dart';
import '../tracking/tracking.dart';
import 'cards.dart';
import 'catalog.dart';
import 'categories.dart';
import 'discovery_labels.dart';
import 'discovery_sections.dart';
import 'filters.dart';
import 'presentation.dart';
import 'search.dart';
import 'shelves.dart';

class _ExploreSpotlight extends StatefulWidget {
  const _ExploreSpotlight({
    super.key,
    required this.items,
    required this.label,
    required this.repository,
  });

  final List<ContentItem> items;
  final String label;
  final ContentRepository? repository;

  @override
  State<_ExploreSpotlight> createState() => _ExploreSpotlightState();
}

class _ExploreSpotlightState extends State<_ExploreSpotlight> {
  final _controller = PageController(keepPage: false);
  int _page = 0;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: AppSpacing.md),
      child: CatalogCarousel(
        decoration: const SeasonalBannerDecoration(),
        gutter: 0,
        controller: _controller,
        count: widget.items.length,
        page: _page.clamp(0, widget.items.length - 1),
        onPageChanged: (page) => setState(() => _page = page),
        interval: const Duration(seconds: 7),
        builder: (context, index) {
          final item = widget.items[index];
          final tag = ('featured', item.id, index);
          final poster = item.banner.isEmpty;
          final art = FluentPoster(
            url: poster ? item.poster : item.banner,
            radius: 0,
            alignment: poster ? const Alignment(0, -.48) : Alignment.center,
          );
          return CatalogSpotlight(
            artwork: AppAnimations.disabled(context)
                ? art
                : Hero(tag: tag, child: art),
            posterOnly: poster,
            eyebrow: widget.label,
            title: item.title,
            rating: item.rating > 0 ? l.score(item.rating) : null,
            details: [
              l.label(item),
              if (item.status.isNotEmpty) l.publication(item.status),
            ],
            action: l.adInfoTable,
            onOpen: () => showContent(
              context,
              item,
              tag,
              repository: widget.repository,
            ),
          );
        },
      ),
    );
  }
}

class NovaContentPage extends StatefulWidget {
  const NovaContentPage({
    super.key,
    this.kind = 'all',
    this.query = '',
    this.sort = 'popular',
    this.filters = const {},
    this.autofocus = false,
    this.repository,
  }) : scope = DiscoveryScope.catalog;

  const NovaContentPage.drama({super.key, this.query = '', this.repository})
    : kind = 'series',
      scope = DiscoveryScope.drama,
      sort = 'popular',
      autofocus = false,
      filters = const {'collection': 'asian-drama'};

  const NovaContentPage.comics({
    super.key,
    this.query = '',
    this.repository,
    this.kind = 'manga',
  }) : assert(
         kind == 'manga' ||
             kind == 'comic' ||
             kind == 'manhwa' ||
             kind == 'manhua',
       ),
       scope = DiscoveryScope.comics,
       sort = 'popular',
       autofocus = false,
       filters = const {};

  final DiscoveryScope scope;
  final String kind, query, sort;
  final ContentData filters;
  final bool autofocus;
  final ContentRepository? repository;
  @override
  State<NovaContentPage> createState() => _DiscoveryState();
}

class _DiscoveryState extends State<NovaContentPage> {
  final _tracking = ContentTracking.instance;
  late final SearchHistory _history;
  bool get _drama => widget.scope == DiscoveryScope.drama;
  bool get _scoped => widget.scope != DiscoveryScope.catalog;
  String get _section {
    if (_drama)
      return _search.filters['country'] ?? _search.filters['collection'];
    if (_search.kind == 'comic' && _search.filters['country'] == 'ID') return 'ID';
    return _search.kind;
  }

  ContentData get _extraFilters {
    if (!_scoped || _search.filters.isEmpty) return _search.filters;
    return {..._search.filters}
      ..remove('collection')
      ..remove('country');
  }

  ContentData _sectionFilters(String section) {
    if (!_drama) return section == 'ID' ? {'country': 'ID'} : {};
    return section.length == 2
        ? {'country': section, 'collection': 'asian-drama'}
        : {'collection': section};
  }

  void _selectSection(String section) {
    if (section == _section) return;
    _search.filters = {..._extraFilters, ..._sectionFilters(section)};
    if (!_drama) _search.kind = section == 'ID' ? 'comic' : section;
    if (!_sorts.contains(_search.sort)) _search.sort = 'popular';
    _restart();
  }

  void _selectSort(String sort) {
    if (_search.sort == sort) return;
    _search.sort = sort;
    _restart();
  }

  late CatalogSearch _search = _newSearch();
  CatalogSearch _newSearch() => CatalogSearch(
    widget.repository ?? ContentRepository.instance,
    kind: widget.kind,
    sort: widget.sort,
    filters: widget.filters,
  );
  late final _input = TextEditingController(text: widget.query);
  final _focus = FocusNode();
  final _scroll = ScrollController();
  DateTime _day = DateTime.now();
  bool _suggest = false;
  @override
  void initState() {
    super.initState();
    _history = SearchHistory(
      _tracking,
      onFailure: () {
        if (mounted)
          AppNotification.error(AppLocalizations.of(context).cbStorageError);
      },
    );
    _search.reset(widget.query);
    _focus.addListener(_focused);
    _scroll.addListener(_paginate);
  }

  @override
  void didUpdateWidget(NovaContentPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.repository == widget.repository &&
        oldWidget.scope == widget.scope &&
        oldWidget.query == widget.query &&
        oldWidget.kind == widget.kind &&
        oldWidget.sort == widget.sort &&
        const DeepCollectionEquality().equals(
          oldWidget.filters,
          widget.filters,
        )) {
      return;
    }
    _search.dispose();
    _search = _newSearch();
    _input.text = widget.query;
    _restart();
  }

  @override
  void dispose() {
    _history.dispose();
    _focus.dispose();
    _input.dispose();
    _scroll.dispose();
    _search.dispose();
    super.dispose();
  }

  void _focused() {
    setState(() => _suggest = _focus.hasFocus);
    if (_suggest && _input.text.isEmpty && !_scoped)
      unawaited(_search.keywords());
  }

  void _paginate() {
    if (_scroll.position.extentAfter < 460 &&
        _search.error == null &&
        _search.items.isNotEmpty)
      unawaited(_search.load());
  }

  void _change(String value, {bool submit = false}) {
    if (submit) {
      _focus.unfocus();
      _input.text = value;
      if (value.trim().isNotEmpty) unawaited(_history.save(value));
    } else if (value.isEmpty && !_scoped) {
      unawaited(_search.keywords());
    }
    if (_scroll.hasClients) _scroll.jumpTo(0);
    _day = DateTime.now();
    _search.reset(value, debounce: !submit && value.isNotEmpty);
  }

  void _restart() {
    _focus.unfocus();
    if (_scroll.hasClients) _scroll.jumpTo(0);
    _day = DateTime.now();
    _search.reset(_input.text);
  }

  void _category(String key) {
    if (_search.kind == key) return;
    _search.kind = key;
    if (!_sorts.contains(_search.sort)) _search.sort = 'popular';
    _restart();
    if (_search.field.isNotEmpty && _input.text.isEmpty) _focus.requestFocus();
  }

  List<String> get _sorts => [
    'popular',
    if (!_scoped || !const {'comic', 'indonesian'}.contains(_search.kind)) 'trending',
    if (!_scoped || (!_drama && !const {'comic', 'indonesian'}.contains(_search.kind))) 'weekly',
    if (_search.reading || _search.kind == 'all') 'chapters',
    'latest',
    'updated',
    'added',
    'top',
    if (_tracking.personalized) 'recommended',
    if (!_search.reading) ...['upcoming', if (!_drama) 'playing'],
    if (_search.kind != 'movie') ...['ongoing', 'completed'],
    if (['all', 'anime', 'donghua', 'series'].contains(_search.kind)) ...[
      if (!_drama) 'seasonal',
      'schedule',
    ],
    'name',
  ];
  Future<void> _sort() async {
    final l = AppLocalizations.of(context);
    final order = await AppBottomSheet.choose<String>(
      context,
      title: l.ncmSort,
      selected: _search.sort,
      choices: {
        for (final key in _sorts)
          key: l.ordering(key, reading: _search.reading),
      },
    );
    if (mounted && order != null) _selectSort(order);
  }

  Future<void> _filter() async {
    _focus.unfocus();
    final result = await AppBottomSheet.show<ContentData>(
      context,
      title: AppLocalizations.of(context).cbFilters,
      scrollable: false,
      child: NovaContentFilter(
        filters: _extraFilters,
        items: _search.items,
        scoped: _scoped,
        reading: _scoped && _search.reading,
      ),
    );
    if (!mounted || result == null) return;
    _search.filters = _scoped
        ? {...result, ..._sectionFilters(_section)}
        : result;
    if (result.containsKey(_search.field)) _search.kind = 'all';
    _restart();
  }

  void _clear() {
    _input.clear();
    _search.filters = _scoped ? widget.filters : const {};
    _search.sort = 'popular';
    _search.kind = _scoped ? widget.kind : 'all';
    _restart();
  }

  Future<void> _refresh() {
    _day = DateTime.now();
    return _search.reset(_input.text, refresh: true);
  }

  void _requestTitle() => openBrowsePage(
    context,
    AndroidRequestFormPage(
      initialCategory: RequestCategory.fromName(
        _search.category == 'indonesian' ? 'comic' : _search.category,
      ),
      initialTitle: _input.text.trim(),
    ),
  );
  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final gutter = AppSpacing.gutter(MediaQuery.sizeOf(context).width);
    final padding = EdgeInsets.symmetric(horizontal: gutter);
    return Scaffold(
      backgroundColor: context.appColors.background,
      appBar: AppBar(
        title: Text(
          switch (widget.scope) {
            DiscoveryScope.catalog => l.cbDiscover,
            DiscoveryScope.drama => l.dramaTitle,
            DiscoveryScope.comics => l.comicTitle,
          },
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: context.appColors.typography.title,
        ),
        actions: [
          AppIconButton(
            icon: AppIcons.bookmark01,
            tooltip: l.cbLibrary,
            onPressed: () => openBrowsePage(context, NovaContentLibraryPage()),
          ),
          AppIconButton(
            icon: AppIcons.download01,
            tooltip: l.cbOffline,
            onPressed: () => openBrowsePage(context, NovaDownloadsPage()),
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1440),
            child: ListenableBuilder(
              listenable: Listenable.merge([_search, _tracking, _history]),
              builder: (context, _) {
                final items = _search.sort == 'recommended'
                    ? _tracking.recommend(_search.items)
                    : _search.items
                          .where((e) => !_tracking.hidden(e.id))
                          .toList();
                final loading = _search.loading || _search.waiting;
                final filters = _extraFilters;
                final browse =
                    !_suggest &&
                    _search.input.isEmpty &&
                    _search.field.isEmpty &&
                    filters.isEmpty &&
                    _search.sort == 'popular';
                final playable = _scoped && browse
                    ? items
                          .where((item) => item.data['playable'] == true)
                          .take(8)
                          .toList(growable: false)
                    : const <ContentItem>[];
                final separate =
                    playable.isNotEmpty && playable.length < items.length;
                // Promote the existing on-Nova selection first. Without a
                // separate selection, keep most of the catalog in its grid.
                final featured = separate
                    ? playable
                    : browse && items.isNotEmpty
                    ? items
                          .take((items.length ~/ 3).clamp(1, 8))
                          .toList(growable: false)
                    : const <ContentItem>[];
                final display = _search.sort == 'schedule'
                    ? items.where((e) => upcoming(e)?.release == null).toList()
                    : separate
                    ? items.where((e) => !featured.contains(e)).toList()
                    : featured.isEmpty
                    ? items
                    : items.sublist(featured.length);
                final film =
                    _search.kind == 'movie' || _search.kind == 'series';
                final available = _drama ? l.watchHere : l.readHere;
                final heading = !separate && playable.isNotEmpty
                    ? available
                    : _drama && _search.sort == 'trending'
                    ? l.sortTrending
                    : l.ordering(_search.sort, reading: _search.reading);
                return RefreshIndicator(
                  onRefresh: _refresh,
                  child: CustomScrollView(
                    controller: _scroll,
                    keyboardDismissBehavior:
                        ScrollViewKeyboardDismissBehavior.onDrag,
                    physics: const AlwaysScrollableScrollPhysics(),
                    slivers: [
                      SliverPadding(
                        padding: padding,
                        sliver: SliverToBoxAdapter(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: AppSearchField(
                                      controller: _input,
                                      focusNode: _focus,
                                      autofocus: widget.autofocus,
                                      margin: EdgeInsets.zero,
                                      hint: _search.field.isEmpty
                                          ? l.cbSearch
                                          : l.category(_search.field),
                                      debounce: Duration.zero,
                                      onChanged: (v) => _change(v),
                                      onSubmitted: (v) =>
                                          _change(v, submit: true),
                                    ),
                                  ),
                                  const SizedBox(width: AppSpacing.sm),
                                  AppIconButton(
                                    icon: AppIcons.filterHorizontal,
                                    tooltip: l.cbFilters,
                                    filled: filters.isNotEmpty,
                                    onPressed: _filter,
                                  ),
                                ],
                              ),
                              const SizedBox(height: AppSpacing.sm),
                              if (_scoped)
                                DiscoverySections(
                                  scope: widget.scope,
                                  selected: _section,
                                  sort: _search.sort,
                                  onSection: _selectSection,
                                  onSort: _selectSort,
                                  personalized: _tracking.personalized,
                                )
                              else
                                CategoryPicker(
                                  selected: _search.kind,
                                  onSelect: _category,
                                ),
                              AppAnimatedSize(
                                duration: AppAnimations.fast,
                                child: _suggest
                                    ? _suggestions(l)
                                    : const SizedBox.shrink(),
                              ),
                              if (filters.isNotEmpty)
                                Wrap(
                                  spacing: AppSpacing.sm,
                                  children: [
                                    for (final entry in filters.entries)
                                      InputChip(
                                        label: Text(
                                          entry.key == 'playable'
                                              ? available
                                              : entry.key == 'minRating'
                                              ? '${l.minimumRating}: ${l.score((entry.value as num).toDouble())}'
                                              : '${l.category(entry.key == 'genres' ? 'genre' : entry.key)}: ${entry.value is List ? (entry.value as List).join(', ') : entry.value}',
                                        ),
                                        onDeleted: () {
                                          _search.filters = {..._search.filters}
                                            ..remove(entry.key);
                                          _restart();
                                        },
                                      ),
                                  ],
                                ),
                              if (featured.isNotEmpty)
                                _ExploreSpotlight(
                                  key: ValueKey((_search.kind, _section)),
                                  repository: widget.repository,
                                  items: featured,
                                  label: separate ? available : l.filmFeatured,
                                ),
                              if (browse)
                                DiscoveryShelves(
                                  repository: widget.repository,
                                  items: items,
                                  kind: _search.kind,
                                  scope: widget.scope,
                                ),
                              BrowseHeading(
                                _search.field.isEmpty
                                    ? heading
                                    : l.category(_search.field),
                                trailing: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    AppIconButton(
                                      icon: AppIcons.sortByDown01,
                                      tooltip: '${l.ncmSort} · $heading',
                                      onPressed: _sort,
                                    ),
                                    AppIconButton(
                                      icon: AppIcons.refresh,
                                      tooltip: l.cbRefresh,
                                      onPressed: loading ? null : _refresh,
                                    ),
                                  ],
                                ),
                              ),
                              if (_search.field.isNotEmpty &&
                                  _input.text.isEmpty &&
                                  !_suggest)
                                BrowseStrip(
                                  children: [
                                    for (final value in _search.index.suggest(
                                      '',
                                      _search.field,
                                    ))
                                      FluentChip(
                                        label: value,
                                        onTap: () =>
                                            _change(value, submit: true),
                                      ),
                                  ],
                                ),
                              if (_search.stale)
                                Text(
                                  l.cbStale,
                                  style: context.appColors.typography.caption,
                                ),
                              if (_search.unavailable.isNotEmpty)
                                NovaContentError(
                                  message: l.cbUnavailable(
                                    _search.unavailable.join(', '),
                                  ),
                                  onRetry: _refresh,
                                ),
                            ],
                          ),
                        ),
                      ),
                      if (_search.sort == 'schedule' &&
                          (items.isNotEmpty || _search.more))
                        SliverPadding(
                          padding: padding,
                          sliver: WeekCalendar(
                            repository: widget.repository,
                            items: items,
                            day: _day,
                            loading: loading,
                            select: (day) {
                              setState(() => _day = day);
                              unawaited(_search.calendarDay(day));
                            },
                          ),
                        ),
                      if (items.isEmpty && _search.loading)
                        CatalogSliverSkeleton(film: film)
                      else if (display.isNotEmpty)
                        SliverPadding(
                          padding: padding,
                          sliver: SliverGrid.builder(
                            gridDelegate: CatalogGrid(context, film: film),
                            itemCount: display.length,
                            itemBuilder: (context, index) {
                              final item = display[index];
                              final tag = ('grid', item.id);
                              return KeyedSubtree(
                                key: ValueKey(item.id),
                                child: catalogCard(item, tag, () {
                                  if (_search.input.isNotEmpty)
                                    unawaited(_history.save(_search.input));
                                  _focus.unfocus();
                                  showContent(
                                    context,
                                    item,
                                    tag,
                                    repository: widget.repository,
                                  );
                                }),
                              );
                            },
                          ),
                        ),
                      SliverPadding(
                        padding: padding.add(
                          const EdgeInsets.symmetric(vertical: AppSpacing.lg),
                        ),
                        sliver: SliverToBoxAdapter(
                          child: AppSwap(
                            child: _search.error != null
                                ? NovaContentError(
                                    message:
                                        _search.error == 'resource-exhausted'
                                        ? l.cbBusy
                                        : _search.error == 'invalid_query'
                                        ? l.cbTooLong
                                        : l.cbLoadError,
                                    onRetry: _search.error == 'invalid_query'
                                        ? null
                                        : () => _search.load(refresh: true),
                                  )
                                : loading
                                ? const LinearProgressIndicator()
                                : _search.more
                                ? Column(
                                    children: [
                                      if (items.isEmpty)
                                        Text(
                                          l.cbFilterNoResults,
                                          style: context
                                              .appColors
                                              .typography
                                              .bodySub,
                                        ),
                                      AppButton.secondary(
                                        label: l.cbMoreResults,
                                        onPressed: _search.load,
                                      ),
                                    ],
                                  )
                                : items.isEmpty
                                ? Column(
                                    children: [
                                      NovaContentError(
                                        message: l.cbEmpty,
                                        action: l.cbReset,
                                        onRetry: _clear,
                                      ),
                                      if (_search.input.isNotEmpty &&
                                          _search.field.isEmpty)
                                        AppButton.secondary(
                                          label: l.cbRequest,
                                          onPressed: _requestTitle,
                                          icon: AppIcons.add01,
                                        ),
                                    ],
                                  )
                                : const SizedBox.shrink(),
                          ),
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  Widget _suggestions(AppLocalizations l) {
    final empty = _search.input.isEmpty;
    final words = empty && _search.field.isEmpty && !_scoped
        ? _search.trending
        : _search.index.suggest(_search.input, _search.field);
    Widget row(List<String> values) => BrowseStrip(
      children: [
        for (final value in values)
          FluentChip(label: value, onTap: () => _change(value, submit: true)),
      ],
    );
    return AppEntrance(
      key: ValueKey(_search.input),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (empty && _history.value.isNotEmpty) ...[
            BrowseHeading(
              l.cbHistory,
              trailing: TextButton(
                onPressed: () => _history.save(''),
                child: Text(l.cbClear),
              ),
            ),
            row(_history.value),
          ],
          if (words.isNotEmpty) ...[
            BrowseHeading(
              empty && _search.field.isEmpty && !_scoped
                  ? l.cbKeywords
                  : l.cbSuggestions,
            ),
            row(words),
          ],
        ],
      ),
    );
  }
}
