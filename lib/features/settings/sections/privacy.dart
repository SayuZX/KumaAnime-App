import 'package:kumaanime/core/auth/providers/auth_provider.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/policies/policies.dart';
import 'package:kumaanime/features/settings/widgets/settings_rows.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/messages/androidMessagesPage.dart';
import 'package:kumaanime/ui/android/pages/messages/androidNChatAccountPage.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatRoutes.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

class PrivacySettings extends StatelessWidget {
  const PrivacySettings({super.key, required this.embedded});
  final bool embedded;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final signedIn = context.select<AuthProvider?, bool>(
      (auth) => auth != null && !auth.isRestoring && auth.isLoggedIn,
    );
    return NovaPolicyCenter(
      embedded: embedded,
      account: !signedIn
          ? null
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                FluentOverline(l.ncSecurity),
                SettingsRows(
                  children: [
                    SettingsRow(
                      title: l.nchatAccountTitle,
                      detail: l.novaSettingsSecurityDetail,
                      icon: AppIcons.shieldKey,
                      tone: context.appColors.success,
                      onTap: () => NChatRoutes.push(
                        context,
                        AndroidMessagesPage(
                          onBack: () => Navigator.of(context).maybePop(),
                          workspaceBuilder: (_, _) =>
                              const AndroidNChatAccountPage(),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
    );
  }
}
