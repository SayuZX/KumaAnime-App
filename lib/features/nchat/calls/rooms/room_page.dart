import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart'
    show RTCVideoRenderer, RTCVideoView, RTCVideoViewObjectFit;
import 'package:kumaanime/core/database/nova_store.dart';
import 'package:kumaanime/core/messages/callModels.dart';
import 'package:kumaanime/core/messages/chatService.dart';
import 'package:kumaanime/core/messages/nchatModels.dart';
import 'package:kumaanime/core/monetization/novaFunctions.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/nchat/calls/session/call_native.dart';
import 'package:kumaanime/features/nchat/calls/session/call_quality.dart';
import 'package:kumaanime/features/nchat/calls/widgets/call_controls.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/messages/androidChatRoomPage.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatRoutes.dart';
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

class RoomPage extends StatefulWidget {
  const RoomPage(this.call, {super.key});
  final RoomCall call;

  @override
  State<RoomPage> createState() => _RoomPageState();
}

class _RoomPageState extends State<RoomPage> with WidgetsBindingObserver {
  RoomCall get _call => widget.call;
  int? _focus;
  int? _ignoredSpotlight;
  int _page = 0;
  bool _sheet = false;
  bool _autoPip = false;
  int? _pipTexture;
  final _avatars = <String, String>{};
  final _requested = <String>{};
  bool _supportsPip = false, _minimized = false;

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
    WidgetsBinding.instance.addObserver(this);
    _loadAvatars();
    unawaited(releaseMedia(WakelockPlus.enable));
    if (_call.room.video) unawaited(_enablePip());
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_call.start());
    });
  }

  Future<void> _enablePip() async {
    final supports = await CallNative.supportsPip;
    if (!mounted || _minimized || !_call.lease.current || !supports) return;
    setState(() => _supportsPip = true);
    _syncPip();
  }

  int? _videoTexture() {
    if (!Platform.isIOS || !_call.ready) return null;
    final target = _focus ?? _call.spotlight;
    RoomMember? primary;
    for (final member in _call.members) {
      if ((!member.sharing && !member.camera) ||
          _call.remote(member.feed) == null)
        continue;
      if (member.feed == target) return _call.remote(member.feed)?.textureId;
      if (primary == null ||
          member.sharing ||
          !primary.sharing && member.speaking) {
        primary = member;
      }
    }
    return primary == null ? null : _call.remote(primary.feed)?.textureId;
  }

  void _syncPip() {
    final texture = _videoTexture();
    final enable =
        _supportsPip &&
        (!Platform.isIOS || texture != null) &&
        !_minimized &&
        !_sheet &&
        _call.ready &&
        !_call.changingVideo &&
        !_call.sharing &&
        CallNative.canShowMedia;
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
    if (_call.spotlight != _ignoredSpotlight) _ignoredSpotlight = null;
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
        if (_sheet && !route.isCurrent)
          navigator.popUntil((entry) => entry == route);
        if (route.isCurrent) {
          navigator.pop();
        } else {
          navigator.removeRoute(route);
        }
      }
      return;
    }
    if (_call.ready) _loadAvatars();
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
    WidgetsBinding.instance.removeObserver(this);
    if (!_minimized && _call.lease.current)
      unawaited(Future.microtask(_call.lease.leave));
    if (_autoPip) unawaited(CallNative.autoPip(false));
    unawaited(releaseMedia(WakelockPlus.disable));
    super.dispose();
  }

  Future<void> _modal(Future<void> Function() work) async {
    if (_sheet || !_call.ready) return;
    _sheet = true;
    _syncPip();
    try {
      await work();
    } finally {
      _sheet = false;
      if (mounted) _syncPip();
    }
  }

  Future<void> _participants() async {
    final loc = AppLocalizations.of(context);
    final result = await AppBottomSheet.show<RoomMenuAction>(
      context,
      title: loc.grParticipants,
      child: RoomParticipants(_call),
    );
    if (!mounted || !_call.ready || result == null) return;
    final repository = _call.signal.repository;
    try {
      if (result == RoomMenuAction.close) {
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
            !_call.ready)
          return;
        await repository.close(_call.room.id);
        await _call.lease.leave();
        return;
      }
      final chat = ChatService.instance;
      final id = _call.room.convId;
      if (chat.activeConversationId == id) return _minimize();
      final room = await chat.getConversation(id);
      if (!mounted || !_call.ready || !repository.active) return;
      if (room == null || !room.participants.contains(repository.owner)) {
        AppNotification.warning(loc.grNoAccess);
        return;
      }
      final peer = room.kind == 'direct'
          ? await chat.peerInfo(room.otherParticipant(repository.owner))
          : nchatGroupPeer(room);
      if (!mounted || !_call.ready || !repository.active) return;
      final navigator = Navigator.of(context);
      _minimize();
      unawaited(
        NChatRoutes.push<void>(
          navigator.overlay!.context,
          AndroidChatRoomPage(
            conversationId: id,
            peerInfo: peer,
            kind: nchatKindFrom(room.kind),
          ),
        ),
      );
    } on NovaMemberException catch (error) {
      if (mounted) AppNotification.error(roomError(loc, error));
    } on FirebaseException {
      if (mounted) AppNotification.error(loc.msgStartChatFailed);
    } on ChatAccessDenied {
      if (mounted) AppNotification.error(loc.grNoAccess);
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
    if (choice == null || !mounted || !_call.ready) return;
    if (!await _call.setOutput(choice) && mounted)
      AppNotification.warning(loc.grOutputMissing);
  }

  Future<void> _perform(Future<bool> Function() operation) async {
    if (!await operation() && mounted && _call.ready) {
      AppNotification.error(AppLocalizations.of(context).ncCallUnavailable);
    }
  }

  Widget _controls(AppLocalizations loc) {
    final call = _call;
    return Padding(
      padding: const EdgeInsets.all(AppSpacing.sm),
      child: Wrap(
        alignment: WrapAlignment.center,
        spacing: AppSpacing.sm,
        runSpacing: AppSpacing.sm,
        children: [
          if (call.ready) ...[
            GestureDetector(
              onLongPressStart: (_) => call.pushToTalk(true),
              onLongPressEnd: (_) => call.pushToTalk(false),
              onLongPressCancel: () => call.pushToTalk(false),
              child: CallAction(
                call.presence.restricted
                    ? loc.grMicRestricted
                    : call.mic
                    ? loc.ncCallMute
                    : '${loc.grUnmute} · ${loc.grHoldToTalk}',
                call.mic ? AppIcons.mic01 : AppIcons.micOff01,
                call.presence.restricted ? null : call.toggleMic,
                selected: !call.mic,
              ),
            ),
            CallAction(loc.grAudio, switch (call.output) {
              'bluetooth' => AppIcons.bluetooth,
              'wired-headset' => AppIcons.headphones,
              'speaker' => AppIcons.volumeHigh,
              _ => AppIcons.volumeLow,
            }, () => _modal(_audio)),
            CallAction(
              loc.grParticipants,
              AppIcons.userMultiple,
              () => _modal(_participants),
            ),
            if (call.room.video && !call.sharing)
              CallAction(
                call.camera ? loc.grStopVideo : loc.grStartVideo,
                call.camera ? AppIcons.video01 : AppIcons.videoOff,
                call.changingVideo ? null : () => _perform(call.toggleCamera),
                selected: !call.camera,
              ),
            if (call.camera)
              CallAction(
                loc.ncCallFlipCamera,
                AppIcons.cameraRotated01,
                call.changingVideo ? null : () => _perform(call.switchCamera),
              ),
            if (call.room.video &&
                Platform.isAndroid &&
                (call.sharing || CallNative.canShowMedia))
              CallAction(
                call.sharing ? loc.grStopPresent : loc.grPresent,
                AppIcons.tv01,
                () => _perform(call.share),
                loading: call.changingVideo,
                selected: call.sharing,
              ),
          ],
          CallAction(
            loc.grLeave,
            AppIcons.callEnd01,
            call.lease.leave,
            fill: context.appColors.danger,
            loading: call.phase == CallPhase.ending,
          ),
        ],
      ),
    );
  }

  Widget _stage(AppLocalizations loc, bool pip) {
    final call = _call;
    if (!call.ready) {
      return Center(child: AppLoading(color: NChatTokens.accent));
    }
    if (_minimized) return const SizedBox.shrink();
    final me = (
      feed: 0,
      uid: call.signal.repository.owner,
      name: loc.grMe,
      mic: call.mic,
      camera: call.camera,
      sharing: call.sharing,
      speaking: false,
      presence: call.presence,
    );
    final members = call.members;
    final spotlight = call.spotlight == _ignoredSpotlight
        ? null
        : call.spotlight;
    final target =
        _focus ??
        (spotlight != null && spotlight == call.signal.feed ? 0 : spotlight);
    final focused = target == null
        ? null
        : target == 0
        ? me
        : members.where((person) => person.feed == target).firstOrNull;
    Widget tile(RoomMember member, {bool full = false}) {
      final self = member == me;
      return _Tile(
        key: ValueKey(member.feed),
        member: member,
        avatar: _avatars[member.uid] ?? '',
        renderer: self ? call.local : call.remote(member.feed),
        mirror: self && call.mirror,
        full: full,
        pip: pip,
        focus: () => setState(() {
          if (full) _ignoredSpotlight = call.spotlight;
          _focus = full ? null : member.feed;
          _page = 0;
          _syncPip();
        }),
      );
    }

    if (pip) {
      final primary =
          focused ??
          members.where((item) => item.sharing).firstOrNull ??
          members.where((item) => item.speaking).firstOrNull ??
          members.firstOrNull ??
          me;
      call.visibleFeeds = [if (primary.feed != 0) primary.feed];
      return tile(primary, full: true);
    }
    if (focused != null) {
      call.visibleFeeds = [if (focused.feed != 0) focused.feed];
      return tile(focused, full: true);
    }
    return LayoutBuilder(
      builder: (context, constraints) {
        final count = members.length + 1;
        final columns = math.min(
          count,
          math.min(4, math.max(1, (constraints.maxWidth / 150).floor())),
        );
        final maxRows = math.max(
          1,
          ((constraints.maxHeight - 48) / 144).floor(),
        );
        final perPage = maxRows * columns;
        final pages = (count / perPage).ceil();
        final page = _page.clamp(0, pages - 1);
        final start = page * perPage;
        final visible = math.min(perPage, count - start);
        final rows = (visible / columns).ceil();
        final height = math.max(
          1.0,
          (constraints.maxHeight -
                  (pages > 1 ? 48 : 0) -
                  (rows - 1) * AppSpacing.sm) /
              rows,
        );
        if (call.room.video) {
          call.visibleFeeds = [
            for (final member in members.skip(start).take(visible)) member.feed,
          ];
        }
        return Column(
          children: [
            Expanded(
              child: GridView.builder(
                itemCount: visible,
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: math.min(visible, columns),
                  crossAxisSpacing: AppSpacing.sm,
                  mainAxisSpacing: AppSpacing.sm,
                  mainAxisExtent: height,
                ),
                itemBuilder: (_, index) => tile(
                  start + index == members.length ? me : members[start + index],
                ),
              ),
            ),
            if (pages > 1)
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  AppIconButton(
                    icon: AppIcons.arrowLeft01,
                    tooltip: MaterialLocalizations.of(context)
                        .previousPageTooltip,
                    onPressed: page > 0
                        ? () => setState(() => _page = page - 1)
                        : null,
                  ),
                  Text('${page + 1} / $pages'),
                  AppIconButton(
                    icon: AppIcons.arrowRight01,
                    tooltip: MaterialLocalizations.of(context).nextPageTooltip,
                    onPressed: page + 1 < pages
                        ? () => setState(() => _page = page + 1)
                        : null,
                  ),
                ],
              ),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final colors = context.appColors;
    final quality = switch (_call.quality) {
      CallQuality.good => loc.directQualityGood,
      CallQuality.fair => loc.directQualityFair,
      CallQuality.poor => loc.directQualityPoor,
      _ => '',
    };
    return PopScope(
      canPop: !_call.lease.current,
      onPopInvokedWithResult: (popped, _) {
        if (popped) return;
        if (_call.ready) {
          _minimize();
        } else {
          unawaited(_call.lease.leave());
        }
      },
      child: ValueListenableBuilder<bool>(
        valueListenable: CallNative.inPip,
        builder: (context, pip, _) {
          if (pip)
            return Material(color: colors.background, child: _stage(loc, true));
          return Scaffold(
            backgroundColor: colors.background,
            appBar: FluentAppBar(
              title: _call.room.title,
              subtitle: _call.ready
                  ? loc.grCount(_call.members.length + 1)
                  : null,
              leading: AppIconButton(
                icon: _call.ready ? AppIcons.arrowDown01 : AppIcons.cancel01,
                tooltip: _call.ready ? loc.grMinimize : loc.ncCancel,
                onPressed: _call.ready ? _minimize : _call.lease.leave,
              ),
              actions: [
                if (_autoPip)
                  AppIconButton(
                    icon: AppIcons.minimize01,
                    tooltip: loc.grPip,
                    onPressed: () => _perform(CallNative.enterPip),
                  ),
                AppIconButton(
                  icon: AppIcons.link01,
                  tooltip: loc.grInvite,
                  onPressed: () async {
                    await Clipboard.setData(
                      ClipboardData(text: _call.room.link.toString()),
                    );
                    if (mounted) AppNotification.success(loc.grLinkCopied);
                  },
                ),
              ],
            ),
            body: SafeArea(
              top: false,
              child: Column(
                children: [
                  DefaultTextStyle(
                    style: colors.typography.bodySub,
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Flexible(child: CallStatusText(_call.lease)),
                        if (_call.ready && quality.isNotEmpty)
                          Flexible(
                            child: Text(
                              ' · $quality',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.all(AppSpacing.sm),
                      child: _stage(loc, false),
                    ),
                  ),
                  _controls(loc),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

class _Tile extends StatelessWidget {
  const _Tile({
    super.key,
    required this.member,
    required this.avatar,
    required this.renderer,
    required this.mirror,
    required this.full,
    required this.pip,
    required this.focus,
  });
  final RoomMember member;
  final String avatar;
  final RTCVideoRenderer? renderer;
  final bool mirror, full, pip;
  final VoidCallback focus;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final loc = AppLocalizations.of(context);
    final video = renderer;
    final status = member.sharing
        ? loc.grSharing
        : !member.mic
        ? loc.grMuted
        : member.speaking
        ? loc.grSpeaking
        : null;
    final visible =
        video?.textureId != null && (member.camera || member.sharing);
    final radius = BorderRadius.circular(pip ? 0 : AppRadius.lg);
    return RepaintBoundary(
      child: Semantics(
        button: !pip,
        label: [
          member.name,
          ?status,
          if (member.presence.hand) loc.grHandRaised,
          if (member.presence.reaction case final reaction?)
            roomReaction(reaction, loc).$2,
          if (!pip) full ? loc.grShowAll : loc.grFocus(member.name),
        ].join(', '),
        onTap: pip ? null : focus,
        excludeSemantics: true,
        child: Material(
          color: colors.layerAlt,
          borderRadius: radius,
          clipBehavior: Clip.antiAlias,
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (video != null && visible)
                RTCVideoView(
                  video,
                  mirror: mirror,
                  objectFit: member.sharing || full
                      ? RTCVideoViewObjectFit.RTCVideoViewObjectFitContain
                      : RTCVideoViewObjectFit.RTCVideoViewObjectFitCover,
                )
              else
                Center(
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: AppSpacing.xxxl),
                    child: FluentAvatar(
                      avatar: avatar,
                      name: member.name,
                      size: pip ? 36 : 56,
                      inChat: true,
                    ),
                  ),
                ),
              if (!pip &&
                  (member.presence.hand || member.presence.reaction != null))
                Align(
                  alignment: AlignmentDirectional.topEnd,
                  child: Container(
                    margin: const EdgeInsets.all(AppSpacing.sm),
                    padding: const EdgeInsets.all(AppSpacing.sm),
                    decoration: BoxDecoration(
                      color: colors.sheet,
                      borderRadius: BorderRadius.circular(AppRadius.sm),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (member.presence.hand)
                          AppIcon(AppIcons.arrowUp01, color: colors.accent),
                        if (member.presence.reaction case final reaction?)
                          AppIcon(
                            roomReaction(reaction, loc).$1,
                            color: colors.accent,
                          ),
                      ],
                    ),
                  ),
                ),
              if (!pip || !visible)
                Align(
                  alignment: AlignmentDirectional.bottomStart,
                  child: Container(
                    margin: const EdgeInsets.all(AppSpacing.sm),
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.sm,
                      vertical: AppSpacing.xs,
                    ),
                    decoration: BoxDecoration(
                      color: colors.sheet,
                      borderRadius: BorderRadius.circular(AppRadius.sm),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        AppIcon(
                          !member.mic
                              ? AppIcons.micOff01
                              : member.sharing
                              ? AppIcons.tv01
                              : AppIcons.mic01,
                          size: AppIconSize.sm,
                          color: member.speaking ? colors.success : colors.text,
                        ),
                        const SizedBox(width: AppSpacing.xs),
                        Flexible(
                          child: Text(
                            member.name,
                            style: colors.typography.bodyStrong,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              if (!pip)
                AnimatedContainer(
                  duration: NChatTokens.fast,
                  decoration: BoxDecoration(
                    borderRadius: radius,
                    border: Border.all(
                      width: 2,
                      color: member.speaking ? colors.success : colors.stroke,
                    ),
                  ),
                  child: Material(
                    color: Colors.transparent,
                    child: InkWell(onTap: focus),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
