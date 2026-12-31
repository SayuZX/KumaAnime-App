import 'dart:async';

import 'package:kumaanime/core/messages/callModels.dart';
import 'package:kumaanime/core/messages/callService.dart';
import 'package:kumaanime/core/messages/chatService.dart';
import 'package:kumaanime/core/notifications/notification_policy.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/cosmetics/widgets/nova_nameplate.dart';
import 'package:kumaanime/features/nchat/calls/rooms/room_repository.dart';
import 'package:kumaanime/features/nchat/calls/session/call_native.dart';
import 'package:kumaanime/features/nchat/calls/widgets/call_controls.dart';
import 'package:kumaanime/features/nchat/performance/performance.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/messages/androidCallPage.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatTokens.dart';
import 'package:material_ui/material_ui.dart';
import 'package:permission_handler/permission_handler.dart';

class AndroidIncomingCallPage extends StatefulWidget {
  const AndroidIncomingCallPage({super.key, required this.call});
  final CallController call;
  @override
  State<AndroidIncomingCallPage> createState() =>
      _AndroidIncomingCallPageState();
}

class _AndroidIncomingCallPageState extends State<AndroidIncomingCallPage>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  CallController get call => widget.call;
  late final _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1250),
    lowerBound: .96,
    upperBound: 1.04,
  );
  bool _motion = false;
  bool _foreground = true;
  bool _left = false;
  bool _replaced = false;
  bool _replying = false;
  bool _editingReply = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final state = WidgetsBinding.instance.lifecycleState;
    _foreground = state == null || state == AppLifecycleState.resumed;
    call.addListener(_change);
    if (previewAllowed(call.selfUid, call.chatId)) {
      unawaited(CallNative.utils('setCallMode', {'active': true}));
    }
    WidgetsBinding.instance.addPostFrameCallback((_) => _change());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _motion = TickerMode.valuesOf(context).enabled &&
        !NChatTokens.reduceMotion && !MediaQuery.disableAnimationsOf(context) &&
        !AppAnimations.disabled(context) &&
        NChatPerformance.watch(context) != NChatTier.lite;
    _syncPulse();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    _syncPulse();
  }

  void _syncPulse() {
    if (_replaced || !_motion || !_foreground) {
      _pulse.stop();
      _pulse.value = 1;
    } else if (!_pulse.isAnimating) {
      _pulse.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    call.removeListener(_change);
    if (!_replaced) {
      unawaited(CallNative.utils('setCallMode', {'active': false}));
      if (call.lease.current) unawaited(call.decline());
    }
    _pulse.dispose();
    super.dispose();
  }

  void _change() {
    if (!mounted ||
        _left ||
        call.phase == CallPhase.ringing ||
        call.phase == CallPhase.ending)
      return;
    _left = true;
    if (_editingReply) {
      final route = ModalRoute.of(context);
      if (route != null && route.isActive && !route.isCurrent)
        Navigator.of(context).pop();
    }
    if (call.phase != CallPhase.ended) {
      _pulse.stop();
      setState(() => _replaced = true);
      return;
    }
    final route = ModalRoute.of(context);
    if (route == null || !route.isActive) return;
    final navigator = Navigator.of(context);
    if (route.isCurrent) {
      navigator.pop();
    } else {
      navigator.removeRoute(route);
    }
  }

  Future<void> _remind() async {
    if (_replying || call.accepting || call.phase != CallPhase.ringing) return;
    final loc = AppLocalizations.of(context);
    setState(() => _replying = true);
    try {
      await RoomRepository(call.selfUid).remindCallback(call.callId);
      if (!mounted ||
          _left ||
          call.accepting ||
          call.phase != CallPhase.ringing)
        return;
      AppNotification.success(loc.directReminderSaved);
      await call.decline();
    } on Exception catch (error) {
      if (mounted && !_left) AppNotification.error(novaErrorText(loc, error, fallback: loc.ncCallUnavailable));
    } finally {
      if (mounted) setState(() => _replying = false);
    }
  }

  Future<void> _reply() async {
    if (_replying || call.accepting || call.phase != CallPhase.ringing) return;
    final loc = AppLocalizations.of(context);
    setState(() => _replying = true);
    try {
      await call.silence();
      if (!mounted || _left) return;
      _editingReply = true;
      final text = await AppDialog.input(
        context,
        title: loc.ncReply,
        confirmLabel: loc.ncSend,
        maxLines: 3,
      );
      _editingReply = false;
      if (text == null ||
          text.isEmpty ||
          !mounted ||
          _left ||
          call.accepting ||
          call.phase != CallPhase.ringing ||
          ChatService.instance.uid != call.selfUid)
        return;
      final sent = await ChatService.instance.sendText(call.chatId, text);
      if (ChatService.instance.uid != call.selfUid) return;
      if (sent == null) {
        AppNotification.error(loc.msgSendFailed);
        return;
      }
      AppNotification.success(loc.ncSent);
      if (!call.accepting) await call.decline();
    } on Exception {
      if (mounted && !_left) AppNotification.error(loc.msgSendFailed);
    } finally {
      if (mounted) setState(() => _replying = false);
    }
  }

  Future<void> _accept({bool camera = true}) async {
    final loc = AppLocalizations.of(context);
    if (!await call.accept(camera: camera) &&
        mounted &&
        !_left &&
        call.phase == CallPhase.ringing) {
      AppNotification.warning(
        call.deniedCamera ? loc.ncCallCamPermission : loc.ncCallMicPermission,
        actionLabel: loc.ncCallOpenSettings,
        onAction: openAppSettings,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_replaced) return AndroidCallPage(controller: call);
    final palette = context.appColors;
    final loc = AppLocalizations.of(context);
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && !_left) unawaited(call.decline());
      },
      child: Scaffold(
        backgroundColor: palette.background,
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.xxl),
            child: LayoutBuilder(
              builder: (context, box) {
                final narrow = box.maxHeight < 460;
                final wide = narrow && box.maxWidth >= 600;
                final identity = Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    ScaleTransition(
                      scale: _pulse,
                      child: CallPortrait(call, size: narrow ? 72 : 112),
                    ),
                    const SizedBox(height: AppSpacing.xxl),
                    NovaNameplate(
                      uid: call.peer['uid'],
                      child: Text(
                        call.lease.title.isEmpty
                            ? loc.ncCall
                            : call.lease.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.center,
                        style: palette.typography.display,
                      ),
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    Text(
                      call.video
                          ? loc.ncCallIncomingVideo
                          : loc.ncCallIncomingVoice,
                      textAlign: TextAlign.center,
                      style: palette.typography.body.copyWith(
                        color: palette.textSub,
                      ),
                    ),
                  ],
                );
                final actions = ListenableBuilder(
                  listenable: call,
                  builder: (context, _) {
                    final closing = call.phase != CallPhase.ringing;
                    final disabled = closing || call.accepting || _replying;
                    Widget action(CallAction button) => Expanded(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          button,
                          const SizedBox(height: AppSpacing.sm),
                          Text(
                            button.label,
                            textAlign: TextAlign.center,
                            style: palette.typography.bodyStrong,
                          ),
                        ],
                      ),
                    );
                    return Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Wrap(
                          alignment: WrapAlignment.center,
                          spacing: AppSpacing.sm,
                          runSpacing: AppSpacing.xs,
                          children: [
                            CallAction(
                              call.silenced
                                  ? loc.directSilenced
                                  : loc.directSilence,
                              AppIcons.notificationOff01,
                              disabled || call.silenced ? null : call.silence,
                              selected: call.silenced,
                            ),
                            CallAction(
                              loc.ncReply,
                              AppIcons.message01,
                              disabled ? null : _reply,
                            ),
                            CallAction(
                              loc.directRemind,
                              AppIcons.clock01,
                              disabled ? null : _remind,
                            ),
                          ],
                        ),
                        if (call.video) ...[
                          const SizedBox(height: AppSpacing.sm),
                          AppButton.subtle(
                            expand: true,
                            icon: AppIcons.videoOff,
                            label: loc.directAnswerAudio,
                            onPressed: disabled
                                ? null
                                : () => _accept(camera: false),
                          ),
                        ],
                        const SizedBox(height: AppSpacing.xxl),
                        Row(
                          children: [
                            action(
                              CallAction(
                                loc.ncCallDecline,
                                AppIcons.callEnd01,
                                closing ? null : call.decline,
                                fill: palette.danger,
                                size: 66,
                              ),
                            ),
                            action(
                              CallAction(
                                loc.ncCallAccept,
                                call.video ? AppIcons.video01 : AppIcons.call,
                                disabled ? null : _accept,
                                fill: palette.success,
                                size: 66,
                                loading: call.accepting,
                              ),
                            ),
                          ],
                        ),
                      ],
                    );
                  },
                );
                return SingleChildScrollView(
                  child: ConstrainedBox(
                    constraints: BoxConstraints(minHeight: box.maxHeight),
                    child: wide
                        ? Row(
                            children: [
                              Expanded(child: identity),
                              Expanded(child: actions),
                            ],
                          )
                        : Column(
                            mainAxisAlignment: MainAxisAlignment.spaceAround,
                            children: [
                              identity,
                              const SizedBox(height: AppSpacing.lg),
                              actions,
                            ],
                          ),
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}
