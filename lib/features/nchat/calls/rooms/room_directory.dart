import 'dart:async';

import 'package:flutter/services.dart';
import 'package:kumaanime/core/design_system/design_system.dart';
import 'package:kumaanime/core/messages/chatService.dart';
import 'package:kumaanime/core/monetization/novaFunctions.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/nchat/calls/pages/call_display.dart';
import 'package:kumaanime/features/nchat/calls/session/call_session_manager.dart';
import 'package:kumaanime/features/nchat/settings/controllers/settings.dart';
import 'package:kumaanime/features/nchat/settings/security/device_protection.dart';
import 'package:kumaanime/features/nchat/settings/security/protection.dart';
import 'package:kumaanime/features/nova_together/presentation/directory/room_invites.dart';
import 'package:kumaanime/features/nova_together/presentation/premium/together_offer.dart';
import 'package:kumaanime/features/nova_together/presentation/watch_together/together_catalog.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatRoutes.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

import 'room_call.dart';
import 'room_editor.dart';
import 'room_page.dart';
import 'room_repository.dart';

class RoomDirectoryPage extends StatefulWidget {
  const RoomDirectoryPage({
    super.key,
    required this.repository,
    this.conversationId,
    this.roomId,
  });
  final RoomRepository repository;
  final String? conversationId, roomId;

  @override
  State<RoomDirectoryPage> createState() => _RoomDirectoryPageState();
}

class _RoomDirectoryPageState extends State<RoomDirectoryPage>
    with WidgetsBindingObserver {
  RoomDirectory? _directory;
  Object? _error;
  String? _subtitle;
  bool _loading = false, _refresh = false, _active = true, _ticker = false;
  late String? _pendingDetails = widget.roomId;
  final _created = <String>{};
  Timer? _timer;
  late String? _convId = widget.conversationId;
  RoomRepository get _repository => widget.repository;

  @override
  void initState() {
    super.initState();
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    _active = lifecycle == null || lifecycle == AppLifecycleState.resumed;
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final tick = TickerMode.valuesOf(context).enabled;
    if (_ticker == tick) return;
    _ticker = tick;
    _schedule();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final active = state == AppLifecycleState.resumed;
    if (_active == active) return;
    _active = active;
    _schedule();
  }

  void _schedule() {
    _timer?.cancel();
    if (!_active || !_ticker) {
      _refresh = false;
      return;
    }
    unawaited(_load(force: true));
    _timer = Timer.periodic(const Duration(seconds: 8), (_) => _load());
  }

  @override
  void dispose() {
    _timer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  Future<void> _load({bool force = false}) async {
    if (!_active || !_ticker) return;
    if (_loading) {
      if (force) _refresh = true;
      return;
    }
    _loading = true;
    if (_error != null) setState(() => _error = null);
    try {
      _convId ??= await _repository.resolve(widget.roomId!);
      if (!mounted || !_active || !_ticker || !_repository.active) return;
      final id = _convId!;
      if (_subtitle == null) unawaited(_title(id));
      final directory = await _repository.list(id);
      if (!mounted) return;
      setState(() {
        _directory = directory;
        _error = null;
      });
      final pending = _pendingDetails;
      if (pending != null &&
          !_refresh &&
          _ticker &&
          _active &&
          !DeviceProtection.instance.locked(chat: true)) {
        _pendingDetails = null;
        final selected = directory.rooms
            .where((room) => room.id == pending)
            .firstOrNull;
        if (selected == null) {
          AppNotification.warning(AppLocalizations.of(context).grClosed);
        } else {
          unawaited(_details(selected));
        }
      }
    } on Exception catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error;
        _directory = null;
      });
      if (!_repository.active ||
          error is NovaMemberException &&
              const {
                'permission-denied',
                'not-found',
                'unauthenticated',
              }.contains(error.code))
        _timer?.cancel();
    } finally {
      _loading = false;
      if (_refresh && mounted) {
        _refresh = false;
        unawaited(_load());
      }
    }
  }

  Future<void> _title(String id) async {
    final nickname = NChatSettings.instance.text('nickname', room: id).trim();
    if (nickname.isNotEmpty) {
      _subtitle = nickname;
      return;
    }
    _subtitle = '';
    final chat = await ChatService.instance.getConversation(id);
    if (!mounted || chat == null || !_repository.active) return;
    final name = chat.kind == 'direct'
        ? (await ChatService.instance.peerInfo(
            chat.otherParticipant(_repository.owner),
          ))['nickname']
        : chat.name;
    if (mounted && _repository.active) setState(() => _subtitle = name ?? '');
  }

  Future<void> _create(RoomMode mode, {bool watch = false}) async {
    var editorRepository = _repository;
    String? watchTitle;
    if (watch && editorRepository.watchSeed == null) {
      final item = await pickTogetherTitle(context);
      if (item == null || !mounted || !_repository.active || _directory == null) return;
      editorRepository = RoomRepository(
        _repository.owner,
        watchSeed: (contentId: item.contentId, unitId: item.unitId),
      );
      watchTitle = String.fromCharCodes(item.title.runes.take(64));
    }
    final directory = _directory;
    if (!_repository.active || directory == null || !directory.canCreate || !directory.enabled) return;
    final created = await NChatRoutes.push<RoomInfo>(
      context,
      NChatLockGate(
        child: RoomEditor(
          repository: editorRepository,
          watchTitle: watchTitle,
          convId: _convId!,
          mode: mode,
          directory: directory,
        ),
      ),
    );
    if (created == null || !mounted || !_repository.active) return;
    _created.add(created.id);
    _pendingDetails = created.id;
    unawaited(_load(force: true));
  }

  Future<void> _details(RoomInfo room) async {
    final directory = _directory;
    if (directory == null || !_repository.active) return;
    final guard = DeviceProtection.instance;
    if (!guard.ready || guard.locked(chat: true)) return;
    final choice = await AppBottomSheet.show<_Choice>(
      context,
      child: ListenableBuilder(
        listenable: guard,
        builder: (_, _) =>
            guard.obscured || !guard.ready || guard.locked(chat: true)
            ? const SizedBox.shrink()
            : _Details(room, directory),
      ),
    );
    if (!mounted ||
        choice == null ||
        !_repository.active ||
        guard.locked(chat: true))
      return;
    final loc = AppLocalizations.of(context);
    try {
      switch (choice.action) {
        case _Action.join:
          final seed = room.together && !_created.contains(room.id) ? _repository.watchSeed : null;
          final sessions = CallSessionManager.instance;
          final active = sessions.current;
          if (active != null &&
              active.group &&
              active.id == room.id &&
              active.minimized) {
            active.restore(Navigator.of(context), watchSeed: seed);
            return;
          }
          final call = RoomCall(
            seed == _repository.watchSeed
                ? _repository
                : RoomRepository(_repository.owner, watchSeed: seed),
            room,
            mic: choice.mic,
            camera: choice.camera,
          );
          if (!call.reserve((_) => RoomPage(call))) {
            call.dispose();
            AppNotification.warning(loc.ncCallBusy);
            return;
          }
          if (room.together) {
            call.lease.watchPage = (seed) => RoomPage(call, watchSeed: seed);
          }
          try {
            await NChatRoutes.push<void>(
              context,
              NChatLockGate(child: RoomPage(call)),
              fullscreenDialog: true,
            );
          } finally {
            if (call.lease.current && !call.lease.minimized)
              await call.lease.leave();
          }
        case _Action.leave:
          final session = CallSessionManager.instance.current;
          if (session != null && session.group && session.id == room.id) {
            await session.leave();
          }
        case _Action.remind:
          await _repository.remind(room.id, !room.reminder);
          if (mounted)
            AppNotification.success(
              room.reminder ? loc.grReminderRemoved : loc.grReminderSet,
            );
        case _Action.close:
          if (!await AppDialog.confirm(
            context,
            title: loc.grClose,
            body: loc.grCloseConfirm,
            danger: true,
            confirmLabel: loc.grClose,
            cancelLabel: loc.ncCancel,
          ))
            return;
          await _repository.close(room.id);
        case _Action.copy:
          await Clipboard.setData(ClipboardData(text: room.link.toString()));
          if (mounted) AppNotification.success(loc.grLinkCopied);
        case _Action.send:
          await sendRoomLink(context, _repository, room);
        case _Action.invite:
          await inviteRoomMembers(context, _repository, room);
        case _Action.share:
          final size = MediaQuery.sizeOf(context);
          await SharePlus.instance.share(
            ShareParams(
              text: room.link.toString(),
              sharePositionOrigin: Rect.fromCenter(
                center: size.center(Offset.zero),
                width: 1,
                height: 1,
              ),
            ),
          );
      }
    } on Exception catch (error) {
      if (mounted) AppNotification.error(roomError(loc, error));
    } finally {
      if (mounted && _repository.active && _active)
        unawaited(_load(force: true));
    }
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final colors = context.appColors;
    final list = _directory;
    final rooms = list?.rooms;
    final error = _error;
    final locked = error != null && requiresTogetherPremium(error);
    return Scaffold(
      backgroundColor: colors.background,
      appBar: FluentAppBar(
        title: list?.together == true || locked
            ? loc.ntEntryTitle : loc.grTitle,
        subtitle: list == null ? null : _subtitle,
      ),
      body: CallsBody(
        child: locked
            ? TogetherOffer(refresh: _schedule)
            : error != null
            ? ListView(
                padding: AppSpacing.cardInsetsRoomy,
                children: [
                  Text(roomError(loc, error), style: colors.typography.body),
                  const SizedBox(height: AppSpacing.lg),
                  AppButton.secondary(
                    label: loc.retry,
                    icon: AppIcons.refresh,
                    onPressed: _schedule,
                  ),
                ],
              )
            : list == null || rooms == null
            ? const Center(child: AppLoading())
            : RefreshIndicator(
                onRefresh: () => _load(force: true),
                child: ListView.builder(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: EdgeInsets.symmetric(
                    horizontal: AppSpacing.gutter(
                      MediaQuery.sizeOf(context).width,
                    ),
                    vertical: AppSpacing.sm,
                  ),
                  itemCount: rooms.length + 1,
                  itemBuilder: (context, index) {
                    if (index == 0) {
                      final canCreate = list.enabled && list.canCreate;
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (canCreate && list.together) ...[
                            AppButton.primary(
                              label: loc.ntEntryWatch,
                              icon: AppIcons.playCircle,
                              expand: true,
                              onPressed: () => _create(RoomMode.link, watch: true),
                            ),
                            const SizedBox(height: AppSpacing.sm),
                          ],
                          if (canCreate)
                          NovaSettingsCard(
                            padding: EdgeInsets.zero,
                            child: Column(
                              children: [
                                for (final (mode, icon, label) in [
                                  (RoomMode.link, AppIcons.link01, list.together ? loc.ntEntryRoom : loc.grNew),
                                  (
                                    RoomMode.schedule,
                                    AppIcons.calendar03,
                                    list.together && _repository.watchSeed != null ? loc.ntEntryParty : loc.grSchedule,
                                  ),
                                  if (list.manage)
                                    (
                                      RoomMode.channel,
                                      AppIcons.headphones,
                                      loc.grNewChannel,
                                    ),
                                ])
                                  ListTile(
                                    leading: AppIcon(
                                      icon,
                                      color: colors.accent,
                                    ),
                                    title: Text(
                                      label,
                                      style: colors.typography.bodyStrong,
                                    ),
                                    onTap: () => _create(mode),
                                  ),
                              ],
                            ),
                          ),
                          if (canCreate && list.together && _repository.watchSeed == null)
                            AppButton.text(
                              label: loc.ntEntryParty,
                              expand: true,
                              icon: AppIcons.calendar03,
                              onPressed: () => _create(RoomMode.schedule, watch: true),
                            ),
                          if (!list.enabled || rooms.isEmpty)
                            Padding(
                              padding: const EdgeInsets.symmetric(
                                vertical: AppSpacing.md,
                              ),
                              child: Text(
                                !list.enabled ? loc.grNoServer : canCreate ? loc.grNoRooms : loc.ncNoCalls,
                                style: colors.typography.bodySub,
                              ),
                            ),
                          const SizedBox(height: AppSpacing.sm),
                        ],
                      );
                    }
                    final room = rooms[index - 1];
                    final upcoming = room.scheduled(list.now);
                    return ListTile(
                      key: ValueKey(room.id),
                      leading: CircleAvatar(
                        backgroundColor: room.count > 0
                            ? colors.successSoft
                            : colors.layerAlt,
                        child: AppIcon(
                          room.watchSeed != null
                              ? AppIcons.playCircle
                              : room.channel
                              ? AppIcons.headphones
                              : room.video
                              ? AppIcons.video01
                              : AppIcons.mic01,
                          color: room.count > 0 ? colors.success : colors.text,
                        ),
                      ),
                      title: Text(
                        room.title,
                        style: colors.typography.bodyStrong,
                      ),
                      subtitle: Text(
                        room.together
                            ? [
                                if (room.private) loc.ntEntryPrivate,
                                if (room.channel) loc.grChannel,
                                if (room.watchSeed != null) loc.ntEntryWatch,
                                if (upcoming)
                                  loc.grStarts(roomDate(context, room.startsAt!))
                                else
                                  room.count >= room.limit ? loc.grFull : room.count > 0 ? loc.ntEntryLive : loc.ntEntryOpen,
                                '${room.count}/${room.limit}',
                              ].join(' · ')
                            : upcoming ? loc.grStarts(roomDate(context, room.startsAt!)) : loc.grCount(room.count),
                      ),
                      trailing: AppIcon(
                        upcoming && room.reminder
                            ? AppIcons.notification03
                            : room.private ? AppIcons.lock : AppIcons.moreHorizontal,
                      ),
                      onTap: () => _details(room),
                    );
                  },
                ),
              ),
      ),
    );
  }
}

enum _Action { join, leave, remind, copy, share, invite, send, close }

typedef _Choice = ({_Action action, bool mic, bool camera});

class _Details extends StatefulWidget {
  const _Details(this.room, this.directory);
  final RoomInfo room;
  final RoomDirectory directory;
  @override
  State<_Details> createState() => _DetailsState();
}

class _DetailsState extends State<_Details> {
  Timer? _timer;
  bool _mic = true;
  late bool _camera = widget.room.video;

  @override
  void initState() {
    super.initState();
    _schedule();
  }

  void _schedule() {
    final room = widget.room;
    final now = widget.directory.now;
    final next = room.scheduled(now) ? room.startsAt : room.expiresAt;
    if (next != null && next.isAfter(now)) {
      _timer = Timer(next.difference(now), () {
        setState(() {});
        _schedule();
      });
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _choose(_Action action) =>
      Navigator.pop(context, (action: action, mic: _mic, camera: _camera));

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final palette = context.appColors;
    final room = widget.room;
    final now = widget.directory.now;
    if (room.expired(now)) return Text(loc.grClosed);
    final early = room.scheduled(now);
    final active = CallSessionManager.instance.current;
    final here = active != null && active.group && active.id == room.id && active.minimized;
    final type = room.watchSeed != null
        ? loc.ntEntryWatch
        : room.channel
        ? loc.grChannel
        : room.video
        ? loc.ncCallVideo
        : loc.ncCallVoice;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          header: true,
          child: Text(room.title, style: palette.typography.title),
        ),
        const SizedBox(height: AppSpacing.sm),
        Text(
          room.together ? '$type · ${room.count}/${room.limit}' : '$type · ${loc.grCount(room.count)}',
          style: palette.typography.bodyStrong,
        ),
        const SizedBox(height: AppSpacing.xs),
        Text(
          room.private ? loc.ntEntryPrivateHint : room.together ? loc.ntEntryMembers : loc.grMemberOnly,
          style: palette.typography.bodySub,
        ),
        if (early) Text(loc.grStarts(roomDate(context, room.startsAt!))),
        if (room.expiresAt case final end?)
          Text(
            loc.grExpires(roomDate(context, end)),
            style: palette.typography.bodySub,
          ),
        const SizedBox(height: AppSpacing.sm),
        if (early)
          AppButton.primary(
            expand: true,
            label: room.reminder ? loc.grReminderOff : loc.grReminder,
            icon: room.reminder
                ? AppIcons.notificationOff01
                : AppIcons.notification03,
            onPressed: () => _choose(_Action.remind),
          )
        else if (here) ...[
          AppButton.primary(
            label: loc.ntEntryReturn,
            icon: AppIcons.headphones,
            onPressed: () => _choose(_Action.join),
          ),
          AppButton.subtleDanger(
            label: loc.grLeave,
            icon: AppIcons.callEnd01,
            onPressed: () => _choose(_Action.leave),
          ),
        ]
        else if (room.together && room.count >= room.limit)
          Text(loc.grFull, style: palette.typography.bodyStrong)
        else if (!widget.directory.enabled)
          Text(loc.grNoServer, style: palette.typography.bodySub)
        else ...[
          SwitchListTile.adaptive(
            contentPadding: EdgeInsets.zero,
            title: Text(loc.grMicStart),
            value: _mic,
            onChanged: (value) => setState(() => _mic = value),
          ),
          if (room.mediaVideo)
            SwitchListTile.adaptive(
              contentPadding: EdgeInsets.zero,
              title: Text(loc.grCameraStart),
              value: _camera,
              onChanged: (value) => setState(() => _camera = value),
            ),
          AppButton.primary(
            label: loc.grJoin,
            icon: _camera ? AppIcons.video01 : AppIcons.call,
            onPressed: () => _choose(_Action.join),
          ),
        ],
        const SizedBox(height: AppSpacing.sm),
        for (final (action, label, icon) in [
          if (room.private && room.host && room.invitees.length < room.limit - 1)
            (_Action.invite, loc.grInvite, AppIcons.userMultiple),
          (_Action.send, loc.grSendLink, AppIcons.sent),
          (_Action.copy, loc.ncCopyLinkAction, AppIcons.copy01),
          (_Action.share, loc.ncShareLinkAction, AppIcons.share01),
          if (room.canClose) (_Action.close, loc.grClose, AppIcons.callEnd01),
        ])
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: AppIcon(
              icon,
              color: action == _Action.close ? palette.danger : palette.text,
            ),
            title: Text(
              label,
              style: action == _Action.close
                  ? TextStyle(color: palette.danger)
                  : null,
            ),
            onTap: () => _choose(action),
          ),
      ],
    );
  }
}
