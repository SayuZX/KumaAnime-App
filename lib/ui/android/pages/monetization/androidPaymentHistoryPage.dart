import 'dart:async';

import 'package:kumaanime/core/monetization/paymentRepository.dart';
import 'package:kumaanime/core/monetization/subscriptionModels.dart';
import 'package:kumaanime/core/monetization/subscriptionService.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/monetization/androidSubscriptionPage.dart';
import 'package:kumaanime/ui/android/pages/monetization/billingWidgets.dart';
import 'package:kumaanime/ui/android/pages/monetization/monetizationWidgets.dart';
import 'package:kumaanime/ui/android/pages/monetization/paymentInvoicePage.dart';
import 'package:material_ui/material_ui.dart';

class AndroidPaymentHistoryPage extends StatefulWidget {
  const AndroidPaymentHistoryPage({
    super.key,
    this.service,
    this.returnToPlans = false,
    this.allowPayment,
  });
  final bool? allowPayment;
  final SubscriptionService? service;
  final bool returnToPlans;

  @override
  State<AndroidPaymentHistoryPage> createState() =>
      _AndroidPaymentHistoryPageState();
}

class _AndroidPaymentHistoryPageState extends State<AndroidPaymentHistoryPage> {
  late final _service = widget.service ?? SubscriptionService.instance;
  late final StreamSubscription<void> _account;
  final _rows = <PaymentTransaction>[];
  bool _signedOut = false;
  bool _loading = false;
  bool _hasMore = false;
  bool _refreshFailed = false;
  bool _opening = false;
  Object? _error;

  @override
  void initState() {
    super.initState();
    _account = _service.accountChanges.listen((_) => _clear(), onError: _clear);
    _load();
  }

  void _clear([Object? error]) {
    setState(() {
      _signedOut = true;
      _error = error;
      _rows.clear();
    });
  }

  @override
  void dispose() {
    _account.cancel();
    super.dispose();
  }

  Future<void> _load({bool more = false}) async {
    if (_loading || _signedOut) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final page = await _service.history(after: more ? _rows.last.id : null);
      if (!mounted || _signedOut) return;
      if (!more) _rows.clear();
      _rows.addAll(page.transactions);
      _hasMore = page.hasMore && page.transactions.isNotEmpty;
    } on Exception catch (error) {
      if (!mounted) return;
      if (accountUnavailable(error)) {
        _clear(error);
      } else {
        _error = error;
        _refreshFailed = !more;
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _open(PaymentTransaction tx) async {
    if (_opening || _signedOut) return;
    _opening = true;
    final nav = Navigator.of(context);
    var actionable = false;
    if (tx.isQris &&
        (tx.status != PaymentStatus.paid || tx.needsAccessSync) &&
        tx.status != PaymentStatus.refunded) {
      try {
        actionable =
            widget.allowPayment ??
            (await _service.fetchState()).catalog.canCheckout;
      } on Exception catch (error) {
        if (!mounted || _signedOut) return;
        _opening = false;
        if (accountUnavailable(error)) {
          _clear(error);
        } else {
          AppNotification.error(
            AppLocalizations.of(context).paymentError(error),
          );
        }
        return;
      }
      if (!mounted || _signedOut) return;
    }
    final retry = await nav.push(
      MaterialPageRoute<bool>(
        builder: (_) => PaymentInvoicePage(
          service: _service,
          transactionId: tx.id,
          allowPayment: actionable,
        ),
      ),
    );
    if (!mounted || _signedOut) return;
    if (retry == true) {
      if (widget.returnToPlans) {
        nav.pop();
        return;
      }
      await nav.push(
        MaterialPageRoute<void>(
          builder: (_) => AndroidSubscriptionPage(service: _service),
        ),
      );
    }
    _opening = false;
    if (mounted && !_signedOut && actionable) await _load();
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.appColors;
    final loc = AppLocalizations.of(context);
    return BillingFrame(
      title: loc.subHistory,
      scrollableChild: true,
      actions: [
        if (!_signedOut)
          AppIconButton(
            tooltip: loc.billing('Muat ulang', 'Refresh'),
            onPressed: _loading ? null : _load,
            icon: AppIcons.refresh,
          ),
      ],
      child: ListView.builder(
        padding: const EdgeInsets.only(top: 8, bottom: 32),
        itemCount: _rows.length + 1,
        itemBuilder: (context, index) {
          if (_signedOut)
            return BillingNotice(
              _error == null
                  ? loc.monErrAccountRequired
                  : loc.paymentError(_error!),
              error: true,
            );
          if (index < _rows.length) {
            final tx = _rows[index];
            final row = _HistoryRow(
              key: ValueKey(tx.id),
              tx: tx,
              open: () => _open(tx),
            );
            return index < 4 ? AppEntrance(index: index, child: row) : row;
          }
          if (_loading)
            return MonoLoading(rows: _rows.isEmpty ? 5 : 1, rowHeight: 84);
          if (_error != null)
            return BillingNotice(
              loc.paymentError(_error!),
              error: true,
              retry: () => _load(more: !_refreshFailed),
            );
          if (_rows.isEmpty)
            return AppSurface(
              padding: const EdgeInsets.all(AppSpacing.xxl),
              child: Column(
                children: [
                  AppIcon(
                    AppIcons.invoice01,
                    size: AppIconSize.xl,
                    color: palette.textSub,
                  ),
                  const SizedBox(height: 16),
                  Text(
                    loc.subHistoryEmpty,
                    style: palette.typography.subtitle,
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    loc.billing(
                      'Tagihan dan bukti pembayaran Nova akan muncul di sini.',
                      'Your Nova invoices and receipts will appear here.',
                    ),
                    textAlign: TextAlign.center,
                    style: palette.typography.bodySub,
                  ),
                ],
              ),
            );
          return !_hasMore
              ? const SizedBox.shrink()
              : Padding(
                  padding: const EdgeInsets.only(top: 16),
                  child: BillingAction(
                    secondary: true,
                    label: loc.billing(
                      'Muat transaksi lainnya',
                      'Load older transactions',
                    ),
                    onTap: () => _load(more: true),
                  ),
                );
        },
      ),
    );
  }
}

class _HistoryRow extends StatelessWidget {
  const _HistoryRow({super.key, required this.tx, required this.open});
  final PaymentTransaction tx;
  final VoidCallback open;

  @override
  Widget build(BuildContext context) {
    final palette = context.appColors;
    final loc = AppLocalizations.of(context);
    final (label, tone) = MonoStatus.payment(loc, tx.status);
    return AppAnimatedCard(
      onTap: open,
      margin: const EdgeInsets.only(bottom: AppSpacing.md),
      padding: const EdgeInsets.all(AppSpacing.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  loc.paymentLabel(tx),
                  style: palette.typography.subtitle,
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              AppIcon(
                AppIcons.arrowRight01,
                color: palette.textSub,
                size: AppIconSize.md,
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            [
              MonoFormat.dateTime(tx.createdAt, loc.localeName),
              loc.methodName(tx),
            ].join(' · '),
            style: palette.typography.caption,
          ),
          const SizedBox(height: AppSpacing.md),
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.sm,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              AppSwap(
                child: MonoPill(
                  key: ValueKey(tx.status),
                  label: label,
                  tone: tone,
                ),
              ),
              if (tx.amount > 0)
                Text(
                  MonoFormat.money(tx.amount, tx.currency, loc.localeName),
                  style: palette.typography.bodyStrong,
                ),
            ],
          ),
        ],
      ),
    );
  }
}
