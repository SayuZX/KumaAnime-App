import 'dart:async';

import 'package:intl/intl.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

Map<String, String> rankingPeriods(AppLocalizations loc) => {
  'daily': loc.novaPeriodDaily,
  'weekly': loc.novaPeriodWeekly,
  'monthly': loc.novaPeriodMonthly,
  'seasonal': loc.novaPeriodSeasonal,
  'all': loc.novaPeriodAll,
};

class ServerClock {
  ServerClock(this.now) : _elapsed = Stopwatch()..start();
  final int now;
  final Stopwatch _elapsed;

  Duration until(int time) =>
      Duration(milliseconds: time - now) - _elapsed.elapsed;
}

class PeriodCountdown extends StatefulWidget {
  const PeriodCountdown({super.key, required this.clock, required this.end});
  final ServerClock clock;
  final int end;

  @override
  State<PeriodCountdown> createState() => _PeriodCountdownState();
}

class _PeriodCountdownState extends State<PeriodCountdown> {
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _schedule();
  }

  @override
  void didUpdateWidget(PeriodCountdown oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.clock != widget.clock || oldWidget.end != widget.end)
      _schedule();
  }

  void _schedule() {
    _timer?.cancel();
    final left = widget.clock.until(widget.end);
    if (left.inMinutes < 1) return;
    final untilChange =
        left.inMilliseconds % const Duration(minutes: 1).inMilliseconds;
    _timer = Timer(Duration(milliseconds: untilChange + 1), () {
      setState(() {});
      _schedule();
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final left = widget.clock.until(widget.end);
    final digits = NumberFormat.decimalPattern(loc.localeName);
    final duration = loc.novaPeriodTime(
      digits.format(left.inDays),
      digits.format(left.inHours % 24),
      digits.format(left.inMinutes % 60),
    );
    return Text(
      left.inMinutes <= 0 ? loc.novaPeriodSoon : loc.novaPeriodReset(duration),
      style: context.appColors.typography.caption,
    );
  }
}
