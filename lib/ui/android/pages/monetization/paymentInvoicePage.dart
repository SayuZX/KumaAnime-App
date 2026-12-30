import 'dart:async';

import 'package:file_picker/file_picker.dart';
import 'package:kumaanime/core/monetization/paymentController.dart';
import 'package:kumaanime/core/monetization/paymentRepository.dart';
import 'package:kumaanime/core/monetization/subscriptionModels.dart';
import 'package:kumaanime/core/monetization/subscriptionService.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/monetization/billingWidgets.dart';
import 'package:kumaanime/ui/android/pages/monetization/monetizationWidgets.dart';
import 'package:kumaanime/ui/android/pages/monetization/paymentInstructions.dart';
import 'package:material_ui/material_ui.dart';

class PaymentInvoicePage extends StatefulWidget {
  const PaymentInvoicePage({
    super.key,
    required this.service,
    required this.transactionId,
    required this.allowPayment,
  });
  final bool allowPayment;
  final SubscriptionService service;
  final String transactionId;

  @override
  State<PaymentInvoicePage> createState() => _PaymentInvoicePageState();
}

class _PaymentInvoicePageState extends State<PaymentInvoicePage>
    with WidgetsBindingObserver {
  late final PaymentController _controller;
  (String, PaymentStatus)? _last;
  String? _lastError;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _controller = PaymentController(
      PaymentRepository(widget.service),
      widget.transactionId,
      allowPayment: widget.allowPayment,
    )..addListener(_changed);
  }

  void _changed() {
    final tx = _controller.snapshot?.transaction;
    final error = _controller.error;
    final loc = AppLocalizations.of(context);
    final reason = error == null ? null : billingReason(error);
    if (error != null && reason != _lastError && !_controller.signedOut) {
      AppNotification.error(loc.paymentError(error));
    }
    _lastError = reason;
    if (tx != null && _controller.actionable && _last != (tx.id, tx.status)) {
      _last = (tx.id, tx.status);
      switch (tx.status) {
        case PaymentStatus.paid:
          AppNotification.success(loc.subQrisVerified);
        case PaymentStatus.failed:
          AppNotification.error(
            tx.issue == null ? loc.subResultFailed : loc.paymentIssue(tx.issue),
          );
        case PaymentStatus.expired:
          AppNotification.warning(loc.subResultExpired);
        case PaymentStatus.cancelled:
          AppNotification.info(loc.subQrisCancelled);
        default:
          break;
      }
    }
    setState(() {});
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _controller.resume();
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.inactive) {
      _controller.pause();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _controller.dispose();
    super.dispose();
  }

  Future<void> _save(String qr) async {
    if (_saving || !_controller.canSave(qr)) return;
    final loc = AppLocalizations.of(context);
    final id = _controller.snapshot!.transaction.id;
    setState(() => _saving = true);
    try {
      final bytes = await qrisPng(qr);
      if (!mounted || !_controller.canSave(qr)) return;
      final uri = await FilePicker.saveFile(
        fileName: 'Nova-QRIS-$id.png',
        bytes: bytes,
        mimeType: 'image/png',
        dialogTitle: loc.subQrisDownload,
      );
      if (mounted && uri != null && _controller.active)
        AppNotification.success(loc.subQrisSaved);
    } on Exception {
      if (mounted && _controller.active)
        AppNotification.error(loc.subQrisSaveFailed);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _cancel() async {
    final loc = AppLocalizations.of(context);
    final confirmed = await AppDialog.confirm(
      context,
      title: loc.subQrisCancelTitle,
      body: loc.subQrisCancelWarning,
      danger: true,
      confirmLabel: loc.subQrisCancel,
      cancelLabel: loc.subQrisKeep,
    );
    if (mounted && confirmed) await _controller.cancel();
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.appColors;
    final loc = AppLocalizations.of(context);
    final controller = _controller;
    final snapshot = controller.snapshot;
    final error = controller.error;
    final refresh = controller.canCheck ? controller.check : null;
    if (snapshot == null) {
      return BillingFrame(
        title: loc.subInvoice,
        child: controller.signedOut
            ? BillingNotice(
                error == null
                    ? loc.monErrAccountRequired
                    : loc.paymentError(error),
                error: true,
              )
            : error == null || controller.busy
            ? const MonoLoading(rows: 3, rowHeight: 120)
            : BillingNotice(
                loc.paymentError(error),
                error: true,
                retry: refresh,
              ),
      );
    }
    final tx = snapshot.transaction;
    final status = tx.status;
    final actionable = controller.actionable;
    final retry =
        actionable &&
        tx.issue != 'payment_unverified' &&
        (status == PaymentStatus.failed ||
            status == PaymentStatus.expired ||
            status == PaymentStatus.cancelled);
    final regenerate =
        retry &&
        status == PaymentStatus.expired &&
        (error == null || !needsPlanReview(error));
    final pending = actionable && status == PaymentStatus.pending;
    final showInstructions = controller.canShowCode;
    final paid = status == PaymentStatus.paid;
    final checking = controller.action == InvoiceAction.check;
    final footer = regenerate
        ? BillingAction(
            label: loc.subQrisGenerate,
            busy: controller.busy,
            onTap: controller.regenerate,
          )
        : actionable && tx.needsAccessSync
        ? BillingAction(
            label: loc.subQrisRestore,
            busy: controller.busy,
            onTap: controller.restore,
          )
        : !actionable || status.terminal
        ? BillingAction(
            label: retry ? loc.tryPayment : loc.billing('Selesai', 'Done'),
            onTap: () => Navigator.pop(context, retry),
          )
        : BillingAction(
            label: checking ? loc.subQrisChecking : loc.subQrisCheck,
            busy: checking,
            onTap: refresh,
          );
    return BillingFrame(
      title: paid ? loc.subQrisReceipt : loc.subInvoice,
      footer: footer,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _Status(snapshot: snapshot, actionable: actionable),
          if (error != null)
            BillingNotice(loc.paymentError(error), error: true),
          if (showInstructions) ...[
            const SizedBox(height: AppSpacing.md),
            PaymentInstructions(
              snapshot: snapshot,
              onElapsed: () => controller.check(elapsed: true),
              saving: _saving,
              onSave: _save,
            ),
          ],
          if (pending &&
              (controller.canCancel ||
                  controller.action == InvoiceAction.cancel ||
                  checking)) ...[
            const SizedBox(height: AppSpacing.xs),
            AppButton.subtleDanger(
              key: const ValueKey('qris-cancel'),
              label: loc.subQrisCancel,
              icon: AppIcons.cancelCircle,
              expand: true,
              loading: controller.action == InvoiceAction.cancel,
              onPressed: controller.canCancel && !_saving ? _cancel : null,
            ),
          ],
          const SizedBox(height: AppSpacing.md),
          _Receipt(tx),
          if (regenerate)
            Padding(
              padding: const EdgeInsets.only(top: AppSpacing.sm),
              child: AppButton.text(
                label: loc.tryPayment,
                expand: true,
                onPressed: controller.busy
                    ? null
                    : () => Navigator.pop(context, true),
              ),
            ),
          if (tx.history.isNotEmpty) ...[
            const SizedBox(height: AppSpacing.lg),
            Text(
              loc.billing('Aktivitas tagihan', 'Invoice activity'),
              style: palette.typography.subtitle,
            ),
            const SizedBox(height: AppSpacing.sm),
            for (final change in tx.history)
              BillingLine(
                MonoStatus.payment(loc, PaymentStatus.parse(change.status)).$1,
                MonoFormat.dateTime(change.at, loc.localeName),
              ),
          ],
        ],
      ),
    );
  }
}

class _Status extends StatelessWidget {
  const _Status({required this.snapshot, required this.actionable});
  final InvoiceState snapshot;
  final bool actionable;

  @override
  Widget build(BuildContext context) {
    final palette = context.appColors;
    final loc = AppLocalizations.of(context);
    final tx = snapshot.transaction;
    final status = tx.status;
    final preparing =
        actionable &&
        status == PaymentStatus.pending &&
        tx.qrString == null &&
        tx.issue == null &&
        (tx.expiresAt?.isAfter(snapshot.serverTime) ?? true);
    final title = status == PaymentStatus.unknown
        ? loc.subQrisChecking
        : preparing
        ? loc.subQrisProcessing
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
      PaymentStatus.paid when tx.needsAccessSync => loc.subQrisReceived,
      PaymentStatus.paid when scheduled => loc.billing(
        '${loc.paymentLabel(tx)} dijadwalkan mulai ${MonoFormat.dateTime(tx.activeFrom, loc.localeName)}.',
        '${loc.paymentLabel(tx)} starts on ${MonoFormat.dateTime(tx.activeFrom, loc.localeName)}.',
      ),
      PaymentStatus.paid => '',
      PaymentStatus.refunded => loc.billing(
        'Pembayaran telah dikembalikan.',
        'This payment was refunded.',
      ),
      _ when !actionable => loc.billing(
        'Tagihan ini hanya untuk referensi. Jangan lakukan pembayaran.',
        'This invoice is for reference only. Do not send payment.',
      ),
      PaymentStatus.cancelled => loc.subQrisCancelled,
      PaymentStatus.failed when tx.issue != null => loc.paymentIssue(tx.issue),
      PaymentStatus.expired => loc.paymentLabel(tx),
      PaymentStatus.failed => loc.billing(
        'Jika saldo terpotong, hubungi dukungan dengan ID tagihan sebelum mencoba lagi.',
        'If you were charged, contact support with the invoice ID before retrying.',
      ),
      PaymentStatus.pending => loc.paymentLabel(tx),
      _ => loc.subQrisAuto,
    };
    return Semantics(
      liveRegion: true,
      child: AppSwap(
        child: AppEntrance(
          key: ValueKey((status, preparing, tx.entitlementApplied)),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              AppIcon(icon, size: AppIconSize.lg, color: color),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: palette.typography.subtitle),
                    if (info.isNotEmpty)
                      Text(info, style: palette.typography.bodySub),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Receipt extends StatelessWidget {
  const _Receipt(this.tx);
  final PaymentTransaction tx;

  @override
  Widget build(BuildContext context) {
    final palette = context.appColors;
    final loc = AppLocalizations.of(context);
    String money(int amount) =>
        MonoFormat.money(amount, tx.currency, loc.localeName);
    String date(DateTime? time) => MonoFormat.dateTime(time, loc.localeName);
    return AppSurface(
      padding: const EdgeInsets.all(AppSpacing.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (tx.isQris && tx.amount > 0 && tx.amount >= tx.fee)
            BillingLine(loc.paymentLabel(tx), money(tx.amount - tx.fee))
          else
            Text(loc.paymentLabel(tx), style: palette.typography.subtitle),
          BillingLine(loc.paymentMethod, loc.methodName(tx)),
          if (tx.amount > 0) ...[
            BillingLine(loc.planFee, money(tx.fee)),
            BillingLine('Total', money(tx.amount), emphasis: true),
          ],
          Divider(height: AppSpacing.xxl, color: palette.strokeStrong),
          if (tx.createdAt != null)
            BillingLine(loc.billing('Dibuat', 'Created'), date(tx.createdAt)),
          if (tx.paidAt != null)
            BillingLine(
              loc.billing('Waktu pembayaran', 'Payment date'),
              date(tx.paidAt),
            ),
          if (tx.expiresAt != null && tx.status == PaymentStatus.pending)
            BillingLine(
              loc.billing('Batas bayar', 'Pay before'),
              date(tx.expiresAt),
            ),
          if (tx.activeFrom != null)
            BillingLine(
              loc.billing('Mulai', 'Period starts'),
              date(tx.activeFrom),
            ),
          if (tx.activeUntil != null)
            BillingLine(
              loc.billing('Berakhir', 'Period ends'),
              date(tx.activeUntil),
            ),
          Divider(height: AppSpacing.xxl, color: palette.strokeStrong),
          PaymentReference(
            label: 'ID ${loc.subInvoice}',
            value: tx.id,
            confirmation: loc.subInvoiceCopied,
          ),
        ],
      ),
    );
  }
}
