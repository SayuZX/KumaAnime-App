part of '../space_board.dart';

(String, Object) _kind(BuildContext context, String kind) => switch (kind) {
  'announcement' => (
    context.spaceText('Announcement', 'Pengumuman'),
    AppIcons.megaphone01,
  ),
  'poll' => (AppLocalizations.of(context).ncAttachPoll, AppIcons.chartBarLine),
  'event' => (context.spaceText('Event', 'Acara'), AppIcons.calendar03),
  'watch' => (
    context.spaceText('Watch party', 'Nonton bareng'),
    AppIcons.film01,
  ),
  'listen' => (
    context.spaceText('Listening party', 'Dengar bareng'),
    AppIcons.headphones,
  ),
  _ => (context.spaceText('Post', 'Postingan'), AppIcons.news01),
};

class _PublishMenu extends StatelessWidget {
  const _PublishMenu(this.board, {this.channelId = '', this.onPublished});
  final _Board board;
  final String channelId;
  final ValueChanged<String>? onPublished;

  @override
  Widget build(BuildContext context) => NChatOverflowMenuButton(
    size: 48,
    icon: AppIcons.add01,
    tooltip: context.spaceText('Publish', 'Terbitkan'),
    entriesBuilder: () => [
      for (final kind in [
        if (board.community) ...['post', 'poll'],
        if (board.can('announce')) ...[
          'announcement',
          'event',
          'watch',
          'listen',
        ],
      ])
        NChatMenuEntry(
          icon: _kind(context, kind).$2,
          label: _kind(context, kind).$1,
          onTap: () async {
            final done = await NChatRoutes.push<bool>(
              context,
              LiveSpace(
                initial: board.room,
                builder: (_, room) => _Composer(_Board(room), kind, channelId),
              ),
              fullscreenDialog: true,
            );
            if (done == true && context.mounted) onPublished?.call(kind);
          },
        ),
    ],
  );
}

class _Composer extends StatefulWidget {
  const _Composer(this.board, this.kind, this.channelId);
  final _Board board;
  final String kind, channelId;

  @override
  State<_Composer> createState() => _ComposerState();
}

class _ComposerState extends State<_Composer> {
  final _title = TextEditingController();
  final _body = TextEditingController();
  final _media = TextEditingController();
  final _minutes = TextEditingController(text: '60');
  final _options = [TextEditingController(), TextEditingController()];
  DateTime _start = DateTime.now().add(const Duration(hours: 1));
  bool _sending = false;
  bool _now = false;
  String? _error;
  bool get _party => widget.kind == 'watch' || widget.kind == 'listen';
  bool get _event => _party || widget.kind == 'event';
  bool get _poll => widget.kind == 'poll';
  bool get _permitted =>
      widget.board.uid == SocialService.instance.memberUid &&
      (widget.kind == 'post' || _poll
          ? widget.board.community && widget.board.writable
          : widget.board.can('announce'));

  @override
  void dispose() {
    for (final field in [_title, _body, _media, _minutes, ..._options]) {
      field.dispose();
    }
    super.dispose();
  }

  Future<void> _schedule() async {
    final today = DateTime.now();
    final day = await showDatePicker(
      context: context,
      initialDate: _start.isBefore(today) ? today : _start,
      firstDate: today,
      lastDate: today.add(const Duration(days: 365)),
    );
    if (!mounted || day == null) return;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(_start),
    );
    if (!mounted || time == null) return;
    setState(() {
      _now = false;
      _start = DateTime(day.year, day.month, day.day, time.hour, time.minute);
    });
  }

  Future<void> _send() async {
    if (_sending || !_permitted) return;
    final loc = AppLocalizations.of(context);
    final title = _title.text.trim();
    final body = _body.text.trim();
    final options = [
      for (final field in _options)
        if (field.text.trim().isNotEmpty) field.text.trim(),
    ];
    final minutes = int.tryParse(_minutes.text);
    String? error;
    if (widget.kind != 'post' && title.isEmpty) {
      error = _poll
          ? loc.ncPollNeedQuestion
          : context.spaceText('Enter a title.', 'Masukkan judul.');
    } else if (!_event && !_poll && body.isEmpty) {
      error = context.spaceText(
        'Write a message first.',
        'Tulis pesan terlebih dahulu.',
      );
    } else if (_poll && options.length < 2) {
      error = loc.ncPollNeedOptions;
    } else if (_poll &&
        options.map((v) => v.toLowerCase()).toSet().length != options.length) {
      error = context.spaceText(
        'Use distinct poll choices.',
        'Gunakan pilihan yang berbeda.',
      );
    } else if (_event && (minutes == null || minutes < 1 || minutes > 1440)) {
      error = context.spaceText('Use 1–1440 minutes.', 'Gunakan 1–1440 menit.');
    } else if (_event && !_now && !_start.isAfter(DateTime.now())) {
      error = context.spaceText(
        'Choose a future start time.',
        'Pilih waktu mulai mendatang.',
      );
    } else if (_party && _media.text.trim().isEmpty) {
      error = context.spaceText(
        'Name the shared title or track.',
        'Isi judul film atau lagu.',
      );
    }
    setState(() {
      _error = error;
      _sending = error == null;
    });
    if (error != null) return;
    final ok = await widget.board.submit(context, 'publish', {
      'kind': widget.kind,
      'title': title,
      'body': body,
      'channelId': widget.channelId,
      if (_poll) 'options': options,
      if (_event) ...{
        'start': (_now ? DateTime.now() : _start).millisecondsSinceEpoch,
        'minutes': minutes,
      },
      if (_party) 'media': _media.text.trim(),
    });
    if (!mounted) return;
    if (!ok) {
      setState(() => _sending = false);
      return;
    }
    AppNotification.success(context.spaceText('Published', 'Diterbitkan'));
    Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final colors = context.appColors;
    final title = _poll
        ? loc.ncPollQuestionLabel
        : context.spaceText('Title', 'Judul');
    final body = _event || _poll
        ? context.spaceText('Details (optional)', 'Rincian (opsional)')
        : loc.ncMessage;
    return Scaffold(
      body: Column(
        children: [
          NChatFloatingHeader(
            title: _kind(context, widget.kind).$1,
            subtitle: widget.board.room.name,
            showAvatar: false,
          ),
          Expanded(
            child: SpaceBody(
              child: ListView(
                padding: EdgeInsets.all(
                  AppSpacing.gutter(MediaQuery.sizeOf(context).width),
                ),
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                children: [
                  AppTextField(
                    controller: _title,
                    label: title,
                    maxLength: 120,
                    enabled: !_sending,
                    hint: _poll
                        ? loc.ncPollQuestionHint
                        : widget.kind == 'post'
                        ? context.spaceText('Optional', 'Opsional')
                        : title,
                  ),
                  const SizedBox(height: AppSpacing.md),
                  AppTextField(
                    controller: _body,
                    label: body,
                    hint: body,
                    maxLength: 4000,
                    maxLines: _event || _poll ? 3 : 6,
                    enabled: !_sending,
                    keyboardType: TextInputType.multiline,
                  ),
                  if (_poll) ...[
                    NChatSectionLabel(
                      loc.ncPollOptionsLabel,
                      padding: const EdgeInsets.symmetric(
                        vertical: AppSpacing.md,
                      ),
                    ),
                    for (final (index, option) in _options.indexed)
                      Row(
                        key: ObjectKey(option),
                        children: [
                          Expanded(
                            child: AppTextField(
                              controller: option,
                              enabled: !_sending,
                              hint: loc.ncPollOptionHint('${index + 1}'),
                              maxLength: 80,
                              margin: const EdgeInsets.only(
                                bottom: AppSpacing.sm,
                              ),
                            ),
                          ),
                          if (_options.length > 2)
                            AppIconButton(
                              icon: AppIcons.minusSign,
                              tooltip: loc.msgDelete,
                              onPressed: _sending
                                  ? null
                                  : () {
                                      setState(() => _options.removeAt(index));
                                      option.dispose();
                                    },
                            ),
                        ],
                      ),
                    if (_options.length < 8)
                      AppButton.text(
                        label: loc.ncPollAddOption,
                        icon: AppIcons.add01,
                        onPressed: _sending
                            ? null
                            : () => setState(
                                () => _options.add(TextEditingController()),
                              ),
                      ),
                    Text(
                      loc.ncPollPublicNote,
                      style: colors.typography.bodySub,
                    ),
                  ],
                  if (_event) ...[
                    if (_party) ...[
                      const SizedBox(height: AppSpacing.md),
                      AppTextField(
                        controller: _media,
                        enabled: !_sending,
                        maxLength: 160,
                        label: widget.kind == 'listen'
                            ? context.spaceText(
                                'Track and artist',
                                'Lagu dan artis',
                              )
                            : context.spaceText(
                                'Title and episode',
                                'Judul dan episode',
                              ),
                        hint: context.spaceText(
                          'Name only, not a link',
                          'Nama saja, bukan tautan',
                        ),
                      ),
                      const SizedBox(height: AppSpacing.sm),
                      Text(
                        context.spaceText(
                          'Each person selects their own local file. Playback follows the same clock. No files are uploaded.',
                          'Setiap peserta memilih berkas lokal sendiri. Pemutaran mengikuti waktu yang sama. Berkas tidak diunggah.',
                        ),
                        style: colors.typography.bodySub,
                      ),
                    ],
                    SwitchListTile.adaptive(
                      contentPadding: EdgeInsets.zero,
                      value: _now,
                      title: Text(
                        context.spaceText('Start now', 'Mulai sekarang'),
                      ),
                      onChanged: _sending
                          ? null
                          : (v) => setState(() => _now = v),
                    ),
                    if (!_now)
                      AppButton.secondary(
                        icon: AppIcons.calendar03,
                        label: _stamp(context, _start),
                        onPressed: _sending ? null : _schedule,
                      ),
                    const SizedBox(height: AppSpacing.md),
                    AppTextField(
                      controller: _minutes,
                      label: context.spaceText(
                        'Duration (minutes)',
                        'Durasi (menit)',
                      ),
                      enabled: !_sending,
                      hint: '1–1440',
                      maxLength: 4,
                      keyboardType: TextInputType.number,
                    ),
                  ],
                  if (!_permitted)
                    Text(
                      loc.nciChanged,
                      style: colors.typography.body.copyWith(
                        color: colors.danger,
                      ),
                    )
                  else if (_error != null)
                    Padding(
                      padding: const EdgeInsets.only(top: AppSpacing.md),
                      child: Semantics(
                        liveRegion: true,
                        child: Text(
                          _error!,
                          style: colors.typography.body.copyWith(
                            color: colors.danger,
                          ),
                        ),
                      ),
                    ),
                  const SizedBox(height: AppSpacing.lg),
                  AppButton.primary(
                    label: context.spaceText('Publish', 'Terbitkan'),
                    icon: AppIcons.sent,
                    loading: _sending,
                    onPressed: _sending || !_permitted ? null : _send,
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
