import 'package:flutter/services.dart';
import 'package:kumaanime/core/app/runtimeDatas.dart';
import 'package:kumaanime/core/auth/providers/auth_provider.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/nchat/settings/security/protection.dart';
import 'package:kumaanime/features/registration/registration.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/messages/androidMessagesPage.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatFontScope.dart';
import 'package:material_ui/material_ui.dart';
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

enum _Mode { login, reset, welcome, account, activate }

class SessionPage extends StatefulWidget {
  const SessionPage({
    super.key,
    this.fromChat = false,
    this.startRegistration = false,
    this.resumeUid,
    this.heroTag,
  });

  /// A caller already hosting AndroidMessagesPage must regain control rather
  /// than receiving another copy of the inbox on top of its own workspace.
  final bool fromChat, startRegistration;
  final String? resumeUid;
  final Object? heroTag;

  @override
  State<SessionPage> createState() => _SessionPageState();
}

class _SessionPageState extends State<SessionPage> {
  final _identifier = TextEditingController();
  final _password = TextEditingController();
  final _scroll = ScrollController();
  late _Mode _mode = widget.startRegistration || widget.resumeUid != null
      ? _Mode.account
      : _Mode.login;
  String? _error;
  bool _submitting = false;
  bool _existing = false;
  bool _googleSetup = false;
  String? _resumeUid;

  @override
  void initState() {
    super.initState();
    _resumeUid = widget.resumeUid;
    final auth = context.read<AuthProvider?>();
    if (auth == null || _resumeUid != null) return;
    if (auth.isLoggedIn) _mode = _Mode.activate;
    if (!widget.startRegistration) _restoreRegistration(auth);
  }

  Future<void> _restoreRegistration(AuthProvider auth) async {
    if (auth.isRestoring) await auth.initialize();
    final owner = auth.user?.uid;
    if (owner == null || !mounted) return;
    final pending = await const RegistrationCheckpoints().challenge(owner);
    if (!mounted ||
        auth.user?.uid != owner ||
        _submitting ||
        auth.isBusy ||
        _identifier.text.isNotEmpty ||
        _password.text.isNotEmpty ||
        (_mode != _Mode.login && _mode != _Mode.activate))
      return;
    if (pending != null &&
        (auth.isLoggedIn
            ? auth.user?.email?.toLowerCase() == pending.email
            : pending.key != null)) {
      setState(() {
        _resumeUid = auth.isLoggedIn ? owner : null;
        _mode = _Mode.account;
      });
    } else if (auth.isLoggedIn && _mode == _Mode.login) {
      _close(true);
    }
  }

  @override
  void dispose() {
    _identifier.dispose();
    _password.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _switch(_Mode target) {
    FocusScope.of(context).unfocus();
    if (_scroll.hasClients) _scroll.jumpTo(0);
    _password.clear();
    if (target != _Mode.login && !_identifier.text.contains('@'))
      _identifier.clear();
    setState(() {
      _mode = target;
      _error = null;
      _existing = false;
    });
  }

  void _close(bool signedIn) {
    if (ModalRoute.isCurrentOf(context) == true)
      Navigator.pop(context, signedIn);
  }

  void _registered() {
    TextInput.finishAutofillContext();
    _close(true);
  }

  void _googleProfile() {
    _googleSetup = true;
    _switch(_Mode.activate);
  }

  String _failure(AppLocalizations loc, String? code) => switch (code) {
    'invalid-email' => loc.loginErrorInvalidEmail,
    'user-not-found' ||
    'wrong-password' ||
    'username-not-found' ||
    'invalid-credential' => loc.loginErrorWrongPassword,
    'too-many-requests' => loc.loginErrorTooMany,
    'unsupported-second-factor' => loc.nsAuthenticatorUnavailable,
    'cancelled-second-factor' => loc.nsAuthenticatorCancelled,
    'network-request-failed' ||
    'username-lookup-failed' => loc.loginErrorNetwork,
    _ => loc.loginErrorGeneric,
  };

  Future<void> _submit(AuthProvider auth) async {
    if (_submitting || auth.isBusy || auth.isRestoring) return;
    if (auth.isLoggedIn) {
      _close(true);
      return;
    }
    final loc = AppLocalizations.of(context);
    FocusScope.of(context).unfocus();
    final id = _identifier.text.trim();
    final error = id.isEmpty || _password.text.isEmpty
        ? loc.loginErrorEmptyFields
        : null;
    setState(() {
      _error = error;
      _submitting = error == null;
    });
    if (error != null) return;
    try {
      final ok = await auth.signInWithEmailPassword(id, _password.text);
      if (!mounted) return;
      if (!ok) {
        setState(() => _error = _failure(loc, auth.errorCode));
        return;
      }
      TextInput.finishAutofillContext();
      _close(true);
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider?>();
    final loc = AppLocalizations.of(context);
    if (_mode == _Mode.activate) {
      void leave() => _close(auth?.isLoggedIn == true);
      return PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) leave();
        },
        child: Scaffold(
          body: NChatLockGate(
            child: NChatFontScope(
              child: _googleSetup && auth?.isLoggedIn == true
                  ? NovaMemberSetup(owner: auth!.user!.uid, onClose: leave)
                  : AndroidMessagesPage(onBack: leave),
            ),
          ),
        ),
      );
    }
    if (_mode == _Mode.welcome) {
      return NChatWelcome(
        onBack: () => _switch(_Mode.login),
        onStart: () =>
            _switch(auth?.isLoggedIn == true ? _Mode.activate : _Mode.account),
        onLogin: () => _switch(_Mode.login),
        extra: TextButton(
          onPressed: () => _close(false),
          child: Text(loc.authLinkContinue),
        ),
      );
    }
    if (_mode == _Mode.reset && auth != null) {
      return NovaPasswordRecoveryView(
        initialEmail: _identifier.text,
        onLogin: () => _switch(_Mode.login),
      );
    }
    if (_mode == _Mode.account && auth != null) {
      return RegistrationAccount(
        auth: auth,
        initialEmail: _identifier.text,
        linkedUid: _resumeUid,
        fromChat: widget.fromChat,
        onGoogleProfile: _googleProfile,
        heroTag: widget.heroTag,
        onBack: () {
          if (widget.fromChat || auth.isLoggedIn) {
            _close(auth.isLoggedIn);
          } else {
            _switch(_Mode.welcome);
          }
        },
        onLogin: (email) {
          _identifier.text = email;
          _switch(_Mode.login);
        },
        onExisting: (email) {
          _identifier.text = email;
          _switch(_Mode.login);
          _existing = true;
        },
        onComplete: _registered,
      );
    }
    final palette = context.appColors;
    final busy =
        _submitting || (auth?.isBusy ?? false) || (auth?.isRestoring ?? false);
    final submit = auth == null || busy ? null : () => _submit(auth);
    return PopScope(
      canPop: !busy,
      child: Scaffold(
        appBar: AppBar(
          leading: CloseButton(onPressed: busy ? null : () => _close(false)),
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
                  child: Theme(
                    data: novaAuthenticationTheme(context),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const Align(
                          alignment: AlignmentDirectional.centerStart,
                          child: Padding(
                            padding: EdgeInsets.only(bottom: AppSpacing.md),
                            child: NovaMark(size: 56),
                          ),
                        ),
                        AppSwap(
                          child: Align(
                            key: ValueKey(_mode),
                            alignment: AlignmentDirectional.centerStart,
                            child: Text(
                              loc.loginWelcomeTitle,
                              style: palette.typography.display,
                            ),
                          ),
                        ),
                        const SizedBox(height: AppSpacing.sm),
                        Text(
                          auth == null
                              ? loc.stateAuthErrorBody
                              : _existing
                              ? loc.nrAlreadyLinked
                              : loc.loginWelcomeSubtitle,
                          style: palette.typography.bodySub,
                        ),
                        if (auth != null) ...[
                          const SizedBox(height: AppSpacing.xxl),
                          AppTextField(
                            key: ValueKey('identifier-$_mode'),
                            controller: _identifier,
                            label: loc.loginIdentifierLabel,
                            hint: loc.loginIdentifierHint,
                            enabled: !busy,
                            prefixIcon: Icons.alternate_email_rounded,
                            keyboardType: TextInputType.emailAddress,
                            autofillHints: const [AutofillHints.username],
                            textInputAction: TextInputAction.next,
                          ),
                          const SizedBox(height: AppSpacing.md),
                          AppTextField(
                            key: ValueKey('password-$_mode'),
                            controller: _password,
                            enabled: !busy,
                            obscure: true,
                            label: loc.loginPasswordLabel,
                            hint: loc.loginPasswordHint,
                            prefixIcon: Icons.lock_outline_rounded,
                            autofillHints: const [AutofillHints.password],
                            textInputAction: TextInputAction.done,
                            onSubmitted: (_) => submit?.call(),
                          ),
                          Align(
                            alignment: AlignmentDirectional.centerEnd,
                            child: TextButton(
                              onPressed: busy
                                  ? null
                                  : () => _switch(_Mode.reset),
                              child: Text(loc.loginForgotPassword),
                            ),
                          ),
                          NChatRegistrationError(_error),
                          const SizedBox(height: AppSpacing.lg),
                          AppButton.primary(
                            label: loc.loginSubmit,
                            loading: _submitting,
                            onPressed: submit,
                            expand: true,
                          ),
                          NovaGoogleSignInButton(
                            auth: auth,
                            disabled: busy,
                            onSignedIn: (setup) =>
                                setup ? _googleProfile() : _close(true),
                            onExisting: (email) {
                              _identifier.text = email;
                              _switch(_Mode.login);
                              _existing = true;
                            },
                          ),
                          TextButton(
                            onPressed: busy
                                ? null
                                : () => _switch(_Mode.welcome),
                            child: Text(loc.loginToRegister),
                          ),
                        ],
                        TextButton(
                          onPressed: busy ? null : () => _close(false),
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
      ),
    );
  }
}
