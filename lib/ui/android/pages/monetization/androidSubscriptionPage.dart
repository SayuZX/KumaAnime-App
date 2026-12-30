import 'dart:async';

import 'package:kumaanime/core/monetization/paymentRepository.dart';
import 'package:kumaanime/core/monetization/subscriptionModels.dart';
import 'package:kumaanime/core/monetization/subscriptionService.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/nova_together/presentation/premium/together_offer.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/monetization/androidPaymentHistoryPage.dart';
import 'package:kumaanime/ui/android/pages/monetization/billingWidgets.dart';
import 'package:kumaanime/ui/android/pages/monetization/monetizationWidgets.dart';
import 'package:kumaanime/ui/android/pages/monetization/paymentInvoicePage.dart';
import 'package:kumaanime/ui/android/pages/monetization/subscriptionCheckoutPage.dart';
import 'package:material_ui/material_ui.dart';

class AndroidSubscriptionPage extends StatefulWidget {
  const AndroidSubscriptionPage({super.key, this.service});
  final SubscriptionService? service;

  @override
  State<AndroidSubscriptionPage> createState() =>
      _AndroidSubscriptionPageState();
}

class _AndroidSubscriptionPageState extends State<AndroidSubscriptionPage>
    with WidgetsBindingObserver {
  late final _service = widget.service ?? SubscriptionService.instance;
  StreamSubscription<SubscriptionState>? _subscription;
  StreamSubscription<void>? _account;
  SubscriptionState? _state;
  Object? _error;
  String? _selected;
  final _expanded = ValueNotifier(false);
  bool _working = false;
  bool _opening = false;
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _watch();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _expanded.dispose();
    _account?.cancel();
    _subscription?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && !_opening) _watch();
  }

  void _watch() {
    _subscription?.cancel();
    _account?.cancel();
    _account = _service.accountChanges.listen((_) {
      if (!mounted) return;
      _subscription?.cancel();
      setState(() {
        _clearAccount();
        _error = null;
      });
      _watch();
    }, onError: _failed);
    _subscription = _service.watchState().listen(_accept, onError: _failed);
  }

  void _clearAccount() {
    _generation++;
    _state = null;
    _expanded.value = false;
    _selected = null;
    _working = false;
  }

  void _failed(Object error) {
    if (!mounted) return;
    setState(() {
      _error = error;
      if (accountUnavailable(error)) {
        _subscription?.cancel();
        _clearAccount();
      }
    });
  }

  void _accept(SubscriptionState state) {
    if (!mounted) return;
    setState(() {
      _state = state;
      _error = null;
    });
  }

  Future<void> _restore() async {
    final loc = AppLocalizations.of(context);
    final generation = _generation;
    setState(() => _working = true);
    try {
      final state = await _service.restore();
      if (!mounted || generation != _generation) return;
      _accept(state);
      if (state.entitlement.active) {
        AppNotification.success(
          loc.billing('Keanggotaan disinkronkan.', 'Membership synced.'),
        );
      } else {
        AppNotification.info(
          loc.billing(
            'Belum ada paket aktif di akun ini.',
            'No active plan found for this account.',
          ),
        );
      }
    } on Exception catch (error) {
      if (generation == _generation) _failed(error);
    } finally {
      if (mounted && generation == _generation)
        setState(() => _working = false);
    }
  }

  Future<void> _open({
    SubscriptionTier? tier,
    String? invoice,
    bool history = false,
  }) async {
    if (_opening) return;
    final nav = Navigator.of(context);
    final generation = _generation;
    final current = _state;
    setState(() => _opening = true);
    try {
      if (history) {
        await nav.push(
          MaterialPageRoute<void>(
            builder: (_) => AndroidPaymentHistoryPage(
              service: _service,
              returnToPlans: true,
              allowPayment: current?.catalog.canCheckout == true,
            ),
          ),
        );
      } else {
        if (tier != null && current != null) {
          invoice = await nav.push(
            MaterialPageRoute<String>(
              builder: (_) => SubscriptionCheckoutPage(
                service: _service,
                tier: tier,
                catalog: current.catalog,
                entitlement: current.entitlement,
              ),
            ),
          );
        }
        if (mounted && generation == _generation && invoice != null) {
          final id = invoice;
          await nav.push(
            MaterialPageRoute<bool>(
              builder: (_) => PaymentInvoicePage(
                service: _service,
                transactionId: id,
                allowPayment: true,
              ),
            ),
          );
        }
      }
    } finally {
      if (mounted) {
        setState(() => _opening = false);
        if (generation == _generation) _watch();
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.appColors;
    final loc = AppLocalizations.of(context);
    final state = _state;
    Widget? footer;
    Widget content;
    if (state == null) {
      content = _error == null
          ? const MonoLoading(rows: 4, rowHeight: 112)
          : BillingNotice(
              loc.paymentError(_error!),
              error: true,
              retry: _watch,
            );
    } else if (!state.visible) {
      content = BillingNotice(loc.monErrNotAvailable, retry: _watch);
    } else {
      final catalog = state.catalog;
      final tiers = catalog.tiers;
      final member = state.entitlement;
      final active = member.active;
      final blocked =
          active && (member.lifetime || member.nextTierName.isNotEmpty);
      final available = catalog.canCheckout;
      final pending = available ? state.openInvoice : null;
      final selected =
          tiers.where((t) => t.id == _selected).firstOrNull ??
          tiers.where((t) => t.id == member.tierId).firstOrNull ??
          tiers.where((t) => t.highlight).firstOrNull ??
          tiers.firstOrNull;
      String price(SubscriptionTier tier) =>
          MonoFormat.money(tier.price, catalog.currency, loc.localeName);
      final busy = _working || _opening || _error != null;
      if (pending != null) {
        footer = BillingAction(
          label: loc.billing('Buka tagihan', 'Open invoice'),
          onTap: busy ? null : () => _open(invoice: pending.id),
        );
      } else if (!blocked && selected != null && available) {
        final same = active && selected.id == member.tierId;
        footer = BillingAction(
          label: same ? loc.subExtend : loc.billing('Lanjutkan', 'Continue'),
          price: price(selected),
          onTap: busy ? null : () => _open(tier: selected),
        );
      }
      content = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AppEntrance(
            index: 0,
            child: ValueListenableBuilder<bool>(
              valueListenable: _expanded,
              builder: (context, expanded, _) => _MemberPass(
                member: member,
                details: expanded ? _management(loc, member) : null,
                toggle: () => _expanded.value = !expanded,
              ),
            ),
          ),
          if (_error != null)
            BillingNotice(
              loc.paymentError(_error!),
              error: true,
              retry: _watch,
            ),
          if (!available)
            BillingNotice(
              loc.paymentIssue(catalog.unavailableReason),
              retry: catalog.unavailableReason == 'qris_inactive'
                  ? null
                  : _watch,
            ),
          if (pending != null) ...[
            const SizedBox(height: AppSpacing.md),
            AppAnimatedCard(
              color: Color.alphaBlend(palette.warningSoft, palette.layer),
              onTap: busy ? null : () => _open(invoice: pending.id),
              padding: const EdgeInsets.all(16),
              child: Row(
                children: [
                  AppIcon(
                    AppIcons.clock01,
                    color: palette.warning,
                    size: AppIconSize.lg,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          loc.monStatusWaitingPayment,
                          style: palette.typography.bodyStrong,
                        ),
                        Text(
                          '${loc.paymentLabel(pending)} · ${loc.methodName(pending)}',
                          style: palette.typography.bodySub,
                        ),
                      ],
                    ),
                  ),
                  AppIcon(
                    AppIcons.arrowRight01,
                    color: palette.textSub,
                    size: AppIconSize.md,
                  ),
                ],
              ),
            ),
          ],
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: AppIcon(AppIcons.userGroup, color: palette.accent),
            title: Text(loc.ntEntryTitle, style: palette.typography.bodyStrong),
            subtitle: Text(loc.ntEntryBenefit),
            trailing: const AppIcon(AppIcons.arrowRight01),
            onTap: () => AppBottomSheet.show<void>(
              context,
              title: loc.ntEntryTitle,
              description: loc.ntEntryPolicy,
              child: const TogetherPreviews(),
            ),
          ),
          if (member.nextTierName.isNotEmpty)
            BillingNotice(
              loc.billing(
                '${member.nextTierName} mulai ${MonoFormat.dateTime(member.activeUntil, loc.localeName)} hingga ${MonoFormat.dateTime(member.nextActiveUntil, loc.localeName)}.',
                '${member.nextTierName} starts ${MonoFormat.dateTime(member.activeUntil, loc.localeName)} and runs until ${MonoFormat.dateTime(member.nextActiveUntil, loc.localeName)}.',
              ),
            ),
          if (!blocked && pending == null) ...[
            const SizedBox(height: AppSpacing.lg),
            Semantics(
              header: true,
              child: Text(loc.subChoose, style: palette.typography.subtitle),
            ),
            if (tiers.isEmpty) BillingNotice(loc.subUnavailable, retry: _watch),
            if (tiers.isNotEmpty)
              LayoutBuilder(
                builder: (context, constraints) {
                  final columns =
                      constraints.maxWidth >= 600 &&
                      tiers.length > 1 &&
                      MediaQuery.textScalerOf(context).scale(15) <= 19;
                  final cardWidth = columns
                      ? (constraints.maxWidth - AppSpacing.md) / 2
                      : constraints.maxWidth;
                  return Padding(
                    padding: const EdgeInsets.only(top: AppSpacing.md),
                    child: Wrap(
                      spacing: AppSpacing.md,
                      runSpacing: AppSpacing.md,
                      children: [
                        for (final (index, tier) in tiers.indexed)
                          SizedBox(
                            width: cardWidth,
                            child: AppEntrance(
                              index: index + 1,
                              child: BillingChoice(
                                key: ValueKey('tier-${tier.id}'),
                                selected: tier == selected,
                                onTap: busy || !available
                                    ? null
                                    : () {
                                        if (tier != selected)
                                          setState(() => _selected = tier.id);
                                      },
                                child: _TierLabel(
                                  tier: tier,
                                  price: price(tier),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  );
                },
              ),
            if (selected != null)
              AppButton.text(
                label: loc.subComparePlans,
                icon: AppIcons.arrowDown01,
                onPressed: () => AppBottomSheet.show<void>(
                  context,
                  title: selected.name,
                  description: selected.description.isEmpty
                      ? null
                      : selected.description,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      PlanBenefits(selected),
                      if (catalog.freeBenefits.isNotEmpty) ...[
                        Divider(height: AppSpacing.xxl, color: palette.stroke),
                        Text(
                          loc.freePlan,
                          style: palette.typography.bodyStrong,
                        ),
                        BenefitList(catalog.freeBenefits),
                      ],
                    ],
                  ),
                ),
              ),
          ],
          const SizedBox(height: 16),
          AppButton.secondary(
            icon: AppIcons.refresh,
            expand: true,
            loading: _working,
            onPressed: _working || _opening ? null : _restore,
            label: _working
                ? loc.billing('Menyinkronkan…', 'Syncing…')
                : loc.subQrisRestore,
          ),
        ],
      );
    }
    return BillingFrame(
      title: 'Nova Premium',
      footer: footer,
      actions: [
        if (state?.visible == true)
          AppIconButton(
            tooltip: loc.subHistory,
            icon: AppIcons.invoice01,
            onPressed: _opening || _working ? null : () => _open(history: true),
          ),
      ],
      child: content,
    );
  }

  Widget _management(AppLocalizations loc, Entitlement member) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (member.active) ...[
          BenefitList([
            loc.quota(member.watchQuotaLimit),
            if (member.subscriberRole.isNotEmpty)
              MonoFormat.humanize(member.subscriberRole),
            if (member.badgeIds.isNotEmpty)
              '${loc.billing('Lencana', 'Badges')}: ${member.badgeIds.map(MonoFormat.humanize).join(', ')}',
            ...member.featureIds.map(MonoFormat.humanize),
          ]),
        ] else ...[
          if (member.activeUntil != null)
            BillingLine(
              loc.billing('Paket berakhir', 'Plan ended'),
              MonoFormat.dateTime(member.activeUntil, loc.localeName),
            ),
          if (_state!.catalog.freeBenefits.isNotEmpty)
            BenefitList(_state!.catalog.freeBenefits)
          else
            Text(loc.subNone, style: AppTypography.bodySub),
        ],
        if (member.supporter && member.totalDonated > 0)
          Text(
            loc.subSupporter(
              MonoFormat.money(member.totalDonated, 'IDR', loc.localeName),
            ),
            style: AppTypography.bodySub,
          ),
      ],
    );
  }
}

class _TierLabel extends StatelessWidget {
  const _TierLabel({required this.tier, required this.price});
  final SubscriptionTier tier;
  final String price;

  @override
  Widget build(BuildContext context) {
    final palette = context.appColors;
    final loc = AppLocalizations.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: AppSpacing.sm,
          runSpacing: AppSpacing.xs,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(tier.name, style: palette.typography.bodyStrong),
            if (tier.highlight)
              MonoPill(label: loc.subPopular, tone: MonoTone.accent),
          ],
        ),
        const SizedBox(height: AppSpacing.xs),
        Wrap(
          spacing: AppSpacing.sm,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(price, style: palette.typography.subtitle),
            Text(loc.period(tier), style: palette.typography.bodySub),
          ],
        ),
      ],
    );
  }
}

class _MemberPass extends StatelessWidget {
  const _MemberPass({
    required this.member,
    required this.details,
    required this.toggle,
  });
  final Entitlement member;
  final Widget? details;
  final VoidCallback toggle;

  @override
  Widget build(BuildContext context) {
    final palette = context.appColors;
    final loc = AppLocalizations.of(context);
    final expanded = details != null;
    final duration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : AppAnimations.normal;
    final name = member.active ? member.tierName : loc.freePlan;
    return Semantics(
      expanded: expanded,
      child: AppAnimatedCard(
        selectedColor: palette.accentSoft,
        onTap: toggle,
        selected: member.active,
        padding: const EdgeInsets.all(AppSpacing.screenCompact),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(AppRadius.lg),
                  child: Image.asset(
                    'assets/launcher_icons/webp/default.webp',
                    width: 52,
                    height: 52,
                    excludeFromSemantics: true,
                    fit: BoxFit.cover,
                  ),
                ),
                const SizedBox(width: AppSpacing.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(loc.subCurrent, style: palette.typography.caption),
                      AppSwap(
                        child: Text(
                          name,
                          key: ValueKey(name),
                          style: palette.typography.title,
                        ),
                      ),
                      if (member.active)
                        Text(
                          member.lifetime
                              ? loc.subLifetime
                              : loc.subActiveUntil(
                                  MonoFormat.date(
                                    member.activeUntil,
                                    loc.localeName,
                                  ),
                                ),
                          style: palette.typography.bodySub,
                        ),
                    ],
                  ),
                ),
              ],
            ),
            Divider(height: AppSpacing.xxl, color: palette.strokeStrong),
            Row(
              children: [
                Expanded(
                  child: Text(
                    loc.billing('Detail paket', 'Plan details'),
                    style: palette.typography.bodyStrong,
                  ),
                ),
                AnimatedRotation(
                  turns: expanded ? 0.5 : 0,
                  duration: duration,
                  curve: AppAnimations.curve,
                  child: AppIcon(
                    AppIcons.arrowDown01,
                    size: AppIconSize.md,
                    color: palette.text,
                  ),
                ),
              ],
            ),
            AppAnimatedSize(
              duration: duration,
              alignment: Alignment.topCenter,
              curve: AppAnimations.curve,
              child: details == null
                  ? const SizedBox.shrink()
                  : Padding(
                      padding: const EdgeInsets.only(top: AppSpacing.sm),
                      child: details,
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
