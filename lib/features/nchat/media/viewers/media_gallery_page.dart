part of 'package:kumaanime/ui/android/pages/messages/kit/nchatGallery.dart';

class _NChatGalleryViewerState extends State<NChatGalleryViewer>
    with SingleTickerProviderStateMixin {
  late final PageController _pages;
  late final _drag = AnimationController.unbounded(vsync: this);
  late int _index;
  NChatDownload? _task;
  StreamSubscription<NovaSnapshot>? _message;
  StreamSubscription<void>? _access;
  Timer? _expiry, _preload;
  bool _revoked = false;
  bool _dragging = false;
  bool _chromeVisible = true;
  bool _zoomed = false;

  NChatGalleryItem get _current => widget.items[_index];
  bool get _once => _current.viewOnceFile != null;
  bool get _reduced =>
      NChatTokens.reduceMotion || MediaQuery.disableAnimationsOf(context);
  double get _dismissDistance =>
      math.min(140.0, MediaQuery.sizeOf(context).height * .23);

  @override
  void initState() {
    super.initState();
    _index = widget.initialIndex.clamp(0, widget.items.length - 1);
    _pages = PageController(initialPage: _index, keepPage: false);
    _access = widget.accessRevoked?.listen((_) => _revoke());
    _watchAccess();
    _schedulePreview(1);
  }

  @override
  void dispose() {
    unawaited(_access?.cancel());
    unawaited(_message?.cancel());
    _expiry?.cancel();
    _preload?.cancel();
    _pages.dispose();
    _drag.dispose();
    super.dispose();
  }

  void _revoke() {
    if (!mounted || _revoked) return;
    setState(() => _revoked = true);
    _preload?.cancel();
    final route = ModalRoute.of(context);
    if (route != null && route.isActive) {
      AppNotification.warning(AppLocalizations.of(context).ncmMissing);
      Navigator.of(context).removeRoute(route);
    }
  }

  void _watchAccess() {
    unawaited(_message?.cancel());
    _expiry?.cancel();
    final task = _task = _current.download;
    if (task == null) return;
    void revoke() {
      if (identical(_task, task)) _revoke();
    }

    void schedule(DateTime? expiry) {
      _expiry?.cancel();
      if (expiry != null) {
        _expiry = Timer(expiry.difference(DateTime.now()), revoke);
      }
    }

    if (!_available(task)) {
      scheduleMicrotask(revoke);
      return;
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
            if (!mounted || !identical(_task, task)) return;
            final data = snapshot.data();
            if (data == null && snapshot.fromCache) return;
            if (data == null || downloadOwner(task.room) != task.uid) {
              revoke();
              return;
            }
            final fresh = ChatMessage.fromMap(data, snapshot.id);
            if (fresh.deleted ||
                fresh.isHiddenFor(task.uid) ||
                fresh.extras['viewOnce'] == true ||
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
                  'not-found',
                }.contains(error.code)) {
              revoke();
            }
          },
        );
  }

  void _schedulePreview(int direction) {
    _preload?.cancel();
    if (_once || _task == null || widget.items.length < 2) return;
    var next = _index + direction;
    if (next < 0 || next >= widget.items.length) next = _index - direction;
    // Rapid scrubbing should not enqueue every attachment along the way.
    _preload = Timer(const Duration(milliseconds: 300), () {
      if (_revoked ||
          ModalRoute.isCurrentOf(context) == false ||
          NChatUsage.instance.background ||
          NChatSettings.instance.flag('dataSaver') ||
          NChatSettings.instance.flag('lowBandwidth'))
        return;
      final task = widget.items[next].download;
      if (task == null || !_available(task) || task.paused || task.expired)
        return;
      final preview = NChatDownloads.instance.task(
        task.room,
        task.message,
        thumbnail: true,
      );
      if (preview.file == null && !preview.running) {
        unawaited(preview.start(automatic: true));
      }
    });
  }

  void _onPageChanged(int index) {
    if (index == _index) return;
    final direction = (index - _index).sign;
    setState(() {
      _index = index;
      _zoomed = false;
      _chromeVisible = true;
    });
    _watchAccess();
    _schedulePreview(direction);
  }

  void _jumpTo(int index) {
    if (index == _index) return;
    if ((index - _index).abs() > 1 || _reduced) {
      _pages.jumpToPage(index);
    } else {
      _pages.animateToPage(
        index,
        duration: NChatTokens.normal,
        curve: AppAnimations.curve,
      );
    }
  }

  void _setChrome(bool visible) {
    if (mounted && !_revoked && _chromeVisible != visible && !_dragging) {
      setState(() => _chromeVisible = visible);
    }
  }

  void _pull(DragUpdateDetails details) {
    final distance = math.max(0.0, _drag.value + details.delta.dy);
    if (distance == 0 && !_dragging) return;
    if (!_dragging) setState(() => _dragging = true);
    _drag.value = distance;
  }

  void _release() {
    if (!_dragging) return;
    setState(() => _dragging = false);
    _drag.animateBack(
      0,
      duration: _reduced ? Duration.zero : NChatTokens.fast,
      curve: AppAnimations.curve,
    );
  }

  Future<bool> _dismiss() async {
    if (_revoked || ModalRoute.of(context)?.isCurrent == false) return false;
    final closed = await Navigator.of(context).maybePop();
    if (!closed && mounted) _release();
    return closed;
  }

  Future<void> _closeThenRun(
    NChatGalleryAction action,
    NChatGalleryItem item,
  ) async {
    if (mounted && !_revoked && await _dismiss() && !_revoked) action(item);
  }

  Widget _page(BuildContext context, int index, double bottomInset) {
    final item = widget.items[index];
    if (index != _index)
      return _GalleryPreview(item: item, fit: BoxFit.contain);
    final task = _task;
    if (task != null && !_available(task) ||
        task == null && !_once && mediaIdOf(item.url) != null) {
      return Center(
        child: Text(
          AppLocalizations.of(context).ncmMissing,
          style: AppTypography.body.copyWith(color: AppTokens.overlayIcon),
        ),
      );
    }
    final child = item.video
        ? NChatMediaPlayer(
            key: ValueKey(item.id),
            url: item.url,
            viewOnceFile: item.viewOnceFile,
            download: task,
            controls: _chromeVisible && !_dragging,
            onControlsChanged: (visible) {
              if (index == _index) _setChrome(visible);
            },
            bottomInset: bottomInset,
          )
        : NChatPhotoViewerPage(
            key: ValueKey(item.id),
            url: item.url,
            controls: _chromeVisible && !_dragging,
            download: task,
            viewOnceFile: item.viewOnceFile,
            onZoom: (zoomed) {
              if (index == _index && _zoomed != zoomed) {
                setState(() => _zoomed = zoomed);
              }
            },
          );
    if (item.heroTag == null || _reduced || _once) return child;
    return Hero(
      tag: item.heroTag!,
      child: child,
      flightShuttleBuilder: (_, _, direction, from, to) =>
          ((direction == HeroFlightDirection.push ? from : to).widget as Hero)
              .child,
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_revoked) return const SizedBox.shrink();
    final reduced = _reduced;
    final visible = _chromeVisible && !_dragging;
    final item = _current;
    final actions = _GalleryActions(
      widget,
      item,
      _task,
      _closeThenRun,
      () => mounted && !_revoked && !_once && identical(item, _current),
    );
    final layout = _GalleryLayout(context, actions);
    final threshold = _dismissDistance;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: Colors.transparent,
        body: Stack(
          fit: StackFit.expand,
          children: [
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              dragStartBehavior: DragStartBehavior.down,
              onTap: () => _setChrome(!_chromeVisible),
              onVerticalDragUpdate: _zoomed ? null : _pull,
              onVerticalDragCancel: _zoomed ? null : _release,
              onVerticalDragEnd: _zoomed
                  ? null
                  : (details) {
                      if (_drag.value > threshold ||
                          _drag.value > 0 &&
                              details.velocity.pixelsPerSecond.dy > 700) {
                        unawaited(_dismiss());
                      } else {
                        _release();
                      }
                    },
              child: AnimatedBuilder(
                animation: _drag,
                builder: (_, child) {
                  final progress = (_drag.value / (threshold * 2)).clamp(
                    0.0,
                    1.0,
                  );
                  return ColoredBox(
                    color: Colors.black.withValues(alpha: 1 - progress),
                    child: Transform.translate(
                      offset: Offset(0, _drag.value),
                      child: Transform.scale(
                        scale: reduced ? 1 : 1 - progress * .22,
                        child: child,
                      ),
                    ),
                  );
                },
                child: PageView.builder(
                  controller: _pages,
                  onPageChanged: _onPageChanged,
                  physics: _zoomed || _once || widget.items.length == 1
                      ? const NeverScrollableScrollPhysics()
                      : null,
                  itemCount: widget.items.length,
                  itemBuilder: (context, index) =>
                      _page(context, index, layout.height),
                ),
              ),
            ),
            IgnorePointer(
              ignoring: !visible,
              child: AnimatedOpacity(
                opacity: visible ? 1 : 0,
                duration: reduced ? Duration.zero : NChatTokens.fast,
                child: TickerMode(
                  enabled: visible,
                  child: Stack(
                    children: [
                      Positioned(
                        left: 0,
                        right: 0,
                        top: 0,
                        child: _GalleryHeader(
                          actions: actions,
                          index: _index,
                          onClose: _dismiss,
                        ),
                      ),
                      if (layout.height > 0)
                        Positioned(
                          left: 0,
                          right: 0,
                          bottom: 0,
                          child: _GalleryActionBar(
                            actions: actions,
                            index: _index,
                            layout: layout,
                            onSelect: _jumpTo,
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

bool _available(NChatDownload task) =>
    task.uid == downloadOwner(task.room) &&
    !task.message.deleted &&
    !task.message.isHiddenFor(task.uid) &&
    task.message.extras['viewOnce'] != true;

class _GalleryPreview extends StatelessWidget {
  const _GalleryPreview({required this.item, this.fit = BoxFit.cover});
  final NChatGalleryItem item;
  final BoxFit fit;

  @override
  Widget build(BuildContext context) {
    final task = item.download;
    if (task != null && _available(task)) {
      return NChatMediaThumbnail(
        room: task.room,
        message: task.message,
        fit: fit,
        thumbnailOnly: true,
      );
    }
    final fallback = Center(
      child: AppIcon(
        item.video ? AppIcons.video01 : AppIcons.image01,
        color: AppTokens.overlayIcon,
        semanticLabel: AppLocalizations.of(context).roomNoPreview,
      ),
    );
    if (task != null ||
        item.video ||
        item.viewOnceFile != null ||
        mediaIdOf(item.url) != null ||
        NChatSettings.instance.flag('dataSaver') ||
        NChatSettings.instance.flag('lowBandwidth'))
      return fallback;
    return Image(
      image: ResizeImage(
        CachedNetworkImageProvider(item.url),
        width: 144,
        height: 144,
        policy: ResizeImagePolicy.fit,
      ),
      fit: fit,
      errorBuilder: (_, _, _) => fallback,
    );
  }
}
