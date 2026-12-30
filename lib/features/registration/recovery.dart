import 'package:firebase_auth/firebase_auth.dart' show FirebaseAuthException;
import 'package:flutter/services.dart';
import 'package:kumaanime/core/auth/providers/auth_provider.dart';
import 'package:kumaanime/core/auth/services/nova_auth_api.dart';
import 'package:kumaanime/core/auth/services/password_policy.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/auth/widgets/passwordStrengthMeter.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import 'components.dart';
import 'controller.dart';
import 'verification_field.dart';

String? _message(AppLocalizations loc, String? code) => switch (code) {
  null => null,
  'invalid-email' => loc.loginErrorInvalidEmail,
  'network-request-failed' => loc.loginErrorNetwork,
  'too-many-requests' => loc.loginErrorTooMany,
  'weak-password' => loc.loginErrorWeakPassword,
  'mail-unavailable' => loc.nrMailUnavailable,
  'google-unavailable' => loc.plOpenFailed,
  _ => loc.loginErrorGeneric,
};

class NovaPasswordRecoveryView extends StatefulWidget {
  const NovaPasswordRecoveryView({
    super.key,
    required this.initialEmail,
    required this.onLogin,
  });

  final String initialEmail;
  final VoidCallback onLogin;

  @override
  State<NovaPasswordRecoveryView> createState() =>
      _NovaPasswordRecoveryViewState();
}

class _NovaPasswordRecoveryViewState extends State<NovaPasswordRecoveryView> {
  late final _email = TextEditingController(text: widget.initialEmail.trim());
  String? _error;
  bool _sent = false;
  bool _sending = false;
  String? _lastAddress;
  int _resendAt = 0;

  @override
  void dispose() {
    _email.dispose();
    super.dispose();
  }

  String get _address => _email.text.trim().toLowerCase();
  bool get _coolingDown =>
      _address == _lastAddress &&
      DateTime.now().millisecondsSinceEpoch < _resendAt;

  Future<void> _send() async {
    final auth = context.read<AuthProvider>();
    final email = _address;
    if (_sending ||
        auth.isBusy ||
        auth.isRestoring ||
        _coolingDown ||
        !NovaRegistrationController.validEmail(email)) {
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _sending = true;
      _error = null;
    });
    final sent = await auth.sendPasswordReset(email);
    if (!mounted) return;
    setState(() {
      _sending = false;
      final accepted = sent || auth.errorCode == 'user-not-found';
      if (accepted || auth.errorCode == 'too-many-requests') {
        _lastAddress = email;
        _resendAt = DateTime.now()
            .add(const Duration(minutes: 1))
            .millisecondsSinceEpoch;
      }
      if (accepted) {
        _sent = true;
      } else {
        _error = auth.errorCode ?? 'unknown';
      }
    });
  }

  Future<void> _openHelp() async {
    final mail = _sent;
    if (_error != null) setState(() => _error = null);
    try {
      final opened = mail
          ? await const MethodChannel('nova/auth')
                .invokeMethod<bool>('openMail')
          : await launchUrl(
              Uri.https('accounts.google.com', '/signin/recovery'),
              mode: LaunchMode.externalApplication,
            );
      if (opened == true) return;
    } on PlatformException {
      // The platform may reject the intent even with an app installed.
    } on MissingPluginException {
      // A desktop host may not have a native mail handler.
    }
    if (mounted && _sent == mail && !_sending) {
      setState(() => _error = mail ? 'mail-unavailable' : 'google-unavailable');
    }
  }

  void _changeAddress() {
    setState(() {
      _sent = false;
      _error = null;
      _email.selection = TextSelection(
        baseOffset: 0,
        extentOffset: _email.text.length,
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final busy =
        context.select<AuthProvider, bool>(
          (auth) => auth.isBusy || auth.isRestoring,
        ) ||
        _sending;
    final valid = NovaRegistrationController.validEmail(_address);
    final submit = busy || !valid ? null : _send;
    final back = _sent ? _changeAddress : widget.onLogin;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && !busy) back();
      },
      child: NChatOnboardingScaffold(
        step: 1,
        onBack: () {
          if (!busy) back();
        },
        child: NChatRegistrationStep(
          key: ValueKey(_sent),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              NChatRegistrationHeader(
                title: _sent ? loc.nrVerify : loc.loginForgotPassword,
                description: _sent
                    ? loc.loginResetSent
                    : loc.loginResetEnterEmail,
              ),
              const SizedBox(height: AppSpacing.xxl),
              if (_sent) ...[
                Text(_address, style: context.appColors.typography.bodyStrong),
                const SizedBox(height: AppSpacing.md),
                Text(
                  loc.nrResetInstructions,
                  style: context.appColors.typography.bodySub,
                ),
              ] else
                AutofillGroup(
                  onDisposeAction: AutofillContextAction.cancel,
                  child: AppTextField(
                    controller: _email,
                    label: loc.loginEmailLabel,
                    hint: loc.loginEmailHint,
                    enabled: !busy,
                    keyboardType: TextInputType.emailAddress,
                    autofillHints: const [AutofillHints.email],
                    textInputAction: TextInputAction.done,
                    errorText: !valid && _email.text.isNotEmpty
                        ? loc.loginErrorInvalidEmail
                        : null,
                    onChanged: (_) => setState(() => _error = null),
                    onSubmitted: (_) => _send(),
                  ),
                ),
              NChatRegistrationError(_message(loc, _error)),
              const SizedBox(height: AppSpacing.xxl),
              if (_sent)
                NChatRegistrationButton(
                  label: _sending ? loc.sessionSendReset : loc.nrOpenMail,
                  loading: _sending,
                  onPressed: busy ? null : _openHelp,
                ),
              if (_sent || _coolingDown)
                ResendCountdown(
                  deadline: _resendAt,
                  label: loc.sessionSendReset,
                  onPressed: submit,
                )
              else
                NChatRegistrationButton(
                  label: loc.sessionSendReset,
                  loading: _sending,
                  onPressed: submit,
                ),
              if (_sent)
                TextButton(
                  onPressed: busy ? null : _changeAddress,
                  child: Text(loc.nrChangeEmail),
                ),
              TextButton(
                onPressed: busy ? null : widget.onLogin,
                child: Text(loc.loginToLogin),
              ),
              if (!_sent)
                TextButton(
                  onPressed: busy ? null : _openHelp,
                  child: Text(
                    loc.nrGoogleRecovery,
                    textAlign: TextAlign.center,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class NovaResetPasswordPage extends StatefulWidget {
  const NovaResetPasswordPage({
    super.key,
    required this.token,
    required this.onLogin,
    this.resetPassword = NovaAuthApi.resetPassword,
  });

  final String token;
  final VoidCallback onLogin;
  final Future<void> Function(String token, String password) resetPassword;

  @override
  State<NovaResetPasswordPage> createState() => _NovaResetPasswordPageState();
}

class _NovaResetPasswordPageState extends State<NovaResetPasswordPage> {
  final _password = TextEditingController();
  final _confirm = TextEditingController();
  bool _busy = false;
  bool _updated = false;
  bool _expired = false;
  String? _error;

  @override
  void dispose() {
    _password.dispose();
    _confirm.dispose();
    super.dispose();
  }

  bool get _matches => _password.text == _confirm.text;
  bool get _valid => _password.text.length >= PasswordPolicy.minLength;

  Future<void> _reset() async {
    if (_busy || _updated || _expired || !_valid || !_matches) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.resetPassword(widget.token, _password.text);
      if (!mounted) return;
      TextInput.finishAutofillContext(shouldSave: true);
      _updated = true;
    } on FirebaseAuthException catch (error) {
      if (!mounted) return;
      _expired = error.code == 'expired';
      _error = error.code;
    } finally {
      if (mounted) {
        if (_updated || _expired) {
          _password.clear();
          _confirm.clear();
        }
        setState(() => _busy = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && !_busy) widget.onLogin();
      },
      child: NChatOnboardingScaffold(
        step: 1,
        onBack: () {
          if (!_busy) widget.onLogin();
        },
        child: NChatRegistrationStep(
          key: ValueKey(_updated || _expired),
          child: _updated || _expired ? _result(loc) : _form(loc),
        ),
      ),
    );
  }

  Widget _result(AppLocalizations loc) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (_updated) ...[
        AppEntrance(
          child: Align(
            alignment: AlignmentDirectional.centerStart,
            child: AppIcon(
              AppIcons.checkmarkCircle02,
              size: AppIconSize.illustration,
              color: context.appColors.success,
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.lg),
      ],
      Semantics(
        liveRegion: true,
        child: NChatRegistrationHeader(
          title: _updated ? loc.nrPasswordUpdated : loc.loginForgotPassword,
          description: _updated ? loc.nrResetSignIn : loc.nrResetExpired,
        ),
      ),
      const SizedBox(height: AppSpacing.xxxl),
      NChatRegistrationButton(
        label: loc.loginToLogin,
        onPressed: widget.onLogin,
      ),
    ],
  );

  Widget _form(AppLocalizations loc) {
    final submit = _busy || !_valid || !_matches ? null : _reset;
    void changed(String _) => setState(() => _error = null);
    return AutofillGroup(
      onDisposeAction: AutofillContextAction.cancel,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          NChatRegistrationHeader(
            title: loc.nrPassword,
            description: loc.nrPasswordHint,
          ),
          const SizedBox(height: AppSpacing.xxxl),
          AppTextField(
            controller: _password,
            enabled: !_busy,
            label: loc.ahNewPassword,
            hint: loc.passwordRuleMinLength(PasswordPolicy.minLength),
            obscure: true,
            autofillHints: const [AutofillHints.newPassword],
            textInputAction: TextInputAction.next,
            onChanged: changed,
          ),
          if (_password.text.isNotEmpty)
            PasswordStrengthMeter(password: _password.text),
          const SizedBox(height: AppSpacing.lg),
          AppTextField(
            controller: _confirm,
            enabled: !_busy,
            label: loc.loginConfirmPasswordLabel,
            hint: loc.loginConfirmPasswordHint,
            obscure: true,
            autofillHints: const [AutofillHints.newPassword],
            textInputAction: TextInputAction.done,
            errorText: !_matches && _confirm.text.isNotEmpty
                ? loc.loginErrorPasswordMismatch
                : null,
            onChanged: changed,
            onSubmitted: (_) => _reset(),
          ),
          NChatRegistrationError(_message(loc, _error)),
          const SizedBox(height: AppSpacing.xxl),
          NChatRegistrationButton(
            label: loc.ahPassword,
            loading: _busy,
            onPressed: submit,
          ),
          TextButton(
            onPressed: _busy ? null : widget.onLogin,
            child: Text(loc.loginToLogin),
          ),
        ],
      ),
    );
  }
}
