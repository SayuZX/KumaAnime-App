import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:kumaanime/core/database/nova_store.dart';
import 'package:kumaanime/core/messages/callModels.dart';
import 'package:kumaanime/core/messages/chatService.dart';
import 'package:kumaanime/core/messages/nchatModels.dart';
import 'package:kumaanime/core/monetization/novaFunctions.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/nchat/calls/session/call_native.dart';
import 'package:kumaanime/features/nchat/settings/security/device_protection.dart';
import 'package:kumaanime/features/nova_together/presentation/directory/room_invites.dart';
import 'package:kumaanime/features/nova_together/presentation/room_settings/room_settings.dart';
import 'package:kumaanime/features/nova_together/presentation/room_settings/screen_share.dart';
import 'package:kumaanime/features/nova_together/presentation/video_room/room_layout.dart';
import 'package:kumaanime/features/nova_together/presentation/video_room/room_stage.dart';
import 'package:kumaanime/features/nova_together/presentation/voice_room/room_controls.dart';
import 'package:kumaanime/features/nova_together/presentation/voice_room/room_header.dart';
import 'package:kumaanime/features/nova_together/presentation/watch_together/together_stage.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/messages/androidChatRoomPage.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatFontScope.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatTiles.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatTokens.dart';
import 'package:material_ui/material_ui.dart';
import 'package:permission_handler/permission_handler.dart'
    show openAppSettings;
import 'package:wakelock_plus/wakelock_plus.dart';

import 'room_call.dart';
import 'room_downlink.dart';
import 'room_editor.dart';
import 'room_participants.dart';
import 'room_repository.dart';

class RoomPage extends StatefulWidget {
  const RoomPage(this.call, {super.key, this.watchSeed});
  final RoomCall call;
  final WatchSeed? watchSeed;

  @override
  State<RoomPage> createState() => _RoomPageState();
}

class _RoomPageState extends State<RoomPage> with WidgetsBindingObserver {
  RoomCall get _call => widget.call;
  final _layout = RoomLayout();
  final _avatars = <String, String>{};
  final _requested = <String>{};
  final _guard = DeviceProtection.instance;
  bool _sheet = false;
  bool _autoPip = false;
  int? _pipTexture;
  bool _supportsPip = false, _minimized = false;
  bool _current = false;
  bool _seedHandled = false;
  String _wallpaper = 'default';
  late final _cinema = AppTheme.build(AppColors.dark, fontFamily: 'Inter');

  bool get _watching => _call.room.together && _call.together.watching;
  bool get _unlocked =>
      _guard.ready &&
      !_guard.obscured &&
      !_guard.locked(chat: true) &&
      !_guard.locked(chat: false);

  @override
  void initState() {
    super.initState();
    if (!_call.lease.current) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _updated();
      });
      return;
    }
    _call.addListener(_updated);
    _guard.addListener(_protectionChanged);
    WidgetsBinding.instance.addObserver(this);
    _loadAvatars();
    unawaited(releaseMedia(WakelockPlus.enable));
    if (_call.room.mediaVideo) unawaited(_enablePip());
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _minimized) return;
      unawaited(_call.start());
      _openSeed();
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _current = ModalRoute.isCurrentOf(context) ?? true;
    if (_supportsPip && !_minimized) _syncPip();
  }

  void _dismissOverlays(ModalRoute<Object?> route) {
    if (route.isActive && !route.isCurrent) {
      Navigator.of(context).popUntil((entry) => entry == route);
    }
  }

  void _openSeed() {
    if (!_call.ready ||
        !_call.room.together ||
        _seedHandled ||
        _sheet ||
        !_unlocked ||
        !_current)
      return;
    if (widget.watchSeed == null && (_call.together.opened || _watching))
      return;
    final seed =
        widget.watchSeed ??
        _call.signal.repository.watchSeed ??
        (_call.together.available ? null : _call.room.watchSeed);
    _seedHandled = true;
    if (seed == null) return;
    unawaited(_modal(() => _call.together.open(context, _call, seed: seed)));
  }

  void _protectionChanged() {
    if (!mounted || _minimized) return;
    if (!_unlocked) {
      _call.pushToTalk(false);
      final route = ModalRoute.of(context);
      if (route != null) _dismissOverlays(route);
    } else {
      _openSeed();
    }
    _syncPip();
    setState(() {});
  }

  Future<void> _enablePip() async {
    final supports = await CallNative.supportsPip;
    if (!mounted || _minimized || !_call.lease.current || !supports) return;
    setState(() => _supportsPip = true);
    _syncPip();
  }

  int? _videoTexture() {
    if (!Platform.isIOS || !_call.ready) return null;
    RoomMember? primary;
    for (final member in _call.members) {
      if ((!member.sharing && !member.camera) ||
          member.sharePaused ||
          _call.remote(member.feed) == null)
        continue;
      if (member.feed == _layout.primary)
        return _call.remote(member.feed)?.textureId;
      if (primary == null ||
          member.sharing ||
          !primary.sharing && member.speaking)
        primary = member;
    }
    return primary == null ? null : _call.remote(primary.feed)?.textureId;
  }

  void _syncPip() {
    final texture = _videoTexture();
    final enable =
        _supportsPip &&
        _current &&
        !_minimized &&
        !_sheet &&
        _call.ready &&
        !_call.changingVideo &&
        !_call.sharing &&
        !_watching &&
        CallNative.canShowMedia &&
        (Platform.isIOS
            ? texture != null
            : _call.camera ||
                  _call.members.any(
                    (m) => m.camera || m.sharing && !m.sharePaused,
                  ));
    if (_autoPip == enable && (!enable || texture == _pipTexture)) return;
    _autoPip = enable;
    _pipTexture = texture;
    unawaited(CallNative.autoPip(enable, texture: texture));
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) _call.pushToTalk(false);
  }

  void _loadAvatars() {
    List<String>? missing;
    final owner = _call.signal.repository.owner;
    if (_requested.add(owner)) missing = [owner];
    for (final member in _call.members) {
      if (_requested.add(member.uid)) (missing ??= []).add(member.uid);
    }
    final ids = missing;
    if (ids == null) return;
    unawaited(
      ChatService.instance.memberInfos(ids).then((cards) {
        if (!mounted || !_call.signal.repository.active || cards.isEmpty)
          return;
        setState(() {
          for (final card in cards) {
            _avatars[card['uid']!] = card['avatar'] ?? '';
          }
        });
      }),
    );
  }

  void _updated() {
    if (!mounted || _minimized) return;
    _syncPip();
    if (_call.phase == CallPhase.ended) {
      final error = _call.error;
      if (error != null) {
        final loc = AppLocalizations.of(context);
        if (error is NovaMemberException &&
            const {
              'mic_permission',
              'camera_permission',
            }.contains(error.message)) {
          AppNotification.warning(
            roomError(loc, error),
            actionLabel: loc.ncCallOpenSettings,
            onAction: openAppSettings,
          );
        } else {
          AppNotification.error(roomError(loc, error));
        }
      }
      final route = ModalRoute.of(context);
      if (route != null && route.isActive) {
        final navigator = Navigator.of(context);
        _dismissOverlays(route);
        if (route.isCurrent) {
          navigator.pop();
        } else {
          navigator.removeRoute(route);
        }
      }
      return;
    }
    if (_call.ready) {
      _loadAvatars();
      _openSeed();
    }
    setState(() {});
  }

  void _minimize() {
    if (_minimized || !_call.ready) return;
    _minimized = true;
    _syncPip();
    _call.pushToTalk(false);
    _call.visibleFeeds = const [];
    _call.lease.minimize();
    Navigator.pop(context);
  }

  @override
  void dispose() {
    _call.removeListener(_updated);
    _guard.removeListener(_protectionChanged);
    WidgetsBinding.instance.removeObserver(this);
    if (!_minimized && _call.lease.current)
      unawaited(Future.microtask(_call.lease.leave));
    if (_autoPip) unawaited(CallNative.autoPip(false));
    unawaited(releaseMedia(WakelockPlus.disable));
    super.dispose();
  }

  Future<void> _modal(Future<void> Function() work) async {
    if (_sheet || !_call.ready || !_unlocked || _minimized) return;
    _sheet = true;
    _syncPip();
    _call.pushToTalk(false);
    try {
      await work();
    } on NovaMemberException catch (error) {
      if (mounted)
        AppNotification.error(roomError(AppLocalizations.of(context), error));
    } on FirebaseException {
      if (mounted)
        AppNotification.error(AppLocalizations.of(context).msgStartChatFailed);
    } on ChatAccessDenied {
      if (mounted)
        AppNotification.error(AppLocalizations.of(context).grNoAccess);
    } finally {
      _sheet = false;
      if (mounted && !_minimized) {
        _syncPip();
        setState(() {});
      }
    }
  }

  Future<void> _participants() async {
    final loc = AppLocalizations.of(context);
    final result = await AppBottomSheet.show<RoomMenuAction>(
      context,
      title: loc.grParticipants,
      child: RoomParticipants(_call, avatars: _avatars),
    );
    if (!mounted || !_call.ready || result == null || !_unlocked) return;
    if (result == RoomMenuAction.chat) return _chat();
    if (!_call.room.canClose ||
        !await AppDialog.confirm(
          context,
          title: loc.grClose,
          body: loc.grCloseConfirm,
          confirmLabel: loc.grClose,
          cancelLabel: loc.ncCancel,
          danger: true,
        ) ||
        !mounted ||
        !_call.ready ||
        !_unlocked)
      return;
    await _call.signal.repository.close(_call.room.id);
    await _call.lease.leave();
  }

  Future<void> _chat() async {
    final loc = AppLocalizations.of(context);
    final repository = _call.signal.repository;
    final service = ChatService.instance;
    final id = _call.room.convId;
    final room = await service.getConversation(id, throwOnError: true);
    if (!mounted || !_call.ready || !repository.active || !_unlocked) return;
    if (room == null || !room.participants.contains(repository.owner)) {
      AppNotification.warning(loc.grNoAccess);
      return;
    }
    final peer = room.kind == 'direct'
        ? await service.peerInfo(room.otherParticipant(repository.owner))
        : nchatGroupPeer(room);
    if (!mounted || !_call.ready || !repository.active || !_unlocked) return;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      clipBehavior: Clip.antiAlias,
      constraints: const BoxConstraints(maxWidth: 680),
      sheetAnimationStyle:
          NChatTokens.reduceMotion || MediaQuery.disableAnimationsOf(context)
          ? AnimationStyle.noAnimation
          : null,
      builder: (sheet) => FractionallySizedBox(
        heightFactor:
            MediaQuery.viewInsetsOf(sheet).bottom > 0 ||
                MediaQuery.sizeOf(sheet).height < 520
            ? 1
            : .76,
        child: NChatFontScope(
          child: AndroidChatRoomPage(
            conversationId: id,
            peerInfo: peer,
            kind: nchatKindFrom(room.kind),
          ),
        ),
      ),
    );
  }

  Future<void> _invite() async {
    final loc = AppLocalizations.of(context);
    final room = _call.room;
    final repo = _call.signal.repository;
    final action = await AppBottomSheet.show<_Invite>(
      context,
      title: loc.grInvite,
      child: Builder(
        builder: (sheet) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (room.private && room.host)
              AppButton.text(
                label: loc.grInvite,
                icon: AppIcons.userAdd01,
                onPressed: () => Navigator.pop(sheet, _Invite.invite),
              ),
            AppButton.text(
              label: loc.grSendLink,
              icon: AppIcons.sent,
              onPressed: () => Navigator.pop(sheet, _Invite.send),
            ),
            AppButton.text(
              label: loc.ncCopyLinkAction,
              icon: AppIcons.copy01,
              onPressed: () => Navigator.pop(sheet, _Invite.copy),
            ),
          ],
        ),
      ),
    );
    if (action == null ||
        !mounted ||
        !_call.ready ||
        !_unlocked ||
        !repo.active)
      return;
    switch (action) {
      case _Invite.invite:
        await inviteRoomMembers(context, repo, room);
      case _Invite.send:
        await sendRoomLink(context, repo, room);
      case _Invite.copy:
        try {
          await Clipboard.setData(ClipboardData(text: room.link.toString()));
          if (mounted) AppNotification.success(loc.grLinkCopied);
        } on PlatformException {
          if (mounted) AppNotification.error(loc.ncActionFailed);
        }
    }
  }

  Future<void> _audio() async {
    final loc = AppLocalizations.of(context);
    final choice = await AppBottomSheet.choose(
      context,
      title: loc.grAudio,
      selected: _call.output,
      choices: {
        'auto': loc.grAuto,
        'speaker': loc.ncCallSpeaker,
        'earpiece': loc.grPhone,
        'bluetooth': loc.grBluetooth,
        'wired-headset': loc.grHeadset,
      },
    );
    if (choice == null || !mounted || !_call.ready || !_unlocked) return;
    if (!await _call.setOutput(choice) && mounted)
      AppNotification.warning(loc.grOutputMissing);
  }

  Future<void> _perform(Future<bool> Function() operation) async {
    if (!await operation() && mounted && _call.ready)
      AppNotification.error(AppLocalizations.of(context).ncCallUnavailable);
  }

  Future<void> _watch() => _call.together.open(context, _call);
  Future<void> _share() => showTogetherShare(context, _call);

  Future<void> _settings() async {
    final canPip = _autoPip;
    var enterPip = false;
    await _modal(() async {
      final choice = await AppBottomSheet.show<RoomSetting>(
        context,
        title: AppLocalizations.of(context).ntRoomSettings,
        child: RoomSettings(_call, pip: canPip, wallpaper: _wallpaper),
      );
      if (choice == null || !mounted || !_call.ready || !_unlocked) return;
      switch (choice) {
        case RoomSetting.output:
          await _audio();
        case RoomSetting.participants:
          await _participants();
        case RoomSetting.chat:
          await _chat();
        case RoomSetting.invite:
          await _invite();
        case RoomSetting.share:
          await _share();
        case RoomSetting.watch:
          await _watch();
        case RoomSetting.wallpaper:
          await _pickWallpaper();
        case RoomSetting.pip:
          enterPip = true;
      }
    });
    if (enterPip && mounted) {
      await WidgetsBinding.instance.endOfFrame;
      if (mounted && _autoPip) await _perform(CallNative.enterPip);
    }
  }

  Future<void> _pickWallpaper() async {
    final loc = AppLocalizations.of(context);
    final result = await AppBottomSheet.choose(
      context,
      title: loc.ntRoomWallpaper,
      choices: roomWallpapers(loc),
      selected: _wallpaper,
    );
    if (result != null && mounted && _call.ready)
      setState(() => _wallpaper = result);
  }

  void _layoutChanged() {
    _syncPip();
    setState(() {});
  }

  Widget _stage(AppLocalizations loc, bool pip) {
    final call = _call;
    if (!call.ready)
      return Center(child: AppLoading(color: AppColors.dark.accent));
    if (_minimized) return const SizedBox.shrink();
    final members = <RoomMember>[
      ...call.members,
      (
        feed: 0,
        uid: call.signal.repository.owner,
        name: loc.grMe,
        mic: call.mic,
        camera: call.camera,
        sharing: call.sharing,
        speaking: call.speaking,
        sharePaused: call.sharePaused,
        shareQuality: call.shareQuality,
        deafened: call.deafened,
        presence: call.presence,
      ),
    ];
    final spotlight = call.spotlight;
    _layout.update(
      members,
      spotlight != null && spotlight == call.signal.feed ? 0 : spotlight,
    );
    return RoomStage(
      members: members,
      layout: _layout,
      avatars: _avatars,
      renderer: (feed) => feed == 0 ? call.local : call.remote(feed),
      mirror: call.mirror,
      premium: call.room.together,
      pip: pip,
      changed: _layoutChanged,
      visible: (feeds) {
        if (call.room.mediaVideo && !_minimized) call.visibleFeeds = feeds;
      },
    );
  }

  void _back() {
    if (!_call.ready) {
      unawaited(_call.lease.leave());
    } else if (_watching) {
      unawaited(_call.together.player?.controls.setFullscreen(false));
      _minimize();
    } else if (_layout.fullscreen) {
      setState(() => _layout.fullscreen = false);
    } else {
      _minimize();
    }
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    return PopScope(
      canPop: !_call.lease.current,
      onPopInvokedWithResult: (popped, _) {
        if (!popped) _back();
      },
      child: Theme(
        data: _cinema,
        child: ValueListenableBuilder<bool>(
          valueListenable: CallNative.inPip,
          builder: (context, pip, _) {
            if (pip)
              return Material(
                color: Colors.black,
                child: CallNative.canShowMedia && !_watching
                    ? _stage(loc, true)
                    : null,
              );
            if (!_unlocked) return const ColoredBox(color: Colors.black);
            if (_call.ready && _watching && !_minimized) {
              return TogetherStage(
                call: _call,
                avatars: _avatars,
                invite: () => _modal(_invite),
                minimize: _minimize,
                participants: () => _modal(_participants),
                share: () => _modal(_share),
                chat: () => _modal(_chat),
              );
            }
            final stage = _stage(loc, false);
            final fullscreen = _call.ready && _layout.fullscreen;
            final wallpaper = _wallpaper == 'default'
                ? _call.room.wallpaper
                : _wallpaper;
            return Scaffold(
              resizeToAvoidBottomInset: false,
              backgroundColor: Colors.black,
              body: DecoratedBox(
                decoration: roomWallpaper(wallpaper),
                child: SafeArea(
                  child: Column(
                    children: [
                      if (!fullscreen)
                        RoomHeader(
                          call: _call,
                          minimize: _minimize,
                          invite: () => _modal(_invite),
                          participants: () => _modal(_participants),
                          speaker: _layout.speaker && _layout.pin == null,
                          toggleLayout: () {
                            _layout.toggleSpeaker();
                            _layoutChanged();
                          },
                          pip: _autoPip
                              ? () => _perform(CallNative.enterPip)
                              : null,
                        ),
                      if (_call.sharing)
                        Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: AppSpacing.sm,
                          ),
                          child: RoomShareIndicator(
                            call: _call,
                            manage: () => _modal(_share),
                          ),
                        ),
                      Expanded(
                        child: Padding(
                          padding: EdgeInsets.all(
                            fullscreen ? 0 : AppSpacing.sm,
                          ),
                          child: stage,
                        ),
                      ),
                      if (!fullscreen)
                        Padding(
                          padding: const EdgeInsets.all(AppSpacing.sm),
                          child: RoomControls(
                            call: _call,
                            camera: () => _perform(_call.toggleCamera),
                            participants: () => _modal(_participants),
                            chat: () => _modal(_chat),
                            share: () => _modal(_share),
                            watch: () => _modal(_watch),
                            settings: _settings,
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

enum _Invite { invite, send, copy }
