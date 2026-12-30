import 'dart:async';

import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/content/browse/detail_loader.dart';
import 'package:kumaanime/features/content/browse/discovery_labels.dart';
import 'package:kumaanime/features/content/browse/presentation.dart';
import 'package:kumaanime/features/content/browse/search.dart';
import 'package:kumaanime/features/content/browse/units.dart';
import 'package:kumaanime/features/content/content.dart';
import 'package:kumaanime/features/content/playback/policy.dart';
import 'package:kumaanime/features/content/tracking/tracking.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

typedef TogetherChoice = ({String contentId, String unitId, String title});

String watchUnitLabel(AppLocalizations l, ContentUnit unit) => [
  if (unit.season > 0) l.cbSeasonNumber(unit.season),
  if (unit.number > 0) l.dcEpisodeNumber(unit.number),
  if (unit.title.isNotEmpty) unit.title,
  if (unit.title.isEmpty && unit.number <= 0) unit.id,
].join(' · ');

Future<TogetherChoice?> pickTogetherTitle(
  BuildContext context, {
  String query = '',
}) => AppBottomSheet.show<TogetherChoice>(
  context,
  title: AppLocalizations.of(context).ntWatchCatalog,
  scrollable: false,
  heightFactor: .86,
  child: Builder(
    builder: (context) => TogetherCatalog(
      query: query,
      onSelect: (choice) => Navigator.pop(context, choice),
    ),
  ),
);

class TogetherCatalog extends StatefulWidget {
  const TogetherCatalog({
    super.key,
    required this.onSelect,
    this.query = '',
    this.repository,
  });
  final ContentRepository? repository;
  final ValueChanged<TogetherChoice> onSelect;
  final String query;

  @override
  State<TogetherCatalog> createState() => _TogetherCatalogState();
}

class _TogetherCatalogState extends State<TogetherCatalog> {
  late final _repository = widget.repository ?? ContentRepository.instance;
  late final _catalog = CatalogSearch(
    _repository,
    kind: 'all',
    sort: 'popular',
    filters: const {},
  );
  late final _query = TextEditingController(
    text: String.fromCharCodes(widget.query.runes.take(120)),
  );
  String _kind = 'all';
  UnitCatalog? _units;
  ContentItem? _selected;
  Completer<void>? _cancel;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    unawaited(_catalog.reset(_query.text));
  }

  @override
  void dispose() {
    _query.dispose();
    _catalog.dispose();
    _cancel?.complete();
    _units?.dispose();
    super.dispose();
  }

  void _filter(String kind) {
    final drama = const {'drama', 'KR', 'CN', 'JP'}.contains(kind);
    _kind = kind;
    _catalog.kind = drama ? 'series' : kind;
    _catalog.filters = {
      if (drama) 'collection': 'asian-drama',
      if (drama && kind != 'drama') 'country': kind,
    };
    unawaited(_catalog.reset(_query.text));
  }

  void _back() {
    _cancel?.complete();
    _cancel = null;
    _units?.dispose();
    _units = null;
    setState(() => _selected = null);
  }

  Future<void> _detail(ContentItem item) async {
    FocusScope.of(context).unfocus();
    _cancel?.complete();
    final cancel = _cancel = Completer<void>();
    setState(() {
      _selected = item;
      _failed = false;
    });
    try {
      final providers = item.rows('providers');
      final playable = providers
          .where((e) => e['playable'] == true && e['id'] is String)
          .firstOrNull;
      final detail = await fetchDetail(
        _repository,
        item.data['playable'] != true && playable != null
            ? playable['id'] as String
            : item.id,
        providers,
        cancellation: cancel.future,
      );
      if (cancel.isCompleted) return;
      if (detail.readable || protectedMedia(detail.data))
        throw const ContentFailure('rights');
      final units = UnitCatalog(detail, _repository);
      setState(() => _units = units);
      if (units.nextPage != null) unawaited(units.load());
    } on ContentFailure {
      if (!cancel.isCompleted) setState(() => _failed = true);
    }
  }

  Widget _tail(
    AppLocalizations l, {
    required bool loading,
    required bool failed,
    required bool more,
    required bool empty,
    required VoidCallback load,
    required String message,
  }) {
    if (loading)
      return const Padding(
        padding: AppSpacing.cardInsets,
        child: Center(child: AppLoading()),
      );
    return Column(
      children: [
        if (failed || empty)
          Padding(
            padding: AppSpacing.cardInsets,
            child: Text(
              failed ? l.nvpUnavailable : message,
              textAlign: TextAlign.center,
            ),
          ),
        if (failed || more)
          AppButton.secondary(
            label: failed ? l.retry : l.ntWatchMore,
            onPressed: load,
          ),
      ],
    );
  }

  Widget _episodes(AppLocalizations l, UnitCatalog units) {
    final episodes = units.visible
        .where((unit) => playableEpisode(units.item, unit))
        .toList(growable: false);
    return ListView.builder(
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      itemCount: episodes.length + 2,
      itemBuilder: (context, i) {
        if (i == 0)
          return units.all.length > 1 || units.seasons.length > 1
              ? UnitControls(catalog: units)
              : const SizedBox.shrink();
        if (i > episodes.length)
          return _tail(
            l,
            loading: units.loading,
            failed: units.failed,
            more: units.nextPage != null,
            empty: episodes.isEmpty,
            load: units.load,
            message: l.ntWatchNoUnits,
          );
        final unit = episodes[i - 1];
        return ListTile(
          leading: const AppIcon(AppIcons.playCircle),
          title: Text(watchUnitLabel(l, unit)),
          onTap: () => widget.onSelect((
            contentId: units.item.id,
            unitId: unit.id,
            title: units.item.title,
          )),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final selected = _selected;
    final units = _units;
    if (selected != null)
      return Column(
        children: [
          Row(
            children: [
              AppIconButton(
                icon: AppIcons.arrowLeft01,
                tooltip: l.nsBack,
                onPressed: _back,
              ),
              Expanded(
                child: Text(
                  selected.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          Expanded(
            child: units == null
                ? Center(
                    child: _failed
                        ? AppButton.secondary(
                            label: l.retry,
                            onPressed: () => _detail(selected),
                          )
                        : const AppLoading(),
                  )
                : ListenableBuilder(
                    listenable: units,
                    builder: (_, _) => _episodes(l, units),
                  ),
          ),
        ],
      );
    return ListenableBuilder(
      listenable: _catalog,
      builder: (context, _) {
        final items = _catalog.items
            .where(
              (e) =>
                  !e.readable &&
                  !protectedMedia(e.data) &&
                  !ContentTracking.instance.hidden(e.id),
            )
            .toList(growable: false);
        return ListView.builder(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          itemCount: items.length + 2,
          itemBuilder: (context, index) {
            if (index == 0)
              return Column(
                children: [
                  AppSearchField(
                    controller: _query,
                    hint: l.ntWatchSearch,
                    margin: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
                    onChanged: (text) => _catalog.reset(text, debounce: true),
                  ),
                  BrowseStrip(
                    children: [
                      for (final entry in {
                        'all': l.cbAll,
                        'anime': l.cbAnime,
                        'movie': l.cbMovies,
                        'series': l.cbSeries,
                        'drama': l.ntWatchDrama,
                        'donghua': l.cbDonghua,
                        for (final code in ['KR', 'CN', 'JP'])
                          code: l.dramaCategory(code),
                      }.entries)
                        ChoiceChip(
                          label: Text(entry.value),
                          selected: _kind == entry.key,
                          onSelected: (_) => _filter(entry.key),
                        ),
                    ],
                  ),
                ],
              );
            if (index > items.length)
              return _tail(
                l,
                loading: _catalog.waiting || _catalog.loading,
                failed: _catalog.error != null,
                more: _catalog.more,
                empty: items.isEmpty,
                message: l.ncNoResults,
                load: () => _catalog.error == null
                    ? _catalog.load()
                    : _catalog.reset(_query.text, refresh: true),
              );
            final item = items[index - 1];
            return ListTile(
              leading: SizedBox(
                width: 42,
                height: 56,
                child: item.poster.isEmpty
                    ? const AppIcon(AppIcons.film01)
                    : FluentPoster(url: item.poster),
              ),
              title: Text(
                item.title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              subtitle: Text(l.label(item)),
              trailing: const AppIcon(AppIcons.arrowRight01),
              onTap: () => _detail(item),
            );
          },
        );
      },
    );
  }
}
