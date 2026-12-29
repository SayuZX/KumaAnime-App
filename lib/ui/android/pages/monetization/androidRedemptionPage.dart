import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/core/monetization/referralModels.dart';
import 'package:kumaanime/core/monetization/referralService.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/monetization/billingWidgets.dart';
import 'package:kumaanime/ui/android/pages/monetization/monetizationWidgets.dart';

class AndroidRedemptionPage extends StatefulWidget {
  final int balance;

  const AndroidRedemptionPage({super.key, required this.balance});

  @override
  State<AndroidRedemptionPage> createState() => _AndroidRedemptionPageState();
}

class _AndroidRedemptionPageState extends State<AndroidRedemptionPage> {
  final TextEditingController _nameCtrl = TextEditingController();
  final TextEditingController _numberCtrl = TextEditingController();
  int _orbs = 0;
  String? _methodId;
  bool _submitting = false;

  @override
  void dispose() {
    _nameCtrl.dispose();
    _numberCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit(AppLocalizations loc, ReferralEventConfig config, PayoutMethod method) async {
    final rules = config.redemption;
    final quote = rules.quote(_orbs);
    final locale = loc.localeName;
    final ok = await AppDialog.confirm(
      context,
      title: loc.redeemConfirmTitle(MonoFormat.orbs(quote.orbs, locale)),
      body: loc.redeemConfirmBody(
        MonoFormat.money(quote.amount, quote.currency, locale),
        method.label,
      ),
      confirmLabel: loc.redeemSubmit,
    );
    if (!ok || !mounted) return;
    setState(() => _submitting = true);
    try {
      await ReferralService.instance.requestRedemption(
        orbs: quote.orbs,
        methodId: method.id,
        accountName: _nameCtrl.text.trim(),
        accountNumber: _numberCtrl.text.trim(),
      );
      if (!mounted) return;
      AppNotification.success(loc.redeemSubmitted);
      Navigator.of(context).pop(true);
    } catch (err) {
      if (mounted) AppNotification.error(MonoStatus.error(loc, err));
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    return BillingFrame(
      title: loc.orbsRedeemTitle,
      scrollableChild: true,
      child: ValueListenableBuilder<ReferralEventConfig>(
        valueListenable: ReferralService.instance.config,
        builder: (context, config, _) => ListView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          padding: const EdgeInsets.symmetric(vertical: AppSpacing.md),
          children: config.isRedemptionOpen(DateTime.now()) ? _form(loc, config)
              : [MonoEmpty(icon: AppIcons.calendarRemove01, text: loc.orbsRedeemClosed)],
        ),
      ),
    );
  }

  List<Widget> _form(AppLocalizations loc, ReferralEventConfig config) {
    final rules = config.redemption;
    final locale = loc.localeName;
    final step = rules.rateOrbs;
    final min = rules.effectiveMinimum;
    final max = rules.quote(widget.balance).orbs;
    if (max < min || rules.methods.isEmpty) {
      return [
        MonoEmpty(
          icon: AppIcons.diamond01,
          text: loc.redeemNotEnough(MonoFormat.orbs(min, locale)),
        ),
      ];
    }
    if (_orbs < min || _orbs > max) _orbs = max;
    _methodId ??= rules.methods.first.id;
    final method = rules.methods.firstWhere((m) => m.id == _methodId, orElse: () => rules.methods.first);
    final quote = rules.quote(_orbs);
    final divisions = (max - min) ~/ step;
    final numberValid = method.accepts(_numberCtrl.text);
    final nameValid = _nameCtrl.text.trim().length >= 2;

    return [
      AppSurface(
        radius: AppRadius.xl,
        shadowLevel: 1,
        padding: const EdgeInsets.all(AppSpacing.xl),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(loc.redeemEstimate.toUpperCase(), style: AppTypography.overline),
            const SizedBox(height: AppSpacing.xs),
            Text(MonoFormat.money(quote.amount, quote.currency, locale), style: AppTypography.display),
            const SizedBox(height: 2),
            Text(
              '${loc.orbsAmount(MonoFormat.orbs(quote.orbs, locale))} · ${loc.orbsRedeemRate(MonoFormat.orbs(rules.rateOrbs, locale), MonoFormat.money(rules.rateAmount, rules.currency, locale))}',
              style: AppTypography.bodySub,
            ),
          ],
        ),
      ),
      MonoSection(
        title: loc.redeemAmountOrbs,
        child: AppSurface(
          radius: AppRadius.lg,
          padding: EdgeInsets.zero,
          child: divisions > 0
              ? FluentSliderTile(
                  icon: AppIcons.diamond01,
                  title: MonoFormat.orbs(_orbs, locale),
                  valueLabel: loc.orbsWalletBalanceOf(MonoFormat.orbs(widget.balance, locale)),
                  value: _orbs.toDouble(),
                  min: min.toDouble(),
                  max: max.toDouble(),
                  divisions: divisions,
                  onChanged: (v) {
                    final snapped = min + ((v - min) / step).round() * step;
                    setState(() => _orbs = snapped.clamp(min, max));
                  },
                )
              : MonoRow(
                  title: MonoFormat.orbs(_orbs, locale),
                  subtitle: loc.orbsWalletBalanceOf(MonoFormat.orbs(widget.balance, locale)),
                ),
        ),
      ),
      MonoSection(
        title: loc.redeemMethod,
        child: Wrap(
          spacing: 8,
          runSpacing: 8,
          children: rules.methods
              .map((m) => FluentChip(
                    label: m.label,
                    selected: m.id == method.id,
                    onTap: _submitting ? null : () => setState(() => _methodId = m.id),
                  ))
              .toList(),
        ),
      ),
      MonoSection(
        title: loc.redeemPayoutDetails,
        child: AppSurface(
          radius: AppRadius.lg,
          padding: const EdgeInsets.all(AppSpacing.lg),
          child: Column(
            children: [
              AppTextField(
                controller: _nameCtrl,
                label: loc.redeemAccountName,
                hint: loc.redeemAccountName,
                prefixIcon: AppIcons.userCircle,
                enabled: !_submitting,
                maxLength: 80,
                textInputAction: TextInputAction.next,
                onChanged: (_) => setState(() {}),
              ),
              const SizedBox(height: AppSpacing.md),
              AppTextField(
                controller: _numberCtrl,
                label: method.accountLabel.isNotEmpty ? method.accountLabel : loc.redeemAccountNumber,
                hint: method.accountLabel.isNotEmpty ? method.accountLabel : loc.redeemAccountNumber,
                prefixIcon: AppIcons.creditCard,
                enabled: !_submitting,
                maxLength: 40,
                textInputAction: TextInputAction.done,
                errorText: _numberCtrl.text.isNotEmpty && !numberValid ? loc.redeemInvalidNumber : null,
                onChanged: (_) => setState(() {}),
              ),
            ],
          ),
        ),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(4, AppSpacing.md, 4, 0),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AppIcon(AppIcons.securityCheck, size: AppIconSize.sm, color: AppTokens.textSub),
            const SizedBox(width: 6),
            Expanded(child: Text(loc.redeemReviewNote, style: AppTypography.caption)),
          ],
        ),
      ),
      const SizedBox(height: AppSpacing.xl),
      AppButton.primary(
        label: loc.redeemSubmit,
        icon: AppIcons.moneyExchange03,
        loading: _submitting,
        expand: true,
        onPressed: _submitting || !numberValid || !nameValid || quote.amount <= 0
            ? null
            : () => _submit(loc, config, method),
      ),
    ];
  }
}
