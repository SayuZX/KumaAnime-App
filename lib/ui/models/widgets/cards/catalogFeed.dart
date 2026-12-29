import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/states/androidStateView.dart';
import 'package:kumaanime/ui/models/providers/catalogController.dart';
import 'package:kumaanime/ui/models/widgets/cards/catalogSpotlight.dart';
import 'package:material_ui/material_ui.dart';

class CatalogFeed<T> extends StatelessWidget {
  const CatalogFeed({
    super.key,
    required this.pages,
    required this.scroll,
    required this.onRefresh,
    required this.onCancel,
    required this.emptyMessage,
    required this.errorMessage,
    required this.hasSpotlight,
    required this.content,
    this.filter,
    this.film = false,
  });

  final CatalogController<T> pages;
  final ScrollController scroll;
  final Future<void> Function() onRefresh;
  final VoidCallback onCancel;
  final String emptyMessage;
  final String Function(Object) errorMessage;
  final bool hasSpotlight;
  final List<Widget> Function(List<T>, String? query) content;
  final Widget? filter;
  final bool film;

  @override
  Widget build(BuildContext context) {
    final palette = context.appColors;
    final loc = AppLocalizations.of(context);
    return SafeArea(
      top: false,
      bottom: false,
      child: RefreshIndicator(
        color: palette.accent,
        backgroundColor: palette.layer,
        onRefresh: onRefresh,
        child: ListenableBuilder(
          listenable: pages,
          builder: (context, _) => CustomScrollView(
            controller: scroll,
            physics: const AlwaysScrollableScrollPhysics(),
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            slivers: [
              if (filter != null && pages.query == null)
                SliverToBoxAdapter(child: filter),
              if (pages.loading) ...[
                if (hasSpotlight && pages.query == null)
                  const SliverToBoxAdapter(child: CatalogSpotlightSkeleton()),
                CatalogSliverSkeleton(film: film),
              ] else if (pages.items.isEmpty)
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: _status(loc),
                )
              else ...[
                ...content(pages.items, pages.query),
                if (film || pages.query == null)
                  SliverToBoxAdapter(child: _footer(loc)),
              ],
              SliverToBoxAdapter(
                child: SizedBox(
                  height: MediaQuery.paddingOf(context).bottom + AppSpacing.xxl,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _status(AppLocalizations loc) {
    if (pages.offline) return AndroidStateView.offline(onAction: onRefresh);
    if (pages.failure case final error?) {
      return AndroidStateView.error(
        onAction: onRefresh,
        body: errorMessage(error),
      );
    }
    if (pages.query == null) return AndroidStateView.empty(body: emptyMessage);
    return AndroidStateView(
      kind: AndroidStateKind.noResults,
      body: emptyMessage,
      actionLabel: loc.langCancel,
      onAction: () async => onCancel(),
    );
  }

  Widget _footer(AppLocalizations loc) {
    if (!pages.hasNextPage) {
      return Padding(
        padding: EdgeInsets.symmetric(vertical: film ? 16 : 22),
        child: Center(
          child: Text(loc.stateEndOfList, style: AppTypography.caption),
        ),
      );
    }
    return ValueListenableBuilder<bool>(
      valueListenable: pages.loadingMore,
      builder: (context, loadingMore, button) => loadingMore
          ? SizedBox(
              height: 48,
              child: Center(child: AppLoading(size: 20, color: AppTokens.accent)),
            )
          : button!,
      child: Center(
        child: TextButton(
          onPressed: pages.loadMore,
          child: Text(loc.showMore, style: AppTypography.bodyStrong),
        ),
      ),
    );
  }
}

class CatalogCardGrid<T> extends StatelessWidget {
  const CatalogCardGrid({
    super.key,
    required this.items,
    required this.card,
    this.offset = 0,
    this.film = false,
  });

  final List<T> items;
  final Widget Function(T) card;
  final int offset;
  final bool film;

  @override
  Widget build(BuildContext context) {
    return SliverPadding(
      padding: EdgeInsets.symmetric(
        horizontal: AppSpacing.gutter(MediaQuery.sizeOf(context).width),
      ),
      sliver: SliverGrid.builder(
        gridDelegate: CatalogGrid(context, film: film),
        itemCount: items.length - offset,
        itemBuilder: (context, i) {
          final child = card(items[i + offset]);
          return i < 6 ? AppEntrance(index: i, child: child) : child;
        },
      ),
    );
  }
}
