import 'dart:async';
import 'dart:convert';

import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatRoutes.dart';
import 'package:material_ui/material_ui.dart';

import '../settings/navigation/components.dart';
import '../standing/presentation.dart';
import '../standing/repository.dart';
import 'center.dart';
import 'policy.dart';
import 'repository.dart';

extension _ToolCopy on AppLocalizations {
  String get privateNote => localeName == 'id'
      ? 'Catatan internal · hanya untuk tim moderasi'
      : 'Internal note · moderation team only';
  String get chooseFeature => localeName == 'id'
      ? 'Pilih setidaknya satu fitur.'
      : 'Select at least one feature.';
  String get optionalEvidence => localeName == 'id'
      ? 'Bukti tambahan (opsional)'
      : 'Additional evidence (optional)';
  String get nextPage => localeName == 'id' ? 'Berikutnya' : 'Next';
  String get previousPage => localeName == 'id' ? 'Sebelumnya' : 'Previous';
  String get editAction => localeName == 'id' ? 'Ubah tindakan' : 'Edit action';
  String get reviewAction =>
      localeName == 'id' ? 'Tinjau tindakan' : 'Review action';
  String get noFeatures => localeName == 'id'
      ? 'Tidak ada fitur yang dibatasi'
      : 'No features restricted';
}

const _profileTools = [
  ('viewStanding', AppIcons.award01),
  ('warning', AppIcons.flag02),
  ('violation', AppIcons.shield01),
  ('timeout', AppIcons.timer01),
  ('restriction', AppIcons.shieldUser),
  ('viewReports', AppIcons.file01),
  ('violationHistory', AppIcons.clock01),
  ('resetAvatar', AppIcons.userCircle),
  ('resetBanner', AppIcons.image01),
  ('resetName', AppIcons.userEdit01),
  ('removeBio', AppIcons.eraser),
  ('removePost', AppIcons.delete02),
  ('note', AppIcons.file01),
  ('requestSuspension', AppIcons.userBlock01),
];
const _messageTools = [
  ('deleteMessage', AppIcons.delete02),
  ('deleteEveryone', AppIcons.eraser),
  ('warnUser', AppIcons.flag02),
  ('timeoutUser', AppIcons.timer01),
  ('sendStanding', AppIcons.shield01),
  ('createCase', AppIcons.file01),
  ('viewUserStanding', AppIcons.award01),
  ('removeMember', AppIcons.userRemove01),
  ('restrictMedia', AppIcons.image01),
  ('escalateReport', AppIcons.shieldUser),
];

Future<void> showModerationTools(
  BuildContext context,
  ModerationRepository repository, {
  required String targetUid,
  required bool Function() permitted,
  String? roomId,
  String? messageId,
  String? preview,
}) async {
  if (!repository.current() || !permitted() || repository.owner == targetUid)
    return;
  final l = AppLocalizations.of(context);
  final tools = messageId == null ? _profileTools : _messageTools;
  final selection = await AppBottomSheet.show<String>(
    context,
    title: l.modLabel('tools'),
    child: Builder(
      builder: (sheet) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (preview != null) _Preview(preview),
          for (final (key, icon) in tools)
            FluentTile(
              icon: icon,
              title: l.modLabel(key),
              onTap: () => Navigator.pop(sheet, key),
            ),
        ],
      ),
    ),
  );
  if (!context.mounted ||
      selection == null ||
      !repository.current() ||
      !permitted())
    return;
  switch (selection) {
    case 'viewReports':
      await NChatRoutes.push<void>(
        context,
        ModeratorReports(repository: repository, targetUid: targetUid),
      );
    case 'viewStanding' || 'viewUserStanding' || 'violationHistory':
      await NChatRoutes.push<void>(
        context,
        ModeratorDossier(
          repository: repository,
          targetUid: targetUid,
          section: selection == 'violationHistory' ? 'history' : null,
        ),
      );
    default:
      await openModerationAction(
        context,
        repository,
        targetUid: targetUid,
        operation: selection,
        roomId: roomId,
        messageId: messageId,
        preview: preview,
        permitted: permitted,
      );
  }
}

Future<bool> openModerationAction(
  BuildContext context,
  ModerationRepository repository, {
  required String targetUid,
  required String operation,
  String? reportId,
  String? postId,
  String? roomId,
  String? messageId,
  String? preview,
  bool Function()? permitted,
}) async {
  if (!repository.current() ||
      repository.owner == targetUid ||
      permitted?.call() == false)
    return false;
  if (operation == 'removePost' && postId == null) {
    final post = await NChatRoutes.push<ModRow>(
      context,
      _PostPicker(repository, targetUid),
    );
    if (!context.mounted ||
        post == null ||
        !repository.current() ||
        permitted?.call() == false)
      return false;
    postId = post['id'] as String;
    preview = _postText(post);
  }
  final saved = await NChatRoutes.push<bool>(
    context,
    _ActionForm(
      repository: repository,
      permitted: permitted,
      titleKey: operation,
      preview: preview,
      fields: {
        'targetUid': targetUid,
        'operation': switch (operation) {
          'warnUser' => 'warning',
          'timeoutUser' => 'timeout',
          'sendStanding' => 'violation',
          'restrictMedia' => 'restriction',
          _ => operation,
        },
        'reportId': ?reportId,
        'postId': ?postId,
        'roomId': ?roomId,
        'messageId': ?messageId,
      },
    ),
  );
  if (saved == true && context.mounted && repository.current()) {
    AppNotification.success(AppLocalizations.of(context).modLabel('saved'));
  }
  return saved == true;
}

class _Preview extends StatelessWidget {
  const _Preview(this.value);
  final String value;

  @override
  Widget build(BuildContext context) => Text(
    value,
    style: context.appColors.typography.bodySub,
    maxLines: 4,
    overflow: TextOverflow.ellipsis,
  );
}

class _ActionForm extends StatefulWidget {
  const _ActionForm({
    required this.repository,
    required this.fields,
    required this.titleKey,
    required this.preview,
    required this.permitted,
  });
  final ModerationRepository repository;
  final ModRow fields;
  final String titleKey;
  final String? preview;
  final bool Function()? permitted;

  @override
  State<_ActionForm> createState() => _ActionFormState();
}

class _ActionFormState extends State<_ActionForm> {
  final _form = GlobalKey<FormState>();
  final _reason = TextEditingController();
  final _evidence = TextEditingController();
  final _scroll = ScrollController();
  late final StreamSubscription<void> _changes;
  final _features = <String>{};
  String _category = moderationCategories.first;
  String _severity = moderationSeverities.first;
  int _minutes = moderationDurations.first;
  bool _saving = false;
  Object? _error;
  ModRow? _review;
  String? _lastPayload;
  String? _requestId;

  String get _operation => widget.fields['operation'] as String;
  bool get _media => widget.titleKey == 'restrictMedia';
  bool get _custom =>
      _operation == 'violation' || (_operation == 'restriction' && !_media);
  bool get _timed => _custom || _media || _operation == 'timeout';
  bool get _allowed =>
      widget.repository.current() && (widget.permitted?.call() ?? true);

  @override
  void initState() {
    super.initState();
    _changes = widget.repository.changes().listen(
      (_) {
        if (mounted && !_allowed) setState(() {});
      },
      onError: (Object error) {
        if (mounted) setState(() => _error = error);
      },
    );
  }

  @override
  void dispose() {
    _changes.cancel();
    _reason.dispose();
    _evidence.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _prepare() {
    if (_saving || _review != null || !_form.currentState!.validate()) return;
    FocusScope.of(context).unfocus();
    final fields = {
      ...widget.fields,
      'reason': _reason.text.trim(),
      if (_evidence.text.trim().isNotEmpty) 'evidence': _evidence.text.trim(),
      if (_timed) 'durationMinutes': _minutes,
      if (_operation == 'violation') ...{
        'category': _category,
        'severity': _severity,
      },
      if (_custom)
        'features': moderationFeatures.where(_features.contains).toList(),
      if (_media) 'features': const ['images', 'stickers', 'voice'],
    };
    final payload = jsonEncode(fields);
    if (_lastPayload != payload) {
      _lastPayload = payload;
      _requestId = StandingRepository.requestId();
    }
    setState(() => _review = {...fields, 'requestId': _requestId});
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  Future<void> _save() async {
    if (_saving || _review == null) return;
    if (!_allowed) {
      setState(() {});
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.repository.request('moderate', _review!);
      if (mounted) Navigator.pop(context, true);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = error;
      });
    }
  }

  Widget _choices<T>(
    String label,
    Iterable<T> values,
    String Function(T) text,
    bool Function(T) selected,
    void Function(T) select,
  ) => AppFieldLabel(
    label: label,
    child: Wrap(
      spacing: AppSpacing.sm,
      children: [
        for (final value in values)
          FluentChip(
            key: ValueKey('moderation.$value'),
            label: text(value),
            selected: selected(value),
            onTap: () => setState(() => select(value)),
          ),
      ],
    ),
  );

  List<Widget> _inputs(AppLocalizations l) => [
    StandingReasonField(
      controller: _reason,
      label: l.modLabel('reason'),
      enabled: true,
    ),
    if (_operation == 'violation') ...[
      _choices<String>(
        l.modLabel('category'),
        moderationCategories,
        l.modLabel,
        (v) => v == _category,
        (v) => _category = v,
      ),
      _choices<String>(
        l.modLabel('severity'),
        moderationSeverities,
        l.modLabel,
        (v) => v == _severity,
        (v) => _severity = v,
      ),
    ],
    if (_timed)
      _choices<int>(
        l.modLabel('duration'),
        moderationDurations,
        (v) => standingDuration(l, v),
        (v) => _minutes == v,
        (v) => _minutes = v,
      ),
    if (_custom)
      FormField<Set<String>>(
        validator: (_) => _operation == 'restriction' && _features.isEmpty
            ? l.chooseFeature
            : null,
        builder: (state) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _choices<String>(
              l.modLabel('features'),
              moderationFeatures,
              l.modLabel,
              _features.contains,
              (v) {
                if (!_features.remove(v)) _features.add(v);
                state.didChange(_features);
                if (state.hasError) state.validate();
              },
            ),
            if (state.errorText case final error?)
              NovaFeedback(compact: true, error: true, message: error),
          ],
        ),
      ),
    if (_operation != 'note')
      AppFieldLabel(
        label: l.optionalEvidence,
        child: TextFormField(
          key: const ValueKey('moderation.evidence'),
          controller: _evidence,
          minLines: 2,
          maxLines: 5,
          maxLength: 1000,
          style: context.appColors.typography.body,
          decoration: const InputDecoration(filled: true, errorMaxLines: 3),
          validator: (text) =>
              (text?.trim().runes.length ?? 0) > 1000 ? l.epTextTooLong : null,
        ),
      ),
    AppButton.primary(
      key: const ValueKey('moderation.review'),
      label: l.reviewAction,
      expand: true,
      onPressed: _prepare,
    ),
  ];

  List<Widget> _summary(AppLocalizations l, ModRow fields) {
    final features = switch (_operation) {
      'timeout' => const ['messages', 'calls', 'rooms', 'together'],
      'warning' => const <String>[],
      _ => fields['features'] as List<String>?,
    };
    final duration = _operation == 'warning'
        ? 1440
        : fields['durationMinutes'] as int?;
    return [
      for (final key in ['reason', 'evidence', 'category', 'severity'])
        if (fields[key] case final String value)
          AppFieldLabel(
            label: l.modLabel(key),
            child: Text(
              key == 'category' || key == 'severity'
                  ? l.modLabel(value)
                  : value,
            ),
          ),
      if (duration != null)
        AppFieldLabel(
          label: l.modLabel('duration'),
          child: Text(standingDuration(l, duration)),
        ),
      if (features != null)
        AppFieldLabel(
          label: l.modLabel('features'),
          child: Text(
            features.isEmpty
                ? l.noFeatures
                : features.map(l.modLabel).join(' · '),
          ),
        ),
      if (_error != null)
        NovaFeedback(
          error: true,
          compact: true,
          message: standingError(l, _error, saving: true),
        ),
      AppButton.primary(
        key: const ValueKey('moderation.confirm'),
        label: l.modLabel('confirm'),
        expand: true,
        loading: _saving,
        onPressed: _saving || !_allowed ? null : _save,
      ),
      AppButton.text(
        label: l.editAction,
        expand: true,
        onPressed: _saving
            ? null
            : () => setState(() {
                _review = null;
                _error = null;
              }),
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    if (!_allowed && !_saving) {
      return HubScaffold(
        title: l.modLabel('tools'),
        children: [NovaFeedback(error: true, message: l.reqDenied)],
      );
    }
    return PopScope<bool>(
      canPop: !_saving,
      child: PrimaryScrollController(
        controller: _scroll,
        child: HubScaffold(
          title: l.modLabel(widget.titleKey),
          busy: _saving,
          children: [
            NovaSection(
              title: _review == null ? l.modLabel('details') : l.reviewAction,
              child: Form(
                key: _form,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: AppSpacing.md,
                  children: [
                    Text(
                      'UID · ${widget.fields['targetUid']}',
                      style: context.appColors.typography.bodySub,
                    ),
                    if (widget.fields['reportId'] case final String id)
                      Text('${l.modLabel('caseId')} · $id'),
                    if (widget.preview case final preview?) _Preview(preview),
                    if (_operation == 'note') Text(l.privateNote),
                    if (_review case final fields?)
                      ..._summary(l, fields)
                    else
                      ..._inputs(l),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

String _postText(ModRow post) {
  final text = (post['text'] as String?)?.trim() ?? '';
  return text.isEmpty ? '${post['type']} · ${post['id']}' : text;
}

class _PostPicker extends StatefulWidget {
  const _PostPicker(this.repository, this.uid);
  final ModerationRepository repository;
  final String uid;

  @override
  State<_PostPicker> createState() => _PostPickerState();
}

class _PostPickerState extends State<_PostPicker> {
  final _pages = <String?>[null];
  late Future<ModRow> _page = _fetch();

  Future<ModRow> _fetch() => widget.repository.request('posts', {
    'targetUid': widget.uid,
    'cursor': ?_pages.last,
  });

  void _load({String? next, bool previous = false}) => setState(() {
    if (previous) _pages.removeLast();
    if (next != null) _pages.add(next);
    _page = _fetch();
  });

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    return Scaffold(
      backgroundColor: context.appColors.background,
      appBar: FluentAppBar(title: l.modLabel('removePost')),
      body: SafeArea(
        child: FutureBuilder<ModRow>(
          future: _page,
          builder: (context, snapshot) {
            if (snapshot.connectionState != ConnectionState.done) {
              return const Center(child: AppLoading());
            }
            final page = snapshot.data;
            final rows = (page?['rows'] as List? ?? const []).cast<ModRow>();
            final next = page?['next'] as String?;
            return ListView.builder(
              key: ValueKey(_pages.last),
              padding: const EdgeInsets.all(AppSpacing.md),
              itemCount: rows.length + 1,
              itemBuilder: (context, index) {
                if (index == rows.length) {
                  return Column(
                    children: [
                      if (snapshot.hasError) ...[
                        NovaFeedback(
                          error: true,
                          message: standingError(l, snapshot.error),
                        ),
                        AppButton.text(
                          label: l.retry,
                          onPressed: () => _load(),
                        ),
                      ] else if (rows.isEmpty)
                        Text(l.modLabel('noResults')),
                      Wrap(
                        children: [
                          if (_pages.length > 1)
                            AppButton.text(
                              label: l.previousPage,
                              onPressed: () => _load(previous: true),
                            ),
                          if (next != null)
                            AppButton.text(
                              label: l.nextPage,
                              onPressed: () => _load(next: next),
                            ),
                        ],
                      ),
                    ],
                  );
                }
                final post = rows[index];
                return HubRow(
                  icon: AppIcons.file01,
                  title: _postText(post),
                  detail: post['createdAt'] is int
                      ? standingDate(
                          context,
                          DateTime.fromMillisecondsSinceEpoch(
                            post['createdAt'] as int,
                          ),
                        )
                      : post['id'] as String,
                  onTap: () => Navigator.pop(context, post),
                );
              },
            );
          },
        ),
      ),
    );
  }
}
