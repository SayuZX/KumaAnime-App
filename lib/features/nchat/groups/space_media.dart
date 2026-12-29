import 'package:intl/intl.dart';
import 'package:kumaanime/core/messages/chatService.dart';
import 'package:kumaanime/core/messages/messageModels.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/nchat/chat_info/pages/media_viewer_page.dart';
import 'package:kumaanime/features/nchat/chat_info/pages/shared_media_page.dart';
import 'package:kumaanime/features/nchat/chat_info/widgets/files/file_tile.dart';
import 'package:kumaanime/features/nchat/chat_info/widgets/links/link_preview.dart';
import 'package:kumaanime/features/nchat/chat_info/widgets/media/media_actions.dart';
import 'package:kumaanime/features/nchat/chat_info/widgets/media/media_feed.dart';
import 'package:kumaanime/features/nchat/chat_info/widgets/media/media_grid.dart';
import 'package:kumaanime/features/nchat/chat_info/widgets/media/media_index.dart';
import 'package:kumaanime/features/nchat/chat_room/widgets/voice_notes/voice_notes.dart';
import 'package:kumaanime/features/nchat/forward/forward.dart';
import 'package:kumaanime/features/nchat/forward/forward_models.dart'
    show canForwardMessage;
import 'package:kumaanime/features/nchat/settings/storage/downloads.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatChrome.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatRoutes.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatTokens.dart';
import 'package:material_ui/material_ui.dart';

export 'package:kumaanime/features/nchat/chat_info/widgets/media/media_index.dart'
    show SpaceMediaTab, SpaceAttachment, sharedAttachments;

class SpaceMedia extends StatefulWidget {
  const SpaceMedia({
    super.key,
    required this.room,
    this.onJump,
    this.initialTab = SpaceMediaTab.visuals,
    this.expanded = false,
  });
  final Conversation room;
  final ValueChanged<String>? onJump;
  final SpaceMediaTab initialTab;
  final bool expanded;

  @override
  State<SpaceMedia> createState() => _SpaceMediaState();
}

class _SpaceMediaState extends State<SpaceMedia> {
  late SpaceMediaTab _tab = widget.initialTab;
  late MediaFeed _feed;
  MediaSort _sort = MediaSort.newest;
  MediaPeriod _period = MediaPeriod.month;
  NChatFileKind? _fileKind;
  final _selected = <String, ChatMessage>{};
  final _search = TextEditingController();
  final _scope = Object();
  String _keyword = '';
  DateTime? _through;
  int _columnDelta = 0;
  double _scale = 1;
  bool _working = false;
  int _automaticPages = 0;
  bool _scheduled = false;
  bool get _links =>
      _tab == SpaceMediaTab.links || _tab == SpaceMediaTab.shared;
  bool get _sound => _tab == SpaceMediaTab.voice || _tab == SpaceMediaTab.audio;
  Object _tag(ChatMessage message) => (_scope, message.id);
  AppLocalizations get _loc => AppLocalizations.of(context);

  @override
  void initState() {
    super.initState();
    _start();
  }

  void _start() {
    _feed = MediaFeed(widget.room, _tab, sort: _sort, through: _through)
      ..addListener(_changed);
  }

  @override
  void didUpdateWidget(SpaceMedia oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.room.id != oldWidget.room.id ||
        _feed.uid != ChatService.instance.uid ||
        widget.room.clearedAt[_feed.uid] !=
            oldWidget.room.clearedAt[_feed.uid]) {
      _reset(tab: widget.initialTab);
    }
  }

  @override
  void dispose() {
    _feed.dispose();
    _search.dispose();
    super.dispose();
  }

  void _changed() {
    if (_selected.isNotEmpty) {
      final active = {
        for (final item in _feed.matching(_keyword))
          if (_selected.containsKey(item.message.id))
            item.message.id: item.message,
      };
      _selected
        ..clear()
        ..addAll(active);
    }
    setState(() {});
  }

  void _reset({SpaceMediaTab? tab}) {
    _feed.dispose();
    _pointers.clear();
    if (tab != null) {
      _tab = tab;
      _fileKind = null;
      _sort = MediaSort.newest;
      _search.clear();
      _keyword = '';
      _through = null;
    }
    _automaticPages = 0;
    _selected.clear();
    _start();
    _top();
  }

  void _top() {
    if (!widget.expanded) return;
    final position = Scrollable.maybeOf(context)?.position;
    if (position == null || !position.hasPixels || position.pixels <= 0) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && Scrollable.maybeOf(context)?.position == position)
        position.jumpTo(0);
    });
  }

  void _toggle(SpaceAttachment item) {
    if (_working) return;
    setState(() {
      if (_selected.remove(item.message.id) == null)
        _selected[item.message.id] = item.message;
    });
  }

  Future<void> _chooseDate() async {
    final now = DateTime.now();
    final selected = await showDatePicker(
      context: context,
      initialDate: _through ?? now,
      firstDate: DateTime(1970),
      lastDate: now,
      helpText: _loc.ncmThrough,
    );
    if (!mounted || selected == null) return;
    setState(() {
      _through = selected;
      _sort = MediaSort.newest;
      _reset();
    });
  }

  Future<void> _chooseType() async {
    final kinds = NChatFileKind.values.where((k) => k != NChatFileKind.audio);
    final chosen = await AppBottomSheet.choose<int>(
      context,
      title: _loc.ncmFilter,
      choices: {
        -1: _loc.ncmFiles,
        for (final k in kinds) k.index: k.label(_loc),
      },
      selected: _fileKind?.index ?? -1,
    );
    if (!mounted || chosen == null) return;
    setState(() {
      _fileKind = chosen < 0 ? null : NChatFileKind.values[chosen];
      _automaticPages = 0;
      _top();
    });
  }

  Future<void> _batch(Future<bool> Function(List<ChatMessage>) action) async {
    if (_working || !_feed.current) return;
    final messages = _selected.values.toList()..sort(compareMediaTime);
    setState(() => _working = true);
    try {
      final completed = await action(messages);
      if (completed && mounted) setState(_selected.clear);
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  Future<void> _expand() async {
    final jump = await NChatRoutes.push<String>(
      context,
      Builder(
        builder: (page) => NChatSharedMediaPage(
          room: widget.room,
          initialTab: _tab,
          onJump: (id) => Navigator.of(page).pop(id),
        ),
      ),
    );
    if (mounted && jump != null)
      await jumpToMedia(context, widget.room, jump, widget.onJump);
  }

  List<NChatMenuEntry> _options() {
    final l = _loc;
    return [
      NChatMenuEntry(
        icon: AppIcons.calendar03,
        label: l.ncmThrough,
        onTap: _chooseDate,
      ),
      if (_tab.grid) ...[
        NChatMenuEntry(
          icon: AppIcons.grid,
          label: l.ncmColumns,
          onTap: () async {
            final current = _columns(MediaQuery.sizeOf(context).width);
            final chosen = await AppBottomSheet.choose<int>(
              context,
              title: l.ncmColumns,
              choices: {
                for (var i = 2; i <= 8; i++)
                  i: NumberFormat.decimalPattern(l.localeName).format(i),
              },
              selected: current,
            );
            if (mounted && chosen != null)
              setState(() => _columnDelta += chosen - current);
          },
        ),
        NChatMenuEntry(
          icon: AppIcons.listView,
          label: l.ncmGroupBy,
          onTap: () async {
            final value = await AppBottomSheet.choose<MediaPeriod>(
              context,
              title: l.ncmGroupBy,
              choices: {
                MediaPeriod.day: l.ncmDay,
                MediaPeriod.month: l.ncmMonth,
                MediaPeriod.year: l.ncmYear,
              },
              selected: _period,
            );
            if (mounted && value != null) setState(() => _period = value);
          },
        ),
      ],
      if (_tab == SpaceMediaTab.files)
        NChatMenuEntry(
          icon: AppIcons.file01,
          label: l.ncmFilter,
          onTap: _chooseType,
        ),
      NChatMenuEntry(
        icon: AppIcons.sortByDown01,
        label: l.ncmSort,
        onTap: () async {
          final value = await AppBottomSheet.choose<MediaSort>(
            context,
            title: l.ncmSort,
            choices: {
              MediaSort.newest: l.ncmNewest,
              MediaSort.oldest: l.ncmOldest,
              if (_tab == SpaceMediaTab.files) ...{
                MediaSort.name: l.ncmName,
                MediaSort.size: l.ncmSize,
              },
            },
            selected: _sort,
          );
          if (!mounted || value == null || value == _sort) return;
          setState(() {
            _sort = value;
            _reset();
          });
        },
      ),
      if (!widget.expanded)
        NChatMenuEntry(
          icon: AppIcons.download04,
          label: l.ncmDownloads,
          onTap: () => showNChatDownloads(context, widget.room),
        ),
    ];
  }

  int _columns(double width) =>
      ((width / 118).round() + _columnDelta).clamp(2, 8);

  Widget _toolbar() {
    final l = _loc;
    final colors = context.appColors;
    final selecting = _selected.isNotEmpty;
    return Material(
      color: colors.background,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (!selecting)
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm),
              child: Row(
                children: [
                  for (final tab in SpaceMediaTab.values)
                    Padding(
                      padding: const EdgeInsetsDirectional.only(
                        end: AppSpacing.xs,
                      ),
                      child: FluentChip(
                        label: tab.label(l),
                        selected: tab == _tab,
                        onTap: () {
                          if (tab != _tab) setState(() => _reset(tab: tab));
                        },
                      ),
                    ),
                ],
              ),
            ),
          AnimatedSwitcher(
            duration: MediaQuery.disableAnimationsOf(context)
                ? Duration.zero
                : NChatTokens.fast,
            child: selecting
                ? Row(
                    key: const ValueKey('selection'),
                    children: [
                      AppIconButton(
                        icon: AppIcons.cancel01,
                        tooltip: l.ncCancel,
                        onPressed: _working
                            ? null
                            : () => setState(_selected.clear),
                      ),
                      Expanded(
                        child: Text(
                          l.ncSelected(_selected.length),
                          style: colors.typography.bodyStrong,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      if (_working)
                        const AppLoading()
                      else ...[
                        if (_tab.grid && canSaveNChatMedia)
                          AppIconButton(
                            icon: AppIcons.image01,
                            tooltip: l.ncGallerySave,
                            onPressed: () => _batch((messages) async {
                              await saveMediaBatch(
                                context,
                                widget.room.id,
                                messages,
                              );
                              return true;
                            }),
                          ),
                        if (!_links)
                          AppIconButton(
                            icon: AppIcons.download04,
                            tooltip: l.ncmDownload,
                            onPressed: () {
                              for (final message in _selected.values) {
                                NChatDownloads.instance
                                    .task(widget.room.id, message)
                                    .start();
                              }
                              setState(_selected.clear);
                              showNChatDownloads(context, widget.room);
                            },
                          ),
                        if (_selected.values.every(
                          (m) => canForwardMessage(m, _feed.uid ?? ''),
                        ))
                          AppIconButton(
                            icon: AppIcons.arrowRight02,
                            tooltip: l.ncForward,
                            onPressed: () => _batch(
                              (messages) => showNChatForward(
                                context,
                                conversationId: widget.room.id,
                                messages: messages,
                              ),
                            ),
                          ),
                      ],
                    ],
                  )
                : Row(
                    key: const ValueKey('search'),
                    children: [
                      Expanded(
                        child: AppSearchField(
                          controller: _search,
                          compact: true,
                          hint: _links ? l.ncmSearchLinks : l.ncmSearch,
                          margin: const EdgeInsetsDirectional.fromSTEB(
                            AppSpacing.sm,
                            AppSpacing.xs,
                            0,
                            AppSpacing.xs,
                          ),
                          onChanged: (value) => setState(() {
                            _keyword = value.trim().toLowerCase();
                            _automaticPages = 0;
                            _top();
                          }),
                        ),
                      ),
                      if (!widget.expanded)
                        AppIconButton(
                          icon: AppIcons.fitToScreen,
                          tooltip: l.ncmTitle,
                          onPressed: _expand,
                        ),
                      NChatOverflowMenuButton(
                        icon: AppIcons.filterHorizontal,
                        tooltip: l.ncmFilter,
                        entriesBuilder: _options,
                      ),
                    ],
                  ),
          ),
          if (_through != null || _fileKind != null || _feed.offline)
            Wrap(
              spacing: AppSpacing.sm,
              children: [
                if (_through != null)
                  InputChip(
                    label: Text(
                      DateFormat.yMMMd(l.localeName).format(_through!),
                    ),
                    onDeleted: () => setState(() {
                      _through = null;
                      _reset();
                    }),
                  ),
                if (_fileKind != null)
                  InputChip(
                    label: Text(_fileKind!.label(l)),
                    onDeleted: () => setState(() => _fileKind = null),
                  ),
                if (_feed.offline)
                  Text(l.ncmOffline, style: colors.typography.caption),
              ],
            ),
        ],
      ),
    );
  }

  Future<void> _open(List<SpaceAttachment> all, SpaceAttachment item) =>
      NChatMediaViewer.open(
        context,
        room: widget.room,
        initial: item.message,
        messages: all.map((e) => e.message).toList(growable: false),
        tagFor: _tag,
        profiles: _feed.profiles,
        onJump: widget.onJump,
        onDelete: (message) async {
          final feed = _feed;
          if (await deleteNChatMedia(context, widget.room, message) &&
              mounted &&
              feed == _feed) {
            _feed.remove(message.id);
          }
        },
      );

  Widget _grid(List<SpaceAttachment> items) {
    final groups = <DateTime?, List<SpaceAttachment>>{};
    for (final item in items) {
      (groups[periodOf(item.message, _period)] ??= []).add(item);
    }
    final locale = _loc.localeName;
    final format = switch (_period) {
      MediaPeriod.day => DateFormat.yMMMMd(locale),
      MediaPeriod.month => DateFormat.yMMMM(locale),
      MediaPeriod.year => DateFormat.y(locale),
    };
    final selected = _selected.keys.toSet();
    final count = _columns(MediaQuery.sizeOf(context).width);
    return SliverMainAxisGroup(
      slivers: [
        for (final group in groups.entries) ...[
          if (group.key != null)
            SliverToBoxAdapter(
              child: NChatSectionLabel(
                format.format(group.key!),
                count: group.value.length,
                padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
              ),
            ),
          NChatSharedMediaGrid(
            roomId: widget.room.id,
            items: group.value,
            columns: count,
            onSelect: _toggle,
            selected: selected,
            tag: _tag,
            onPointerDown: _down,
            onPointerMove: _move,
            onPointerEnd: _end,
            onOpen: (item) => _open(items, item),
          ),
        ],
      ],
    );
  }

  Widget _row(SpaceAttachment item) {
    final m = item.message;
    final sender = attachmentSender(m, _feed.profiles);
    final selected = _selected.containsKey(m.id);
    void jump() => jumpToMedia(context, widget.room, m.id, widget.onJump);
    void open() => openNChatLink(context, item.uri, m);
    void toggle() => _toggle(item);
    return Padding(
      key: ValueKey((m.id, item.uri)),
      padding: const EdgeInsets.only(top: AppSpacing.itemTight),
      child: _links
          ? NChatLinkPreview(
              message: m,
              roomId: widget.room.id,
              sender: sender,
              url: item.uri.toString(),
              onLongPress: toggle,
              onTap: _selected.isEmpty ? open : toggle,
              trailing: _selected.isNotEmpty
                  ? AppIcon(
                      selected ? AppIcons.checkmarkCircle01 : AppIcons.circle,
                    )
                  : NChatOverflowMenuButton(
                      entriesBuilder: () => attachmentActions(
                        context,
                        widget.room,
                        item,
                        link: true,
                        jump: jump,
                        select: toggle,
                        open: open,
                        sender: sender,
                      ),
                    ),
            )
          : NChatFileTile(
              room: widget.room,
              message: m,
              sender: sender,
              onJump: jump,
              onSelect: toggle,
              selecting: _selected.isNotEmpty,
              selected: selected,
              child: _sound
                  ? NChatVoiceNoteBubble(
                      message: m,
                      conversationId: widget.room.id,
                      mine: false,
                    )
                  : null,
            ),
    );
  }

  Widget _footer(bool empty) {
    final l = _loc;
    final active = TickerMode.valuesOf(context).enabled;
    return SliverLayoutBuilder(
      builder: (_, constraints) {
        final feed = _feed;
        if (feed.more &&
            !feed.loading &&
            !_scheduled &&
            active &&
            constraints.remainingCacheExtent > 0 &&
            _automaticPages < 4) {
          _scheduled = true;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            _scheduled = false;
            if (!mounted || feed != _feed || !feed.current) return;
            _automaticPages = empty ? _automaticPages + 1 : 0;
            feed.next();
          });
        }
        return SliverToBoxAdapter(
          child: Padding(
            padding: AppSpacing.cardInsets,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (feed.loading)
                  const AppLoading()
                else if (feed.failed) ...[
                  Text(
                    l.ncmLoadFailed,
                    style: context.appColors.typography.caption,
                  ),
                  AppButton.text(
                    label: l.retry,
                    onPressed: () {
                      setState(_reset);
                    },
                  ),
                ] else ...[
                  if (empty)
                    Text(
                      feed.more
                          ? l.ncmRecent
                          : _keyword.isNotEmpty || _fileKind != null
                          ? l.ncShareEmpty
                          : l.ncNoMedia,
                      textAlign: TextAlign.center,
                      style: context.appColors.typography.body,
                    ),
                  if (feed.more)
                    AppButton.text(
                      label: l.loadMore,
                      onPressed: () {
                        _automaticPages = 0;
                        feed.next();
                      },
                    ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final all = _feed.matching(_keyword);
    final items = _fileKind == null
        ? all
        : all
              .where((item) => NChatFileKind.of(item.message) == _fileKind)
              .toList(growable: false);
    Widget sliver = SliverMainAxisGroup(
      slivers: [
        if (widget.expanded)
          PinnedHeaderSliver(child: _toolbar())
        else
          SliverToBoxAdapter(child: _toolbar()),
        if (items.isNotEmpty)
          SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm),
            sliver: _tab.grid
                ? _grid(items)
                : SliverList.builder(
                    itemCount: items.length,
                    itemBuilder: (_, index) => _row(items[index]),
                  ),
          ),
        _footer(items.isEmpty),
      ],
    );
    if (_sound)
      sliver = NChatVoiceQueue(
        conversationId: widget.room.id,
        messages: items.map((e) => e.message).toList(growable: false),
        newestFirst: !_feed.ascending,
        child: sliver,
      );
    return sliver;
  }

  final _pointers = <int, Offset>{};
  void _end(PointerEvent e) => _pointers.remove(e.pointer);
  void _down(PointerDownEvent e) {
    _pointers[e.pointer] = e.position;
    if (_pointers.length == 2)
      _scale = (_pointers.values.first - _pointers.values.last).distance;
  }

  void _move(PointerMoveEvent e) {
    if (!_pointers.containsKey(e.pointer)) return;
    _pointers[e.pointer] = e.position;
    if (_pointers.length != 2) return;
    final next = (_pointers.values.first - _pointers.values.last).distance;
    if (next < 1 || (next - _scale).abs() < AppSpacing.touchTarget) return;
    final count = _columns(MediaQuery.sizeOf(context).width);
    final delta = next > _scale ? -1 : 1;
    _scale = next;
    if (count + delta >= 2 && count + delta <= 8)
      setState(() => _columnDelta += delta);
  }
}
