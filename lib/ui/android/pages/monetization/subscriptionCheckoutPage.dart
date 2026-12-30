import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/monetization/subscriptionModels.dart';
import 'package:kumaanime/core/monetization/subscriptionService.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/ui/android/pages/monetization/billingWidgets.dart';
import 'package:kumaanime/ui/android/pages/monetization/monetizationWidgets.dart';

class SubscriptionCheckoutPage extends StatefulWidget {
  const SubscriptionCheckoutPage({super.key, required this.service,
    required this.catalog, required this.tier, required this.entitlement});
  final SubscriptionService service;
  final SubscriptionCatalog catalog;
  final SubscriptionTier tier;
  final Entitlement entitlement;

  @override
  State<SubscriptionCheckoutPage> createState() => _SubscriptionCheckoutPageState();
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
    _account = widget.service.accountChanges.listen((_) => setState(() {
      _signedOut = true;
      _message = null;
    }));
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
      if (target != null) Scrollable.ensureVisible(target, alignment: 0.5,
          duration: MediaQuery.disableAnimationsOf(target) ? Duration.zero : AppAnimations.normal);
    });
  }

  Future<void> _submit() async {
    final loc = AppLocalizations.of(context);
    if (_busy || !canCheckout(widget.catalog) || _signedOut) return;
    if (_stale) {
      Navigator.pop(context);
      return;
    }
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      final session = await widget.service.checkoutTier(widget.tier,
          method: 'qris', gateway: widget.catalog.gateway);
      if (!mounted || _signedOut) return;
      Navigator.pop(context, session.transactionId);
    } on Exception catch (error) {
      if (!mounted || _signedOut) return;
      if (accountUnavailable(error)) {
        setState(() {
          _signedOut = true;
          _message = loc.paymentError(error);
        });
        return;
      }
      _stale = const {'price_changed', 'gateway_changed', 'payment_in_progress',
        'method_unavailable', 'payment_method_unavailable', 'distribution_not_allowed',
        'unknown_tier', 'plan_change_unavailable', 'gateway_unavailable'}.contains(billingReason(error));
      _showNotice(_stale ? loc.paymentError(error)
          : '${loc.paymentError(error)} ${loc.billing('Coba lagi dengan metode yang sama agar tidak membuat tagihan ganda.', 'Retry with the same method to avoid a duplicate invoice.')}');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.appColors;
    final loc = AppLocalizations.of(context);
    if (_signedOut) return BillingFrame(title: loc.subCheckoutTitle,
        child: BillingNotice(_message ?? loc.monErrAccountRequired, error: true));
    final tier = widget.tier;
    final member = widget.entitlement;
    final available = canCheckout(widget.catalog);
    final price = MonoFormat.money(tier.price, widget.catalog.currency, loc.localeName);
    final date = MonoFormat.dateTime(member.activeUntil, loc.localeName);
    final start = member.tierId == tier.id
        ? loc.billing('Masa aktif ditambahkan setelah $date. Sisa waktu paketmu tetap berlaku.',
            'Your new period starts after $date. You keep all remaining time.')
        : loc.billing('${member.tierName} tetap aktif hingga $date. ${tier.name} mulai setelah itu.',
            '${member.tierName} remains active until $date. ${tier.name} starts after that.');
    final label = _stale ? loc.billing('Kembali ke paket', 'Review plans')
        : _message != null ? loc.retry : loc.billing('Buat tagihan', 'Create invoice');
    return BillingFrame(
      title: loc.subCheckoutTitle,
      footer: available ? BillingAction(label: label,
          price: _stale ? null : price, busy: _busy, onTap: _submit) : null,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        AppEntrance(index: 0, child: AppSurface(
          color: Color.alphaBlend(palette.accentSoft, palette.layer),
          padding: const EdgeInsets.all(AppSpacing.lg),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Wrap(alignment: WrapAlignment.spaceBetween, spacing: AppSpacing.sm,
                runSpacing: AppSpacing.xs, crossAxisAlignment: WrapCrossAlignment.center,
                children: [
              Text(tier.name, style: palette.typography.title),
              MonoPill(label: loc.period(tier)),
            ]),
            PlanBenefits(tier),
          ]),
        )),
        if (member.active) BillingNotice(start),
        const SizedBox(height: AppSpacing.lg),
        Semantics(header: true, child: Text(loc.paymentMethod, style: palette.typography.subtitle)),
        if (!available) BillingNotice(loc.subGatewayMissing)
        else AppEntrance(index: 1, child: AppSurface(
          margin: const EdgeInsets.only(top: AppSpacing.sm),
          child: FluentTile(
            icon: AppIcons.creditCard,
            title: 'QRIS via AXIOM',
            description: loc.billing('E-wallet atau mobile banking', 'E-wallet or mobile banking'),
            trailing: AppIcon(AppIcons.checkmarkCircle02, size: AppIconSize.md,
                color: palette.success),
          ),
        )),
        const SizedBox(height: AppSpacing.lg),
        Semantics(header: true, child: Text(loc.billing('Ringkasan pesanan', 'Order summary'),
            style: palette.typography.subtitle)),
        const SizedBox(height: AppSpacing.sm),
        AppEntrance(index: 2, child: AppSurface(
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg, vertical: AppSpacing.md),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            BillingLine(tier.name, price),
            BillingLine(loc.planFee,
                MonoFormat.money(0, widget.catalog.currency, loc.localeName)),
            Divider(height: AppSpacing.lg, color: palette.strokeStrong),
            BillingLine('Total', price, emphasis: true),
            const SizedBox(height: AppSpacing.xs),
            Text(loc.noRenewal, style: palette.typography.bodySub),
          ]),
        )),
        if (_message != null) BillingNotice(_message!, key: _notice, error: true),
      ]),
    );
  }
}
