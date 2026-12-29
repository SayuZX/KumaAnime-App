import 'package:material_ui/material_ui.dart';
import 'package:flutter/semantics.dart' show CustomSemanticsAction;
import 'package:flutter/services.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/cosmetics/widgets/nova_nameplate.dart';
import 'package:kumaanime/features/nchat/home/widgets/conversation_preview.dart';
import 'package:kumaanime/features/nchat/home/widgets/highlight.dart';
import 'package:kumaanime/features/nchat/settings/appearance/appearance.dart';
import 'package:kumaanime/features/nchat/settings/controllers/settings.dart';
import 'package:kumaanime/core/messages/messageModels.dart';
import 'package:kumaanime/core/messages/nchatModels.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatChrome.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatTokens.dart';
import 'package:kumaanime/ui/android/pages/messages/nchatBadge.dart';

Map<String, String> nchatGroupPeer(Conversation conversation) => {
  'uid': conversation.ownerId,
  'nickname': conversation.name,
  'avatar': conversation.avatar,
  'description': conversation.description,
  'kind': conversation.kind,
  'visibility': conversation.visibility,
  'ownerId': conversation.ownerId,
  'subscriberCount': '${conversation.subscriberCount}',
  'verified': '${conversation.verified}',
};

class NChatSwipeAction {
  const NChatSwipeAction({
    required this.icon,
    required this.label,
    required this.tint,
    required this.onTap,
  });

  final Object icon;
  final String label;
  final Color tint;
  final VoidCallback onTap;
}

class NChatSwipeTile extends StatefulWidget {
  const NChatSwipeTile({
    super.key,
    required this.itemKey,
    required this.child,
    this.actions = const <NChatSwipeAction>[],
    this.startActions = const <NChatSwipeAction>[],
    this.quickAction,
    this.enabled = true,
  });

  final Key itemKey;
  final Widget child;
  final List<NChatSwipeAction> actions;
  final List<NChatSwipeAction> startActions;
  final NChatSwipeAction? quickAction;
  final bool enabled;

  @override
  State<NChatSwipeTile> createState() => _NChatSwipeTileState();
}

class _NChatSwipeTileState extends State<NChatSwipeTile>
    with SingleTickerProviderStateMixin {
  late final AnimationController _offset;
  bool _armed = false;
  double _closingSign = 0;

  @override
  void initState() {
    super.initState();
    _offset = AnimationController.unbounded(vsync: this);
  }

  @override
  void didUpdateWidget(NChatSwipeTile oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.enabled ||
        widget.itemKey != oldWidget.itemKey ||
        widget.actions.length != oldWidget.actions.length ||
        widget.startActions.length != oldWidget.startActions.length) {
      _armed = false;
      _offset.value = 0;
    }
  }

  @override
  void dispose() {
    _offset.dispose();
    super.dispose();
  }

  void _settle(double value) {
    _armed = false;
    _closingSign = value == 0 ? _offset.value.sign : 0;
    if (_offset.value == value ||
        NChatTokens.reduceMotion ||
        MediaQuery.disableAnimationsOf(context)) {
      _offset.value = value;
    } else {
      _offset.animateTo(
        value,
        duration: NovaMotion.settle,
        curve: NovaMotion.spring,
      );
    }
  }

  void _close() => _settle(0);

  void _run(NChatSwipeAction action) {
    _close();
    action.onTap();
  }

  void _end(double velocity, double start, double end) {
    final quick = widget.quickAction;
    if (_armed && quick != null && velocity > -400) {
      _run(quick);
      return;
    }
    final offset = _offset.value;
    final extent = offset > 0 ? start : end;
    final speed = velocity * offset.sign;
    final reveal =
        speed > 400 || (speed > -400 && offset.abs() >= extent * .45);
    _settle(reveal ? offset.sign * extent : 0);
  }

  @override
  Widget build(BuildContext context) {
    final quick = widget.quickAction;
    if (!widget.enabled ||
        (widget.actions.isEmpty &&
            widget.startActions.isEmpty &&
            quick == null)) {
      return widget.child;
    }
    final sign = Directionality.of(context) == TextDirection.rtl ? -1.0 : 1.0;
    return Semantics(
      customSemanticsActions: {
        if (quick != null)
          CustomSemanticsAction(label: quick.label): () => _run(quick),
        for (final action in widget.startActions)
          CustomSemanticsAction(label: action.label): () => _run(action),
        for (final action in widget.actions)
          CustomSemanticsAction(label: action.label): () => _run(action),
      },
      child: LayoutBuilder(
        builder: (context, constraints) {
          final width = constraints.maxWidth;
          final buttonWidth =
              (MediaQuery.textScalerOf(context).scale(12) * 6 + 4).clamp(
                76.0,
                112.0,
              );
          double extent(int count) =>
              (count * buttonWidth).clamp(0.0, width * .68);
          final start = extent(widget.startActions.length);
          final end = extent(widget.actions.length);
          final extra = quick == null
              ? 0.0
              : (width - start).clamp(0.0, NChatTokens.swipeReplyMax);
          final trigger = start + extra * .80;
          late final startButtons = _rail(widget.startActions);
          late final endButtons = _rail(widget.actions);
          return GestureDetector(
            behavior: HitTestBehavior.opaque,
            onHorizontalDragStart: (_) {
              _offset.stop();
              _armed = false;
              _closingSign = 0;
            },
            onHorizontalDragUpdate: (event) {
              final next = (_offset.value + sign * event.delta.dx).clamp(
                -end,
                start + extra,
              );
              final armed = quick != null && next >= trigger;
              if (armed && !_armed) HapticFeedback.selectionClick();
              _armed = armed;
              _offset.value = next;
            },
            onHorizontalDragEnd: (event) =>
                _end(sign * event.velocity.pixelsPerSecond.dx, start, end),
            onHorizontalDragCancel: _close,
            child: AnimatedBuilder(
              animation: _offset,
              child: RepaintBoundary(child: widget.child),
              builder: (context, child) {
                // Do not expose the opposite rail during the spring's return.
                final offset = _closingSign * _offset.value < 0
                    ? 0.0
                    : _offset.value.clamp(-end, start + extra);
                final leading = offset > 0;
                late final actions = leading ? startButtons : endButtons;
                final distance = offset.abs();
                final rail = leading ? start : end;
                final showQuick =
                    leading && (_armed || widget.startActions.isEmpty);
                return TapRegion(
                  enabled: offset != 0,
                  onTapOutside: (_) => _close(),
                  child: ClipRect(
                    child: Stack(
                      children: [
                        if (offset != 0)
                          PositionedDirectional(
                            top: 0,
                            bottom: 0,
                            start: leading ? 0 : null,
                            end: leading ? null : 0,
                            width: distance,
                            child: ClipRect(
                              child: OverflowBox(
                                alignment: leading
                                    ? AlignmentDirectional.centerEnd
                                    : AlignmentDirectional.centerStart,
                                minWidth: distance > rail ? distance : rail,
                                maxWidth: distance > rail ? distance : rail,
                                child: showQuick && quick != null
                                    ? SizedBox.expand(child: _button(quick))
                                    : actions,
                              ),
                            ),
                          ),
                        Transform.translate(
                          key: widget.itemKey,
                          offset: Offset(sign * offset, 0),
                          child: IgnorePointer(
                            ignoring: offset != 0,
                            child: child,
                          ),
                        ),
                        if (offset != 0)
                          PositionedDirectional(
                            start: leading ? distance : 0,
                            end: leading ? 0 : distance,
                            top: 0,
                            bottom: 0,
                            child: GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              excludeFromSemantics: true,
                              onTap: _close,
                            ),
                          ),
                      ],
                    ),
                  ),
                );
              },
            ),
          );
        },
      ),
    );
  }

  Widget _rail(List<NChatSwipeAction> actions) => Row(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [for (final action in actions) Expanded(child: _button(action))],
  );

  Widget _button(NChatSwipeAction action) {
    final color = AppColors.foreground(action.tint);
    return Material(
      color: action.tint,
      child: InkWell(
        onTap: () => _run(action),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xs),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              AppIcon(action.icon, size: AppIconSize.md, color: color),
              const SizedBox(height: AppSpacing.xs),
              Flexible(
                child: Text(
                  action.label,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: context.appColors.typography.caption.copyWith(
                    color: color,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class NChatInboxRow extends StatelessWidget {
  const NChatInboxRow({
    super.key,
    required this.avatar,
    required this.avatarSize,
    this.userId,
    required this.child,
    required this.onTap,
    this.onLongPressAt,
    this.selected = false,
  });

  final Widget avatar;
  final double avatarSize;
  final String? userId;
  final Widget child;
  final VoidCallback? onTap;
  final ValueChanged<Offset>? onLongPressAt;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final palette = context.appColors;
    const gutter = AppSpacing.lg;
    final menu = onLongPressAt;
    void openMenu() {
      final box = context.findRenderObject() as RenderBox;
      menu!(box.localToGlobal(box.size.center(Offset.zero)));
    }

    final look = NChatLook.of(context);
    final settings = NChatSettings.instance;
    final decorate =
        !settings.flag('disableDecorations') && !settings.flag('dataSaver');
    final identity = Padding(
      padding: EdgeInsets.symmetric(
        horizontal: gutter,
        vertical: AppSpacing.md + look.listDensity * AppSpacing.xs,
      ),
      child: Row(
        children: [
          avatar,
          const SizedBox(width: AppSpacing.md),
          Expanded(child: child),
        ],
      ),
    );
    final content = Semantics(
      button: onTap != null,
      onTap: onTap,
      selected: selected,
      onLongPress: menu == null ? null : openMenu,
      child: AppPressable(
        excludeFromSemantics: true,
        onTap: onTap,
        onLongPressStart: menu == null ? null : (d) => menu(d.globalPosition),
        onSecondaryTapUp: menu == null ? null : (d) => menu(d.globalPosition),
        selected: selected,
        enableScale: false,
        color: palette.background,
        selectedColor: palette.accentSoft,
        borderRadius: BorderRadius.zero,
        clipBehavior: Clip.none,
        child: Stack(
          children: [
            if (userId == null || !decorate)
              identity
            else
              NovaNameplate(uid: userId, animate: false, child: identity),
            PositionedDirectional(
              start: gutter + avatarSize + AppSpacing.md,
              end: 0,
              bottom: 0,
              child: Divider(height: 1, thickness: 0, color: palette.hairline),
            ),
          ],
        ),
      ),
    );
    if (menu == null) return content;
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.f10, shift: true): openMenu,
        const SingleActivator(LogicalKeyboardKey.contextMenu): openMenu,
      },
      child: content,
    );
  }
}

class NChatConversationTile extends StatelessWidget {
  const NChatConversationTile({
    super.key,
    required this.name,
    required this.preview,
    required this.time,
    this.avatar = '',
    this.userId,
    this.unread = 0,
    this.kind = NChatKind.direct,
    this.pinned = false,
    this.muted = false,
    this.verified = false,
    this.role = '',
    this.clanTag = '',
    this.online = false,
    this.delivery,
    this.mine = false,
    this.selected = false,
    this.active = false,
    this.typing = false,
    this.recordingUntil,
    this.draft = '',
    this.mentioned = false,
    this.heroTag,
    this.highlight = '',
    this.decorationId = '',
    this.frameId = '',
    required this.onTap,
    this.onLongPressAt,
  });

  final String name;
  final String preview;
  final String time;
  final String avatar;
  final String? userId;
  final int unread;
  final NChatKind kind;
  final bool pinned;
  final bool muted;
  final bool verified;
  final String role;
  final String clanTag;
  final bool online;
  final NChatDelivery? delivery;
  final bool mine;
  final bool selected;
  final bool active;
  final bool typing;
  final DateTime? recordingUntil;
  final String draft;
  final bool mentioned;
  final String? heroTag;
  final String highlight;
  final String decorationId;
  final String frameId;
  final VoidCallback onTap;
  final void Function(Offset globalPosition)? onLongPressAt;

  @override
  Widget build(BuildContext context) {
    final palette = context.appColors;
    final loc = AppLocalizations.of(context);
    final hasUnread = unread > 0;
    final tick = mine && !typing && draft.isEmpty ? delivery : null;
    final compact =
        MediaQuery.textScalerOf(context).scale(14) >= 20 ||
        MediaQuery.sizeOf(context).width < 312;
    final look = NChatLook.of(context);
    final avatarSize =
        (AppSpacing.touchTarget * look.avatarSize / NChatTokens.avatarSize)
            .clamp(36.0, 64.0);
    final duration =
        NChatTokens.reduceMotion || MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : NChatTokens.fast;
    final metadata = Wrap(
      alignment: compact ? WrapAlignment.start : WrapAlignment.end,
      spacing: AppSpacing.xs,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        if (pinned)
          Semantics(
            label: loc.ncPinnedSection,
            child: AppIcon(
              AppIcons.pin,
              size: AppIconSize.xs,
              color: palette.textSub,
            ),
          ),
        if (mentioned)
          Semantics(
            label: loc.homeMention,
            child: AppIcon(
              AppIcons.mailAtSign01,
              size: AppIconSize.sm,
              color: look.accent,
            ),
          ),
        AnimatedSwitcher(
          duration: duration,
          child: muted
              ? Semantics(
                  label: loc.novaInboxMuted,
                  child: AppIcon(
                    AppIcons.notificationOff01,
                    size: AppIconSize.xs,
                    color: palette.textSub,
                  ),
                )
              : null,
        ),
        AnimatedSwitcher(
          duration: duration,
          transitionBuilder: (child, a) => FadeTransition(
            opacity: a,
            child: ScaleTransition(scale: a, child: child),
          ),
          child: !hasUnread
              ? null
              : Semantics(
                  key: ValueKey(unread),
                  label: loc.ncUnreadCount(unread),
                  excludeSemantics: true,
                  child: FluentBadge(
                    label: unread > 99 ? '99+' : '$unread',
                    color: muted ? palette.layerAlt : look.accent,
                    textColor: muted
                        ? palette.text
                        : AppColors.foreground(look.accent),
                  ),
                ),
        ),
      ],
    );
    final timestamp = Text(
      time,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: palette.typography.caption.copyWith(
        fontFeatures: const [FontFeature.tabularFigures()],
        color: hasUnread && !muted ? palette.accent : palette.textSub,
        fontSize: 13,
        fontWeight: hasUnread && !muted ? FontWeight.w600 : FontWeight.w400,
      ),
    );
    final hasMetadata = pinned || muted || hasUnread || mentioned;
    final icon = _InboxAvatar(
      avatar: avatar,
      name: name,
      userId: userId,
      decorationId: decorationId,
      frameId: frameId,
      selected: selected,
      online: online,
      kind: kind,
      size: avatarSize,
    );
    return NChatInboxRow(
      userId: kind == NChatKind.direct ? userId : null,
      onTap: onTap,
      onLongPressAt: onLongPressAt,
      selected: selected || active,
      avatarSize: avatarSize,
      avatar: heroTag == null || duration == Duration.zero
          ? icon
          : Hero(tag: heroTag!, transitionOnUserGestures: true, child: icon),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: _IdentityLine(
                  name: name,
                  highlight: highlight,
                  verified: verified,
                  role: role,
                  clanTag: clanTag,
                  style: palette.typography.subtitle.copyWith(
                    fontWeight: hasUnread ? FontWeight.w700 : FontWeight.w600,
                  ),
                ),
              ),
              if (!compact && time.isNotEmpty) ...[
                const SizedBox(width: AppSpacing.sm),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 104),
                  child: timestamp,
                ),
              ],
            ],
          ),
          const SizedBox(height: AppSpacing.xs),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (tick != null) ...[
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: NChatReceiptIcon(
                    delivery: tick,
                    color: palette.textSub,
                    readColor: palette.accent,
                    size: 16,
                  ),
                ),
                const SizedBox(width: AppSpacing.xs),
              ],
              Expanded(
                child: ConversationPreview(
                  typing: typing,
                  recordingUntil: recordingUntil,
                  preview: preview,
                  draft: draft,
                  strong: hasUnread && !muted,
                ),
              ),
              if (!compact && hasMetadata) ...[
                const SizedBox(width: AppSpacing.sm),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 116),
                  child: metadata,
                ),
              ],
            ],
          ),
          if (compact && (time.isNotEmpty || hasMetadata))
            Padding(
              padding: const EdgeInsets.only(top: AppSpacing.xs),
              child: Wrap(
                spacing: AppSpacing.sm,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  if (time.isNotEmpty) timestamp,
                  if (hasMetadata) metadata,
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _InboxAvatar extends StatelessWidget {
  const _InboxAvatar({
    required this.name,
    required this.avatar,
    required this.userId,
    required this.online,
    required this.decorationId,
    required this.frameId,
    required this.size,
    this.selected = false,
    this.kind = NChatKind.direct,
  });

  final String name;
  final String avatar;
  final String? userId;
  final bool online;
  final String decorationId;
  final String frameId;
  final double size;
  final bool selected;
  final NChatKind kind;

  @override
  Widget build(BuildContext context) {
    final palette = context.appColors;
    final loc = AppLocalizations.of(context);
    final settings = NChatSettings.instance;
    final decorations =
        !settings.flag('disableDecorations') && !settings.flag('dataSaver');
    final group = kind == NChatKind.group;
    final channel = kind == NChatKind.channel;
    final status = group
        ? loc.ncKindGroup
        : channel
        ? loc.ncKindChannel
        : online
        ? loc.ncOnline
        : null;
    return Semantics(
      label: status,
      excludeSemantics: true,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          TickerMode(
            enabled:
                decorations &&
                !NChatTokens.reduceMotion &&
                !MediaQuery.disableAnimationsOf(context),
            child: FluentAvatar(
              avatar: avatar,
              name: name,
              userId: group || channel ? null : userId,
              inChat: true,
              size: size,
              online: online && !selected && !group && !channel,
              decorationId: group || channel || !decorations
                  ? ''
                  : decorationId,
              frameId: group || channel || !decorations ? '' : frameId,
            ),
          ),
          if (selected || group || channel)
            PositionedDirectional(
              end: -2,
              bottom: -2,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: selected ? NChatTokens.accent : palette.layer,
                  border: Border.all(color: palette.background, width: 2),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(3),
                  child: AppIcon(
                    selected
                        ? AppIcons.tick02
                        : group
                        ? AppIcons.userGroup
                        : AppIcons.megaphone01,
                    color: selected ? NChatTokens.onAccent : NChatTokens.accent,
                    size: AppIconSize.xs,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _IdentityLine extends StatelessWidget {
  const _IdentityLine({
    required this.name,
    required this.verified,
    required this.role,
    required this.clanTag,
    required this.style,
    required this.highlight,
  });

  final String name;
  final bool verified;
  final String role;
  final String clanTag;
  final TextStyle style;
  final String highlight;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Flexible(
          flex: 2,
          child: HomeHighlight(name, term: highlight, style: style),
        ),
        if (verified)
          const Padding(
            padding: EdgeInsetsDirectional.only(start: AppSpacing.xs),
            child: NChatVerifiedBadge(size: 14),
          ),
        if (NChatRoleBadge.hasBadge(role))
          Padding(
            padding: const EdgeInsetsDirectional.only(start: AppSpacing.xs),
            child: NChatRoleBadge(role: role, size: 12),
          ),
        if (clanTag.isNotEmpty)
          Flexible(
            child: Padding(
              padding: const EdgeInsetsDirectional.only(start: AppSpacing.xs),
              child: NChatClanTag(tag: clanTag),
            ),
          ),
      ],
    );
  }
}

class NChatContactTile extends StatelessWidget {
  const NChatContactTile({
    super.key,
    required this.name,
    required this.subtitle,
    this.highlight = '',
    this.avatar = '',
    this.userId,
    this.online = false,
    this.verified = false,
    this.role = '',
    this.clanTag = '',
    this.decorationId = '',
    this.frameId = '',
    required this.onTap,
  });

  final String name;
  final String subtitle;
  final String highlight;
  final String avatar;
  final String? userId;
  final bool online;
  final bool verified;
  final String role;
  final String clanTag;
  final String decorationId;
  final String frameId;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = context.appColors;
    return NChatInboxRow(
      userId: userId,
      onTap: onTap,
      avatarSize: AppSpacing.touchTarget,
      avatar: _InboxAvatar(
        avatar: avatar,
        name: name,
        userId: userId,
        size: AppSpacing.touchTarget,
        online: online,
        decorationId: decorationId,
        frameId: frameId,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          _IdentityLine(
            name: name,
            highlight: highlight,
            verified: verified,
            role: role,
            clanTag: clanTag,
            style: palette.typography.subtitle,
          ),
          if (subtitle.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: HomeHighlight(
                subtitle,
                term: highlight,
                style: palette.typography.bodySub,
              ),
            ),
        ],
      ),
    );
  }
}

class NChatRoleChip extends StatelessWidget {
  const NChatRoleChip({super.key, required this.label, required this.color});

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final palette = context.appColors;
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.sm + 2,
        vertical: AppSpacing.xs + 1,
      ),
      decoration: BoxDecoration(
        color: palette.layerAlt,
        borderRadius: BorderRadius.circular(AppRadius.sm),
        border: Border.all(color: palette.stroke),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 10,
            height: 10,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
          const SizedBox(width: AppSpacing.sm - 2),
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: palette.typography.caption.copyWith(
                color: palette.text,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class NChatColorSwatch {
  const NChatColorSwatch({
    required this.id,
    required this.color,
    required this.label,
  });

  final String id;
  final Color color;
  final String label;
}

class NChatColorSwatchRow extends StatelessWidget {
  const NChatColorSwatchRow({
    super.key,
    required this.options,
    required this.selectedId,
    required this.onSelected,
    this.size = 40,
  });

  final List<NChatColorSwatch> options;
  final String selectedId;
  final ValueChanged<String> onSelected;
  final double size;

  @override
  Widget build(BuildContext context) {
    final palette = context.appColors;
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
      child: Row(
        children: [
          for (final option in options)
            Padding(
              padding: const EdgeInsetsDirectional.only(end: AppSpacing.sm),
              child: Tooltip(
                message: option.label,
                child: AppPressable(
                  onTap: () => onSelected(option.id),
                  selected: option.id == selectedId,
                  semanticsLabel: option.label,
                  color: palette.layer,
                  selectedColor: palette.layer,
                  selectedBorderColor: option.color,
                  shape: const CircleBorder(),
                  constraints: const BoxConstraints(
                    minHeight: kMinInteractiveDimension,
                    minWidth: kMinInteractiveDimension,
                  ),
                  child: Center(
                    widthFactor: 1,
                    heightFactor: 1,
                    child: SizedBox.square(
                      dimension: size,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: option.color,
                        ),
                        child: option.id == selectedId
                            ? AppIcon(
                                AppIcons.tick02,
                                size: size * 0.5,
                                color: AppColors.foreground(option.color),
                              )
                            : null,
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
