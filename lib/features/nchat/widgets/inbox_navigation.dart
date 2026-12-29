import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/messages/nchatAccountService.dart';
import 'package:kumaanime/core/social/socialService.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/nchat/controllers/inbox_spaces.dart';
import 'package:kumaanime/features/nchat/settings/appearance/appearance.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatTokens.dart';

class InboxNavigation extends StatefulWidget {
  const InboxNavigation({
    super.key,
    required this.active,
    required this.indicators,
    required this.onSelected,
    this.hidden = const {},
  });
  final InboxSpace active;
  final Map<InboxSpace, InboxIndicator> indicators;
  final ValueChanged<InboxSpace> onSelected;
  final Set<String> hidden;

  @override
  State<InboxNavigation> createState() => _InboxNavigationState();
}

class _InboxNavigationState extends State<InboxNavigation> {
  final _keys = {for (final space in InboxSpace.values) space: GlobalKey()};
  final _rail = GlobalKey();
  Rect? _target;
  void _measure(Duration _) {
    if (!mounted) return;
    final rail = _rail.currentContext?.findRenderObject();
    final item = _keys[widget.active]?.currentContext?.findRenderObject();
    if (item is! RenderBox || rail is! RenderBox || !item.hasSize) return;
    final origin = item.localToGlobal(Offset.zero, ancestor: rail);
    final rect = Rect.fromLTWH(
      origin.dx,
      origin.dy + AppSpacing.xs,
      item.size.width,
      item.size.height - AppSpacing.sm,
    );
    if (rect != _target) setState(() => _target = rect);
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final look = NChatLook.of(context);
    final duration =
        NChatTokens.reduceMotion || MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : NChatTokens.normal;
    WidgetsBinding.instance.addPostFrameCallback(_measure);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
      child: LayoutBuilder(
        builder: (_, bounds) => SingleChildScrollView(
          primary: false,
          scrollDirection: Axis.horizontal,
          child: ConstrainedBox(
            constraints: BoxConstraints(minWidth: bounds.maxWidth),
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: colors.layerAlt,
                borderRadius: BorderRadius.circular(AppRadius.pill),
              ),
              child: Stack(
                key: _rail,
                fit: StackFit.passthrough,
                children: [
                  if (_target case final rect?)
                    AnimatedPositioned.fromRect(
                      rect: rect,
                      duration: duration,
                      curve: AppAnimations.curve,
                      child: DecoratedBox(
                        decoration: ShapeDecoration(
                          shape: const StadiumBorder(),
                          color: look.accent,
                        ),
                      ),
                    ),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                    children: [
                      for (final tab in InboxSpace.values)
                        if (tab == InboxSpace.chats ||
                            !widget.hidden.contains('space:${tab.name}'))
                          _Capsule(
                            key: _keys[tab],
                            tab: tab,
                            active: tab == widget.active,
                            indicator: widget.indicators[tab],
                            onTap: () => widget.onSelected(tab),
                          ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Capsule extends StatefulWidget {
  const _Capsule({
    super.key,
    required this.tab,
    required this.active,
    required this.indicator,
    required this.onTap,
  });
  final InboxSpace tab;
  final bool active;
  final InboxIndicator? indicator;
  final VoidCallback onTap;

  @override
  State<_Capsule> createState() => _CapsuleState();
}

class _CapsuleState extends State<_Capsule> {
  @override
  void initState() {
    super.initState();
    if (widget.active) _reveal();
  }

  @override
  void didUpdateWidget(_Capsule oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.active && !oldWidget.active) _reveal();
  }

  void _reveal() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !widget.active) return;
      Scrollable.of(context).position.ensureVisible(
        context.findRenderObject()!,
        alignment: .5,
        duration:
            NChatTokens.reduceMotion || MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : NChatTokens.normal,
        curve: AppAnimations.curve,
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.appColors;
    final loc = AppLocalizations.of(context);
    final look = NChatLook.of(context);
    final label = widget.tab.label(loc);
    final icon = switch (widget.tab) {
      InboxSpace.chats => AppIcons.message01,
      InboxSpace.groups => AppIcons.userGroup,
      InboxSpace.communities => AppIcons.global,
      InboxSpace.clans => AppIcons.shield01,
    };
    final showIcon =
        look.navigation == 'compact' ||
        look.navigation == 'labeled' ||
        look.icons == 'filled' ||
        look.icons == 'active' && widget.active;
    final unread = widget.indicator?.unread ?? 0;
    final board = widget.indicator?.board ?? false;
    final ink = widget.active
        ? AppColors.foreground(look.accent)
        : palette.text;
    final motion =
        NChatTokens.reduceMotion || MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : NChatTokens.fast;
    return Semantics(
      selected: widget.active,
      button: true,
      label: [
        label,
        if (unread > 0) loc.ncUnreadCount(unread),
        if (board) boardUpdateLabel(loc),
      ].join(', '),
      onTap: widget.onTap,
      excludeSemantics: true,
      child: TextButton(
        style: TextButton.styleFrom(
          minimumSize: const Size(AppSpacing.touchTarget, 36),
          tapTargetSize: MaterialTapTargetSize.padded,
          visualDensity: VisualDensity.standard,
          padding: const EdgeInsets.symmetric(
            horizontal: 10,
            vertical: AppSpacing.xs,
          ),
          shape: const StadiumBorder(),
          animationDuration: motion,
          foregroundColor: ink,
          backgroundColor: Colors.transparent,
          textStyle: palette.typography.bodySub.copyWith(
            fontFamily: Theme.of(context).textTheme.bodyMedium?.fontFamily,
            fontWeight: FontWeight.w600,
          ),
        ),
        onPressed: widget.onTap,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (showIcon) ...[
              AppIcon(
                icon,
                size: AppIconSize.sm,
                color: ink,
                active:
                    look.icons == 'filled' ||
                    look.icons == 'active' && widget.active,
              ),
              if (look.navigation != 'compact')
                const SizedBox(width: AppSpacing.xs),
            ],
            if (look.navigation != 'compact') Text(label),
            if (unread > 0) ...[
              const SizedBox(width: AppSpacing.xs),
              FluentBadge(
                label: unread > 99 ? '99+' : '$unread',
                color: widget.active ? palette.onAccent : palette.accent,
                textColor: widget.active ? palette.accent : palette.onAccent,
              ),
            ],
            if (board) ...[
              const SizedBox(width: AppSpacing.xs),
              DecoratedBox(
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: widget.active ? ink : palette.accent,
                ),
                child: const SizedBox.square(dimension: 7),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

String boardUpdateLabel(AppLocalizations loc) => loc.homeBoardUpdate;

class InboxIdentity extends StatelessWidget {
  const InboxIdentity({super.key, required this.uid, required this.onTap});
  final String uid;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final social = SocialService.instance;
    final account = NChatAccountService.instance;
    final loc = AppLocalizations.of(context);
    final palette = context.appColors;
    final presence = account.isLoadedFor(uid) ? account.prefs.presence : null;
    final status = switch (presence) {
      NChatPresence.online => loc.nchatAccountStatusOnline,
      NChatPresence.away => loc.nchatAccountStatusAway,
      NChatPresence.busy => loc.nchatAccountStatusBusy,
      NChatPresence.offline => loc.nchatAccountStatusOffline,
      null => loc.nchatAccountTitle,
    };
    return ValueListenableBuilder(
      valueListenable: social.profileNotifier,
      builder: (_, profile, _) {
        if (social.uid != uid) return const SizedBox.shrink();
        return AppPressable(
          onTap: onTap,
          semanticsLabel:
              '${loc.nchatAccountTitle}, ${social.nickname}, $status',
          constraints: const BoxConstraints(minHeight: AppSpacing.touchTarget),
          color: palette.background,
          enableScale: false,
          child: Row(
            children: [
              Stack(
                children: [
                  TickerMode(
                    enabled:
                        !NChatTokens.reduceMotion &&
                        !MediaQuery.disableAnimationsOf(context),
                    child: FluentAvatar(
                      userId: uid,
                      avatar: profile.avatar,
                      name: social.nickname,
                      decorationId: profile.avatarDecorationId,
                      frameId: profile.avatarFrameId,
                      size: 36,
                      inChat: true,
                    ),
                  ),
                  if (presence != null)
                    PositionedDirectional(
                      bottom: 0,
                      end: 0,
                      child: Semantics(
                        label: status,
                        child: Container(
                          width: 11,
                          height: 11,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: NChatTokens.presence(presence),
                            border: Border.all(
                              color: palette.background,
                              width: 2,
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      loc.homeTitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: palette.typography.subtitle,
                    ),
                    Text(
                      social.nickname.isEmpty ? status : social.nickname,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: palette.typography.caption,
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
