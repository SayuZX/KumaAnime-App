import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/nchat/settings/navigation/components.dart';
import 'package:kumaanime/features/policies/policies.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

import 'controller.dart';
import 'models.dart';
import 'presentation.dart';
import 'repository.dart';

class StandingDetails extends StatefulWidget {
  const StandingDetails({super.key, required this.repository, required this.id})
    : targetUid = null,
      moderate = null;

  const StandingDetails.admin({
    super.key,
    required this.repository,
    required this.id,
    required String this.targetUid,
    required Widget Function(
      StandingController,
      StandingViolation,
      TextEditingController,
    )
    this.moderate,
  });

  final StandingRepository repository;
  final String id;
  final String? targetUid;
  final Widget Function(
    StandingController,
    StandingViolation,
    TextEditingController,
  )?
  moderate;

  @override
  State<StandingDetails> createState() => _StandingDetailsState();
}

class _StandingDetailsState extends State<StandingDetails> {
  final _form = GlobalKey<FormState>();
  final _text = TextEditingController();

  @override
  void didUpdateWidget(StandingDetails oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.repository != oldWidget.repository ||
        widget.id != oldWidget.id ||
        widget.targetUid != oldWidget.targetUid) {
      _text.clear();
    }
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _submit(StandingController controller) async {
    if (!_form.currentState!.validate()) return;
    FocusScope.of(context).unfocus();
    final ok = await controller.submit(
      () => widget.repository.appeal(widget.id, _text.text.trim()),
    );
    if (mounted && ok) {
      _text.clear();
      AppNotification.success(AppLocalizations.of(context).ncStandingSubmitted);
    }
  }

  Widget _appeal(StandingController controller, AppLocalizations l) {
    final type = context.appColors.typography;
    return NovaSection(
      title: l.ncStandingAppeal,
      child: Form(
        key: _form,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: AppSpacing.md,
          children: [
            Text(l.ncStandingAppealGuide, style: type.bodySub),
            StandingReasonField(
              controller: _text,
              label: l.ncStandingReason,
              enabled: !controller.saving,
            ),
            if (controller.submissionError case final failure?)
              NovaFeedback(
                error: true,
                compact: true,
                message: standingError(l, failure, saving: true),
              ),
            AppButton.primary(
              key: const ValueKey('standing.appeal'),
              label: l.ncStandingSubmit,
              expand: true,
              loading: controller.saving,
              onPressed: controller.loading ? null : () => _submit(controller),
            ),
            AppButton.text(
              label: PolicyText.of(context).appeals,
              expand: true,
              onPressed: () => openNovaPolicy(context, 'appeals'),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    return StandingView(
      repository: widget.repository,
      targetUid: widget.targetUid,
      builder: (context, controller) {
        final state = controller.standing;
        final item = state?.violations
            .where((row) => row.id == widget.id)
            .firstOrNull;
        return HubScaffold(
          title: l.ncStandingDetails,
          actions: [
            if (state != null)
              AppIconButton(
                icon: AppIcons.refresh,
                tooltip: l.plRefresh,
                onPressed: controller.loading || controller.saving
                    ? null
                    : controller.refresh,
              ),
          ],
          children: [
            if (state == null)
              StandingFeedback(controller)
            else if (item == null)
              NovaFeedback(message: l.ncStandingMissing, error: true)
            else ...[
              if (controller.loading) const LinearProgressIndicator(),
              _ViolationDetails(item: item, admin: widget.targetUid != null),
              if (widget.moderate case final moderate?)
                moderate(controller, item, _text)
              else if (item.canAppeal)
                _appeal(controller, l),
              if (item.active) StandingRestrictions(item.level.restrictions),
            ],
          ],
        );
      },
    );
  }
}

class _ViolationDetails extends StatelessWidget {
  const _ViolationDetails({required this.item, required this.admin});
  final StandingViolation item;
  final bool admin;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final type = context.appColors.typography;
    final start = item.createdAt;
    final expires = item.expiresAt;
    final duration = start == null || item.legacy
        ? l.ncStandingUnknown
        : expires == null
        ? l.ncStandingPermanent
        : standingDuration(l, expires.difference(start).inMinutes);
    String date(DateTime? value) =>
        value == null ? l.ncStandingUnknown : standingDate(context, value);
    Widget info(String label, String value) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: type.bodySub),
        Text(value, style: type.body),
      ],
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: AppSpacing.lg),
        AppSurface(
          padding: const EdgeInsets.all(AppSpacing.lg),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: AppSpacing.md,
            children: [
              Semantics(
                liveRegion: true,
                header: true,
                child: Text(violationLabel(l, item), style: type.title),
              ),
              if (admin) info(l.ahUid, item.uid),
              if (item.reason.isEmpty)
                Text(l.ncStandingLegacy, style: type.bodySub)
              else
                info(l.ncStandingReason, item.reason),
              info(l.ncStandingIssued, date(start)),
              info(l.ncStandingDuration, duration),
              if (item.active && expires != null)
                info(l.ncStandingEnds, date(expires)),
              if (item.endedAt case final ended?)
                info(l.ncStandingEnded, date(ended)),
            ],
          ),
        ),
        if (item.appeal case final appeal?)
          NovaSection(
            title: appealLabel(l, appeal.status),
            child: AppSurface(
              padding: const EdgeInsets.all(AppSpacing.lg),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: AppSpacing.md,
                children: [
                  info(l.ncStandingAppeal, appeal.text),
                  info(l.ncStandingSubmitted, date(appeal.submittedAt)),
                  if (appeal.reviewedAt case final reviewed?)
                    info(l.ncStandingReviewed, date(reviewed)),
                  if (appeal.reason case final reason?)
                    info(l.ncStandingDecision, reason),
                ],
              ),
            ),
          ),
      ],
    );
  }
}
