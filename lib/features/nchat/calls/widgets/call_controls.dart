import 'dart:async';

import 'package:intl/intl.dart' show NumberFormat;
import 'package:kumaanime/core/messages/callModels.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/nchat/calls/session/call_controller.dart';
import 'package:kumaanime/features/nchat/calls/session/call_quality.dart';
import 'package:kumaanime/features/nchat/calls/session/call_session_manager.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatTokens.dart';
import 'package:material_ui/material_ui.dart';

class CallAction extends StatelessWidget {
  const CallAction(
    this.label,
    this.icon,
    this.onTap, {
    super.key,
    this.fill,
    this.selected = false,
    this.loading = false,
    this.size = 48,
  });
  final String label;
  final Object icon;
  final VoidCallback? onTap;
  final Color? fill;
  final bool selected;
  final bool loading;
  final double size;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final color = fill != null
        ? AppColors.foreground(fill!)
        : selected
        ? NChatTokens.onAccent
        : colors.text;
    final button = Material(
      color: fill ?? (selected ? NChatTokens.accent : colors.layerAlt),
      shape: const CircleBorder(),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: loading ? null : onTap,
        child: SizedBox.square(
          dimension: size,
          child: Center(
            child: loading
                ? SizedBox.square(
                    dimension: 20,
                    child: AppLoading(color: color),
                  )
                : AppIcon(icon, size: AppIconSize.lg, color: color),
          ),
        ),
      ),
    );
    return Semantics(
      button: true,
      label: label,
      enabled: !loading && onTap != null,
      child: Overlay.maybeOf(context) == null
          ? button
          : Tooltip(message: label, excludeFromSemantics: true, child: button),
    );
  }
}

class CallStatusText extends StatelessWidget {
  const CallStatusText(this.session, {super.key, this.reason});
  final CallSessionLease session;
  final CallEndReason? reason;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    if (session.phase == CallPhase.ongoing) return _Clock(session);
    final message = switch (session.phase) {
      CallPhase.preparing => loc.directPreparing,
      CallPhase.ringing => loc.ncCallCalling,
      CallPhase.connecting => loc.ncCallConnecting,
      CallPhase.reconnecting => loc.directReconnect,
      CallPhase.ending => loc.directEnding,
      _ => switch (reason) {
        CallEndReason.declined => loc.ncCallDeclined,
        CallEndReason.missed => loc.ncCallNoAnswer,
        CallEndReason.busy => loc.ncCallBusy,
        CallEndReason.failed => loc.directFailed,
        CallEndReason.cancelled => loc.ncCallCancelled,
        _ => loc.ncCallEnded,
      },
    };
    return Semantics(
      liveRegion: true,
      child: Text(
        message,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: DefaultTextStyle.of(context).style.copyWith(
          fontFamily: Theme.of(context).textTheme.bodyMedium?.fontFamily,
        ),
      ),
    );
  }
}

class _Clock extends StatefulWidget {
  const _Clock(this.session);
  final CallSessionLease session;
  @override
  State<_Clock> createState() => _ClockState();
}

class _ClockState extends State<_Clock> {
  Timer? _timer;
  late NumberFormat _digits;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _digits = NumberFormat('00', AppLocalizations.of(context).localeName);
    if (TickerMode.valuesOf(context).enabled) {
      _timer ??= Timer.periodic(
        const Duration(seconds: 1),
        (_) => setState(() {}),
      );
    } else {
      _timer?.cancel();
      _timer = null;
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final value = widget.session.elapsed;
    final digits = [
      if (value.inHours > 0) _digits.format(value.inHours),
      _digits.format(value.inMinutes % 60),
      _digits.format(value.inSeconds % 60),
    ];
    return Text(
      digits.join(':'),
      style: DefaultTextStyle.of(context).style.copyWith(
        fontFamily: Theme.of(context).textTheme.bodyMedium?.fontFamily,
      ),
      textDirection: TextDirection.ltr,
      maxLines: 1,
    );
  }
}

class CallQualityIndicator extends StatelessWidget {
  const CallQualityIndicator(this.call, {super.key});
  final CallController call;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final loc = AppLocalizations.of(context);
    final stats = call.stats;
    if (stats.quality == CallQuality.unknown ||
        call.phase != CallPhase.ongoing) {
      return const SizedBox.shrink();
    }
    final (label, color, count) = switch (stats.quality) {
      CallQuality.good => (loc.directQualityGood, colors.success, 3),
      CallQuality.fair => (loc.directQualityFair, colors.warning, 2),
      _ => (loc.directQualityPoor, colors.danger, 1),
    };
    return Tooltip(
      message: [
        label,
        if (stats.roundTripMs case final ms?) loc.directLatency(ms),
        if (stats.loss case final loss?)
          loc.directLoss(
            NumberFormat.percentPattern(loc.localeName).format(loss),
          ),
      ].join('\n'),
      triggerMode: TooltipTriggerMode.tap,
      child: SizedBox.square(
        dimension: AppSpacing.touchTarget,
        child: Center(
          child: Row(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              for (var i = 0; i < 3; i++)
                Container(
                  width: 4,
                  height: 7 + i * 5.0,
                  margin: const EdgeInsets.symmetric(horizontal: 1),
                  decoration: BoxDecoration(
                    color: i < count ? color : colors.strokeStrong,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class CallPortrait extends StatelessWidget {
  const CallPortrait(this.call, {super.key, this.size = 104});
  final CallController call;
  final double size;

  @override
  Widget build(BuildContext context) {
    final peer = call.peer;
    return RepaintBoundary(
      child: DecoratedBox(
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: NChatTokens.accentSoft,
        ),
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.sm),
          child: FluentAvatar(
            avatar: peer['avatar'] ?? '',
            name: call.lease.title,
            userId: peer['uid'],
            inChat: true,
            decorationId: peer['decoration'] ?? '',
            frameId: peer['frame'] ?? '',
            size: size,
          ),
        ),
      ),
    );
  }
}
