import 'dart:async';

import 'package:kumaanime/core/requests/animeRequestModels.dart';
import 'package:kumaanime/core/requests/animeRequestService.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/requests/controllers/request_feed.dart';
import 'package:kumaanime/features/requests/widgets/request_card.dart';
import 'package:kumaanime/features/requests/widgets/request_shared.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/states/androidStateView.dart';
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
  late final _feed = RequestFeed(review: widget.review);
  final _scroll = ScrollController();
  final _search = TextEditingController();
  bool _searching = false;

  @override
  void initState() {
    super.initState();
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

  void _select(RequestFilter filter, {bool? admin}) {
    _feed.select(next: filter, admin: admin ?? _feed.reviewing);
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  void _toggleSearch() {
    if (_searching) {
      _search.clear();
      _feed.search('');
    }
    setState(() => _searching = !_searching);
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
    if (_searching) _toggleSearch();
    _select(const RequestFilter(mine: true), admin: false);
    try {
      final request = await service
          .watchRequest(id)
          .firstWhere((row) => row != null)
          .timeout(const Duration(seconds: 8));
      if (!mounted ||
          owner != service.uid ||
          request == null ||
          ModalRoute.isCurrentOf(context) != true) {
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
    final chosen = await AppBottomSheet.choose<RequestOrder>(
      context,
      title: loc.reqFilters,
      choices: {
        for (final sort in RequestOrder.values) sort: _orderLabel(sort, loc),
      },
      selected: _feed.filter.order,
    );
    if (!mounted || chosen == null) return;
    _select(_feed.filter.withOrder(chosen));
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
    if (!mounted || chosen == null) return;
    final status = chosen.isEmpty ? null : RequestStatus.fromName(chosen);
    _select(filter.withStatus(status));
  }

  Widget _header(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final (filter, admin, canReview, signedIn, cached, failed) = context.select(
      (RequestFeed feed) => (
        feed.filter,
        feed.reviewing,
        feed.canReview,
        feed.signedIn,
        feed.cached,
        feed.error != null && feed.results.isNotEmpty,
      ),
    );
    final mine = filter.mine;
    final order = filter.order;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        RequestCategories(
          value: filter.category,
          onChanged: (category) {
            if (category != filter.category) {
              _select(filter.withCategory(category));
            }
          },
        ),
        const SizedBox(height: AppSpacing.sm),
        Row(
          children: [
            Expanded(
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    FluentChip(
                      label: loc.reqMyRequests,
                      selected: mine,
                      icon: AppIcons.workHistory,
                      onTap: signedIn
                          ? () => _select(filter.toggleMine(), admin: false)
                          : null,
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    FluentChip(
                      label: _orderLabel(order, loc),
                      icon: order == RequestOrder.trending
                          ? AppIcons.fire
                          : AppIcons.sortByDown01,
                      onTap: _sort,
                    ),
                    if (filter.status != null) ...[
                      const SizedBox(width: AppSpacing.sm),
                      FluentChip(
                        label: requestStatusLabel(filter.status!, loc),
                        selected: true,
                        icon: AppIcons.cancel01,
                        onTap: () => _select(filter.withStatus(null)),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            AppIconButton(
              icon: AppIcons.filterHorizontal,
              isSelected: filter.status != null,
              tooltip: filter.status == null
                  ? loc.reqStatus
                  : requestStatusLabel(filter.status!, loc),
              onPressed: _status,
            ),
          ],
        ),
        if (canReview)
          AppButton.subtle(
            label: admin ? loc.reqTitle : loc.reqAdmin,
            icon: AppIcons.shieldUser,
            onPressed: () => _select(filter.forReview(!admin), admin: !admin),
          ),
        if (cached || failed)
          Row(
            children: [
              Expanded(
                child: Text(
                  cached ? loc.reqCached : loc.reqUnavailable,
                  style: context.appColors.typography.bodySub,
                ),
              ),
              AppButton.text(label: loc.retry, onPressed: _feed.refresh),
            ],
          ),
        const SizedBox(height: AppSpacing.sm),
      ],
    );
  }

  Widget _rows(BuildContext context, RequestFeed feed, Widget? child) {
    final results = feed.results;
    if (results.isEmpty) return _empty(context, feed);
    Map<String, int>? indices;
    return SliverPadding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      sliver: SliverList.builder(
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
          return Padding(
            key: ValueKey(request.id),
            padding: const EdgeInsets.only(bottom: AppSpacing.sm),
            child: RequestCard(
              request: request,
              review: feed.reviewing,
              onOpen: () => _open(request),
            ),
          );
        },
      ),
    );
  }

  Widget _empty(BuildContext context, RequestFeed feed) {
    if (feed.loading) {
      return const SliverPadding(
        padding: EdgeInsets.symmetric(horizontal: 16),
        sliver: SliverToBoxAdapter(child: RequestSkeleton()),
      );
    }
    final loc = AppLocalizations.of(context);
    if (feed.error != null) {
      return SliverToBoxAdapter(
        child: AndroidStateView.error(
          body: loc.reqUnavailable,
          onAction: feed.refresh,
          compact: true,
        ),
      );
    }
    final canCreate = feed.signedIn && !feed.hasMore;
    return SliverToBoxAdapter(
      child: AndroidStateView.empty(
        title: !feed.signedIn
            ? loc.reqUnavailable
            : feed.searching
            ? loc.stateNoResultsTitle
            : feed.filter.mine
            ? loc.reqEmptyMine
            : loc.reqEmpty,
        body: feed.searching || !feed.signedIn ? '' : loc.reqHeroSubtitle,
        actionLabel: canCreate ? loc.reqNew : null,
        onAction: canCreate ? _create : null,
        compact: true,
      ),
    );
  }

  Widget _nextPage(BuildContext context) {
    final (show, loading) = context.select(
      (RequestFeed feed) => (feed.hasMore && feed.error == null, feed.loading),
    );
    if (!show) return const SliverToBoxAdapter();
    return SliverToBoxAdapter(
      child: AppButton.subtle(
        label: AppLocalizations.of(context).reqNextPage,
        onPressed: loading ? null : _feed.more,
        loading: loading,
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
    final reviewing = context.select((RequestFeed feed) => feed.reviewing);
    return Scaffold(
      backgroundColor: context.appColors.background,
      appBar: FluentAppBar(
        showBack: !widget.embedded,
        title: reviewing
            ? loc.reqAdmin
            : MediaQuery.textScalerOf(context).scale(16) > 22
            ? loc.homeRequest
            : loc.reqTitle,
        actions: [
          AppIconButton(
            icon: _searching ? NovaIcons.close : NovaIcons.search,
            tooltip: _searching
                ? MaterialLocalizations.of(context).closeButtonTooltip
                : loc.reqSearchHint,
            onPressed: _toggleSearch,
          ),
          AppIconButton(
            icon: AppIcons.fileAdd,
            filled: true,
            tooltip: loc.reqNew,
            onPressed: _create,
          ),
          const SizedBox(width: AppSpacing.sm),
        ],
      ),
      body: SafeArea(
        top: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 760),
            child: Column(
              children: [
                AppAnimatedSize(
                  duration: AppAnimations.fast,
                  child: _searching
                      ? Padding(
                          padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                          child: AppSearchField(
                            controller: _search,
                            hint: loc.reqSearchHint,
                            autofocus: true,
                            compact: true,
                            margin: const EdgeInsets.symmetric(
                              horizontal: AppSpacing.lg,
                            ),
                            onChanged: _feed.search,
                            onSubmitted: _feed.search,
                          ),
                        )
                      : const SizedBox.shrink(),
                ),
                Expanded(
                  child: RefreshIndicator(
                    onRefresh: _feed.refresh,
                    child: CustomScrollView(
                      controller: _scroll,
                      physics: const AlwaysScrollableScrollPhysics(),
                      keyboardDismissBehavior:
                          ScrollViewKeyboardDismissBehavior.onDrag,
                      slivers: [
                        SliverPadding(
                          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                          sliver: SliverToBoxAdapter(
                            child: Builder(builder: _header),
                          ),
                        ),
                        Consumer<RequestFeed>(builder: _rows),
                        Builder(builder: _nextPage),
                        const SliverToBoxAdapter(
                          child: SizedBox(height: AppSpacing.xxl),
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
    );
  }
}
