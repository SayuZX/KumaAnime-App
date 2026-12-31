import 'package:kumaanime/core/design_system/design_system.dart' show NovaCard;
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

import '../admin/admin.dart';
import '../browse/catalog.dart' show unitOrdinal;
import '../browse/presentation.dart';
import '../content.dart';
import '../tracking/tracking.dart';
import 'controller.dart';
import 'page_image.dart';
import 'reading.dart';

String _chapterNumber(AppLocalizations loc, ContentUnit unit) =>
    unitOrdinal(unit) == unit.number
    ? loc.unitTitle(unit, true)
    : loc.cbExtraChapter(unitOrdinal(unit).toString());

String chapterTitle(AppLocalizations loc, ContentUnit unit) =>
    unit.title.isNotEmpty ? unit.title : _chapterNumber(loc, unit);

class ReaderDrawer extends StatefulWidget {
  const ReaderDrawer({super.key, required this.reader, required this.onJump});
  final NovaReaderController reader;
  final ValueChanged<int> onJump;
  @override
  State<ReaderDrawer> createState() => _ReaderDrawerState();
}

class _ReaderDrawerState extends State<ReaderDrawer> {
  String _query = '';
  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final colors = context.appColors;
    final reader = widget.reader;
    final current = reader.active ?? reader.requested;
    final url = current.url.isEmpty ? reader.item.url : current.url;
    final license = current.license.isEmpty
        ? reader.item.license
        : current.license;
    final provider = current.provider.isEmpty
        ? reader.item.provider
        : current.provider;
    final marks = reader.marks.toList()..sort();
    final chapters = _query.isEmpty
        ? reader.chapters
        : reader.chapters
              .where(
                (u) =>
                    u.title.toLowerCase().contains(_query) ||
                    unitOrdinal(u).toString().contains(_query),
              )
              .toList();
    return Drawer(
      backgroundColor: colors.background,
      child: SafeArea(
        child: CustomScrollView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          slivers: [
            SliverPadding(
              padding: AppSpacing.cardInsets,
              sliver: SliverToBoxAdapter(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            reader.item.title,
                            style: colors.typography.subtitle,
                          ),
                        ),
                        AppIconButton(
                          icon: AppIcons.cancel01,
                          tooltip: MaterialLocalizations.of(context)
                              .closeButtonTooltip,
                          onPressed: () => Navigator.pop(context),
                        ),
                      ],
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    NovaCard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            loc.readerInfo,
                            style: colors.typography.bodyStrong,
                          ),
                          if (provider.isNotEmpty)
                            Text(provider, style: colors.typography.body),
                          if (license.isNotEmpty)
                            SelectableText(
                              license,
                              style: colors.typography.bodySub,
                            ),
                          if (url.isNotEmpty)
                            TextButton(
                              onPressed: () => openSource(context, url),
                              child: Text(
                                url,
                                overflow: TextOverflow.ellipsis,
                                maxLines: 2,
                              ),
                            ),
                          if (reader.local && reader.active != null)
                            Text(
                              loc.readerLocal,
                              style: colors.typography.caption,
                            ),
                        ],
                      ),
                    ),
                    if (marks.isNotEmpty) ...[
                      const SizedBox(height: AppSpacing.lg),
                      Text(
                        loc.readerMarks,
                        style: colors.typography.bodyStrong,
                      ),
                      Wrap(
                        spacing: AppSpacing.sm,
                        children: [
                          for (final page in marks)
                            ActionChip(
                              label: Text(loc.readerPage(page)),
                              onPressed: () {
                                Navigator.pop(context);
                                widget.onJump(page - 1);
                              },
                            ),
                        ],
                      ),
                    ],
                    const SizedBox(height: AppSpacing.md),
                    TextField(
                      onChanged: (value) =>
                          setState(() => _query = value.trim().toLowerCase()),
                      decoration: InputDecoration(
                        labelText: loc.readerChapters,
                        prefixIcon: const AppIcon(AppIcons.search01),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            if (chapters.isEmpty && !reader.loadingMore)
              SliverToBoxAdapter(
                child: Padding(
                  padding: AppSpacing.cardInsets,
                  child: Text(
                    reader.nextPage == null ? loc.cbNoUnits : loc.cbNotLoaded,
                    style: colors.typography.bodySub,
                  ),
                ),
              ),
            SliverList.builder(
              itemCount: chapters.length,
              itemBuilder: (context, index) {
                final unit = chapters[index];
                final selected = unit.id == current.id;
                final read = ContentTracking.instance.completed(
                  reader.item.id,
                  unit.id,
                );
                final title = chapterTitle(loc, unit);
                final number = _chapterNumber(loc, unit);
                final page = selected && reader.active != null
                    ? reader.index + 1
                    : ContentTracking.instance.position(reader.item.id, unit.id);
                final total = unit.integer('pageCount');
                final subtitle = [
                  if (number != title) number,
                  if (unit.language.isNotEmpty) unit.language.toUpperCase(),
                  if (read)
                    loc.cbReadDone
                  else if (page > 0)
                    total >= page
                        ? loc.readerProgress(page, total)
                        : loc.cbPage(page),
                ].join(' · ');
                return ListTile(
                  selected: selected,
                  selectedTileColor: colors.accentSoft,
                  title: Text(
                    title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  subtitle: subtitle.isEmpty ? null : Text(subtitle),
                  leading: AppIcon(
                    selected
                        ? AppIcons.bookmark01
                        : read
                        ? AppIcons.checkmarkCircle01
                        : AppIcons.circle,
                    color: selected
                        ? colors.accent
                        : read
                        ? colors.success
                        : colors.textSub,
                  ),
                  onTap: () {
                    Navigator.pop(context);
                    if (!selected) reader.open(unit);
                  },
                );
              },
            ),
            SliverToBoxAdapter(
              child: Column(
                children: [
                  if (reader.nextPage != null)
                    TextButton(
                      onPressed: reader.loadingMore ? null : reader.more,
                      child: reader.loadingMore
                          ? const AppLoading(size: 20)
                          : Text(
                              reader.moreFailed
                                  ? loc.readerRetry
                                  : loc.readerLoadMore,
                            ),
                    ),
                  TextButton.icon(
                    onPressed: () =>
                        reportContent(context, reader.item, unit: current),
                    icon: const AppIcon(AppIcons.flag02),
                    label: Text(loc.cbReport),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class ReaderBar extends StatelessWidget {
  const ReaderBar({
    super.key,
    required this.reader,
    required this.settings,
    required this.hide,
  });
  final NovaReaderController reader;
  final VoidCallback settings, hide;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final colors = context.appColors;
    final marked = reader.marks.contains(reader.index + 1);
    return Material(
      color: colors.background,
      child: SafeArea(
        bottom: false,
        child: Row(
          children: [
            AppIconButton(
              icon: Directionality.of(context) == TextDirection.rtl
                  ? AppIcons.arrowRight01
                  : AppIcons.arrowLeft01,
              tooltip: MaterialLocalizations.of(context).backButtonTooltip,
              onPressed: () => Navigator.maybePop(context),
            ),
            Expanded(
              child: InkWell(
                onTap: reader.error == 'account'
                    ? null
                    : () => Scaffold.of(context).openDrawer(),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(
                    minHeight: AppSpacing.touchTarget,
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        reader.item.title,
                        style: colors.typography.bodyStrong,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      Text(
                        chapterTitle(loc, reader.active ?? reader.requested),
                        style: colors.typography.caption,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
              ),
            ),
            if (reader.active != null) ...[
              AppIconButton(
                icon: marked
                    ? AppIcons.bookmarkCheck01
                    : AppIcons.bookmarkAdd01,
                isSelected: marked,
                color: marked ? colors.accent : null,
                tooltip: marked ? loc.readerRemoveMark : loc.readerBookmark,
                onPressed: () => reader.toggleMark(reader.index + 1),
              ),
              AppIconButton(
                icon: AppIcons.maximize01,
                tooltip: loc.readerFull,
                onPressed: hide,
              ),
            ],
            if (!reader.loading && reader.error != 'account')
              AppIconButton(
                icon: AppIcons.slidersHorizontal,
                tooltip: loc.readerOptions,
                onPressed: settings,
              ),
          ],
        ),
      ),
    );
  }
}

class ReaderFooter extends StatefulWidget {
  const ReaderFooter({
    super.key,
    required this.reader,
    required this.step,
    required this.jump,
    required this.elapsed,
  });
  final NovaReaderController reader;
  final ValueChanged<int> step, jump;
  final ValueNotifier<int> elapsed;
  @override
  State<ReaderFooter> createState() => _ReaderFooterState();
}

class _ReaderFooterState extends State<ReaderFooter> {
  int? _preview;
  @override
  Widget build(BuildContext context) {
    final reader = widget.reader;
    final loc = AppLocalizations.of(context);
    final colors = context.appColors;
    final index = _preview ?? reader.index;
    final reverse = reader.settings.reverse;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (_preview != null)
          Flexible(
            child: NovaCard(
              padding: const EdgeInsets.all(AppSpacing.xs),
              child: SizedBox(
                width: 84,
                height: 118,
                child: PageImage(
                  key: ValueKey(index),
                  url: reader.active!.pages[index],
                  local: reader.local,
                  index: index,
                  crop: false,
                  budget: const ReaderBudget(
                    low: true,
                    quality: ReaderQuality.economical,
                  ),
                  onVisible: null,
                  thumbnail: true,
                ),
              ),
            ),
          ),
        Material(
          color: colors.background,
          child: SafeArea(
            top: false,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Directionality(
                  textDirection: reverse
                      ? TextDirection.rtl
                      : TextDirection.ltr,
                  child: Row(
                    children: [
                      AppIconButton(
                        icon: reverse
                            ? AppIcons.arrowRight01
                            : AppIcons.arrowLeft01,
                        tooltip: loc.readerBack,
                        onPressed: () => widget.step(-1),
                      ),
                      Expanded(
                        child: Slider(
                          min: 0,
                          max: reader.count > 1
                              ? (reader.count - 1).toDouble()
                              : 1,
                          value: index.toDouble(),
                          semanticFormatterCallback: (value) =>
                              loc.readerPage(value.round() + 1),
                          onChanged: reader.count > 1
                              ? (value) =>
                                    setState(() => _preview = value.round())
                              : null,
                          onChangeEnd: (value) {
                            setState(() => _preview = null);
                            widget.jump(value.round());
                          },
                        ),
                      ),
                      AppIconButton(
                        icon: reverse
                            ? AppIcons.arrowLeft01
                            : AppIcons.arrowRight01,
                        tooltip: loc.readerForward,
                        onPressed: () => widget.step(1),
                      ),
                    ],
                  ),
                ),
                Row(
                  children: [
                    AppIconButton(
                      icon: AppIcons.listView,
                      tooltip: loc.readerChapters,
                      onPressed: () => Scaffold.of(context).openDrawer(),
                    ),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            loc.readerProgress(index + 1, reader.count),
                            style: colors.typography.bodyStrong,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          ValueListenableBuilder(
                            valueListenable: widget.elapsed,
                            builder: (context, minutes, _) => Text(
                              loc.readerMinutes(minutes),
                              style: colors.typography.caption,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (reader.local)
                      AppIcon(
                        AppIcons.download01,
                        semanticLabel: loc.readerLocal,
                        color: colors.textSub,
                      ),
                    Row(
                      textDirection: reverse
                          ? TextDirection.rtl
                          : TextDirection.ltr,
                      children: [
                        AppIconButton(
                          icon: reverse ? AppIcons.next : AppIcons.previous,
                          tooltip: loc.readerPrevious,
                          onPressed: reader.previous && !reader.loadingMore
                              ? () => reader.adjacent(-1)
                              : null,
                        ),
                        if (reader.loadingMore)
                          const Padding(
                            padding: AppSpacing.cardInsets,
                            child: AppLoading(size: 24),
                          )
                        else
                          AppIconButton(
                            icon: reader.moreFailed
                                ? AppIcons.refresh
                                : reverse
                                ? AppIcons.previous
                                : AppIcons.next,
                            tooltip: reader.moreFailed
                                ? loc.readerRetry
                                : loc.readerNext,
                            onPressed: reader.next
                                ? () => reader.adjacent(1)
                                : null,
                          ),
                      ],
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
