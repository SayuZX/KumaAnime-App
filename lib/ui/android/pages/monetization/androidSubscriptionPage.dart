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

part 'subscriptionPlans.dart';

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
      if (state.transactions.any((tx) => tx.needsAccessSync)) {
        AppNotification.info(loc.subQrisReceived);
      } else if (state.entitlement.active) {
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
                allowPayment: _state?.catalog.canCheckout == true,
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
      final available = catalog.canCheckout;
      final receipt = state.transactions
          .where((tx) => tx.needsAccessSync)
          .firstOrNull;
      final pending = receipt ?? (available ? state.openInvoice : null);
      final showPlans = pending == null &&
          !(active && member.lifetime) &&
          member.nextTierName.isEmpty;
      final selected = showPlans
          ? tiers.where((t) => t.id == _selected).firstOrNull ??
                tiers.where((t) => t.id == member.tierId).firstOrNull ??
                tiers.where((t) => t.highlight).firstOrNull ??
                tiers.firstOrNull
          : null;
      final busy = _working || _opening || _error != null;
      final openInvoice = pending == null || busy
          ? null
          : () => _open(invoice: pending.id);
      if (pending != null) {
        footer = BillingAction(
          label: receipt != null
              ? loc.subQrisReceipt
              : loc.billing('Buka tagihan', 'Open invoice'),
          onTap: openInvoice,
        );
      } else if (selected != null && available) {
        final same = active && selected.id == member.tierId;
        footer = Semantics(
          hint: '${selected.name}, ${loc.period(selected)}',
          child: BillingAction(
            label: same ? loc.subExtend : loc.billing('Lanjutkan', 'Continue'),
            price: MonoFormat.money(
              selected.price,
              catalog.currency,
              loc.localeName,
            ),
            onTap: busy ? null : () => _open(tier: selected),
          ),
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
                lastPaidUntil: active || member.activeUntil != null
                    ? null
                    : _lastPaidUntil(state),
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
          if (!available && showPlans && _error == null && tiers.isNotEmpty)
            BillingNotice(
              loc.paymentIssue(catalog.unavailableReason),
              retry: catalog.unavailableReason == 'qris_inactive'
                  ? null
                  : _watch,
            ),
          if (pending != null)
            _InvoiceSummary(
              transaction: pending,
              serverTime: state.serverTime,
              onTap: openInvoice,
            ),
          if (member.nextTierName.isNotEmpty)
            BillingNotice(_scheduledPlan(loc, member)),
          if (showPlans) ...[
            const SizedBox(height: AppSpacing.sectionGap),
            if (selected == null && _error == null)
              BillingNotice(loc.subUnavailable, retry: _watch),
            if (selected != null)
              _PlanPicker(
                catalog: catalog,
                selected: selected,
                member: member,
                onChanged: busy
                    ? null
                    : (tier) => setState(() => _selected = tier.id),
              ),
          ],
          const SizedBox(height: AppSpacing.lg),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: AppIcon(AppIcons.userGroup, color: palette.accent),
            title: Text(loc.ntEntryTitle, style: palette.typography.bodyStrong),
            subtitle: Text(loc.ntEntryBenefit, style: palette.typography.bodySub),
            trailing: const AppIcon(AppIcons.arrowRight01),
            onTap: () => AppBottomSheet.show<void>(
              context,
              title: loc.ntEntryTitle,
              description: loc.ntEntryPolicy,
              child: const TogetherPreviews(),
            ),
          ),
          const SizedBox(height: AppSpacing.lg),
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

  DateTime? _lastPaidUntil(SubscriptionState state) {
    DateTime? latest;
    for (final tx in state.transactions) {
      final end = tx.activeUntil;
      if (tx.kind == 'subscription' &&
          tx.status == PaymentStatus.paid &&
          tx.entitlementApplied &&
          end != null &&
          !end.isAfter(state.serverTime) &&
          (latest == null || end.isAfter(latest))) {
        latest = end;
      }
    }
    return latest;
  }

  String _scheduledPlan(AppLocalizations loc, Entitlement member) {
    final name = member.nextTierName;
    final start = MonoFormat.dateTime(member.activeUntil, loc.localeName);
    if (member.nextActiveUntil == null) {
      return loc.billing('$name mulai $start.', '$name starts $start.');
    }
    final end = MonoFormat.dateTime(member.nextActiveUntil, loc.localeName);
    return loc.billing(
      '$name mulai $start hingga $end.',
      '$name starts $start and runs until $end.',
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

class _InvoiceSummary extends StatelessWidget {
  const _InvoiceSummary({
    required this.transaction,
    required this.serverTime,
    required this.onTap,
  });

  final PaymentTransaction transaction;
  final DateTime serverTime;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final palette = context.appColors;
    final tx = transaction;
    final paid = tx.needsAccessSync;
    final status = switch (tx.status) {
      PaymentStatus.paid => loc.subQrisReceived,
      PaymentStatus.pending when tx.issue != null => loc.paymentIssue(tx.issue),
      PaymentStatus.pending when tx.expiresAt?.isAfter(serverTime) == true =>
        loc.monStatusWaitingPayment,
      _ => loc.subQrisChecking,
    };
    return Semantics(
      liveRegion: true,
      child: AppAnimatedCard(
        margin: const EdgeInsets.only(top: AppSpacing.md),
        color: paid ? palette.accentSoft : palette.warningSoft,
        onTap: onTap,
        padding: AppSpacing.cardInsets,
        child: Row(
          children: [
            AppIcon(
              paid ? AppIcons.checkmarkCircle02 : AppIcons.clock01,
              color: paid ? palette.accent : palette.warning,
              size: AppIconSize.lg,
            ),
            const SizedBox(width: AppSpacing.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(status, style: palette.typography.bodyStrong),
                  const SizedBox(height: AppSpacing.xs),
                  Text(
                    '${loc.paymentLabel(tx)} · ${MonoFormat.money(tx.amount, tx.currency, loc.localeName)} · ${loc.methodName(tx)}',
                    style: palette.typography.bodySub,
                  ),
                ],
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
            AppIcon(AppIcons.arrowRight01, color: palette.textSub),
          ],
        ),
      ),
    );
  }
}

class _MemberPass extends StatelessWidget {
  const _MemberPass({
    required this.member,
    required this.lastPaidUntil,
    required this.details,
    required this.toggle,
  });
  final Entitlement member;
  final DateTime? lastPaidUntil;
  final Widget? details;
  final VoidCallback toggle;

  @override
  Widget build(BuildContext context) {
    final palette = context.appColors;
    final loc = AppLocalizations.of(context);
    final expanded = details != null;
    final duration = AppAnimations.disabled(context)
        ? Duration.zero
        : AppAnimations.normal;
    final active = member.active;
    final name = active ? member.tierName : loc.freePlan;
    final end = member.activeUntil ?? lastPaidUntil;
    final date = MonoFormat.dateTime(end, loc.localeName);
    final status = active && member.lifetime
        ? loc.subLifetime
        : end == null
        ? null
        : active
        ? loc.subActiveUntil(date)
        : lastPaidUntil != null
        ? loc.billing('Masa berbayar berakhir $date', 'Paid period ended $date')
        : loc.billing('Paket berakhir $date', 'Plan ended $date');
    return Semantics(
      expanded: expanded,
      child: AppAnimatedCard(
        onTap: toggle,
        radius: AppRadius.xl,
        border: true,
        borderColor: palette.stroke,
        child: Ink(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topRight,
              end: Alignment.bottomLeft,
              colors: [
                palette.iris.withValues(alpha: .22),
                palette.accent.withValues(alpha: .09),
                palette.accent.withValues(alpha: 0),
              ],
            ),
          ),
          child: Padding(
            padding: AppSpacing.cardInsetsRoomy,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              if (active) ...[
                                AppIcon(
                                  AppIcons.crown,
                                  size: AppIconSize.inline,
                                  color: palette.accent,
                                ),
                                const SizedBox(width: AppSpacing.itemTight),
                              ],
                              Flexible(
                                child: Text(
                                  loc.subCurrent,
                                  style: palette.typography.bodySub,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: AppSpacing.xs),
                          Text(name, style: palette.typography.display),
                        ],
                      ),
                    ),
                    const SizedBox(width: AppSpacing.md),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(AppRadius.lg),
                      child: Image.asset(
                        palette.isDark
                            ? 'assets/launcher_icons/preview/nova_premium_aurora.webp'
                            : 'assets/launcher_icons/preview/nova_premium_glacier.webp',
                        width: 60,
                        height: 60,
                        cacheWidth: (60 * MediaQuery.devicePixelRatioOf(context))
                            .ceil(),
                        excludeFromSemantics: true,
                      ),
                    ),
                  ],
                ),
                if (status != null) ...[
                  const SizedBox(height: AppSpacing.sm),
                  Text(status, style: palette.typography.body),
                ],
                Divider(height: AppSpacing.xxxl, color: palette.stroke),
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
        ),
      ),
    );
  }
}
