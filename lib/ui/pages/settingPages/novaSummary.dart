import 'package:flutter/services.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/ui/android/pages/settings/androidLogsPage.dart';
import 'package:kumaanime/ui/pages/settingPages/logs.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';

class NovaSummary extends StatelessWidget {
  const NovaSummary({
    super.key,
    required this.version,
    required this.date,
    required this.onLogoTap,
  });

  final String version;
  final String date;
  final VoidCallback onLogoTap;

  static String buildDate(String build) {
    if (!RegExp(r'^\d{8}').hasMatch(build)) return '—';
    return '${build.substring(0, 4)}-${build.substring(4, 6)}-${build.substring(6, 8)}';
  }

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
                    Wrap(
                      spacing: AppSpacing.sm,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text('Nova', style: palette.typography.title),
                        if (version.isNotEmpty)
                          FluentPill(label: 'v$version', color: palette.text),
                      ],
                    ),
                    if (date != '—' && date != '-')
                      Text(
                        '${loc.aiRowBuildTime}: $date',
                        style: palette.typography.caption,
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
  static const email = 'mailto:pixelraihan77@gmail.com';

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
    }
  }

  static Future<void> logs(BuildContext context, {required bool android}) =>
      Navigator.of(context).push<void>(
        MaterialPageRoute<void>(
          builder: (_) => android ? const AndroidLogsPage() : const LogScreen(),
        ),
      );
}
