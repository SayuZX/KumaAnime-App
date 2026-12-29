part of '../space_board.dart';

class _Thread extends StatefulWidget {
  const _Thread(this.board, this.post);
  final _Board board;
  final NovaDocument post;

  @override
  State<_Thread> createState() => _ThreadState();
}

class _ThreadState extends State<_Thread> {
  late Stream<NovaSnapshot> _stream = widget.post.snapshots();
  final _body = TextEditingController();
  bool _sending = false;
  int _page = 0;

  @override
  void dispose() {
    _body.dispose();
    super.dispose();
  }

  Future<void> _send(_Board board) async {
    if (_sending || _body.text.trim().isEmpty) return;
    setState(() => _sending = true);
    final sent = await board.submit(context, 'comment', {
      'postId': widget.post.id,
      'body': _body.text.trim(),
    });
    if (!mounted) return;
    if (sent) {
      _body.clear();
      _page++;
    }
    setState(() => _sending = false);
  }

  @override
  Widget build(BuildContext context) => LiveSpace(
    initial: widget.board.room,
    builder: (context, room) {
      final board = _Board(room);
      final loc = AppLocalizations.of(context);
      final active = TickerMode.valuesOf(context).enabled;
      return Scaffold(
        body: Column(
          children: [
            NChatFloatingHeader(
              title: context.spaceText('Thread', 'Diskusi'),
              subtitle: room.name,
              showAvatar: false,
            ),
            Expanded(
              child: SpaceBody(
                child: StreamBuilder<NovaSnapshot>(
                  stream: active ? _stream : null,
                  builder: (context, snapshot) {
                    if (snapshot.hasError)
                      return NovaErrorState(error: snapshot.error!, onRetry: () => setState(() => _stream = widget.post.snapshots()));
                    if (!snapshot.hasData) return const Center(child: AppLoading(size: 24));
                    final data = snapshot.data!.data();
                    if (data == null)
                      return Center(child: Text(context.spaceText('Post removed.', 'Postingan dihapus.')));
                    return Column(
                      children: [
                        Expanded(
                          child: _Feed(
                            key: ValueKey(_page),
                            board: board,
                            thread: widget.post.id,
                            active: active,
                            header: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                const SizedBox(height: AppSpacing.sm),
                                _Post(board: board, ref: widget.post, data: data, expanded: true),
                                NChatSectionLabel(
                                  loc.wssComments,
                                  count: data['commentCount'] as int,
                                  padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
                                ),
                              ],
                            ),
                          ),
                        ),
                        if (data['locked'] == true || !board.writable)
                          Padding(
                            padding: AppSpacing.cardInsets,
                            child: Text(
                              data['locked'] == true
                                  ? context.spaceText('This thread is locked.', 'Diskusi ini dikunci.')
                                  : context.spaceText(
                                      'Read only · You’re muted',
                                      'Hanya baca · Kamu dibisukan',
                                    ),
                              style: context.appColors.typography.bodySub,
                            ),
                          )
                        else
                          Padding(
                            padding: AppSpacing.cardInsetsCompact,
                            child: Row(
                              children: [
                                Expanded(
                                  child: AppTextField(
                                    controller: _body,
                                    enabled: !_sending,
                                    maxLength: 1500,
                                    hint: loc.wssCommentHint,
                                    textInputAction: TextInputAction.send,
                                    onSubmitted: (_) => _send(board),
                                  ),
                                ),
                                const SizedBox(width: AppSpacing.sm),
                                if (_sending)
                                  const Padding(padding: AppSpacing.cardInsets, child: AppLoading(size: 20))
                                else
                                  ValueListenableBuilder<TextEditingValue>(
                                    valueListenable: _body,
                                    builder: (context, value, child) => AppIconButton(
                                      icon: AppIcons.sent,
                                      tooltip: loc.ncSend,
                                      filled: true,
                                      onPressed: value.text.trim().isEmpty ? null : () => _send(board),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                      ],
                    );
                  },
                ),
              ),
            ),
          ],
        ),
      );
    },
  );
}

class _Event extends StatefulWidget {
  const _Event({
    required this.data,
    required this.uid,
    required this.post,
    required this.going,
    required this.onChange,
  });
  final _Data data;
  final String uid;
  final NovaDocument post;
  final bool going;
  final ValueChanged<bool>? onChange;

  @override
  State<_Event> createState() => _EventState();
}

class _EventState extends State<_Event> {
  Timer? _boundary;
  bool _joining = false;
  DateTime get start => (widget.data['startsAt'] as Timestamp).toDate();
  DateTime get end => (widget.data['endsAt'] as Timestamp).toDate();

  @override
  void dispose() {
    _boundary?.cancel();
    super.dispose();
  }

  Future<void> _join() async {
    if (_joining) return;
    setState(() => _joining = true);
    try {
      await openBoardParty(
        context,
        post: widget.post,
        uid: widget.uid,
        startsAt: start,
        endsAt: end,
        title: widget.data['media'] as String,
        audio: widget.data['kind'] == 'listen',
      );
    } finally {
      if (mounted) setState(() => _joining = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final now = DateTime.now();
    final upcoming = now.isBefore(start);
    final ended = !now.isBefore(end);
    final going = widget.going;
    _boundary?.cancel();
    if (!ended && TickerMode.valuesOf(context).enabled) {
      _boundary = Timer((upcoming ? start : end).difference(now), () {
        if (mounted) setState(() {});
      });
    }
    final party = widget.data['media'] != null;
    final status = ended
        ? context.spaceText('Ended', 'Selesai')
        : upcoming
        ? context.spaceText('Scheduled', 'Terjadwal')
        : context.spaceText('Live now', 'Berlangsung');
    return Padding(
      padding: const EdgeInsets.only(top: AppSpacing.sm),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (party) Text(widget.data['media'] as String, style: colors.typography.bodyStrong),
          Text(
            '$status · ${_stamp(context, start)} – ${DateUtils.isSameDay(start, end) ? TimeOfDay.fromDateTime(end).format(context) : _stamp(context, end)}',
            style: colors.typography.bodySub,
          ),
          Text(
            '${widget.data['attending']} ${context.spaceText('going', 'hadir')}',
            style: colors.typography.caption,
          ),
          if (!ended)
            Wrap(
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.xs,
              children: [
                AppButton.secondary(
                  icon: going ? AppIcons.checkmarkCircle01 : AppIcons.calendar03,
                  label: going
                      ? context.spaceText('Cancel RSVP', 'Batal hadir')
                      : context.spaceText('I’m going', 'Ikut'),
                  onPressed: widget.onChange == null ? null : () => widget.onChange!(!going),
                ),
                if (party)
                  AppButton.primary(
                    icon: AppIcons.play,
                    loading: _joining,
                    label: context.spaceText('Join party', 'Gabung acara'),
                    onPressed: _joining ? null : _join,
                  ),
              ],
            ),
        ],
      ),
    );
  }
}
