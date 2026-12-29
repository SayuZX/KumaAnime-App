import 'package:kumaanime/core/design_system/design_system.dart'
    show NovaChatCard;
import 'package:kumaanime/core/messages/chatService.dart';
import 'package:kumaanime/core/messages/messageModels.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/nchat/settings/nchat_settings.dart';
import 'package:kumaanime/features/nchat/widgets/room_search.dart';
import 'package:kumaanime/features/nchat/widgets/space_controls.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatTokens.dart';
import 'package:material_ui/material_ui.dart';

import '../../groups/space_media.dart';
import '../pages/chat_settings_page.dart';
import 'media_preview.dart';

export 'info_section.dart';

class NChatQuickAction extends StatelessWidget {
  const NChatQuickAction({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
  });
  final Object icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final reduced = AppAnimations.disabled(context) || NChatTokens.reduceMotion;
    return AppPressable(
      onTap: onTap,
      transparentSurface: true,
      enableScale: !reduced,
      padding: const EdgeInsets.symmetric(
        vertical: AppSpacing.sm,
        horizontal: AppSpacing.xs,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          AnimatedSwitcher(
            duration: reduced ? Duration.zero : NChatTokens.fast,
            child: AppIcon(
              icon,
              key: ValueKey(label),
              size: AppIconSize.md,
              color: colors.accent,
            ),
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            label,
            style: colors.typography.caption.copyWith(color: colors.text),
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }
}

class NChatInfoHeader extends StatelessWidget {
  const NChatInfoHeader({
    super.key,
    required this.room,
    required this.identity,
    required this.actions,
    this.onMessage,
    this.showMessage = true,
    this.after,
  });
  final Conversation room;
  final Widget identity;
  final List<NChatQuickAction> actions;
  final VoidCallback? onMessage;
  final bool showMessage;
  final Widget? after;

  Future<void> _search(BuildContext context) async {
    final chat = ChatService.instance;
    final me = chat.uid;
    final result = await AppBottomSheet.show<String>(
      context,
      title: AppLocalizations.of(context).ncChatSearch,
      child: RoomSearch(
        search: (query, after) => chat.searchMessagePage(
          room.id,
          query,
          after: after,
          clearedAt: room.clearedAt[me],
        ),
      ),
    );
    if (context.mounted && result != null && chat.uid == me)
      Navigator.pop<String>(context, result);
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.lg,
        vertical: AppSpacing.sm,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          RepaintBoundary(child: identity),
          const SizedBox(height: AppSpacing.md),
          ListenableBuilder(
            listenable: NChatSettings.instance.changes('muteUntil'),
            builder: (context, _) {
              final muted = NChatSettings.instance.isMuted(room.id);
              final buttons = [
                if (showMessage)
                  NChatQuickAction(
                    icon: NovaIcons.chat,
                    label: loc.ncMessage,
                    onTap: onMessage ?? () => Navigator.maybePop(context),
                  ),
                ...actions,
                NChatQuickAction(
                  icon: NovaIcons.search,
                  label: loc.ncSearchTitle,
                  onTap: () => _search(context),
                ),
                NChatQuickAction(
                  icon: muted
                      ? AppIcons.notification03
                      : AppIcons.notificationOff01,
                  label: muted ? loc.ncUnmute : loc.ncMute,
                  onTap: () => showNChatMute(context, room.id),
                ),
              ];
              final caption = context.appColors.typography.caption;
              final em = MediaQuery.textScalerOf(context)
                  .scale(caption.fontSize!);
              return NovaChatCard(
                padding: EdgeInsets.zero,
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    // Leave room for localized call labels, not just the icon.
                    final cell = (em * 5.25 + AppSpacing.sm).clamp(
                      AppSpacing.touchTarget,
                      double.infinity,
                    );
                    final capacity = (constraints.maxWidth / cell).floor();
                    final rows =
                        (buttons.length / capacity.clamp(1, buttons.length))
                            .ceil();
                    final columns = (buttons.length / rows).ceil();
                    return Wrap(
                      alignment: WrapAlignment.center,
                      children: [
                        for (final action in buttons)
                          SizedBox(
                            width: constraints.maxWidth / columns,
                            child: action,
                          ),
                      ],
                    );
                  },
                ),
              );
            },
          ),
          if (after != null) ...[const SizedBox(height: AppSpacing.md), after!],
        ],
      ),
    );
  }
}

class NChatInfoScaffold extends StatefulWidget {
  const NChatInfoScaffold({
    super.key,
    required this.room,
    required this.title,
    required this.compactTitle,
    required this.header,
    required this.primaryTab,
    required this.slivers,
    this.actions = const [],
    this.search,
    this.additionalSettings,
  });
  final Conversation room;
  final String title, compactTitle, primaryTab;
  final Widget header;
  final List<Widget> slivers, actions;
  final Widget? search, additionalSettings;

  @override
  State<NChatInfoScaffold> createState() => _NChatInfoScaffoldState();
}

class _NChatInfoScaffoldState extends State<NChatInfoScaffold>
    with SingleTickerProviderStateMixin {
  final _scroll = ScrollController();
  late final TabController _tabs;
  bool _initialized = false;
  final _compact = ValueNotifier(false);
  int _index = 0;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_track);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_initialized) return;
    _initialized = true;
    _tabs = TabController(
      length: 3,
      vsync: this,
      animationDuration: AppAnimations.disabled(context)
          ? Duration.zero
          : NChatTokens.normal,
    );
  }

  void _track() {
    if (_scroll.hasClients)
      _compact.value = _scroll.offset > AppSpacing.touchTarget * 2;
  }

  void _switchTab(int index) {
    if (_index == index) return;
    final reduced = AppAnimations.disabled(context);
    if (_tabs.index != index)
      _tabs.animateTo(
        index,
        duration: reduced ? Duration.zero : NChatTokens.normal,
      );
    if (_scroll.hasClients && _scroll.offset > 0) {
      final header = _headerKey.currentContext?.size?.height;
      if (header != null && _scroll.offset > header) _scroll.jumpTo(header);
    }
    setState(() => _index = index);
  }

  final _headerKey = GlobalKey();

  @override
  void didUpdateWidget(NChatInfoScaffold oldWidget) {
    super.didUpdateWidget(oldWidget);
    if ((widget.search == null) != (oldWidget.search == null)) {
      _index = _tabs.index = 0;
      if (_scroll.hasClients) _scroll.jumpTo(0);
    }
  }

  @override
  void dispose() {
    _tabs.dispose();
    _scroll.dispose();
    _compact.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final colors = context.appColors;
    final searching = widget.search != null;
    final reduced = AppAnimations.disabled(context) || NChatTokens.reduceMotion;
    final duration = reduced ? Duration.zero : NChatTokens.fast;
    final tabStyle = colors.typography.bodyStrong;
    final tabFont = MediaQuery.textScalerOf(context).scale(tabStyle.fontSize!);
    final tabHeight = tabFont * tabStyle.height! + AppSpacing.lg;
    Tab tab(String label) => Tab(
      height: tabHeight < AppSpacing.touchTarget
          ? AppSpacing.touchTarget
          : tabHeight,
      text: label,
    );
    return Scaffold(
      backgroundColor: colors.background,
      appBar: AppBar(
        backgroundColor: colors.background,
        foregroundColor: colors.text,
        scrolledUnderElevation: 0,
        leading: AppIconButton(
          icon: Directionality.of(context) == TextDirection.rtl
              ? NovaIcons.chevronRight
              : NovaIcons.chevronLeft,
          color: colors.accent,
          tooltip: MaterialLocalizations.of(context).backButtonTooltip,
          onPressed: () => Navigator.maybePop(context),
        ),
        title: ValueListenableBuilder<bool>(
          valueListenable: _compact,
          builder: (_, compact, _) => AnimatedSwitcher(
            duration: duration,
            child: Text(
              compact && !searching && widget.compactTitle.isNotEmpty
                  ? widget.compactTitle
                  : widget.title,
              key: ValueKey(compact),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: colors.typography.title,
            ),
          ),
        ),
        actions: widget.actions,
      ),
      body: SpaceBody(
        child: CustomScrollView(
          controller: _scroll,
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          slivers: [
            if (searching)
              SliverToBoxAdapter(child: widget.search!)
            else ...[
              SliverToBoxAdapter(
                child: KeyedSubtree(key: _headerKey, child: widget.header),
              ),
              PinnedHeaderSliver(
                child: Material(
                  color: colors.background,
                  child: TabBar(
                    controller: _tabs,
                    isScrollable: true,
                    tabAlignment: TabAlignment.center,
                    labelColor: colors.accent,
                    unselectedLabelColor: colors.textSub,
                    indicatorColor: colors.accent,
                    dividerColor: colors.stroke,
                    labelPadding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.md,
                    ),
                    labelStyle: tabStyle,
                    unselectedLabelStyle: colors.typography.body,
                    onTap: _switchTab,
                    tabs: [
                      tab(widget.primaryTab),
                      tab(loc.ncMedia),
                      tab(loc.ncSettings),
                    ],
                  ),
                ),
              ),
            ],
            if (_index == 0) ...[
              if (!searching)
                SliverToBoxAdapter(
                  child: NChatMediaPreview(
                    room: widget.room,
                    open: () => _switchTab(1),
                  ),
                ),
              ...widget.slivers,
            ] else if (_index == 1)
              SpaceMedia(
                room: widget.room,
                onJump: (id) => Navigator.pop<String>(context, id),
              )
            else
              SliverToBoxAdapter(
                child: ChatSettingsPanel(
                  room: widget.room,
                  additional: widget.additionalSettings,
                ),
              ),
            const SliverToBoxAdapter(child: SizedBox(height: AppSpacing.xxxl)),
          ],
        ),
      ),
    );
  }
}
