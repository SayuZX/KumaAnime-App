part of '../space_board.dart';

class _Feed extends StatefulWidget {
  const _Feed({
    super.key,
    required this.board,
    required this.active,
    this.section = _Section.feed,
    this.channel,
    this.thread,
    this.header,
    this.onVisible,
  });
  final _Board board;
  final bool active;
  final _Section section;
  final String? channel, thread;
  final Widget? header;
  final VoidCallback? onVisible;

  @override
  State<_Feed> createState() => _FeedState();
}

class _FeedState extends State<_Feed> {
  static const _size = 20;
  final _pages = <NovaRow>[];
  final _scroll = ScrollController();
  final _rows = <String, _Post>{};
  Stream<NovaPage>? _stream;
  bool _history = false;
  NovaPage? _lastPage;

  @override
  void initState() {
    super.initState();
    _listen();
  }

  @override
  void didUpdateWidget(_Feed oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.active != widget.active) _listen();
    if (oldWidget.board != widget.board) _rows.clear();
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _listen() {
    _rows.clear();
    _lastPage = null;
    if (!widget.active) {
      _stream = null;
      return;
    }
    final posts = widget.board.posts;
    final query = switch (widget.section) {
      _Section.announcements => posts.orderBy('announcedAt', descending: true),
      _Section.events =>
        _history
            ? posts.where('endsAt', isLessThanOrEqualTo: Timestamp.now()).orderBy('endsAt', descending: true)
            : posts.where('endsAt', isGreaterThan: Timestamp.now()).orderBy('endsAt'),
      _Section.pinned => posts.orderBy('pinnedAt', descending: true),
      _ =>
        widget.thread != null
            ? posts.doc(widget.thread).collection('comments').orderBy('createdAt', descending: true)
            : widget.channel == null
            ? posts.orderBy('feedAt', descending: true)
            : posts.where('channelId', isEqualTo: widget.channel).orderBy('feedAt', descending: true),
    };
    _stream = (_pages.isEmpty ? query : query.startAfterDocument(_pages.last))
        .limit(_size + 1)
        .snapshots();
  }

  void _refresh() {
    if (_scroll.hasClients) _scroll.jumpTo(0);
    setState(_listen);
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    return StreamBuilder<NovaPage>(
      key: ValueKey((_history, _pages.length)),
      stream: _stream,
      builder: (context, snapshot) {
        final failure = snapshot.error;
        final denied = failure is FirebaseException &&
            const {'permission-denied', 'unauthenticated'}.contains(failure.code);
        if (denied) {
          _lastPage = null;
          _rows.clear();
        }
        final page = snapshot.data ?? _lastPage;
        if (failure != null && page == null) {
          return NovaErrorState(error: failure, onRetry: denied ? null : _refresh);
        }
        if (page == null) return const Center(child: AppLoading(size: 24));
        if (widget.active && widget.onVisible != null && _pages.isEmpty) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) widget.onVisible?.call();
          });
        }
        final docs = page.docs;
        if (!identical(page, _lastPage)) {
          _lastPage = page;
          for (final change in page.docChanges) {
            _rows.remove(change.doc.id);
          }
        }
        final count = docs.length > _size ? _size : docs.length;
        final header = widget.header;
        return ListView.builder(
          controller: _scroll,
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          padding: EdgeInsets.fromLTRB(
            AppSpacing.gutter(MediaQuery.sizeOf(context).width),
            0,
            AppSpacing.gutter(MediaQuery.sizeOf(context).width),
            AppSpacing.lg,
          ),
          itemCount: count + 2,
          itemBuilder: (context, index) {
            if (index == 0) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (header != null) header,
                  if (widget.section == _Section.events)
                    Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: AppButton.text(
                        label: _history
                            ? context.spaceText('Upcoming and live', 'Mendatang dan berlangsung')
                            : context.spaceText('Past events', 'Acara sebelumnya'),
                        icon: _history ? AppIcons.calendar03 : AppIcons.workHistory,
                        onPressed: () {
                          _history = !_history;
                          _pages.clear();
                          _refresh();
                        },
                      ),
                    ),
                  if (failure != null)
                    NovaSyncIndicator(syncing: false, error: failure, onRetry: _refresh)
                  else if (page.fromCache)
                    AppButton.text(
                      label: context.spaceText('Cached · Refresh', 'Dari cache · Muat ulang'),
                      icon: AppIcons.refresh,
                      onPressed: _refresh,
                    ),
                  if (_pages.isNotEmpty)
                    AppButton.text(
                      label: context.spaceText('Previous page', 'Halaman sebelumnya'),
                      icon: AppIcons.arrowUp01,
                      onPressed: () {
                        _pages.removeLast();
                        _refresh();
                      },
                    ),
                  if (count == 0)
                    Padding(
                      padding: AppSpacing.cardInsets,
                      child: Text(
                        header != null
                            ? loc.wssNoComments
                            : switch (widget.section) {
                                _Section.announcements => context.spaceText(
                                  'No announcements yet.',
                                  'Belum ada pengumuman.',
                                ),
                                _Section.events =>
                                  _history
                                      ? context.spaceText('No past events.', 'Belum ada acara sebelumnya.')
                                      : context.spaceText('No events scheduled.', 'Belum ada jadwal acara.'),
                                _Section.pinned => loc.msgNoPinned,
                                _ => context.spaceText('No posts yet.', 'Belum ada postingan.'),
                              },
                        textAlign: TextAlign.center,
                        style: context.appColors.typography.bodySub,
                      ),
                    ),
                ],
              );
            }
            if (index > count) {
              return docs.length > count
                  ? AppButton.text(
                      label: loc.loadMore,
                      icon: AppIcons.arrowDown01,
                      onPressed: () {
                        _pages.add(docs[count - 1]);
                        _refresh();
                      },
                    )
                  : const SizedBox.shrink();
            }
            final doc = docs[index - 1];
            return _rows.putIfAbsent(
              doc.id,
              () => _Post(
                key: ValueKey(doc.id),
                board: widget.board,
                ref: doc.reference,
                data: doc.data(),
                parent: widget.thread,
              ),
            );
          },
        );
      },
    );
  }
}
