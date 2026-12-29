import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/core/monetization/referralModels.dart';
import 'package:kumaanime/core/monetization/referralService.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/monetization/billingWidgets.dart';
import 'package:kumaanime/ui/android/pages/monetization/monetizationWidgets.dart';

class AndroidRedemptionHistoryPage extends StatefulWidget {
  const AndroidRedemptionHistoryPage({super.key});

  @override
  State<AndroidRedemptionHistoryPage> createState() => _AndroidRedemptionHistoryPageState();
}

class _AndroidRedemptionHistoryPageState extends State<AndroidRedemptionHistoryPage> {
  late final Stream<List<RedemptionRecord>> _items =
      ReferralService.instance.watchMyRedemptions(limit: 100);

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    return BillingFrame(
      title: loc.orbsRedemptions,
      scrollableChild: true,
      child: CustomScrollView(slivers: [
        SliverPadding(
          padding: const EdgeInsets.symmetric(vertical: AppSpacing.md),
          sliver: MonoActivityList<RedemptionRecord>(
            stream: _items,
            emptyIcon: AppIcons.moneyExchange03,
            emptyLabel: loc.orbsRedemptionsEmpty,
            row: (entry) => RedemptionRow(record: entry),
          ),
        ),
      ]),
    );
  }
}

class RedemptionRow extends StatelessWidget {
  final RedemptionRecord record;

  const RedemptionRow({super.key, required this.record});

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final locale = loc.localeName;
    final (label, tone) = MonoStatus.redemption(loc, record.status);
    return MonoRow(
      title: '${MonoFormat.money(record.amount, record.currency, locale)} · ${record.methodLabel}',
      subtitle: [
        loc.orbsAmount(MonoFormat.orbs(record.orbs, locale)),
        MonoFormat.dateTime(record.createdAt, locale),
      ].join(' · '),
      trailing: MonoPill(label: label, tone: tone),
      onTap: () => showRedemptionDetail(context, record),
    );
  }
}

Future<void> showRedemptionDetail(BuildContext context, RedemptionRecord record) {
  final loc = AppLocalizations.of(context);
  final locale = loc.localeName;
  final (label, tone) = MonoStatus.redemption(loc, record.status);
  return AppBottomSheet.show(
    context,
    title: loc.orbsRedemptionDetail,
    titleTrailing: MonoPill(label: label, tone: tone),
    child: _RedemptionDetail(record: record, locale: locale),
  );
}

class _RedemptionDetail extends StatefulWidget {
  final RedemptionRecord record;
  final String locale;

  const _RedemptionDetail({required this.record, required this.locale});

  @override
  State<_RedemptionDetail> createState() => _RedemptionDetailState();
}

class _RedemptionDetailState extends State<_RedemptionDetail> {
  bool _busy = false;

  Future<void> _cancel(AppLocalizations loc) async {
    final ok = await AppDialog.confirm(
      context,
      title: loc.redeemCancel,
      body: loc.redeemCancelConfirm,
      confirmLabel: loc.redeemCancel,
      danger: true,
    );
    if (!ok) return;
    setState(() => _busy = true);
    try {
      await ReferralService.instance.cancelRedemption(widget.record.id);
      if (!mounted) return;
      Navigator.of(context).pop();
      AppNotification.success(loc.redeemCancelled);
    } catch (err) {
      if (mounted) AppNotification.error(MonoStatus.error(loc, err));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final r = widget.record;
    final locale = widget.locale;
    final rows = <(String, String)>[
      (loc.redeemAmountOrbs, MonoFormat.orbs(r.orbs, locale)),
      (loc.redeemEstimate, MonoFormat.money(r.amount, r.currency, locale)),
      (loc.redeemMethod, r.methodLabel),
      (loc.redeemAccountNumber, r.accountNumberMasked),
      (loc.redeemRequestedAt, MonoFormat.dateTime(r.createdAt, locale)),
      if (r.payoutReference.isNotEmpty) (loc.redeemReference, r.payoutReference),
      if (r.reviewNote.isNotEmpty) (loc.redeemNote, r.reviewNote),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        MonoGroup(
          children: rows
              .map((row) => MonoRow(
                    title: row.$1,
                    trailing: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 200),
                      child: Text(row.$2,
                          textAlign: TextAlign.end, style: context.appColors.typography.bodyStrong),
                    ),
                  ))
              .toList(),
        ),
        if (r.history.isNotEmpty) ...[
          FluentOverline(loc.monHistory, padding: const EdgeInsets.fromLTRB(4, 18, 4, 8)),
          MonoGroup(
            children: r.history.reversed.map((h) {
              final (hl, ht) = MonoStatus.redemption(loc, RedemptionStatus.parse(h.status));
              return MonoRow(
                title: MonoFormat.dateTime(h.at, locale),
                subtitle: h.note,
                trailing: MonoPill(label: hl, tone: ht),
              );
            }).toList(),
          ),
        ],
        if (r.status == RedemptionStatus.pendingReview) ...[
          const SizedBox(height: AppSpacing.lg),
          AppButton.subtleDanger(
            label: loc.redeemCancel,
            loading: _busy,
            expand: true,
            onPressed: _busy ? null : () => _cancel(loc),
          ),
        ],
      ],
    );
  }
}
