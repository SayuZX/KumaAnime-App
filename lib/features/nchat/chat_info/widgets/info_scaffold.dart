import 'package:kumaanime/core/messages/chatService.dart';
import 'package:kumaanime/core/messages/messageModels.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/nchat/performance/performance.dart';
import 'package:kumaanime/features/nchat/profile/immersive.dart';
import 'package:kumaanime/features/nchat/settings/nchat_settings.dart';
import 'package:kumaanime/features/nchat/widgets/room_search.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatTokens.dart';
import 'package:material_ui/material_ui.dart';

import '../pages/chat_settings_page.dart';
import 'media_preview.dart';

export 'info_section.dart';

class NChatQuickAction extends StatelessWidget {
  const NChatQuickAction({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
    this.semanticLabel,
  });
  final Object icon;
  final String label;
  final String? semanticLabel;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final reduced = AppAnimations.disabled(context) || NChatTokens.reduceMotion;
    return AppPressable(
      onTap: onTap,
      color: colors.layer,
      margin: const EdgeInsets.symmetric(horizontal: AppSpacing.xs),
      enableScale: !reduced,
      constraints: const BoxConstraints(minHeight: AppSpacing.touchTarget),
      borderRadius: BorderRadius.circular(AppRadius.md),
      padding: const EdgeInsets.symmetric(
        vertical: AppSpacing.sm,
        horizontal: AppSpacing.xs,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          AnimatedSwitcher(
            duration: reduced
                ? Duration.zero
                : NovaMotion.duration(context, NovaMotion.micro),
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
            semanticsLabel: semanticLabel,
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
  });
  final Conversation room;
  final Widget identity;
  final List<NChatQuickAction> actions;
  final VoidCallback? onMessage;
  final bool showMessage;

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
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        RepaintBoundary(child: identity),
        LayoutBuilder(
          builder: (context, constraints) => Padding(
            padding: EdgeInsets.symmetric(
              horizontal: NovaProfileMetrics.inset(
                context,
                constraints.maxWidth,
              ),
              vertical: AppSpacing.sm,
            ),
            child: ListenableBuilder(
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
                    semanticLabel: loc.ncChatSearch,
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
                return NovaActionGroup(minWidth: 60, children: buttons);
              },
            ),
          ),
        ),
      ],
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
    required this.media,
    this.actions = const [],
    this.additionalSettings,
  });
  final Conversation room;
  final String title, compactTitle, primaryTab;
  final Widget header, media;
  final List<Widget> slivers, actions;
  final Widget? additionalSettings;

  @override
  State<NChatInfoScaffold> createState() => _NChatInfoScaffoldState();
}

class _NChatInfoScaffoldState extends State<NChatInfoScaffold> {
  final _scroll = NovaProfileScroll<int>();
  int _index = 0;

  void _switchTab(int index) {
    if (_index == index) return;
    FocusScope.of(context).unfocus();
    _scroll.switchTo(_index, index);
    setState(() => _index = index);
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  Widget _panel(int index, Widget sliver) {
    final visible = index == _index;
    return SliverOffstage(
      key: ValueKey(index),
      offstage: !visible,
      sliver: ExcludeFocus(
        excluding: !visible,
        child: HeroMode(
          enabled: visible,
          child: TickerMode(enabled: visible, child: sliver),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final colors = context.appColors;
    final labels = [widget.primaryTab, loc.ncMedia, loc.ncSettings];
    return Scaffold(
      backgroundColor: colors.background,
      body: LayoutBuilder(
        builder: (context, box) {
          final margin = NovaProfileMetrics.margin(context, box.maxWidth);
          final toolbar = NovaProfileMetrics.toolbar(context);
          final sides = EdgeInsets.symmetric(horizontal: margin);
          final panels = [
            _panel(
              0,
              SliverMainAxisGroup(
                slivers: [
                  if (widget.room.kind == 'direct')
                    SliverToBoxAdapter(
                      child: NChatMediaPreview(
                        room: widget.room,
                        open: () => _switchTab(1),
                      ),
                    ),
                  ...widget.slivers,
                ],
              ),
            ),
            if (_scroll.visited(1)) _panel(1, widget.media),
            if (_scroll.visited(2))
              _panel(
                2,
                SliverToBoxAdapter(
                  child: ChatSettingsPanel(
                    room: widget.room,
                    additional: widget.additionalSettings,
                  ),
                ),
              ),
          ];
          final tabs = Material(
            color: colors.background,
            child: Padding(
              padding: sides,
              child: NovaTabBar<int>(
                values: const [0, 1, 2],
                selected: _index,
                labelOf: (index) => labels[index],
                onChanged: _switchTab,
              ),
            ),
          );
          return _scroll.track(
            CustomScrollView(
              controller: _scroll,
              scrollCacheExtent: ScrollCacheExtent.pixels(
                switch (NChatPerformance.watch(context)) {
                  NChatTier.lite => 64,
                  NChatTier.balanced => 144,
                  NChatTier.high => 250,
                },
              ),
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              slivers: [
                NovaCollapsibleAppBar(
                  title: widget.compactTitle.isEmpty
                      ? widget.title
                      : widget.compactTitle,
                  expandedTitle: widget.title,
                  actions: widget.actions,
                ),
                SliverToBoxAdapter(child: widget.header),
                SliverLayoutBuilder(
                  builder: (context, geometry) {
                    _scroll.pinnedOffset =
                        geometry.precedingScrollExtent - toolbar;
                    return PinnedHeaderSliver(child: tabs);
                  },
                ),
                for (final panel in panels)
                  SliverPadding(key: panel.key, padding: sides, sliver: panel),
                SliverToBoxAdapter(
                  child: SizedBox(
                    height:
                        AppSpacing.xxxl + MediaQuery.paddingOf(context).bottom,
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}
