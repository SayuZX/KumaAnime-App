part of 'androidSubscriptionPage.dart';

class _PlanPicker extends StatelessWidget {
  const _PlanPicker({
    required this.catalog,
    required this.selected,
    required this.member,
    required this.onChanged,
  });

  final SubscriptionCatalog catalog;
  final SubscriptionTier selected;
  final Entitlement member;
  final ValueChanged<SubscriptionTier>? onChanged;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final palette = context.appColors;
    final currentId = member.active ? member.tierId : null;
    final benefits = loc.planBenefits(selected);
    final end = member.activeUntil;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          header: true,
          child: Text(
            catalog.canCheckout ? loc.subChoose : loc.subTiers,
            style: palette.typography.title,
          ),
        ),
        if (catalog.canCheckout) ...[
          const SizedBox(height: AppSpacing.xs),
          Text(loc.noRenewal, style: palette.typography.bodySub),
        ],
        const SizedBox(height: AppSpacing.md),
        for (final (index, tier) in catalog.tiers.indexed) ...[
          if (index != 0) const SizedBox(height: AppSpacing.sm),
          AppEntrance(
            index: index + 1,
            child: BillingChoice(
              key: ValueKey('tier-${tier.id}'),
              selected: tier == selected,
              onTap: onChanged == null
                  ? null
                  : () {
                      if (tier != selected) onChanged!(tier);
                    },
              child: _TierLabel(
                tier: tier,
                current: currentId == tier.id,
                currency: catalog.currency,
              ),
            ),
          ),
        ],
        if (catalog.canCheckout && currentId != null && end != null) ...[
          const SizedBox(height: AppSpacing.md),
          Text(
            _renewal(loc, currentId, MonoFormat.dateTime(end, loc.localeName)),
            style: palette.typography.bodySub,
          ),
        ],
        if (benefits.isNotEmpty || selected.description.isNotEmpty) ...[
          const SizedBox(height: AppSpacing.sectionGap),
          Semantics(
            header: true,
            child: Text(
              loc.billing('Manfaat ${selected.name}', '${selected.name} benefits'),
              style: palette.typography.subtitle,
            ),
          ),
          if (selected.description.isNotEmpty) ...[
            const SizedBox(height: AppSpacing.xs),
            Text(selected.description, style: palette.typography.bodySub),
          ],
          if (benefits.isNotEmpty) BenefitList(benefits),
        ],
        const SizedBox(height: AppSpacing.sm),
        AppButton.subtle(
          label: loc.subComparePlans,
          expand: true,
          icon: AppIcons.arrowDown01,
          onPressed: () => AppBottomSheet.show<void>(
            context,
            title: loc.subComparePlans,
            description: catalog.canCheckout ? loc.noRenewal : null,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final tier in catalog.tiers) ...[
                  _TierLabel(
                    tier: tier,
                    current: currentId == tier.id,
                    currency: catalog.currency,
                  ),
                  if (tier.description.isNotEmpty) ...[
                    const SizedBox(height: AppSpacing.sm),
                    Text(tier.description, style: palette.typography.bodySub),
                  ],
                  BenefitList(
                    tier == selected ? benefits : loc.planBenefits(tier),
                  ),
                  if (tier != catalog.tiers.last ||
                      catalog.freeBenefits.isNotEmpty)
                    Divider(height: AppSpacing.largeGap, color: palette.stroke),
                ],
                if (catalog.freeBenefits.isNotEmpty) ...[
                  Text(loc.freePlan, style: palette.typography.subtitle),
                  BenefitList(catalog.freeBenefits),
                ],
              ],
            ),
          ),
        ),
        Divider(height: 1, color: palette.stroke),
      ],
    );
  }

  String _renewal(AppLocalizations loc, String currentId, String date) =>
      currentId == selected.id
      ? loc.billing(
          'Perpanjangan mulai setelah $date. Sisa masa aktif tidak hilang.',
          'Your extension starts after $date. You keep your remaining time.',
        )
      : loc.billing(
          '${selected.name} mulai setelah ${member.tierName} berakhir pada $date.',
          '${selected.name} starts when ${member.tierName} ends on $date.',
        );
}

class _TierLabel extends StatelessWidget {
  const _TierLabel({
    required this.tier,
    required this.current,
    required this.currency,
  });

  final SubscriptionTier tier;
  final bool current;
  final String currency;

  @override
  Widget build(BuildContext context) {
    final palette = context.appColors;
    final loc = AppLocalizations.of(context);
    final days = tier.durationDays;
    final daily = days > 1 ? (tier.price / days).round() : 0;
    final rate = daily > 0
        ? MonoFormat.money(daily, currency, loc.localeName)
        : null;
    final period = loc.period(tier);
    final price = MonoFormat.money(tier.price, currency, loc.localeName);
    return Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: AppSpacing.sm,
      runSpacing: AppSpacing.sm,
      children: [
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(tier.name, style: palette.typography.subtitle),
            const SizedBox(height: AppSpacing.xs),
            Text(
              current
                  ? '$period · ${loc.subCurrent}'
                  : tier.highlight
                  ? '$period · ${loc.billing('Unggulan', 'Featured')}'
                  : period,
              style: palette.typography.bodySub.copyWith(
                color: current || tier.highlight ? palette.accent : null,
              ),
            ),
          ],
        ),
        Column(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Text(
              price,
              style: palette.typography.subtitle.copyWith(
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
            if (rate != null) ...[
              const SizedBox(height: AppSpacing.xs),
              Text(
                loc.billing('Sekitar $rate/hari', 'About $rate/day'),
                style: palette.typography.bodySub,
              ),
            ],
          ],
        ),
      ],
    );
  }
}
