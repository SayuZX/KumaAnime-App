import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/cosmetics/widgets/nova_nameplate.dart';
import 'package:kumaanime/features/nchat/settings/appearance/appearance.dart';
import 'package:kumaanime/features/nchat/chat_room/widgets/indicators/typing.dart';
import 'package:kumaanime/core/messages/nchatModels.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatTokens.dart';
import 'package:kumaanime/ui/android/pages/messages/nchatBadge.dart';

class NChatFloatingHeader extends StatelessWidget {
  const NChatFloatingHeader({
    super.key,
    required this.title,
    this.subtitle = '',
    this.avatar = '',
    this.userId,
    this.decorationId = '',
    this.frameId = '',
    this.verified = false,
    this.role = '',
    this.level = 0,
    this.clanTag = '',
    this.showBack = true,
    this.online = false,
    this.typing = false,
    this.onBack,
    this.onTapTitle,
    this.actions = const <Widget>[],
    this.showAvatar = true,
    this.avatarHeroTag,
    this.animatedActivity = false,
  });

  final String title;
  final String subtitle;
  final String avatar;
  final String? userId;
  final String decorationId;
  final String frameId;
  final bool verified;
  final String role;
  final int level;
  final String clanTag;
  final bool showBack;
  final bool online;
  final bool typing;
  final bool showAvatar;
  final String? avatarHeroTag;
  final bool animatedActivity;
  final VoidCallback? onBack;
  final VoidCallback? onTapTitle;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final palette = context.appColors;
    final bar = Material(
      color: Colors.transparent,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final inset = constraints.maxWidth >= 600
              ? AppSpacing.lg
              : AppSpacing.xs;
          final leading = showBack ? kMinInteractiveDimension : AppSpacing.md;
          final actionSpace = (constraints.maxWidth - inset * 2 - leading - 100)
              .clamp(kMinInteractiveDimension, double.infinity);
          return Padding(
            padding: EdgeInsets.symmetric(horizontal: inset),
            child: Row(
              children: [
                if (showBack)
                  AppIconButton(
                    icon: Directionality.of(context) == TextDirection.rtl
                        ? NovaIcons.chevronRight
                        : NovaIcons.chevronLeft,
                    color: palette.accent,
                    size: kMinInteractiveDimension,
                    tooltip: MaterialLocalizations.of(context)
                        .backButtonTooltip,
                    onPressed: onBack ?? () => Navigator.of(context).maybePop(),
                  )
                else
                  SizedBox(width: leading),
                Expanded(
                  child: InkWell(
                    onTap: onTapTitle,
                    borderRadius: BorderRadius.circular(AppRadius.md),
                    child: _identity(context),
                  ),
                ),
                if (actions.isNotEmpty)
                  ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: actionSpace),
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      reverse: true,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          for (final action in actions)
                            SizedBox.square(
                              dimension: kMinInteractiveDimension,
                              child: action,
                            ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          );
        },
      ),
    );
    final scaled = MediaQuery.textScalerOf(context).scale(16) > 20;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: avatarHeroTag == null
            ? palette.layer
            : NChatLook.of(context).surface,
        border: Border(bottom: BorderSide(color: palette.stroke, width: .5)),
      ),
      child: SafeArea(
        bottom: false,
        child: SizedBox(height: scaled ? 62 : 54, child: bar),
      ),
    );
  }

  Widget _identity(BuildContext context) {
    final palette = context.appColors;
    final status = typing ? AppLocalizations.of(context).ncTyping : subtitle;
    final badges = NChatIdentityBadges.hasAny(
      verified: verified,
      role: role,
      level: level,
      clanTag: clanTag,
    );
    return Row(
      children: [
        if (showAvatar) ...[
          ExcludeSemantics(
            child: Builder(
              builder: (context) {
                final motion =
                    !NChatTokens.reduceMotion &&
                    !MediaQuery.disableAnimationsOf(context);
                final face = TickerMode(
                  enabled: motion,
                  child: FluentAvatar(
                    avatar: avatar,
                    name: title,
                    userId: userId,
                    inChat: true,
                    size: avatarHeroTag == null
                        ? 36
                        : NChatLook.of(context).avatarSize.clamp(28.0, 44.0),
                    online: online,
                    decorationId: decorationId,
                    frameId: frameId,
                  ),
                );
                return avatarHeroTag != null && motion
                    ? Hero(tag: avatarHeroTag!, child: face)
                    : face;
              },
            ),
          ),
          const SizedBox(width: AppSpacing.sm),
        ],
        Expanded(
          child: MediaQuery.withClampedTextScaling(
            maxScaleFactor: status.isEmpty ? 2 : 1.45,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Flexible(
                      child: NovaNameplate(
                        uid: userId,
                        child: Text(
                          title,
                          maxLines:
                              status.isEmpty &&
                                  MediaQuery.textScalerOf(context).scale(16) <=
                                      20
                              ? 2
                              : 1,
                          overflow: TextOverflow.ellipsis,
                          style: palette.typography.subtitle.copyWith(
                            fontSize: 16,
                            height: 1.2,
                          ),
                        ),
                      ),
                    ),
                    if (badges) ...[
                      const SizedBox(width: AppSpacing.xs),
                      ConstrainedBox(
                        constraints: const BoxConstraints(
                          maxWidth: AppSpacing.touchTarget,
                        ),
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: NChatIdentityBadges(
                            verified: verified,
                            role: role,
                            level: level,
                            clanTag: clanTag,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
                if (status.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  AppSwap(
                    child: Align(
                      key: ValueKey(typing || animatedActivity),
                      alignment: AlignmentDirectional.centerStart,
                      child: animatedActivity
                          ? NChatTypingIndicator(label: status)
                          : Text(
                              status,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: palette.typography.caption.copyWith(
                                height: 1.2,
                                fontWeight: typing
                                    ? FontWeight.w600
                                    : FontWeight.w400,
                                color: typing
                                    ? palette.accent
                                    : palette.textSub,
                              ),
                            ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class NChatReceiptIcon extends StatelessWidget {
  const NChatReceiptIcon({
    super.key,
    required this.delivery,
    required this.color,
    required this.readColor,
    this.size = 16,
  });

  final NChatDelivery delivery;
  final Color color;
  final Color readColor;
  final double size;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final (icon, label) = switch (delivery) {
      NChatDelivery.sending => (AppIcons.clock01, loc.ncSending),
      NChatDelivery.sent => (AppIcons.tick02, loc.ncSent),
      NChatDelivery.delivered => (AppIcons.tickDouble01, loc.ncDelivered),
      NChatDelivery.read => (AppIcons.tickDouble01, loc.ncRead),
      NChatDelivery.failed => (AppIcons.alertCircle, loc.msgSendFailed),
    };
    final read = delivery == NChatDelivery.read;
    return Semantics(
      label: label,
      excludeSemantics: true,
      child: AppIcon(icon, size: size, color: delivery == NChatDelivery.failed
          ? context.appColors.danger : read ? readColor : color),
    );
  }
}

/// Kept as the NChat-flavoured name for the shared [FluentMenuEntry] —
/// chat call sites use this alias so they don't need to change imports.
typedef NChatMenuEntry = FluentMenuEntry;

/// Kept as the NChat-flavoured name for the shared [FluentContextMenu].
/// The widget itself lives in the kit layer so Requests and other features
/// can render the same anchored dropdown menu.
class NChatContextMenu {
  static Future<void> show(
    BuildContext context, {
    required Offset position,
    required List<NChatMenuEntry> entries,
    Widget? header,
  }) {
    return FluentContextMenu.show(
      context,
      position: position,
      entries: entries,
      header: header,
    );
  }

  /// Where an anchored dropdown should open relative to the widget holding
  /// [anchorKey] — just under its bottom-right corner, falling back to the
  /// top-right of the screen if the anchor hasn't laid out yet.
  static Offset anchorBelow(BuildContext context, GlobalKey anchorKey) {
    final media = MediaQuery.of(context);
    final object = anchorKey.currentContext?.findRenderObject();
    if (object is RenderBox && object.hasSize) {
      final origin = object.localToGlobal(Offset.zero);
      return Offset(
        origin.dx + object.size.width,
        origin.dy + object.size.height + 6,
      );
    }
    return Offset(media.size.width - AppSpacing.md, media.padding.top + 64);
  }
}

/// A "⋮" icon button that opens an [NChatContextMenu] anchored to itself —
/// the reusable foundation behind every overflow menu in NChat. [entriesBuilder]
/// is called each time the menu opens, so callers can compute entries from
/// state (permissions, current data) that's only known at tap time.
class NChatOverflowMenuButton extends StatefulWidget {
  const NChatOverflowMenuButton({
    super.key,
    required this.entriesBuilder,
    this.icon = AppIcons.moreHorizontal,
    this.tooltip,
    this.header,
    this.size = 44,
    this.iconSize = AppIconSize.md,
  });

  final List<NChatMenuEntry> Function() entriesBuilder;
  final Object icon;
  final String? tooltip;
  final Widget? header;
  final double size;
  final double iconSize;

  @override
  State<NChatOverflowMenuButton> createState() =>
      _NChatOverflowMenuButtonState();
}

class _NChatOverflowMenuButtonState extends State<NChatOverflowMenuButton> {
  final GlobalKey _anchorKey = GlobalKey();

  Future<void> _open() {
    return NChatContextMenu.show(
      context,
      position: NChatContextMenu.anchorBelow(context, _anchorKey),
      entries: widget.entriesBuilder(),
      header: widget.header,
    );
  }

  @override
  Widget build(BuildContext context) {
    return AppIconButton(
      key: _anchorKey,
      icon: widget.icon,
      tooltip:
          widget.tooltip ?? MaterialLocalizations.of(context).showMenuTooltip,
      size: widget.size,
      iconSize: widget.iconSize,
      onPressed: _open,
    );
  }
}

class NChatSectionLabel extends StatelessWidget {
  const NChatSectionLabel(
    this.text, {
    super.key,
    this.count,
    this.accent = true,
    this.padding,
  });

  final String text;
  final int? count;
  final bool accent;
  final EdgeInsetsGeometry? padding;

  @override
  Widget build(BuildContext context) {
    final palette = context.appColors;
    final color = accent ? palette.text : palette.textSub;
    final gutter = AppSpacing.gutter(MediaQuery.sizeOf(context).width);
    return Padding(
      padding:
          padding ??
          EdgeInsets.fromLTRB(gutter, AppSpacing.md, gutter, AppSpacing.sm),
      child: Row(
        children: [
          Flexible(
            child: Semantics(
              header: true,
              child: Text(
                text,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: palette.typography.bodyStrong.copyWith(color: color),
              ),
            ),
          ),
          if (count != null) ...[
            const SizedBox(width: AppSpacing.sm),
            FluentBadge(
              label: '$count',
              color: accent ? NChatTokens.chipSelectedSurface : palette.layer,
              textColor: palette.text,
            ),
          ],
        ],
      ),
    );
  }
}

class NChatStandingTrack extends StatelessWidget {
  const NChatStandingTrack({
    super.key,
    required this.standing,
    required this.labels,
  });

  final NChatStanding standing;
  final List<String> labels;

  static Object iconOf(NChatStanding value) => switch (value) {
    NChatStanding.allGood => AppIcons.securityCheck,
    NChatStanding.limited => AppIcons.hourglass,
    NChatStanding.veryLimited => AppIcons.squareLock02,
    NChatStanding.atRisk => AppIcons.alert02,
    NChatStanding.suspended => AppIcons.userBlock01,
  };

  static Color colorOf(AppColors palette, NChatStanding value) => switch (value) {
    NChatStanding.allGood => palette.success,
    NChatStanding.limited => palette.warning,
    NChatStanding.veryLimited => Color.lerp(palette.warning, palette.danger, .35)!,
    NChatStanding.atRisk => Color.lerp(palette.warning, palette.danger, .7)!,
    NChatStanding.suspended => palette.danger,
  };

  @override
  Widget build(BuildContext context) {
    final palette = context.appColors;
    const steps = NChatStanding.values;
    final tint = colorOf(palette, standing);
    final duration = MediaQuery.disableAnimationsOf(context) ? Duration.zero : NChatTokens.normal;
    final caption = palette.typography.caption;
    final em = MediaQuery.textScalerOf(context).scale(caption.fontSize!);
    return LayoutBuilder(
      builder: (context, constraints) {
        final vertical = constraints.maxWidth < steps.length * em *
            (Localizations.localeOf(context).languageCode == 'id' ? 7 : 5.25);
        Widget marker(int index) {
          final selected = index == standing.index;
          Widget line(int segment) => Expanded(
            child: AnimatedContainer(
              duration: duration,
              curve: AppAnimations.curve,
              width: vertical ? 2 : null,
              height: vertical ? null : 2,
              color: segment < 0 || segment >= steps.length - 1
                  ? Colors.transparent
                  : segment < standing.index ? tint : palette.stroke,
            ),
          );
          return SizedBox(
            width: vertical ? AppSpacing.xxxl : null,
            height: vertical
                ? (em * caption.height! + AppSpacing.sm).clamp(
                    28.0,
                    double.infinity,
                  )
                : AppSpacing.xxxl,
            child: Flex(
              direction: vertical ? Axis.vertical : Axis.horizontal,
              children: [
                line(index - 1),
                AnimatedContainer(
                  duration: duration,
                  curve: AppAnimations.curve,
                  width: selected ? AppIconSize.md : AppSpacing.sm,
                  height: selected ? AppIconSize.md : AppSpacing.sm,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: selected || index < standing.index ? tint : palette.strokeStrong,
                  ),
                  child: selected
                      ? AppIcon(
                          standing == NChatStanding.allGood
                              ? AppIcons.tick02
                              : AppIcons.alertCircle,
                          size: AppIconSize.xs,
                          color: AppColors.foreground(tint),
                        )
                      : null,
                ),
                line(index),
              ],
            ),
          );
        }

        Widget step(int index) {
          final selected = index == standing.index;
          final label = Text(
            labels[index],
            textAlign: vertical ? TextAlign.start : TextAlign.center,
            style: selected
                ? caption.copyWith(
                    color: palette.text,
                    fontWeight: FontWeight.w700,
                  )
                : caption,
          );
          return Semantics(
            selected: selected,
            child: vertical
                ? Row(
                    children: [
                      marker(index),
                      const SizedBox(width: AppSpacing.sm),
                      Expanded(child: label),
                    ],
                  )
                : Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      marker(index),
                      const SizedBox(height: AppSpacing.xs),
                      label,
                    ],
                  ),
          );
        }

        return Flex(
          direction: vertical ? Axis.vertical : Axis.horizontal,
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (var i = 0; i < steps.length; i++)
              if (vertical) step(i) else Expanded(child: step(i)),
          ],
        );
      },
    );
  }
}

class NChatScrollToBottomFab extends StatelessWidget {
  const NChatScrollToBottomFab({
    super.key,
    required this.onTap,
    this.badge = 0,
  });

  final VoidCallback onTap;
  final int badge;

  @override
  Widget build(BuildContext context) {
    final palette = context.appColors;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Tooltip(
          message: AppLocalizations.of(context).ncJumpToLatest,
          child: AppPressable(
            onTap: onTap,
            semanticsLabel: AppLocalizations.of(context).ncJumpToLatest,
            pressedScale: 0.95,
            color: NChatTokens.floatSolid,
            borderColor: palette.stroke,
            shape: const CircleBorder(),
            shadows: AppTokens.shadow(1),
            constraints: const BoxConstraints.tightFor(
              width: kMinInteractiveDimension,
              height: kMinInteractiveDimension,
            ),
            child: Center(
              child: AppIcon(
                NovaIcons.chevronDown,
                size: AppIconSize.md,
                color: palette.text,
              ),
            ),
          ),
        ),
        if (badge > 0)
          Positioned(
            top: -3,
            right: -3,
            child: IgnorePointer(
              child: Semantics(
                label: AppLocalizations.of(context).ncUnreadCount(badge),
                excludeSemantics: true,
                child: FluentBadge(label: badge > 99 ? '99+' : '$badge'),
              ),
            ),
          ),
      ],
    );
  }
}
