import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/services.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qr_flutter/qr_flutter.dart';

import 'device_protection.dart';

Future<UserCredential?> resolveAuthenticator(
  BuildContext context,
  MultiFactorResolver resolver,
) async {
  final hints = resolver.hints.whereType<TotpMultiFactorInfo>().toList(
    growable: false,
  );
  final loc = AppLocalizations.of(context);
  if (hints.isEmpty)
    throw FirebaseAuthException(code: 'unsupported-second-factor');
  final id = hints.length == 1
      ? hints.first.uid
      : await AppBottomSheet.choose<String>(
          context,
          title: loc.nsTwoFactor,
          selected: hints.first.uid,
          choices: {
            for (final (i, factor) in hints.indexed)
              factor.uid:
                  factor.displayName ?? '${loc.nsAuthenticator} ${i + 1}',
          },
        );
  if (id == null || !context.mounted) return null;
  final expected = FirebaseAuth.instance.currentUser?.uid;
  return showDialog<UserCredential>(
    context: context,
    barrierDismissible: false,
    builder: (_) => AuthenticatorPrompt<UserCredential>(
      verify: (code) async {
        final assertion = await TotpMultiFactorGenerator.getAssertionForSignIn(
          id,
          code,
        );
        if (expected != FirebaseAuth.instance.currentUser?.uid)
          throw FirebaseAuthException(code: 'user-mismatch');
        return resolver.resolveSignIn(assertion);
      },
    ),
  );
}

Future<bool> enrollAuthenticator(BuildContext context, User user) async {
  final uid = user.uid;
  if (!user.emailVerified || user.email == null)
    throw FirebaseAuthException(code: 'unverified-email');
  final session = await user.multiFactor.getSession();
  final secret = await TotpMultiFactorGenerator.generateSecret(session);
  final uri = await secret.generateQrCodeUrl(
    accountName: user.email,
    issuer: 'Nova',
  );
  if (!context.mounted || FirebaseAuth.instance.currentUser?.uid != uid)
    return false;
  return DeviceProtection.instance.sensitive(() async {
    if (!context.mounted || FirebaseAuth.instance.currentUser?.uid != uid)
      return false;
    return await showDialog<bool>(
          context: context,
          barrierDismissible: false,
          builder: (_) => AuthenticatorPrompt<bool>(
            uri: uri,
            manualKey: secret.secretKey,
            digits: secret.codeLength ?? 6,
            verify: (code) async {
              final proof =
                  await TotpMultiFactorGenerator.getAssertionForEnrollment(
                    secret,
                    code,
                  );
              if (FirebaseAuth.instance.currentUser?.uid != uid)
                throw FirebaseAuthException(code: 'user-mismatch');
              await user.multiFactor.enroll(proof, displayName: 'Nova');
              return true;
            },
          ),
        ) ==
        true;
  });
}

class AuthenticatorPrompt<T extends Object> extends StatefulWidget {
  const AuthenticatorPrompt({
    super.key,
    required this.verify,
    this.digits = 6,
    this.uri,
    this.manualKey,
  });
  final Future<T> Function(String) verify;
  final int digits;
  final String? uri, manualKey;
  @override
  State<AuthenticatorPrompt<T>> createState() => _AuthenticatorPromptState<T>();
}

class _AuthenticatorPromptState<T extends Object>
    extends State<AuthenticatorPrompt<T>>
    with WidgetsBindingObserver {
  final _code = TextEditingController();
  bool _busy = false, _visible = true, _manual = false;
  String? _error;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _code.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final shown = state == AppLifecycleState.resumed;
    if (_visible == shown) return;
    if (!shown) {
      _code.clear();
      _manual = false;
    }
    setState(() => _visible = shown);
  }

  Future<void> _submit() async {
    if (_busy || !_visible || _code.text.length != widget.digits) return;
    final loc = AppLocalizations.of(context);
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final result = await widget.verify(_code.text);
      if (mounted) Navigator.of(context).pop(result);
    } on FirebaseAuthException catch (e) {
      if (!mounted) return;
      _code.clear();
      setState(
        () => _error = switch (e.code) {
          'invalid-verification-code' ||
          'invalid-totp-code' ||
          'invalid-credential' => loc.nsAuthenticatorInvalid,
          'too-many-requests' => loc.loginErrorTooMany,
          'network-request-failed' => loc.loginErrorNetwork,
          'invalid-multi-factor-session' ||
          'session-expired' ||
          'user-mismatch' ||
          'requires-recent-login' => loc.ahSignInAgain,
          _ => loc.loginErrorGeneric,
        },
      );
    } on PlatformException {
      if (!mounted) return;
      _code.clear();
      setState(() => _error = loc.nsAuthenticatorUnavailable);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    return PopScope(
      canPop: !_busy,
      child: AlertDialog(
        scrollable: true,
        title: Text(loc.nsTwoFactor),
        content: _visible
            ? Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (widget.uri case final uri?) ...[
                    Text(
                      loc.nsAuthenticatorScan,
                      style: context.appColors.typography.bodySub,
                    ),
                    Center(
                      child: _manual
                          ? Text(
                              widget.manualKey!,
                              textDirection: TextDirection.ltr,
                              textAlign: TextAlign.center,
                            )
                          : SizedBox.square(
                              dimension: 186,
                              child: RepaintBoundary(
                                child: Center(
                                  child: QrImageView(
                                    data: uri,
                                    backgroundColor: AppColors.light.background,
                                    semanticsLabel: loc.nsAuthenticator,
                                  ),
                                ),
                              ),
                            ),
                    ),
                    TextButton(
                      onPressed: _busy
                          ? null
                          : () => setState(() => _manual = !_manual),
                      child: Text(
                        _manual
                            ? loc.nsAuthenticatorQr
                            : loc.nsAuthenticatorKey,
                      ),
                    ),
                  ],
                  TextField(
                    controller: _code,
                    autofocus: widget.uri == null,
                    enabled: !_busy,
                    keyboardType: TextInputType.number,
                    enableSuggestions: false,
                    autocorrect: false,
                    obscureText: true,
                    autofillHints: const [AutofillHints.oneTimeCode],
                    inputFormatters: [
                      FilteringTextInputFormatter.digitsOnly,
                      LengthLimitingTextInputFormatter(widget.digits),
                    ],
                    onSubmitted: (_) => unawaited(_submit()),
                    decoration: InputDecoration(
                      labelText: loc.nsAuthenticatorCode,
                      errorText: _error,
                      errorMaxLines: 3,
                    ),
                  ),
                ],
              )
            : const SizedBox.shrink(),
        actions: [
          TextButton(
            onPressed: _busy ? null : () => Navigator.pop(context),
            child: Text(loc.ncCancel),
          ),
          ValueListenableBuilder<TextEditingValue>(
            valueListenable: _code,
            builder: (_, value, _) => FilledButton(
              onPressed:
                  _busy || !_visible || value.text.length != widget.digits
                  ? null
                  : _submit,
              child: _busy
                  ? const AppLoading(size: AppIconSize.md)
                  : Text(loc.ahVerify),
            ),
          ),
        ],
      ),
    );
  }
}
