import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/core/monetization/adminReviewService.dart';
import 'package:kumaanime/core/monetization/referralModels.dart';
import 'package:kumaanime/features/requests/requests.dart' show AndroidRequestsPage;
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/monetization/billingWidgets.dart';
import 'package:kumaanime/ui/android/pages/monetization/monetizationWidgets.dart';

enum _AdminTab { referrals, redemptions }

class AndroidOrbsAdminPage extends StatefulWidget {
  const AndroidOrbsAdminPage({super.key});

  @override
  State<AndroidOrbsAdminPage> createState() => _AndroidOrbsAdminPageState();
}

class _AndroidOrbsAdminPageState extends State<AndroidOrbsAdminPage> {
  final AdminReviewService _service = AdminReviewService.instance;
  _AdminTab _tab = _AdminTab.referrals;
  ReferralStatus _referralFilter = ReferralStatus.flagged;
  RedemptionStatus _redemptionFilter = RedemptionStatus.pendingReview;
  bool? _allowed;

  @override
  void initState() {
    super.initState();
    _service.isAdmin().then((v) {
      if (mounted) setState(() => _allowed = v);
    });
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    return BillingFrame(
      title: loc.orbsAdminReview,
      scrollableChild: true,
      child: CustomScrollView(
        slivers: [
          if (_allowed == null)
            const SliverToBoxAdapter(
              child: Padding(padding: EdgeInsets.all(20), child: MonoLoading()),
            )
          else if (_allowed == false)
            SliverPadding(
              padding: const EdgeInsets.all(20),
              sliver: SliverToBoxAdapter(
                child: MonoEmpty(icon: AppIcons.shieldUser, text: loc.adminNotAllowed),
              ),
            )
          else ...[
            SliverToBoxAdapter(
              child: FluentNavTile(
                icon: AppIcons.fileAdd,
                title: loc.reqTitle,
                onTap: () => Navigator.of(context).push<void>(MaterialPageRoute(
                  builder: (_) => const AndroidRequestsPage(review: true),
                )),
              ),
            ),
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.only(top: 4, bottom: 12),
                child: FluentSegmented<_AdminTab>(
                  margin: EdgeInsets.zero,
                  values: _AdminTab.values,
                  selected: _tab,
                  labelOf: (t) => t == _AdminTab.referrals ? loc.orbsReferrals : loc.orbsRedemptions,
                  onChanged: (t) => setState(() => _tab = t),
                ),
              ),
            ),
            SliverToBoxAdapter(child: _filters(loc)),
            SliverPadding(
              padding: const EdgeInsets.symmetric(vertical: AppSpacing.md),
              sliver: _tab == _AdminTab.referrals ? _referrals(loc) : _redemptions(loc),
            ),
          ],
        ],
      ),
    );
  }

  Widget _filters(AppLocalizations loc) {
    final chips = _tab == _AdminTab.referrals
        ? [ReferralStatus.flagged, ReferralStatus.pending, ReferralStatus.approved, ReferralStatus.rejected]
            .map((s) => FluentChip(
                  label: MonoStatus.referral(loc, s).$1,
                  selected: _referralFilter == s,
                  onTap: () => setState(() => _referralFilter = s),
                ))
            .toList()
        : [
            RedemptionStatus.pendingReview,
            RedemptionStatus.approved,
            RedemptionStatus.paid,
            RedemptionStatus.rejected,
            RedemptionStatus.cancelled,
          ]
            .map((s) => FluentChip(
                  label: MonoStatus.redemption(loc, s).$1,
                  selected: _redemptionFilter == s,
                  onTap: () => setState(() => _redemptionFilter = s),
                ))
            .toList();
    return SizedBox(
      height: kMinInteractiveDimension + MediaQuery.textScalerOf(context).scale(14) - 14,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: EdgeInsets.zero,
        itemCount: chips.length,
        separatorBuilder: (_, __) => const SizedBox(width: 8),
        itemBuilder: (_, i) => chips[i],
      ),
    );
  }

  Widget _referrals(AppLocalizations loc) {
    final locale = loc.localeName;
    return MonoActivityList<ReferralRecord>(
      key: ValueKey(_referralFilter),
      stream: _service.watchReferrals(_referralFilter),
      emptyIcon: AppIcons.task01,
      emptyLabel: loc.adminEmpty,
      row: (r) {
            final (label, tone) = MonoStatus.referral(loc, r.status);
            return MonoRow(
              title: '${r.code} · ${MonoFormat.humanize(r.action)} · ${loc.orbsRewardValue(MonoFormat.orbs(r.orbs, locale))}',
              subtitle: [
                MonoFormat.dateTime(r.createdAt, locale),
                if (r.flags.isNotEmpty) r.flags.map(MonoFormat.humanize).join(', '),
              ].join(' · '),
              trailing: MonoPill(label: label, tone: tone),
              onTap: () => _openReferral(loc, r),
            );
      },
    );
  }

  Widget _redemptions(AppLocalizations loc) {
    final locale = loc.localeName;
    return MonoActivityList<RedemptionRecord>(
      key: ValueKey(_redemptionFilter),
      stream: _service.watchRedemptions(_redemptionFilter),
      emptyIcon: AppIcons.task01,
      emptyLabel: loc.adminEmpty,
      row: (r) {
            final (label, tone) = MonoStatus.redemption(loc, r.status);
            return MonoRow(
              title: '${MonoFormat.money(r.amount, r.currency, locale)} · ${r.methodLabel}',
              subtitle: [
                loc.orbsAmount(MonoFormat.orbs(r.orbs, locale)),
                MonoFormat.dateTime(r.createdAt, locale),
                if (r.flags.isNotEmpty) r.flags.map(MonoFormat.humanize).join(', '),
              ].join(' · '),
              trailing: MonoPill(label: label, tone: tone),
              onTap: () => _openRedemption(loc, r),
            );
      },
    );
  }

  Widget _detailRows(List<(String, String)> rows) {
    return MonoGroup(
      children: rows
          .map((row) => MonoRow(
                title: row.$1,
                trailing: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 210),
                  child: SelectableText(row.$2,
                      textAlign: TextAlign.end, style: AppTypography.bodyStrong),
                ),
              ))
          .toList(),
    );
  }

  Widget _history(AppLocalizations loc, List<StatusChange> history) {
    if (history.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FluentOverline(loc.monHistory, padding: const EdgeInsets.fromLTRB(4, 18, 4, 8)),
        MonoGroup(
          children: history.reversed
              .map((h) => MonoRow(
                    title: '${MonoFormat.humanize(h.status)} · ${h.actorType}',
                    subtitle: [
                      MonoFormat.dateTime(h.at, loc.localeName),
                      if (h.reasons.isNotEmpty) h.reasons.map(MonoFormat.humanize).join(', '),
                      if (h.note.isNotEmpty) h.note,
                    ].join(' · '),
                  ))
              .toList(),
        ),
      ],
    );
  }

  Future<void> _run(AppLocalizations loc, Future<void> Function() action) async {
    try {
      await action();
      if (!mounted) return;
      Navigator.of(context).pop();
      AppNotification.success(loc.adminDone);
    } catch (err) {
      if (mounted) AppNotification.error(MonoStatus.error(loc, err));
    }
  }

  Future<String?> _askReason(AppLocalizations loc, String title) async {
    final text = await AppDialog.input(
      context,
      title: title,
      hint: loc.adminReasonHint,
      confirmLabel: title,
      maxLines: 3,
    );
    if (text == null || text.trim().isEmpty) return null;
    return text.trim();
  }

  Future<void> _openReferral(AppLocalizations loc, ReferralRecord r) {
    final locale = loc.localeName;
    final reviewable = r.status.awaiting;
    return AppBottomSheet.show(
      context,
      title: loc.adminReferralDetail,
      titleTrailing: MonoPill(
        label: MonoStatus.referral(loc, r.status).$1,
        tone: MonoStatus.referral(loc, r.status).$2,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _detailRows([
            (loc.adminCode, r.code),
            (loc.adminAction, MonoFormat.humanize(r.action)),
            (loc.redeemAmountOrbs, MonoFormat.orbs(r.orbs, locale)),
            (loc.adminReferrer, r.referrerUid),
            (loc.adminReferred, r.referredUid),
            (loc.adminDevice, [
              if (r.deviceModel.isNotEmpty) r.deviceModel,
              if (r.devicePhysical == false) loc.adminEmulator,
            ].join(' · ').ifEmpty('-')),
            (loc.adminEligibleAt, MonoFormat.dateTime(r.eligibleAt, locale)),
            if (r.flags.isNotEmpty) (loc.adminFlags, r.flags.map(MonoFormat.humanize).join('\n')),
            if (r.reasons.isNotEmpty) (loc.adminReasons, r.reasons.map(MonoFormat.humanize).join('\n')),
            if (r.waitReason.isNotEmpty) (loc.adminWaiting, MonoFormat.humanize(r.waitReason)),
          ]),
          _history(loc, r.history),
          if (reviewable) ...[
            const SizedBox(height: AppSpacing.lg),
            AppButton.primary(
              label: loc.adminApprove,
              icon: AppIcons.checkmarkCircle02,
              expand: true,
              onPressed: () => _run(loc, () => _service.reviewReferral(r.id, approve: true)),
            ),
            const SizedBox(height: AppSpacing.sm),
            AppButton.secondary(
              label: loc.adminReject,
              icon: AppIcons.cancelCircle,
              expand: true,
              onPressed: () async {
                final reason = await _askReason(loc, loc.adminReject);
                if (reason == null) return;
                await _run(loc, () => _service.reviewReferral(r.id, approve: false, reason: reason));
              },
            ),
            const SizedBox(height: AppSpacing.sm),
            AppButton.subtleDanger(
              label: loc.adminRejectBlock,
              expand: true,
              onPressed: () async {
                final reason = await _askReason(loc, loc.adminRejectBlock);
                if (reason == null) return;
                await _run(
                    loc,
                    () => _service.reviewReferral(r.id,
                        approve: false, reason: reason, blockReferrer: true));
              },
            ),
          ],
        ],
      ),
    );
  }

  Future<void> _openRedemption(AppLocalizations loc, RedemptionRecord r) {
    final locale = loc.localeName;
    return AppBottomSheet.show(
      context,
      title: loc.orbsRedemptionDetail,
      titleTrailing: MonoPill(
        label: MonoStatus.redemption(loc, r.status).$1,
        tone: MonoStatus.redemption(loc, r.status).$2,
      ),
      child: _AdminRedemptionSheet(
        record: r,
        locale: locale,
        detailRows: _detailRows,
        history: (h) => _history(loc, h),
        run: (action) => _run(loc, action),
        askReason: (title) => _askReason(loc, title),
      ),
    );
  }
}

class _AdminRedemptionSheet extends StatefulWidget {
  final RedemptionRecord record;
  final String locale;
  final Widget Function(List<(String, String)>) detailRows;
  final Widget Function(List<StatusChange>) history;
  final Future<void> Function(Future<void> Function()) run;
  final Future<String?> Function(String) askReason;

  const _AdminRedemptionSheet({
    required this.record,
    required this.locale,
    required this.detailRows,
    required this.history,
    required this.run,
    required this.askReason,
  });

  @override
  State<_AdminRedemptionSheet> createState() => _AdminRedemptionSheetState();
}

class _AdminRedemptionSheetState extends State<_AdminRedemptionSheet> {
  PayoutDetails? _payout;
  bool _revealing = false;

  Future<void> _reveal(AppLocalizations loc) async {
    setState(() => _revealing = true);
    try {
      final details = await AdminReviewService.instance.revealPayout(widget.record.id);
      if (mounted) setState(() => _payout = details);
    } catch (err) {
      if (mounted) AppNotification.error(MonoStatus.error(loc, err));
    } finally {
      if (mounted) setState(() => _revealing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.appColors;
    final loc = AppLocalizations.of(context);
    final r = widget.record;
    final locale = widget.locale;
    final service = AdminReviewService.instance;
    final payout = _payout;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        widget.detailRows([
          (loc.redeemEstimate, MonoFormat.money(r.amount, r.currency, locale)),
          (loc.redeemAmountOrbs, MonoFormat.orbs(r.orbs, locale)),
          (loc.redeemMethod, r.methodLabel),
          (loc.adminUser, r.uid),
          (loc.redeemRequestedAt, MonoFormat.dateTime(r.createdAt, locale)),
          if (r.flags.isNotEmpty) (loc.adminFlags, r.flags.map(MonoFormat.humanize).join('\n')),
          if (r.payoutReference.isNotEmpty) (loc.redeemReference, r.payoutReference),
          if (r.reviewNote.isNotEmpty) (loc.redeemNote, r.reviewNote),
        ]),
        const SizedBox(height: AppSpacing.md),
        if (payout == null)
          AppButton.subtle(
            label: loc.adminRevealPayout,
            icon: AppIcons.securityCheck,
            loading: _revealing,
            expand: true,
            onPressed: _revealing ? null : () => _reveal(loc),
          )
        else
          AppSurface(
            radius: AppRadius.lg,
            padding: const EdgeInsets.all(AppSpacing.lg),
            color: palette.layerAlt,
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(payout.accountName, style: palette.typography.bodyStrong),
                      SelectableText(payout.accountNumber, style: palette.typography.title),
                    ],
                  ),
                ),
                AppIconButton(
                  icon: AppIcons.copy01,
                  tooltip: loc.orbsCopy,
                  onPressed: () async {
                    await Clipboard.setData(ClipboardData(text: payout.accountNumber));
                    if (mounted) AppNotification.success(loc.accountCopied);
                  },
                ),
              ],
            ),
          ),
        widget.history(r.history),
        if (r.status == RedemptionStatus.pendingReview) ...[
          const SizedBox(height: AppSpacing.lg),
          AppButton.primary(
            label: loc.adminApprove,
            icon: AppIcons.checkmarkCircle02,
            expand: true,
            onPressed: () => widget.run(() => service.reviewRedemption(r.id, decision: 'approve')),
          ),
        ],
        if (r.status == RedemptionStatus.approved) ...[
          const SizedBox(height: AppSpacing.lg),
          AppButton.primary(
            label: loc.adminMarkPaid,
            icon: AppIcons.moneyReceive01,
            expand: true,
            onPressed: () async {
              final reference = await AppDialog.input(
                context,
                title: loc.adminMarkPaid,
                hint: loc.adminReferenceHint,
                confirmLabel: loc.adminMarkPaid,
              );
              if (reference == null || reference.trim().isEmpty) return;
              await widget.run(() => service.reviewRedemption(r.id,
                  decision: 'mark_paid', payoutReference: reference.trim()));
            },
          ),
        ],
        if (r.status.open) ...[
          const SizedBox(height: AppSpacing.sm),
          AppButton.subtleDanger(
            label: loc.adminReject,
            expand: true,
            onPressed: () async {
              final reason = await widget.askReason(loc.adminReject);
              if (reason == null) return;
              await widget.run(() => service.reviewRedemption(r.id, decision: 'reject', note: reason));
            },
          ),
        ],
      ],
    );
  }
}

extension on String {
  String ifEmpty(String fallback) => isEmpty ? fallback : this;
}
