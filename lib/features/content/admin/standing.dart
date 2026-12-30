import 'package:kumaanime/core/messages/nchatModels.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/content/browse/presentation.dart'
    show openBrowsePage;
import 'package:kumaanime/features/nchat/settings/navigation/components.dart';
import 'package:kumaanime/features/nchat/standing/controller.dart';
import 'package:kumaanime/features/nchat/standing/details.dart';
import 'package:kumaanime/features/nchat/standing/models.dart';
import 'package:kumaanime/features/nchat/standing/presentation.dart';
import 'package:kumaanime/features/nchat/standing/repository.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

class StandingAdminPage extends StatelessWidget {
  const StandingAdminPage({super.key, required this.repository});
  final StandingRepository repository;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    return StandingView(
      repository: repository,
      queue: true,
      builder: (context, controller) => HubScaffold(
        title: l.ncStanding,
        actions: [
          AppIconButton(
            icon: AppIcons.refresh,
            tooltip: l.plRefresh,
            onPressed: controller.loading ? null : controller.refresh,
          ),
        ],
        children: [
          if (controller.appeals case final rows?) ...[
            if (controller.loading) const LinearProgressIndicator(),
            const SizedBox(height: AppSpacing.lg),
            _Lookup(controller: controller),
            StandingHistory(
              rows: rows,
              queue: true,
              onOpen: (item) => _review(context, controller, item),
            ),
          ] else
            StandingFeedback(controller),
        ],
      ),
    );
  }
}

class _Lookup extends StatefulWidget {
  const _Lookup({required this.controller});
  final StandingController controller;

  @override
  State<_Lookup> createState() => _LookupState();
}

class _LookupState extends State<_Lookup> {
  final _uid = TextEditingController();
  final _form = GlobalKey<FormState>();

  @override
  void dispose() {
    _uid.dispose();
    super.dispose();
  }

  Future<void> _open() async {
    if (!_form.currentState!.validate()) return;
    FocusScope.of(context).unfocus();
    await openBrowsePage(
      context,
      _Inspector(
        repository: widget.controller.repository,
        target: _uid.text.trim(),
      ),
    );
    if (mounted) await widget.controller.refresh();
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    return Form(
      key: _form,
      child: Column(
        spacing: AppSpacing.md,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AppFieldLabel(
            label: l.ahUid,
            child: TextFormField(
              key: const ValueKey('standing.uid'),
              controller: _uid,
              enableSuggestions: false,
              autocorrect: false,
              decoration: const InputDecoration(filled: true, errorMaxLines: 3),
              style: context.appColors.typography.body,
              textInputAction: TextInputAction.search,
              onFieldSubmitted: (_) => _open(),
              validator: (input) {
                final uid = input?.trim() ?? '';
                if (uid.isEmpty) return l.caRequired;
                return uid == widget.controller.repository.owner
                    ? l.ncStandingOnlyOther
                    : null;
              },
            ),
          ),
          AppButton.secondary(
            label: l.ncStandingLookup,
            icon: AppIcons.search01,
            expand: true,
            onPressed: _open,
          ),
        ],
      ),
    );
  }
}

Future<void> _review(
  BuildContext context,
  StandingController source,
  StandingViolation violation,
) async {
  await openBrowsePage(
    context,
    StandingDetails.admin(
      repository: source.repository,
      id: violation.id,
      targetUid: violation.uid,
      moderate: (controller, item, reason) =>
          _Review(controller: controller, item: item, reason: reason),
    ),
  );
  if (context.mounted) await source.refresh();
}

class _Inspector extends StatefulWidget {
  const _Inspector({required this.repository, required this.target});
  final StandingRepository repository;
  final String target;

  @override
  State<_Inspector> createState() => _InspectorState();
}

class _InspectorState extends State<_Inspector> {
  static const _maximumMinutes = 5256000;
  final _form = GlobalKey<FormState>();
  final _reason = TextEditingController();
  final _duration = TextEditingController();
  NChatStanding _level = NChatStanding.limited;
  bool _permanent = false;
  bool _issuing = false;
  (NChatStanding, int, String)? _lastRequest;
  String? _requestId;

  @override
  void dispose() {
    _reason.dispose();
    _duration.dispose();
    super.dispose();
  }

  Future<void> _submit(StandingController controller) async {
    if (!_form.currentState!.validate()) return;
    FocusScope.of(context).unfocus();
    final l = AppLocalizations.of(context);
    final minutes = _permanent ? 0 : int.parse(_duration.text.trim());
    final reason = _reason.text.trim();
    final length = _permanent
        ? l.ncStandingPermanent
        : standingDuration(l, minutes);
    final confirmed = await AppDialog.confirm(
      context,
      title: l.ncStandingIssue,
      body:
          '${standingLabel(l, _level)} · $length\n${l.ncStandingConfirm(widget.target)}',
      confirmLabel: l.ncStandingIssue,
      danger: true,
    );
    if (!mounted ||
        !confirmed ||
        !controller.current ||
        controller.standing == null)
      return;
    final payload = (_level, minutes, reason);
    if (_lastRequest != payload) {
      _lastRequest = payload;
      _requestId = StandingRepository.requestId();
    }
    final ok = await controller.submit(
      () => widget.repository.issue(
        targetUid: widget.target,
        level: _level,
        durationMinutes: minutes,
        reason: reason,
        requestId: _requestId!,
      ),
    );
    if (mounted && ok) {
      _lastRequest = null;
      _requestId = null;
      _reason.clear();
      _duration.clear();
      setState(() {
        _issuing = false;
        _level = NChatStanding.limited;
        _permanent = false;
      });
      AppNotification.success(l.caSaved);
    }
  }

  Widget _editor(StandingController controller, AppLocalizations l) {
    return Form(
      key: _form,
      child: Column(
        spacing: AppSpacing.md,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AppDropdown<NChatStanding>(
            label: l.ncStandingLevel,
            value: _level,
            options: const [
              NChatStanding.limited,
              NChatStanding.veryLimited,
              NChatStanding.atRisk,
              NChatStanding.suspended,
            ],
            labelOf: (level) => standingLabel(l, level),
            onChanged: (value) => setState(() {
              _level = value;
              _permanent = false;
            }),
          ),
          if (_level == NChatStanding.suspended)
            SwitchListTile.adaptive(
              contentPadding: EdgeInsets.zero,
              title: Text(l.ncStandingNoEnd),
              value: _permanent,
              onChanged: (value) => setState(() => _permanent = value),
            ),
          if (!_permanent)
            AppFieldLabel(
              label: l.ncStandingMinutes,
              child: TextFormField(
                key: const ValueKey('standing.minutes'),
                controller: _duration,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  filled: true,
                  errorMaxLines: 3,
                ),
                style: context.appColors.typography.body,
                validator: (raw) {
                  final number = int.tryParse(raw?.trim() ?? '', radix: 10);
                  if (number == null || number < 1 || number > _maximumMinutes)
                    return l.caRange(1, _maximumMinutes);
                  return null;
                },
              ),
            ),
          StandingReasonField(
            controller: _reason,
            label: l.ncStandingReason,
            enabled: !controller.saving,
          ),
          if (controller.submissionError case final failure?)
            NovaFeedback(
              compact: true,
              error: true,
              message: standingError(l, failure, saving: true),
            ),
          AppButton.danger(
            key: const ValueKey('standing.issue'),
            label: l.ncStandingIssue,
            expand: true,
            loading: controller.saving,
            onPressed: controller.loading ? null : () => _submit(controller),
          ),
          AppButton.text(
            label: l.ncCancel,
            expand: true,
            onPressed: () => setState(() => _issuing = false),
          ),
          StandingRestrictions(_level.restrictions),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final type = context.appColors.typography;
    return StandingView(
      repository: widget.repository,
      targetUid: widget.target,
      builder: (context, controller) => HubScaffold(
        title: l.ncStanding,
        busy: controller.saving,
        actions: [
          AppIconButton(
            icon: AppIcons.refresh,
            tooltip: l.plRefresh,
            onPressed: controller.loading || controller.saving
                ? null
                : controller.refresh,
          ),
        ],
        children: [
          if (controller.standing case final snapshot?) ...[
            if (controller.loading) const LinearProgressIndicator(),
            const SizedBox(height: AppSpacing.md),
            Text(widget.target, style: type.bodySub),
            Text(standingLabel(l, snapshot.level), style: type.title),
            const SizedBox(height: AppSpacing.md),
            if (_issuing)
              _editor(controller, l)
            else
              AppButton.secondary(
                label: l.ncStandingIssue,
                expand: true,
                onPressed: () => setState(() => _issuing = true),
              ),
            StandingHistory(
              rows: snapshot.violations,
              onOpen: (item) => _review(context, controller, item),
            ),
          ] else
            StandingFeedback(controller),
        ],
      ),
    );
  }
}

enum _Action { approve, reject, revoke }

class _Review extends StatefulWidget {
  const _Review({
    required this.controller,
    required this.item,
    required this.reason,
  });
  final TextEditingController reason;
  final StandingController controller;
  final StandingViolation item;

  @override
  State<_Review> createState() => _ReviewState();
}

class _ReviewState extends State<_Review> {
  TextEditingController get _reason => widget.reason;
  final _form = GlobalKey<FormState>();
  _Action? _selected;

  Future<void> _submit(_Action action, String title) async {
    if (!_form.currentState!.validate()) return;
    FocusScope.of(context).unfocus();
    final l = AppLocalizations.of(context);
    final controller = widget.controller;
    final item = widget.item;
    final reason = _reason.text.trim();
    final confirmed = await AppDialog.confirm(
      context,
      title: title,
      body: l.ncStandingConfirm(item.uid),
      confirmLabel: title,
      danger: action == _Action.reject,
    );
    if (!mounted || !confirmed || !controller.current) return;
    if (widget.item.status != item.status ||
        widget.item.appeal?.status != item.appeal?.status) {
      AppNotification.error(l.caConflict);
      return;
    }
    setState(() => _selected = action);
    final ok = await controller.submit(
      () => action == _Action.revoke
          ? controller.repository.revoke(item.id, reason)
          : controller.repository.review(
              item.id,
              approve: action == _Action.approve,
              reason: reason,
            ),
    );
    if (!mounted) return;
    if (ok) {
      _reason.clear();
      AppNotification.success(l.caSaved);
    }
    setState(() => _selected = null);
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final controller = widget.controller;
    final item = widget.item;
    final pending = item.appeal?.status == AppealStatus.pending;
    if (!pending && !item.active) return const SizedBox.shrink();
    if (item.uid == controller.repository.owner)
      return NovaFeedback(message: l.ncStandingOnlyOther);
    Widget button(_Action action, String title, AppButtonVariant variant) =>
        AppButton(
          key: ValueKey('standing.${action.name}'),
          label: title,
          variant: variant,
          expand: true,
          loading: _selected == action && controller.saving,
          onPressed: controller.loading || controller.saving
              ? null
              : () => _submit(action, title),
        );
    return Padding(
      padding: const EdgeInsets.only(top: AppSpacing.lg),
      child: Form(
        key: _form,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: AppSpacing.md,
          children: [
            StandingReasonField(
              controller: _reason,
              label: l.ncStandingDecision,
              enabled: !controller.saving,
            ),
            if (controller.submissionError case final failure?)
              NovaFeedback(
                compact: true,
                error: true,
                message: standingError(l, failure, saving: true),
              ),
            if (pending) ...[
              button(
                _Action.approve,
                l.ncStandingApprove,
                AppButtonVariant.primary,
              ),
              button(
                _Action.reject,
                l.ncStandingReject,
                AppButtonVariant.subtleDanger,
              ),
            ] else
              button(
                _Action.revoke,
                l.ncStandingRevoke,
                AppButtonVariant.secondary,
              ),
          ],
        ),
      ),
    );
  }
}
