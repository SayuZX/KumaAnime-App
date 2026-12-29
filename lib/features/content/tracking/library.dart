import 'dart:async';

import 'package:kumaanime/core/design_system/design_system.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/nchat/profile/repository.dart'
    show PrivacyPicker, ProfileRepository;
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

import '../browse/browse.dart';
import '../browse/presentation.dart';
import '../content.dart';
import 'tracking.dart';

String trackingStatusLabel(AppLocalizations loc, String status) =>
    switch (status) {
      'watching' => loc.spWatching,
      'completed' => loc.trackingCompleted,
      'planToWatch' => loc.trackingPlanWatch,
      'paused' => loc.trackingPaused,
      'dropped' => loc.trackingDropped,
      'rewatching' => loc.trackingRewatching,
      'reading' => loc.trackingReading,
      'planToRead' => loc.trackingPlanRead,
      'rereading' => loc.trackingRereading,
      _ => loc.trackingStatus,
    };

class ContentTrackingActions extends StatelessWidget {
  const ContentTrackingActions({super.key, required this.item});
  final ContentItem item;

  @override
  Widget build(BuildContext context) {
    final tracking = ContentTracking.instance;
    final loc = AppLocalizations.of(context);
    final id = item.id;
    return ListenableBuilder(
      listenable: tracking,
      builder: (context, _) {
        if (tracking.diskError) return const _SyncError();
        if (!tracking.ready) return const LinearProgressIndicator();
        final listed = tracking.listed(id), favorite = tracking.favorite(id);
        final status = tracking.status(id);
        final following = tracking.following(id);
        final rate = tracking.rating(id);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: AppSpacing.sm,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                FilterChip(
                  selected: listed,
                  showCheckmark: false,
                  avatar: AppIcon(
                    listed ? AppIcons.bookmarkCheck01 : AppIcons.bookmarkAdd01,
                    size: AppIconSize.sm,
                  ),
                  label: Text(
                    item.readable
                        ? loc.trackingReadList
                        : loc.trackingWatchlist,
                  ),
                  onSelected: (value) => tracking.setListed(item, value),
                ),
                ActionChip(
                  avatar: const AppIcon(
                    AppIcons.checkList,
                    size: AppIconSize.sm,
                  ),
                  label: Text(trackingStatusLabel(loc, status)),
                  onPressed: () async {
                    final uid = tracking.owner;
                    final Iterable<Enum> statuses = item.readable
                        ? ReadStatus.values
                        : WatchStatus.values;
                    final choice = await AppBottomSheet.choose<String>(
                      context,
                      title: loc.trackingStatus,
                      choices: {
                        for (final entry in statuses)
                          entry.name: trackingStatusLabel(loc, entry.name),
                        if (status.isNotEmpty) '': loc.spRemove,
                      },
                      selected: status,
                    );
                    if (choice != null && tracking.owner == uid)
                      await tracking.setStatus(item, choice);
                  },
                ),
                IconButton(
                  tooltip: loc.spFavorite,
                  isSelected: favorite,
                  icon: AnimatedScale(
                    scale: favorite ? 1.15 : 1,
                    duration: AppAnimations.disabled(context)
                        ? Duration.zero
                        : NovaMotion.settle,
                    curve: NovaMotion.spring,
                    child: AppIcon(
                      AppIcons.favourite,
                      active: favorite,
                      color: favorite
                          ? context.appColors.accent
                          : context.appColors.text,
                    ),
                  ),
                  onPressed: () => tracking.setFavorite(item, !favorite),
                ),
                if (tracking.member)
                  FilterChip(
                    avatar: AppIcon(
                      following
                          ? AppIcons.notification03
                          : AppIcons.notificationOff01,
                      size: AppIconSize.sm,
                    ),
                    selected: following,
                    label: Text(
                      following ? loc.trackingFollowing : loc.trackingFollow,
                    ),
                    showCheckmark: false,
                    onSelected: (value) => tracking.follow(item, value),
                  ),
                ActionChip(
                  avatar: const AppIcon(AppIcons.star, size: AppIconSize.sm),
                  label: Text(rate > 0 ? '$rate/10' : loc.trackingRate),
                  onPressed: () => _rating(context, item),
                ),
                PopupMenuButton<String>(
                  icon: const AppIcon(AppIcons.moreHorizontal),
                  itemBuilder: (_) => [
                    if (tracking.member)
                      PopupMenuItem(
                        value: 'board',
                        child: Text(loc.trackingPost),
                      ),
                    PopupMenuItem(
                      value: 'reject',
                      child: Text(
                        tracking.rejected(id)
                            ? loc.trackingSuggest
                            : loc.trackingReject,
                      ),
                    ),
                    PopupMenuItem(
                      value: 'hide',
                      child: Text(
                        tracking.hidden(id)
                            ? loc.trackingShow
                            : loc.trackingHide,
                      ),
                    ),
                    PopupMenuItem(
                      value: 'settings',
                      child: Text(loc.trackingPreferences),
                    ),
                    PopupMenuItem(
                      value: 'library',
                      child: Text(loc.trackingLibrary),
                    ),
                  ],
                  onSelected: (action) {
                    switch (action) {
                      case 'reject':
                        tracking.reject(item, !tracking.rejected(id));
                      case 'hide':
                        tracking.hide(item, !tracking.hidden(id));
                      case 'settings':
                        _settings(context, item: item);
                      case 'library':
                        openBrowsePage(context, const NovaContentLibraryPage());
                      case 'board':
                        _post(context, item, status);
                    }
                  },
                ),
              ],
            ),
            if (!tracking.enabled)
              TextButton.icon(
                icon: const AppIcon(AppIcons.clock02),
                label: Text(loc.trackingEnable),
                onPressed: () => _settings(context, item: item),
              ),
            if (tracking.offline) const _SyncError(),
          ],
        );
      },
    );
  }
}

Future<void> _rating(BuildContext context, ContentItem item) async {
  final tracking = ContentTracking.instance;
  final uid = tracking.owner;
  final loc = AppLocalizations.of(context);
  var score = tracking.rating(item.id);
  var review = tracking.review(item.id);
  final result = await AppBottomSheet.show<bool>(
    context,
    title: loc.trackingPrivateRating,
    child: StatefulBuilder(
      builder: (sheet, update) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Wrap(
            spacing: AppSpacing.xs,
            children: [
              for (var i = 1; i <= 10; i++)
                ChoiceChip(
                  selected: score == i,
                  showCheckmark: false,
                  label: Text('$i'),
                  onSelected: (selected) =>
                      update(() => score = selected ? i : 0),
                ),
            ],
          ),
          TextFormField(
            initialValue: review,
            minLines: 2,
            maxLines: 5,
            maxLength: 1000,
            decoration: InputDecoration(labelText: loc.trackingReview),
            onChanged: (text) => review = text,
          ),
          AppButton.primary(
            label: loc.epSave,
            expand: true,
            onPressed: () => Navigator.pop(sheet, true),
          ),
        ],
      ),
    ),
  );
  if (result != true || uid != tracking.owner) return;
  final value = String.fromCharCodes(
    review
        .trim()
        .replaceAll(RegExp(r'[\x00-\x08\x0b\x0c\x0e-\x1f\u202a-\u202e]'), '')
        .runes
        .take(1000),
  );
  if (score != tracking.rating(item.id)) unawaited(tracking.rate(item, score));
  if (value != tracking.review(item.id)) await tracking.setReview(item, value);
}

Future<void> _post(
  BuildContext context,
  ContentItem item,
  String status,
) async {
  final tracking = ContentTracking.instance;
  if (!tracking.member) return;
  final repo = ProfileRepository(tracking.owner!);
  final loc = AppLocalizations.of(context);
  final draft = ProfileRepository.draftId();
  var privacy = 'private';
  var busy = false;
  final result = await AppBottomSheet.show<bool>(
    context,
    title: loc.trackingPost,
    child: StatefulBuilder(
      builder: (sheet, update) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(
            title: Text(item.title),
            subtitle: status.isEmpty
                ? null
                : Text(trackingStatusLabel(loc, status)),
          ),
          PrivacyPicker(
            value: privacy,
            onChanged: (value) => update(() => privacy = value),
          ),
          AppButton.primary(
            label: loc.spPost,
            loading: busy,
            expand: true,
            onPressed: busy
                ? null
                : () async {
                    update(() => busy = true);
                    final ok = await repo.save(sheet, 'savePost', {
                      'clientPostId': draft,
                      'shared': {
                        'type': 'nova',
                        'ref': item.id,
                        'source': item.kind.name,
                        'title': item.title,
                        'poster': item.poster.length <= 2048 ? item.poster : '',
                        'url': '',
                      },
                      'body': status.isEmpty
                          ? ''
                          : trackingStatusLabel(loc, status),
                      'privacy': privacy,
                      'pinned': false,
                      'media': null,
                    });
                    if (!sheet.mounted) return;
                    if (ok) {
                      Navigator.pop(sheet, true);
                    } else {
                      update(() => busy = false);
                    }
                  },
          ),
        ],
      ),
    ),
  );
  if (result == true && context.mounted && repo.current)
    AppNotification.success(loc.trackingPosted);
}

void _settings(BuildContext context, {ContentItem? item}) {
  final loc = AppLocalizations.of(context);
  final tracking = ContentTracking.instance;
  final uid = tracking.owner;
  final tags = <String>{...tracking.genres, ...?item?.genres};
  for (final entry in tracking.library) {
    if (tags.length >= 48) break;
    tags.addAll(entry.genres);
  }
  AppBottomSheet.show<void>(
    context,
    title: loc.trackingPreferences,
    child: ListenableBuilder(
      listenable: tracking,
      builder: (context, _) {
        if (uid != tracking.owner || !tracking.ready)
          return Text(loc.spUnavailable);
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SwitchListTile.adaptive(
              title: Text(loc.trackingHistory),
              subtitle: Text(
                tracking.member ? loc.trackingSyncHint : loc.trackingLocalHint,
              ),
              value: tracking.enabled,
              onChanged: tracking.setHistory,
            ),
            SwitchListTile.adaptive(
              title: Text(loc.trackingPersonalize),
              subtitle: Text(loc.trackingRecommendationHint),
              value: tracking.personalized,
              onChanged: tracking.personalize,
            ),
            if (tracking.member)
              SwitchListTile.adaptive(
                title: Text(loc.spShareActivity),
                subtitle: Text(
                  tracking.canShare
                      ? loc.trackingPresenceHint
                      : loc.trackingPresenceOff,
                ),
                value: tracking.share,
                onChanged: tracking.canShare || tracking.share
                    ? tracking.setShare
                    : null,
              ),
            if (tracking.personalized && tags.isNotEmpty) ...[
              FluentOverline(loc.trackingGenres),
              Wrap(
                spacing: AppSpacing.sm,
                children: [
                  for (final genre
                      in tags.where((value) => value.length <= 80).take(48))
                    FilterChip(
                      label: Text(genre),
                      selected: tracking.genres.contains(genre),
                      onSelected:
                          tracking.genres.length >= 24 &&
                              !tracking.genres.contains(genre)
                          ? null
                          : (selected) {
                              final next = tracking.genres.toSet();
                              if (selected) {
                                next.add(genre);
                              } else {
                                next.remove(genre);
                              }
                              tracking.setGenres(next.toList());
                            },
                    ),
                ],
              ),
            ],
            TextButton.icon(
              icon: const AppIcon(AppIcons.refresh),
              label: Text(loc.trackingReset),
              onPressed: () async {
                if (await AppDialog.confirm(
                      context,
                      title: loc.trackingReset,
                      body: loc.trackingResetHint,
                      confirmLabel: loc.trackingReset,
                    ) &&
                    uid == tracking.owner) {
                  await tracking.reset();
                  if (context.mounted && uid == tracking.owner)
                    Navigator.pop(context);
                }
              },
            ),
            if (tracking.diskError || tracking.offline) const _SyncError(),
          ],
        );
      },
    ),
  );
}

class _SyncError extends StatelessWidget {
  const _SyncError();
  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final tracking = ContentTracking.instance;
    return ListTile(
      leading: AppIcon(
        tracking.diskError ? AppIcons.alertCircle : AppIcons.wifiDisconnected01,
      ),
      title: Text(
        tracking.diskError ? loc.trackingDiskError : loc.trackingOffline,
      ),
      trailing: IconButton(
        tooltip: loc.retry,
        onPressed: tracking.syncing ? null : tracking.sync,
        icon: const AppIcon(AppIcons.refresh),
      ),
    );
  }
}

enum _Section {
  all,
  watching,
  reading,
  watchlist,
  readList,
  favorites,
  following,
  recent,
  hidden,
  rejected,
}

class NovaContentLibraryPage extends StatefulWidget {
  const NovaContentLibraryPage({super.key}) : _initial = _Section.all;
  const NovaContentLibraryPage.history({super.key}) : _initial = _Section.watching;
  final _Section _initial;
  @override
  State<NovaContentLibraryPage> createState() => _LibraryState();
}

class _LibraryState extends State<NovaContentLibraryPage> {
  final tracking = ContentTracking.instance;
  late _Section section = widget._initial;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(tracking.sync());
    });
  }

  String _label(AppLocalizations loc, _Section value) => switch (value) {
    _Section.all => loc.msgFilterAll,
    _Section.watching => loc.trackingWatched,
    _Section.reading => loc.trackingRead,
    _Section.watchlist => loc.trackingWatchlist,
    _Section.readList => loc.trackingReadList,
    _Section.favorites => loc.spFavorites,
    _Section.following => loc.trackingFollowing,
    _Section.recent => loc.trackingRecent,
    _Section.hidden => loc.spHidden,
    _Section.rejected => loc.trackingReject,
  };

  List<ContentItem> _items() {
    if (section == _Section.recent) return tracking.recent;
    if (section == _Section.watching || section == _Section.reading) {
      return tracking.history
          .where((e) => e.readable == (section == _Section.reading))
          .toList();
    }
    return tracking.library
        .where((item) {
          final id = item.id;
          if (section == _Section.hidden) return tracking.hidden(id);
          if (tracking.hidden(id)) return false;
          return switch (section) {
            _Section.watchlist => tracking.listed(id) && !item.readable,
            _Section.readList => tracking.listed(id) && item.readable,
            _Section.favorites => tracking.favorite(id),
            _Section.following => tracking.following(id),
            _Section.rejected => tracking.rejected(id),
            _ =>
              !tracking.rejected(id) &&
                  (tracking.listed(id) ||
                      tracking.favorite(id) ||
                      tracking.following(id) ||
                      tracking.lastUnit(id).isNotEmpty ||
                      tracking.rating(id) > 0 ||
                      tracking.review(id).isNotEmpty ||
                      tracking.status(id).isNotEmpty),
          };
        })
        .toList(growable: false);
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final gutter = AppSpacing.gutter(MediaQuery.sizeOf(context).width);
    return Scaffold(
      appBar: FluentAppBar(
        title: loc.trackingLibrary,
        actions: [
          IconButton(
            tooltip: loc.trackingPreferences,
            icon: const AppIcon(AppIcons.slidersHorizontal),
            onPressed: () => _settings(context),
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 800),
            child: ListenableBuilder(
              listenable: tracking,
              builder: (context, _) {
                final entries = _items();
                return RefreshIndicator(
                  onRefresh: tracking.sync,
                  child: CustomScrollView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    slivers: [
                      SliverToBoxAdapter(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            if (!tracking.ready && !tracking.diskError ||
                                tracking.syncing)
                              const LinearProgressIndicator(),
                            if (tracking.diskError || tracking.offline)
                              const _SyncError(),
                            if (tracking.ready && !tracking.enabled)
                              Padding(
                                padding: EdgeInsets.symmetric(
                                  horizontal: gutter,
                                ),
                                child: NovaSettingsCard(
                                  padding: EdgeInsets.zero,
                                  child: ListTile(
                                    leading: const AppIcon(AppIcons.clock02),
                                    title: Text(loc.trackingEnable),
                                    subtitle: Text(
                                      tracking.member
                                          ? loc.trackingSyncHint
                                          : loc.trackingLocalHint,
                                    ),
                                    onTap: () => _settings(context),
                                  ),
                                ),
                              ),
                            SingleChildScrollView(
                              scrollDirection: Axis.horizontal,
                              padding: EdgeInsets.symmetric(
                                horizontal: gutter,
                                vertical: AppSpacing.sm,
                              ),
                              child: Row(
                                spacing: AppSpacing.sm,
                                children: [
                                  for (final value in _Section.values)
                                    if (value != _Section.following ||
                                        tracking.member)
                                      ChoiceChip(
                                        label: Text(_label(loc, value)),
                                        selected: value == section,
                                        onSelected: (_) =>
                                            setState(() => section = value),
                                      ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (entries.isEmpty && tracking.ready)
                        SliverFillRemaining(
                          hasScrollBody: false,
                          child: Center(
                            child: Padding(
                              padding: AppSpacing.cardInsets,
                              child: Text(
                                loc.trackingEmpty,
                                textAlign: TextAlign.center,
                                style: context.appColors.typography.bodySub,
                              ),
                            ),
                          ),
                        ),
                      SliverPadding(
                        padding: EdgeInsets.symmetric(horizontal: gutter),
                        sliver: SliverList.builder(
                          itemCount: entries.length,
                          itemBuilder: (context, index) =>
                              _LibraryItem(item: entries[index]),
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
}

class _LibraryItem extends StatelessWidget {
  const _LibraryItem({required this.item});
  final ContentItem item;
  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final tracking = ContentTracking.instance;
    final id = item.id;
    final unit = tracking.lastUnit(id);
    final total = tracking.total(id, unit),
        position = tracking.position(id, unit);
    final status = tracking.status(id);
    final subtitle = [
      loc.category(item.kind.name),
      if (status.isNotEmpty) trackingStatusLabel(loc, status),
      if (position > 0)
        item.readable
            ? loc.cbPage(position)
            : loc.cbMinutes(Duration(milliseconds: position).inMinutes),
      if (tracking.rating(id) > 0) '${tracking.rating(id)}/10',
    ].join(' · ');
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.sm),
      child: NovaMediaCard(
        padding: EdgeInsets.zero,
        child: ListTile(
          contentPadding: const EdgeInsetsDirectional.only(
            start: AppSpacing.md,
            end: AppSpacing.xs,
          ),
          leading: item.poster.isEmpty
              ? AppIcon(item.readable ? AppIcons.bookmark01 : AppIcons.film01)
              : FluentPoster(
                  url: item.poster,
                  width: 40,
                  height: 56,
                  radius: AppRadius.sm,
                ),
          title: Text(item.title, maxLines: 2, overflow: TextOverflow.ellipsis),
          subtitle: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(subtitle, style: context.appColors.typography.caption),
              if (tracking.review(id).isNotEmpty)
                Text(
                  tracking.review(id),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: context.appColors.typography.bodySub,
                ),
              if (total > 0)
                Padding(
                  padding: const EdgeInsets.only(top: AppSpacing.xs),
                  child: FluentProgressBar(value: position / total),
                ),
            ],
          ),
          trailing: IconButton(
            icon: const AppIcon(AppIcons.moreVertical),
            tooltip: loc.trackingStatus,
            onPressed: () {
              AppBottomSheet.show<void>(
                context,
                title: item.title,
                child: ContentTrackingActions(item: item),
              );
            },
          ),
          onTap: () => openBrowsePage(context, NovaContentDetailPage(id: id)),
        ),
      ),
    );
  }
}
