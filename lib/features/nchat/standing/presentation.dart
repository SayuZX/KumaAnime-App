import 'package:kumaanime/core/messages/nchatModels.dart';
import 'package:kumaanime/core/monetization/novaFunctions.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/nchat/settings/navigation/components.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatChrome.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatTokens.dart';
import 'package:material_ui/material_ui.dart';

import 'controller.dart';
import 'models.dart';
import 'repository.dart';

String standingLabel(AppLocalizations l, NChatStanding level) =>
    switch (level) {
      NChatStanding.allGood => l.ncStandingAllGood,
      NChatStanding.limited => l.ncStandingLimited,
      NChatStanding.veryLimited => l.ncStandingVeryLimited,
      NChatStanding.atRisk => l.ncStandingAtRisk,
      NChatStanding.suspended => l.ncStandingSuspended,
    };

String violationLabel(AppLocalizations l, StandingViolation item) =>
    '${switch (item.status) {
      ViolationStatus.active => l.ncStandingActive,
      ViolationStatus.revoked => l.ncStandingRevoked,
      ViolationStatus.expired => l.ncStandingExpired,
    }} · ${standingLabel(l, item.level)}';

String appealLabel(AppLocalizations l, AppealStatus status) => switch (status) {
  AppealStatus.pending => l.ncStandingPending,
  AppealStatus.approved => l.ncStandingApproved,
  AppealStatus.rejected => l.ncStandingRejected,
};

String standingDate(BuildContext context, DateTime value) {
  final material = MaterialLocalizations.of(context);
  final time = material.formatTimeOfDay(
    TimeOfDay.fromDateTime(value),
    alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context),
  );
  return '${material.formatFullDate(value)} · $time';
}

String standingDuration(AppLocalizations l, int minutes) => [
  if (minutes >= 1440) l.ncStandingDays(minutes ~/ 1440),
  if (minutes ~/ 60 % 24 != 0) l.ncStandingHours(minutes ~/ 60 % 24),
  if (minutes % 60 != 0) l.nciMinutes(minutes % 60),
].join(' ');

String standingError(
  AppLocalizations l,
  Object? error, {
  bool saving = false,
}) => switch (error) {
  NovaMemberException(message: 'user_missing') => l.ncStandingNotFound,
  NovaMemberException(code: 'permission-denied' || 'unauthenticated') =>
    l.reqDenied,
  NovaMemberException(code: 'resource-exhausted') => l.reqCooldown,
  NovaMemberException(code: 'invalid-argument') => l.caInvalid,
  NovaMemberException(code: 'aborted' || 'already-exists') ||
  NovaMemberException(
    message: 'appeal_not_pending' || 'violation_inactive',
  ) => l.caConflict,
  _ => saving ? l.caFailed : l.ncStandingFailed,
};

Future<void> openAppealPolicy(BuildContext context) {
  final l = AppLocalizations.of(context);
  return openStandingPolicy(context, l.ncStandingAppeal, [
    (l.chatpSec4Title, l.chatpSec4Body),
    (l.ncStandingSubmit, l.ncStandingAppealGuide),
    (l.ncStandingRestrictions, l.ncStandingRestored),
  ]);
}

Future<void> openStandingPolicy(
  BuildContext context,
  String title,
  List<(String, String)> sections,
) => Navigator.of(context).push<void>(
  MaterialPageRoute<void>(
    builder: (context) => HubScaffold(
      title: title,
      children: [
        for (final (heading, body) in sections) ...[
          const SizedBox(height: AppSpacing.lg),
          if (heading != title) ...[
            Semantics(
              header: true,
              child: Text(
                heading,
                style: context.appColors.typography.subtitle,
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
          ],
          Text(body, style: context.appColors.typography.body),
        ],
      ],
    ),
  ),
);

class StandingView extends StatefulWidget {
  const StandingView({
    super.key,
    required this.repository,
    this.targetUid,
    this.queue = false,
    required this.builder,
  });
  final StandingRepository repository;
  final String? targetUid;
  final bool queue;
  final Widget Function(BuildContext, StandingController) builder;

  @override
  State<StandingView> createState() => _StandingViewState();
}

class _StandingViewState extends State<StandingView> {
  late StandingController _controller;

  void _start() {
    _controller = widget.queue
        ? StandingController.queue(widget.repository)
        : StandingController(widget.repository, targetUid: widget.targetUid);
    _controller.start();
  }

  @override
  void initState() {
    super.initState();
    _start();
  }

  @override
  void didUpdateWidget(StandingView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.repository != oldWidget.repository ||
        widget.targetUid != oldWidget.targetUid ||
        widget.queue != oldWidget.queue) {
      _controller.dispose();
      _start();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _controller,
    builder: (context, _) => KeyedSubtree(
      key: ObjectKey(_controller),
      child: widget.builder(context, _controller),
    ),
  );
}

class StandingFeedback extends StatelessWidget {
  const StandingFeedback(this.controller, {super.key});
  final StandingController controller;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    if (!controller.current)
      return NovaFeedback(message: l.reqDenied, error: true);
    if (controller.loading) {
      return const Padding(
        padding: AppSpacing.cardInsetsRoomy,
        child: Center(child: AppLoading()),
      );
    }
    return NovaFeedback(
      compact: true,
      error: true,
      message: standingError(l, controller.error),
      actionLabel: l.retry,
      onAction: controller.refresh,
    );
  }
}

class StandingEmblem extends StatelessWidget {
  const StandingEmblem(this.level, {super.key});
  final NChatStanding level;

  @override
  Widget build(BuildContext context) {
    final tint = NChatStandingTrack.colorOf(context.appColors, level);
    final duration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : NChatTokens.normal;
    return ExcludeSemantics(
      child: AnimatedContainer(
        duration: duration,
        width: 60,
        height: 60,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: tint.withValues(alpha: .13),
        ),
        child: AnimatedSwitcher(
          duration: duration,
          child: AppIcon(
            NChatStandingTrack.iconOf(level),
            key: ValueKey(level),
            size: AppIconSize.xl,
            color: tint,
          ),
        ),
      ),
    );
  }
}

class StandingRestrictions extends StatelessWidget {
  const StandingRestrictions(this.features, {super.key});
  final Set<StandingRestriction> features;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final colors = context.appColors;
    if (features.isEmpty)
      return Text(l.ncStandingClear, style: colors.typography.body);
    Widget feature(StandingRestriction code) {
      final (icon, title) = switch (code) {
        StandingRestriction.watch => (AppIcons.videoOff, l.ncStandingWatch),
        StandingRestriction.media => (AppIcons.image01, l.ncStandingMedia),
        StandingRestriction.calls => (AppIcons.callEnd01, l.ncStandingCalls),
        StandingRestriction.spaces => (AppIcons.userGroup, l.ncStandingSpaces),
        StandingRestriction.messages => (
          AppIcons.message01,
          l.ncStandingMessages,
        ),
        StandingRestriction.nchat => (AppIcons.lock, l.ncStandingNChat),
      };
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AppIcon(icon, size: AppIconSize.md, color: colors.textSub),
          const SizedBox(width: AppSpacing.md),
          Expanded(child: Text(title, style: colors.typography.body)),
        ],
      );
    }

    return NovaSection(
      title: l.ncStandingRestrictions,
      child: Column(
        spacing: AppSpacing.md,
        children: [for (final code in features) feature(code)],
      ),
    );
  }
}

class StandingHistory extends StatefulWidget {
  const StandingHistory({
    super.key,
    required this.rows,
    required this.onOpen,
    this.queue = false,
  });
  final List<StandingViolation> rows;
  final ValueChanged<StandingViolation> onOpen;
  final bool queue;

  @override
  State<StandingHistory> createState() => _StandingHistoryState();
}

class _StandingHistoryState extends State<StandingHistory> {
  static const _page = 8;
  int _limit = _page;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final type = context.appColors.typography;
    return NovaSection(
      title: widget.queue ? l.ncStandingAppeals : l.ncStandingHistory,
      child: widget.rows.isEmpty
          ? Text(
              widget.queue ? l.ncStandingNoAppeals : l.ncStandingEmpty,
              style: type.bodySub,
            )
          : FluentTileGroup(
              margin: EdgeInsets.zero,
              children: [
                for (final item in widget.rows.take(_limit))
                  HubRow(
                    key: ValueKey('standing.violation.${item.id}'),
                    title: violationLabel(l, item),
                    icon: NChatStandingTrack.iconOf(item.level),
                    detail: [
                      if (widget.queue) item.uid,
                      if (item.reason.isNotEmpty)
                        item.reason.characters.length <= 100
                            ? item.reason
                            : '${item.reason.characters.take(100)}…'
                      else
                        l.ncStandingUnknown,
                      if (item.createdAt case final date?)
                        standingDate(context, date),
                      if (item.active && item.expiresAt != null)
                        '${l.ncStandingEnds}: ${standingDate(context, item.expiresAt!)}',
                      if (item.appeal case final appeal?)
                        appealLabel(l, appeal.status),
                    ].join('\n'),
                    onTap: () => widget.onOpen(item),
                  ),
                if (widget.rows.length > _limit)
                  AppButton.text(
                    label: l.reqNextPage,
                    expand: true,
                    onPressed: () => setState(() => _limit += _page),
                  ),
              ],
            ),
    );
  }
}

class StandingReasonField extends StatelessWidget {
  const StandingReasonField({
    super.key,
    required this.controller,
    required this.label,
    required this.enabled,
  });
  final TextEditingController controller;
  final String label;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    return AppFieldLabel(
      label: label,
      child: TextFormField(
        key: const ValueKey('standing.reason'),
        controller: controller,
        enabled: enabled,
        style: context.appColors.typography.body,
        minLines: 3,
        maxLines: 6,
        maxLength: 1000,
        keyboardType: TextInputType.multiline,
        decoration: const InputDecoration(filled: true, errorMaxLines: 3),
        validator: (value) {
          final text = value?.trim() ?? '';
          if (text.runes.length > 1000 ||
              text
                  .replaceAll(RegExp(r'\p{Cf}', unicode: true), '')
                  .trim()
                  .isEmpty) {
            return l.ncStandingTextLimit;
          }
          return null;
        },
      ),
    );
  }
}
