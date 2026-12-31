import 'package:kumaanime/core/social/socialService.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

import 'policy.dart';

/// A null result cancels the command. Ordinary space managers keep their
/// existing workflow; the gateway decides which actions require a case.
Future<String?> roomModerationReason(
  BuildContext context, {
  bool required = false,
}) async {
  final social = SocialService.instance;
  if (!required && !canModerateNova(social.profile)) return '';
  final actor = social.memberUid;
  if (actor == null) return null;
  final l = AppLocalizations.of(context);
  final reason = await AppDialog.input(
    context,
    title: l.modLabel('tools'),
    hint: l.ncStandingReason,
    confirmLabel: l.modLabel('confirm'),
    maxLines: 4,
  );
  if (!context.mounted || reason == null || actor != social.memberUid)
    return null;
  if (reason.replaceAll(RegExp(r'\p{Cf}', unicode: true), '').trim().isEmpty ||
      reason.runes.length > 1000) {
    AppNotification.error(l.ncStandingTextLimit);
    return null;
  }
  return reason;
}
