part of 'admin.dart';

enum _FormMode { provider, report, review, rule }

Future<bool> _form(
  BuildContext context,
  _FormMode mode,
  ContentData data,
  String owner,
) async {
  final loc = AppLocalizations.of(context);
  return await AppBottomSheet.show<bool>(
        context,
        title: switch (mode) {
          _FormMode.provider => loc.caConfigure(data['name']),
          _FormMode.report => loc.caReport,
          _FormMode.review => loc.caReview,
          _FormMode.rule => loc.caModerate,
        },
        child: StreamBuilder<User?>(
          stream: FirebaseAuth.instance.authStateChanges(),
          initialData: FirebaseAuth.instance.currentUser,
          builder: (context, snapshot) =>
              snapshot.data?.uid == owner && snapshot.data?.isAnonymous == false
              ? _Editor(mode: mode, data: data, owner: owner)
              : Text(loc.reqDenied),
        ),
      ) ??
      false;
}

class _Editor extends StatefulWidget {
  const _Editor({required this.mode, required this.data, required this.owner});
  final _FormMode mode;
  final ContentData data;
  final String owner;

  @override
  State<_Editor> createState() => _EditorState();
}

class _EditorState extends State<_Editor> {
  final _key = GlobalKey<FormState>();
  final _fields = <String, String>{};
  ContentData get _row => widget.data;
  late bool _enabled = _row['enabled'] == true;
  late bool _hidden = _row['hidden'] == true;
  late String _status = switch (_row['status']) {
    'open' => 'working',
    'working' => 'resolved',
    _ => 'open',
  };
  late String _issue = _row['reading'] == true
      ? 'missingChapter'
      : 'brokenEpisode';
  bool _busy = false;
  Object? _error;

  String _value(String key) => _fields[key]?.trim() ?? '';
  int _number(String key) => int.tryParse(_value(key)) ?? 0;

  Future<void> _submit({bool reset = false}) async {
    if (_busy || widget.owner != _account) return;
    if (!reset && !_key.currentState!.validate()) return;
    _key.currentState!.save();
    final loc = AppLocalizations.of(context);
    if (reset &&
        !await AppDialog.confirm(
          context,
          title: loc.caReset,
          body: loc.caResetHint,
          confirmLabel: loc.caReset,
          danger: true,
        ))
      return;
    if (!mounted) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final (String action, ContentData input) = switch (widget.mode) {
      _FormMode.provider => (
        'admin.configure',
        <String, dynamic>{
          'provider': _row['id'],
          'version': _row['version'],
          'patch': {
            'enabled': _enabled,
            'priority': _number('priority'),
            if (_row['scheduled'] != false)
              'intervalMinutes': _number('intervalMinutes'),
            'ttlMinutes': _number('ttlMinutes'),
          },
        },
      ),
      _FormMode.report => (
        'report.create',
        <String, dynamic>{
          'contentId': _row['contentId'],
          'title': _row['title'],
          'unitId': _row['unitId'],
          'issue': _issue,
          'location': _value('location'),
          'note': _value('note'),
        },
      ),
      _FormMode.review => (
        'admin.review',
        <String, dynamic>{
          'id': _row['id'],
          'version': _row['version'],
          'status': _status,
          'resolution': _value('resolution'),
        },
      ),
      _FormMode.rule => (
        'admin.moderate',
        <String, dynamic>{
          'contentId': _row['contentId'],
          'version': _row['version'],
          'patch': reset
              ? <String, dynamic>{}
              : {
                  'hidden': _hidden,
                  'title': _value('title'),
                  'year': _number('year'),
                  'synopsis': _value('synopsis'),
                  'duplicateOf': _value('duplicateOf'),
                },
        },
      ),
    };
    try {
      final result = await ContentRepository.instance.command(action, {
        ...input,
        'account': widget.owner,
      });
      if (!mounted) return;
      if (widget.owner != _account)
        throw const ContentFailure('unauthenticated');
      AppNotification.success(
        widget.mode == _FormMode.report
            ? result['duplicate'] == true
                  ? loc.caAlreadyReported
                  : loc.caReported
            : loc.caSaved,
      );
      Navigator.of(context).pop(true);
    } on ContentFailure catch (error) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = error;
        });
      }
    }
  }

  Widget _field(
    String key,
    String label, {
    int lines = 1,
    int? limit,
    int? min,
    int? max,
    String? initial,
    String? hint,
    bool required = false,
  }) {
    final loc = AppLocalizations.of(context);
    final start = initial ?? _row[key]?.toString() ?? '';
    return AppFieldLabel(
      label: label,
      child: TextFormField(
        key: ValueKey(key),
        initialValue: start,
        style: context.appColors.typography.body,
        keyboardType: min != null
            ? TextInputType.number
            : lines > 1
            ? TextInputType.multiline
            : TextInputType.text,
        maxLines: lines,
        maxLength: limit,
        decoration: InputDecoration(
          filled: true,
          hintText: hint,
          errorMaxLines: 3,
        ),
        validator: (raw) {
          final value = raw?.trim() ?? '';
          if (value.isEmpty) return required ? loc.caRequired : null;
          if (min != null && max != null) {
            final n = int.tryParse(value);
            if (n == null || n < min || n > max) return loc.caRange(min, max);
          }
          if (key == 'duplicateOf' &&
              (value == _row['contentId'] ||
                  !RegExp(r'^[a-z0-9_-]{1,48}:.+$').hasMatch(value))) {
            return loc.caIdHint;
          }
          return null;
        },
        onSaved: (text) => _fields[key] = text ?? '',
      ),
    );
  }

  List<Widget> _provider(AppLocalizations loc) {
    final text = context.appColors.typography;
    return [
      Text(loc.caVersion(_row['version']), style: text.bodyStrong),
      Text(
        loc.caKinds(
          (_row['kinds'] as List).cast<String>().map(loc.category).join(', '),
        ),
        style: text.bodySub,
      ),
      SelectableText(
        [_row['site'], _row['license']].whereType<String>().join('\n'),
        style: text.bodySub,
      ),
      SwitchListTile.adaptive(
        contentPadding: EdgeInsets.zero,
        title: Text(loc.caEnabled),
        value: _enabled,
        onChanged: (value) => setState(() => _enabled = value),
      ),
      _field('priority', loc.caPriority, required: true, min: 0, max: 100),
      if (_row['scheduled'] != false)
        _field(
          'intervalMinutes',
          loc.caInterval,
          required: true,
          min: _row['minIntervalMinutes'],
          max: 1440,
        ),
      _field(
        'ttlMinutes',
        loc.caTtl,
        required: true,
        min: _row['minTtlMinutes'],
        max: 1440,
      ),
    ];
  }

  List<Widget> _report(AppLocalizations loc) {
    final reading = _row['reading'] == true;
    final missing = _issue == 'missingEpisode' || _issue == 'missingChapter';
    return [
      Text(
        [
          _row['title'],
          _row['unitTitle'],
        ].whereType<String>().where((s) => s.isNotEmpty).join(' · '),
        style: context.appColors.typography.bodyStrong,
      ),
      AppDropdown<String>(
        label: loc.caIssue,
        value: _issue,
        options: [
          if (reading)
            'missingChapter'
          else ...[
            'brokenEpisode',
            'missingEpisode',
            'missingSubtitle',
          ],
          'metadata',
          'duplicate',
          'other',
        ],
        labelOf: (issue) => _issueLabel(loc, issue),
        onChanged: (issue) => setState(() => _issue = issue),
      ),
      _field(
        'location',
        reading ? loc.caChapter : loc.caEpisode,
        limit: 100,
        required: missing,
        initial: _row['number'] > 0 ? '${_row['number']}' : '',
      ),
      _field(
        'note',
        loc.caNotes,
        lines: 3,
        limit: 1000,
        required: _issue == 'other',
      ),
    ];
  }

  List<Widget> _review(AppLocalizations loc) => [
    Text(_row['title'], style: context.appColors.typography.bodyStrong),
    AppDropdown<String>(
      label: loc.caQueueStatus,
      value: _status,
      options: _states
          .where((value) => value != _row['status'])
          .toList(growable: false),
      labelOf: (state) => _stateLabel(loc, state),
      onChanged: (state) => setState(() => _status = state),
    ),
    _field('resolution', loc.caResolution, lines: 3, limit: 500),
  ];

  List<Widget> _rule(AppLocalizations loc) => [
    SelectableText(
      _row['contentId'],
      style: context.appColors.typography.bodyStrong,
    ),
    Text(loc.caOverrideHint, style: context.appColors.typography.bodySub),
    SwitchListTile.adaptive(
      contentPadding: EdgeInsets.zero,
      title: Text(loc.caHide),
      value: _hidden,
      onChanged: (hidden) => setState(() => _hidden = hidden),
    ),
    if (_row['suggestedDuplicate'] case String other)
      SelectableText(loc.caDuplicateOf(other)),
    _field('duplicateOf', loc.caCanonical, hint: loc.caIdHint, limit: 512),
    _field('title', loc.reqFieldTitle, limit: 250),
    _field(
      'year',
      loc.reqFieldYear,
      min: 1800,
      max: 2200,
      initial: _row['year'] == 0 ? '' : null,
    ),
    _field('synopsis', loc.imSynopsis, lines: 4, limit: 4000),
    if (_row['status'] == 'active')
      AppButton.subtleDanger(
        label: loc.caReset,
        onPressed: () => _submit(reset: true),
      ),
  ];

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    return PopScope(
      canPop: !_busy,
      child: AbsorbPointer(
        absorbing: _busy,
        child: Form(
          key: _key,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final field in switch (widget.mode) {
                _FormMode.provider => _provider(loc),
                _FormMode.report => _report(loc),
                _FormMode.review => _review(loc),
                _FormMode.rule => _rule(loc),
              })
                Padding(
                  padding: const EdgeInsets.only(bottom: AppSpacing.md),
                  child: field,
                ),
              if (_error != null)
                Semantics(
                  liveRegion: true,
                  child: Text(
                    _failure(loc, _error!),
                    style: context.appColors.typography.body.copyWith(
                      color: context.appColors.danger,
                    ),
                  ),
                ),
              AppButton.primary(
                label: widget.mode == _FormMode.report
                    ? loc.caSend
                    : loc.caSave,
                loading: _busy,
                onPressed: _submit,
              ),
              AppButton.subtle(
                label: MaterialLocalizations.of(context).cancelButtonLabel,
                onPressed: () => Navigator.pop(context),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
