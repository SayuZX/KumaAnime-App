import 'package:intl/intl.dart' show DateFormat;
import 'package:kumaanime/core/design_system/design_system.dart';
import 'package:kumaanime/core/monetization/novaFunctions.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/nchat/calls/pages/call_display.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

import 'room_repository.dart';

enum RoomMode { link, schedule, channel }

String roomError(AppLocalizations loc, Object error) {
  if (error is FormatException) return loc.grNoAccess;
  if (error is! NovaMemberException || error.message == 'unknown_endpoint') {
    return novaErrorText(loc, error, fallback: loc.ncCallUnavailable);
  }
  return switch (error.message) {
    'room_full' => loc.grFull,
    'room_early' => loc.grEarly,
    'room_past' => loc.grPast,
    'room_busy' => loc.ncCallBusy,
    'mic_permission' => loc.ncCallMicPermission,
    'camera_permission' => loc.ncCallCamPermission,
    'room_limit' => loc.grLimit,
    'sfu_not_configured' => loc.grNoServer,
    _ => switch (error.code) {
      'not-found' => loc.grClosed,
      'permission-denied' || 'unauthenticated' => loc.grNoAccess,
      'resource-exhausted' => loc.grThrottled,
      _ => novaErrorText(loc, error, fallback: loc.ncCallUnavailable),
    },
  };
}

String roomDate(BuildContext context, DateTime date) => CallDisplay(
  AppLocalizations.of(context),
  use24Hours: MediaQuery.alwaysUse24HourFormatOf(context),
).timestamp(date);

class RoomEditor extends StatefulWidget {
  const RoomEditor({
    super.key,
    required this.repository,
    required this.convId,
    required this.mode,
    required this.directory,
  });

  final RoomRepository repository;
  final RoomDirectory directory;
  final RoomMode mode;
  final String convId;

  @override
  State<RoomEditor> createState() => _RoomEditorState();
}

class _RoomEditorState extends State<RoomEditor> {
  final _title = TextEditingController();
  final _focus = FocusNode();
  bool _video = false, _saving = false;
  String? _nameError, _error;
  late DateTime _start = widget.directory.now
      .add(const Duration(hours: 1))
      .copyWith(second: 0, millisecond: 0, microsecond: 0);
  bool get _schedule => widget.mode == RoomMode.schedule;
  bool get _channel => widget.mode == RoomMode.channel;

  @override
  void dispose() {
    _focus.dispose();
    _title.dispose();
    super.dispose();
  }

  Future<void> _date() async {
    final now = widget.directory.now;
    final date = await showDatePicker(
      context: context,
      initialDate: _start.isBefore(now) ? now : _start,
      firstDate: now,
      lastDate: now.add(const Duration(days: 365)),
    );
    if (date != null && mounted) {
      setState(
        () => _start = DateTime(
          date.year,
          date.month,
          date.day,
          _start.hour,
          _start.minute,
        ),
      );
    }
  }

  Future<void> _time() async {
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(_start),
    );
    if (time != null && mounted) {
      setState(
        () => _start = DateTime(
          _start.year,
          _start.month,
          _start.day,
          time.hour,
          time.minute,
        ),
      );
    }
  }

  Future<void> _save() async {
    if (_saving) return;
    final loc = AppLocalizations.of(context);
    final title = _title.text.trim();
    if (title.isEmpty ||
        title.runes.length > 64 ||
        title.contains(RegExp(r'[\x00-\x1f\u202a-\u202e]'))) {
      setState(() => _nameError = loc.grNameRequired);
      _focus.requestFocus();
      return;
    }
    if (_schedule && !_start.isAfter(widget.directory.now)) {
      setState(() => _error = loc.grPast);
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final room = await widget.repository.create(
        widget.convId,
        title,
        video: _video,
        channel: _channel,
        startsAt: _schedule ? _start : null,
      );
      if (mounted) Navigator.pop(context, room);
    } on Exception catch (error) {
      if (mounted)
        setState(() {
          _saving = false;
          _error = roomError(loc, error);
        });
    }
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final colors = context.appColors;
    final title = _channel
        ? loc.grNewChannel
        : _schedule
        ? loc.grSchedule
        : loc.grNew;
    return Scaffold(
      backgroundColor: colors.background,
      appBar: FluentAppBar(title: title),
      body: CallsBody(
        child: ListView(
          padding: EdgeInsets.all(
            AppSpacing.gutter(MediaQuery.sizeOf(context).width),
          ),
          children: [
            TextField(
              controller: _title,
              focusNode: _focus,
              autofocus: true,
              enabled: !_saving,
              maxLength: 64,
              textCapitalization: TextCapitalization.sentences,
              decoration: InputDecoration(
                labelText: _channel ? loc.grChannelName : loc.grName,
                errorText: _nameError,
                errorMaxLines: 3,
              ),
              onChanged: (_) {
                if (_nameError != null) setState(() => _nameError = null);
              },
            ),
            if (!_channel)
              NovaSettingsCard(
                padding: EdgeInsets.zero,
                child: Column(
                  children: [
                    SwitchListTile.adaptive(
                      value: _video,
                      secondary: AppIcon(
                        _video ? AppIcons.video01 : AppIcons.mic01,
                      ),
                      title: Text(
                        loc.ncCallVideo,
                        style: colors.typography.bodyStrong,
                      ),
                      onChanged: _saving
                          ? null
                          : (value) => setState(() => _video = value),
                    ),
                    if (_schedule) ...[
                      ListTile(
                        leading: const AppIcon(AppIcons.calendar03),
                        title: Text(loc.grDate),
                        subtitle: Text(
                          DateFormat.yMMMMd(loc.localeName).format(_start),
                        ),
                        onTap: _saving ? null : _date,
                      ),
                      ListTile(
                        leading: const AppIcon(AppIcons.clock01),
                        title: Text(loc.grTime),
                        subtitle: Text(
                          '${TimeOfDay.fromDateTime(_start).format(context)} · ${_start.timeZoneName}',
                        ),
                        onTap: _saving ? null : _time,
                      ),
                    ],
                  ],
                ),
              ),
            const SizedBox(height: AppSpacing.md),
            Text(
              _channel
                  ? loc.grChannelPrivacy
                  : _schedule
                  ? loc.grSchedulePrivacy
                  : loc.grPrivacy,
              style: colors.typography.bodySub,
            ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: AppSpacing.sm),
                child: Semantics(
                  liveRegion: true,
                  child: Text(_error!, style: TextStyle(color: colors.danger)),
                ),
              ),
            const SizedBox(height: AppSpacing.sectionGap),
            AppButton.primary(
              label: _channel
                  ? loc.grCreateChannel
                  : _schedule
                  ? loc.grSchedule
                  : loc.grCreate,
              loading: _saving,
              expand: true,
              onPressed: _save,
            ),
          ],
        ),
      ),
    );
  }
}
