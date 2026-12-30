import 'dart:async';

import 'package:flutter/services.dart';
import 'package:kumaanime/core/auth/providers/auth_provider.dart';
import 'package:kumaanime/core/auth/services/password_policy.dart';
import 'package:kumaanime/core/monetization/referralService.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/auth/widgets/passwordStrengthMeter.dart';
import 'package:kumaanime/ui/android/pages/monetization/monetizationWidgets.dart';
import 'package:material_ui/material_ui.dart';

import 'checkpoint.dart';
import 'components.dart';
import 'controller.dart';
import 'email_verification.dart';
import 'google_auth.dart';
import 'profile.dart';
import 'verification.dart';
import 'verification_field.dart';

class RegistrationAccount extends StatefulWidget {
  const RegistrationAccount({
    super.key,
    required this.auth,
    required this.onBack,
    required this.onLogin,
    required this.onExisting,
    required this.onComplete,
    this.initialEmail = '',
    this.fromChat = false,
    this.onGoogleProfile,
    this.linkedUid,
    this.heroTag,
    this.checkpoints = const RegistrationCheckpoints(),
    this.verification = const RegistrationVerification(),
    this.isTaken,
  });
  final AuthProvider auth;
  final String initialEmail;
  final bool fromChat;
  final VoidCallback? onGoogleProfile;
  final String? linkedUid;
  final Object? heroTag;
  final VoidCallback onBack, onComplete;
  final ValueChanged<String> onLogin, onExisting;
  final RegistrationCheckpoints checkpoints;
  final RegistrationVerification verification;
  final Future<bool> Function(String handle, String owner)? isTaken;

  @override
  State<RegistrationAccount> createState() => _RegistrationAccountState();
}

class _RegistrationAccountState extends State<RegistrationAccount> {
  late final _address = TextEditingController(text: widget.initialEmail);
  final _password = TextEditingController();
  final _confirm = TextEditingController();
  final _username = TextEditingController();
  final _name = TextEditingController();
  final _referral = TextEditingController();
  late final _form = Listenable.merge([_password, _confirm, _referral]);
  late final NovaRegistrationController _flow;
  bool _showReferral = false;
  bool _claiming = false;
  bool _resuming = true;

  @override
  void initState() {
    super.initState();
    _flow = NovaRegistrationController(
      auth: widget.auth,
      linkedUid: widget.linkedUid,
      fromChat: widget.fromChat,
      checkpoints: widget.checkpoints,
      verification: widget.verification,
      onExisting: widget.onExisting,
      onComplete: _complete,
    );
    unawaited(_resume());
    if (widget.linkedUid == null) unawaited(_loadReferral());
  }

  Future<void> _resume() async {
    await _flow.resume();
    if (!mounted) return;
    if (_flow.email.isNotEmpty) _address.text = _flow.email;
    setState(() => _resuming = false);
  }

  Future<void> _loadReferral() async {
    final code = await ReferralService.instance.pendingCode();
    if (!mounted || code == null || _referral.text.isNotEmpty) return;
    _referral.text = code;
    setState(() => _showReferral = true);
  }

  Future<void> _complete() async {
    if (!mounted || _claiming) return;
    _claiming = true;
    final loc = AppLocalizations.of(context);
    final code = _referral.text.trim();
    if (code.isNotEmpty && widget.auth.user?.uid == _flow.uid) {
      try {
        final result = await ReferralService.instance
            .claim(code)
            .timeout(const Duration(seconds: 15));
        if (!mounted || widget.auth.user?.uid != _flow.uid) return;
        if (result.accepted) {
          AppNotification.success(loc.orbsClaimAccepted);
        } else {
          AppNotification.warning(MonoStatus.reasonText(loc, result.reason));
        }
      } on Exception catch (error) {
        if (mounted) AppNotification.warning(MonoStatus.error(loc, error));
      }
    }
    if (mounted && widget.auth.user?.uid == _flow.uid) {
      AppNotification.success(loc.nrReady(widget.auth.user!.resolvedName));
      widget.onComplete();
    }
  }

  @override
  void dispose() {
    _flow.dispose();
    for (final field in [
      _address,
      _password,
      _confirm,
      _name,
      _username,
      _referral,
    ]) {
      field.dispose();
    }
    super.dispose();
  }

  String? _error(AppLocalizations loc) => switch (_flow.error) {
    null => null,
    'invalid-email' => loc.loginErrorInvalidEmail,
    'invalid-code' => loc.nrInvalidCode,
    'expired' => loc.nrExpired,
    'registration-expired' => loc.nrVerifyExpired,
    'verification-required' => _flow.linked ? loc.nrVerifyLater : loc.nrExpired,
    'weak-password' => loc.loginErrorWeakPassword,
    'invalid-username' => loc.loginErrorUsernameInvalid,
    'invalid-display-name' => loc.epDisplayNameInvalid,
    'username-already-in-use' => null,
    'too-many-requests' => loc.loginErrorTooMany,
    'account-changed' || 'no-current-user' => loc.nrAccountChanged,
    'username-lookup-failed' ||
    'network' ||
    'network-request-failed' => loc.loginErrorNetwork,
    _ => loc.nrUnavailable,
  };

  void _back() {
    if (_flow.busy || _claiming || widget.auth.isBusy) return;
    FocusScope.of(context).unfocus();
    if (_flow.step == AccountStep.password) {
      _changeAddress();
    } else {
      widget.onBack();
    }
  }

  void _changeAddress() {
    if (_flow.busy || _flow.linked) return;
    _password.clear();
    _confirm.clear();
    _name.clear();
    _username.clear();
    unawaited(_flow.changeAddress());
  }

  Future<void> _submitCredentials() async {
    FocusScope.of(context).unfocus();
    await _flow.submitCredentials(_password.text);
    if (!mounted || _flow.step == AccountStep.password) return;
    _password.clear();
    _confirm.clear();
  }

  Future<void> _verify(String code) async {
    await _flow.verify(code);
    if (!mounted || _flow.error != null) return;
    HapticFeedback.selectionClick();
  }

  Future<void> _register() async {
    FocusScope.of(context).unfocus();
    await _flow.register(name: _name.text, username: _username.text);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([_flow, widget.auth]),
    builder: (context, _) {
      final loc = AppLocalizations.of(context);
      final step = _flow.step;
      final stage = switch (step) {
        AccountStep.email => 2,
        AccountStep.password => 3,
        AccountStep.code => 4,
        AccountStep.identity => 5,
        AccountStep.linked => 6,
        AccountStep.ready => 7,
      };
      return PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) _back();
        },
        child: AutofillGroup(
          onDisposeAction: AutofillContextAction.cancel,
          child: NChatOnboardingScaffold(
            step: stage,
            heroTag: widget.heroTag,
            onBack: _flow.busy ? null : _back,
            child: NChatRegistrationStep(
              key: ValueKey(step),
              child: switch (step) {
                AccountStep.email => _emailStep(loc),
                AccountStep.code => Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    NChatRegistrationHeader(
                      title: loc.nrVerify,
                      description: loc.nrCodeHint(_flow.email),
                    ),
                    const SizedBox(height: AppSpacing.xxxl),
                    VerificationRefresh(
                      refresh: _flow.refreshVerification,
                      child: NChatVerificationField(
                        busy: _flow.busy,
                        error: _error(loc),
                        resendAt: _flow.resendAt,
                        onVerify: _verify,
                        onResend: _flow.resend,
                        onChangeAddress: _flow.linked ? null : _changeAddress,
                      ),
                    ),
                  ],
                ),
                AccountStep.password => _passwordStep(loc),
                AccountStep.identity => Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        AppIcon(
                          AppIcons.checkmarkCircle02,
                          color: context.appColors.success,
                        ),
                        const SizedBox(width: AppSpacing.sm),
                        Expanded(
                          child: Text(
                            loc.nrVerified,
                            style: context.appColors.typography.bodyStrong,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: AppSpacing.lg),
                    NChatRegistrationHeader(
                      title: loc.nrIdentity,
                      description: loc.nrIdentityHint,
                    ),
                    const SizedBox(height: AppSpacing.xxxl),
                    RegistrationIdentity(
                      name: _name,
                      username: _username,
                      uid: _flow.uid!,
                      busy: _flow.busy,
                      rejected: _flow.rejectedHandle ?? '',
                      error: _error(loc),
                      isTaken: widget.isTaken,
                      onSubmit: _register,
                      label: loc.registerSubmit,
                    ),
                  ],
                ),
                AccountStep.linked || AccountStep.ready => Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    NChatRegistrationHeader(
                      title: loc.nrFinishVerification,
                      description: loc.nrVerifyLater,
                    ),
                    NChatRegistrationError(_error(loc)),
                    const SizedBox(height: AppSpacing.xxxl),
                    NChatRegistrationButton(
                      label: _flow.busy || _claiming
                          ? loc.nrFinishVerification
                          : loc.retry,
                      loading: _flow.busy || _claiming,
                      onPressed: _flow.retryConfirm,
                    ),
                    if (!_flow.busy && !_claiming)
                      TextButton(
                        onPressed: _back,
                        child: Text(loc.nrBackToNova),
                      ),
                  ],
                ),
              },
            ),
          ),
        ),
      );
    },
  );

  Widget _emailStep(AppLocalizations loc) => ValueListenableBuilder(
    valueListenable: _address,
    builder: (_, value, _) {
      final email = value.text.trim();
      final valid = NovaRegistrationController.validEmail(email);
      final busy = _flow.busy || widget.auth.isBusy || _claiming;
      final submit = valid && !busy ? () => _flow.enterEmail(email) : null;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          NChatRegistrationHeader(
            title: loc.nrEnterEmail,
            description: loc.nrEmailHint,
          ),
          const SizedBox(height: AppSpacing.xxxl),
          AppTextField(
            controller: _address,
            autofocus: !_resuming || !_flow.busy,
            enabled: !busy || _resuming,
            label: loc.loginEmailLabel,
            hint: loc.loginEmailHint,
            keyboardType: TextInputType.emailAddress,
            textInputAction: TextInputAction.done,
            autofillHints: const [AutofillHints.email],
            errorText: !valid && email.isNotEmpty
                ? loc.loginErrorInvalidEmail
                : null,
            onSubmitted: (_) => submit?.call(),
          ),
          NChatRegistrationError(_error(loc)),
          const SizedBox(height: AppSpacing.xxxl),
          NChatRegistrationButton(
            label: loc.cbContinue,
            loading: _flow.busy,
            onPressed: submit,
          ),
          NovaGoogleSignInButton(
            auth: widget.auth,
            disabled: busy,
            onSignedIn: (setup) => (setup
                ? widget.onGoogleProfile ?? widget.onComplete
                : widget.onComplete)(),
            onExisting: widget.onExisting,
          ),
          TextButton(
            onPressed: busy ? null : () => widget.onLogin(email),
            child: Text(loc.nrExisting),
          ),
        ],
      );
    },
  );

  Widget _passwordStep(AppLocalizations loc) => ListenableBuilder(
    listenable: _form,
    builder: (_, _) {
      final password = _password.text;
      final valid = password.length >= PasswordPolicy.minLength;
      final matches = password == _confirm.text;
      final validReferral =
          _referral.text.trim().isEmpty ||
          ReferralService.normalizeCode(_referral.text) != null;
      final submit = !valid || !matches || !validReferral || _flow.busy
          ? null
          : _submitCredentials;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          NChatRegistrationHeader(
            title: loc.nrPassword,
            description: loc.nrPasswordHint,
          ),
          const SizedBox(height: AppSpacing.xxxl),
          AppTextField(
            controller: _password,
            enabled: !_flow.busy,
            label: loc.loginPasswordLabel,
            hint: loc.passwordRuleMinLength(PasswordPolicy.minLength),
            obscure: true,
            autofocus: true,
            autofillHints: const [AutofillHints.newPassword],
            textInputAction: TextInputAction.next,
          ),
          if (password.isNotEmpty) PasswordStrengthMeter(password: password),
          const SizedBox(height: AppSpacing.lg),
          AppTextField(
            controller: _confirm,
            enabled: !_flow.busy,
            obscure: true,
            label: loc.loginConfirmPasswordLabel,
            hint: loc.loginConfirmPasswordHint,
            autofillHints: const [AutofillHints.newPassword],
            errorText: !matches && _confirm.text.isNotEmpty
                ? loc.loginErrorPasswordMismatch
                : null,
            onSubmitted: (_) => submit?.call(),
          ),
          if (!_showReferral)
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton(
                onPressed: () => setState(() => _showReferral = true),
                child: Text(loc.orbsHaveCode),
              ),
            )
          else ...[
            const SizedBox(height: AppSpacing.lg),
            AppTextField(
              controller: _referral,
              label: loc.registerReferralLabel,
              hint: loc.registerReferralHint,
              errorText: validReferral ? null : loc.monErrInvalidCode,
              onSubmitted: (_) => submit?.call(),
            ),
          ],
          NChatRegistrationError(_error(loc)),
          const SizedBox(height: AppSpacing.lg),
          if (_flow.error == 'too-many-requests' && _flow.resendAt > 0)
            ResendCountdown(
              deadline: _flow.resendAt,
              onPressed: submit,
              label: loc.nrSendCode,
            )
          else
            NChatRegistrationButton(
              label: loc.nrSendCode,
              loading: _flow.busy,
              onPressed: submit,
            ),
        ],
      );
    },
  );
}
