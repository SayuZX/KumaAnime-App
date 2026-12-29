import 'dart:async';

import 'package:kumaanime/core/requests/animeRequestModels.dart';
import 'package:kumaanime/core/requests/animeRequestService.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/requests/controllers/request_feed.dart';
import 'package:kumaanime/features/requests/widgets/request_card.dart';
import 'package:kumaanime/features/requests/widgets/request_shared.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import 'androidRequestDetailPage.dart';
import 'androidRequestFormPage.dart';

class AndroidRequestsPage extends StatefulWidget {
  const AndroidRequestsPage({
    super.key,
    this.embedded = false,
    this.review = false,
  });
  final bool embedded, review;

  @override
  State<AndroidRequestsPage> createState() => _AndroidRequestsPageState();
}

class _AndroidRequestsPageState extends State<AndroidRequestsPage> {
  late final RequestFeed _feed;
  final _scroll = ScrollController();
  final _search = TextEditingController();
  String? _owner;

  @override
  void initState() {
    super.initState();
    _feed = RequestFeed(
      review: widget.review,
      source: context.read<RequestFeedSource?>(),
    )..addListener(_syncOwner);
    _owner = _feed.owner;
    _scroll.addListener(_loadMore);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _feed.resume(TickerMode.valuesOf(context).enabled);
  }

  @override
  void dispose() {
    _feed.dispose();
    _scroll.dispose();
    _search.dispose();
    super.dispose();
  }

  void _loadMore() {
    if (_scroll.position.pixels > 0 &&
        _scroll.position.extentAfter < 280 &&
        _feed.error == null &&
        !_feed.cached) {
      unawaited(_feed.more());
    }
  }

  void _select(RequestFilter filter, {bool? admin, bool clearSearch = false}) {
    if (clearSearch) _search.clear();
    _feed.select(
      next: filter,
      admin: admin ?? _feed.reviewing,
      clearSearch: clearSearch,
    );
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  void _syncOwner() {
    if (_owner == _feed.owner) return;
    _owner = _feed.owner;
    _search.clear();
  }

  void _query(String query) {
    _feed.search(query);
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  Future<void> _create() async {
    final loc = AppLocalizations.of(context);
    final service = AnimeRequestService.instance;
    final owner = service.uid;
    if (owner == null) {
      AppNotification.warning(loc.reqUnavailable);
      return;
    }
    final id = await Navigator.of(context).push<String>(
      MaterialPageRoute(
        builder: (_) =>
            AndroidRequestFormPage(initialCategory: _feed.filter.category),
      ),
    );
    if (!mounted || id == null || owner != service.uid) return;
    _select(const RequestFilter(mine: true), admin: false, clearSearch: true);
    try {
      final request = await service
          .watchRequest(id)
          .timeout(const Duration(seconds: 8))
          .firstWhere((row) => row != null, orElse: () => null);
      if (!mounted ||
          owner != service.uid ||
          ModalRoute.isCurrentOf(context) != true)
        return;
      if (request == null) {
        AppNotification.warning(loc.reqUnavailable);
        return;
      }
      _open(request);
    } on Exception {
      if (mounted && owner == service.uid) {
        AppNotification.warning(loc.reqUnavailable);
      }
    }
  }

  void _open(ContentRequest request) {
    Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => AndroidRequestDetailPage(request: request),
      ),
    );
  }

  String _orderLabel(RequestOrder order, AppLocalizations loc) =>
      switch (order) {
        RequestOrder.newest => loc.reqCommentSortNewest,
        RequestOrder.trending => loc.reqTrending,
        RequestOrder.mostRequested => loc.reqMostRequested,
        RequestOrder.priority => loc.reqPriority,
        RequestOrder.updated => loc.reqUpdated,
      };

  Future<void> _sort() async {
    final loc = AppLocalizations.of(context);
    final filter = _feed.filter;
    final chosen = await AppBottomSheet.choose<RequestOrder>(
      context,
      title: loc.ncmSort,
      choices: {
        for (final sort in RequestOrder.values) sort: _orderLabel(sort, loc),
      },
      selected: filter.order,
    );
    if (!mounted ||
        filter != _feed.filter ||
        chosen == null ||
        chosen == filter.order)
      return;
    _select(filter.withOrder(chosen));
  }

  Future<void> _status() async {
    final loc = AppLocalizations.of(context);
    final filter = _feed.filter;
    final chosen = await AppBottomSheet.choose<String>(
      context,
      title: loc.reqStatus,
      choices: {
        '': loc.reqAll,
        for (final status in RequestStatus.values)
          if (filter.mine || status != RequestStatus.cancelled)
            status.name: requestStatusLabel(status, loc),
      },
      selected: filter.status?.name ?? '',
    );
    if (!mounted || chosen == null || filter != _feed.filter) return;
    final status = chosen.isEmpty ? null : RequestStatus.fromName(chosen);
    if (status != filter.status) _select(filter.withStatus(status));
  }

  Widget _header(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final (filter, signedIn) = context.select(
      (RequestFeed feed) => (feed.filter, feed.signedIn),
    );
    final width = MediaQuery.sizeOf(context).width.clamp(0.0, 760.0);
    final hintWidth =
        width -
        2 * AppSpacing.gutter(width) -
        3 * AppSpacing.touchTarget -
        AppSpacing.sm;
    final shortHint =
        MediaQuery.textScalerOf(context).scale(14) * 10 > hintWidth;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: AppSpacing.xs,
      children: [
        Row(
          spacing: AppSpacing.sm,
          children: [
            Expanded(
              child: AppSearchField(
                controller: _search,
                hint: shortHint ? loc.searchTitle : loc.reqSearchHint,
                compact: true,
                margin: EdgeInsets.zero,
                onChanged: _query,
                onSubmitted: _query,
              ),
            ),
            AppIconButton(
              icon: AppIcons.add01,
              tooltip: loc.reqNew,
              filled: true,
              onPressed: _create,
            ),
          ],
        ),
        RequestCategories(
          value: filter.category,
          onChanged: (category) {
            if (category != filter.category)
              _select(filter.withCategory(category));
          },
        ),
        Row(
          children: [
            Expanded(
              child: Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: AppSpacing.sm,
                children: [
                  TextButton.icon(
                    style: TextButton.styleFrom(
                      minimumSize: const Size.square(AppSpacing.touchTarget),
                      padding: const EdgeInsets.symmetric(
                        horizontal: AppSpacing.xs,
                      ),
                      foregroundColor: context.appColors.text,
                      textStyle: Theme.of(context).textTheme.bodyMedium
                          ?.copyWith(fontWeight: FontWeight.w600),
                    ),
                    onPressed: _sort,
                    icon: AppIcon(
                      filter.order == RequestOrder.trending
                          ? AppIcons.fire
                          : AppIcons.sortByDown01,
                      size: AppIconSize.sm,
                    ),
                    label: Text(_orderLabel(filter.order, loc)),
                  ),
                  if (signedIn)
                    FluentChip(
                      label: loc.reqMine,
                      icon: AppIcons.workHistory,
                      selected: filter.mine,
                      onTap: () => _select(filter.toggleMine(), admin: false),
                    ),
                  if (filter.status case final status?)
                    FluentChip(
                      label: requestStatusLabel(status, loc),
                      selected: true,
                      icon: AppIcons.cancel01,
                      onTap: () => _select(filter.withStatus(null)),
                    ),
                ],
              ),
            ),
            AppIconButton(
              icon: AppIcons.filterHorizontal,
              isSelected: filter.status != null,
              tonal: filter.status != null,
              tooltip: loc.reqStatus,
              onPressed: _status,
            ),
          ],
        ),
      ],
    );
  }

  String _failure(AppLocalizations loc, RequestFeed feed) {
    if (feed.error == RequestFeedFailure.denied) {
      return loc.reqFeedDenied;
    }
    if (feed.error == RequestFeedFailure.timeout) {
      return loc.reqFeedTimeout;
    }
    if (feed.paginating) {
      return loc.reqPageFailed;
    }
    return loc.reqFeedFailed;
  }

  Widget _notice(BuildContext context) {
    final (saved, failed, busy) = context.select(
      (RequestFeed feed) => (
        feed.cached &&
            feed.error == null &&
            (feed.signedIn || feed.results.isNotEmpty),
        feed.results.isNotEmpty && !feed.paginating && feed.error != null,
        feed.loading,
      ),
    );
    if (!saved && !failed) return const SliverToBoxAdapter();
    final loc = AppLocalizations.of(context);
    return SliverToBoxAdapter(
      child: NovaFeedback(
        message: saved ? loc.reqCached : _failure(loc, _feed),
        icon: saved ? AppIcons.workHistory : AppIcons.alertCircle,
        error: failed,
        actionLabel: loc.retry,
        actionIcon: AppIcons.refresh,
        busy: busy,
        compact: true,
        onAction: _feed.retry,
      ),
    );
  }

  Widget _rows(BuildContext context, RequestFeed feed, Widget? child) {
    final results = feed.results;
    if (results.isEmpty) return _empty(context, feed);
    Map<String, int>? indices;
    final divider = context.appColors.divider;
    final rows = SliverList.builder(
      itemCount: results.length,
      findChildIndexCallback: (key) {
        if (key is! ValueKey<String>) return null;
        final byId = indices ??= {
          for (var i = 0; i < results.length; i++) results[i].id: i,
        };
        return byId[key.value];
      },
      itemBuilder: (_, index) {
        final request = results[index];
        return Column(
          key: ValueKey(request.id),
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            RequestCard(
              request: request,
              review: feed.reviewing,
              onOpen: () => _open(request),
            ),
            if (index < results.length - 1) Divider(height: 1, color: divider),
          ],
        );
      },
    );
    final duration = NovaMotion.duration(context, NovaMotion.content);
    if (duration == Duration.zero) return rows;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: duration,
      curve: NovaMotion.enter,
      child: rows,
      builder: (_, opacity, child) =>
          SliverOpacity(opacity: opacity, sliver: child),
    );
  }

  Widget _empty(BuildContext context, RequestFeed feed) {
    if (feed.loading && !feed.hasMore) {
      return const SliverToBoxAdapter(child: RequestSkeleton());
    }
    final loc = AppLocalizations.of(context);
    if (feed.error != null || (!feed.signedIn && !feed.cached)) {
      return SliverToBoxAdapter(
        child: NovaFeedback(
          message: feed.error != null
              ? _failure(loc, feed)
              : loc.reqUnavailable,
          actionLabel: loc.retry,
          onAction: feed.retry,
          error: true,
        ),
      );
    }
    // Search and review queues filter candidate windows on the client.
    if (feed.hasMore && !feed.cached) {
      return SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.only(top: AppSpacing.xxl),
          child: Text(
            loc.reqPageEmpty,
            textAlign: TextAlign.center,
            style: context.appColors.typography.bodySub,
          ),
        ),
      );
    }
    final filtered =
        feed.searching ||
        feed.filter.category != null ||
        feed.filter.status != null;
    if (filtered) {
      return SliverToBoxAdapter(
        child: NovaFeedback(
          title: loc.stateNoResultsTitle,
          message: feed.searching ? loc.stateNoResultsBody : '',
          actionLabel: loc.reqClearAllFilters,
          onAction: () => _select(
            feed.filter.withCategory(null).withStatus(null),
            clearSearch: true,
          ),
        ),
      );
    }
    if (feed.reviewing) {
      return SliverToBoxAdapter(
        child: NovaFeedback(
          icon: AppIcons.shieldUser,
          message: loc.reqNoReviews,
        ),
      );
    }
    return SliverToBoxAdapter(
      child: NovaFeedback(
        title: feed.filter.mine ? loc.reqEmptyMine : loc.reqEmpty,
        message: loc.reqHeroSubtitle,
        icon: AppIcons.fileAdd,
        actionLabel: loc.reqNew,
        onAction: _create,
      ),
    );
  }

  Widget _nextPage(BuildContext context) {
    final (more, loading, failed) = context.select(
      (RequestFeed feed) => (
        feed.hasMore && feed.error == null && !feed.cached,
        feed.loading,
        feed.paginating && feed.error != null && feed.results.isNotEmpty,
      ),
    );
    final loc = AppLocalizations.of(context);
    if (failed) {
      return SliverToBoxAdapter(
        child: NovaFeedback(
          message: _failure(loc, _feed),
          compact: true,
          error: true,
          actionLabel: loc.retry,
          actionIcon: AppIcons.refresh,
          onAction: _feed.retry,
        ),
      );
    }
    if (!more) return const SliverToBoxAdapter();
    return SliverToBoxAdapter(
      child: AppButton.subtle(
        label: loc.reqNextPage,
        onPressed: loading ? null : _feed.more,
        loading: loading,
        expand: true,
      ),
    );
  }

  @override
  Widget build(BuildContext context) => ChangeNotifierProvider.value(
    value: _feed,
    child: Builder(builder: _page),
  );

  Widget _page(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final (canReview, reviewing) = context.select(
      (RequestFeed feed) => (feed.canReview, feed.reviewing),
    );
    final width = MediaQuery.sizeOf(context).width;
    final compact =
        MediaQuery.textScalerOf(context).scale(16) * 11 >
        width -
            (widget.embedded ? 24 : 68) -
            (canReview ? AppSpacing.touchTarget : 0);
    return Scaffold(
      backgroundColor: context.appColors.background,
      appBar: FluentAppBar(
        showBack: !widget.embedded,
        title: reviewing
            ? compact
                  ? loc.nfwdReview
                  : loc.reqAdmin
            : compact
            ? loc.homeRequest
            : loc.reqTitle,
        actions: [
          if (canReview)
            AppIconButton(
              icon: AppIcons.shieldUser,
              isSelected: reviewing,
              tonal: reviewing,
              tooltip: reviewing ? loc.reqTitle : loc.reqAdmin,
              onPressed: () => _select(
                _feed.filter.forReview(!reviewing),
                admin: !reviewing,
              ),
            ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 760),
            child: Padding(
              padding: EdgeInsets.symmetric(
                horizontal: AppSpacing.gutter(width),
              ),
              child: RefreshIndicator(
                onRefresh: _feed.refresh,
                child: CustomScrollView(
                  controller: _scroll,
                  physics: const AlwaysScrollableScrollPhysics(),
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  slivers: [
                    SliverToBoxAdapter(child: Builder(builder: _header)),
                    Builder(builder: _notice),
                    Consumer<RequestFeed>(builder: _rows),
                    Builder(builder: _nextPage),
                    const SliverToBoxAdapter(
                      child: SizedBox(height: AppSpacing.xxl),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
