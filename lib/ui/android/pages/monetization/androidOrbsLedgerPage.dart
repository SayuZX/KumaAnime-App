import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/core/monetization/referralModels.dart';
import 'package:kumaanime/core/monetization/referralService.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/monetization/billingWidgets.dart';
import 'package:kumaanime/ui/android/pages/monetization/monetizationWidgets.dart';

class AndroidOrbsLedgerPage extends StatefulWidget {
  const AndroidOrbsLedgerPage({super.key});

  @override
  State<AndroidOrbsLedgerPage> createState() => _AndroidOrbsLedgerPageState();
}

class _AndroidOrbsLedgerPageState extends State<AndroidOrbsLedgerPage> {
  late final Stream<List<LedgerEntry>> _ledger =
      ReferralService.instance.watchLedger(limit: 200);

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    return BillingFrame(
      title: loc.orbsLedger,
      scrollableChild: true,
      child: CustomScrollView(slivers: [
        SliverPadding(
          padding: const EdgeInsets.symmetric(vertical: AppSpacing.md),
          sliver: MonoActivityList<LedgerEntry>(
            stream: _ledger,
            emptyIcon: AppIcons.invoice01,
            emptyLabel: loc.orbsLedgerEmpty,
            row: (entry) => LedgerEntryRow(entry: entry),
          ),
        ),
      ]),
    );
  }
}

class LedgerEntryRow extends StatelessWidget {
  final LedgerEntry entry;

  const LedgerEntryRow({super.key, required this.entry});

  @override
  Widget build(BuildContext context) {
    final palette = context.appColors;
    final loc = AppLocalizations.of(context);
    final locale = loc.localeName;
    final amount = entry.amount;
    final display = amount != 0 ? amount : -entry.lockedDelta;
    final positive = amount > 0;
    final tone = amount == 0
        ? palette.textSub
        : positive
            ? palette.success
            : palette.text;
    final sign = amount > 0 ? '+' : (amount < 0 ? '−' : '');
    return MonoRow(
      title: MonoStatus.ledgerKind(loc, entry.kind),
      subtitle: [
        MonoFormat.dateTime(entry.createdAt, locale),
        if (amount != 0) loc.orbsBalanceAfter(MonoFormat.orbs(entry.balanceAfter, locale)),
      ].join(' · '),
      trailing: Text(
        '$sign${MonoFormat.orbs(display.abs(), locale)}',
        style: palette.typography.bodyStrong.copyWith(color: tone),
      ),
    );
  }
}
