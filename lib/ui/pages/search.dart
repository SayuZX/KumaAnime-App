import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/app/logging.dart';
import 'package:kumaanime/core/app/runtimeDatas.dart';
import 'package:kumaanime/core/data/preferences.dart';
import 'package:kumaanime/core/data/types.dart';
import 'package:kumaanime/core/database/handler/handler.dart';
import 'package:kumaanime/core/database/types.dart';
import 'package:kumaanime/features/content/browse/destinations.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/kit/androidCards.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/ui/android/shell/androidRoutes.dart';
import 'package:kumaanime/ui/android/states/androidStateView.dart';
import 'package:kumaanime/ui/models/widgets/cards.dart';
import 'package:kumaanime/core/data/watch_history.dart';
import 'package:kumaanime/ui/models/widgets/cards/historyPoster.dart';
import 'package:kumaanime/ui/pages/genres.dart';
import 'package:kumaanime/ui/pages/info.dart';

class Search extends StatefulWidget {
  final bool isTab;
  final TextEditingController? externalController;
  final bool _android;

  const Search({super.key, this.isTab = false, this.externalController})
    : _android = false;

  const Search.android({super.key})
    : _android = true,
      isTab = false,
      externalController = null;

  @override
  State<Search> createState() => _SearchState();
}

class _SearchState extends State<Search> {
  TextEditingController? _local;
  TextEditingController get _controller =>
      widget.externalController ?? (_local ??= TextEditingController());
  final _list = ValueNotifier<bool>(
    currentUserSettings?.listLayout == 'list' ||
        (userPreferences?.searchPageListMode ?? false),
  );

  @override
  void dispose() {
    _local?.dispose();
    _list.dispose();
    super.dispose();
  }

  Widget _layoutButton(AppLocalizations loc) => ValueListenableBuilder<bool>(
    valueListenable: _list,
    builder: (context, list, _) => AppIconButton(
      icon: list ? AppIcons.grid : AppIcons.listView,
      tooltip: list ? loc.wsGridView : loc.wsListView,
      size: 48,
      tonal: true,
      onPressed: () {
        _list.value = !list;
        UserPreferences.saveUserPreferences(
          UserPreferencesModal(searchPageListMode: !list),
        );
      },
    ),
  );

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final gutter = AppSpacing.gutter(MediaQuery.sizeOf(context).width);
    final field = widget.externalController == null
        ? AppSearchField(
            controller: _controller,
            hint: loc.searchHint,
            autofocus: !widget.isTab,
            margin: EdgeInsets.zero,
          )
        : null;
    final content = SafeArea(
      top: !widget.isTab,
      bottom: false,
      child: GestureDetector(
        onTap: () => FocusManager.instance.primaryFocus?.unfocus(),
        child: Column(
          children: [
            if (field != null)
              Padding(
                padding: EdgeInsets.fromLTRB(
                  widget.isTab ? gutter : gutter - 12,
                  8,
                  gutter,
                  4,
                ),
                child: Row(
                  children: [
                    if (!widget.isTab)
                      AppIconButton(
                        icon: AppIcons.arrowLeft01,
                        tooltip: loc.stateGoBack,
                        size: 48,
                        onPressed: () => Navigator.of(context).maybePop(),
                      ),
                    Expanded(
                      child: widget.isTab
                          ? field
                          : HeroMode(
                              enabled:
                                  !AppAnimations.reduce &&
                                  !MediaQuery.disableAnimationsOf(context),
                              child: Hero(
                                tag: 'nova-search',
                                transitionOnUserGestures: true,
                                child: Material(
                                  type: MaterialType.transparency,
                                  child: field,
                                ),
                              ),
                            ),
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    _layoutButton(loc),
                  ],
                ),
              ),
            CatalogDestinations.search(_controller),
            Expanded(
              child: _Results(
                controller: _controller,
                android: widget._android,
                list: _list,
                layoutButton: widget.externalController == null
                    ? null
                    : _layoutButton(loc),
              ),
            ),
          ],
        ),
      ),
    );
    return Scaffold(body: content);
  }
}

class _Results extends StatefulWidget {
  const _Results({
    required this.controller,
    required this.android,
    required this.list,
    this.layoutButton,
  });

  final TextEditingController controller;
  final bool android;
  final ValueNotifier<bool> list;
  final Widget? layoutButton;

  @override
  State<_Results> createState() => _ResultsState();
}

enum _Phase { idle, loading, ready, error }

class _ResultsState extends State<_Results> {
  final _db = DatabaseHandler();
  Timer? _debounce;
  int _generation = 0;
  String _query = '';
  _Phase _phase = _Phase.idle;
  List<DatabaseSearchResult> _matches = const [];
  List<DatabaseSearchResult> _others = const [];
  bool _exact = false;
  List<WatchHistoryEntry> _recent = const [];

  Future<void> _reloadRecent() async {
    final history = WatchHistory.instance;
    final revision = history.revision.value;
    try {
      final recent = await history.recent();
      if (!mounted || revision != history.revision.value) return;
      setState(() => _recent = recent);
    } on Exception catch (error) {
      Logs.app.log('[SEARCH] Local history unavailable: $error');
    }
  }

  @override
  void initState() {
    super.initState();
    WatchHistory.instance.revision.addListener(_reloadRecent);
    _reloadRecent();
    widget.controller.addListener(_changed);
    _query = widget.controller.text.trim();
    if (_query.isNotEmpty) {
      _phase = _Phase.loading;
      _search();
    }
  }

  @override
  void didUpdateWidget(_Results oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_changed);
      widget.controller.addListener(_changed);
      _changed();
    }
  }

  @override
  void dispose() {
    _debounce?.cancel();
    WatchHistory.instance.revision.removeListener(_reloadRecent);
    widget.controller.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    final query = widget.controller.text.trim();
    if (query == _query) return;
    _query = query;
    _debounce?.cancel();
    _generation++;
    final next = query.isEmpty ? _Phase.idle : _Phase.loading;
    setState(() => _phase = next);
    if (query.isNotEmpty) {
      _debounce = Timer(const Duration(milliseconds: 300), _search);
    } else {
      _matches = _others = const [];
      _exact = false;
    }
  }

  Future<void> _search() async {
    final generation = ++_generation;
    final query = _query;
    if (_phase != _Phase.loading) setState(() => _phase = _Phase.loading);
    try {
      final results = await _db.search(query);
      if (!mounted || generation != _generation) return;
      final normalized = query.toLowerCase();
      final matches = <DatabaseSearchResult>[];
      final others = <DatabaseSearchResult>[];
      for (final item in results) {
        final exact = item.title.values.any(
          (t) => t?.trim().toLowerCase() == normalized,
        );
        (exact ? matches : others).add(item);
      }
      setState(() {
        _matches = matches;
        _others = others;
        _phase = _Phase.ready;
      });
    } catch (_) {
      if (mounted && generation == _generation)
        setState(() => _phase = _Phase.error);
    }
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final gutter = AppSpacing.gutter(MediaQuery.sizeOf(context).width);
    final count = _matches.length + (_exact ? 0 : _others.length);
    return Column(
      children: [
        if (_phase != _Phase.idle || widget.layoutButton != null)
          Padding(
            padding: EdgeInsets.fromLTRB(gutter, 8, gutter, 8),
            child: Row(
              children: [
                Expanded(
                  flex: 2,
                  child: Semantics(
                    liveRegion: true,
                    child: Text(
                      switch (_phase) {
                        _Phase.loading => loc.searchSearching,
                        _Phase.ready => '${loc.genresResults}  ·  $count',
                        _ => loc.searchTitle,
                      },
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: context.appColors.typography.bodyStrong,
                    ),
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                Flexible(
                  flex: 2,
                  child: Align(
                    alignment: AlignmentDirectional.centerEnd,
                    child: FluentChip(
                      label: loc.searchExactMatch,
                      icon: _exact
                          ? AppIcons.checkmarkCircle01
                          : AppIcons.filter,
                      selected: _exact,
                      onTap: () => setState(() => _exact = !_exact),
                    ),
                  ),
                ),
                if (widget.layoutButton != null) ...[
                  const SizedBox(width: AppSpacing.sm),
                  widget.layoutButton!,
                ],
              ],
            ),
          ),
        if (_phase != _Phase.idle)
          Padding(
            padding: EdgeInsets.symmetric(horizontal: gutter),
            child: _historyChips(loc, suggestions: false),
          ),
        Expanded(
          child: ValueListenableBuilder<bool>(
            valueListenable: widget.list,
            builder: (context, list, _) => AppSwap(
              child: switch (_phase) {
                _Phase.idle => _suggestions(loc, gutter),
                _Phase.error => AndroidStateView.error(
                  key: const ValueKey('error'),
                  compact: true,
                  scrollable: true,
                  onAction: _search,
                ),
                _Phase.ready when count == 0 => AndroidStateView(
                  key: const ValueKey('empty'),
                  kind: AndroidStateKind.noResults,
                  compact: true,
                  scrollable: true,
                  actionLabel: _exact && _others.isNotEmpty
                      ? loc.homeViewAll
                      : loc.stgClear,
                  onAction: () async {
                    if (_exact && _others.isNotEmpty) {
                      setState(() => _exact = false);
                    } else {
                      widget.controller.clear();
                    }
                  },
                ),
                _ => _catalog(loc, list, gutter),
              },
            ),
          ),
        ),
      ],
    );
  }

  Widget _suggestions(AppLocalizations loc, double gutter) {
    return ListView(
      key: const ValueKey('suggestions'),
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: EdgeInsets.fromLTRB(gutter, 20, gutter, 32),
      children: [
        Text(loc.homeSearchHint, style: AppTypography.title),
        const SizedBox(height: AppSpacing.md),
        AppAnimatedCard(
          padding: const EdgeInsets.all(AppSpacing.md),
          onTap: () {
            FocusManager.instance.primaryFocus?.unfocus();
            if (widget.android) {
              AndroidRoutes.push(context, const GenresPage());
            } else {
              Navigator.of(context)
                  .push(MaterialPageRoute(builder: (_) => const GenresPage()));
            }
          },
          child: Row(
            children: [
              AppIcon(
                AppIcons.filterHorizontal,
                size: AppIconSize.lg,
                color: AppTokens.accent,
              ),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(loc.genresTitle, style: AppTypography.bodyStrong),
                    Text(loc.genresTabAdvanced, style: AppTypography.caption),
                  ],
                ),
              ),
              AppIcon(
                AppIcons.arrowRight01,
                size: AppIconSize.md,
                color: AppTokens.textSub,
              ),
            ],
          ),
        ),
        _historyChips(loc, suggestions: true),
      ],
    );
  }

  Widget _historyChips(AppLocalizations loc, {required bool suggestions}) {
    final history = _recent;
    if (history.isEmpty) return const SizedBox.shrink();
    final query = _query.toLowerCase();
    final visible = suggestions
        ? history
        : history.where((item) {
            final title = item.title.toLowerCase();
            return _exact ? title == query : title.contains(query);
          });
    final chips = [
      for (final item in visible.take(6))
        FluentChip(
          label: item.title,
          icon: AppIcons.clock01,
          onTap: () {
            if (!suggestions && (item.id > 0 || item.sourceKey != null)) {
              openHistoryItem(context, item);
              return;
            }
            widget.controller.value = TextEditingValue(
              text: item.title,
              selection: TextSelection.collapsed(offset: item.title.length),
            );
          },
        ),
    ];
    if (chips.isEmpty) return const SizedBox.shrink();
    if (!suggestions) {
      return SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          spacing: AppSpacing.sm,
          children: [
            Text(loc.libHistory, style: AppTypography.bodySub),
            ...chips,
          ],
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: AppSpacing.lg),
        Text(loc.libHistory, style: AppTypography.bodySub),
        const SizedBox(height: AppSpacing.sm),
        Wrap(
          spacing: AppSpacing.sm,
          runSpacing: AppSpacing.sm,
          children: chips,
        ),
      ],
    );
  }

  Widget _catalog(AppLocalizations loc, bool list, double gutter) {
    final loading = _phase == _Phase.loading;
    final matches = _matches;
    final others = _others;
    final count = loading ? 12 : matches.length + (_exact ? 0 : others.length);
    final grid = list
        ? SliverGridDelegateWithMaxCrossAxisExtent(
            maxCrossAxisExtent: 580,
            mainAxisExtent: 40 + MediaQuery.textScalerOf(context).scale(14) * 6,
            crossAxisSpacing: 12,
            mainAxisSpacing: 12,
          )
        : CatalogGrid(
            context,
            compact: currentUserSettings?.listLayout == 'compact',
          );
    final view = GridView.builder(
      padding: EdgeInsets.fromLTRB(
        gutter,
        4,
        gutter,
        MediaQuery.paddingOf(context).bottom + 32,
      ),
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      gridDelegate: grid,
      itemCount: count,
      itemBuilder: (context, index) {
        if (loading)
          return list ? const ShimmerBox() : const CatalogPosterSkeleton();
        final exact = index < matches.length;
        final item = exact ? matches[index] : others[index - matches.length];
        final title = pickTitle(item.title);
        final episodes = item.totalEpisodes == null
            ? null
            : loc.sidEpisodesCount('${item.totalEpisodes}');
        final badge = exact ? loc.searchExactMatch : null;
        if (list)
          return _ResultTile(
            item: item,
            title: title,
            episodes: episodes,
            exact: exact,
            android: widget.android,
          );
        if (widget.android) {
          return AndroidPosterCard(
            id: item.id,
            title: title,
            cover: item.cover,
            rating: item.rating,
            subText: episodes,
            badgeText: badge,
          );
        }
        return Cards.animeCard(
          item.id,
          title,
          item.cover,
          rating: item.rating,
          subText: episodes,
          badge: badge,
        );
      },
    );
    return KeyedSubtree(
      key: ValueKey((loading, list, _exact)),
      child: loading ? KumaShimmer(child: view) : view,
    );
  }
}

class _ResultTile extends StatelessWidget {
  const _ResultTile({
    required this.item,
    required this.title,
    required this.episodes,
    required this.exact,
    required this.android,
  });
  final DatabaseSearchResult item;
  final String title;
  final String? episodes;
  final bool exact;
  final bool android;

  @override
  Widget build(BuildContext context) {
    final palette = context.appColors;
    final native = item.title['native'];
    return AppAnimatedCard(
      selected: exact,
      onTap: () {
        if (android) {
          AndroidRoutes.push(context, Info(id: item.id));
        } else {
          Navigator.of(context)
              .push(MaterialPageRoute(builder: (_) => Info(id: item.id)));
        }
      },
      padding: const EdgeInsets.all(10),
      child: Row(
        children: [
          FluentPoster(
            url: item.cover,
            width: 68,
            height: 102,
            radius: AppRadius.md,
          ),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: palette.typography.bodyStrong,
                ),
                if (native != null && native.isNotEmpty && native != title)
                  Text(
                    native,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: palette.typography.caption,
                  ),
                const SizedBox(height: AppSpacing.sm),
                Row(
                  children: [
                    if ((item.rating ?? 0) > 0) ...[
                      AppIcon(
                        AppIcons.star,
                        size: AppIconSize.sm,
                        color: palette.warning,
                      ),
                      const SizedBox(width: AppSpacing.xs),
                      Flexible(
                        child: Text(
                          item.rating!.toStringAsFixed(1),
                          maxLines: 1,
                          style: palette.typography.caption,
                        ),
                      ),
                      const SizedBox(width: AppSpacing.sm),
                    ],
                    if (episodes != null)
                      Flexible(
                        flex: 2,
                        child: Text(
                          episodes!,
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
          Semantics(
            label: exact ? AppLocalizations.of(context).searchExactMatch : null,
            child: AppIcon(
              exact ? AppIcons.checkmarkCircle01 : AppIcons.arrowRight01,
              size: AppIconSize.md,
              color: exact ? palette.accent : palette.textSub,
            ),
          ),
        ],
      ),
    );
  }
}
