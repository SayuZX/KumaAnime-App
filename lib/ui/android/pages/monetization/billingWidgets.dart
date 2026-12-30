import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/monetization/paymentRepository.dart';
import 'package:kumaanime/core/monetization/subscriptionModels.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/ui/android/pages/monetization/monetizationWidgets.dart';

extension BillingWords on AppLocalizations {
  String billing(String id, String en) => localeName.startsWith('id') ? id : en;
  String get freePlan => billing('Gratis', 'Free');
  String get paymentMethod => billing('Metode pembayaran', 'Payment method');
  String get planFee => billing('Biaya layanan', 'Service fee');
  String get tryPayment => billing('Pilih paket lagi', 'Choose another plan');
  String get noRenewal => billing(
    'Sekali bayar, tanpa perpanjangan otomatis.',
    'One payment. No automatic renewal.',
  );

  String period(SubscriptionTier tier) {
    final days = tier.durationDays;
    if (days == 0) return subLifetime;
    return billing('$days hari', days == 1 ? '1 day' : '$days days');
  }

  String quota(int episodes) => episodes == 0
      ? billing('Episode tanpa batas harian', 'No daily episode limit')
      : billing(
          '$episodes episode per hari',
          episodes == 1 ? '1 episode a day' : '$episodes episodes a day',
        );

  String methodName(PaymentTransaction tx) {
    if (tx.isQris) return 'QRIS via AXIOM';
    return switch (tx.method) {
      'google_play' => 'Google Play',
      'qris' => 'QRIS',
      'gopay' => 'GoPay',
      'bca_va' => 'BCA VA',
      'bni_va' => 'BNI VA',
      'bri_va' => 'BRI VA',
      'permata_va' => 'Permata VA',
      _ => switch (tx.gateway) {
        'google_play' => 'Google Play',
        'midtrans' => 'Midtrans',
        'autogopay' => 'AutoGoPay',
        'sociabuzz' => 'SociaBuzz',
        'custom' => 'Manual',
        _ => billing('Tidak diketahui', 'Unknown'),
      },
    };
  }

  String paymentLabel(PaymentTransaction tx) => tx.isDonation
      ? subDonationLabel
      : tx.label.isNotEmpty
      ? tx.label
      : tx.tierId;

  String paymentIssue(String? reason) => switch (reason) {
    'qris_inactive' => subQrisInactive,
    'gateway_unavailable' => subQrisOutage,
    'payment_unverified' => subQrisUnverified,
    _ => subGatewayMissing,
  };

  String paymentError(Object error) {
    final reason = billingReason(error);
    return switch (reason) {
      'price_changed' || 'gateway_changed' => billing(
        'Harga atau metode berubah. Periksa kembali paket sebelum membayar.',
        'Prices or payment methods changed. Review your plan before paying.',
      ),
      'payment_in_progress' => billing(
        'Masih ada tagihan terbuka. Lanjutkan dari riwayat transaksi.',
        'You have an open invoice. Continue from transaction history.',
      ),
      'checkout_storage_invalid' || 'checkout_storage_unavailable' => billing(
        'Tidak dapat menyimpan tagihan dengan aman. Periksa penyimpanan perangkat sebelum mencoba lagi.',
        'Unable to save the invoice securely. Check device storage before retrying.',
      ),
      'unauthenticated' ||
      'account_required' ||
      'sign_in_required' => monErrAccountRequired,
      'permission-denied' || 'feature_disabled' => monErrNotAvailable,
      'resource-exhausted' ||
      'too_many_attempts' ||
      'checkout_rate_limited' ||
      'billing_rate_limited' ||
      'rate_limited' => grThrottled,
      'method_unavailable' ||
      'payment_method_unavailable' ||
      'distribution_not_allowed' ||
      'gateway_unavailable' ||
      'qris_inactive' ||
      'payment_unverified' => paymentIssue(reason),
      'invalid_transaction' => subQrisUnavailable,
      'unknown_tier' => subUnavailable,
      'plan_change_unavailable' => billing(
        'Paket tidak dapat diubah sekarang. Periksa detail paket aktif.',
        'This plan can’t be changed now. Review your current plan details.',
      ),
      'not-found' || 'invoice_not_found' || 'transaction_missing' => billing(
        'Tagihan tidak ditemukan. Periksa riwayat akun ini.',
        'Invoice not found. Check this account’s transaction history.',
      ),
      _ => billing(
        'Tidak dapat terhubung. Periksa koneksi dan coba lagi.',
        'Unable to connect. Check your connection and try again.',
      ),
    };
  }
}

class BillingFrame extends StatelessWidget {
  const BillingFrame({
    super.key,
    required this.title,
    required this.child,
    this.actions = const [],
    this.footer,
    this.scrollableChild = false,
  });

  final String title;
  final List<Widget> actions;
  final Widget child;
  final Widget? footer;
  final bool scrollableChild;

  @override
  Widget build(BuildContext context) {
    final palette = context.appColors;
    final gutter = AppSpacing.gutter(MediaQuery.sizeOf(context).width);
    return Scaffold(
      appBar: FluentAppBar(title: title, actions: actions),
      body: SafeArea(
        top: false,
        bottom: footer == null,
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: gutter),
              child: scrollableChild
                  ? child
                  : SingleChildScrollView(
                      padding: const EdgeInsets.only(top: 8, bottom: 32),
                      child: SizedBox(width: double.infinity, child: child),
                    ),
            ),
          ),
        ),
      ),
      bottomNavigationBar: footer == null
          ? null
          : DecoratedBox(
              decoration: BoxDecoration(
                border: Border(top: BorderSide(color: palette.stroke)),
              ),
              child: SafeArea(
                top: false,
                child: Align(
                  heightFactor: 1,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 720),
                    child: Padding(
                      padding: EdgeInsets.symmetric(
                        horizontal: gutter,
                        vertical: 10,
                      ),
                      child: footer,
                    ),
                  ),
                ),
              ),
            ),
    );
  }
}

class BillingAction extends StatelessWidget {
  const BillingAction({
    super.key,
    required this.label,
    required this.onTap,
    this.price,
    this.busy = false,
    this.secondary = false,
  });

  final String label;
  final String? price;
  final bool busy;
  final bool secondary;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final palette = context.appColors;
    final reduce =
        MediaQuery.disableAnimationsOf(context) || AppAnimations.reduce;
    final fg = secondary ? palette.text : palette.onAccent;
    return FilledButton(
      onPressed: busy ? null : onTap,
      style: FilledButton.styleFrom(
        backgroundColor: secondary ? palette.layer : palette.accent,
        foregroundColor: fg,
        disabledForegroundColor: palette.textSub,
        disabledBackgroundColor: palette.layerAlt,
        minimumSize: const Size(double.infinity, 52),
        padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 16),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.lg),
        ),
        textStyle: Theme.of(context).textTheme.labelLarge
            ?.merge(palette.typography.bodyStrong),
        animationDuration: reduce ? Duration.zero : AppAnimations.fast,
      ),
      child: Wrap(
        alignment: WrapAlignment.center,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 12,
        runSpacing: 4,
        children: [
          if (busy)
            reduce
                ? const AppIcon(AppIcons.hourglass, size: AppIconSize.inline)
                : SizedBox.square(
                    dimension: 18,
                    child: AppLoading(color: palette.textSub),
                  ),
          Text(label, textAlign: TextAlign.center),
          if (!busy && price != null)
            AppSwap(
              child: Text(
                price!,
                key: ValueKey(price),
                style: const TextStyle(
                  fontWeight: FontWeight.w800,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class BillingChoice extends StatelessWidget {
  const BillingChoice({
    super.key,
    required this.selected,
    required this.onTap,
    required this.child,
  });
  final bool selected;
  final VoidCallback? onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final palette = context.appColors;
    return Semantics(
      checked: selected,
      inMutuallyExclusiveGroup: true,
      enabled: onTap != null,
      child: AppAnimatedCard(
        onTap: onTap,
        enabled: onTap != null,
        selected: selected,
        radius: AppRadius.lg,
        selectedColor: palette.accentSoft,
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.cardPadding + 2,
          vertical: AppSpacing.cardPadding,
        ),
        child: Row(
          children: [
            Expanded(child: child),
            const SizedBox(width: AppSpacing.sm),
            AppSwap(
              child: AppIcon(
                selected ? AppIcons.checkmarkCircle02 : AppIcons.circle,
                key: ValueKey(selected),
                color: selected ? palette.accent : palette.textSub,
                size: AppIconSize.md,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class BillingLine extends StatelessWidget {
  const BillingLine(this.label, this.value, {super.key, this.emphasis = false});
  final String label;
  final String value;
  final bool emphasis;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 5),
    child: Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 16,
      runSpacing: 4,
      children: [
        Text(
          label,
          style: emphasis
              ? context.appColors.typography.bodyStrong
              : context.appColors.typography.bodySub,
        ),
        Text(
          value,
          style: emphasis
              ? context.appColors.typography.title
              : context.appColors.typography.bodyStrong,
        ),
      ],
    ),
  );
}

class BillingNotice extends StatelessWidget {
  const BillingNotice(
    this.message, {
    super.key,
    this.retry,
    this.error = false,
  });
  final String message;
  final VoidCallback? retry;
  final bool error;

  @override
  Widget build(BuildContext context) {
    final palette = context.appColors;
    final loc = AppLocalizations.of(context);
    return Semantics(
      liveRegion: true,
      child: AppSurface(
        radius: AppRadius.md,
        color: error
            ? Color.alphaBlend(palette.dangerSoft, palette.layer)
            : palette.layerAlt,
        border: false,
        margin: const EdgeInsets.only(top: AppSpacing.md),
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AppIcon(
              error ? AppIcons.alertCircle : AppIcons.informationCircle,
              size: AppIconSize.md,
              color: error ? palette.danger : palette.textSub,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(message, style: palette.typography.body),
                  if (retry != null)
                    TextButton.icon(
                      onPressed: retry,
                      icon: const AppIcon(
                        AppIcons.refresh,
                        size: AppIconSize.inline,
                      ),
                      label: Text(loc.retry),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class PlanBenefits extends StatelessWidget {
  const PlanBenefits(this.tier, {super.key});
  final SubscriptionTier tier;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final grants = tier.grants;
    return BenefitList([
      ...tier.benefits,
      if (tier.benefits.isEmpty) ...[
        if (grants.watchQuotaLimit != null) loc.quota(grants.watchQuotaLimit!),
        if (grants.watchQuotaBonus > 0)
          loc.billing(
            '+${grants.watchQuotaBonus} episode per hari',
            '+${grants.watchQuotaBonus} episodes a day',
          ),
        ...grants.featureIds.map(MonoFormat.humanize),
        if (grants.badgeIds.isNotEmpty)
          '${loc.billing('Lencana', 'Badges')}: ${grants.badgeIds.map(MonoFormat.humanize).join(', ')}',
        if (grants.subscriberRole.isNotEmpty)
          MonoFormat.humanize(grants.subscriberRole),
      ],
    ]);
  }
}

class BenefitList extends StatelessWidget {
  const BenefitList(this.benefits, {super.key});
  final List<String> benefits;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      for (final benefit in benefits)
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              AppIcon(
                AppIcons.tick02,
                size: AppIconSize.md,
                color: context.appColors.success,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(benefit, style: context.appColors.typography.body),
              ),
            ],
          ),
        ),
    ],
  );
}
