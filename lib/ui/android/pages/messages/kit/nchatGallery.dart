import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:kumaanime/features/nchat/chat_info/widgets/media/media_player.dart';
import 'package:kumaanime/features/nchat/chat_info/widgets/media/media_grid.dart';
import 'package:kumaanime/features/nchat/chat_info/widgets/media/transfer_control.dart';
import 'package:kumaanime/features/nchat/media/reference.dart';
import 'package:kumaanime/features/nchat/settings/storage/downloads.dart';
import 'package:kumaanime/core/database/nova_store.dart';
import 'package:kumaanime/core/messages/messageModels.dart';
import 'package:kumaanime/features/nchat/forward/forward_models.dart'
    show canForwardMessage;
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/cosmetics/widgets/nova_nameplate.dart';
import 'package:intl/intl.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatChrome.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatTokens.dart';

@immutable
class NChatGalleryItem {
  const NChatGalleryItem({
    required this.id,
    required this.url,
    this.senderId = '',
    this.senderName = '',
    this.senderAvatar = '',
    this.createdAt,
    this.caption = '',
    this.originLabel = '',
    this.canDelete = false,
    this.video = false,
    this.heroTag,
    this.resolveDownload,
  });

  final String id;
  final String url;
  final String senderId;
  final String senderName;
  final String senderAvatar;
  final DateTime? createdAt;
  final String caption;
  final String originLabel;
  final bool canDelete;
  final bool video;
  final Object? heroTag;
  final NChatDownload Function()? resolveDownload;
  NChatDownload? get download => resolveDownload?.call();
}

typedef NChatGalleryAction = void Function(NChatGalleryItem item);

class NChatGalleryViewer extends StatefulWidget {
  const NChatGalleryViewer({
    super.key,
    required this.items,
    required this.initialIndex,
    this.accessRevoked,
    this.onForward,
    this.onSave,
    this.onSenderInfo,
    this.onDelete,
    this.onShare,
    this.onJump,
    this.onInfo,
    this.onDownload,
  });

  final List<NChatGalleryItem> items;
  final int initialIndex;
  final Stream<void>? accessRevoked;
  final NChatGalleryAction? onForward;
  final NChatGalleryAction? onSave;
  final NChatGalleryAction? onSenderInfo;
  final NChatGalleryAction? onDelete;
  final NChatGalleryAction? onShare;
  final NChatGalleryAction? onJump;
  final NChatGalleryAction? onInfo;
  final NChatGalleryAction? onDownload;

  static Future<void> open(
    BuildContext context, {
    required List<NChatGalleryItem> items,
    required int initialIndex,
    Stream<void>? accessRevoked,
    NChatGalleryAction? onForward,
    NChatGalleryAction? onSave,
    NChatGalleryAction? onSenderInfo,
    NChatGalleryAction? onDelete,
    NChatGalleryAction? onShare,
    NChatGalleryAction? onJump,
    NChatGalleryAction? onInfo,
    NChatGalleryAction? onDownload,
  }) {
    if (items.isEmpty) return Future<void>.value();
    final reduced =
        NChatTokens.reduceMotion || MediaQuery.disableAnimationsOf(context);
    return Navigator.of(context, rootNavigator: true).push<void>(
      PageRouteBuilder<void>(
        opaque: false,
        barrierColor: Colors.transparent,
        transitionDuration: reduced ? Duration.zero : NChatTokens.normal,
        reverseTransitionDuration: reduced ? Duration.zero : NChatTokens.fast,
        pageBuilder: (_, __, ___) => NChatGalleryViewer(
          items: items,
          initialIndex: initialIndex.clamp(0, items.length - 1),
          accessRevoked: accessRevoked,
          onForward: onForward,
          onSave: onSave,
          onSenderInfo: onSenderInfo,
          onDelete: onDelete,
          onShare: onShare,
          onJump: onJump,
          onInfo: onInfo,
          onDownload: onDownload,
        ),
        transitionsBuilder: (_, animation, __, child) =>
            FadeTransition(opacity: animation, child: child),
      ),
    );
  }

  @override
  State<NChatGalleryViewer> createState() => _NChatGalleryViewerState();
}

class _NChatGalleryViewerState extends State<NChatGalleryViewer> {
  static const double _dismissDistance = 140;
  static const double _filmstripHeight = 62;

  late final PageController _pages;
  late final ScrollController _strip;
  late int _index;

  double _dragY = 0;
  bool _dragging = false;
  bool _chromeVisible = true;
  bool _zoomed = false;
  StreamSubscription<NovaSnapshot>? _message;
  StreamSubscription<void>? _access;
  Timer? _expiry;
  bool _revoked = false;

  @override
  void initState() {
    super.initState();
    _index = widget.initialIndex.clamp(0, widget.items.length - 1);
    _access = widget.accessRevoked?.listen((_) => _revoke());
    _watchAccess();
    _pages = PageController(initialPage: _index);
    _strip = ScrollController();
    WidgetsBinding.instance.addPostFrameCallback((_) => _syncStrip());
  }

  @override
  void dispose() {
    unawaited(_access?.cancel());
    unawaited(_message?.cancel());
    _expiry?.cancel();
    _pages.dispose();
    _strip.dispose();
    super.dispose();
  }

  NChatGalleryItem get _current => widget.items[_index];

  bool get _canForward {
    final download = _current.download;
    return widget.onForward != null &&
        (download == null || canForwardMessage(download.message, download.uid));
  }

  void _revoke() {
    if (!mounted || _revoked) return;
    setState(() => _revoked = true);
    final route = ModalRoute.of(context);
    if (route != null && route.isActive) {
      AppNotification.warning(AppLocalizations.of(context).ncmMissing);
      Navigator.of(context).removeRoute(route);
    }
  }

  void _watchAccess() {
    unawaited(_message?.cancel());
    _expiry?.cancel();
    final task = _current.download;
    if (task == null) return;
    final index = _index;
    void revoke() {
      if (_index == index) _revoke();
    }

    void schedule(DateTime? expiry) {
      _expiry?.cancel();
      if (expiry != null)
        _expiry = Timer(expiry.difference(DateTime.now()), revoke);
    }

    schedule(task.message.expiresAt);
    _message = NovaStore.instance
        .collection('chats')
        .doc(task.room)
        .collection('messages')
        .doc(task.message.id)
        .snapshots()
        .listen(
          (snapshot) {
            if (!mounted || _index != index) return;
            final data = snapshot.data();
            if (data == null && snapshot.fromCache) return;
            if (data == null || downloadOwner(task.room) != task.uid) {
              revoke();
              return;
            }
            final fresh = ChatMessage.fromMap(data, snapshot.id);
            if (fresh.deleted ||
                fresh.isHiddenFor(task.uid) ||
                fresh.mediaUrl != task.message.mediaUrl) {
              revoke();
              return;
            }
            schedule(fresh.expiresAt);
          },
          onError: (Object error) {
            if (error is FirebaseException &&
                const {
                  'unauthenticated',
                  'permission-denied',
                }.contains(error.code))
              revoke();
          },
        );
  }

  void _onPageChanged(int i) {
    setState(() {
      _index = i;
      _zoomed = false;
    });
    _watchAccess();
    _syncStrip();
  }

  void _syncStrip() {
    if (!mounted || !_strip.hasClients) return;
    const tile = AppSpacing.touchTarget + AppSpacing.xs;
    final target =
        (_index * tile) - (MediaQuery.sizeOf(context).width / 2) + (tile / 2);
    final offset = target.clamp(0.0, _strip.position.maxScrollExtent);
    if (NChatTokens.reduceMotion || MediaQuery.disableAnimationsOf(context)) {
      _strip.jumpTo(offset);
    } else {
      _strip.animateTo(
        offset,
        duration: NChatTokens.normal,
        curve: AppAnimations.curve,
      );
    }
  }

  void _jumpTo(int i) {
    if (i == _index) return;
    if ((i - _index).abs() > 1 ||
        NChatTokens.reduceMotion ||
        MediaQuery.disableAnimationsOf(context)) {
      _pages.jumpToPage(i);
    } else {
      _pages.animateToPage(
        i,
        duration: NChatTokens.normal,
        curve: AppAnimations.curve,
      );
    }
  }

  void _onVerticalDragUpdate(DragUpdateDetails d) {
    if (_zoomed) return;
    setState(() {
      _dragY = (_dragY + d.delta.dy).clamp(0.0, double.infinity);
      _dragging = _dragY > 0;
    });
  }

  void _onVerticalDragEnd(DragEndDetails d) {
    final fast = d.velocity.pixelsPerSecond.dy > 700;
    if (_dragY > _dismissDistance || fast) {
      _dismiss();
      return;
    }
    setState(() {
      _dragging = false;
      _dragY = 0;
    });
  }

  String _clockOf(NChatGalleryItem item) {
    final created = item.createdAt;
    if (created == null) return '';
    final locale = AppLocalizations.of(context).localeName;
    return DateFormat.yMMMd(locale).add_Hm().format(created);
  }

  Future<bool> _dismiss() async {
    final closed = await Navigator.of(context).maybePop();
    if (!closed && mounted)
      setState(() {
        _dragging = false;
        _dragY = 0;
      });
    return closed;
  }

  void _closeThenRun(NChatGalleryAction action, NChatGalleryItem item) async {
    if (!_revoked && await _dismiss() && !_revoked) action(item);
  }

  List<NChatMenuEntry> _menuEntries(AppLocalizations loc) {
    final item = _current;
    return [
      if (widget.onDownload != null)
        NChatMenuEntry(
          icon: AppIcons.download01,
          label: item.download?.file == null
              ? loc.ncmDownload
              : loc.ncmDownloads,
          onTap: () => widget.onDownload!(item),
        ),
      if (widget.onShare != null)
        NChatMenuEntry(
          icon: AppIcons.share01,
          label: loc.ncShareSend,
          onTap: () => widget.onShare!(item),
        ),
      if (widget.onJump != null)
        NChatMenuEntry(
          icon: AppIcons.message01,
          label: loc.ncmJump,
          onTap: () => _closeThenRun(widget.onJump!, item),
        ),
      if (widget.onInfo != null)
        NChatMenuEntry(
          icon: AppIcons.informationCircle,
          label: loc.ncmInfo,
          onTap: () => widget.onInfo!(item),
        ),
      if (widget.onSave != null)
        NChatMenuEntry(
          icon: AppIcons.download04,
          label: loc.ncGallerySave,
          onTap: () => widget.onSave!(item),
        ),
      if (_canForward)
        NChatMenuEntry(
          icon: AppIcons.arrowRight02,
          label: loc.ncForward,
          onTap: () => _closeThenRun(widget.onForward!, item),
        ),
      if (widget.onSenderInfo != null && item.senderId.trim().isNotEmpty)
        NChatMenuEntry(
          icon: AppIcons.user,
          label: loc.ncGallerySenderInfo,
          onTap: () => _closeThenRun(widget.onSenderInfo!, item),
        ),
      if (widget.onDelete != null && item.canDelete)
        NChatMenuEntry(
          icon: AppIcons.delete02,
          label: loc.ncDelete,
          destructive: true,
          dividerAbove: true,
          onTap: () => _closeThenRun(widget.onDelete!, item),
        ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    if (_revoked) return const SizedBox.shrink();
    final loc = AppLocalizations.of(context);
    final progress = (_dragY.abs() / (_dismissDistance * 2)).clamp(0.0, 1.0);
    final reduced =
        NChatTokens.reduceMotion || MediaQuery.disableAnimationsOf(context);
    final scale = _dragging && !reduced
        ? (1 - progress * 0.22).clamp(0.6, 1.0)
        : 1.0;
    final backdrop = (1 - progress).clamp(0.0, 1.0);

    return Scaffold(
      backgroundColor: Colors.black.withValues(alpha: backdrop),
      body: Stack(
        children: [
          Positioned.fill(
            child: GestureDetector(
              onTap: () => setState(() => _chromeVisible = !_chromeVisible),
              onVerticalDragUpdate: _zoomed ? null : _onVerticalDragUpdate,
              onVerticalDragEnd: _zoomed ? null : _onVerticalDragEnd,
              onVerticalDragCancel: _zoomed
                  ? null
                  : () {
                      if (_dragging)
                        setState(() {
                          _dragging = false;
                          _dragY = 0;
                        });
                    },
              child: Transform.translate(
                offset: Offset(0, _dragY),
                child: Transform.scale(
                  scale: scale,
                  child: PageView.builder(
                    controller: _pages,
                    onPageChanged: _onPageChanged,
                    physics: _zoomed
                        ? const NeverScrollableScrollPhysics()
                        : null,
                    itemCount: widget.items.length,
                    itemBuilder: (context, i) => _NChatGalleryPage(
                      key: ValueKey(widget.items[i].id),
                      item: widget.items[i],
                      retryLabel: loc.retry,
                      active: i == _index,
                      controls: _chromeVisible && !_dragging,
                      onZoom: (zoomed) {
                        if (i == _index && _zoomed != zoomed)
                          setState(() => _zoomed = zoomed);
                      },
                    ),
                  ),
                ),
              ),
            ),
          ),
          AnimatedOpacity(
            opacity: _chromeVisible && !_dragging ? 1 : 0,
            duration: MediaQuery.disableAnimationsOf(context)
                ? Duration.zero
                : NChatTokens.fast,
            child: IgnorePointer(
              ignoring: !_chromeVisible || _dragging,
              child: Column(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Flexible(child: SingleChildScrollView(child: _header(loc))),
                  if (widget.items.length > 1) _filmstrip(),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _header(AppLocalizations loc) {
    final item = _current;
    final senderName = item.senderName.trim().isNotEmpty
        ? item.senderName.trim()
        : loc.ncGallerySenderInfo;
    final metadata = <String>[
      if (item.originLabel.trim().isNotEmpty) item.originLabel.trim(),
      if (_clockOf(item).isNotEmpty) _clockOf(item),
    ].join(' · ');
    final canOpenSender =
        widget.onSenderInfo != null && item.senderId.trim().isNotEmpty;

    return SafeArea(
      bottom: false,
      child: Container(
        color: AppTokens.sheet,
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.xs,
          AppSpacing.sm,
          AppSpacing.xs,
          AppSpacing.sm,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                AppIconButton(
                  icon: AppIcons.cancel01,
                  tooltip: MaterialLocalizations.of(context).backButtonTooltip,
                  color: AppTokens.text,
                  onPressed: () => Navigator.of(context).maybePop(),
                ),
                Expanded(
                  child: InkWell(
                    borderRadius: BorderRadius.circular(AppRadius.md),
                    onTap: canOpenSender
                        ? () => _closeThenRun(widget.onSenderInfo!, item)
                        : null,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: AppSpacing.xs,
                        vertical: AppSpacing.xs,
                      ),
                      child: Row(
                        children: [
                          TickerMode(
                            enabled:
                                _chromeVisible &&
                                !_dragging &&
                                !NChatTokens.reduceMotion,
                            child: FluentAvatar(
                              avatar: item.senderAvatar,
                              name: item.senderName.trim(),
                              userId: item.senderId,
                              inChat: true,
                              size: 36,
                            ),
                          ),
                          const SizedBox(width: AppSpacing.sm),
                          Expanded(
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Expanded(
                                      child: NovaNameplate(
                                        uid: item.senderId,
                                        child: Text(
                                          senderName,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: AppTypography.bodyStrong,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: AppSpacing.sm),
                                    Text(
                                      loc.ncGalleryPosition(
                                        _index + 1,
                                        widget.items.length,
                                      ),
                                      style: AppTypography.caption,
                                    ),
                                  ],
                                ),
                                if (metadata.isNotEmpty) ...[
                                  const SizedBox(height: 2),
                                  Text(
                                    metadata,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: AppTypography.caption,
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                if (_canForward && MediaQuery.sizeOf(context).width > 410)
                  AppIconButton(
                    icon: AppIcons.arrowRight02,
                    tooltip: loc.ncForward,
                    color: AppTokens.text,
                    onPressed: () => _closeThenRun(widget.onForward!, _current),
                  ),
                Builder(
                  builder: (context) {
                    final entries = _menuEntries(loc);
                    if (entries.isEmpty) return const SizedBox(width: 4);
                    return NChatOverflowMenuButton(
                      entriesBuilder: () => _menuEntries(loc),
                    );
                  },
                ),
              ],
            ),
            if (item.caption.trim().isNotEmpty &&
                MediaQuery.sizeOf(context).height > 420) ...[
              const SizedBox(height: AppSpacing.xs),
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  52,
                  0,
                  AppSpacing.md,
                  AppSpacing.xs,
                ),
                child: Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: Text(
                    item.caption.trim(),
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: AppTypography.body,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _filmstrip() {
    return Container(
      height:
          _filmstripHeight +
          MediaQuery.paddingOf(context).bottom +
          AppSpacing.md,
      padding: EdgeInsets.only(
        bottom: MediaQuery.paddingOf(context).bottom + AppSpacing.sm,
      ),
      decoration: BoxDecoration(
        color: AppTokens.sheet,
        border: Border(top: BorderSide(color: AppTokens.stroke)),
      ),
      child: ListView.separated(
        controller: _strip,
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
        itemCount: widget.items.length,
        separatorBuilder: (_, __) => const SizedBox(width: AppSpacing.xs),
        itemBuilder: (context, i) {
          final active = i == _index;
          return GestureDetector(
            onTap: () => _jumpTo(i),
            child: AnimatedContainer(
              duration: MediaQuery.disableAnimationsOf(context)
                  ? Duration.zero
                  : NChatTokens.fast,
              width: AppSpacing.touchTarget,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(AppRadius.sm),
                border: Border.all(
                  color: active
                      ? AppTokens.accent
                      : Colors.white.withValues(alpha: 0.22),
                  width: active ? 2 : 1,
                ),
              ),
              clipBehavior: Clip.antiAlias,
              child: Semantics(
                button: true,
                selected: active,
                label: AppLocalizations.of(context)
                    .ncGalleryPosition(i + 1, widget.items.length),
                child: _thumbnail(widget.items[i]),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _thumbnail(NChatGalleryItem item) {
    final task = item.download;
    if (task != null)
      return NChatMediaThumbnail(room: task.room, message: task.message);
    if (item.video) return const Center(child: AppIcon(AppIcons.video01));
    if (mediaIdOf(item.url) != null) return const Center(child: AppIcon(AppIcons.imageNotFound01));
    return CachedNetworkImage(
      imageUrl: item.url,
      fit: BoxFit.cover,
      memCacheWidth: 120,
      errorWidget: (_, _, _) =>
          const Center(child: AppIcon(AppIcons.imageNotFound01)),
    );
  }
}

class _NChatGalleryPage extends StatefulWidget {
  const _NChatGalleryPage({
    super.key,
    required this.item,
    required this.retryLabel,
    required this.active,
    required this.controls,
    required this.onZoom,
  });
  final NChatGalleryItem item;
  final String retryLabel;
  final bool active, controls;
  final ValueChanged<bool> onZoom;

  @override
  State<_NChatGalleryPage> createState() => _NChatGalleryPageState();
}

class _NChatGalleryPageState extends State<_NChatGalleryPage> {
  final TransformationController _zoom = TransformationController();
  TapDownDetails? _lastTap;
  int _attempt = 0;
  bool _zoomed = false;

  @override
  void initState() {
    super.initState();
    _zoom.addListener(_onTransform);
    _load();
  }

  @override
  void didUpdateWidget(_NChatGalleryPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.active != widget.active) {
      if (!widget.active) {
        _zoomed = false;
        _zoom.value = Matrix4.identity();
      }
      _load();
    }
  }

  void _load() {
    final task = widget.item.download;
    if (widget.active && !widget.item.video && task != null && !task.paused && !task.expired) {
      unawaited(task.start());
    }
  }

  void _onTransform() {
    if (!widget.active) return;
    final zoomed = _zoom.value.getMaxScaleOnAxis() > 1.01;
    if (zoomed == _zoomed) return;
    setState(() => _zoomed = zoomed);
    widget.onZoom(zoomed);
  }

  @override
  void dispose() {
    _zoom.dispose();
    super.dispose();
  }

  void _toggleZoom() {
    final zoomedIn = _zoom.value.getMaxScaleOnAxis() > 1.2;
    if (zoomedIn) {
      _zoom.value = Matrix4.identity();
      return;
    }
    final pos = _lastTap?.localPosition;
    if (pos == null) return;
    const scale = 2.6;
    _zoom.value = Matrix4.identity()
      ..translateByDouble(-pos.dx * (scale - 1), -pos.dy * (scale - 1), 0, 1)
      ..scaleByDouble(scale, scale, scale, 1);
  }

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    Widget child;
    if (item.video) {
      child = widget.active
          ? NChatMediaPlayer(
              key: ValueKey(item.id),
              url: item.url,
              download: item.download,
              controls: widget.controls,
            )
          : const SizedBox.expand();
    } else {
      child = InteractiveViewer(
        transformationController: _zoom,
        panEnabled: _zoomed,
        minScale: 1,
        maxScale: 5,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onDoubleTapDown: (d) => _lastTap = d,
          onDoubleTap: _toggleZoom,
          child: Center(child: _image(item)),
        ),
      );
    }
    return !widget.active ||
            item.heroTag == null ||
            NChatTokens.reduceMotion ||
            MediaQuery.disableAnimationsOf(context)
        ? child
        : Hero(
            tag: item.heroTag!,
            child: child,
            flightShuttleBuilder: (_, _, direction, from, to) =>
                ((direction == HeroFlightDirection.push ? from : to).widget
                        as Hero)
                    .child,
          );
  }

  Widget _image(NChatGalleryItem item) {
    final task = item.download;
    final width =
        (MediaQuery.sizeOf(context).width *
                MediaQuery.devicePixelRatioOf(context) *
                2)
            .round()
            .clamp(720, 4096);
    Widget retry() => TextButton(
      onPressed: () async {
        if (task != null && task.file != null && !task.original) await task.clear();
        if (!mounted) return;
        setState(() => _attempt++);
        task?.start();
      },
      child: Text(widget.retryLabel),
    );
    if (task == null && mediaIdOf(item.url) != null) {
      return Text(AppLocalizations.of(context).ncmMissing, style: const TextStyle(color: AppTokens.overlayIcon));
    }
    if (task == null)
      return CachedNetworkImage(
        key: ValueKey(_attempt),
        imageUrl: item.url,
        memCacheWidth: width,
        fit: BoxFit.contain,
        fadeInDuration: NChatTokens.fast,
        errorWidget: (_, _, _) => retry(),
      );
    return ListenableBuilder(
      listenable: task,
      builder: (context, _) {
        final file = task.file;
        if (file != null)
          return Image.file(
            file,
            key: ValueKey(_attempt),
            fit: BoxFit.contain,
            cacheWidth: width,
            errorBuilder: (_, _, _) => retry(),
          );
        return Stack(
          fit: StackFit.expand,
          children: [
            NChatMediaThumbnail(room: task.room, message: task.message),
            if (widget.active)
              NChatViewerTransfer(task: task, onStart: () => task.start()),
          ],
        );
      },
    );
  }
}
