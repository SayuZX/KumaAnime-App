import 'dart:async';

import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/features/content/content.dart' show ContentKind;
import 'package:kumaanime/features/content/tracking/tracking.dart';

import 'content.dart';
import 'repository.dart';

bool validProfileProgress(int? progress, int? total) =>
    progress != null &&
    total != null &&
    total >= 0 &&
    total <= 100000 &&
    progress >= 0 &&
    progress <= (total == 0 ? 100000 : total);

bool _readable(ProfileData shared) =>
    shared['type'] == 'nova' &&
    ContentKind.values.any(
      (kind) => kind.name == shared['source'] && kind.readable,
    );

String _status(ProfileData item) {
  final value = item['watchStatus'] as String?;
  if (value != null && value.isNotEmpty) return value;
  final progress = item['progress'] as int;
  if (progress > 0 && progress == item['total']) return 'completed';
  if (item['shared']['type'] == 'music')
    return progress > 0 ? 'active' : 'saved';
  final reading = _readable(item['shared'] as ProfileData);
  if (progress > 0) return reading ? 'reading' : 'watching';
  return reading ? 'planToRead' : 'planToWatch';
}

String _statusLabel(AppLocalizations loc, String status) => switch (status) {
  'watching' => loc.listsNavWatching,
  'active' => loc.chHistoryActive,
  'saved' => loc.nchatAccountSaved,
  _ => trackingStatusLabel(loc, status),
};

void _syncTracking(ProfileRepository repo, ProfileData shared) {
  if (shared['type'] != 'nova' || !repo.self || !repo.current) return;
  final tracking = ContentTracking.instance;
  if (tracking.owner == repo.uid) unawaited(tracking.sync());
}

Future<bool> editWish(
  BuildContext context,
  ProfileRepository repo, {
  ProfileData? item,
  ProfileSelection? selection,
  bool favorite = false,
}) async {
  if (!repo.self || !repo.current) return false;
  final loc = AppLocalizations.of(context);
  final ProfileData data;
  if (item != null) {
    data = item;
  } else {
    final chosen = selection ?? await chooseContent(context);
    if (chosen == null) return false;
    data = {
      'clientWishId': ProfileRepository.draftId(),
      'shared': chosen.shared,
      'progress': chosen.progress,
      'total': chosen.total,
      'collection': '',
      'privacy': 'private',
      'favorite': favorite,
      'watchStatus': '',
    };
  }
  if (!context.mounted || !repo.current) return false;
  return await AppBottomSheet.show<bool>(
        context,
        title: item == null ? loc.spSaveWish : loc.spEditWish,
        child: ProfileSession(
          repo: repo,
          child: _WishEditor(repo: repo, initial: data),
        ),
      ) ??
      false;
}

class _WishEditor extends StatefulWidget {
  const _WishEditor({required this.repo, required this.initial});
  final ProfileRepository repo;
  final ProfileData initial;
  @override
  State<_WishEditor> createState() => _WishEditorState();
}

class _WishEditorState extends State<_WishEditor> {
  late final _data = ProfileData.of(widget.initial);
  bool _busy = false, _invalid = false;
  String? _failure;

  Future<void> _save() async {
    if (_busy || !widget.repo.current) return;
    if ((_data['collection'] as String).runes.length > 48) {
      setState(() => _failure = AppLocalizations.of(context).epTextTooLong);
      return;
    }
    if (!validProfileProgress(
      _data['progress'] as int?,
      _data['total'] as int?,
    )) {
      setState(() => _invalid = true);
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _failure = null;
    });
    final repo = widget.repo;
    final ok = await repo.save(
      context,
      'saveWish',
      _data,
      onFailure: (message) => _failure = message,
    );
    if (ok) _syncTracking(repo, _data['shared'] as ProfileData);
    if (!mounted) return;
    if (ok) {
      Navigator.pop(context, true);
    } else {
      setState(() => _busy = false);
    }
  }

  Future<void> _chooseStatus(ProfileData shared) async {
    final loc = AppLocalizations.of(context);
    final reading = _readable(shared);
    final Iterable<Enum> statuses = reading
        ? ReadStatus.values
        : WatchStatus.values;
    final result = await AppBottomSheet.choose<String>(
      context,
      title: loc.trackingStatus,
      selected: _data['watchStatus'] as String? ?? '',
      choices: {
        '': loc.nsAuto,
        for (final status in statuses)
          status.name: _statusLabel(loc, status.name),
      },
    );
    if (result != null && mounted)
      setState(() => _data['watchStatus'] = result);
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final shared = _data['shared'] as ProfileData;
    final status = _data['watchStatus'] as String? ?? '';
    Widget number(String key, String label) => TextFormField(
      initialValue: _data[key]?.toString() ?? '',
      readOnly: _busy,
      keyboardType: TextInputType.number,
      decoration: InputDecoration(labelText: label),
      onChanged: (value) {
        _data[key] = int.tryParse(value);
        if (_invalid) setState(() => _invalid = false);
      },
    );
    return PopScope(
      canPop: !_busy,
      child: AbsorbPointer(
        absorbing: _busy,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ContentTile(shared: shared),
            const SizedBox(height: AppSpacing.sm),
            TextFormField(
              initialValue: _data['collection'] as String,
              readOnly: _busy,
              maxLength: 48,
              decoration: InputDecoration(
                labelText: loc.spCollection,
                prefixIcon: const AppIcon(AppIcons.folder01),
              ),
              onChanged: (value) => _data['collection'] = value.trim(),
            ),
            number('progress', loc.mlsProgress),
            const SizedBox(height: AppSpacing.md),
            number('total', loc.spTotal),
            if (_invalid)
              Text(
                loc.spInvalidProgress,
                style: TextStyle(color: context.appColors.danger),
              ),
            if (shared['type'] != 'music')
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const AppIcon(AppIcons.checkList),
                title: Text(loc.trackingStatus),
                subtitle: Text(
                  status.isEmpty ? loc.nsAuto : _statusLabel(loc, status),
                ),
                trailing: const AppIcon(AppIcons.arrowDown01),
                onTap: () => _chooseStatus(shared),
              ),
            FluentSwitchTile(
              icon: AppIcons.star,
              title: loc.spFavorite,
              value: _data['favorite'] as bool,
              onChanged: (value) => setState(() => _data['favorite'] = value),
            ),
            PrivacyPicker(
              value: _data['privacy'] as String,
              onChanged: (value) => setState(() => _data['privacy'] = value),
            ),
            if (_failure case final message?)
              NovaFeedback(message: message, error: true, compact: true),
            AppButton.primary(
              expand: true,
              loading: _busy,
              label: loc.epSave,
              onPressed: _busy ? null : _save,
            ),
          ],
        ),
      ),
    );
  }
}

class ProfileWishlist extends StatefulWidget {
  const ProfileWishlist({
    super.key,
    required this.repo,
    required this.revision,
  });
  final ProfileRepository repo;
  final Object? revision;
  @override
  State<ProfileWishlist> createState() => _ProfileWishlistState();
}

class _ProfileWishlistState extends State<ProfileWishlist> {
  String _filter = '',
      _sort = 'recent',
      _search = '',
      _collection = '',
      _statusFilter = '';
  bool _favorites = false;
  final _searchController = TextEditingController();

  bool get _filtered =>
      _filter.isNotEmpty ||
      _search.isNotEmpty ||
      _collection.isNotEmpty ||
      _statusFilter.isNotEmpty ||
      _favorites;

  @override
  void didUpdateWidget(ProfileWishlist oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.repo.uid != oldWidget.repo.uid ||
        widget.repo.viewer != oldWidget.repo.viewer) {
      _sort = 'recent';
      _clear();
    } else if (!widget.repo.self && widget.revision != oldWidget.revision) {
      _collection = '';
    }
  }

  void _clear() {
    _searchController.clear();
    _filter = _search = _collection = _statusFilter = '';
    _favorites = false;
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _select(
    String title,
    String selected,
    Map<String, String> choices,
    ValueChanged<String> apply,
  ) async {
    final repo = widget.repo;
    final result = await AppBottomSheet.choose(
      context,
      title: title,
      selected: selected,
      choices: choices,
    );
    if (!mounted ||
        !repo.current ||
        repo.uid != widget.repo.uid ||
        result == null)
      return;
    setState(() => apply(result));
  }

  void _refresh(VoidCallback reload) {
    final repo = widget.repo;
    if (repo.self && repo.current) {
      final tracking = ContentTracking.instance;
      if (tracking.owner == repo.uid && tracking.ready && !tracking.syncing) {
        unawaited(tracking.sync());
      }
    }
    if (repo.current) reload();
  }

  Widget _controls(List<ProfileData> items, VoidCallback refresh) {
    final loc = AppLocalizations.of(context);
    final collections = <String>{
      if (_collection.isNotEmpty && widget.repo.self) _collection,
      for (final item in items)
        if (item['collection'] != '') item['collection'] as String,
    };
    final sorts = {
      'recent': loc.spRecent,
      'oldest': loc.ncmOldest,
      'title': loc.genresSortAlphabeticalAsc,
      'titleDesc': loc.genresSortAlphabeticalDesc,
    };
    final kinds = {
      for (final type in const [
        '',
        'anime',
        'movie',
        'series',
        'music',
        'youtube-playlist',
        'manga',
        'manhwa',
        'manhua',
        'comic',
        'novel',
        'donghua',
        'nova',
      ])
        type: contentType(loc, type),
    };
    final statuses = {
      '': loc.msgFilterAll,
      for (final status in {
        ...WatchStatus.values.map((s) => s.name),
        ...ReadStatus.values.map((s) => s.name),
        'active',
        'saved',
      })
        status: _statusLabel(loc, status),
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: AppSearchField(
                controller: _searchController,
                margin: EdgeInsets.zero,
                compact: true,
                hint: loc.searchTitle,
                onChanged: (s) =>
                    setState(() => _search = s.trim().toLowerCase()),
              ),
            ),
            AppIconButton(
              tooltip: '${loc.spSort}: ${sorts[_sort]}',
              icon: AppIcons.sortByDown01,
              onPressed: () =>
                  _select(loc.spSort, _sort, sorts, (value) => _sort = value),
            ),
            AppIconButton(
              icon: AppIcons.refresh,
              tooltip: loc.cbRefresh,
              onPressed: () => _refresh(refresh),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.sm),
        Wrap(
          spacing: AppSpacing.sm,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            if (_sort != 'recent')
              FluentChip(
                icon: AppIcons.cancel01,
                label: sorts[_sort]!,
                selected: true,
                onTap: () => setState(() => _sort = 'recent'),
              ),
            if (widget.repo.self && widget.repo.current)
              FluentChip(
                icon: AppIcons.add01,
                label: loc.spNewWish,
                onTap: () => editWish(context, widget.repo),
              ),
            FluentChip(
              icon: AppIcons.filter,
              label: kinds[_filter]!,
              selected: _filter.isNotEmpty,
              onTap: () => _select(
                loc.spFilter,
                _filter,
                kinds,
                (value) => _filter = value,
              ),
            ),
            FluentChip(
              icon: AppIcons.checkList,
              label: _statusFilter.isEmpty
                  ? loc.trackingStatus
                  : statuses[_statusFilter]!,
              selected: _statusFilter.isNotEmpty,
              onTap: () => _select(
                loc.trackingStatus,
                _statusFilter,
                statuses,
                (value) => _statusFilter = value,
              ),
            ),
            FluentChip(
              icon: AppIcons.favourite,
              label: loc.novaInboxFavorites,
              selected: _favorites,
              onTap: () => setState(() => _favorites = !_favorites),
            ),
            if (collections.isNotEmpty)
              FluentChip(
                label: _collection.isEmpty ? loc.spCollection : _collection,
                selected: _collection.isNotEmpty,
                onTap: () => _select(loc.spCollection, _collection, {
                  '': loc.msgFilterAll,
                  for (final name in collections) name: name,
                }, (value) => _collection = value),
              ),
          ],
        ),
        const SizedBox(height: AppSpacing.md),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    return ProfileFeed(
      repo: widget.repo,
      action: 'wishlist',
      revision: widget.revision,
      restricted: (feedback) => SliverToBoxAdapter(child: feedback),
      query: {
        'sort': _sort,
        if (_filter.isNotEmpty) 'kind': _filter,
        if (_favorites) 'favorite': true,
      },
      fetchAll:
          _search.isNotEmpty ||
          _collection.isNotEmpty ||
          _statusFilter.isNotEmpty,
      builder: (context, items, footer, refresh) {
        final visible =
            _collection.isEmpty && _statusFilter.isEmpty && _search.isEmpty
            ? items
            : items
                  .where(
                    (item) =>
                        (_collection.isEmpty ||
                            item['collection'] == _collection) &&
                        (_statusFilter.isEmpty ||
                            _status(item) == _statusFilter) &&
                        (_search.isEmpty ||
                            '${item['shared']['title']} ${item['collection']}'
                                .toLowerCase()
                                .contains(_search)),
                  )
                  .toList(growable: false);
        return SliverMainAxisGroup(
          slivers: [
            SliverToBoxAdapter(child: _controls(items, refresh)),
            if (visible.isEmpty && footer == null)
              SliverToBoxAdapter(
                child: NovaFeedback(
                  message: _filtered
                      ? loc.ncNoResults
                      : widget.repo.self
                      ? loc.trackingEmpty
                      : loc.spEmptyList,
                  icon: _filtered ? AppIcons.search01 : AppIcons.bookmark01,
                  actionLabel: _filtered ? loc.cbReset : null,
                  onAction: _filtered ? () => setState(_clear) : null,
                ),
              ),
            ..._results(context, visible),
            if (footer != null) SliverToBoxAdapter(child: footer),
          ],
        );
      },
    );
  }

  // Preserve server ordering, including interleaved audio and portrait covers.
  Iterable<Widget> _results(
    BuildContext context,
    List<ProfileData> items,
  ) sync* {
    var start = 0;
    while (start < items.length) {
      final first = start;
      final song = items[first]['shared']['type'] == 'music';
      do {
        start++;
      } while (start < items.length &&
          (items[start]['shared']['type'] == 'music') == song);
      Widget build(BuildContext context, int index) {
        final item = items[first + index];
        final shared = item['shared'] as ProfileData;
        final menu = widget.repo.self && widget.repo.current
            ? _WishMenu(repo: widget.repo, item: item)
            : null;
        if (!song) return _Poster(item: item, menu: menu);
        final loc = AppLocalizations.of(context);
        return ContentTile(
          shared: shared,
          subtitle: [
            contentType(loc, profileContentKind(shared)),
            _progressLabel(loc, item),
            if (item['collection'] != '') item['collection'],
            if (widget.repo.self) privacyText(loc, item['privacy'] as String),
          ].join(' · '),
          trailing: menu,
        );
      }

      yield SliverPadding(
        padding: const EdgeInsets.only(bottom: AppSpacing.sm),
        sliver: song
            ? SliverList.builder(itemCount: start - first, itemBuilder: build)
            : SliverGrid.builder(
                gridDelegate: CatalogGrid(context),
                itemCount: start - first,
                itemBuilder: build,
              ),
      );
    }
  }
}

class _WishMenu extends StatelessWidget {
  const _WishMenu({required this.repo, required this.item});
  final ProfileRepository repo;
  final ProfileData item;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final privacy = item['privacy'] as String;
    return PopupMenuButton<String>(
      tooltip: '${privacyText(loc, privacy)} · ${loc.navMore}',
      icon: const AppIcon(AppIcons.moreHorizontal),
      itemBuilder: (_) => [
        PopupMenuItem(value: 'edit', child: Text(loc.msgEdit)),
        PopupMenuItem(value: 'delete', child: Text(loc.msgDelete)),
      ],
      onSelected: (action) async {
        if (!repo.current || !repo.self) return;
        if (action == 'edit') {
          await editWish(context, repo, item: item);
        } else if (await confirmProfileDelete(context) &&
            context.mounted &&
            repo.current) {
          final saved = await repo.save(context, 'deleteWish', {
            'id': item['id'],
            'version': item['version'],
          });
          if (saved) _syncTracking(repo, item['shared'] as ProfileData);
        }
      },
    );
  }
}

String _progressLabel(AppLocalizations loc, ProfileData item) {
  final progress = item['progress'] as int, total = item['total'] as int;
  return [
    _statusLabel(loc, _status(item)),
    if (total > 0)
      loc.spProgress(progress, total)
    else if (progress > 0)
      NumberFormat.decimalPattern(loc.localeName).format(progress),
  ].join(' · ');
}

class _Poster extends StatelessWidget {
  const _Poster({required this.item, this.menu});
  final ProfileData item;
  final Widget? menu;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final shared = item['shared'] as ProfileData;
    final progress = item['progress'] as int, total = item['total'] as int;
    final details = _progressLabel(loc, item);
    final category = contentType(loc, profileContentKind(shared));
    return Stack(
      fit: StackFit.expand,
      children: [
        Tooltip(
          excludeFromSemantics: true,
          message: [
            shared['title'],
            category,
            details,
            if (item['collection'] != '') item['collection'],
            if (menu != null) privacyText(loc, item['privacy'] as String),
            if (menu != null && item['favorite'] == true) loc.chHistoryFavorite,
          ].join(' · '),
          child: AppContentCard(
            seasonal: menu == null && (shared['poster'] as String).isNotEmpty,
            title: shared['title'] as String,
            artwork: Stack(
              fit: StackFit.expand,
              children: [
                FluentPoster(url: shared['poster'] as String, radius: 0),
                if (menu != null)
                  PositionedDirectional(
                    top: AppSpacing.sm,
                    start: AppSpacing.sm,
                    child: DecoratedBox(
                      decoration: const BoxDecoration(
                        color: NovaPalette.mediaScrim,
                        shape: BoxShape.circle,
                      ),
                      child: Padding(
                        padding: const EdgeInsets.all(AppSpacing.itemTight),
                        child: AppIcon(
                          switch (item['privacy']) {
                            'public' => AppIcons.globe,
                            'friends' => AppIcons.userGroup,
                            _ => AppIcons.lock,
                          },
                          color: AppTokens.overlayIcon,
                          size: AppIconSize.sm,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            metadata: details,
            badge: category,
            progress: total > 0 ? progress / total : null,
            onTap: () => ContentTile.open(context, shared),
          ),
        ),
        if (menu != null)
          PositionedDirectional(
            top: AppSpacing.xs,
            end: AppSpacing.xs,
            child: Stack(
              alignment: Alignment.center,
              children: [
                DecoratedBox(
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: context.appColors.layer,
                  ),
                  child: const SizedBox.square(dimension: 32),
                ),
                menu!,
              ],
            ),
          ),
      ],
    );
  }
}

class ProfileFavorites extends StatelessWidget {
  const ProfileFavorites({
    super.key,
    required this.repo,
    required this.revision,
  });
  final ProfileRepository repo;
  final Object? revision;

  @override
  Widget build(BuildContext context) => ProfileFeed(
    repo: repo,
    revision: revision,
    action: 'wishlist',
    query: const {'favorite': true},
    restricted: (feedback) => feedback,
    builder: (context, items, footer, refresh) {
      if (items.isEmpty && footer == null && !repo.self)
        return const SizedBox.shrink();
      final loc = AppLocalizations.of(context);
      final width = (MediaQuery.sizeOf(context).width * .32)
          .clamp(108.0, 148.0)
          .toDouble();
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          FluentOverline(
            items.every(
                  (item) => const {
                    'anime',
                    'movie',
                  }.contains(profileContentKind(item['shared'] as ProfileData)),
                )
                ? loc.spFavorites
                : loc.novaInboxFavorites,
            padding: const EdgeInsets.only(
              top: AppSpacing.lg,
              bottom: AppSpacing.sm,
            ),
          ),
          if (items.isNotEmpty)
            SizedBox(
              height: width * 1.5 + posterCaptionHeight(context),
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: items.length,
                separatorBuilder: (_, _) =>
                    const SizedBox(width: AppSpacing.md),
                itemBuilder: (_, index) => SizedBox(
                  width: width,
                  child: _Poster(item: items[index]),
                ),
              ),
            )
          else if (footer == null && repo.current)
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: AppButton.secondary(
                icon: AppIcons.add01,
                label: loc.spNewWish,
                onPressed: () => editWish(context, repo, favorite: true),
              ),
            ),
          ?footer,
        ],
      );
    },
  );
}
