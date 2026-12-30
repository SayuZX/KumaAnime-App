import 'package:intl/intl.dart' show DateFormat, NumberFormat;
import 'package:kumaanime/core/messages/callModels.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

import '../history/call_history.dart';
import '../history/call_record.dart';

final class CallDisplay {
  CallDisplay(this.loc, {required bool use24Hours})
    : _time = use24Hours
          ? DateFormat.Hm(loc.localeName)
          : DateFormat.jm(loc.localeName),
      _day = DateFormat.yMMMd(loc.localeName),
      _digit = NumberFormat('0', loc.localeName),
      _pair = NumberFormat('00', loc.localeName);

  final AppLocalizations loc;
  final DateFormat _time;
  final DateFormat _day;
  final NumberFormat _digit;
  final NumberFormat _pair;

  String filter(HistoryFilter kind) => switch (kind) {
    HistoryFilter.all => loc.msgFilterAll,
    HistoryFilter.missed => loc.chHistoryMissed,
    HistoryFilter.incoming => loc.chHistoryIncoming,
    HistoryFilter.outgoing => loc.chHistoryOutgoing,
    HistoryFilter.voice => loc.ncCallVoice,
    HistoryFilter.video => loc.ncCallVideo,
    HistoryFilter.group => loc.ncKindGroup,
  };

  String direction(CallRecord row) => switch (row.lane) {
    CallLane.incoming => loc.chHistoryIncoming,
    CallLane.outgoing => loc.chHistoryOutgoing,
    CallLane.room => loc.chHistoryGroup,
  };

  String status(CallRecord row) => switch (row.status) {
    CallStatus.ringing => row.incoming ? loc.ncCallIncoming : loc.ncCallCalling,
    CallStatus.ongoing => loc.chHistoryActive,
    CallStatus.ended => loc.ncCallEnded,
    CallStatus.declined => loc.ncCallDeclined,
    CallStatus.cancelled =>
      row.incoming ? loc.ncCallMissed : loc.ncCallCancelled,
    CallStatus.missed => row.incoming ? loc.ncCallMissed : loc.ncCallNoAnswer,
    CallStatus.busy => loc.ncCallBusy,
  };

  String duration(Duration elapsed) {
    final hours = elapsed.inHours;
    final minutes = elapsed.inMinutes.remainder(60);
    final seconds = _pair.format(elapsed.inSeconds.remainder(60));
    return hours == 0
        ? '${_digit.format(minutes)}:$seconds'
        : '${_digit.format(hours)}:${_pair.format(minutes)}:$seconds';
  }

  String timestamp(DateTime date) =>
      '${_day.format(date.toLocal())} · ${time(date)}';
  String time(DateTime date) => _time.format(date.toLocal());

  String section(DateTime? date, DateTime today) {
    if (date == null) return loc.chHistoryUndated;
    final local = date.toLocal();
    if (DateUtils.isSameDay(today, local)) return loc.chHistoryToday;
    if (DateUtils.isSameDay(
      DateTime(today.year, today.month, today.day - 1),
      local,
    )) {
      return loc.labelAiringTimeYesterday;
    }
    return _day.format(local);
  }
}

class CallAvatar extends StatelessWidget {
  const CallAvatar({
    super.key,
    required this.name,
    required this.card,
    required this.history,
    this.group = false,
    this.size = 44,
  });

  final String name;
  final Map<String, String> card;
  final CallHistory history;
  final bool group;
  final double size;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    if (group) {
      return CircleAvatar(
        backgroundColor: colors.accentSoft,
        radius: size / 2,
        child: AppIcon(
          AppIcons.userGroup,
          color: colors.accent,
          size: size * .48,
        ),
      );
    }
    final decorate = history.decorations;
    return FluentAvatar(
      avatar: card['avatar'] ?? '',
      name: name,
      userId: decorate ? card['uid'] : null,
      inChat: true,
      onProfile: !decorate || card['uid'] == null,
      decorationId: decorate ? card['decoration'] ?? '' : '',
      frameId: decorate ? card['frame'] ?? '' : '',
      size: size,
    );
  }
}

class CallsBody extends StatelessWidget {
  const CallsBody({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => SafeArea(
    top: false,
    child: Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 680),
        child: child,
      ),
    ),
  );
}

class CallSection extends StatelessWidget {
  const CallSection(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) => Semantics(
    header: true,
    child: Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(
        AppSpacing.lg,
        AppSpacing.lg,
        AppSpacing.lg,
        AppSpacing.xs,
      ),
      child: Text(text, style: context.appColors.typography.bodyStrong),
    ),
  );
}
