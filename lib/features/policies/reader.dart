import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatRoutes.dart';
import 'package:material_ui/material_ui.dart';

import 'catalog.dart';
import 'document.dart';
import 'source.dart';
import 'text.dart';

Future<void> openNovaPolicy(BuildContext context, String slug) =>
    NChatRoutes.push<void>(context, NovaPolicyReader(slug: slug));

class NovaPolicyReader extends StatelessWidget {
  const NovaPolicyReader({super.key, required this.slug});

  final String slug;

  @override
  Widget build(BuildContext context) => Scaffold(
    body: PolicySource(
      builder: (catalog, refresh) {
        final doc = catalog.documents[slug];
        if (doc == null) {
          return Column(
            children: [
              FluentAppBar(title: PolicyText.of(context).unavailable),
              refresh,
            ],
          );
        }
        return _ReadingPane(
          key: ValueKey((slug, catalog.language, doc.current.version)),
          document: doc,
          refresh: refresh,
        );
      },
    ),
  );
}

class _ReadingPane extends StatefulWidget {
  const _ReadingPane({
    super.key,
    required this.document,
    required this.refresh,
  });
  final PolicyDocument document;
  final Widget refresh;

  @override
  State<_ReadingPane> createState() => _ReadingPaneState();
}

class _ReadingPaneState extends State<_ReadingPane> {
  final _scroll = ScrollController(keepScrollOffset: false);
  final _progress = ValueNotifier<double>(0);
  final _contents = GlobalKey();
  late final _anchors = {
    for (final section in widget.document.sections) section.id: GlobalKey(),
  };
  bool _searching = false;
  String _query = '';
  List<String> _results = const [];
  int _index = 0;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_update);
  }

  @override
  void dispose() {
    _scroll.dispose();
    _progress.dispose();
    super.dispose();
  }

  void _update() {
    if (!mounted || !_scroll.hasClients) return;
    final extent = _scroll.position.maxScrollExtent;
    _progress.value = extent <= 0
        ? 1
        : (_scroll.offset / extent).clamp(0.0, 1.0);
  }

  void _jump([GlobalKey? target]) {
    final duration = AppAnimations.disabled(context)
        ? Duration.zero
        : AppAnimations.normal;
    final destination = target?.currentContext;
    if (destination != null) {
      Scrollable.ensureVisible(
        destination,
        duration: duration,
        curve: AppAnimations.curve,
      );
    } else if (duration == Duration.zero) {
      _scroll.jumpTo(0);
    } else {
      _scroll.animateTo(0, duration: duration, curve: AppAnimations.curve);
    }
  }

  void _find(String input) {
    final search = input.trim().toLowerCase();
    final doc = widget.document;
    setState(() {
      _query = search;
      _results = search.isEmpty
          ? const []
          : [
              if (doc.title.toLowerCase().contains(search) ||
                  doc.summary.toLowerCase().contains(search))
                '',
              for (final section in doc.sections)
                if (section.title.toLowerCase().contains(search) ||
                    section.body.toLowerCase().contains(search))
                  section.id,
            ];
      _index = 0;
    });
    if (_results.isNotEmpty) _jump(_anchors[_results.first]);
  }

  void _next(int delta) {
    if (_results.isEmpty) return;
    setState(() => _index = (_index + delta) % _results.length);
    _jump(_anchors[_results[_index]]);
  }

  @override
  Widget build(BuildContext context) {
    final text = PolicyText.of(context);
    final colors = context.appColors;
    final material = MaterialLocalizations.of(context);
    final width = MediaQuery.sizeOf(context).width;
    final compact =
        width <
        AppSpacing.touchTarget * 5 +
            MediaQuery.textScalerOf(context).scale(100);
    return Column(
      children: [
        if (!_searching)
          FluentAppBar(
            title: compact
                ? 'Nova'
                : AppLocalizations.of(context).aiSectionPolicies,
            actions: [
              AppIconButton(
                icon: AppIcons.listView,
                tooltip: text.contents,
                onPressed: () => _jump(_contents),
              ),
              AppIconButton(
                icon: AppIcons.search01,
                tooltip: text.search,
                onPressed: () => setState(() => _searching = true),
              ),
              AppIconButton(
                icon: AppIcons.arrowUp01,
                tooltip: text.top,
                onPressed: _jump,
              ),
            ],
          )
        else
          SafeArea(
            bottom: false,
            child: Padding(
              padding: const EdgeInsets.all(AppSpacing.xs),
              child: Column(
                children: [
                  Row(
                    children: [
                      AppIconButton(
                        icon: AppIcons.arrowLeft01,
                        tooltip: material.closeButtonTooltip,
                        onPressed: () => setState(() {
                          _searching = false;
                          _query = '';
                          _results = const [];
                        }),
                      ),
                      Expanded(
                        child: AppSearchField(
                          hint: text.search,
                          margin: EdgeInsets.zero,
                          autofocus: true,
                          onChanged: _find,
                          debounce: Duration.zero,
                          onSubmitted: (_) => _next(1),
                        ),
                      ),
                    ],
                  ),
                  if (_query.isNotEmpty)
                    Row(
                      children: [
                        const SizedBox(width: AppSpacing.md),
                        Expanded(
                          child: Semantics(
                            liveRegion: true,
                            child: Text(
                              _results.isEmpty
                                  ? AppLocalizations.of(context)
                                        .stateNoResultsTitle
                                  : '${_index + 1} / ${_results.length}',
                              style: colors.typography.bodySub,
                            ),
                          ),
                        ),
                        AppIconButton(
                          icon: AppIcons.arrowUp01,
                          tooltip: material.previousPageTooltip,
                          onPressed: _results.isEmpty ? null : () => _next(-1),
                        ),
                        AppIconButton(
                          icon: AppIcons.arrowDown01,
                          tooltip: material.nextPageTooltip,
                          onPressed: _results.isEmpty ? null : () => _next(1),
                        ),
                      ],
                    ),
                ],
              ),
            ),
          ),
        ValueListenableBuilder<double>(
          valueListenable: _progress,
          builder: (_, value, _) => LinearProgressIndicator(
            value: value,
            color: colors.accent,
            backgroundColor: colors.stroke,
            semanticsLabel: text.progress,
          ),
        ),
        Expanded(
          child: SafeArea(
            top: false,
            child: NotificationListener<ScrollMetricsNotification>(
              onNotification: (notification) {
                if (notification.depth == 0)
                  WidgetsBinding.instance.addPostFrameCallback(
                    (_) => _update(),
                  );
                return false;
              },
              child: SingleChildScrollView(
                controller: _scroll,
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 720),
                    child: Padding(
                      padding: EdgeInsets.symmetric(
                        horizontal: AppSpacing.gutter(
                          MediaQuery.sizeOf(context).width,
                        ),
                        vertical: AppSpacing.xxxl,
                      ),
                      child: PolicyDocumentView(
                        document: widget.document,
                        contents: _contents,
                        anchors: _anchors,
                        query: _query,
                        refresh: widget.refresh,
                        select: (id) => _jump(_anchors[id]),
                        onTop: _jump,
                        onSupport: () => openNovaPolicy(context, 'support'),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
