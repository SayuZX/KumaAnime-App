import 'dart:async';

import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/content/browse/presentation.dart';
import 'package:kumaanime/features/content/content.dart';
import 'package:kumaanime/features/nchat/calls/rooms/room_call.dart';
import 'package:kumaanime/features/nchat/calls/rooms/room_repository.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

import '../../controllers/together_session.dart';
import '../../services/playback_sync_service.dart';
import 'together_catalog.dart';

Future<void> showTogetherLobby(
  BuildContext context,
  RoomCall call,
  WatchSeed? suggestion,
) => AppBottomSheet.show<void>(
  context,
  title: AppLocalizations.of(context).ntWatchTitle,
  scrollable: false,
  heightFactor: .9,
  child: _Lobby(call, suggestion),
);

enum _Tab { room, catalog, queue, history }

class _Lobby extends StatefulWidget {
  const _Lobby(this.call, this.suggestion);
  final RoomCall call;
  final WatchSeed? suggestion;
  @override
  State<_Lobby> createState() => _LobbyState();
}

class _LobbyState extends State<_Lobby> {
  RoomCall get call => widget.call;
  TogetherSession get session => call.together;
  late WatchSeed? _suggestion = widget.suggestion;
  late _Tab _tab = _suggestion == null && !session.available
      ? _Tab.catalog
      : _Tab.room;
  bool _historyFailed = false;
  final _picker = GlobalKey();

  void _pick(TogetherChoice choice) {
    _suggestion = (contentId: choice.contentId, unitId: choice.unitId);
    _tabChanged(_Tab.room);
  }

  void _tabChanged(_Tab tab) {
    setState(() => _tab = tab);
    if (tab == _Tab.history) unawaited(_history());
  }

  Future<void> _history() async {
    final ok = await session.command('history');
    if (mounted) setState(() => _historyFailed = !ok);
  }

  Future<void> _choose(WatchSeed seed, {required bool enqueue}) async {
    if (!await session.choose(seed, enqueue: enqueue) || !mounted) return;
    if (enqueue) {
      _suggestion = null;
      _tabChanged(_Tab.queue);
    } else {
      Navigator.pop(context);
    }
  }

  Future<void> _advance() async {
    if (await session.command('advance') && mounted) {
      session.join();
      Navigator.pop(context);
    }
  }

  Widget _selection(AppLocalizations l, WatchSeed seed) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      BrowseHeading(l.ntWatchSelections),
      _Title(seed, key: ValueKey(seed)),
      if (call.moderator)
        AppButton.primary(
          icon: AppIcons.play,
          label: l.ntWatchStart,
          onPressed: session.busy ? null : () => _choose(seed, enqueue: false),
        ),
      AppButton.secondary(
        icon: AppIcons.add01,
        label: l.ntWatchEnqueue,
        onPressed: session.busy ? null : () => _choose(seed, enqueue: true),
      ),
      const SizedBox(height: AppSpacing.lg),
    ],
  );

  Widget _room(AppLocalizations l) {
    final current = session.state?.current;
    final waiting = !session.prepared || session.busy;
    final roster = [
      (uid: call.signal.repository.owner, name: l.grMe),
      for (final m in call.members) (uid: m.uid, name: m.name),
    ];
    return ListView(
      children: [
        if (_suggestion case final seed? when seed != current?.seed)
          _selection(l, seed),
        if (current == null) ...[
          Text(call.moderator ? l.ntWatchNoSelection : l.ntWatchNoHostChoice),
          AppButton.text(
            label: l.ntWatchCatalog,
            onPressed: () => _tabChanged(_Tab.catalog),
          ),
        ] else ...[
          BrowseHeading(l.ntWatchRoom),
          _Title(current.seed, key: ValueKey(current.seed)),
          if (!session.watching)
            AppButton.primary(
              icon: AppIcons.playCircle,
              label: l.ntWatchJoin,
              onPressed: session.busy
                  ? null
                  : () {
                      session.join();
                      Navigator.pop(context);
                    },
            )
          else if (call.moderator && session.state?.playing == false)
            AppButton.primary(
              label: l.ntWatchCountdown,
              icon: AppIcons.timer01,
              onPressed: waiting
                  ? null
                  : () async {
                      if (await session.play(countdown: 3) && mounted)
                        Navigator.pop(context);
                    },
            )
          else if (!call.moderator)
            Text(l.ntWatchRestricted),
          BrowseHeading(
            '${l.ntWatchReady} · ${session.state!.ready.length}/${roster.length}',
          ),
          for (final member in roster)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: AppIcon(
                session.state!.ready.contains(member.uid)
                    ? AppIcons.checkmarkCircle01
                    : AppIcons.clock01,
              ),
              title: Text(member.name),
              subtitle: Text(
                session.state!.buffering.contains(member.uid)
                    ? l.ntWatchBuffering
                    : session.state!.ready.contains(member.uid)
                    ? l.ntWatchReady
                    : l.ntWatchWaitingMember,
              ),
            ),
          if (call.moderator)
            AppButton.subtleDanger(
              label: l.ntWatchEnd,
              onPressed: session.busy
                  ? null
                  : () async {
                      if (await session.command('end') && mounted)
                        Navigator.pop(context);
                    },
            ),
          if (session.watching)
            AppButton.secondary(
              label: l.ntWatchReturn,
              onPressed: () {
                session.leave();
                Navigator.pop(context);
              },
            ),
        ],
      ],
    );
  }

  Widget _queue(AppLocalizations l, {required bool history}) {
    final entries = history
        ? session.history
        : session.state?.queue ?? const <WatchEntry>[];
    if (history && _historyFailed)
      return Center(
        child: AppButton.secondary(label: l.retry, onPressed: _history),
      );
    if (entries.isEmpty)
      return Center(
        child: Text(history ? l.ntWatchEmptyHistory : l.ntWatchEmptyQueue),
      );
    final advance = !history && call.moderator;
    return ListView.builder(
      itemCount: entries.length + (advance ? 1 : 0),
      itemBuilder: (context, index) {
        if (advance && index == 0)
          return AppButton.primary(
            label: l.ntWatchAdvance,
            icon: AppIcons.next,
            onPressed: session.busy ? null : _advance,
          );
        final entry = entries[index - (advance ? 1 : 0)];
        final payload = {'key': entry.key};
        return Column(
          key: ValueKey((entry.seed, entry.at)),
          children: [
            _Title(entry.seed),
            Row(
              children: [
                if (history) ...[
                  Expanded(
                    child: Text(
                      l.dateTime(DateTime.fromMillisecondsSinceEpoch(entry.at)),
                    ),
                  ),
                  AppIconButton(
                    icon: AppIcons.add01,
                    tooltip: l.ntWatchEnqueue,
                    onPressed: session.busy
                        ? null
                        : () => _choose(entry.seed, enqueue: true),
                  ),
                ] else ...[
                  Expanded(
                    child: TextButton.icon(
                      icon: AppIcon(
                        entry.voted
                            ? AppIcons.checkmarkCircle01
                            : AppIcons.thumbsUp,
                      ),
                      label: Text(
                        '${entry.voted ? l.ntWatchUnvote : l.ntWatchVote} · ${entry.votes}',
                      ),
                      onPressed: session.busy
                          ? null
                          : () => session.command('vote', payload),
                    ),
                  ),
                  if (call.moderator)
                    AppIconButton(
                      icon: AppIcons.delete02,
                      tooltip: l.ncRemoveFromFolder,
                      onPressed: session.busy
                          ? null
                          : () => session.command('remove', payload),
                    ),
                ],
              ],
            ),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    return ListenableBuilder(
      listenable: call,
      builder: (context, _) {
        if (!call.ready) return Center(child: Text(l.grOffline));
        if (session.failure == 'standing_restricted')
          return Center(child: Text(l.standingRestricted));
        if (_tab == _Tab.catalog &&
            MediaQuery.viewInsetsOf(context).bottom > 0) {
          return TogetherCatalog(key: _picker, onSelect: _pick);
        }
        return Column(
          children: [
            BrowseStrip(
              children: [
                for (final entry in {
                  _Tab.room: l.ntWatchRoom,
                  _Tab.catalog: l.ntWatchCatalog,
                  _Tab.queue:
                      '${l.ntWatchQueue} · ${session.state?.queue.length ?? 0}',
                  _Tab.history: l.ntWatchHistory,
                }.entries)
                  ChoiceChip(
                    label: Text(entry.value),
                    selected: _tab == entry.key,
                    onSelected: session.busy
                        ? null
                        : (_) => _tabChanged(entry.key),
                  ),
              ],
            ),
            SizedBox(
              height: 4,
              child: session.busy ? const LinearProgressIndicator() : null,
            ),
            Expanded(
              child: switch (_tab) {
                _Tab.room => _room(l),
                _Tab.catalog => TogetherCatalog(key: _picker, onSelect: _pick),
                _Tab.queue ||
                _Tab.history => _queue(l, history: _tab == _Tab.history),
              },
            ),
          ],
        );
      },
    );
  }
}

class _Title extends StatefulWidget {
  const _Title(this.seed, {super.key});
  final WatchSeed seed;
  @override
  State<_Title> createState() => _TitleState();
}

class _TitleState extends State<_Title> {
  late final _detail = ContentRepository.instance.detail(widget.seed.contentId);
  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: _detail,
    builder: (context, snapshot) {
      final l = AppLocalizations.of(context);
      final item = snapshot.data;
      final unit = item?.units
          .where((e) => e.id == widget.seed.unitId)
          .firstOrNull;
      return ListTile(
        contentPadding: EdgeInsets.zero,
        leading: item != null && item.poster.isNotEmpty
            ? SizedBox(
                width: 42,
                height: 56,
                child: FluentPoster(url: item.poster),
              )
            : const AppIcon(AppIcons.film01),
        title: Text(
          item?.title ??
              (snapshot.hasError ? l.nvpUnavailable : l.ntWatchLoading),
        ),
        subtitle: Text(
          unit == null ? widget.seed.unitId : watchUnitLabel(l, unit),
        ),
      );
    },
  );
}
