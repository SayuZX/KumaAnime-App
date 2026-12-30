import 'package:flutter/services.dart';
import 'package:kumaanime/core/auth/providers/auth_provider.dart';
import 'package:kumaanime/core/social/socialService.dart';
import 'package:kumaanime/ui/android/pages/messages/androidMessagesPage.dart';
import 'package:kumaanime/ui/android/pages/messages/androidSupportPage.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatRoutes.dart';
import 'package:provider/provider.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/ui/android/pages/settings/androidLogsPage.dart';
import 'package:kumaanime/ui/pages/settingPages/logs.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/core/update/update.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';

class NovaSummary extends StatelessWidget {
  const NovaSummary({
    super.key,
    required this.version,
    required this.buildNumber,
    required this.channel,
    required this.onLogoTap,
  });

  final String version;
  final String buildNumber;
  final String channel;
  final VoidCallback onLogoTap;

  @override
  Widget build(BuildContext context) {
    final palette = context.appColors;
    final loc = AppLocalizations.of(context);
    return AppSurface(
      border: false,
      padding: const EdgeInsets.all(AppSpacing.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              AppPressable(
                onTap: onLogoTap,
                borderRadius: BorderRadius.circular(AppRadius.lg),
                semanticsLabel: 'Nova',
                color: palette.layer,
                child: const NovaMark(size: 52),
              ),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Nova', style: palette.typography.title),
                    Text(
                      '${loc.aiRowVersion} $version\n${loc.aiRowBuild} $buildNumber\n${loc.updateChannel} · $channel',
                      style: palette.typography.bodySub,
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          Text(loc.aiDescription, style: palette.typography.bodySub),
        ],
      ),
    );
  }
}

abstract final class NovaLinks {
  static const repository = 'https://github.com/SayuZX/KumaAnime-App';

  static void openSupport(BuildContext context) {
    final auth = context.read<AuthProvider?>();
    final social = SocialService.instance;
    final role = social.profile.role.trim().toLowerCase();
    final staff =
        auth?.isLoggedIn == true &&
        social.uid == auth?.user?.uid &&
        (role == 'founder' || role == 'moderator');
    NChatRoutes.push(
      context,
      staff
          ? const NChatSupportInboxPage()
          : const AndroidSupportPage(connectOnOpen: true),
    );
  }

  static Future<void> open(BuildContext context, String link) async {
    final l = AppLocalizations.of(context);
    try {
      if (!await launchUrl(
        Uri.parse(link),
        mode: LaunchMode.externalApplication,
      )) {
        AppNotification.error(l.ncLinkInvalid);
      }
    } on PlatformException {
      AppNotification.error(l.ncLinkInvalid);
    } on MissingPluginException {
      AppNotification.error(l.ncLinkInvalid);
    }
  }

  static Future<void> logs(BuildContext context, {required bool android}) =>
      Navigator.of(context).push<void>(
        MaterialPageRoute<void>(
          builder: (_) => android ? const AndroidLogsPage() : const LogScreen(),
        ),
      );
}
