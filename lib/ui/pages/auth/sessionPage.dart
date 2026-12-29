import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:kumaanime/core/app/runtimeDatas.dart';
import 'package:kumaanime/core/auth/providers/auth_provider.dart';
import 'package:kumaanime/core/auth/services/password_policy.dart';
import 'package:kumaanime/core/auth/services/username_policy.dart';
import 'package:kumaanime/core/monetization/referralService.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/ui/android/pages/auth/widgets/passwordStrengthMeter.dart';
import 'package:kumaanime/ui/android/pages/auth/widgets/usernameField.dart';
import 'package:kumaanime/ui/android/pages/monetization/monetizationWidgets.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:provider/provider.dart';

Future<bool> confirmSignOut(BuildContext context, AuthProvider auth) async {
  final loc = AppLocalizations.of(context);
  final uid = auth.user?.uid;
  if (uid == null || auth.isBusy || auth.isAnonymous) return false;
  final confirmed = await AppDialog.confirm(
    context,
    title: loc.ncLogOut,
    body: loc.sessionLogoutConfirm,
    confirmLabel: loc.ncLogOut,
    cancelLabel: loc.ncCancel,
    danger: true,
  );
  if (!confirmed || !context.mounted || auth.user?.uid != uid || auth.isBusy)
    return false;
  try {
    await auth.logout();
    return true;
  } on Exception {
    if (context.mounted) AppNotification.error(loc.loginErrorGeneric);
    return false;
  }
}

enum _Mode { login, register, reset }

class SessionPage extends StatefulWidget {
  const SessionPage({super.key});
  @override
  State<SessionPage> createState() => _SessionPageState();
}

class _SessionPageState extends State<SessionPage> {
  final _identifier = TextEditingController();
  final _password = TextEditingController();
  final _confirm = TextEditingController();
  final _name = TextEditingController();
  final _username = TextEditingController();
  final _referral = TextEditingController();
  final _scroll = ScrollController();
  _Mode _mode = _Mode.login;
  String? _error;
  bool _submitting = false;
  bool _available = false;
  bool _sent = false;

  @override
  void dispose() {
    for (final field in [
      _identifier,
      _password,
      _confirm,
      _name,
      _username,
      _referral,
    ]) {
      field.dispose();
    }
    _scroll.dispose();
    super.dispose();
  }

  void _switch(_Mode target) {
    FocusScope.of(context).unfocus();
    _scroll.jumpTo(0);
    _password.clear();
    _confirm.clear();
    _username.clear();
    if (target != _Mode.login && !_identifier.text.contains('@'))
      _identifier.clear();
    setState(() {
      _mode = target;
      _error = null;
      _available = _sent = false;
    });
    if (target == _Mode.register) {
      ReferralService.instance.pendingCode().then((code) {
        if (mounted && code != null && _referral.text.isEmpty)
          _referral.text = code;
      });
    }
  }

  String _failure(AppLocalizations loc, String? code) => switch (code) {
    'invalid-email' => loc.loginErrorInvalidEmail,
    'user-not-found' ||
    'wrong-password' ||
    'username-not-found' ||
    'invalid-credential' => loc.loginErrorWrongPassword,
    'email-already-in-use' ||
    'credential-already-in-use' => loc.loginErrorEmailInUse,
    'weak-password' => loc.loginErrorWeakPassword,
    'invalid-username' => loc.loginErrorUsernameInvalid,
    'invalid-display-name' => loc.epDisplayNameInvalid,
    'username-already-in-use' => loc.loginErrorUsernameTaken,
    'too-many-requests' => loc.loginErrorTooMany,
    'unsupported-second-factor' => loc.nsAuthenticatorUnavailable,
    'cancelled-second-factor' => loc.nsAuthenticatorCancelled,
    'network-request-failed' ||
    'username-lookup-failed' => loc.loginErrorNetwork,
    _ => loc.loginErrorGeneric,
  };

  String? _validate(AppLocalizations loc) {
    final id = _identifier.text.trim();
    if (id.isEmpty || (_mode != _Mode.reset && _password.text.isEmpty))
      return loc.loginErrorEmptyFields;
    if (_mode != _Mode.login &&
        (!id.contains('@') || id.startsWith('@') || id.endsWith('@')))
      return loc.loginErrorInvalidEmail;
    if (_mode != _Mode.register) return null;
    if (_name.text.trim().isEmpty || _username.text.trim().isEmpty)
      return loc.loginErrorEmptyFields;
    if (!DisplayNamePolicy.validate(_name.text).ok)
      return loc.epDisplayNameInvalid;
    if (!_available) return loc.loginErrorUsernameInvalid;
    if (!PasswordPolicy.evaluate(_password.text).meetsMinimum)
      return loc.loginErrorWeakPassword;
    if (_password.text != _confirm.text) return loc.loginErrorPasswordMismatch;
    if (_referral.text.trim().isNotEmpty &&
        ReferralService.normalizeCode(_referral.text) == null) {
      return MonoStatus.reasonText(loc, 'invalid_code');
    }
    return null;
  }

  Future<void> _submit(AuthProvider auth) async {
    if (_submitting || auth.isBusy || auth.isRestoring) return;
    final loc = AppLocalizations.of(context);
    FocusScope.of(context).unfocus();
    final error = _validate(loc);
    setState(() {
      _error = error;
      _submitting = error == null;
    });
    if (error != null) return;
    final id = _identifier.text.trim();
    try {
      final ok = switch (_mode) {
        _Mode.login => await auth.signInWithEmailPassword(id, _password.text),
        _Mode.register => await auth.registerWithEmailPassword(
          id,
          _password.text,
          _name.text.trim(),
          username: UsernamePolicy.normalize(_username.text),
        ),
        _Mode.reset => await auth.sendPasswordReset(id),
      };
      if (!mounted) return;
      if (_mode == _Mode.reset && (ok || auth.errorCode == 'user-not-found')) {
        setState(() => _sent = true);
        return;
      }
      if (!ok) {
        setState(() => _error = _failure(loc, auth.errorCode));
        return;
      }
      TextInput.finishAutofillContext();
      if (_mode == _Mode.register && _referral.text.trim().isNotEmpty) {
        try {
          final result = await ReferralService.instance.claim(
            _referral.text.trim(),
          );
          if (result.accepted) {
            AppNotification.success(loc.orbsClaimAccepted);
          } else {
            AppNotification.warning(MonoStatus.reasonText(loc, result.reason));
          }
        } on Exception catch (e) {
          AppNotification.warning(MonoStatus.error(loc, e));
        }
      }
      if (mounted && ModalRoute.isCurrentOf(context) == true)
        Navigator.pop(context, true);
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.appColors;
    final auth = context.watch<AuthProvider?>();
    final loc = AppLocalizations.of(context);
    final login = _mode == _Mode.login;
    final register = _mode == _Mode.register;
    final reset = _mode == _Mode.reset;
    final busy =
        _submitting || (auth?.isBusy ?? false) || (auth?.isRestoring ?? false);
    final title = login
        ? loc.loginWelcomeTitle
        : register
        ? loc.registerTitle
        : loc.loginForgotPassword;
    final hint = login
        ? loc.loginWelcomeSubtitle
        : register
        ? loc.registerSubtitle
        : loc.loginResetEnterEmail;
    final submit = auth == null || busy ? null : () => _submit(auth);
    return PopScope(
      canPop: !_submitting,
      child: Scaffold(
        appBar: AppBar(
          leading: CloseButton(
            onPressed: () => Navigator.maybePop(context, false),
          ),
          title: const Text(appName),
          centerTitle: true,
        ),
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 496),
              child: SingleChildScrollView(
                controller: _scroll,
                padding: const EdgeInsets.fromLTRB(24, 12, 24, 32),
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                child: AutofillGroup(
                  onDisposeAction: AutofillContextAction.cancel,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (login)
                        const Align(
                          alignment: Alignment.centerLeft,
                          child: Padding(
                            padding: EdgeInsets.only(bottom: AppSpacing.md),
                            child: NovaMark(size: 56),
                          ),
                        ),
                      AnimatedSwitcher(
                        duration: AppAnimations.normal,
                        child: Align(
                          key: ValueKey(_mode),
                          alignment: Alignment.centerLeft,
                          child: Text(title, style: palette.typography.display),
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        auth == null
                            ? loc.stateAuthErrorBody
                            : _sent
                            ? loc.loginResetSent
                            : hint,
                        style: palette.typography.bodySub,
                      ),
                      if (auth != null && !_sent) ...[
                        if (register) ...[
                          const SizedBox(height: 20),
                          AppTextField(
                            controller: _name,
                            enabled: !busy,
                            label: loc.loginDisplayNameLabel,
                            hint: loc.loginDisplayNameHint,
                            maxLength: DisplayNamePolicy.maxLength,
                            textInputAction: TextInputAction.next,
                            autofillHints: const [AutofillHints.nickname],
                          ),
                          const SizedBox(height: 12),
                          UsernameAvailabilityField(
                            controller: _username,
                            enabled: !busy,
                            exceptUid: auth.user?.uid,
                            onValidityChanged: (valid) => _available = valid,
                          ),
                        ],
                        const SizedBox(height: 20),
                        AppTextField(
                          key: ValueKey('identifier-$_mode'),
                          controller: _identifier,
                          label: login
                              ? loc.loginIdentifierLabel
                              : loc.loginEmailLabel,
                          hint: login
                              ? loc.loginIdentifierHint
                              : loc.loginEmailHint,
                          enabled: !busy,
                          prefixIcon: Icons.alternate_email_rounded,
                          keyboardType: TextInputType.emailAddress,
                          autofillHints: [
                            login
                                ? AutofillHints.username
                                : AutofillHints.email,
                          ],
                          textInputAction: reset
                              ? TextInputAction.done
                              : TextInputAction.next,
                          onSubmitted: reset ? (_) => submit?.call() : null,
                        ),
                        if (!reset) ...[
                          const SizedBox(height: 12),
                          AppTextField(
                            key: ValueKey('password-$_mode'),
                            controller: _password,
                            enabled: !busy,
                            obscure: true,
                            label: loc.loginPasswordLabel,
                            hint: loc.loginPasswordHint,
                            prefixIcon: Icons.lock_outline_rounded,
                            autofillHints: [
                              register
                                  ? AutofillHints.newPassword
                                  : AutofillHints.password,
                            ],
                            textInputAction: register
                                ? TextInputAction.next
                                : TextInputAction.done,
                            onSubmitted: login ? (_) => submit?.call() : null,
                          ),
                        ],
                        if (register) ...[
                          ValueListenableBuilder(
                            valueListenable: _password,
                            builder: (_, value, __) =>
                                PasswordStrengthMeter(password: value.text),
                          ),
                          const SizedBox(height: 12),
                          AppTextField(
                            controller: _confirm,
                            enabled: !busy,
                            obscure: true,
                            label: loc.loginConfirmPasswordLabel,
                            hint: loc.loginConfirmPasswordHint,
                            textInputAction: TextInputAction.next,
                          ),
                          const SizedBox(height: 12),
                          AppTextField(
                            controller: _referral,
                            enabled: !busy,
                            label: loc.registerReferralLabel,
                            hint: loc.registerReferralHint,
                            onSubmitted: (_) => submit?.call(),
                          ),
                        ],
                        if (login)
                          Align(
                            alignment: Alignment.centerRight,
                            child: TextButton(
                              onPressed: busy
                                  ? null
                                  : () => _switch(_Mode.reset),
                              child: Text(loc.loginForgotPassword),
                            ),
                          ),
                        if (_error != null)
                          Semantics(
                            liveRegion: true,
                            child: Padding(
                              padding: const EdgeInsets.only(top: 12),
                              child: Text(
                                _error!,
                                style: palette.typography.bodySub.copyWith(
                                  color: palette.danger,
                                ),
                              ),
                            ),
                          ),
                        const SizedBox(height: 16),
                        AppButton.primary(
                          label: login
                              ? loc.loginSubmit
                              : register
                              ? loc.registerSubmit
                              : loc.sessionSendReset,
                          loading: busy,
                          onPressed: submit,
                          expand: true,
                        ),
                      ],
                      if (auth != null)
                        TextButton(
                          onPressed: busy
                              ? null
                              : () => _switch(
                                  login ? _Mode.register : _Mode.login,
                                ),
                          child: Text(
                            login ? loc.loginToRegister : loc.loginToLogin,
                          ),
                        ),
                      TextButton(
                        onPressed: _submitting
                            ? null
                            : () => Navigator.maybePop(context, false),
                        child: Text(loc.authLinkContinue),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
