import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/nchat/chat_room/animations/message_animation.dart';
import 'package:kumaanime/features/nchat/settings/appearance/appearance.dart';
import 'package:kumaanime/features/nchat/performance/performance.dart';
import 'package:kumaanime/features/nchat/settings/controllers/settings.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatTokens.dart';
import 'package:material_ui/material_ui.dart';

import '../controllers/greeting_sticker_controller.dart';
import '../models/sticker_model.dart';
import 'animated_sticker.dart';

class NChatEmptyConversation extends StatefulWidget {
  const NChatEmptyConversation({
    super.key,
    required this.controller,
    required this.displayName,
    required this.room,
    required this.haptics,
    required this.onSend,
  });

  final GreetingStickerController controller;
  final String displayName;
  final String room;
  final bool haptics;
  final Future<bool> Function(StickerModel sticker)? onSend;

  @override
  State<NChatEmptyConversation> createState() => _EmptyConversationState();
}

class _EmptyConversationState extends State<NChatEmptyConversation> {
  bool _pressed = false;
  bool _sending = false;
  String? _preloaded;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final sticker = widget.controller.sticker;
    if (!NChatPerformance.active(context) || ModalRoute.isCurrentOf(context) == false) return;
    final animate = NChatPerformance.watch(context) != NChatTier.lite &&
        roomMotion(context) != Duration.zero &&
        NChatSettings.instance.flag('animateStickers', room: widget.room);
    final path = animate ? sticker.animation : sticker.still;
    if (_preloaded == path) return;
    _preloaded = path;
    unawaited(precacheImage(AssetImage(path), context));
  }

  Future<void> _send() async {
    final send = widget.onSend;
    if (_sending || send == null) return;
    setState(() => _sending = true);
    if (widget.haptics) unawaited(HapticFeedback.lightImpact());
    var queued = false;
    try {
      queued = await send(widget.controller.sticker);
    } finally {
      if (mounted && !queued) {
        setState(() => _sending = false);
        AppNotification.error(AppLocalizations.of(context).roomStorageFailed);
      }
    }
  }

  Widget _target(double size, AppLocalizations loc) {
    final sticker = widget.controller.sticker;
    final art = AnimatedSticker(
      sticker: sticker,
      size: size,
      room: widget.room,
    );
    if (widget.onSend == null) return art;
    return Semantics(
      button: true,
      enabled: !_sending,
      label: _sending ? loc.ncSending : loc.msgSendGreeting(sticker.label(loc)),
      child: AppBounce(
        enabled: roomMotion(context) != Duration.zero,
        pressed: _pressed || _sending,
        pressedScale: .93,
        child: Material(
          type: MaterialType.transparency,
          child: InkResponse(
            enableFeedback: false,
            splashFactory: NoSplash.splashFactory,
            highlightColor: Colors.transparent,
            hoverColor: Colors.transparent,
            onHighlightChanged: (pressed) => setState(() => _pressed = pressed),
            onTap: _sending ? null : _send,
            child: ExcludeSemantics(child: art),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final look = NChatLook.of(context);
    final styles = look.colors.typography;
    final name = widget.displayName.trim();
    final hint = name.isEmpty || name == '?'
        ? loc.msgEmptyChatHint
        : loc.msgEmptyChatGreeting(name);
    final paper = look.paperId != 'dots' && look.paperId != 'none';
    final shadows = paper
        ? [Shadow(color: look.background, blurRadius: AppSpacing.xs)]
        : null;
    return LayoutBuilder(
      builder: (context, bounds) {
        final height = bounds.maxHeight;
        final compact = height < NChatTokens.previewHeight;
        final large = MediaQuery.textScalerOf(context).scale(14) > 20;
        final showHint = widget.onSend != null && height >= (large ? 235 : 150);
        final showTitle = height >= (large ? 140 : 92);
        final gap = compact ? AppSpacing.xs : AppSpacing.md;
        final preferred = (bounds.maxWidth * .48).clamp(150.0, 200.0);
        final measure = MediaQuery.textScalerOf(context).scale(14) * 20;
        return Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (showTitle) ...[
                ConstrainedBox(
                  constraints: BoxConstraints(
                    maxHeight: height - gap - AppSpacing.touchTarget,
                  ),
                  child: SingleChildScrollView(
                    primary: false,
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.lg,
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          loc.stateNoMessagesTitle,
                          textAlign: TextAlign.center,
                          style: styles.subtitle.copyWith(
                            color: look.onSurface,
                            shadows: shadows,
                          ),
                        ),
                        if (showHint) ...[
                          const SizedBox(height: AppSpacing.xs),
                          ConstrainedBox(
                            constraints: BoxConstraints(maxWidth: measure),
                            child: Text(
                              hint,
                              textAlign: TextAlign.center,
                              style: styles.bodySub.copyWith(
                                color: paper || look.highContrast
                                    ? look.onSurface
                                    : look.onSurfaceVariant,
                                shadows: shadows,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
                SizedBox(height: gap),
              ],
              Flexible(
                child: LayoutBuilder(
                  builder: (_, available) => _target(
                    math.min(preferred, available.biggest.shortestSide),
                    loc,
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// Only the greeting may linger on exit. Detach any old ListView immediately
/// so the room's scroll controller never has two clients after clearing chat.
class NChatConversationTransition extends StatelessWidget {
  const NChatConversationTransition({super.key, required this.child});
  final Widget child;

  static Widget _transition(Widget child, Animation<double> animation) {
    final fade = FadeTransition(opacity: animation, child: child);
    if (child is! NChatEmptyConversation) return fade;
    return SlideTransition(
      position: Tween(
        begin: const Offset(0, .018),
        end: Offset.zero,
      ).animate(animation),
      child: fade,
    );
  }

  @override
  Widget build(BuildContext context) {
    final duration = roomMotion(context);
    return AnimatedSwitcher(
      duration: duration,
      reverseDuration: duration == Duration.zero ? duration : NChatTokens.fast,
      switchInCurve: NovaMotion.standard,
      transitionBuilder: _transition,
      layoutBuilder: (current, previous) => Stack(
        fit: StackFit.expand,
        children: [
          if (child is! NChatEmptyConversation)
            for (final old in previous)
              ExcludeFocus(
                child: ExcludeSemantics(child: IgnorePointer(child: old)),
              ),
          if (current != null) current,
        ],
      ),
      child: child,
    );
  }
}
