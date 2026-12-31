import 'dart:async';
import 'dart:io';

import 'package:kumaanime/core/messages/callModels.dart';
import 'package:kumaanime/core/messages/callService.dart';
import 'package:kumaanime/core/messages/chatService.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/nchat/calls/pages/call_actions.dart';
import 'package:kumaanime/features/nchat/calls/rooms/call_rooms.dart';
import 'package:kumaanime/features/nchat/calls/session/call_native.dart';
import 'package:kumaanime/features/nchat/calls/widgets/call_controls.dart';
import 'package:kumaanime/features/nchat/calls/widgets/call_stage.dart';
import 'package:kumaanime/features/nchat/performance/performance.dart';
import 'package:kumaanime/features/nova_together/presentation/premium/together_offer.dart';
import 'package:kumaanime/features/nova_together/presentation/room_settings/screen_share.dart';
import 'package:kumaanime/features/nova_together/services/screen_share_service.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/messages/androidChatRoomPage.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatRoutes.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatTokens.dart';
import 'package:material_ui/material_ui.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

enum _More { chat, mirror, video, room, share, pause }

class AndroidCallPage extends StatefulWidget {
  const AndroidCallPage({super.key, required this.controller});
  final CallController controller;
  @override
  State<AndroidCallPage> createState() => _AndroidCallPageState();
}

class _AndroidCallPageState extends State<AndroidCallPage> {
  CallController get call => widget.controller;
  late final _updates = Listenable.merge([call, CallNative.inPip]);
  Timer? _endTimer;
  Timer? _hideTimer;
  bool _visible = true;
  bool _leaving = false;
  bool _supportsPip = false;
  bool _autoPip = false;
  int? _pipTexture;
  bool _sheet = false;
  bool _released = false;
  bool get _retry =>
      call.isCaller &&
      const {
        CallEndReason.busy,
        CallEndReason.declined,
        CallEndReason.missed,
        CallEndReason.failed,
      }.contains(call.endReason);
  bool get _immersive =>
      call.phase == CallPhase.ongoing && call.remoteVideoOn && !call.sharing;

  @override
  void initState() {
    super.initState();
    call.addListener(_changed);
    unawaited(WakelockPlus.enable());
    unawaited(CallNative.utils('setCallMode', {'active': true}));
    if (call.video) {
      unawaited(
        CallNative.supportsPip.then((supported) {
          if (mounted && !_leaving && supported) {
            setState(() => _supportsPip = true);
            _syncPip();
          }
        }),
      );
    }
    _changed();
  }

  @override
  void dispose() {
    _hideTimer?.cancel();
    _endTimer?.cancel();
    call.removeListener(_changed);
    if (!_leaving) {
      _clearMode();
      if (call.lease.current && !call.lease.minimized) unawaited(call.hangUp());
    }
    super.dispose();
  }

  void _clearMode() {
    if (_released) return;
    _released = true;
    if (_autoPip) unawaited(CallNative.autoPip(false));
    unawaited(CallNative.utils('setCallMode', {'active': false}));
    unawaited(WakelockPlus.disable());
  }

  void _syncPip() {
    final texture = Platform.isIOS && call.remoteVideoOn
        ? call.remoteRenderer.textureId
        : null;
    final enable =
        _supportsPip &&
        CallNative.canShowMedia &&
        (!Platform.isIOS || texture != null) &&
        !_sheet &&
        !call.changingVideo &&
        !call.sharing &&
        (call.phase == CallPhase.ongoing ||
            call.phase == CallPhase.reconnecting);
    if (enable == _autoPip && (!enable || _pipTexture == texture)) return;
    _autoPip = enable;
    _pipTexture = texture;
    unawaited(CallNative.autoPip(enable, texture: texture));
  }

  void _changed() {
    if (_leaving) return;
    _syncPip();
    if (call.phase == CallPhase.ended) {
      _clearMode();
      if (!_retry)
        _endTimer ??= Timer(const Duration(milliseconds: 1100), _close);
    }
    if (!_immersive || _sheet) {
      _hideTimer?.cancel();
      _hideTimer = null;
      _visible = true;
    } else if (_visible &&
        !WidgetsBinding
            .instance
            .platformDispatcher
            .accessibilityFeatures
            .accessibleNavigation) {
      _hideTimer ??= Timer(const Duration(seconds: 5), () {
        _hideTimer = null;
        if (mounted && _immersive) setState(() => _visible = false);
      });
    }
  }

  void _close() {
    if (!mounted || _leaving) return;
    _leaving = true;
    _clearMode();
    final route = ModalRoute.of(context);
    final navigator = Navigator.of(context);
    if (route == null || !route.isActive) return;
    if (_sheet && !route.isCurrent) navigator.pop();
    if (route.isCurrent) {
      navigator.pop();
    } else {
      navigator.removeRoute(route);
    }
  }

  void _minimize() {
    if (!call.lease.current || call.phase == CallPhase.ending || _leaving)
      return;
    call.lease.minimize();
    _close();
  }

  Future<void> _nextCall({bool room = false, CallType? type}) async {
    if (_leaving || ChatService.instance.uid != call.selfUid) return;
    _leaving = true;
    _clearMode();
    _endTimer?.cancel();
    final route = ModalRoute.of(context);
    final navigator = Navigator.of(context);
    final owner = call.selfUid;
    final chat = call.chatId;
    final peer = call.peer;
    final mode = type ?? call.type;
    final previous = call;
    if (route != null && route.isCurrent) navigator.pop();
    await previous.hangUp();
    if (!navigator.mounted || ChatService.instance.uid != owner) return;
    final overlay = navigator.overlay;
    if (overlay == null) return;
    if (room) {
      await CallRooms.open(overlay.context);
    } else {
      final actions = CallActions(owner);
      try {
        await actions.start(overlay.context, peer, mode, conversationId: chat);
      } finally {
        actions.dispose();
      }
    }
  }

  Future<void> _more() async {
    if (_sheet || _leaving || !call.ready) return;
    final loc = AppLocalizations.of(context);
    _sheet = true;
    _changed();
    try {
      final choice = await AppBottomSheet.show<_More>(
        context,
        child: Builder(
          builder: (context) => Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final (option, label, icon) in [
                (_More.chat, loc.msgForwardOpenChat, AppIcons.bubbleChat),
                if (call.video &&
                    !call.cameraOff &&
                    !call.sharing &&
                    call.frontCamera)
                  (_More.mirror, loc.directMirror, AppIcons.camera01),
                if (call.sharing)
                  (
                    _More.pause,
                    call.sharePaused ? loc.ntRoomResume : loc.ntRoomPause,
                    call.sharePaused ? AppIcons.play : AppIcons.pause,
                  ),
                if (call.video &&
                    ScreenShareService.supported &&
                    (call.sharing || CallNative.canShowMedia))
                  (
                    _More.share,
                    call.sharing
                        ? loc.directStopSharing
                        : loc.directStartSharing,
                    AppIcons.tv01,
                  ),
                if (!call.video)
                  (_More.video, loc.ncCallVideo, AppIcons.video01),
                (_More.room, loc.chHistoryRooms, AppIcons.userGroup),
              ])
                ListTile(
                  leading: AppIcon(icon),
                  title: Text(label),
                  trailing: option == _More.share && !call.sharing
                      ? Tooltip(
                          message: loc.ahPremium,
                          child: const AppIcon(AppIcons.lock),
                        )
                      : option == _More.mirror && call.mirror
                      ? const AppIcon(AppIcons.tick02)
                      : null,
                  onTap: () => Navigator.pop(context, option),
                ),
            ],
          ),
        ),
      );
      if (choice == null || !mounted || !call.ready || _leaving) return;
      switch (choice) {
        case _More.chat:
          final navigator = Navigator.of(context);
          final chat = ChatService.instance;
          if (chat.uid != call.selfUid) return;
          final page = chat.activeConversationId == call.chatId
              ? null
              : AndroidChatRoomPage(
                  conversationId: call.chatId,
                  peerInfo: call.peer,
                );
          _minimize();
          if (page != null)
            unawaited(NChatRoutes.push<void>(navigator.overlay!.context, page));
        case _More.mirror:
          call.toggleMirror();
        case _More.pause:
          await _videoAction(call.pauseShare);
        case _More.share:
          await _videoAction(
            () => call.toggleSharing(
              choose: (limit, quality, audio) async {
                if (!mounted || _leaving || !call.ready) return null;
                return chooseTogetherShare(
                  context,
                  maxQuality: limit,
                  initialQuality: quality,
                  canShareAudio: audio,
                );
              },
            ),
          );
        case _More.video:
        case _More.room:
          final group = choice == _More.room;
          if (await AppDialog.confirm(
                context,
                title: group ? loc.directSwitchRoom : loc.directSwitchVideo,
                confirmLabel: group ? loc.chHistoryRooms : loc.ncCallVideo,
                cancelLabel: loc.ncCancel,
              ) &&
              mounted &&
              call.ready) {
            await _nextCall(room: group, type: CallType.video);
          }
      }
    } finally {
      _sheet = false;
      if (mounted) _changed();
    }
  }

  Future<void> _chooseOutput() async {
    final loc = AppLocalizations.of(context);
    _sheet = true;
    _changed();
    try {
      if (await CallNative.needsBluetoothPermission &&
          !(await Permission.bluetoothConnect.status).isGranted) {
        final status = await Permission.bluetoothConnect.request();
        if (status.isPermanentlyDenied && mounted) {
          AppNotification.warning(
            loc.directBluetoothPermission,
            actionLabel: loc.ncCallOpenSettings,
            onAction: openAppSettings,
          );
        }
      }
      final devices = await call.outputs();
      if (!mounted || !call.ready) return;
      final chosen = await AppBottomSheet.choose<String>(
        context,
        title: loc.directOutput,
        selected: call.route,
        choices: {
          'auto': loc.directAuto,
          for (final device in devices)
            device: switch (device) {
              'bluetooth' => loc.directBluetooth,
              'wired-headset' => loc.directHeadset,
              'speaker' => loc.ncCallSpeaker,
              _ => loc.directPhone,
            },
        },
      );
      if (chosen == null || !mounted || !call.ready) return;
      if (!await call.selectOutput(chosen) && mounted)
        AppNotification.warning(loc.directRouteError);
    } catch (_) {
      if (mounted) AppNotification.warning(loc.directRouteError);
    } finally {
      _sheet = false;
      if (mounted) _changed();
    }
  }

  Future<void> _videoAction(Future<bool> Function() action) async {
    final loc = AppLocalizations.of(context);
    if (!await action() && mounted && call.ready) {
      if (call.shareDenied) {
        AppNotification.warning(loc.ntRtcSharePremium);
        await showTogetherOffer(context);
      } else if (call.deniedCamera) {
        AppNotification.warning(
          loc.ncCallCamPermission,
          actionLabel: loc.ncCallOpenSettings,
          onAction: openAppSettings,
        );
      } else {
        AppNotification.warning(loc.directVideoError);
      }
    }
  }

  Future<void> _enterPip() async {
    if (!await CallNative.enterPip() && mounted) _minimize();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _updates,
      builder: (context, _) {
        final pip = CallNative.inPip.value;
        final controls = !pip && (_visible || !_immersive);
        final live =
            call.phase != CallPhase.ended && call.phase != CallPhase.ending;
        return PopScope(
          canPop: !live,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop && live) _minimize();
          },
          child: Scaffold(
            backgroundColor: context.appColors.background,
            body: Stack(
              fit: StackFit.expand,
              children: [
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: !_immersive || pip
                      ? null
                      : () {
                          _hideTimer?.cancel();
                          _hideTimer = null;
                          setState(() => _visible = !_visible);
                          _changed();
                        },
                  child: CallStage(call, pip: pip, controls: controls),
                ),
                if (!pip && call.phase == CallPhase.ended && _retry)
                  SafeArea(
                    child: Align(
                      alignment: Alignment.bottomCenter,
                      child: Padding(
                        padding: const EdgeInsets.all(AppSpacing.lg),
                        child: Wrap(
                          spacing: AppSpacing.sm,
                          alignment: WrapAlignment.center,
                          children: [
                            AppButton.secondary(
                              label: AppLocalizations.of(context).ncCancel,
                              onPressed: _close,
                            ),
                            AppButton.primary(
                              label: AppLocalizations.of(context).retry,
                              icon: AppIcons.call,
                              onPressed: _nextCall,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                if (!pip && live)
                  SafeArea(
                    child: IgnorePointer(
                      ignoring: !controls,
                      child: AnimatedOpacity(
                        duration: NChatTokens.reduceMotion || MediaQuery.disableAnimationsOf(context) ||
                                AppAnimations.disabled(context) ||
                                NChatPerformance.watch(context) == NChatTier.lite
                            ? Duration.zero
                            : NChatTokens.fast,
                        opacity: controls ? 1 : 0,
                        child: Padding(
                          padding: const EdgeInsets.all(AppSpacing.md),
                          child: Column(
                            children: [
                              TickerMode(enabled: controls, child: _header(context)),
                              const Spacer(),
                              _actions(context),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _header(BuildContext context) {
    final colors = context.appColors;
    final loc = AppLocalizations.of(context);
    final media =
        call.ready &&
        (call.remoteVideoOn ||
            (call.video && call.phase == CallPhase.ringing && !call.cameraOff));
    final sub = call.sharing
        ? call.sharePaused
              ? loc.ntRoomPaused
              : loc.directSharing
        : call.remoteSharing
        ? loc.directRemoteSharing
        : null;
    return Row(
      children: [
        CallAction(loc.directMinimize, AppIcons.arrowDown01, _minimize),
        const SizedBox(width: AppSpacing.sm),
        Expanded(
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: colors.sheet,
              borderRadius: BorderRadius.circular(AppRadius.xl),
            ),
            child: Padding(
              padding: const EdgeInsetsDirectional.only(
                start: AppSpacing.md,
                end: AppSpacing.sm,
              ),
              child: Row(
                children: [
                  if (call.remoteMuted)
                    Padding(
                      padding: const EdgeInsetsDirectional.only(
                        end: AppSpacing.xs,
                      ),
                      child: AppIcon(
                        AppIcons.micOff01,
                        semanticLabel: loc.directPeerMuted,
                        color: colors.danger,
                      ),
                    ),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        vertical: AppSpacing.sm,
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            sub ??
                                (media
                                    ? call.lease.title
                                    : call.video
                                    ? loc.ncCallVideo
                                    : loc.ncCallVoice),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: colors.typography.bodyStrong,
                          ),
                          if (media)
                            DefaultTextStyle(
                              style: colors.typography.caption.copyWith(
                                color: colors.textSub,
                              ),
                              child: CallStatusText(call.lease),
                            ),
                        ],
                      ),
                    ),
                  ),
                  CallQualityIndicator(call),
                ],
              ),
            ),
          ),
        ),
        if (_autoPip) ...[
          const SizedBox(width: AppSpacing.sm),
          CallAction(loc.directPip, AppIcons.pictureInPictureOn, _enterPip),
        ],
      ],
    );
  }

  Widget _actions(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final palette = context.appColors;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: palette.sheet,
        borderRadius: BorderRadius.circular(32),
        border: Border.all(color: palette.stroke),
      ),
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.sm),
        child: Wrap(
          alignment: WrapAlignment.center,
          spacing: AppSpacing.sm,
          runSpacing: AppSpacing.sm,
          children: [
            if (call.ready) ...[
              CallAction(
                call.micMuted ? loc.directUnmute : loc.ncCallMute,
                call.micMuted ? AppIcons.micOff01 : AppIcons.mic01,
                call.toggleMic,
                selected: call.micMuted,
              ),
              CallAction(
                loc.directOutput,
                switch (call.route) {
                  'speaker' => AppIcons.volumeHigh,
                  'bluetooth' => AppIcons.bluetooth,
                  'wired-headset' => AppIcons.headphones,
                  _ => AppIcons.volumeLow,
                },
                _chooseOutput,
                selected: call.route == 'speaker',
              ),
              if (call.video) ...[
                if (!call.sharing)
                  CallAction(
                    call.cameraOff ? loc.directCameraOn : loc.directCameraOff,
                    call.cameraOff ? AppIcons.videoOff : AppIcons.video01,
                    () => _videoAction(call.toggleCamera),
                    selected: call.cameraOff,
                    loading: call.changingVideo,
                  ),
                if (!call.sharing && !call.cameraOff)
                  CallAction(
                    loc.ncCallFlipCamera,
                    AppIcons.cameraRotated01,
                    () => _videoAction(call.switchCamera),
                    loading: call.changingVideo,
                  ),
                if (call.sharing)
                  CallAction(
                    loc.directStopSharing,
                    AppIcons.cancel01,
                    () => _videoAction(call.toggleSharing),
                    selected: true,
                    loading: call.changingVideo,
                  ),
              ],
              if (call.phase == CallPhase.ongoing)
                CallAction(loc.navMore, AppIcons.moreHorizontal, _more),
            ],
            CallAction(
              call.isCaller &&
                      (call.phase == CallPhase.preparing ||
                          call.phase == CallPhase.ringing)
                  ? loc.ncCancel
                  : loc.ncCallEnd,
              AppIcons.callEnd01,
              call.hangUp,
              fill: palette.danger,
            ),
          ],
        ),
      ),
    );
  }
}
