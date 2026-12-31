part of 'package:kumaanime/ui/android/pages/messages/kit/nchatGallery.dart';

class _GalleryActions {
  const _GalleryActions(
    this.viewer,
    this.item,
    this.task,
    this.closeThenRun,
    this.allowed,
  );

  final NChatGalleryViewer viewer;
  final NChatGalleryItem item;
  final NChatDownload? task;
  final void Function(NChatGalleryAction, NChatGalleryItem) closeThenRun;
  final bool Function() allowed;

  bool get canUse => allowed() && (task == null || _available(task!));
  bool get canOpenSender =>
      viewer.onSenderInfo != null && item.senderId.trim().isNotEmpty;
  bool get canForward =>
      viewer.onForward != null &&
      (task == null || canForwardMessage(task!.message, task!.uid));
  bool get canFavorite =>
      viewer.onFavorite != null && task?.message.expiresAt == null;
  bool get hasButtons =>
      canUse &&
      (viewer.onReply != null ||
          canFavorite ||
          viewer.onShare != null ||
          canForward ||
          viewer.onViewAll != null);
  bool get hasMenu =>
      canUse &&
      (viewer.onDownload != null ||
          viewer.onShare != null ||
          viewer.onJump != null ||
          viewer.onInfo != null ||
          viewer.onSave != null ||
          canForward ||
          canOpenSender ||
          viewer.onDelete != null && item.canDelete);

  void run(NChatGalleryAction action, {bool close = false}) {
    if (!canUse) return;
    if (close) {
      closeThenRun(action, item);
    } else {
      action(item);
    }
  }

  void sender() => run(viewer.onSenderInfo!, close: true);
  void forward() => run(viewer.onForward!, close: true);
  void share() => run(viewer.onShare!);

  List<NChatMenuEntry> menu(AppLocalizations loc) {
    if (!canUse) return const [];
    return [
      if (viewer.onDownload != null)
        NChatMenuEntry(
          icon: AppIcons.download01,
          label: task?.file == null ? loc.ncmDownload : loc.ncmDownloads,
          onTap: () => run(viewer.onDownload!),
        ),
      if (viewer.onShare != null)
        NChatMenuEntry(
          icon: AppIcons.share01,
          label: loc.ncShareSend,
          onTap: share,
        ),
      if (viewer.onJump != null)
        NChatMenuEntry(
          icon: AppIcons.message01,
          label: loc.ncmJump,
          onTap: () => run(viewer.onJump!, close: true),
        ),
      if (viewer.onInfo != null)
        NChatMenuEntry(
          icon: AppIcons.informationCircle,
          label: loc.ncmInfo,
          onTap: () => run(viewer.onInfo!),
        ),
      if (viewer.onSave != null)
        NChatMenuEntry(
          icon: AppIcons.download04,
          label: loc.ncGallerySave,
          onTap: () => run(viewer.onSave!),
        ),
      if (canForward)
        NChatMenuEntry(
          icon: AppIcons.arrowRight02,
          label: loc.ncForward,
          onTap: forward,
        ),
      if (canOpenSender)
        NChatMenuEntry(
          icon: AppIcons.user,
          label: loc.ncGallerySenderInfo,
          onTap: sender,
        ),
      if (viewer.onDelete != null && item.canDelete)
        NChatMenuEntry(
          icon: AppIcons.delete02,
          label: loc.ncDelete,
          destructive: true,
          dividerAbove: true,
          onTap: () => run(viewer.onDelete!, close: true),
        ),
    ];
  }
}

/// The video controls and the footer use the same reserved content height.
/// On short screens the caption, strip and actions share a single row.
class _GalleryLayout {
  _GalleryLayout(BuildContext context, _GalleryActions actions) {
    final size = MediaQuery.sizeOf(context);
    final padding = MediaQuery.paddingOf(context);
    final width = size.width - padding.horizontal;
    compact = size.width > size.height || size.height - padding.vertical < 480;
    caption = actions.item.caption.trim().isNotEmpty;
    buttons = actions.hasButtons;
    final room = width - (buttons ? 280 : 0) - (caption ? 176 : 0);
    strip =
        actions.viewer.items.length > 1 &&
        actions.item.viewOnceFile == null &&
        (!compact || room >= AppSpacing.touchTarget * 2);
    final rows = (caption ? 1 : 0) + (buttons ? 1 : 0) + (strip ? 1 : 0);
    height = rows == 0
        ? 0
        : (compact ? 1 : rows) * AppSpacing.touchTarget + AppSpacing.sm;
  }

  late final bool compact, caption, strip, buttons;
  late final double height;
}

class _GalleryScrim extends StatelessWidget {
  const _GalleryScrim({required this.child, this.top = false});
  final Widget child;
  final bool top;

  @override
  Widget build(BuildContext context) {
    const fade = AppSpacing.largeGap;
    return Stack(
      children: [
        Positioned.fill(
          child: IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: top ? Alignment.topCenter : Alignment.bottomCenter,
                  end: top ? Alignment.bottomCenter : Alignment.topCenter,
                  colors: [
                    Colors.black.withValues(alpha: .84),
                    Colors.black.withValues(alpha: .68),
                    Colors.transparent,
                  ],
                  stops: const [0, .8, 1],
                ),
              ),
            ),
          ),
        ),
        Padding(
          padding: EdgeInsets.only(top: top ? 0 : fade, bottom: top ? fade : 0),
          child: SafeArea(top: top, bottom: !top, child: child),
        ),
      ],
    );
  }
}

class _GalleryHeader extends StatefulWidget {
  const _GalleryHeader({
    required this.actions,
    required this.index,
    required this.onClose,
  });
  final _GalleryActions actions;
  final int index;
  final VoidCallback onClose;

  @override
  State<_GalleryHeader> createState() => _GalleryHeaderState();
}

class _GalleryHeaderState extends State<_GalleryHeader> {
  final _anchor = GlobalKey();

  @override
  Widget build(BuildContext context) {
    final actions = widget.actions;
    final item = actions.item;
    final loc = AppLocalizations.of(context);
    final name = item.senderName.trim().isEmpty
        ? loc.ncGallerySenderInfo
        : item.senderName.trim();
    final metadata = [
      if (item.createdAt case final created?)
        DateFormat.yMMMd(loc.localeName).add_Hm().format(created),
      if (item.originLabel.trim().isNotEmpty) item.originLabel.trim(),
    ].join(' · ');
    final position = loc.ncGalleryPosition(
      widget.index + 1,
      actions.viewer.items.length,
    );
    final material = MaterialLocalizations.of(context);
    const ink = AppTokens.overlayIcon;
    final width =
        MediaQuery.sizeOf(context).width -
        MediaQuery.paddingOf(context).horizontal;
    return _GalleryScrim(
      top: true,
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.xs,
          vertical: AppSpacing.xs,
        ),
        child: Row(
          children: [
            AppIconButton(
              icon: AppIcons.cancel01,
              tooltip: material.backButtonTooltip,
              color: ink,
              onPressed: widget.onClose,
            ),
            Expanded(
              child: Tooltip(
                message: [name, if (metadata.isNotEmpty) metadata].join('\n'),
                child: InkWell(
                  onTap: actions.canUse && actions.canOpenSender
                      ? actions.sender
                      : null,
                  borderRadius: BorderRadius.circular(AppRadius.sm),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(
                      minHeight: AppSpacing.touchTarget,
                    ),
                    child: Row(
                      children: [
                        if (width >= 300) ...[
                          TickerMode(
                            enabled:
                                !NChatTokens.reduceMotion &&
                                !MediaQuery.disableAnimationsOf(context),
                            child: FluentAvatar(
                              avatar: item.senderAvatar,
                              name: name,
                              userId: item.senderId,
                              inChat: true,
                              size: AppSpacing.buttonCompact,
                            ),
                          ),
                          const SizedBox(width: AppSpacing.sm),
                        ],
                        Expanded(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              NovaNameplate(
                                uid: item.senderId,
                                child: Text(
                                  name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: AppTypography.bodyStrong.copyWith(
                                    color: ink,
                                  ),
                                ),
                              ),
                              if (metadata.isNotEmpty)
                                Text(
                                  metadata,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: AppTypography.caption.copyWith(
                                    color: ink.withValues(alpha: .86),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm),
              child: ConstrainedBox(
                constraints: BoxConstraints(maxWidth: width * .24),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    position,
                    maxLines: 1,
                    style: AppTypography.bodyStrong.copyWith(color: ink),
                  ),
                ),
              ),
            ),
            if (actions.hasMenu)
              AppIconButton(
                key: _anchor,
                icon: AppIcons.moreHorizontal,
                color: ink,
                tooltip: material.showMenuTooltip,
                onPressed: () => NChatContextMenu.show(
                  context,
                  position: NChatContextMenu.anchorBelow(context, _anchor),
                  entries: actions.menu(loc),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _GalleryActionBar extends StatelessWidget {
  const _GalleryActionBar({
    required this.actions,
    required this.index,
    required this.layout,
    required this.onSelect,
  });
  final _GalleryActions actions;
  final int index;
  final _GalleryLayout layout;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    final item = actions.item;
    final caption = Padding(
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
      child: Center(
        child: SingleChildScrollView(
          key: ValueKey(item.id),
          primary: false,
          child: Text(
            item.caption.trim(),
            textAlign: TextAlign.center,
            style: AppTypography.body.copyWith(color: AppTokens.overlayIcon),
          ),
        ),
      ),
    );
    final strip = _GalleryStrip(
      items: actions.viewer.items,
      index: index,
      onSelect: onSelect,
    );
    final buttons = _GalleryButtons(actions: actions);
    const extent = AppSpacing.touchTarget;
    return _GalleryScrim(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
        child: SizedBox(
          height: layout.height - AppSpacing.sm,
          child: layout.compact
              ? Row(
                  children: [
                    if (layout.caption) Expanded(child: caption),
                    if (layout.strip) Expanded(child: strip),
                    if (layout.buttons)
                      Flexible(flex: 2, child: Center(child: buttons)),
                  ],
                )
              : Column(
                  children: [
                    if (layout.caption)
                      SizedBox(height: extent, child: caption),
                    if (layout.strip) SizedBox(height: extent, child: strip),
                    if (layout.buttons)
                      SizedBox(height: extent, child: buttons),
                  ],
                ),
        ),
      ),
    );
  }
}

class _GalleryButtons extends StatefulWidget {
  const _GalleryButtons({required this.actions});
  final _GalleryActions actions;

  @override
  State<_GalleryButtons> createState() => _GalleryButtonsState();
}

class _GalleryButtonsState extends State<_GalleryButtons> {
  bool _saving = false;

  Future<void> _toggleFavorite() async {
    final actions = widget.actions;
    if (_saving || !actions.canUse) return;
    setState(() => _saving = true);
    try {
      await actions.viewer.onFavorite!(actions.item);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final actions = widget.actions;
    final viewer = actions.viewer;
    final loc = AppLocalizations.of(context);
    final favorite =
        actions.canFavorite && viewer.isFavorite?.call(actions.item) == true;
    const ink = AppTokens.overlayIcon;
    return Center(
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: AppSpacing.sm,
          children: [
            if (viewer.onReply != null)
              AppIconButton(
                icon: AppIcons.arrowTurnBackward,
                color: ink,
                tooltip: loc.ncReply,
                onPressed: () => actions.run(viewer.onReply!, close: true),
              ),
            if (actions.canFavorite)
              AppIconButton(
                icon: AppIcons.favourite,
                isSelected: favorite,
                color: favorite ? AppTokens.peach : ink,
                tooltip: favorite
                    ? loc.novaInboxUnfavorite
                    : loc.novaInboxFavorite,
                onPressed: _saving ? null : _toggleFavorite,
              ),
            if (viewer.onShare != null)
              AppIconButton(
                icon: AppIcons.share01,
                color: ink,
                tooltip: loc.ncShareSend,
                onPressed: actions.share,
              ),
            if (actions.canForward)
              AppIconButton(
                icon: AppIcons.arrowRight02,
                color: ink,
                tooltip: loc.ncForward,
                onPressed: actions.forward,
              ),
            if (viewer.onViewAll != null)
              AppIconButton(
                icon: AppIcons.grid,
                color: ink,
                tooltip: loc.ncmTitle,
                onPressed: () => actions.run(viewer.onViewAll!, close: true),
              ),
          ],
        ),
      ),
    );
  }
}

class _GalleryStrip extends StatefulWidget {
  const _GalleryStrip({
    required this.items,
    required this.index,
    required this.onSelect,
  });
  final List<NChatGalleryItem> items;
  final int index;
  final ValueChanged<int> onSelect;

  @override
  State<_GalleryStrip> createState() => _GalleryStripState();
}

class _GalleryStripState extends State<_GalleryStrip> {
  static const _tile = AppSpacing.touchTarget;
  ScrollController? _strip;
  int? _selection;
  double? _width;

  ScrollController _controller(double width, bool reduced) {
    final target = ((widget.index + .5) * _tile - width / 2)
        .clamp(0.0, math.max(0.0, widget.items.length * _tile - width))
        .toDouble();
    // Opening a late item must not first populate the start of a long album.
    final controller = _strip ??= ScrollController(
      initialScrollOffset: target,
      keepScrollOffset: false,
    );
    final index = widget.index;
    if ((_selection != index || _width != width) && controller.hasClients) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted ||
            !controller.hasClients ||
            _selection != index ||
            _width != width)
          return;
        if (reduced || (target - controller.offset).abs() > width) {
          controller.jumpTo(target);
        } else {
          controller.animateTo(
            target,
            duration: NChatTokens.normal,
            curve: AppAnimations.curve,
          );
        }
      });
    }
    _selection = index;
    _width = width;
    return controller;
  }

  @override
  void dispose() {
    _strip?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final reduced =
        NChatTokens.reduceMotion || MediaQuery.disableAnimationsOf(context);
    return Center(
      child: SizedBox(
        width: _tile * widget.items.length,
        child: LayoutBuilder(
          builder: (context, constraints) => ListView.builder(
            controller: _controller(constraints.maxWidth, reduced),
            scrollDirection: Axis.horizontal,
            scrollCacheExtent: const ScrollCacheExtent.pixels(0),
            padding: EdgeInsets.zero,
            itemCount: widget.items.length,
            itemExtent: _tile,
            itemBuilder: (context, index) {
              final active = index == widget.index;
              final item = widget.items[index];
              return Semantics(
                button: true,
                selected: active,
                label: loc.ncGalleryPosition(index + 1, widget.items.length),
                child: InkWell(
                  onTap: () => widget.onSelect(index),
                  child: ExcludeSemantics(
                    child: AnimatedContainer(
                      duration: reduced ? Duration.zero : NChatTokens.fast,
                      margin: EdgeInsets.all(active ? 2 : 5),
                      padding: EdgeInsets.all(active ? 2 : 0),
                      decoration: BoxDecoration(
                        border: active
                            ? Border.all(color: AppTokens.overlayIcon, width: 2)
                            : null,
                        borderRadius: BorderRadius.circular(AppRadius.sm),
                      ),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(
                          AppSpacing.itemTight,
                        ),
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            _GalleryPreview(item: item),
                            if (item.video)
                              const Center(
                                child: AppIcon(
                                  AppIcons.play,
                                  color: AppTokens.overlayIcon,
                                  size: AppIconSize.sm,
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}
