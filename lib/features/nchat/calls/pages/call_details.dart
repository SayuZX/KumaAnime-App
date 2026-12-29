import 'dart:async';

import 'package:kumaanime/core/design_system/design_system.dart';
import 'package:kumaanime/core/messages/callModels.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/states/androidStateView.dart';
import 'package:material_ui/material_ui.dart';

import '../history/call_history.dart';
import '../history/call_record.dart';
import 'call_actions.dart';
import 'call_display.dart';

class CallDetails extends StatefulWidget {
  const CallDetails({
    super.key,
    required this.history,
    required this.recordKey,
  });
  final CallHistory history;
  final String recordKey;

  @override
  State<CallDetails> createState() => _CallDetailsState();
}

class _CallDetailsState extends State<CallDetails> {
  late final _actions = CallActions(widget.history.owner);
  late final _changes = Listenable.merge([widget.history, _actions]);

  @override
  void dispose() {
    _actions.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final history = widget.history;
    final loc = AppLocalizations.of(context);
    final display = CallDisplay(
      loc,
      use24Hours: MediaQuery.alwaysUse24HourFormatOf(context),
    );
    return Scaffold(
      backgroundColor: context.appColors.background,
      appBar: FluentAppBar(title: loc.chHistoryDetails),
      body: CallsBody(
        child: ListenableBuilder(
          listenable: _changes,
          builder: (context, _) {
            final row = history.records
                .where((r) => r.key == widget.recordKey)
                .firstOrNull;
            if (!history.valid || row == null) {
              return AndroidStateView.empty(title: loc.ncNoResults);
            }
            final card = history.card(row);
            final name = history.name(
              row,
              row.group ? loc.chHistoryGroup : loc.chHistoryUnknown,
            );
            final allowed = callablePeer(history.owner, row.peer);
            final busy = _actions.value != null;
            final canMessage = row.group
                ? row.conversationId.isNotEmpty
                : allowed;
            return ListView(
              padding: const EdgeInsets.all(AppSpacing.lg),
              children: [
                Center(
                  child: CallAvatar(
                    name: name,
                    card: card,
                    history: history,
                    group: row.group,
                    size: 76,
                  ),
                ),
                const SizedBox(height: AppSpacing.md),
                Text(
                  name,
                  textAlign: TextAlign.center,
                  style: context.appColors.typography.title,
                ),
                if ((card['username'] ?? '').isNotEmpty)
                  Text(
                    '@${card['username']}',
                    textAlign: TextAlign.center,
                    style: context.appColors.typography.bodySub,
                  ),
                const SizedBox(height: AppSpacing.lg),
                Wrap(
                  alignment: WrapAlignment.center,
                  spacing: AppSpacing.sm,
                  runSpacing: AppSpacing.sm,
                  children: [
                    if (row.group && row.roomId.isNotEmpty)
                      AppButton.primary(
                        icon: AppIcons.userGroup,
                        label: loc.chHistoryOpenRoom,
                        onPressed: busy
                            ? null
                            : () => _actions.room(context, row),
                      ),
                    if (allowed && !row.live)
                      for (final type in [
                        row.type,
                        row.video ? CallType.voice : CallType.video,
                      ])
                        AppButton(
                          variant: type == row.type
                              ? AppButtonVariant.primary
                              : AppButtonVariant.secondary,
                          icon: type == CallType.video
                              ? AppIcons.video01
                              : AppIcons.call,
                          label: type == CallType.video
                              ? loc.ncCallVideo
                              : loc.ncCallVoice,
                          onPressed: busy
                              ? null
                              : () => _actions.start(
                                  context,
                                  card,
                                  type,
                                  conversationId: row.conversationId,
                                ),
                        ),
                    if (canMessage)
                      AppButton.subtle(
                        icon: AppIcons.bubbleChat,
                        label: loc.ncMessage,
                        loading: _actions.value == row.key,
                        onPressed: busy
                            ? null
                            : () => _actions.message(context, row, card),
                      ),
                    if (allowed)
                      AppButton.subtle(
                        icon: AppIcons.userCircle,
                        label: loc.msgViewProfile,
                        onPressed: busy
                            ? null
                            : () => _actions.profile(context, card),
                      ),
                  ],
                ),
                if (_actions.value == row.peer)
                  const Center(child: AppLoading(size: AppIconSize.md)),
                const SizedBox(height: AppSpacing.lg),
                NovaCard(
                  padding: AppSpacing.cardInsetsRoomy,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${display.direction(row)} · ${row.video ? loc.ncCallVideo : loc.ncCallVoice}',
                        style: context.appColors.typography.bodyStrong,
                      ),
                      const SizedBox(height: AppSpacing.xs),
                      Text(
                        display.status(row),
                        style: context.appColors.typography.body.copyWith(
                          color: row.missed
                              ? context.appColors.danger
                              : context.appColors.text,
                        ),
                      ),
                      if (row.created case final date?)
                        _entry(
                          context,
                          loc.chHistoryStarted,
                          display.timestamp(date),
                        ),
                      if (row.answered case final date?)
                        _entry(
                          context,
                          row.group
                              ? loc.chHistoryJoined
                              : loc.chHistoryAnswered,
                          display.timestamp(date),
                        ),
                      if (row.ended case final date?)
                        _entry(
                          context,
                          loc.chHistoryEnded,
                          display.timestamp(date),
                        ),
                      if (row.duration() case final elapsed?)
                        _entry(
                          context,
                          loc.chHistoryDuration,
                          display.duration(elapsed),
                        )
                      else if (row.status == CallStatus.ongoing &&
                          row.answered != null)
                        _Elapsed(
                          key: ValueKey(row.key),
                          row: row,
                          display: display,
                        ),
                    ],
                  ),
                ),
                if (row.missed)
                  if (history.unread(row))
                    AppButton.subtle(
                      icon: AppIcons.tick02,
                      label: loc.ncMarkRead,
                      loading: history.saving,
                      onPressed: () async {
                        final ok = await history.markRead(row);
                        if (!ok && history.valid)
                          AppNotification.error(loc.ncActionFailed);
                      },
                    )
                  else
                    Padding(
                      padding: const EdgeInsets.all(AppSpacing.md),
                      child: Text(
                        loc.ncRead,
                        textAlign: TextAlign.center,
                        style: context.appColors.typography.caption,
                      ),
                    ),
              ],
            );
          },
        ),
      ),
    );
  }
}

Widget _entry(BuildContext context, String label, String value) => Padding(
  padding: const EdgeInsets.only(top: AppSpacing.md),
  child: SizedBox(
    width: double.infinity,
    child: Wrap(
      alignment: WrapAlignment.spaceBetween,
      spacing: AppSpacing.sm,
      children: [
        Text(label, style: context.appColors.typography.bodySub),
        Text(value, style: context.appColors.typography.body),
      ],
    ),
  ),
);

class _Elapsed extends StatefulWidget {
  const _Elapsed({super.key, required this.row, required this.display});
  final CallRecord row;
  final CallDisplay display;

  @override
  State<_Elapsed> createState() => _ElapsedState();
}

class _ElapsedState extends State<_Elapsed> {
  Timer? _ticker;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _ticker?.cancel();
    if (TickerMode.valuesOf(context).enabled) {
      _ticker = Timer.periodic(
        const Duration(seconds: 1),
        (_) => setState(() {}),
      );
    }
  }

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final elapsed = widget.row.duration(now: DateTime.now()) ?? Duration.zero;
    return _entry(
      context,
      widget.display.loc.chHistoryDuration,
      widget.display.duration(elapsed),
    );
  }
}
