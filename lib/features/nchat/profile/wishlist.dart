import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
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

Future<bool> editWish(
  BuildContext context,
  ProfileRepository repo, {
  ProfileData? item,
  ProfileSelection? selection,
}) async {
  final loc = AppLocalizations.of(context);
  final ProfileData data;
  if (item != null) {
    data = item;
  } else {
    final chosen = selection ?? await chooseContent(context);
    if (chosen == null) return false;
    data = {
      'shared': chosen.shared,
      'progress': chosen.progress,
      'total': chosen.total,
      'collection': '',
      'privacy': 'private',
      'favorite': false,
    };
  }
  if (!context.mounted || !repo.current) return false;
  return await AppBottomSheet.show<bool>(
        context,
        title: item == null ? loc.spSaveWish : loc.spEditWish,
        child: _WishEditor(repo: repo, initial: data),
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

  Future<void> _save() async {
    if (_busy || !widget.repo.current) return;
    if (!validProfileProgress(
      _data['progress'] as int?,
      _data['total'] as int?,
    )) {
      setState(() => _invalid = true);
      return;
    }
    setState(() => _busy = true);
    final ok = await widget.repo.save(context, 'saveWish', _data);
    if (!mounted) return;
    if (ok)
      Navigator.pop(context, true);
    else
      setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final shared = _data['shared'] as ProfileData;
    Widget number(String key, String label) => TextFormField(
      initialValue: _data[key].toString(),
      keyboardType: TextInputType.number,
      decoration: InputDecoration(labelText: label),
      onChanged: (value) => _data[key] = int.tryParse(value),
    );
    return AbsorbPointer(
      absorbing: _busy,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ContentTile(shared: shared),
          TextFormField(
            initialValue: _data['collection'] as String,
            maxLength: 48,
            decoration: InputDecoration(
              labelText: loc.spCollection,
              prefixIcon: const AppIcon(AppIcons.folder01),
            ),
            onChanged: (value) => _data['collection'] = value.trim(),
          ),
          number('progress', loc.mlsProgress),
          number('total', loc.spTotal),
          if (_invalid)
            Text(
              loc.spInvalidProgress,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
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
          AppButton.primary(
            expand: true,
            loading: _busy,
            label: loc.epSave,
            onPressed: _busy ? null : _save,
          ),
        ],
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
  String _filter = '', _sort = 'recent', _search = '', _collection = '';
  final _searchController = TextEditingController();

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _select(BuildContext context, bool sort) async {
    final loc = AppLocalizations.of(context);
    final result = await AppBottomSheet.choose(
      context,
      title: sort ? loc.spSort : loc.spFilter,
      selected: sort ? _sort : _filter,
      choices: sort
          ? {'recent': loc.spRecent, 'title': loc.reqFieldTitle}
          : {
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
            },
    );
    if (!mounted || result == null) return;
    setState(() {
      if (sort)
        _sort = result;
      else
        _filter = result;
    });
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    return ProfileFeed(
      repo: widget.repo,
      action: 'wishlist',
      revision: widget.revision,
      query: {'sort': _sort, if (_filter.isNotEmpty) 'kind': _filter},
      fetchAll: _search.isNotEmpty || _collection.isNotEmpty,
      builder: (context, items, footer, refresh) {
        final collections = <String>{
          if (_collection.isNotEmpty) _collection,
          for (final item in items)
            if (item['collection'] != '') item['collection'] as String,
        };
        final visible = items
            .where(
              (item) =>
                  (_collection.isEmpty || item['collection'] == _collection) &&
                  (_search.isEmpty ||
                      '${item['shared']['title']} ${item['collection']}'
                          .toLowerCase()
                          .contains(_search)),
            )
            .toList();
        return SliverMainAxisGroup(
          slivers: [
            SliverToBoxAdapter(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (widget.repo.self)
                    AppButton.primary(
                      icon: AppIcons.bookmarkAdd01,
                      label: loc.spNewWish,
                      onPressed: () async {
                        if (await editWish(context, widget.repo) &&
                            context.mounted)
                          refresh();
                      },
                    ),
                  const SizedBox(height: AppSpacing.sm),
                  TextField(
                    controller: _searchController,
                    decoration: InputDecoration(
                      labelText: loc.searchTitle,
                      prefixIcon: const AppIcon(AppIcons.search01),
                    ),
                    onChanged: (s) =>
                        setState(() => _search = s.trim().toLowerCase()),
                  ),
                  Wrap(
                    spacing: AppSpacing.xs,
                    children: [
                      ActionChip(
                        avatar: const AppIcon(
                          AppIcons.filter,
                          size: AppIconSize.sm,
                        ),
                        label: Text(contentType(loc, _filter)),
                        onPressed: () => _select(context, false),
                      ),
                      ActionChip(
                        avatar: const AppIcon(
                          AppIcons.sortByDown01,
                          size: AppIconSize.sm,
                        ),
                        label: Text(
                          _sort == 'title' ? loc.reqFieldTitle : loc.spRecent,
                        ),
                        onPressed: () => _select(context, true),
                      ),
                      for (final collection in collections)
                        FilterChip(
                          label: Text(collection),
                          selected: _collection == collection,
                          onSelected: (selected) => setState(
                            () => _collection = selected ? collection : '',
                          ),
                        ),
                    ],
                  ),
                  if (visible.isEmpty && footer == null)
                    Padding(
                      padding: AppSpacing.cardInsets,
                      child: Text(loc.spEmptyList),
                    ),
                ],
              ),
            ),
            ..._results(context, visible, refresh),
            if (footer != null) SliverToBoxAdapter(child: footer),
          ],
        );
      },
    );
  }

  // Keep server sort order when songs and posters share a collection.
  Iterable<Widget> _results(
    BuildContext context,
    List<ProfileData> items,
    VoidCallback refresh,
  ) sync* {
    var start = 0;
    while (start < items.length) {
      final first = start;
      final song = items[first]['shared']['type'] == 'music';
      do {
        start++;
      } while (start < items.length &&
          (items[start]['shared']['type'] == 'music') == song);
      Widget build(BuildContext context, int index) =>
          _wish(context, items[first + index], refresh);
      yield SliverPadding(
        padding: const EdgeInsets.only(top: AppSpacing.sm),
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

  Widget _wish(BuildContext context, ProfileData item, VoidCallback refresh) {
    final loc = AppLocalizations.of(context);
    final shared = item['shared'] as ProfileData;
    final progress = item['progress'] as int, total = item['total'] as int;
    final subtitle = [
      if (total > 0)
        loc.spProgress(progress, total)
      else if (progress > 0)
        NumberFormat.decimalPattern(loc.localeName).format(progress),
      contentType(loc, profileContentKind(shared)),
      if (item['watchStatus'] case final String status when status.isNotEmpty)
        trackingStatusLabel(loc, status),
      if (item['collection'] != '') item['collection'],
      if (widget.repo.self && shared['type'] == 'music')
        privacyText(loc, item['privacy'] as String),
    ].join(' · ');
    final menu = !widget.repo.self
        ? null
        : PopupMenuButton<String>(
            icon: const AppIcon(AppIcons.moreVertical),
            itemBuilder: (_) => [
              PopupMenuItem(value: 'edit', child: Text(loc.msgEdit)),
              PopupMenuItem(value: 'delete', child: Text(loc.msgDelete)),
            ],
            onSelected: (action) async {
              if (action == 'edit') {
                if (await editWish(context, widget.repo, item: item) &&
                    context.mounted) {
                  if (shared['type'] == 'nova') ContentTracking.instance.sync();
                  refresh();
                }
              } else if (await confirmProfileDelete(context) &&
                  context.mounted &&
                  await widget.repo.save(context, 'deleteWish', {
                    'id': item['id'],
                    'version': item['version'],
                  }) &&
                  context.mounted) {
                if (shared['type'] == 'nova') ContentTracking.instance.sync();
                refresh();
              }
            },
          );
    if (shared['type'] == 'music') {
      return ContentTile(shared: shared, subtitle: subtitle, trailing: menu);
    }
    return Stack(
      fit: StackFit.expand,
      children: [
        AppContentCard(
          title: shared['title'] as String,
          artwork: FluentPoster(url: shared['poster'] as String),
          metadata: subtitle,
          badge: widget.repo.self
              ? privacyText(loc, item['privacy'] as String)
              : null,
          progress: total > 0 ? progress / total : null,
          onTap: () => ContentTile.open(context, shared),
        ),
        if (menu != null)
          PositionedDirectional(
            top: AppSpacing.xs,
            end: AppSpacing.xs,
            child: Material(
              shape: const CircleBorder(),
              color: context.appColors.layer,
              child: menu,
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
    builder: (context, items, footer, refresh) {
      if (items.isEmpty && footer == null) return const SizedBox.shrink();
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          FluentOverline(AppLocalizations.of(context).spFavorites),
          for (final item in items)
            ContentTile(shared: item['shared'] as ProfileData),
          ?footer,
        ],
      );
    },
  );
}
