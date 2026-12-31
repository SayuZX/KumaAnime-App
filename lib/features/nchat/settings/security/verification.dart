import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:kumaanime/core/auth/services/nova_auth_api.dart';
import 'package:kumaanime/core/auth/services/password_policy.dart';
import 'package:kumaanime/core/monetization/novaFunctions.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

import 'device_protection.dart';
import 'session_client.dart';
import 'totp.dart';

String securityError(AppLocalizations loc, Object error) {
  if (error is ScreenCaptureActive) return loc.ntNativeCaptureBlocked;
  final code = switch (error) {
    FirebaseAuthException e => e.code,
    NovaMemberException e => e.code,
    _ => '',
  };
  return switch (code) {
    'invalid-credential' || 'wrong-password' => loc.loginErrorWrongPassword,
    'too-many-requests' || 'resource-exhausted' => loc.loginErrorTooMany,
    'weak-password' => loc.loginErrorWeakPassword,
    'unauthenticated' || 'requires-recent-login' => loc.ahSignInAgain,
    'unsupported-second-factor' ||
    'operation-not-allowed' => loc.nsAuthenticatorUnavailable,
    'cancelled-second-factor' => loc.nsAuthenticatorCancelled,
    'unverified-email' => loc.ahVerifyEmail,
    'google-cancelled' => loc.nsAuthenticatorCancelled,
    'google-unavailable' => loc.nrGoogleUnavailable,
    'google-mismatch' => loc.nrGoogleMismatch,
    'network-request-failed' => loc.loginErrorNetwork,
    'user-token-expired' || 'user-mismatch' => loc.ahSignInAgain,
    _ => novaErrorText(loc, error, fallback: loc.loginErrorGeneric),
  };
}

Future<bool> verifyIdentity(
  BuildContext context,
  String uid,
  String reason, {
  bool passwordChange = false,
  bool credentials = false,
}) async {
  if (NChatSessionClient.instance.owner != uid) return false;
  final message = AppLocalizations.of(context).ntNativeCaptureBlocked;
  return DeviceProtection.instance.sensitive(() async {
    if (!context.mounted || NChatSessionClient.instance.owner != uid) {
      return false;
    }
    ModalRoute<dynamic>? route;
    final verified = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (overlay) {
        route = ModalRoute.of(overlay);
        return _VerifyIdentity(
          uid: uid,
          reason: reason,
          change: passwordChange,
          credentials: credentials || passwordChange,
        );
      },
    );
    await route?.completed;
    return verified == true &&
        (passwordChange || NChatSessionClient.instance.owner == uid);
  }, captureMessage: message);
}

class _VerifyIdentity extends StatefulWidget {
  const _VerifyIdentity({
    required this.uid,
    required this.reason,
    required this.change,
    required this.credentials,
  });
  final String uid, reason;
  final bool change, credentials;
  @override
  State<_VerifyIdentity> createState() => _VerifyIdentityState();
}

class _VerifyIdentityState extends State<_VerifyIdentity> {
  late final _needsPassword = NChatSessionClient.instance.user?.providerData
      .any((provider) => provider.providerId == 'password') == true;
  final _current = TextEditingController();
  final _next = TextEditingController();
  final _confirm = TextEditingController();
  bool _busy = false;
  bool _changingPassword = false;
  bool _ended = false;
  String? _error;
  late final StreamSubscription<User?> _account;

  @override
  void initState() {
    super.initState();
    _account = FirebaseAuth.instance.authStateChanges().listen((user) {
      if (!mounted || (user?.uid == widget.uid && user?.isAnonymous == false)) return;
      // A successful password change revokes this installation too.
      if (_changingPassword && user == null) return;
      _finish(false);
    });
  }

  void _finish(bool accepted) {
    if (_ended || !mounted) return;
    _ended = true;
    final route = ModalRoute.of<bool>(context);
    if (route == null || !route.isActive) return;
    if (route.isCurrent) {
      route.navigator!.pop(accepted);
    } else {
      route.navigator!.removeRoute(route, accepted);
    }
  }

  @override
  void dispose() {
    _account.cancel();
    _current.dispose();
    _next.dispose();
    _confirm.dispose();
    super.dispose();
  }

  Future<void> _verify() async {
    if (_busy || _ended) return;
    if (NChatSessionClient.instance.owner != widget.uid) {
      _finish(false);
      return;
    }
    final loc = AppLocalizations.of(context);
    final validation = switch (widget.change) {
      _ when _needsPassword && _current.text.isEmpty => loc.loginErrorEmptyFields,
      true when !PasswordPolicy.evaluate(_next.text).meetsMinimum =>
        loc.loginErrorWeakPassword,
      true when _next.text != _confirm.text => loc.loginErrorPasswordMismatch,
      true when _next.text == _current.text => loc.ahSamePassword,
      _ => null,
    };
    if (validation != null) {
      setState(() => _error = validation);
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final client = NChatSessionClient.instance;
      await client.reauthenticate(widget.uid, _current.text, (resolver) async {
        if (!mounted || _ended || client.owner != widget.uid) return null;
        return resolveAuthenticator(context, resolver);
      }, credentials: widget.credentials);
      if (!mounted || _ended || client.owner != widget.uid) return;
      if (widget.change) {
        _changingPassword = true;
        await NovaAuthApi.changePassword(client.user!, _next.text);
        if (!mounted || _ended) return;
      }
      _finish(client.owner == widget.uid || (widget.change && client.owner == null));
    } on Exception catch (error) {
      if (!mounted || _ended) return;
      if (NChatSessionClient.instance.owner != widget.uid) {
        _finish(false);
        return;
      }
      setState(() => _error = securityError(loc, error));
    } finally {
      _changingPassword = false;
      if (mounted && !_ended) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    Widget field(
      TextEditingController controller,
      String label, {
      bool last = false,
    }) => TextField(
      controller: controller,
      enabled: !_busy,
      obscureText: true,
      enableSuggestions: false,
      autocorrect: false,
      autofillHints: [
        controller == _current
            ? AutofillHints.password
            : AutofillHints.newPassword,
      ],
      keyboardType: TextInputType.visiblePassword,
      textInputAction: last ? TextInputAction.done : TextInputAction.next,
      onSubmitted: last ? (_) => _verify() : null,
      decoration: InputDecoration(labelText: label),
    );
    return PopScope(
      canPop: !_busy,
      child: AlertDialog(
        scrollable: true,
        title: Text(widget.reason, style: AppTypography.title),
        content: AutofillGroup(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(_needsPassword ? loc.ahVerifyPassword : loc.nrGoogleVerify, style: AppTypography.bodySub),
              if (_needsPassword)
                field(_current, loc.loginPasswordLabel, last: !widget.change),
              if (widget.change) ...[
                field(_next, loc.ahNewPassword),
                field(_confirm, loc.loginConfirmPasswordLabel, last: true),
              ],
              if (_error != null)
                Semantics(
                  liveRegion: true,
                  child: Text(
                    _error!,
                    style: AppTypography.bodySub.copyWith(
                      color: context.appColors.danger,
                    ),
                  ),
                ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: _busy ? null : () => Navigator.pop(context),
            child: Text(loc.ncCancel),
          ),
          FilledButton(
            onPressed: _busy ? null : _verify,
            child: _busy
                ? const AppLoading(size: AppIconSize.md)
                : Text(widget.change ? loc.ncSave : loc.ahVerify),
          ),
        ],
      ),
    );
  }
}
