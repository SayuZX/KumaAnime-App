import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:kumaanime/core/monetization/subscriptionService.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/monetization/billingWidgets.dart';
import 'package:kumaanime/ui/android/pages/monetization/monetizationWidgets.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qr_flutter/qr_flutter.dart';

class PaymentReference extends StatelessWidget {
  const PaymentReference({
    super.key,
    required this.label,
    required this.value,
    required this.confirmation,
  });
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
      AppNotification.error(
        loc.billing(
          'Tidak dapat menyalin. Pilih nomor secara manual.',
          'Could not copy. Select the number manually.',
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: context.appColors.typography.bodySub),
            const SizedBox(height: 4),
            SelectableText(
              value,
              style: context.appColors.typography.bodyStrong,
            ),
          ],
        ),
      ),
      AppIconButton(
        tooltip: '${MaterialLocalizations.of(context).copyButtonLabel} $label',
        onPressed: () => _copy(context),
        icon: AppIcons.copy01,
      ),
    ],
  );
}

class QrisMark extends StatelessWidget {
  const QrisMark({super.key});

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(AppRadius.sm),
    ),
    child: Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.sm,
        vertical: AppSpacing.xs,
      ),
      child: SvgPicture.asset(
        'lib/core/ui/icons/svg/qris.svg',
        width: 112,
        excludeFromSemantics: true,
      ),
    ),
  );
}

const _quietModules = 4;

QrCode _encode(String data) =>
    QrCode.fromData(data: data, errorCorrectLevel: QrErrorCorrectLevel.M);

/// A clean image for scanner import, independent of theme, screen size and DPR.
Future<Uint8List> qrisPng(String qrString) async {
  final matrix = QrImage(_encode(qrString));
  const scale = 8;
  final edge = (matrix.moduleCount + 2 * _quietModules) * scale;
  final recorder = ui.PictureRecorder();
  final canvas = ui.Canvas(recorder)..drawColor(Colors.white, ui.BlendMode.src);
  final ink = ui.Paint()
    ..color = Colors.black
    ..isAntiAlias = false;
  for (var row = 0; row < matrix.moduleCount; row++) {
    for (var column = 0; column < matrix.moduleCount; column++) {
      if (!matrix.isDark(row, column)) continue;
      canvas.drawRect(
        ui.Rect.fromLTWH(
          (column + _quietModules) * scale.toDouble(),
          (row + _quietModules) * scale.toDouble(),
          scale.toDouble(),
          scale.toDouble(),
        ),
        ink,
      );
    }
  }
  final picture = recorder.endRecording();
  final ui.Image image;
  try {
    image = await picture.toImage(edge, edge);
  } finally {
    picture.dispose();
  }
  try {
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    if (bytes == null) throw const FormatException('png_encoding_failed');
    return Uint8List.sublistView(bytes);
  } finally {
    image.dispose();
  }
}

class PaymentInstructions extends StatefulWidget {
  const PaymentInstructions({
    super.key,
    required this.snapshot,
    required this.onElapsed,
    required this.onSave,
    required this.saving,
  });
  final InvoiceState snapshot;
  final VoidCallback onElapsed;
  final ValueChanged<String> onSave;
  final bool saving;

  @override
  State<PaymentInstructions> createState() => _PaymentInstructionsState();
}

class _PaymentInstructionsState extends State<PaymentInstructions> {
  final _remaining = ValueNotifier<int>(0);
  Timer? _timer;
  QrCode? _code;
  Widget? _qrView;
  double? _side;

  @override
  void initState() {
    super.initState();
    _synchronize();
  }

  @override
  void didUpdateWidget(PaymentInstructions oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.snapshot != widget.snapshot)
      _synchronize(oldWidget.snapshot.transaction.qrString);
  }

  void _synchronize([String? lastCode]) {
    _timer?.cancel();
    final snapshot = widget.snapshot;
    final tx = snapshot.transaction;
    final qr = tx.qrString;
    if (lastCode != qr) {
      _code = qr == null ? null : _encode(qr);
      _qrView = null;
    }
    final window =
        tx.expiresAt?.difference(snapshot.serverTime) ?? Duration.zero;
    final seconds = (window - snapshot.transit).inSeconds;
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
    if (tx.issue != null)
      return BillingNotice(loc.paymentIssue(tx.issue), error: true);
    if (tx.expiresAt == null) return BillingNotice(loc.subQrisPending);
    final amount = MonoFormat.money(tx.amount, tx.currency, loc.localeName);
    final code = _code;
    return ValueListenableBuilder<int>(
      valueListenable: _remaining,
      child: code == null ? null : _instructions(loc, code),
      builder: (context, seconds, instructions) {
        if (seconds <= 0) return BillingNotice(loc.subQrisClosing);
        if (instructions == null) return BillingNotice(loc.subQrisPending);
        final time = _time(seconds);
        final ending = seconds < 60;
        return AppSurface(
          padding: const EdgeInsets.all(AppSpacing.lg),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                spacing: AppSpacing.sm,
                runSpacing: AppSpacing.xs,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(amount, style: palette.typography.title),
                  AppSurface(
                    color: ending
                        ? Color.alphaBlend(palette.warningSoft, palette.layer)
                        : palette.layerAlt,
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.sm,
                      vertical: AppSpacing.xs,
                    ),
                    radius: AppRadius.sm,
                    border: false,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        AppIcon(
                          AppIcons.timer01,
                          size: AppIconSize.inline,
                          color: ending ? palette.warning : palette.textSub,
                        ),
                        const SizedBox(width: AppSpacing.xs),
                        Flexible(
                          child: Text(
                            time,
                            semanticsLabel: '${loc.subQrisWindow} $time',
                            style: palette.typography.bodyStrong.copyWith(
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.md),
              instructions,
            ],
          ),
        );
      },
    );
  }

  Widget _instructions(AppLocalizations loc, QrCode code) {
    final tx = widget.snapshot.transaction;
    final palette = context.appColors;
    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= 480;
        final side = wide
            ? 216.0
            : constraints.maxWidth.clamp(0.0, 252.0).toDouble();
        if (_qrView == null || _side != side) {
          _side = side;
          final margin =
              side * _quietModules / (code.moduleCount + 2 * _quietModules);
          _qrView = SizedBox.square(
            dimension: side,
            child: RepaintBoundary(
              child: QrImageView.withQr(
                key: ValueKey(code),
                qr: code,
                semanticsLabel: loc.methodName(tx),
                backgroundColor: Colors.white,
                padding: EdgeInsets.all(margin),
              ),
            ),
          );
        }
        final qr = DecoratedBox(
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(AppRadius.md),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(height: AppSpacing.xs),
              const QrisMark(),
              _qrView!,
            ],
          ),
        );
        final guide = Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (tx.merchantName case final name?) ...[
              Text(
                name,
                semanticsLabel: '${loc.subQrisMerchant}: $name',
                textAlign: TextAlign.center,
                style: palette.typography.bodyStrong,
              ),
              const SizedBox(height: AppSpacing.xs),
            ],
            AppButton.secondary(
              key: const ValueKey('qris-download'),
              icon: AppIcons.download01,
              label: loc.subQrisDownload,
              expand: true,
              loading: widget.saving,
              onPressed: widget.saving
                  ? null
                  : () {
                      if (_remaining.value > 0) widget.onSave(tx.qrString!);
                    },
            ),
            AppButton.text(
              label: loc.subQrisGuide,
              onPressed: () => AppBottomSheet.show<void>(
                context,
                title: loc.subQrisGuide,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: AppSpacing.md,
                  children: [
                    Text(loc.subQrisScan, style: palette.typography.body),
                    Text(loc.subQrisVerify, style: palette.typography.body),
                    Text(loc.subQrisAuto, style: palette.typography.bodySub),
                  ],
                ),
              ),
            ),
          ],
        );
        return wide
            ? Row(
                children: [
                  qr,
                  const SizedBox(width: AppSpacing.lg),
                  Expanded(child: guide),
                ],
              )
            : Column(
                children: [
                  qr,
                  const SizedBox(height: AppSpacing.sm),
                  guide,
                ],
              );
      },
    );
  }
}
