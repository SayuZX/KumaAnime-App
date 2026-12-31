import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/core/monetization/monetizationBackend.dart';
import 'package:kumaanime/core/monetization/referralModels.dart';
import 'package:kumaanime/core/monetization/referralService.dart';
import 'package:kumaanime/core/social/socialService.dart';
import 'package:kumaanime/features/progression/badge_destinations.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/monetization/androidOrbsLedgerPage.dart';
import 'package:kumaanime/ui/android/pages/monetization/androidRedemptionHistoryPage.dart';
import 'package:kumaanime/ui/android/pages/monetization/androidRedemptionPage.dart';
import 'package:kumaanime/ui/android/pages/monetization/billingWidgets.dart';
import 'package:kumaanime/ui/android/pages/monetization/monetizationWidgets.dart';
import 'package:kumaanime/ui/android/shell/androidRoutes.dart';
import 'package:share_plus/share_plus.dart';

class AndroidOrbsEventPage extends StatefulWidget {
  const AndroidOrbsEventPage({super.key});

  @override
  State<AndroidOrbsEventPage> createState() => _AndroidOrbsEventPageState();
}

class _AndroidOrbsEventPageState extends State<AndroidOrbsEventPage> {
  final ReferralService _service = ReferralService.instance;
  final TextEditingController _claimCtrl = TextEditingController();

  late final LiveValue<OrbWallet> _wallet = LiveValue(_service.watchWallet());
  late final LiveValue<ReferralProfile> _profile = LiveValue(_service.watchProfile());
  late final LiveValue<List<ReferralRecord>> _referrals =
      LiveValue(_service.watchMyReferrals());
  late final LiveValue<List<LedgerEntry>> _ledger =
      LiveValue(_service.watchLedger(limit: 5));
  late final LiveValue<List<RedemptionRecord>> _redemptions =
      LiveValue(_service.watchMyRedemptions(limit: 3));

  String? _code;
  bool _codeEligible = true;
  String? _codeError;
  bool _codeLoading = false;
  bool _claiming = false;

  @override
  void initState() {
    super.initState();
    _prefillPendingCode();
  }

  @override
  void dispose() {
    _claimCtrl.dispose();
    _wallet.dispose();
    _profile.dispose();
    _referrals.dispose();
    _ledger.dispose();
    _redemptions.dispose();
    super.dispose();
  }

  Future<void> _prefillPendingCode() async {
    final pending = await _service.pendingCode();
    if (pending != null && mounted && _claimCtrl.text.isEmpty) {
      _claimCtrl.text = pending;
    }
  }

  Future<void> _loadCode(AppLocalizations loc) async {
    setState(() {
      _codeLoading = true;
      _codeError = null;
    });
    try {
      final res = await _service.fetchCode();
      if (!mounted) return;
      setState(() {
        _code = res.code;
        _codeEligible = res.eligible;
        _codeError = res.eligible ? null : MonoStatus.reasonText(loc, res.reason);
      });
    } catch (err) {
      if (mounted) setState(() => _codeError = MonoStatus.error(loc, err));
    } finally {
      if (mounted) setState(() => _codeLoading = false);
    }
  }

  Future<void> _shareCode(ReferralEventConfig config, String code) async {
    await SharePlus.instance.share(ShareParams(text: config.shareText(code)));
  }

  Future<void> _claim(AppLocalizations loc) async {
    FocusScope.of(context).unfocus();
    setState(() => _claiming = true);
    try {
      final res = await _service.claim(_claimCtrl.text);
      if (!mounted) return;
      if (res.accepted) {
        _claimCtrl.clear();
        AppNotification.success(loc.orbsClaimAccepted);
      } else {
        AppNotification.warning(MonoStatus.reasonText(loc, res.reason));
      }
    } catch (err) {
      if (mounted) AppNotification.error(MonoStatus.error(loc, err));
    } finally {
      if (mounted) setState(() => _claiming = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    return ValueListenableBuilder<ReferralEventConfig>(
      valueListenable: _service.config,
      builder: (context, config, _) {
        final now = DateTime.now();
        final visible = config.isVisible(now) && MonetizationBackend.instance.signedIn;
        return BillingFrame(
          title: config.title.isNotEmpty ? config.title : loc.orbsEventTitle,
          scrollableChild: true,
          child: ListView(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            padding: const EdgeInsets.symmetric(vertical: AppSpacing.md),
            children: [
              if (MonetizationBackend.instance.signedIn) ...[
                const BadgeDestinations(),
                const SizedBox(height: AppSpacing.md),
              ],
              if (visible)
                ..._content(loc, config, now)
              else
                MonoEmpty(icon: AppIcons.calendarRemove01, text: loc.orbsEventEnded),
            ],
          ),
        );
      },
    );
  }

  List<Widget> _content(AppLocalizations loc, ReferralEventConfig config, DateTime now) {
    final active = config.isActive(now);
    return [
      AppEntrance(index: 0, child: _walletCard(loc, config, now)),
      const SizedBox(height: AppSpacing.md),
      _intro(loc, config, now),
      if (active) ...[
        MonoSection(title: loc.orbsYourCode, child: _codeCard(loc, config)),
        _claimSection(loc, config, now),
        MonoSection(title: loc.orbsHowItWorks, child: _rewardsCard(loc, config)),
        MonoSection(title: loc.orbsReferrals, child: _referralList(loc)),
      ],
      MonoSection(
        title: loc.orbsLedger,
        actionLabel: loc.orbsSeeAll,
        onAction: () => AndroidRoutes.push(context, const AndroidOrbsLedgerPage()),
        child: _ledgerPreview(loc),
      ),
      MonoSection(
        title: loc.orbsRedemptions,
        actionLabel: loc.orbsSeeAll,
        onAction: () => AndroidRoutes.push(context, const AndroidRedemptionHistoryPage()),
        child: _redemptionPreview(loc),
      ),
    ];
  }

  Widget _intro(AppLocalizations loc, ReferralEventConfig config, DateTime now) {
    final locale = loc.localeName;
    final lines = <String>[
      if (config.isActive(now) && config.endAt != null)
        loc.orbsEventEndsOn(MonoFormat.dateTime(config.endAt, locale)),
      if (config.isRedemptionOpen(now) && (config.redemption.openUntil ?? config.endAt) != null)
        loc.orbsRedeemUntil(MonoFormat.dateTime(config.redemption.openUntil ?? config.endAt, locale)),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (config.description.isNotEmpty)
          Text(config.description, style: AppTypography.bodySub),
        if (lines.isNotEmpty) ...[
          const SizedBox(height: AppSpacing.sm),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: lines.map((l) => MonoPill(label: l, tone: MonoTone.accent)).toList(),
          ),
        ],
      ],
    );
  }

  Widget _walletCard(AppLocalizations loc, ReferralEventConfig config, DateTime now) {
    final locale = loc.localeName;
    final rules = config.redemption;
    return ValueListenableBuilder<OrbWallet?>(
      valueListenable: _wallet,
      builder: (context, snap, _) {
        if (snap == null && _wallet.error != null) {
          return MonoEmpty(icon: AppIcons.alert02, text: MonoStatus.error(loc, _wallet.error!));
        }
        if (snap == null) return const MonoLoading(rows: 1, rowHeight: 160);
        final wallet = snap;
        final quote = rules.quote(wallet.balance);
        final open = config.isRedemptionOpen(now);
        final canRedeem = open && wallet.balance >= rules.effectiveMinimum && quote.amount > 0;
        return AppSurface(
          radius: AppRadius.xl,
          shadowLevel: 1,
          padding: const EdgeInsets.all(AppSpacing.xl),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(loc.orbsWalletBalance.toUpperCase(), style: AppTypography.overline),
              const SizedBox(height: AppSpacing.xs),
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  AppIcon(AppIcons.diamond01, size: AppIconSize.lg, color: AppTokens.accent),
                  const SizedBox(width: AppSpacing.sm),
                  Flexible(
                    child: Text(
                      MonoFormat.orbs(wallet.balance, locale),
                      style: AppTypography.display,
                    ),
                  ),
                ],
              ),
              if (rules.rateAmount > 0) ...[
                const SizedBox(height: 2),
                Text(
                  loc.orbsWorthAbout(MonoFormat.money(quote.amount, quote.currency, locale)),
                  style: AppTypography.bodySub,
                ),
              ],
              const SizedBox(height: AppSpacing.lg),
              ValueListenableBuilder<List<ReferralRecord>?>(
                valueListenable: _referrals,
                builder: (context, rs, _) {
                  final underReview = (rs ?? const <ReferralRecord>[])
                      .where((r) => r.status.awaiting)
                      .fold<int>(0, (sum, r) => sum + r.orbs);
                  return Row(
                    children: [
                      Expanded(
                        child: MonoStat(
                          icon: AppIcons.hourglass,
                          value: MonoFormat.orbs(underReview, locale),
                          label: loc.orbsWalletPending,
                        ),
                      ),
                      Expanded(
                        child: MonoStat(
                          icon: AppIcons.squareLock02,
                          value: MonoFormat.orbs(wallet.locked, locale),
                          label: loc.orbsWalletLocked,
                        ),
                      ),
                    ],
                  );
                },
              ),
              const SizedBox(height: AppSpacing.md),
              MonoStat(
                icon: AppIcons.chartIncrease,
                value: MonoFormat.orbs(wallet.lifetimeEarned, locale),
                label: loc.orbsWalletEarned,
              ),
              const SizedBox(height: AppSpacing.lg),
              AppButton.primary(
                label: loc.orbsRedeemTitle,
                icon: AppIcons.moneyExchange03,
                expand: true,
                onPressed: canRedeem
                    ? () => AndroidRoutes.push(context, AndroidRedemptionPage(balance: wallet.balance))
                    : null,
              ),
              const SizedBox(height: AppSpacing.sm),
              Text(
                open
                    ? [
                        loc.orbsRedeemMin(MonoFormat.orbs(rules.effectiveMinimum, locale)),
                        if (rules.rateAmount > 0)
                          loc.orbsRedeemRate(
                            MonoFormat.orbs(rules.rateOrbs, locale),
                            MonoFormat.money(rules.rateAmount, rules.currency, locale),
                          ),
                      ].join(' · ')
                    : loc.orbsRedeemClosed,
                style: AppTypography.caption,
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _codeCard(AppLocalizations loc, ReferralEventConfig config) {
    final code = _code;
    return ValueListenableBuilder<ReferralProfile?>(
      valueListenable: _profile,
      builder: (context, snap, _) {
        if (snap == null && _profile.error != null) {
          return MonoEmpty(icon: AppIcons.alert02, text: MonoStatus.error(loc, _profile.error!));
        }
        final stored = snap?.code ?? '';
        final shown = (code ?? '').isNotEmpty ? code! : stored;
        return AppSurface(
          radius: AppRadius.lg,
          padding: const EdgeInsets.all(AppSpacing.lg),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (shown.isEmpty)
                AppButton.secondary(
                  label: loc.orbsGetCode,
                  icon: AppIcons.ticket01,
                  loading: _codeLoading,
                  expand: true,
                  onPressed: _codeLoading ? null : () => _loadCode(loc),
                )
              else ...[
                Container(
                  padding: const EdgeInsets.symmetric(vertical: AppSpacing.md),
                  decoration: BoxDecoration(
                    color: AppTokens.layerAlt,
                    borderRadius: BorderRadius.circular(AppRadius.md),
                    border: Border.all(color: AppTokens.stroke),
                  ),
                  child: SelectableText(
                    shown,
                    textAlign: TextAlign.center,
                    style: AppTypography.title.copyWith(letterSpacing: 4),
                  ),
                ),
                const SizedBox(height: AppSpacing.md),
                Row(
                  children: [
                    Expanded(
                      child: AppButton.secondary(
                        label: loc.orbsCopy,
                        icon: AppIcons.copy01,
                        onPressed: () async {
                          await Clipboard.setData(ClipboardData(text: shown));
                          if (mounted) {
                            AppNotification.success(loc.accountCopied);
                          }
                        },
                      ),
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    Expanded(
                      child: AppButton.primary(
                        label: loc.orbsShare,
                        icon: AppIcons.share08,
                        onPressed: () => _shareCode(config, shown),
                      ),
                    ),
                  ],
                ),
                if (stored.isNotEmpty && code == null && !_codeLoading)
                  Padding(
                    padding: const EdgeInsets.only(top: AppSpacing.sm),
                    child: GestureDetector(
                      onTap: () => _loadCode(loc),
                      child: Text(loc.orbsCheckEligibility,
                          textAlign: TextAlign.center,
                          style: AppTypography.caption.copyWith(color: AppTokens.accent)),
                    ),
                  ),
              ],
              if (_codeError != null || !_codeEligible) ...[
                const SizedBox(height: AppSpacing.sm),
                Text(
                  _codeError ?? loc.orbsIneligible,
                  textAlign: TextAlign.center,
                  style: AppTypography.caption.copyWith(color: AppTokens.warning),
                ),
              ],
            ],
          ),
        );
      },
    );
  }

  Widget _claimSection(AppLocalizations loc, ReferralEventConfig config, DateTime now) {
    return ValueListenableBuilder<ReferralProfile?>(
      valueListenable: _profile,
      builder: (context, snap, _) {
        final profile = snap;
        if (profile == null) return const SizedBox.shrink();
        if (profile.referredBy.isNotEmpty) {
          return Padding(
            padding: const EdgeInsets.only(top: AppSpacing.md),
            child: Row(
              children: [
                AppIcon(AppIcons.checkmarkCircle02, size: AppIconSize.sm, color: AppTokens.success),
                const SizedBox(width: 6),
                Expanded(child: Text(loc.orbsReferredBy, style: AppTypography.caption)),
              ],
            ),
          );
        }
        if (!config.canClaim(now, SocialService.instance.accountCreatedAt)) {
          return const SizedBox.shrink();
        }
        return MonoSection(
          title: loc.orbsHaveCode,
          child: AppSurface(
            radius: AppRadius.lg,
            padding: const EdgeInsets.all(AppSpacing.lg),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(loc.orbsHaveCodeBody(config.claimWindowHours), style: AppTypography.bodySub),
                const SizedBox(height: AppSpacing.md),
                AppTextField(
                  controller: _claimCtrl,
                  hint: loc.orbsEnterCode,
                  prefixIcon: AppIcons.ticket01,
                  enabled: !_claiming,
                  textInputAction: TextInputAction.done,
                  onSubmitted: (_) => _claim(loc),
                ),
                const SizedBox(height: AppSpacing.md),
                AppButton.primary(
                  label: loc.orbsClaim,
                  loading: _claiming,
                  expand: true,
                  onPressed: _claiming ? null : () => _claim(loc),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  String _actionLabel(AppLocalizations loc, RewardRule rule) {
    if (rule.action == ReferralEventConfig.signupAction) return loc.orbsRewardSignup;
    final base = loc.orbsRewardAction(MonoFormat.humanize(rule.action));
    return rule.minReferredAccountAgeDays > 0
        ? '$base · ${loc.orbsRewardAfterDays(rule.minReferredAccountAgeDays)}'
        : base;
  }

  Widget _rewardsCard(AppLocalizations loc, ReferralEventConfig config) {
    final rules = config.activeRewards;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        MonoGroup(
          children: rules
              .map((rule) => MonoRow(
                    title: _actionLabel(loc, rule),
                    trailing: MonoPill(
                      label: loc.orbsRewardValue(MonoFormat.orbs(rule.orbs, loc.localeName)),
                      tone: MonoTone.accent,
                    ),
                  ))
              .toList(),
        ),
        if (config.holdHours > 0)
          Padding(
            padding: const EdgeInsets.fromLTRB(4, AppSpacing.sm, 4, 0),
            child: Text(loc.orbsHoldNote(config.holdHours), style: AppTypography.caption),
          ),
      ],
    );
  }

  Widget _referralList(AppLocalizations loc) {
    return ValueListenableBuilder<List<ReferralRecord>?>(
      valueListenable: _referrals,
      builder: (context, snap, _) {
        if (snap == null) {
          if (_referrals.error != null) return MonoEmpty(icon: AppIcons.alert02, text: MonoStatus.error(loc, _referrals.error!));
          return const MonoLoading(rows: 2, rowHeight: 56);
        }
        final items = snap.take(20).toList();
        final approved = snap.where((r) => r.action == ReferralEventConfig.signupAction && r.status == ReferralStatus.approved).length;
        final pending = snap.where((r) => r.action == ReferralEventConfig.signupAction &&
            (r.status == ReferralStatus.pending || r.status == ReferralStatus.flagged)).length;
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          ValueListenableBuilder<ReferralProfile?>(
            valueListenable: _profile,
            builder: (context, profile, _) => Text(
              'Berhasil: $approved  ·  Menunggu: $pending  ·  Reward: ${profile?.orbsEarned ?? 0} Orbs',
              style: AppTypography.caption,
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          if (items.isEmpty)
            MonoEmpty(icon: AppIcons.userAdd01, text: loc.orbsReferralsEmpty)
          else MonoGroup(children: items.map((r) {
            final (label, tone) = MonoStatus.referral(loc, r.status);
            final action = r.action == ReferralEventConfig.signupAction
                ? loc.orbsRewardSignup
                : MonoFormat.humanize(r.action);
            return MonoRow(
              title: '$action · ${loc.orbsRewardValue(MonoFormat.orbs(r.orbs, loc.localeName))}',
              subtitle: MonoFormat.dateTime(r.createdAt, loc.localeName),
              trailing: MonoPill(label: label, tone: tone),
            );
          }).toList()),
        ]);
      },
    );
  }

  Widget _ledgerPreview(AppLocalizations loc) {
    return ValueListenableBuilder<List<LedgerEntry>?>(
      valueListenable: _ledger,
      builder: (context, snap, _) {
        if (snap == null && _ledger.error != null) {
          return MonoEmpty(icon: AppIcons.alert02, text: MonoStatus.error(loc, _ledger.error!));
        }
        if (snap == null) return const MonoLoading(rows: 2, rowHeight: 56);
        if (snap.isEmpty) {
          return MonoEmpty(icon: AppIcons.invoice01, text: loc.orbsLedgerEmpty);
        }
        return MonoGroup(children: snap.map((e) => LedgerEntryRow(entry: e)).toList());
      },
    );
  }

  Widget _redemptionPreview(AppLocalizations loc) {
    return ValueListenableBuilder<List<RedemptionRecord>?>(
      valueListenable: _redemptions,
      builder: (context, snap, _) {
        if (snap == null && _redemptions.error != null) {
          return MonoEmpty(icon: AppIcons.alert02, text: MonoStatus.error(loc, _redemptions.error!));
        }
        if (snap == null) return const MonoLoading(rows: 1, rowHeight: 56);
        if (snap.isEmpty) {
          return MonoEmpty(icon: AppIcons.moneyExchange03, text: loc.orbsRedemptionsEmpty);
        }
        return MonoGroup(
          children: snap.map((r) => RedemptionRow(record: r)).toList(),
        );
      },
    );
  }
}
