import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/monetization/paymentRepository.dart';
import 'package:kumaanime/core/monetization/subscriptionModels.dart';
import 'package:kumaanime/core/monetization/subscriptionService.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/ui/android/pages/monetization/billingWidgets.dart';
import 'package:kumaanime/ui/android/pages/monetization/monetizationWidgets.dart';
import 'package:kumaanime/ui/android/pages/monetization/paymentInstructions.dart';

class SubscriptionCheckoutPage extends StatefulWidget {
  const SubscriptionCheckoutPage({
    super.key,
    required this.service,
    required this.catalog,
    required this.tier,
    required this.entitlement,
  });
  final SubscriptionService service;
  final SubscriptionCatalog catalog;
  final SubscriptionTier tier;
  final Entitlement entitlement;

  @override
  State<SubscriptionCheckoutPage> createState() =>
      _SubscriptionCheckoutPageState();
}

class _SubscriptionCheckoutPageState extends State<SubscriptionCheckoutPage> {
  late final StreamSubscription<void> _account;
  final _notice = GlobalKey();
  bool _busy = false;
  bool _stale = false;
  bool _signedOut = false;
  String? _message;

  @override
  void initState() {
    super.initState();
    void clear() => setState(() {
      _signedOut = true;
      _message = null;
    });
    _account = widget.service.accountChanges.listen(
      (_) => clear(),
      onError: (Object _) => clear(),
    );
  }

  @override
  void dispose() {
    _account.cancel();
    super.dispose();
  }

  void _showNotice(String message) {
    setState(() => _message = message);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final target = _notice.currentContext;
      if (target != null)
        Scrollable.ensureVisible(
          target,
          alignment: 0.5,
          duration: MediaQuery.disableAnimationsOf(target)
              ? Duration.zero
              : AppAnimations.normal,
        );
    });
  }

  Future<void> _submit() async {
    final loc = AppLocalizations.of(context);
    if (_busy || !widget.catalog.canCheckout || _signedOut) return;
    if (_stale) {
      Navigator.pop(context);
      return;
    }
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      final id = await PaymentRepository(widget.service)
          .checkout(widget.tier, current: () => mounted && !_signedOut);
      if (!mounted || _signedOut || ModalRoute.of(context)?.isCurrent != true)
        return;
      Navigator.pop(context, id);
    } on Exception catch (error) {
      if (!mounted || _signedOut) return;
      if (accountUnavailable(error)) {
        setState(() {
          _signedOut = true;
          _message = loc.paymentError(error);
        });
        return;
      }
      AppNotification.error(loc.paymentError(error));
      _stale = needsPlanReview(error);
      _showNotice(
        _stale
            ? loc.paymentError(error)
            : '${loc.paymentError(error)} ${loc.billing('Coba lagi dengan metode yang sama agar tidak membuat tagihan ganda.', 'Retry with the same method to avoid a duplicate invoice.')}',
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.appColors;
    final loc = AppLocalizations.of(context);
    if (_signedOut)
      return BillingFrame(
        title: loc.subCheckoutTitle,
        child: BillingNotice(
          _message ?? loc.monErrAccountRequired,
          error: true,
        ),
      );
    final tier = widget.tier;
    final member = widget.entitlement;
    final available = widget.catalog.canCheckout;
    final price = MonoFormat.money(
      tier.price,
      widget.catalog.currency,
      loc.localeName,
    );
    final date = MonoFormat.dateTime(member.activeUntil, loc.localeName);
    final start = member.tierId == tier.id
        ? loc.billing(
            'Masa aktif ditambahkan setelah $date. Sisa waktu paketmu tetap berlaku.',
            'Your new period starts after $date. You keep all remaining time.',
          )
        : loc.billing(
            '${member.tierName} tetap aktif hingga $date. ${tier.name} mulai setelah itu.',
            '${member.tierName} remains active until $date. ${tier.name} starts after that.',
          );
    final label = _stale
        ? loc.billing('Kembali ke paket', 'Review plans')
        : _message != null
        ? loc.retry
        : loc.billing('Buat tagihan', 'Create invoice');
    return BillingFrame(
      title: loc.subCheckoutTitle,
      footer: available
          ? BillingAction(label: label, busy: _busy, onTap: _submit)
          : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AppEntrance(
            index: 0,
            child: AppSurface(
              color: Color.alphaBlend(palette.accentSoft, palette.layer),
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
                      Text(tier.name, style: palette.typography.title),
                      MonoPill(label: loc.period(tier)),
                    ],
                  ),
                ],
              ),
            ),
          ),
          if (member.active) BillingNotice(start),
          const SizedBox(height: AppSpacing.lg),
          Semantics(
            header: true,
            child: Text(loc.paymentMethod, style: palette.typography.subtitle),
          ),
          if (!available)
            BillingNotice(loc.paymentIssue(widget.catalog.unavailableReason))
          else
            AppEntrance(
              index: 1,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
                child: Row(
                  children: [
                    const QrisMark(),
                    const SizedBox(width: AppSpacing.md),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'QRIS via AXIOM',
                            style: palette.typography.bodyStrong,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    AppIcon(
                      AppIcons.checkmarkCircle02,
                      size: AppIconSize.md,
                      color: palette.success,
                    ),
                  ],
                ),
              ),
            ),
          const SizedBox(height: AppSpacing.lg),
          Semantics(
            header: true,
            child: Text(
              loc.billing('Ringkasan pesanan', 'Order summary'),
              style: palette.typography.subtitle,
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          AppEntrance(
            index: 2,
            child: AppSurface(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.lg,
                vertical: AppSpacing.md,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  BillingLine(tier.name, price),
                  BillingLine(
                    loc.planFee,
                    MonoFormat.money(
                      0,
                      widget.catalog.currency,
                      loc.localeName,
                    ),
                  ),
                  Divider(height: AppSpacing.lg, color: palette.strokeStrong),
                  BillingLine('Total', price, emphasis: true),
                  const SizedBox(height: AppSpacing.xs),
                  Text(loc.noRenewal, style: palette.typography.bodySub),
                ],
              ),
            ),
          ),
          if (_message != null)
            BillingNotice(_message!, key: _notice, error: true),
        ],
      ),
    );
  }
}
