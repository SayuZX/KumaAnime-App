import 'package:kumaanime/core/auth/providers/auth_provider.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/settings/widgets/settings_rows.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/messages/androidMessagesPage.dart';
import 'package:kumaanime/ui/android/pages/messages/androidNChatAccountPage.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatRoutes.dart';
import 'package:kumaanime/ui/android/pages/settings/settingsDetail.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

class PrivacySettings extends StatelessWidget {
  const PrivacySettings({super.key, required this.embedded});
  final bool embedded;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final colors = context.appColors;
    final signedIn = context.select<AuthProvider?, bool>(
      (auth) => auth != null && !auth.isRestoring && auth.isLoggedIn,
    );
    return SettingsDetail(
      title: l.novaSettingsPrivacy,
      embedded: embedded,
      children: [
        if (signedIn) ...[
          FluentOverline(l.ncSecurity),
          SettingsRows(
            children: [
              SettingsRow(
                title: l.nchatAccountTitle,
                detail: l.novaSettingsSecurityDetail,
                icon: AppIcons.shieldKey,
                tone: colors.success,
                onTap: () => NChatRoutes.push(
                  context,
                  AndroidMessagesPage(
                    onBack: () => Navigator.of(context).maybePop(),
                    workspaceBuilder: (_, _) => const AndroidNChatAccountPage(),
                  ),
                ),
              ),
            ],
          ),
        ],
        FluentOverline(l.aiSectionPolicies),
        SettingsRows(
          children: [
            for (final (icon, title, body) in [
              (AppIcons.shieldUser, l.aiPrivacy, l.aiPrivacyBody),
              (AppIcons.file01, l.aiTerms, l.aiTermsBody),
              (AppIcons.securityCheck, l.aiDmca, l.aiDmcaBody),
              (AppIcons.sourceCode, l.aiCopyrightInfo, l.aiCopyrightBody),
              (AppIcons.alertCircle, l.aiDisclaimer, l.aiDisclaimerBody),
            ])
              SettingsRow(
                title: title,
                icon: icon,
                tone: colors.sky,
                onTap: () => AppBottomSheet.show<void>(
                  context,
                  title: title,
                  child: SelectableText(
                    body,
                    style: colors.typography.body.copyWith(height: 1.55),
                  ),
                ),
              ),
          ],
        ),
      ],
    );
  }
}
