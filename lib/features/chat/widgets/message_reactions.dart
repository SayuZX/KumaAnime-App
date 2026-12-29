import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/nchat/settings/appearance/appearance.dart';
import 'package:intl/intl.dart' show NumberFormat;
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatTokens.dart';

class NChatReactionPicker extends StatelessWidget {
  const NChatReactionPicker({
    super.key,
    required this.emojis,
    required this.active,
    required this.onPick,
    required this.onMore,
  });
  final List<String> emojis;
  final Set<String> active;
  final ValueChanged<String> onPick;
  final VoidCallback onMore;

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    label: AppLocalizations.of(context).roomReactions,
    child: NChatReactionBar(
      emojis: emojis,
      active: active,
      onPick: onPick,
      onMore: onMore,
    ),
  );
}

class NChatReactionBar extends StatelessWidget {
  const NChatReactionBar({
    super.key,
    required this.emojis,
    required this.onPick,
    required this.onMore,
    this.active = const <String>{},
  });

  final List<String> emojis;
  final void Function(String emoji) onPick;
  final VoidCallback onMore;
  final Set<String> active;

  @override
  Widget build(BuildContext context) {
    final palette = context.appColors;
    return AppSurface(
      color: palette.layer,
      shadowLevel: 1,
      radius: NChatTokens.pillRadius,
      border: false,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsetsDirectional.only(start: AppSpacing.xs),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final emoji in emojis)
                    AppPressable(
                      key: ValueKey(emoji),
                      onTap: () => onPick(emoji),
                      selected: active.contains(emoji),
                      selectedColor: NChatTokens.chipSelectedSurface,
                      shape: const CircleBorder(),
                      transparentSurface: true,
                      enableScale: !NChatTokens.reduceMotion,
                      pressedScale: AppBounce.minSafeScale,
                      child: SizedBox.square(
                        dimension: 44,
                        child: Center(
                          child: Text(
                            emoji,
                            textScaler: TextScaler.noScaling,
                            style: TextStyle(
                              fontSize: 25,
                              height: 1,
                              color: palette.text,
                              fontFamilyFallback: AppTokens.emojiFallback,
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
          AppIconButton(
            icon: AppIcons.add01,
            color: palette.textSub,
            tooltip: AppLocalizations.of(context).ncMoreReactions,
            onPressed: onMore,
          ),
        ],
      ),
    );
  }
}

class NChatReactionChips extends StatelessWidget {
  const NChatReactionChips({
    super.key,
    required this.reactions,
    required this.myUid,
    required this.onTap,
    this.alignment = WrapAlignment.start,
    this.onView,
  });

  final Map<String, List<String>> reactions;
  final String myUid;
  final void Function(String emoji)? onTap;
  final WrapAlignment alignment;
  final VoidCallback? onView;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      alignment: alignment,
      spacing: AppSpacing.xs,
      children: [
        for (final entry in reactions.entries)
          if (entry.value.isNotEmpty)
            _ReactionChip(
              key: ValueKey(entry.key),
              emoji: entry.key,
              count: entry.value.length,
              mine: myUid.isNotEmpty && entry.value.contains(myUid),
              onTap: onTap == null ? null : () => onTap!(entry.key),
              onView: onView,
            ),
      ],
    );
  }
}

class _ReactionChip extends StatelessWidget {
  const _ReactionChip({
    super.key,
    required this.emoji,
    required this.count,
    required this.mine,
    required this.onTap,
    required this.onView,
  });

  final String emoji;
  final int count;
  final bool mine;
  final VoidCallback? onTap;
  final VoidCallback? onView;

  @override
  Widget build(BuildContext context) {
    final palette = context.appColors;
    final look = NChatLook.of(context);
    final number = NumberFormat.decimalPattern(
      AppLocalizations.of(context).localeName,
    ).format(count);
    final chip = GestureDetector(
      onLongPress: onView,
      child: AppPressable(
        onTap: onTap,
        transparentSurface: true,
        enableScale: !NChatTokens.reduceMotion,
        pressedScale: AppBounce.minSafeScale,
        shape: const StadiumBorder(),
        clipBehavior: Clip.none,
        constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
        splashColor: Colors.transparent,
        child: Align(
          alignment: Alignment.topCenter,
          widthFactor: 1,
          heightFactor: 1,
          child: Container(
            margin: const EdgeInsets.symmetric(vertical: 2),
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.sm,
              vertical: AppSpacing.xs,
            ),
            decoration: ShapeDecoration(
              color: mine ? look.reactionBackground : palette.layer,
              shape: StadiumBorder(
                side: BorderSide(
                  color: mine ? palette.accentBorder : palette.hairline,
                ),
              ),
            ),
            child: Semantics(
              selected: mine,
              excludeSemantics: true,
              label: '$emoji $number',
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    emoji,
                    textScaler: TextScaler.noScaling,
                    style: TextStyle(
                      fontSize: 17,
                      height: 1.2,
                      color: palette.text,
                      fontFamilyFallback: AppTokens.emojiFallback,
                    ),
                  ),
                  if (count > 1) ...[
                    const SizedBox(width: AppSpacing.xs),
                    Flexible(
                      child: Text(
                        number,
                        style: palette.typography.caption.copyWith(
                          fontWeight: FontWeight.w600,
                          color: mine ? palette.accent : palette.textSub,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
    if (look.animationIntensity == 0 || MediaQuery.disableAnimationsOf(context))
      return chip;
    return TweenAnimationBuilder<double>(
      key: ValueKey((count, mine)),
      duration: look.duration,
      curve: NovaMotion.spring,
      tween: Tween(begin: .78, end: 1),
      child: chip,
      builder: (_, scale, child) => Transform.scale(scale: scale, child: child),
    );
  }
}
