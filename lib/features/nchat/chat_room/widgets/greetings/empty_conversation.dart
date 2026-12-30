import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/nchat/chat_room/animations/message_animation.dart';
import 'package:kumaanime/features/nchat/settings/appearance/appearance.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatTokens.dart';
import 'package:material_ui/material_ui.dart';

import 'nova_greeting_sticker.dart';

export 'nova_greeting_sticker.dart';

class NChatEmptyConversation extends StatefulWidget {
  const NChatEmptyConversation({
    super.key,
    required this.onSend,
    required this.haptics,
  });

  final Future<void> Function(NovaGreeting greeting)? onSend;
  final bool haptics;

  @override
  State<NChatEmptyConversation> createState() => _EmptyConversationState();
}

class _EmptyConversationState extends State<NChatEmptyConversation> {
  NovaGreeting _greeting = NovaGreeting.waving;
  bool _sending = false;

  void _change(int step) {
    if (_sending) return;
    const choices = NovaGreeting.values;
    setState(() {
      _greeting = choices[(_greeting.index + step) % choices.length];
    });
  }

  Future<void> _send() async {
    final send = widget.onSend;
    if (_sending || send == null) return;
    setState(() => _sending = true);
    if (widget.haptics) unawaited(HapticFeedback.lightImpact());
    try {
      await send(_greeting);
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final id = Localizations.localeOf(context).languageCode == 'id';
    final look = NChatLook.of(context);
    final styles = look.colors.typography;
    final canSend = widget.onSend != null;
    final duration = roomMotion(context);
    final customPaper =
        look.paperId != 'dots' && look.paperId != 'none' ||
        look.background != look.colors.background ||
        look.paper<int>('brightness') != 100 ||
        look.paper<int>('dim') > 0 ||
        look.paper<int>('pattern') > 10;
    final title = id ? 'Belum ada pesan.' : 'No messages here yet.';
    final hint = id
        ? 'Kirim pesan atau ketuk stiker untuk menyapa.'
        : 'Send a message or tap the sticker below to say hello.';
    final sendLabel = _sending
        ? AppLocalizations.of(context).ncSending
        : id
        ? 'Kirim stiker ${_greeting.label(context)}'
        : 'Send ${_greeting.label(context)} sticker';
    return LayoutBuilder(
      builder: (context, bounds) {
        final height = bounds.maxHeight;
        final width = bounds.maxWidth;
        final compact = height < NChatTokens.previewHeight;
        final arrows =
            canSend && width >= 3 * AppSpacing.touchTarget + AppSpacing.lg;
        final side = arrows ? AppSpacing.touchTarget + AppSpacing.sm : 0.0;
        final showCopy = !canSend || height >= AppSpacing.touchTarget * 2;
        final extent = math.min(
          math.max(AppSpacing.touchTarget, width - side * 2),
          (height * (compact ? .52 : .43)).clamp(
            AppSpacing.touchTarget,
            NChatTokens.previewHeight - AppSpacing.largeGap,
          ),
        );
        final art = NovaGreetingSticker(
          key: ValueKey(_greeting),
          greeting: _greeting,
          size: extent,
          loop: canSend,
        );
        Widget arrow(bool next) => AppIconButton(
          tooltip: next
              ? (id ? 'Stiker berikutnya' : 'Next sticker')
              : (id ? 'Stiker sebelumnya' : 'Previous sticker'),
          icon: next == (Directionality.of(context) == TextDirection.ltr)
              ? NovaIcons.chevronRight
              : NovaIcons.chevronLeft,
          color: look.onSurfaceVariant,
          backgroundColor: customPaper ? look.surface : null,
          onPressed: _sending ? null : () => _change(next ? 1 : -1),
        );
        final sticker = !canSend
            ? art
            : AppPressable(
                transparentSurface: true,
                enableScale: duration != Duration.zero,
                pressedScale: .94,
                borderRadius: BorderRadius.circular(AppRadius.sheet),
                semanticsLabel: sendLabel,
                onTap: _send,
                enabled: !_sending,
                child: ExcludeSemantics(
                  child: SizedBox.square(
                    dimension: extent,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        AnimatedSwitcher(
                          duration: duration,
                          switchInCurve: NovaMotion.enter,
                          child: art,
                        ),
                        if (_sending)
                          Align(
                            alignment: AlignmentDirectional.bottomEnd,
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                color: look.surface,
                                shape: BoxShape.circle,
                              ),
                              child: Padding(
                                padding: const EdgeInsets.all(AppSpacing.xs),
                                child: TickerMode(
                                  enabled: duration != Duration.zero,
                                  child: const AppLoading(size: AppIconSize.md),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              );
        return Center(
          child: SingleChildScrollView(
            primary: false,
            padding: EdgeInsets.symmetric(
              vertical: compact ? 0 : AppSpacing.sm,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (showCopy) ...[
                  Container(
                    constraints: const BoxConstraints(
                      maxWidth:
                          NChatTokens.previewHeight + AppSpacing.touchTarget,
                    ),
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.md,
                      vertical: AppSpacing.sm,
                    ),
                    decoration: customPaper
                        ? BoxDecoration(
                            color: look.surface,
                            borderRadius: BorderRadius.circular(AppRadius.lg),
                          )
                        : null,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (!compact || !canSend)
                          Text(
                            title,
                            style: styles.subtitle,
                            textAlign: TextAlign.center,
                          ),
                        if (canSend) ...[
                          if (!compact) const SizedBox(height: AppSpacing.xs),
                          Text(
                            compact
                                ? (id
                                      ? 'Ketuk stiker untuk menyapa.'
                                      : 'Tap the sticker to say hello.')
                                : hint,
                            style: styles.bodySub,
                            textAlign: TextAlign.center,
                          ),
                        ],
                      ],
                    ),
                  ),
                  if (!compact) const SizedBox(height: AppSpacing.sm),
                ],
                if (arrows)
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      arrow(false),
                      const SizedBox(width: AppSpacing.sm),
                      sticker,
                      const SizedBox(width: AppSpacing.sm),
                      arrow(true),
                    ],
                  )
                else
                  sticker,
                if (canSend && !arrows)
                  Wrap(children: [arrow(false), arrow(true)]),
                if (canSend && !compact)
                  Padding(
                    padding: const EdgeInsets.only(top: AppSpacing.sm),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        for (final choice in NovaGreeting.values)
                          AnimatedContainer(
                            duration: duration,
                            margin: const EdgeInsets.symmetric(
                              horizontal: AppSpacing.xs / 2,
                            ),
                            width: choice == _greeting
                                ? AppSpacing.lg
                                : AppSpacing.itemTight,
                            height: AppSpacing.itemTight,
                            decoration: BoxDecoration(
                              color: choice == _greeting
                                  ? look.accent
                                  : look.colors.strokeStrong,
                              borderRadius: BorderRadius.circular(
                                AppRadius.pill,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// Keep an outgoing greeting visible only for its fade. An old timeline must
/// release its scroll controller immediately when the room is cleared.
class NChatConversationTransition extends StatelessWidget {
  const NChatConversationTransition({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final duration = roomMotion(context);
    return AnimatedSwitcher(
      duration: duration,
      reverseDuration: duration == Duration.zero
          ? Duration.zero
          : NChatTokens.fast,
      switchInCurve: NovaMotion.standard,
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
