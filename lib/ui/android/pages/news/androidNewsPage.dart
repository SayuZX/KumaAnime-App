import 'package:material_ui/material_ui.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/core/app/runtimeDatas.dart';
import 'package:kumaanime/core/news/animenews.dart';
import 'package:kumaanime/core/news/kaoriNews.dart';
import 'package:kumaanime/core/news/types.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/shell/androidRoutes.dart';
import 'package:kumaanime/ui/android/states/androidStateView.dart';
import 'package:url_launcher/url_launcher.dart';

class AndroidNewsPage extends StatefulWidget {
  const AndroidNewsPage({super.key});

  @override
  State<AndroidNewsPage> createState() => _AndroidNewsPageState();
}

class _AndroidNewsPageState extends State<AndroidNewsPage> {
  final Map<String, NewsService> _services = {'global': AnimeNews(), 'indo': KaoriNews()};
  late String _selected = (currentUserSettings?.locale ?? 'en') == 'id' ? 'indo' : 'global';
  List<NewsItem> _items = [];
  bool _loaded = false;
  bool _error = false;

  NewsService get _service => _services[_selected]!;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final service = _service;
    setState(() {
      _loaded = false;
      _error = false;
      _items = [];
    });
    try {
      final data = await service.getNewses();
      if (!mounted || service != _service) return;
      setState(() {
        _items = data;
        _loaded = true;
      });
    } catch (_) {
      if (!mounted || service != _service) return;
      setState(() {
        _error = true;
        _loaded = true;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.appColors;
    final loc = AppLocalizations.of(context);
    return Scaffold(
      backgroundColor: palette.background,
      body: RefreshIndicator(
        color: palette.accent,
        backgroundColor: palette.layer,
        onRefresh: _load,
        child: CustomScrollView(
        physics: const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics()),
        slivers: [
          FluentLargeTitleBar(
            title: loc.newsTitle,
            showBack: true,
            bottomHeight: 56,
            bottom: Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: FluentSegmented<String>(
                values: const ['global', 'indo'],
                selected: _selected,
                labelOf: (v) => v == 'global' ? loc.newsSourceGlobal : loc.newsSourceIndo,
                onChanged: (v) {
                  if (v == _selected) return;
                  _selected = v;
                  _load();
                },
              ),
            ),
          ),
          if (!_loaded)
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
              sliver: SliverList.separated(
                itemCount: 6,
                separatorBuilder: (_, __) => const SizedBox(height: 16),
                itemBuilder: (_, i) => ShimmerBox(height: i == 0 ? 288 : 104),
              ),
            )
          else if (_error)
            SliverFillRemaining(hasScrollBody: false, child: AndroidStateView.error(onAction: _load, body: loc.newsLoadError))
          else if (_items.isEmpty)
            const SliverFillRemaining(hasScrollBody: false, child: AndroidStateView.empty())
          else
            SliverPadding(
              padding: EdgeInsets.fromLTRB(16, 8, 16, MediaQuery.paddingOf(context).bottom + 24),
              sliver: SliverList.separated(
                itemCount: _items.length,
                separatorBuilder: (_, __) => Divider(height: 32, color: palette.stroke),
                itemBuilder: (context, i) {
                  final n = _items[i];
                  return _Story(
                    story: n,
                    featured: i == 0,
                    onOpen: () => AndroidRoutes.push(context, AndroidNewsDetailPage(url: n.url, service: _service)),
                  );
                },
              ),
            ),
        ],
        ),
      ),
    );
  }
}

class _Story extends StatelessWidget {
  final NewsItem story;
  final bool featured;
  final VoidCallback onOpen;
  const _Story({required this.story, required this.featured, required this.onOpen});

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
    final wide = box.maxWidth >= 640;
    final stacked = featured && !wide;
    final hasImage = story.image?.isNotEmpty == true;
    final width = stacked ? box.maxWidth : (featured ? box.maxWidth * .48 : wide ? 176.0 : 100.0);
    final text = Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      if (story.category?.isNotEmpty == true) ...[
        Text(story.category!.toUpperCase(), maxLines: 1, overflow: TextOverflow.ellipsis,
          style: context.appColors.typography.caption.copyWith(color: context.appColors.accent, letterSpacing: .8)),
        const SizedBox(height: 8),
      ],
      Text(story.title, maxLines: featured ? 4 : 3, overflow: TextOverflow.ellipsis,
        style: featured ? context.appColors.typography.title : context.appColors.typography.bodyStrong),
      if (wide && story.snippet?.isNotEmpty == true) ...[
        const SizedBox(height: 8),
        Text(story.snippet!, maxLines: 2, overflow: TextOverflow.ellipsis, style: context.appColors.typography.bodySub),
      ],
      const SizedBox(height: 8),
      Text([story.date, story.time].where((s) => s.isNotEmpty).join(' · '), style: context.appColors.typography.caption),
    ]);
    final image = FluentPoster(url: story.image, width: width,
      height: featured ? (width * .56).clamp(160.0, 360.0) : 100, radius: AppRadius.md);
    return AppCard(
      border: false,
      color: Colors.transparent,
      radius: AppRadius.md,
      onTap: onOpen,
      child: !hasImage ? text : stacked
          ? Column(crossAxisAlignment: CrossAxisAlignment.start, children: [image, const SizedBox(height: 16), text])
          : Row(children: [image, const SizedBox(width: 16), Expanded(child: text)]),
    );
  });
}

class AndroidNewsDetailPage extends StatefulWidget {
  final String url;
  final NewsService service;

  const AndroidNewsDetailPage({super.key, required this.url, required this.service});

  @override
  State<AndroidNewsDetailPage> createState() => _AndroidNewsDetailPageState();
}

class _AndroidNewsDetailPageState extends State<AndroidNewsDetailPage> {
  NewsDetailData? _news;
  bool _loaded = false;
  bool _error = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loaded = false;
      _error = false;
    });
    try {
      final res = await widget.service.getDetailedNews(widget.url);
      if (!mounted) return;
      setState(() {
        _news = res;
        _loaded = true;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _error = true;
        _loaded = true;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.appColors;
    final loc = AppLocalizations.of(context);
    return Scaffold(
      backgroundColor: palette.background,
      appBar: FluentAppBar(
        title: loc.newsTitle,
        actions: [
          AppIconButton(
            icon: AppIcons.share01,
            tooltip: loc.readFullArticle,
            onPressed: () => launchUrl(Uri.parse(widget.url), mode: LaunchMode.externalApplication),
          ),
        ],
      ),
      body: !_loaded
          ? KumaShimmer(
              child: ListView(
                padding: const EdgeInsets.all(20),
                children: const [
                  ShimmerBox(height: 200, radius: 16),
                  SizedBox(height: 16),
                  ShimmerBox(height: 22, radius: 6),
                  SizedBox(height: 8),
                  ShimmerBox(height: 22, width: 200, radius: 6),
                  SizedBox(height: 20),
                  ShimmerBox(height: 12, radius: 6),
                  SizedBox(height: 8),
                  ShimmerBox(height: 12, radius: 6),
                  SizedBox(height: 8),
                  ShimmerBox(height: 12, radius: 6),
                ],
              ),
            )
          : _error || _news == null
              ? AndroidStateView.error(onAction: _load, body: loc.newsLoadError)
              : ListView(
                  padding: EdgeInsets.symmetric(horizontal: ((MediaQuery.sizeOf(context).width - 760) / 2).clamp(16.0, double.infinity))
                      .copyWith(top: 8, bottom: MediaQuery.paddingOf(context).bottom + 24),
                  children: [
                    if (_news!.image != null && _news!.image!.isNotEmpty)
                      LayoutBuilder(builder: (context, box) => FluentPoster(
                        url: _news!.image, width: box.maxWidth, height: box.maxWidth * .56, radius: AppRadius.lg,
                      )),
                    const SizedBox(height: 16),
                    Text(_news!.title, style: palette.typography.title),
                    if (_news!.postedOn != null) ...[
                      const SizedBox(height: 6),
                      Text(_news!.postedOn!, style: palette.typography.caption),
                    ],
                    const SizedBox(height: 16),
                    MarkdownBody(
                      data: _news!.body,
                      styleSheet: MarkdownStyleSheet(
                        p: palette.typography.body.copyWith(height: 1.6, color: palette.text),
                        h1: palette.typography.title,
                        h2: palette.typography.subtitle,
                        a: TextStyle(color: palette.accent),
                      ),
                      onTapLink: (text, href, title) {
                        if (href != null) launchUrl(Uri.parse(href), mode: LaunchMode.externalApplication);
                      },
                    ),
                    const SizedBox(height: 20),
                    Text(loc.ndCredits(widget.service.credit), style: palette.typography.caption),
                    const SizedBox(height: 14),
                    AppButton.secondary(
                      label: loc.readFullArticle,
                      icon: AppIcons.globe,
                      expand: true,
                      onPressed: () => launchUrl(Uri.parse(_news!.url), mode: LaunchMode.externalApplication),
                    ),
                  ],
                ),
    );
  }
}
