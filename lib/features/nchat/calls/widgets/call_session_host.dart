import 'dart:async';
import 'dart:math' as math;

import 'package:kumaanime/core/messages/callModels.dart';
import 'package:kumaanime/core/messages/callService.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/nchat/calls/session/call_native.dart';
import 'package:kumaanime/features/nchat/calls/session/call_session_manager.dart';
import 'package:kumaanime/features/nchat/calls/widgets/call_controls.dart';
import 'package:kumaanime/features/nchat/permissions/permission_sheet.dart';
import 'package:kumaanime/features/nchat/settings/security/device_protection.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatTokens.dart';
import 'package:material_ui/material_ui.dart';

class CallSessionHost extends StatefulWidget {
  const CallSessionHost({
    super.key,
    required this.navigatorKey,
    required this.child,
  });
  final GlobalKey<NavigatorState> navigatorKey;
  final Widget child;
  @override
  State<CallSessionHost> createState() => _CallSessionHostState();
}

class _CallSessionHostState extends State<CallSessionHost>
    with WidgetsBindingObserver {
  final _sessions = CallSessionManager.instance;
  final _position = ValueNotifier<Offset?>(null);
  bool _background = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      _background = true;
    } else if (state == AppLifecycleState.resumed && _background) {
      _background = false;
      final service = CallService.instance;
      if (service.onPresent != null && service.available) {
        unawaited(service.start());
        unawaited(service.active.value?.resume());
      }
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    NChatPermissionSheet.navigator = widget.navigatorKey;
    CallNative.bind(AppLocalizations.of(context), _restore);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    if (NChatPermissionSheet.navigator == widget.navigatorKey) {
      NChatPermissionSheet.navigator = null;
    }
    CallNative.unbind();
    _position.dispose();
    super.dispose();
  }

  void _restore() {
    if (DeviceProtection.instance.sensitiveActive) return;
    final navigator = widget.navigatorKey.currentState;
    if (navigator != null) _sessions.current?.restore(navigator);
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        widget.child,
        ListenableBuilder(
          listenable: _sessions,
          builder: (context, _) {
            final session = _sessions.current;
            if (session == null ||
                !session.minimized ||
                session.phase == CallPhase.ending) {
              return const SizedBox.shrink();
            }
            return SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(AppSpacing.sm),
                child: LayoutBuilder(
                  builder: (context, box) {
                    final width = math.min(312.0, box.maxWidth);
                    final maxX = math.max(0.0, box.maxWidth - width);
                    final maxY = math.max(
                      0.0,
                      box.maxHeight -
                          math.max(
                            80.0,
                            MediaQuery.textScalerOf(context).scale(40) + 16,
                          ) -
                          math.max(
                            136.0,
                            MediaQuery.viewInsetsOf(context).bottom,
                          ),
                    );
                    final rtl = Directionality.of(context) == TextDirection.rtl;
                    Offset clamp(Offset? p) => Offset(
                      (p?.dx ?? (rtl ? 0.0 : maxX)).clamp(0.0, maxX).toDouble(),
                      (p?.dy ?? 0.0).clamp(0.0, maxY).toDouble(),
                    );
                    return ValueListenableBuilder<Offset?>(
                      valueListenable: _position,
                      builder: (_, offset, child) {
                        final position = clamp(offset);
                        return Stack(children: [
                          Positioned(
                            left: position.dx,
                            top: position.dy,
                            width: width,
                            child: child!,
                          ),
                        ]);
                      },
                      child: GestureDetector(
                        onPanUpdate: (event) => _position.value =
                            clamp(clamp(_position.value) + event.delta),
                        child: _Minimized(session: session, restore: _restore),
                      ),
                    );
                  },
                ),
              ),
            );
          },
        ),
      ],
    );
  }
}

class _Minimized extends StatelessWidget {
  const _Minimized({required this.session, required this.restore});
  final CallSessionLease session;
  final VoidCallback restore;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: DeviceProtection.instance,
      builder: (context, _) => DeviceProtection.instance.sensitiveActive
          ? const SizedBox.shrink()
          : _bar(context),
    );
  }

  Widget _bar(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final colors = context.appColors;
    final call = CallService.instance.active.value;
    return RepaintBoundary(
      child: Material(
        color: NChatTokens.floatSolid,
        elevation: 4,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.xl),
          side: BorderSide(color: colors.stroke),
        ),
        clipBehavior: Clip.antiAlias,
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.itemTight),
          child: Row(
            children: [
              Expanded(
                child: Semantics(
                  button: true,
                  label: loc.directRestore,
                  child: InkWell(
                    onTap: restore,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(
                        minHeight: AppSpacing.touchTarget,
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: AppSpacing.sm,
                        ),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              !CallNative.canShowMedia || session.title.isEmpty
                                  ? loc.directRestore
                                  : session.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: colors.typography.bodyStrong,
                            ),
                            DefaultTextStyle(
                              style: colors.typography.caption.copyWith(
                                color: colors.textSub,
                              ),
                              child: CallStatusText(session),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              if (session.group)
                ValueListenableBuilder(
                  valueListenable: CallNative.miniMic,
                  builder: (_, state, _) {
                    if (state == null || state.lease != session) {
                      return const SizedBox.shrink();
                    }
                    return Padding(
                      padding: const EdgeInsetsDirectional.only(
                        end: AppSpacing.sm,
                      ),
                      child: CallAction(
                        state.muted ? loc.grUnmute : loc.ncCallMute,
                        state.muted ? AppIcons.micOff01 : AppIcons.mic01,
                        () => CallNative.setMiniMuted(session, !state.muted),
                        selected: state.muted,
                      ),
                    );
                  },
                ),
              if (!session.group && call != null && call.ready) ...[
                ListenableBuilder(
                  listenable: call,
                  builder: (_, _) => CallAction(
                    call.micMuted ? loc.directUnmute : loc.ncCallMute,
                    call.micMuted ? AppIcons.micOff01 : AppIcons.mic01,
                    call.toggleMic,
                    selected: call.micMuted,
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
              ],
              CallAction(
                session.group ? loc.grLeave : loc.ncCallEnd,
                AppIcons.callEnd01,
                () => unawaited(session.leave()),
                fill: colors.danger,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
