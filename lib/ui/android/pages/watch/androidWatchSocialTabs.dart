import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/ui/ui.dart';

import 'package:kumaanime/core/database/database.dart';
import 'package:kumaanime/core/database/handler/handler.dart';
import 'package:kumaanime/core/database/types.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/kit/androidCards.dart';
import 'package:kumaanime/ui/models/bottomSheets/watchSocialSheet.dart';

enum WatchSocialTab { comments, recommended }

class AndroidWatchSocialTabs extends StatefulWidget {
  final int animeId;
  final String title;
  final VoidCallback onDownload;
  final Widget? header;

  const AndroidWatchSocialTabs({
    super.key,
    required this.animeId,
    required this.title,
    required this.onDownload,
    this.header,
  });

  @override
  State<AndroidWatchSocialTabs> createState() => _AndroidWatchSocialTabsState();
}

class _AndroidWatchSocialTabsState extends State<AndroidWatchSocialTabs> {
  WatchSocialTab _tab = WatchSocialTab.comments;
  List<DatabaseRelatedRecommendation>? _recommended;
  bool _loadingRecommended = false;

  String _label(AppLocalizations loc, WatchSocialTab tab) {
    switch (tab) {
      case WatchSocialTab.comments:
        return loc.wssComments;
      case WatchSocialTab.recommended:
        return loc.wssRecommendedForYou;
    }
  }

  HugeIconData _icon(WatchSocialTab tab) {
    switch (tab) {
      case WatchSocialTab.comments:
        return AppIcons.message01;
      case WatchSocialTab.recommended:
        return AppIcons.sparkles;
    }
  }

  Future<void> _loadRecommended() async {
    if (_recommended != null || _loadingRecommended) return;
    if (widget.animeId <= 0) {
      setState(() => _recommended = const []);
      return;
    }
    setState(() => _loadingRecommended = true);
    try {
      final info = await DatabaseHandler(database: Databases.anilist).getAnimeInfo(widget.animeId);
      if (!mounted) return;
      setState(() {
        _recommended = info.recommended;
        _loadingRecommended = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _recommended = const [];
        _loadingRecommended = false;
      });
    }
  }

  void _select(WatchSocialTab tab) {
    setState(() => _tab = tab);
    if (tab == WatchSocialTab.recommended) _loadRecommended();
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final socialKey = socialKeyFor(widget.animeId, widget.title);
    return NestedScrollView(
      headerSliverBuilder: (context, _) => [
        SliverToBoxAdapter(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            if (widget.header != null) widget.header!,
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
              child: WatchTitleDescription(animeId: widget.animeId, title: widget.title),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
              child: WatchActionsBar(
                socialKey: socialKey,
                animeId: widget.animeId,
                title: widget.title,
                onDownload: widget.onDownload,
              ),
            ),
            Divider(color: context.appColors.stroke, height: 1),
            const SizedBox(height: 12),
            FluentSegmented<WatchSocialTab>(
              values: WatchSocialTab.values,
              selected: _tab,
              labelOf: (tab) => _label(loc, tab),
              iconOf: _icon,
              onChanged: _select,
              margin: const EdgeInsets.symmetric(horizontal: 16),
            ),
            const SizedBox(height: 12),
          ]),
        ),
      ],
      body: _tab == WatchSocialTab.comments
          ? WatchCommentsView(socialKey: socialKey, showHeader: false)
          : _recommendedTab(loc),
    );
  }

  Widget _recommendedTab(AppLocalizations loc) {
    if (_loadingRecommended || _recommended == null) {
      return Center(child: AppLoading(color: AppTokens.accent, size: 30));
    }
    final items = _recommended!;
    if (items.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 32),
          child: Text(
            loc.wssNoRecommendations,
            textAlign: TextAlign.center,
            style: AppTypography.caption,
          ),
        ),
      );
    }
    return GridView.builder(
      padding: EdgeInsets.fromLTRB(16, 0, 16, MediaQuery.paddingOf(context).bottom + 16),
      physics: const BouncingScrollPhysics(),
      gridDelegate: CatalogGrid(context, metadata: false, compact: true),
      itemCount: items.length,
      itemBuilder: (context, index) {
        final item = items[index];
        return AndroidPosterCard(
          id: item.id,
          title: pickTitle(item.title),
          cover: item.cover,
          rating: item.rating,
          isAnime: item.type.toLowerCase() == 'anime',
        );
      },
    );
  }
}
