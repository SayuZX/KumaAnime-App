import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:intl/intl.dart';
import 'package:kumaanime/core/monetization/monetizationBackend.dart';
import 'package:kumaanime/core/monetization/referralModels.dart';
import 'package:kumaanime/core/monetization/subscriptionModels.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';

class LiveValue<T> extends ValueNotifier<T?> {
  StreamSubscription<T>? _sub;
  Object? error;

  LiveValue(Stream<T> stream) : super(null) {
    _sub = stream.listen((v) {
      error = null;
      value = v;
    }, onError: (Object err) {
      error = err;
      notifyListeners();
    });
  }

  @override
  void dispose() {
    _sub?.cancel();
    _sub = null;
    super.dispose();
  }
}

enum MonoTone { neutral, accent, success, warning, danger }

class MonoFormat {
  static String money(int amount, String currency, String locale) {
    final symbol = currency.toUpperCase() == 'IDR' ? 'Rp' : currency.toUpperCase();
    return NumberFormat.currency(locale: locale, symbol: '$symbol ', decimalDigits: 0)
        .format(amount);
  }

  static String orbs(int value, String locale) =>
      NumberFormat.decimalPattern(locale).format(value);

  static String date(DateTime? value, String locale) =>
      value == null ? '-' : DateFormat.yMMMd(locale).format(value.toLocal());

  static String dateTime(DateTime? value, String locale) => value == null
      ? '-'
      : DateFormat.yMMMd(locale).add_Hm().format(value.toLocal());

  static String humanize(String code) {
    final text = code.replaceAll('_', ' ').trim();
    return text.isEmpty ? text : '${text[0].toUpperCase()}${text.substring(1)}';
  }
}

class MonoStatus {
  static (String, MonoTone) referral(AppLocalizations loc, ReferralStatus s) {
    switch (s) {
      case ReferralStatus.pending:
        return (loc.monStatusHeld, MonoTone.neutral);
      case ReferralStatus.flagged:
        return (loc.monStatusUnderReview, MonoTone.warning);
      case ReferralStatus.approved:
        return (loc.monStatusApproved, MonoTone.success);
      case ReferralStatus.rejected:
        return (loc.monStatusRejected, MonoTone.danger);
      case ReferralStatus.unknown:
        return ('-', MonoTone.neutral);
    }
  }

  static (String, MonoTone) redemption(AppLocalizations loc, RedemptionStatus s) {
    switch (s) {
      case RedemptionStatus.pendingReview:
        return (loc.monStatusAwaitingReview, MonoTone.warning);
      case RedemptionStatus.approved:
        return (loc.monStatusApproved, MonoTone.accent);
      case RedemptionStatus.rejected:
        return (loc.monStatusRejected, MonoTone.danger);
      case RedemptionStatus.paid:
        return (loc.monStatusPaid, MonoTone.success);
      case RedemptionStatus.cancelled:
        return (loc.monStatusCancelled, MonoTone.neutral);
      case RedemptionStatus.unknown:
        return ('-', MonoTone.neutral);
    }
  }

  static (String, MonoTone) payment(AppLocalizations loc, PaymentStatus s) {
    switch (s) {
      case PaymentStatus.pending:
        return (loc.monStatusWaitingPayment, MonoTone.warning);
      case PaymentStatus.paid:
        return (loc.monStatusPaid, MonoTone.success);
      case PaymentStatus.failed:
        return (loc.monStatusFailed, MonoTone.danger);
      case PaymentStatus.expired:
        return (loc.monStatusExpired, MonoTone.neutral);
      case PaymentStatus.cancelled:
        return (loc.monStatusCancelled, MonoTone.neutral);
      case PaymentStatus.refunded:
        return (loc.monStatusRefunded, MonoTone.neutral);
      case PaymentStatus.unknown:
        return ('-', MonoTone.neutral);
    }
  }

  static String ledgerKind(AppLocalizations loc, LedgerKind kind) {
    switch (kind) {
      case LedgerKind.referralReward:
        return loc.monLedgerReferralReward;
      case LedgerKind.referredBonus:
        return loc.monLedgerReferredBonus;
      case LedgerKind.redemptionHold:
        return loc.monLedgerRedemptionHold;
      case LedgerKind.redemptionRelease:
        return loc.monLedgerRedemptionRelease;
      case LedgerKind.redemptionPaid:
        return loc.monLedgerRedemptionPaid;
      case LedgerKind.adminAdjustment:
      case LedgerKind.unknown:
        return loc.monLedgerAdjustment;
    }
  }

  static String error(AppLocalizations loc, Object error) {
    final reason = error is MonetizationException ? error.reason : '';
    final code = error is MonetizationException ? error.code : '';
    return reasonText(loc, reason.isNotEmpty ? reason : code);
  }

  static String reasonText(AppLocalizations loc, String? reason) {
    switch (reason) {
      case 'invalid_code':
      case 'unknown_code':
        return loc.monErrInvalidCode;
      case 'already_referred':
        return loc.monErrAlreadyReferred;
      case 'self_referral':
        return loc.monErrSelfReferral;
      case 'claim_window_expired':
      case 'referred_older_than_referrer':
        return loc.monErrClaimWindow;
      case 'event_inactive':
      case 'action_not_rewarded':
        return loc.monErrEventInactive;
      case 'too_many_attempts':
        return loc.monErrTooManyAttempts;
      case 'same_device_as_referrer':
      case 'device_claim_limit':
        return loc.monErrDevice;
      case 'rate_limit_daily':
      case 'rate_limit_weekly':
        return loc.monErrRateLimit;
      case 'referred_anonymous':
      case 'account_required':
      case 'sign_in_required':
      case 'unauthenticated':
        return loc.monErrAccountRequired;
      case 'insufficient_balance':
        return loc.epNotEnoughOrbs;
      case 'open_request_exists':
        return loc.monErrOpenRequest;
      case 'monthly_limit':
        return loc.monErrMonthlyLimit;
      case 'account_too_new':
      case 'referrer_account_too_new':
        return loc.monErrAccountTooNew;
      case 'redemption_closed':
        return loc.orbsRedeemClosed;
      case 'invalid_account_number':
        return loc.redeemInvalidNumber;
      case 'invalid_account_name':
        return loc.monErrAccountName;
      case 'below_minimum':
      case 'amount_not_multiple_of_rate':
      case 'invalid_amount':
        return loc.monErrAmount;
      case 'feature_disabled':
      case 'permission-denied':
        return loc.monErrNotAvailable;
      case 'referrer_blocked':
      case 'referred_blocked':
      case 'referrer_denied':
      case 'referrer_not_allowlisted':
      case 'referrer_role_excluded':
      case 'referrer_role_not_eligible':
      case 'referrer_email_unverified':
      case 'referrer_anonymous':
        return loc.orbsIneligible;
      case 'gateway_unavailable':
        return loc.subGatewayMissing;
      default:
        return loc.monErrGeneric;
    }
  }
}

class MonoPill extends StatelessWidget {
  final String label;
  final MonoTone tone;

  const MonoPill({super.key, required this.label, this.tone = MonoTone.neutral});

  @override
  Widget build(BuildContext context) {
    final palette = context.appColors;
    final (fg, bg) = switch (tone) {
      MonoTone.accent => (palette.accent, palette.accentSoft),
      MonoTone.success => (palette.success, palette.successSoft),
      MonoTone.warning => (palette.warning, palette.warningSoft),
      MonoTone.danger => (palette.danger, palette.dangerSoft),
      MonoTone.neutral => (palette.textSub, palette.layerAlt),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: Color.alphaBlend(bg, palette.layer),
        borderRadius: BorderRadius.circular(AppRadius.sm),
      ),
      child: Text(
        label,
        style: palette.typography.caption.copyWith(color: fg, fontWeight: FontWeight.w700),
      ),
    );
  }
}

class MonoStat extends StatelessWidget {
  final String label;
  final String value;
  final Object icon;

  const MonoStat({super.key, required this.label, required this.value, required this.icon});

  @override
  Widget build(BuildContext context) {
    final palette = context.appColors;
    return Row(
      children: [
        AppIcon(icon, size: AppIconSize.md, color: palette.accent),
        const SizedBox(width: AppSpacing.md),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(value,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: palette.typography.subtitle.copyWith(
                    fontFeatures: const [FontFeature.tabularFigures()],
                  )),
              Text(label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: palette.typography.caption),
            ],
          ),
        ),
      ],
    );
  }
}

class MonoEmpty extends StatelessWidget {
  final Object icon;
  final String text;

  const MonoEmpty({super.key, required this.icon, required this.text});

  @override
  Widget build(BuildContext context) {
    final palette = context.appColors;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          AppIcon(icon, size: AppIconSize.xl, color: palette.accent),
          const SizedBox(height: AppSpacing.sm),
          Text(text, textAlign: TextAlign.center, style: palette.typography.bodySub),
        ],
      ),
    );
  }
}

class MonoSection extends StatelessWidget {
  final String title;
  final String? actionLabel;
  final VoidCallback? onAction;
  final Widget child;

  const MonoSection({
    super.key,
    required this.title,
    required this.child,
    this.actionLabel,
    this.onAction,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: AppSpacing.xl),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          FluentSectionHeader(
            title: title,
            actionLabel: actionLabel,
            onAction: onAction,
            padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
          ),
          child,
        ],
      ),
    );
  }
}

class MonoActivityList<T> extends StatelessWidget {
  const MonoActivityList({super.key, required this.stream, required this.emptyIcon,
    required this.emptyLabel, required this.row});

  final Stream<List<T>> stream;
  final Object emptyIcon;
  final String emptyLabel;
  final Widget Function(T) row;

  @override
  Widget build(BuildContext context) => StreamBuilder<List<T>>(
    stream: stream,
    builder: (context, snap) {
      if (snap.hasError) {
        return SliverToBoxAdapter(child: MonoEmpty(icon: AppIcons.alert02,
            text: MonoStatus.error(AppLocalizations.of(context), snap.error!)));
      }
      final records = snap.data;
      if (records == null) {
        return const SliverToBoxAdapter(child: MonoLoading(rows: 4, rowHeight: 76));
      }
      if (records.isEmpty) {
        return SliverToBoxAdapter(child: MonoEmpty(icon: emptyIcon, text: emptyLabel));
      }
      return SliverList.builder(
        itemCount: records.length,
        itemBuilder: (context, index) {
          final card = AppSurface(
            margin: const EdgeInsets.only(bottom: AppSpacing.sm),
            child: row(records[index]),
          );
          return index < 4 ? AppEntrance(index: index, child: card) : card;
        },
      );
    },
  );
}

class MonoGroup extends StatelessWidget {
  final List<Widget> children;

  const MonoGroup({super.key, required this.children});

  @override
  Widget build(BuildContext context) {
    final items = <Widget>[];
    for (var i = 0; i < children.length; i++) {
      if (i > 0) {
        items.add(Divider(height: 1, thickness: 1, indent: 16, color: context.appColors.stroke));
      }
      items.add(children[i]);
    }
    return AppSurface(
      radius: AppRadius.lg,
      padding: EdgeInsets.zero,
      child: Column(mainAxisSize: MainAxisSize.min, children: items),
    );
  }
}

class MonoRow extends StatelessWidget {
  final String title;
  final String? subtitle;
  final Widget? trailing;
  final VoidCallback? onTap;

  const MonoRow({super.key, required this.title, this.subtitle, this.trailing, this.onTap});

  @override
  Widget build(BuildContext context) {
    final palette = context.appColors;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 56),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: LayoutBuilder(builder: (context, constraints) {
            final stack = trailing != null && (constraints.maxWidth < 320 ||
                MediaQuery.textScalerOf(context).scale(15) > 20);
            return Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(title, style: palette.typography.bodyStrong),
                      if (subtitle != null && subtitle!.isNotEmpty) ...[
                        const SizedBox(height: AppSpacing.xs),
                        Text(subtitle!, style: palette.typography.bodySub),
                      ],
                      if (stack) ...[
                        const SizedBox(height: AppSpacing.sm),
                        trailing!,
                      ],
                    ],
                  ),
                ),
                if (trailing != null && !stack) ...[
                  const SizedBox(width: AppSpacing.md),
                  ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: constraints.maxWidth * 0.45),
                    child: trailing,
                  ),
                ],
                if (onTap != null) ...[
                  const SizedBox(width: AppSpacing.sm),
                  AppIcon(AppIcons.arrowRight01,
                      size: AppIconSize.sm, color: palette.textSub),
                ],
              ],
            );
          }),
        ),
      ),
    );
  }
}

class MonoLoading extends StatelessWidget {
  final int rows;
  final double rowHeight;

  const MonoLoading({super.key, this.rows = 3, this.rowHeight = 64});

  @override
  Widget build(BuildContext context) {
    return KumaShimmer(
      enabled: !AppAnimations.reduce && !MediaQuery.disableAnimationsOf(context),
      child: Column(
        children: [
          for (var i = 0; i < rows; i++)
            ShimmerBox(
              height: rowHeight,
              radius: AppRadius.lg,
              margin: EdgeInsets.only(bottom: i == rows - 1 ? 0 : AppSpacing.sm),
            ),
        ],
      ),
    );
  }
}
