import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:kumaanime/core/app/update.dart';
import 'package:kumaanime/core/app/version.dart';
import 'package:kumaanime/core/monetization/referralService.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/models/widgets/dialogs/beta_announcement_dialog.dart';

/// Kick off independent lookups together, but present only one app modal at a time.
Future<void> showLaunchPrompts(BuildContext context) async {
  final update = checkForUpdates();
  if (Platform.isAndroid) {
    ReferralService.instance.detectClipboardCode().then((code) {
      if (code != null && context.mounted) {
        AppNotification.success(AppLocalizations.of(context).orbsCodeSaved);
      }
    });
  }
  await BetaAnnouncementDialog.showBetaAnnouncementDialogIfNeeded(
    context,
    AppVersion.instance.version,
  );
  final data = await update;
  if (data == null || !context.mounted) return;
  await showUpdateSheet(
    context,
    data.description,
    data.downloadLink,
    data.preRelease,
    data.latestVersion,
  );
}
