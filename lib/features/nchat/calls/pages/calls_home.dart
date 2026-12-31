import 'dart:async';

import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/nchat/calls/rooms/call_rooms.dart';
import 'package:kumaanime/features/nchat/settings/nchat_settings.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatInbox.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatRoutes.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatTiles.dart';
import 'package:kumaanime/ui/android/states/androidStateView.dart';
import 'package:material_ui/material_ui.dart';

import '../history/call_history.dart';
import '../history/call_record.dart';
import 'call_actions.dart';
import 'call_account_route.dart';
import 'call_details.dart';
import 'call_display.dart';
import 'new_call.dart';

class CallsHome extends StatefulWidget {
  const CallsHome({super.key, required this.owner});
  final String owner;

  @override
  State<CallsHome> createState() => _CallsHomeState();
}

class _CallsHomeState extends State<CallsHome> {
  late final _history = CallHistory(widget.owner);
  late final _actions = CallActions(widget.owner);
  late CallDisplay _display;
  final _scroll = ScrollController();
  HistoryFilter _filter = HistoryFilter.all;
  String _query = '';
  final _selected = <String>{};
  final _expanded = <String>{};
  bool _removing = false;

  void _toggle(List<CallRecord> rows) {
    if (_removing || rows.first.live) return;
    setState(() {
      final remove = rows.every((row) => _selected.contains(row.key));
      for (final row in rows) {
        if (remove) {
          _selected.remove(row.key);
        } else {
          _selected.add(row.key);
        }
      }
    });
  }

  Future<void> _remove() async {
    if (_removing || _selected.isEmpty) return;
    final loc = _display.loc;
    if (!await AppDialog.confirm(
          context,
          title: loc.chHistoryRemove,
          body: loc.chHistoryRemoveBody,
          danger: true,
          confirmLabel: loc.ncDelete,
          cancelLabel: loc.ncCancel,
        ) ||
        !mounted)
      return;
    setState(() => _removing = true);
    final removed = await _history.remove(_selected);
    if (!mounted) return;
    setState(() {
      _removing = false;
      if (removed) _selected.clear();
    });
    if (!removed) AppNotification.error(loc.ncActionFailed);
  }

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_nearEnd);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _display = CallDisplay(
      AppLocalizations.of(context),
      use24Hours: MediaQuery.alwaysUse24HourFormatOf(context),
    );
  }

  void _nearEnd() {
    if (_scroll.position.extentAfter < 320 &&
        _scroll.position.pixels > 0 &&
        !_history.pageFailed &&
        !_history.stale &&
        !_history.saveData) {
      unawaited(_history.loadMore());
    }
  }

  @override
  void dispose() {
    _scroll.dispose();
    _actions.dispose();
    _history.dispose();
    super.dispose();
  }

  Future<void> _read([CallRecord? row]) async {
    if (_history.saving || (row != null && !_history.unread(row))) return;
    final ok = await _history.markRead(row);
    if (mounted && !ok && _history.valid)
      AppNotification.error(_display.loc.ncActionFailed);
  }

  void _details(CallRecord row) {
    unawaited(_read(row));
    NChatRoutes.push(
      context,
      CallAccountRoute(
        owner: widget.owner,
        child: CallDetails(history: _history, recordKey: row.key),
      ),
    );
  }

  void _call(CallRecord row) {
    if (row.group) {
      _actions.room(context, row);
      return;
    }
    unawaited(_read(row));
    unawaited(
      _actions.start(
        context,
        _history.card(row),
        row.type,
        conversationId: row.conversationId,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final loc = _display.loc;
    if (!_history.valid) {
      return Scaffold(
        appBar: FluentAppBar(title: loc.chHistoryTitle),
        body: AndroidStateView.empty(
          title: loc.chHistorySignIn,
          scrollable: true,
        ),
      );
    }
    final selecting = _selected.isNotEmpty;
    return PopScope(
      canPop: !selecting,
      onPopInvokedWithResult: (popped, _) {
        if (!popped && !_removing) setState(_selected.clear);
      },
      child: Scaffold(
        backgroundColor: context.appColors.background,
        appBar: FluentAppBar(
          leading: selecting
              ? AppIconButton(
                  icon: AppIcons.cancel01,
                  tooltip: loc.ncCancel,
                  onPressed: _removing ? null : () => setState(_selected.clear),
                )
              : null,
          title: selecting
              ? loc.ncSelected(_selected.length)
              : loc.chHistoryTitle,
          actions: selecting
              ? [
                  AppIconButton(
                    icon: AppIcons.delete02,
                    tooltip: loc.ncDelete,
                    onPressed: _removing ? null : _remove,
                  ),
                ]
              : [
                  ListenableBuilder(
                    listenable: _history,
                    builder: (context, _) => _history.unreadCount == 0
                        ? const SizedBox.shrink()
                        : AppIconButton(
                            icon: AppIcons.tickDouble01,
                            tooltip: loc.chHistoryReadAll,
                            onPressed: _history.saving ? null : () => _read(),
                          ),
                  ),
                  AppIconButton(
                    icon: AppIcons.settings01,
                    tooltip: loc.chHistorySettings,
                    onPressed: () =>
                        NChatRoutes.push(context, const NChatVoiceVideoPage()),
                  ),
                ],
        ),
        body: CallsBody(
          child: ListenableBuilder(
            listenable: _history,
            builder: (context, _) {
              final rows = groupCalls(_history.filter(_filter, _query))
                  .toList(growable: false);
              final today = DateTime.now();
              return CustomScrollView(
                controller: _scroll,
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                slivers: [
                  SliverToBoxAdapter(child: _tools(context)),
                  if (_history.stale)
                    SliverToBoxAdapter(
                      child: AppButton.subtle(
                        label: loc.chHistoryRetry,
                        onPressed: _history.retry,
                      ),
                    ),
                  if (_history.loading)
                    const SliverToBoxAdapter(child: NChatInboxSkeleton())
                  else if (rows.isEmpty && !_history.stale)
                    SliverToBoxAdapter(
                      child: AndroidStateView.empty(
                        compact: true,
                        title: _filter == HistoryFilter.all && _query.isEmpty
                            ? loc.ncNoCalls
                            : loc.ncNoResults,
                      ),
                    )
                  else
                    SliverList.builder(
                      itemCount: rows.length,
                      itemBuilder: (context, index) {
                        final group = rows[index];
                        final row = group.first;
                        final start =
                            index == 0 ||
                            !DateUtils.isSameDay(
                              rows[index - 1].first.created?.toLocal(),
                              row.created?.toLocal(),
                            );
                        return Column(
                          key: ValueKey(row.key),
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (start)
                              CallSection(_display.section(row.created, today)),
                            if (_expanded.contains(row.key) &&
                                group.length > 1) ...[
                              AppButton.text(
                                label: loc.showLess,
                                icon: AppIcons.arrowUp01,
                                onPressed: () =>
                                    setState(() => _expanded.remove(row.key)),
                              ),
                              for (final call in group) _row(context, [call]),
                            ] else
                              _row(context, group),
                          ],
                        );
                      },
                    ),
                  if (_history.canLoadMore)
                    SliverToBoxAdapter(
                      child: AppButton.subtle(
                        loading: _history.paging,
                        label: _history.pageFailed ? loc.retry : loc.loadMore,
                        onPressed: _history.loadMore,
                      ),
                    ),
                  const SliverToBoxAdapter(
                    child: SizedBox(height: AppSpacing.lg),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _tools(BuildContext context) {
    final loc = _display.loc;
    final unread = _history.unreadCount;
    final gutter = AppSpacing.gutter(MediaQuery.sizeOf(context).width);
    return Padding(
      padding: EdgeInsets.symmetric(
        horizontal: gutter,
        vertical: AppSpacing.xs,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AppSearchField(
            compact: true,
            margin: EdgeInsets.zero,
            hint: loc.chHistorySearch,
            debounce: Duration.zero,
            onChanged: (value) => setState(() => _query = value.trim()),
          ),
          const SizedBox(height: AppSpacing.md),
          LayoutBuilder(
            builder: (context, box) {
              final scale = MediaQuery.textScalerOf(context).scale(14);
              final stacked = box.maxWidth < 24 * scale;
              final width = stacked
                  ? box.maxWidth
                  : (box.maxWidth - AppSpacing.sm) / 2;
              final actions = [
                AppButton.primary(
                  expand: true,
                  label: loc.chHistoryNew,
                  icon: AppIcons.call,
                  onPressed: () => NChatRoutes.push(
                    context,
                    CallAccountRoute(
                      owner: widget.owner,
                      child: NewCall(history: _history),
                    ),
                  ),
                ),
                AppButton.secondary(
                  expand: true,
                  label: loc.chHistoryRooms,
                  icon: AppIcons.userGroup,
                  onPressed: () => CallRooms.open(context),
                ),
              ];
              return Wrap(
                spacing: AppSpacing.sm,
                runSpacing: AppSpacing.sm,
                children: [
                  for (final action in actions)
                    SizedBox(width: width, child: action),
                ],
              );
            },
          ),
          const SizedBox(height: AppSpacing.md),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final kind in HistoryFilter.values)
                  Padding(
                    padding: const EdgeInsetsDirectional.only(
                      end: AppSpacing.sm,
                    ),
                    child: FluentChip(
                      label: kind == HistoryFilter.missed && unread != 0
                          ? loc.chHistoryUnread(unread)
                          : _display.filter(kind),
                      selected: _filter == kind,
                      onTap: () => setState(() => _filter = kind),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _row(BuildContext context, List<CallRecord> group) {
    final row = group.first;
    final selecting = _selected.isNotEmpty;
    final selected = group.every((call) => _selected.contains(call.key));
    final loc = _display.loc;
    final colors = context.appColors;
    final card = _history.card(row);
    final name = _history.name(
      row,
      row.group ? loc.chHistoryGroup : loc.chHistoryUnknown,
    );
    final unread = group.any(_history.unread);
    final time = row.created;
    final duration = row.duration();
    final canCall = row.group
        ? row.roomId.isNotEmpty
        : callablePeer(widget.owner, row.peer) && !row.live;
    final subtitle = [
      if (row.missed)
        _display.status(row)
      else ...[
        _display.direction(row),
        if (duration != null)
          _display.duration(duration)
        else
          _display.status(row),
      ],
      if (time != null) _display.time(time),
    ].join(' · ');
    final color = row.missed ? colors.danger : colors.textSub;
    return NChatInboxRow(
      avatar: CallAvatar(
        name: name,
        card: card,
        history: _history,
        group: row.group,
      ),
      avatarSize: 44,
      selected: selected,
      onLongPressAt: row.live ? null : (_) => _toggle(group),
      onTap: () {
        if (selecting) {
          _toggle(group);
        } else if (group.length > 1) {
          setState(() => _expanded.add(row.key));
        } else {
          _details(row);
        }
      },
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: NChatInboxName(
                        uid: _history.decorations && !row.group ? row.peer : null,
                        child: Text(
                          name,
                          style: colors.typography.bodyStrong,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ),
                    if (group.length > 1)
                      Text(
                        ' (${group.length})',
                        style: colors.typography.bodySub,
                      ),
                    if (_history.favorite(row.conversationId))
                      Padding(
                        padding: const EdgeInsetsDirectional.only(
                          start: AppSpacing.xs,
                        ),
                        child: AppIcon(
                          AppIcons.star,
                          color: colors.accent,
                          size: AppIconSize.sm,
                          semanticLabel: loc.chHistoryFavorite,
                        ),
                      ),
                    if (unread)
                      Padding(
                        padding: const EdgeInsetsDirectional.only(
                          start: AppSpacing.sm,
                        ),
                        child: Semantics(
                          label: loc.chHistoryUnseen,
                          child: SizedBox.square(
                            dimension: AppSpacing.sm,
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: colors.danger,
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: AppSpacing.xs),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    AppIcon(
                      row.video ? AppIcons.video01 : AppIcons.call,
                      size: AppIconSize.sm,
                      color: color,
                      semanticLabel: row.video
                          ? loc.ncCallVideo
                          : loc.ncCallVoice,
                    ),
                    const SizedBox(width: AppSpacing.xs),
                    Expanded(
                      child: Text(
                        subtitle,
                        style: colors.typography.caption.copyWith(
                          color: color,
                          fontWeight: unread ? FontWeight.w700 : null,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          if (selecting && !row.live)
            Checkbox(
              value: selected,
              onChanged: _removing ? null : (_) => _toggle(group),
            )
          else if (canCall && !selecting) ...[
            const SizedBox(width: AppSpacing.sm),
            ValueListenableBuilder<String?>(
              valueListenable: _actions,
              builder: (context, busy, _) => busy == row.peer && !row.group
                  ? const SizedBox.square(
                      dimension: AppSpacing.touchTarget,
                      child: Center(child: AppLoading(size: AppIconSize.md)),
                    )
                  : AppIconButton(
                      icon: row.group
                          ? AppIcons.userGroup
                          : row.video
                          ? AppIcons.video01
                          : AppIcons.call02,
                      tooltip: row.group
                          ? loc.chHistoryOpenRoom
                          : row.video
                          ? loc.ncCallVideo
                          : loc.ncCallVoice,
                      color: colors.accent,
                      onPressed: busy == null ? () => _call(row) : null,
                    ),
            ),
          ],
        ],
      ),
    );
  }
}
