import 'package:kumaanime/core/messages/chatService.dart';
import 'package:kumaanime/core/messages/messageModels.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/nchat/settings/nchat_settings.dart';
import 'package:kumaanime/features/nchat/widgets/room_search.dart';
import 'package:kumaanime/features/nchat/widgets/space_controls.dart';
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
    final gutter = AppSpacing.gutter(MediaQuery.sizeOf(context).width);
    final scroll = room.kind == 'direct'
        ? null
        : Scrollable.maybeOf(context, axis: Axis.vertical);
    final portrait = RepaintBoundary(child: identity);
    return Padding(
      padding: EdgeInsets.fromLTRB(
        gutter,
        AppSpacing.xs,
        gutter,
        AppSpacing.sm,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (scroll == null ||
              AppAnimations.disabled(context) ||
              NChatTokens.reduceMotion)
            portrait
          else
            ListenableBuilder(
              listenable: scroll.position,
              child: portrait,
              builder: (_, child) {
                final t = (scroll.position.pixels / _collapseDistance).clamp(
                  0.0,
                  1.0,
                );
                return Transform.scale(
                  alignment: Alignment.bottomCenter,
                  scale: 1 - .12 * t,
                  child: child,
                );
              },
            ),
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
        ],
      ),
    );
  }
}

const _collapseDistance = AppSpacing.touchTarget * 2;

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
  final _scroll = ScrollController();
  final _compact = ValueNotifier(false);
  final _headerKey = GlobalKey();
  final _offsets = <int, double>{0: 0};
  int _index = 0;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_track);
  }

  void _track() {
    _compact.value = _scroll.offset >= _collapseDistance;
  }

  void _switchTab(int index) {
    if (_index == index) return;
    FocusScope.of(context).unfocus();
    final top = _headerKey.currentContext!.size!.height;
    final position = _scroll.position;
    final offset = position.pixels.clamp(0.0, position.maxScrollExtent);
    _offsets[_index] = offset;
    final target = _offsets.putIfAbsent(index, () => offset.clamp(0.0, top));
    setState(() => _index = index);
    // The incoming list may be much longer than the outgoing one. Restore its
    // offset against its own scroll extents, not those of the preceding tab.
    if (target <= position.maxScrollExtent) {
      if (target != position.pixels || position.isScrollingNotifier.value) {
        _scroll.jumpTo(target);
      }
    } else {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _index == index && _scroll.hasClients) {
          _scroll.jumpTo(target.clamp(0.0, _scroll.position.maxScrollExtent));
        }
      });
    }
  }

  @override
  void dispose() {
    _scroll.dispose();
    _compact.dispose();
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
    final duration = NChatTokens.reduceMotion
        ? Duration.zero
        : NovaMotion.duration(context, NovaMotion.micro);
    return Scaffold(
      backgroundColor: colors.background,
      appBar: AppBar(
        backgroundColor: colors.background,
        foregroundColor: colors.text,
        scrolledUnderElevation: 0,
        centerTitle: true,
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
              compact && widget.compactTitle.isNotEmpty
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
            SliverToBoxAdapter(
              child: KeyedSubtree(key: _headerKey, child: widget.header),
            ),
            PinnedHeaderSliver(
              child: Material(
                color: colors.background,
                child: NovaTabBar<int>(
                  values: const [0, 1, 2],
                  selected: _index,
                  labelOf: (index) => labels[index],
                  onChanged: _switchTab,
                ),
              ),
            ),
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
            if (_offsets.containsKey(1)) _panel(1, widget.media),
            if (_offsets.containsKey(2))
              _panel(
                2,
                SliverToBoxAdapter(
                  child: ChatSettingsPanel(
                    room: widget.room,
                    additional: widget.additionalSettings,
                  ),
                ),
              ),
            const SliverToBoxAdapter(child: SizedBox(height: AppSpacing.xxxl)),
          ],
        ),
      ),
    );
  }
}
