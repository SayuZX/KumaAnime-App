import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

/// This route must also work when local storage (and thus preferences) fails.
class StartupFailure extends StatelessWidget {
  const StartupFailure({
    super.key,
    required this.colors,
    required this.locale,
    required this.timedOut,
    required this.retrying,
    required this.onRetry,
    this.verificationFailed = false,
  });

  final AppColors colors;
  final Locale? locale;
  final bool timedOut;
  final bool verificationFailed;
  final bool retrying;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: AppTheme.build(colors),
    themeAnimationDuration: Duration.zero,
    locale: locale,
    supportedLocales: AppLocalizations.supportedLocales,
    localizationsDelegates: const [
      AppLocalizations.delegate,
      ...GlobalMaterialLocalizations.delegates,
    ],
    home: Builder(
      builder: (context) {
        final strings = AppLocalizations.of(context);
        final ink = context.appColors;
        return Scaffold(
          body: SafeArea(
            child: Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(AppSpacing.lg),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 360),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      AppIcon(
                        verificationFailed ? Icons.shield : Icons.error_outline,
                        color: ink.danger,
                        size: AppIconSize.lg,
                      ),
                      const SizedBox(height: AppSpacing.md),
                      Text(
                        strings.startupFailedTitle,
                        style: ink.typography.title,
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: AppSpacing.sm),
                      Text(
                        verificationFailed
                            ? strings.musicUnverifiedInstall
                            : timedOut
                            ? strings.startupTimedOutHelp
                            : strings.startupFailedHelp,
                        style: ink.typography.bodySub,
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: AppSpacing.lg),
                      AppButton.primary(
                        label: strings.retry,
                        loading: retrying,
                        onPressed: retrying ? null : onRetry,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    ),
  );
}
