import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:kumaanime/core/monetization/subscriptionModels.dart';
import 'package:kumaanime/core/monetization/subscriptionService.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/ui/android/pages/monetization/billingWidgets.dart';
import 'package:kumaanime/ui/android/pages/monetization/monetizationWidgets.dart';
import 'package:qr_flutter/qr_flutter.dart';

class PaymentReference extends StatelessWidget {
  const PaymentReference({super.key, required this.label, required this.value,
    required this.confirmation});
  final String label;
  final String value;
  final String confirmation;

  Future<void> _copy(BuildContext context) async {
    final loc = AppLocalizations.of(context);
    try {
      await Clipboard.setData(ClipboardData(text: value));
      if (context.mounted) AppNotification.success(confirmation);
    } on PlatformException {
      if (!context.mounted) return;
      AppNotification.error(loc.billing(
        'Tidak dapat menyalin. Pilih nomor secara manual.',
        'Could not copy. Select the number manually.',
      ));
    }
  }

  @override
  Widget build(BuildContext context) => Row(children: [
    Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(label, style: context.appColors.typography.bodySub),
      const SizedBox(height: 4),
      SelectableText(value, style: context.appColors.typography.bodyStrong),
    ])),
    AppIconButton(tooltip: '${MaterialLocalizations.of(context).copyButtonLabel} $label',
      onPressed: () => _copy(context), icon: AppIcons.copy01),
  ]);
}

class PaymentInstructions extends StatefulWidget {
  const PaymentInstructions({super.key, required this.snapshot, required this.onElapsed});
  final InvoiceState snapshot;
  final VoidCallback onElapsed;

  @override
  State<PaymentInstructions> createState() => _PaymentInstructionsState();
}

class _PaymentInstructionsState extends State<PaymentInstructions> {
  final _remaining = ValueNotifier<int>(0);
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _synchronize();
  }

  @override
  void didUpdateWidget(PaymentInstructions oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.snapshot != widget.snapshot) _synchronize();
  }

  void _synchronize() {
    _timer?.cancel();
    final snapshot = widget.snapshot;
    final until = snapshot.transaction.expiresAt;
    // The backend supplies both timestamps; the device wall clock is not trusted.
    final seconds = until?.difference(snapshot.serverTime).inSeconds ?? 0;
    _remaining.value = seconds;
    if (seconds <= 0) return;
    _timer = Timer.periodic(const Duration(seconds: 1), (timer) {
      _remaining.value = seconds - timer.tick;
      if (_remaining.value <= 0) {
        timer.cancel();
        widget.onElapsed();
      }
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _remaining.dispose();
    super.dispose();
  }

  String _time(int seconds) {
    String digits(int n) => n.toString().padLeft(2, '0');
    return '${digits(seconds ~/ 3600)}:${digits(seconds ~/ 60 % 60)}:${digits(seconds % 60)}';
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.appColors;
    final loc = AppLocalizations.of(context);
    final tx = widget.snapshot.transaction;
    final amount = MonoFormat.money(tx.amount, tx.currency, loc.localeName);
    final remainingLabel = loc.billing('Sisa waktu', 'Time left');
    return AppSurface(
      padding: const EdgeInsets.all(16),
      child: ValueListenableBuilder<int>(
        valueListenable: _remaining,
        child: _instructions(loc, tx),
        builder: (context, seconds, instructions) {
          if (tx.expiresAt == null) return BillingNotice(loc.subProcessing);
          if (seconds <= 0) return BillingNotice(loc.billing(
            'Waktu pembayaran habis. Jangan bayar lagi. Menunggu konfirmasi akhir.',
            'Payment window closed. Do not pay again. Waiting for final confirmation.'));
          final time = _time(seconds);
          final ending = seconds < 60;
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Wrap(alignment: WrapAlignment.spaceBetween, spacing: AppSpacing.md, runSpacing: AppSpacing.sm,
              crossAxisAlignment: WrapCrossAlignment.center, children: [
                Text(amount, style: palette.typography.title),
                AppSurface(
                  color: ending ? Color.alphaBlend(palette.warningSoft, palette.layer) : palette.layerAlt,
                  padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm, vertical: AppSpacing.xs),
                  radius: AppRadius.sm,
                  border: false,
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    AppIcon(AppIcons.timer01, size: AppIconSize.inline,
                        color: ending ? palette.warning : palette.textSub),
                    const SizedBox(width: AppSpacing.xs),
                    Flexible(child: Text(time, semanticsLabel: '$remainingLabel $time',
                      style: palette.typography.bodyStrong.copyWith(fontFeatures: const [FontFeature.tabularFigures()]))),
                  ]),
                ),
              ]),
            const SizedBox(height: AppSpacing.md),
            instructions!,
          ]);
        },
      ),
    );
  }

  Widget _instructions(AppLocalizations loc, PaymentTransaction tx) {
    final qr = tx.payload['qrString'];
    if (!isAxiomInvoice(tx) || qr is! String || qr.trim().isEmpty) {
      return BillingNotice(loc.billing('Instruksi belum tersedia. Cek status lagi atau lihat riwayat transaksi nanti.',
          'Instructions unavailable. Check again or return to transaction history later.'));
    }
    return LayoutBuilder(builder: (context, constraints) {
      final wide = constraints.maxWidth >= 480;
      final code = Semantics(image: true, label: 'QRIS via AXIOM', child: SizedBox.square(
        dimension: wide ? 184 : constraints.maxWidth.clamp(0.0, 248.0).toDouble(),
        child: QrImageView(data: qr, backgroundColor: Colors.white,
          padding: const EdgeInsets.all(18),
          errorStateBuilder: (_, __) => BillingNotice(loc.billing(
              'Kode QR gagal dimuat. Cek status lagi.',
              'Could not load the QR code. Check the status again.'), error: true)),
      ));
      final instructions = Text(loc.billing(
          'Pindai QRIS dengan e-wallet atau mobile banking. Di perangkat yang sama, impor tangkapan layar QR jika didukung.',
          'Scan QRIS with an e-wallet or banking app. On this device, import a screenshot of the QR code if supported.'),
          style: AppTypography.bodySub, textAlign: wide ? TextAlign.start : TextAlign.center);
      return wide
          ? Row(children: [code, const SizedBox(width: 20), Expanded(child: instructions)])
          : Column(children: [code, const SizedBox(height: 12), instructions]);
    });
  }
}
