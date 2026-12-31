import 'dart:async';

import 'package:kumaanime/core/messages/nchatModels.dart';
import 'package:kumaanime/core/notifications/native_notifications.dart';
import 'package:kumaanime/core/notifications/notification_actions.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/nchat/moderation/policy.dart';
import 'package:kumaanime/features/nchat/settings/security/protection.dart';
import 'package:kumaanime/features/nchat/standing/details.dart';
import 'package:kumaanime/features/nchat/standing/presentation.dart';
import 'package:kumaanime/features/nchat/standing/repository.dart';
import 'package:kumaanime/features/nchat/standing/standing_copy.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/messages/androidNChatAccountPage.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatRoutes.dart';
import 'package:material_ui/material_ui.dart';

const standingNotificationPage = NChatLockGate(
  child: AndroidNChatAccountPage(standing: true),
);

class ModerationNotice extends StatefulWidget {
  const ModerationNotice({
    super.key,
    required this.repository,
    required this.payload,
    required this.createdAt,
    required this.onRead,
  });

  final StandingRepository repository;
  final Map<String, String> payload;
  final DateTime createdAt;
  final VoidCallback? onRead;

  @override
  State<ModerationNotice> createState() => _ModerationNoticeState();
}

class _ModerationNoticeState extends State<ModerationNotice> {
  bool _expanded = false;

  void _open([String? violationId]) {
    if (!widget.repository.current() ||
        ModalRoute.isCurrentOf(context) != true) {
      return;
    }
    final page = violationId == null
        ? standingNotificationPage
        : NChatLockGate(
            child: StandingDetails(
              repository: widget.repository,
              id: violationId,
              appealFirst: true,
            ),
          );
    unawaited(NChatRoutes.push<void>(context, page));
    widget.onRead?.call();
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final colors = context.appColors;
    final type = colors.typography;
    final payload = widget.payload;
    final reason = payload['reason']?.trim() ?? '';
    final expandable = reason.length > 160 || reason.contains('\n');
    final minutes = int.tryParse(payload['durationMinutes'] ?? '');
    final violation = payload['violationId'];
    final caseId = payload['caseId'];
    final read = widget.onRead == null;
    final stacked =
        MediaQuery.textScalerOf(context).scale(14) * 15 >
        MediaQuery.sizeOf(context).width;
    String status;
    try {
      status = standingLabel(l, nchatStandingFrom(payload['status']));
    } on FormatException {
      status = l.ncStandingFailed;
    }
    return AppSurface(
      margin: EdgeInsets.symmetric(
        horizontal: AppSpacing.gutter(MediaQuery.sizeOf(context).width),
        vertical: AppSpacing.xs,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          FluentTile(
            icon: stacked ? null : AppIcons.shieldUser,
            iconColor: read ? colors.textSub : colors.accent,
            title: moderationNoticeTitle,
            titleBuilder: (_) => Text(
              moderationNoticeTitle,
              style: read ? type.body : type.bodyStrong,
            ),
            supporting: Text(
              standingDate(context, widget.createdAt.toLocal()),
              style: type.caption,
            ),
            trailing: read || stacked
                ? null
                : AppIconButton(
                    icon: AppIcons.mailOpen01,
                    tooltip: l.ncNoticeRead,
                    onPressed: widget.onRead,
                  ),
            onTap: _open,
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: AppSpacing.xs,
              children: [
                if (payload['operation'] case final operation?)
                  Text(
                    operation == 'warning'
                        ? l.standingWarningNotice
                        : l.standingAction(operation),
                    style: type.bodyStrong,
                  ),
                if (reason.isNotEmpty)
                  Text(
                    '${l.ncStandingReason}: $reason',
                    maxLines: expandable && !_expanded ? 3 : null,
                    overflow: expandable && !_expanded
                        ? TextOverflow.ellipsis
                        : null,
                    style: type.body,
                  ),
                if (expandable)
                  AppButton.subtle(
                    label: _expanded ? l.showLess : l.showMore,
                    onPressed: () => setState(() => _expanded = !_expanded),
                  ),
                if (minutes != null && minutes >= 0)
                  Text(
                    '${l.ncStandingDuration}: ${minutes == 0 ? l.ncStandingPermanent : standingDuration(l, minutes)}',
                    style: type.bodySub,
                  ),
                Text('${l.modLabel('standing')}: $status', style: type.bodySub),
                if (caseId != null && caseId.isNotEmpty)
                  Text('${l.modLabel('caseId')}: $caseId', style: type.caption),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(AppSpacing.sm),
            child: Wrap(
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.sm,
              children: [
                if (stacked && !read)
                  TextButton(
                    onPressed: widget.onRead,
                    child: Text(l.ncNoticeRead),
                  ),
                TextButton(
                  onPressed: _open,
                  child: Text(l.standingViewDetails),
                ),
                if (validNotificationId(violation))
                  TextButton(
                    onPressed: () => _open(violation),
                    child: Text(l.ncStandingSubmit),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
