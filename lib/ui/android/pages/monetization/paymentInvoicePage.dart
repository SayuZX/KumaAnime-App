import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/monetization/subscriptionModels.dart';
import 'package:kumaanime/core/monetization/subscriptionService.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/ui/android/pages/monetization/billingWidgets.dart';
import 'package:kumaanime/ui/android/pages/monetization/monetizationWidgets.dart';
import 'package:kumaanime/ui/android/pages/monetization/paymentInstructions.dart';

class PaymentInvoicePage extends StatefulWidget {
  const PaymentInvoicePage({super.key, required this.service, required this.transactionId,
      required this.allowPayment});
  final bool allowPayment;
  final SubscriptionService service;
  final String transactionId;

  @override
  State<PaymentInvoicePage> createState() => _PaymentInvoicePageState();
}

class _PaymentInvoicePageState extends State<PaymentInvoicePage> with WidgetsBindingObserver {
  late final StreamSubscription<void> _account;
  StreamSubscription<InvoiceState>? _watch;
  InvoiceState? _invoice;
  Object? _error;
  bool _checking = false;
  bool _signedOut = false;
  Timer? _cooldown;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _account = widget.service.accountChanges.listen((_) => _clear());
    _listen();
  }

  void _clear([Object? error]) {
    _watch?.cancel();
    setState(() {
      _signedOut = true;
      _error = error;
      _invoice = null;
    });
  }

  void _listen() {
    if (_signedOut) return;
    _watch?.cancel();
    final stream = widget.allowPayment ? widget.service.watchInvoice(widget.transactionId)
        : widget.service.invoice(widget.transactionId).asStream();
    _watch = stream.listen((value) {
      if (!mounted || _signedOut) return;
      setState(() {
        _invoice = value;
        _error = null;
        _checking = false;
      });
    }, onError: (Object error) {
      if (!mounted) return;
      if (accountUnavailable(error)) {
        _clear(error);
        return;
      }
      setState(() {
        if (billingReason(error) == 'not-found') _invoice = null;
        _error = error;
        _checking = false;
      });
    });
  }

  void _refresh() {
    if (_checking || _cooldown != null || _signedOut) return;
    setState(() => _checking = true);
    _cooldown = Timer(const Duration(seconds: 8), () => setState(() => _cooldown = null));
    _listen();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (widget.allowPayment && state == AppLifecycleState.resumed &&
        _invoice?.transaction.status.terminal != true) {
      _refresh();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _cooldown?.cancel();
    _watch?.cancel();
    _account.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.appColors;
    final loc = AppLocalizations.of(context);
    final snapshot = _invoice;
    final refresh = _cooldown == null && !_checking ? _refresh : null;
    if (snapshot == null) {
      return BillingFrame(title: loc.subInvoice,
        child: _signedOut ? BillingNotice(
            _error == null ? loc.monErrAccountRequired : loc.paymentError(_error!), error: true)
          : _error == null || _checking ? const MonoLoading(rows: 3, rowHeight: 120)
          : BillingNotice(loc.paymentError(_error!), error: true, retry: refresh));
    }
    final tx = snapshot.transaction;
    final status = tx.status;
    final actionable = widget.allowPayment && isAxiomInvoice(tx);
    final retry = actionable && (status == PaymentStatus.failed ||
        status == PaymentStatus.expired || status == PaymentStatus.cancelled);
    final title = status == PaymentStatus.unknown ? loc.billing('Memeriksa pembayaran', 'Checking payment')
        : MonoStatus.payment(loc, status).$1;
    final (icon, color) = switch (status) {
      PaymentStatus.paid => (AppIcons.checkmarkCircle02, palette.success),
      PaymentStatus.failed => (AppIcons.alertCircle, palette.danger),
      PaymentStatus.expired => (AppIcons.calendarRemove01, palette.textSub),
      PaymentStatus.refunded => (AppIcons.moneyExchange03, palette.textSub),
      PaymentStatus.cancelled => (AppIcons.cancelCircle, palette.textSub),
      _ => (AppIcons.clock01, palette.warning),
    };
    final scheduled = tx.activeFrom?.isAfter(snapshot.serverTime) ?? false;
    final info = switch (status) {
      PaymentStatus.paid when tx.isDonation => loc.subResultPaid,
      PaymentStatus.paid when !tx.entitlementApplied => loc.billing(
        'Pembayaran diterima. Pulihkan keanggotaan jika paket belum muncul.',
        'Payment received. Restore membership if your plan hasn’t appeared.'),
      PaymentStatus.paid when scheduled => loc.billing(
        '${loc.paymentLabel(tx)} dijadwalkan mulai ${MonoFormat.dateTime(tx.activeFrom, loc.localeName)}.',
        '${loc.paymentLabel(tx)} starts on ${MonoFormat.dateTime(tx.activeFrom, loc.localeName)}.'),
      PaymentStatus.paid => loc.billing('Pembayaran untuk ${loc.paymentLabel(tx)} sudah diverifikasi.',
          'Payment for ${loc.paymentLabel(tx)} has been verified.'),
      PaymentStatus.refunded => loc.billing('Pembayaran telah dikembalikan.', 'This payment was refunded.'),
      _ when !actionable => loc.billing('Tagihan ini hanya untuk referensi. Jangan lakukan pembayaran.',
          'This invoice is for reference only. Do not send payment.'),
      PaymentStatus.expired => loc.billing('Jangan gunakan tagihan kedaluwarsa ini. Buat tagihan baru untuk membayar.',
          'Do not pay this expired invoice. Create a new invoice to continue.'),
      PaymentStatus.failed || PaymentStatus.cancelled => loc.billing(
          'Jika saldo terpotong, hubungi dukungan dengan ID tagihan sebelum mencoba lagi.',
          'If you were charged, contact support with the invoice ID before retrying.'),
      _ => loc.billing('Status diperbarui otomatis. Jika sudah membayar, jangan bayar lagi.',
          'Status updates automatically. If you’ve paid, don’t pay again.'),
    };
    final total = MonoFormat.money(tx.amount, tx.currency, loc.localeName);
    return BillingFrame(
      title: loc.subInvoice,
      footer: !actionable || status.terminal ? BillingAction(
        label: retry ? loc.tryPayment : loc.billing('Selesai', 'Done'),
        onTap: () => Navigator.pop(context, retry),
      ) : BillingAction(label: loc.checkPayment, busy: _checking, onTap: refresh),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Semantics(liveRegion: true, child: AppSwap(
          child: AppSurface(
            key: ValueKey(status),
            padding: const EdgeInsets.all(AppSpacing.lg),
            color: Color.alphaBlend(color.withValues(alpha: 0.10), palette.layer),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(children: [
                AppIcon(icon, size: AppIconSize.lg, color: color),
                const SizedBox(width: AppSpacing.sm),
                Expanded(child: Text(title, style: palette.typography.subtitle)),
              ]),
              const SizedBox(height: AppSpacing.sm),
              Text(info, style: palette.typography.bodySub),
            ]),
          ),
        )),
        if (_error != null) BillingNotice(loc.paymentError(_error!), error: true),
        if (actionable && status == PaymentStatus.pending && _error == null) ...[
          const SizedBox(height: AppSpacing.md),
          PaymentInstructions(snapshot: snapshot, onElapsed: _refresh),
        ],
        const SizedBox(height: AppSpacing.md),
        AppSurface(padding: const EdgeInsets.all(16), child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(loc.paymentLabel(tx), style: palette.typography.subtitle),
            const SizedBox(height: 8),
            BillingLine(loc.paymentMethod, loc.methodName(tx)),
            if (tx.amount > 0) ...[
              BillingLine(loc.planFee, MonoFormat.money(tx.fee, tx.currency, loc.localeName)),
              BillingLine('Total', total, emphasis: true),
            ],
            Divider(height: 24, color: palette.strokeStrong),
            if (tx.createdAt != null) BillingLine(loc.billing('Dibuat', 'Created'),
                MonoFormat.dateTime(tx.createdAt, loc.localeName)),
            if (tx.paidAt != null) BillingLine(loc.billing('Waktu pembayaran', 'Payment date'),
                MonoFormat.dateTime(tx.paidAt, loc.localeName)),
            if (tx.expiresAt != null && status != PaymentStatus.paid)
              BillingLine(loc.billing('Batas bayar', 'Pay before'), MonoFormat.dateTime(tx.expiresAt, loc.localeName)),
            if (tx.activeFrom != null) BillingLine(loc.billing('Mulai', 'Period starts'),
                MonoFormat.dateTime(tx.activeFrom, loc.localeName)),
            if (tx.activeUntil != null) BillingLine(loc.billing('Berakhir', 'Period ends'),
                MonoFormat.dateTime(tx.activeUntil, loc.localeName)),
            Divider(height: 24, color: palette.strokeStrong),
            PaymentReference(label: 'ID ${loc.subInvoice}', value: tx.id,
                confirmation: loc.subInvoiceCopied),
          ],
        )),
        if (tx.history.isNotEmpty) ...[
          const SizedBox(height: 20),
          Text(loc.billing('Aktivitas tagihan', 'Invoice activity'), style: palette.typography.subtitle),
          const SizedBox(height: 8),
          AppSurface(
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg, vertical: AppSpacing.sm),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              for (final change in tx.history)
                BillingLine(MonoStatus.payment(loc, PaymentStatus.parse(change.status)).$1,
                    MonoFormat.dateTime(change.at, loc.localeName)),
            ]),
          ),
        ],
      ]),
    );
  }
}
