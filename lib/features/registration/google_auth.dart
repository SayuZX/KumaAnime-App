import 'package:kumaanime/core/auth/providers/auth_provider.dart';
import 'package:kumaanime/core/auth/services/google_identity.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

import 'components.dart';
import 'email_verification.dart';

class NovaGoogleSignInButton extends StatefulWidget {
  const NovaGoogleSignInButton({
    super.key,
    required this.auth,
    required this.onSignedIn,
    required this.onExisting,
    this.disabled = false,
  });

  final AuthProvider auth;
  final ValueChanged<bool> onSignedIn;
  final ValueChanged<String> onExisting;
  final bool disabled;

  @override
  State<NovaGoogleSignInButton> createState() => _NovaGoogleSignInButtonState();
}

class _NovaGoogleSignInButtonState extends State<NovaGoogleSignInButton> {
  bool _loading = false;
  bool _switch = false;
  String? _failure;

  Future<void> _continue({bool switching = false}) async {
    final auth = widget.auth;
    if (_loading || widget.disabled || auth.isRestoring || auth.isBusy) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _loading = true;
      _failure = null;
    });
    try {
      var result = await auth.signInWithGoogle(switching: switching);
      if (!mounted) return;
      if (result?.step == GoogleStep.verify && auth.user?.uid != null) {
        final owner = auth.user!.uid;
        final address = result!.email!;
        final verified = await Navigator.push<bool>(
          context,
          MaterialPageRoute(
            builder: (_) => NovaEmailVerificationView(
              email: address,
              uid: owner,
              member: false,
            ),
          ),
        );
        if (!mounted ||
            verified != true ||
            auth.user?.uid != owner ||
            !auth.isAnonymous)
          return;
        // Never store an ID token in the OTP checkpoint. A new selection must
        // still match the server proof for this UID and verified address.
        result = await auth.signInWithGoogle();
        if (!mounted) return;
      }
      switch (result?.step) {
        case GoogleStep.signedIn || GoogleStep.profile:
          if (auth.isLoggedIn)
            widget.onSignedIn(result!.step == GoogleStep.profile);
        case GoogleStep.link:
          final locale = AppLocalizations.of(context);
          final login = await AppBottomSheet.show<bool>(
            context,
            title: locale.nrGoogleLink,
            description: locale.nrGoogleConflict,
            child: Builder(
              builder: (sheet) => Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    result!.email!,
                    style: sheet.appColors.typography.bodyStrong,
                  ),
                  const SizedBox(height: AppSpacing.lg),
                  NChatRegistrationButton(
                    label: locale.loginToLogin,
                    onPressed: () => Navigator.pop(sheet, true),
                  ),
                  TextButton(
                    onPressed: () => Navigator.pop(sheet, false),
                    child: Text(locale.nrGoogleSwitch),
                  ),
                ],
              ),
            ),
          );
          if (!mounted) return;
          if (login == true) widget.onExisting(result!.email!);
          if (login == false) _switch = true;
        case GoogleStep.cancelled:
          _switch = true;
        case GoogleStep.verify:
          _failure = 'google-mismatch';
          _switch = true;
        case null:
          _failure = auth.errorCode ?? 'google-unavailable';
          _switch = true;
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.appColors;
    final loc = AppLocalizations.of(context);
    final busy =
        _loading ||
        widget.disabled ||
        widget.auth.isBusy ||
        widget.auth.isRestoring;
    final ios = Theme.of(context).platform == TargetPlatform.iOS;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: AppSpacing.md),
        Semantics(
          button: true,
          enabled: !busy,
          liveRegion: _loading,
          child: AppPressable(
            enabled: !busy || _loading,
            onTap: busy ? null : () => _continue(),
            color: palette.layer,
            borderColor: palette.strokeStrong,
            borderRadius: BorderRadius.circular(AppRadius.pill),
            constraints: const BoxConstraints(
              minHeight: AppSpacing.touchTarget,
            ),
            padding: EdgeInsets.symmetric(
              horizontal: ios ? AppSpacing.lg : AppSpacing.md,
              vertical: AppSpacing.sm,
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                AppSwap(
                  child: _loading
                      ? const AppLoading(size: AppIconSize.md)
                      : Image.asset(
                          'lib/core/ui/icons/google_sign_in.png',
                          width: AppIconSize.md,
                          height: AppIconSize.md,
                          fit: BoxFit.contain,
                          excludeFromSemantics: true,
                        ),
                ),
                SizedBox(width: ios ? AppSpacing.md : AppSpacing.itemLoose),
                Flexible(
                  child: Text(
                    loc.nrGoogleContinue,
                    textAlign: TextAlign.center,
                    style: palette.typography.bodyStrong,
                  ),
                ),
              ],
            ),
          ),
        ),
        NChatRegistrationError(switch (_failure) {
          null => null,
          'google-mismatch' ||
          'account-exists-with-different-credential' => loc.nrGoogleMismatch,
          'network-request-failed' => loc.loginErrorNetwork,
          'too-many-requests' => loc.loginErrorTooMany,
          'unsupported-second-factor' => loc.nsAuthenticatorUnavailable,
          'cancelled-second-factor' => loc.nsAuthenticatorCancelled,
          _ => loc.nrGoogleUnavailable,
        }),
        if (_switch)
          TextButton(
            onPressed: busy ? null : () => _continue(switching: true),
            child: Text(loc.nrGoogleSwitch),
          ),
      ],
    );
  }
}
