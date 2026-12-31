import 'dart:async';

import 'package:flutter/foundation.dart' show listEquals;
import 'package:kumaanime/core/ui/ui.dart';
import 'package:material_ui/material_ui.dart';

import '../controllers/badge_controller.dart';
import '../data/badge_registry.dart';
import '../domain/badge_models.dart';
import '../widgets/nova_badge_grid.dart';
import 'badge_events.dart';
import 'badge_labels.dart';
import 'badge_query.dart';
import 'badge_ranks.dart';
import 'badge_showcase.dart';
import 'event_badge_timeline.dart';

class BadgeCollectionPage extends StatelessWidget {
  const BadgeCollectionPage({
    super.key,
    this.showEvents = false,
    this.showMissions = false,
    this.controller,
  }) : assert(!showEvents || !showMissions);

  final bool showEvents;
  final bool showMissions;
  final BadgeController? controller;

  @override
  Widget build(BuildContext context) {
    final source = controller ?? BadgeController.instance;
    return ListenableBuilder(
      listenable: source,
      builder: (context, _) {
        final labels = BadgeLabels.of(context);
        final owner = source.owner;
        if (owner == null) {
          return Scaffold(
            appBar: FluentAppBar(title: labels.title),
            backgroundColor: context.appColors.background,
            body: Center(child: NovaFeedback(message: labels.loc.novaQuestSignIn, icon: AppIcons.lock)),
          );
        }
        return _Workspace(
          key: ValueKey((owner, source)),
          controller: source,
          initialTab: showEvents ? _Tab.events : showMissions ? _Tab.missions : _Tab.collection,
        );
      },
    );
  }
}

enum _Tab { collection, missions, events, rank }

enum _EventView { badges, upcoming, history }

class _Workspace extends StatefulWidget {
  const _Workspace({super.key, required this.controller, required this.initialTab});
  final BadgeController controller;
  final _Tab initialTab;

  @override
  State<_Workspace> createState() => _WorkspaceState();
}

class _WorkspaceState extends State<_Workspace> {
  BadgeController get _source => widget.controller;
  late final String? _owner;
  late _Tab _tab = widget.initialTab;
  final _search = TextEditingController();
  String _query = '';
  String _rarity = '';
  BadgeCategory _category = BadgeCategory.all;
  _EventView _eventView = _EventView.badges;
  BadgeOrder _order = BadgeOrder.catalog;
  List<String>? _draft;
  bool _saving = false;
  bool _leaving = false;

  List<String> get _selection => _draft ?? _source.equipped;
  String get _today => _source.calendar.dateKey(DateTime.fromMillisecondsSinceEpoch(_source.now, isUtc: true));
  bool get _dirty => _draft != null && !listEquals(_draft, _source.equipped);

  @override
  void initState() {
    super.initState();
    _owner = _source.owner;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && !_source.loading) unawaited(_source.refresh());
    });
  }

  @override
  void didUpdateWidget(_Workspace oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_draft != null && !_saving) {
      if (_source.inventory.isEmpty) {
        _draft = null;
        return;
      }
      _draft!.removeWhere((id) => _source.entry(id)?.owned != true);
      if (listEquals(_draft, _source.equipped)) _draft = null;
    }
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _edit(void Function(List<String>) update) {
    setState(() {
      final ids = _draft ??= _source.equipped.toList();
      update(ids);
      if (listEquals(ids, _source.equipped)) _draft = null;
    });
  }

  void _move(int from, int to) {
    if (_saving || from == to || from >= _selection.length || to >= _selection.length) return;
    _edit((ids) => ids.insert(to, ids.removeAt(from)));
  }

  Future<void> _preview(BadgeEntry badge) async {
    FocusScope.of(context).unfocus();
    final edit = await AppBottomSheet.show<BadgeEdit>(
      context,
      child: ListenableBuilder(
        listenable: _source,
        builder: (context, _) {
          if (!mounted || _source.owner != _owner || _source.inventory.isEmpty) return const SizedBox.shrink();
          final entry = _source.entry(badge.id);
          if (entry == null) return const SizedBox.shrink();
          return BadgeDetails(
            entry: entry,
            events: _source.events.where((event) => event.id == entry.eventId || event.badgeIds.contains(entry.id)),
            today: _today,
            occasions: entry.group == 'event' ? _source.calendar.forBadge(entry.id) : const [],
            equipped: _selection,
            editable: !_saving,
          );
        },
      ),
    );
    if (!mounted || edit == null || _source.owner != _owner || _saving) return;
    final index = _selection.indexOf(badge.id);
    switch (edit) {
      case BadgeEdit.add:
        if (index == -1 && _selection.length < BadgeRegistry.maxFeaturedBadges && _source.entry(badge.id)?.owned == true) {
          _edit((ids) => ids.add(badge.id));
        }
      case BadgeEdit.remove:
        _edit((ids) => ids.remove(badge.id));
      case BadgeEdit.earlier:
        if (index > 0) _move(index, index - 1);
      case BadgeEdit.later:
        if (index >= 0) _move(index, index + 1);
    }
  }

  Future<void> _save() async {
    if (!_dirty || _saving) return;
    final labels = BadgeLabels.of(context);
    setState(() => _saving = true);
    try {
      await _source.equip(_selection);
      if (!mounted || _source.owner != _owner) return;
      _draft = null;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(labels.saved)));
    } on Exception {
      if (!mounted || _source.owner != _owner) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(labels.saveError)));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _back(bool didPop, Object? result) async {
    if (didPop || _saving || _leaving || !_dirty) return;
    final labels = BadgeLabels.of(context);
    _leaving = true;
    final discard = await AppDialog.confirm(
      context,
      title: labels.discardQuestion,
      confirmLabel: labels.discard,
      danger: true,
    );
    _leaving = false;
    if (mounted && discard) Navigator.pop(context);
  }

  void _reset([BadgeCategory category = BadgeCategory.all]) {
    FocusScope.of(context).unfocus();
    setState(() {
      _search.clear();
      _query = '';
      _category = category;
      _eventView = _EventView.badges;
      _rarity = '';
      _order = BadgeOrder.catalog;
    });
  }

  @override
  Widget build(BuildContext context) {
    final labels = BadgeLabels.of(context);
    final hasData = _source.inventory.isNotEmpty;
    final error = _source.error != null;
    final gutter = AppSpacing.gutter(MediaQuery.sizeOf(context).width);
    return PopScope(
      canPop: !_dirty && !_saving,
      onPopInvokedWithResult: _back,
      child: Scaffold(
        backgroundColor: context.appColors.background,
        appBar: FluentAppBar(
          title: labels.title,
          actions: [
            if (_dirty || _saving)
              AppButton.subtle(label: labels.save, loading: _saving, onPressed: _save),
          ],
        ),
        body: SafeArea(
          top: false,
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 760),
              child: Column(
                children: [
                  NovaTabBar<_Tab>(
                    values: _Tab.values,
                    selected: _tab,
                    labelOf: (tab) => switch (tab) {
                      _Tab.collection => labels.collection,
                      _Tab.missions => labels.missions,
                      _Tab.events => labels.events,
                      _Tab.rank => labels.rank,
                    },
                    onChanged: (tab) {
                      FocusScope.of(context).unfocus();
                      setState(() => _tab = tab);
                    },
                  ),
                  Expanded(
                    child: !hasData && !error
                        ? const Center(child: AppLoading())
                        : RefreshIndicator(
                            onRefresh: _source.refresh,
                            child: CustomScrollView(
                              key: PageStorageKey((_owner, _tab)),
                              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                              physics: const AlwaysScrollableScrollPhysics(),
                              slivers: [
                                if (error)
                                  SliverToBoxAdapter(
                                    child: NovaFeedback(
                                      error: true,
                                      message: labels.syncError,
                                      actionLabel: labels.loc.retry,
                                      busy: _source.loading,
                                      onAction: _source.refresh,
                                    ),
                                  ),
                                if (hasData)
                                  SliverPadding(
                                    padding: EdgeInsets.fromLTRB(gutter, AppSpacing.md, gutter, AppSpacing.xxl),
                                    sliver: switch (_tab) {
                                      _Tab.collection => _collection(labels),
                                      _Tab.events || _Tab.missions => BadgeEvents(
                                        key: ValueKey(_tab),
                                        controller: _source,
                                        missions: _tab == _Tab.missions,
                                        onPreview: _preview,
                                      ),
                                      _Tab.rank => BadgeRanks(controller: _source, onPreview: _preview),
                                    },
                                  ),
                              ],
                            ),
                          ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _collection(BadgeLabels labels) {
    final inventory = _source.inventory;
    final selected = _selection;
    final calendar = _source.calendar;
    final today = _today;
    final eventOnly = _category == BadgeCategory.event;
    final timeline = eventOnly && _eventView != _EventView.badges;
    final designs = eventOnly
        ? inventory.where((entry) => entry.group == 'event').toList(growable: false)
        : inventory;
    final matches = timeline ? const <BadgeEntry>[] : queryBadges(designs,
      locale: labels.locale,
      equipped: selected,
      category: eventOnly ? BadgeCategory.all : _category,
      rarity: _rarity,
      order: _order,
      search: _query,
      matchOccasion: (entry, text) => calendar.forBadge(entry.id).any((occasion) =>
          occasion.name(labels.locale).toLowerCase().contains(text) || occasion.date.contains(text)),
    );
    final unlocked = designs.where((entry) => entry.owned).length;
    final colors = context.appColors;
    return SliverMainAxisGroup(
      slivers: [
        SliverToBoxAdapter(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              BadgeShowcase(
                items: [for (final id in selected) if (_source.entry(id) case final BadgeEntry entry) entry],
                onSelect: _preview,
                onMove: _move,
                onAdd: () => _reset(BadgeCategory.unlocked),
              ),
              const SizedBox(height: AppSpacing.lg),
              Text('${eventOnly ? labels.eventBadges : labels.collectionProgress} · ${labels.ratio(unlocked, designs.length)}',
                style: colors.typography.subtitle),
              const SizedBox(height: AppSpacing.sm),
              FluentProgressBar(value: designs.isEmpty ? 0 : unlocked / designs.length),
              const SizedBox(height: AppSpacing.md),
              if (eventOnly) ...[
                FluentSegmented<_EventView>(
                  margin: EdgeInsets.zero,
                  values: _EventView.values,
                  selected: _eventView,
                  labelOf: (view) => switch (view) {
                    _EventView.badges => labels.collection,
                    _EventView.upcoming => labels.upcomingEvents,
                    _EventView.history => labels.eventHistory,
                  },
                  onChanged: (view) {
                    FocusScope.of(context).unfocus();
                    setState(() => _eventView = view);
                  },
                ),
                const SizedBox(height: AppSpacing.sm),
              ],
              if (!timeline) Row(
                children: [
                  Expanded(
                    child: AppSearchField(
                      controller: _search,
                      hint: labels.search,
                      margin: EdgeInsets.zero,
                      debounce: Duration.zero,
                      onChanged: (value) => setState(() => _query = value),
                    ),
                  ),
                  AppIconButton(
                    icon: AppIcons.sortByDown01,
                    tooltip: '${labels.sortTitle} · ${labels.sort(_order)}',
                    isSelected: _order != BadgeOrder.catalog,
                    onPressed: () async {
                      final selected = await AppBottomSheet.choose(context,
                        title: labels.sortTitle,
                        choices: {for (final order in BadgeOrder.values) order: labels.sort(order)},
                        selected: _order,
                      );
                      if (mounted && selected != null) setState(() => _order = selected);
                    },
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.xs),
              Wrap(
                spacing: AppSpacing.sm,
                children: [
                  if (!eventOnly && inventory.any((entry) => entry.group == 'event'))
                    FluentChip(
                      label: labels.eventBadges,
                      icon: AppIcons.calendar03,
                      onTap: () => _reset(BadgeCategory.event),
                    ),
                  FluentChip(
                    label: labels.category(_category),
                    icon: AppIcons.filter,
                    selected: _category != BadgeCategory.all,
                    onTap: () async {
                      final choice = await AppBottomSheet.choose(context,
                        title: labels.categoryTitle,
                        choices: {for (final category in BadgeCategory.values) category: labels.category(category)},
                        selected: _category,
                      );
                      if (mounted && choice != null && choice != _category) {
                        setState(() {
                          _category = choice;
                          _eventView = _EventView.badges;
                        });
                      }
                    },
                  ),
                  if (!timeline) FluentChip(
                    label: labels.rarity(_rarity),
                    icon: AppIcons.star,
                    selected: _rarity.isNotEmpty,
                    onTap: () async {
                      final choice = await AppBottomSheet.choose(context,
                        title: labels.rarityTitle,
                        choices: {for (final rarity in const ['', ...badgeRarities]) rarity: labels.rarity(rarity)},
                        selected: _rarity,
                      );
                      if (mounted && choice != null) setState(() => _rarity = choice);
                    },
                  ),
                  if (timeline || (matches.isNotEmpty && (_category != BadgeCategory.all || _rarity.isNotEmpty || _query.isNotEmpty)))
                    AppIconButton(icon: AppIcons.cancel01, tooltip: labels.reset, onPressed: _reset),
                ],
              ),
              const SizedBox(height: AppSpacing.sm),
            ],
          ),
        ),
        if (timeline)
          EventBadgeTimeline(
            history: _eventView == _EventView.history,
            calendar: calendar,
            entries: designs,
            today: today,
            onSelect: _preview,
          )
        else if (matches.isEmpty)
          SliverToBoxAdapter(
            child: NovaFeedback(icon: AppIcons.search01, message: labels.noMatch, actionLabel: labels.reset, onAction: _reset),
          )
        else
          NovaBadgeGrid(entries: matches, equipped: selected, onSelect: _preview, today: today),
      ],
    );
  }
}
