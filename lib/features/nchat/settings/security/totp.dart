import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/services.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qr_flutter/qr_flutter.dart';

import 'device_protection.dart';

Future<String?> chooseAuthenticator(
  BuildContext context,
  List<TotpMultiFactorInfo> factors,
  String title,
) async {
  if (factors.length <= 1) return factors.firstOrNull?.uid;
  final flow = _FactorFlow(context);
  try {
    return await flow.choose(factors, title);
  } finally {
    flow.dispose();
  }
}

Future<UserCredential?> resolveAuthenticator(
  BuildContext context,
  MultiFactorResolver resolver,
) async {
  final hints = resolver.hints.whereType<TotpMultiFactorInfo>().toList(
    growable: false,
  );
  if (hints.isEmpty)
    throw FirebaseAuthException(code: 'unsupported-second-factor');
  final flow = _FactorFlow(context);
  try {
    final id = hints.length == 1
        ? hints.first.uid
        : await flow.choose(hints, AppLocalizations.of(context).nsTwoFactor);
    if (id == null || !flow.current) return null;
    return await flow.prompt<UserCredential>(
      AuthenticatorPrompt<UserCredential>(
        verify: (code) => flow.resolve(resolver, id, code),
      ),
    );
  } finally {
    flow.dispose();
  }
}

Future<bool> enrollAuthenticator(BuildContext context, User user) async {
  if (!user.emailVerified || user.email == null)
    throw FirebaseAuthException(code: 'unverified-email');
  final flow = _FactorFlow(context);
  try {
    if (!flow.matches(user) || !flow.current) return false;
    final session = await user.multiFactor.getSession();
    if (!flow.current) return false;
    final secret = await TotpMultiFactorGenerator.generateSecret(session);
    if (!flow.current) return false;
    final uri = await secret.generateQrCodeUrl(
      accountName: user.email,
      issuer: 'Nova',
    );
    if (!context.mounted || !flow.current) return false;
    final captureMessage = AppLocalizations.of(context).ntNativeCaptureBlocked;
    return await DeviceProtection.instance.sensitive(() async {
      if (!flow.current) return false;
      final added = await flow.prompt<bool>(
        AuthenticatorPrompt<bool>(
          uri: uri,
          manualKey: secret.secretKey,
          digits: secret.codeLength ?? 6,
          enrollmentDeadline: secret.enrollmentCompletionDeadline,
          verify: (code) async {
            flow.checkCurrent();
            final proof =
                await TotpMultiFactorGenerator.getAssertionForEnrollment(
                  secret,
                  code,
                );
            flow.checkCurrent();
            if (secret.enrollmentCompletionDeadline?.isAfter(DateTime.now()) ==
                false) {
              throw FirebaseAuthException(code: 'session-expired');
            }
            await user.multiFactor.enroll(proof, displayName: 'Nova');
            return true;
          },
        ),
      );
      return added == true && flow.current;
    }, captureMessage: captureMessage);
  } finally {
    flow.dispose();
  }
}

/// Owns just the routes for this challenge. A sign-out invalidates the flow
/// even when the same account signs back in before the next SDK call returns.
class _FactorFlow {
  _FactorFlow(this.context) : _owner = FirebaseAuth.instance.currentUser {
    _changes = FirebaseAuth.instance.authStateChanges().listen((user) {
      if (matches(user)) return;
      // The native resolver and the auth state notification can arrive in
      // either order. Only a guest sign-in may transition to a new member.
      final signIn = _signIn;
      if (signIn != null && user != null && !user.isAnonymous) {
        if (!signIn.isCompleted) signIn.complete();
        return;
      }
      _cancel();
    });
  }

  final BuildContext context;
  final User? _owner;
  late final StreamSubscription<User?> _changes;
  ModalRoute<dynamic>? _route;
  Completer<void>? _signIn;
  bool _cancelled = false;

  bool matches(User? user) =>
      user?.uid == _owner?.uid && user?.isAnonymous == _owner?.isAnonymous;

  bool get current =>
      !_cancelled && context.mounted && matches(FirebaseAuth.instance.currentUser);

  void checkCurrent() {
    if (!current || _route?.isActive != true)
      throw FirebaseAuthException(code: 'user-mismatch');
  }

  void _cancel() {
    _cancelled = true;
    final signIn = _signIn;
    if (signIn != null && !signIn.isCompleted) signIn.complete();
    final route = _route;
    if (route != null && route.isActive) route.navigator?.removeRoute(route);
  }

  Widget _attach(BuildContext overlay, Widget child) {
    final route = ModalRoute.of(overlay);
    if (route != null && route.isActive) _route = route;
    if (!_cancelled && context.mounted) return child;
    WidgetsBinding.instance.addPostFrameCallback((_) => _cancel());
    return const SizedBox.shrink();
  }

  void dispose() {
    _cancelled = true;
    unawaited(_changes.cancel());
  }

  Future<String?> choose(List<TotpMultiFactorInfo> factors, String title) async {
    final fallback = AppLocalizations.of(context).nsAuthenticator;
    final names = [for (final f in factors) f.displayName?.trim() ?? ''];
    final counts = <String, int>{};
    for (final name in names) {
      counts[name] = (counts[name] ?? 0) + 1;
    }
    final id = await AppBottomSheet.show<String>(
      context,
      title: title,
      child: Builder(
        builder: (sheet) => _attach(
          sheet,
          Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final (i, factor) in factors.indexed)
                AppSheetOption(
                  label: names[i].isEmpty
                      ? '$fallback ${i + 1}'
                      : counts[names[i]] == 1
                      ? names[i]
                      : '${names[i]} ${i + 1}',
                  selected: false,
                  onTap: () => Navigator.pop(sheet, factor.uid),
                ),
            ],
          ),
        ),
      ),
    );
    return current ? id : null;
  }

  Future<T?> prompt<T extends Object>(AuthenticatorPrompt<T> prompt) async {
    final result = await showDialog<T>(
      context: context,
      barrierDismissible: false,
      builder: (overlay) => _attach(overlay, prompt),
    );
    // Keep the Android secure window until the last frame containing the QR.
    if (prompt.uri != null) await _route?.completed;
    return _cancelled ? null : result;
  }

  Future<UserCredential> resolve(
    MultiFactorResolver resolver,
    String id,
    String code,
  ) async {
    checkCurrent();
    final assertion = await TotpMultiFactorGenerator.getAssertionForSignIn(
      id,
      code,
    );
    checkCurrent();
    if (_owner?.isAnonymous != false) _signIn = Completer<void>();
    try {
      final result = await resolver.resolveSignIn(assertion);
      final member = result.user;
      if (member == null || member.isAnonymous ||
          (_signIn == null && !matches(member))) {
        throw FirebaseAuthException(code: 'user-mismatch');
      }
      if (_signIn != null && current) {
        await _signIn!.future.timeout(
          const Duration(seconds: 8),
          onTimeout: () => throw FirebaseAuthException(code: 'session-expired'),
        );
      }
      final active = FirebaseAuth.instance.currentUser;
      if (_cancelled || !context.mounted || active == null ||
          active.isAnonymous || active.uid != member.uid) {
        throw FirebaseAuthException(code: 'user-mismatch');
      }
      return result;
    } on Exception {
      _signIn = null;
      if (!current) _cancel();
      rethrow;
    }
  }
}

class AuthenticatorPrompt<T extends Object> extends StatefulWidget {
  const AuthenticatorPrompt({
    super.key,
    required this.verify,
    this.digits = 6,
    this.uri,
    this.manualKey,
    this.enrollmentDeadline,
  });
  final Future<T> Function(String) verify;
  final int digits;
  final String? uri, manualKey;
  final DateTime? enrollmentDeadline;
  @override
  State<AuthenticatorPrompt<T>> createState() => _AuthenticatorPromptState<T>();
}

class _AuthenticatorPromptState<T extends Object>
    extends State<AuthenticatorPrompt<T>>
    with WidgetsBindingObserver {
  final _code = TextEditingController();
  bool _busy = false, _manual = false, _expired = false;
  late bool _visible;
  Timer? _expiry;
  String? _error;

  @override
  void initState() {
    super.initState();
    final binding = WidgetsBinding.instance;
    binding.addObserver(this);
    _visible = binding.lifecycleState == null ||
        binding.lifecycleState == AppLifecycleState.resumed;
    final deadline = widget.enrollmentDeadline;
    if (deadline != null) {
      final remaining = deadline.difference(DateTime.now());
      _expired = remaining <= Duration.zero;
      if (!_expired) _expiry = Timer(remaining, _expire);
    }
  }

  void _expire() {
    _expiry?.cancel();
    _code.clear();
    setState(() {
      _expired = true;
      _manual = false;
    });
  }

  @override
  void dispose() {
    _expiry?.cancel();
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
    } else if (_pastDeadline) {
      _expire();
    }
    setState(() => _visible = shown);
  }

  bool get _pastDeadline =>
      widget.enrollmentDeadline?.isAfter(DateTime.now()) == false;

  Future<void> _submit() async {
    if (_busy || !_visible || _expired || _code.text.length != widget.digits)
      return;
    if (_pastDeadline) return _expire();
    final route = ModalRoute.of<T>(context);
    final loc = AppLocalizations.of(context);
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final result = await widget.verify(_code.text);
      if (!mounted || route == null || !route.isActive) return;
      if (route.isCurrent) {
        route.navigator!.pop(result);
      } else {
        route.navigator!.removeRoute(route, result);
      }
    } on FirebaseAuthException catch (e) {
      if (!mounted) return;
      switch (e.code) {
        case 'invalid-multi-factor-session':
        case 'missing-multi-factor-session':
        case 'multi-factor-info-not-found':
        case 'session-expired':
        case 'user-mismatch':
        case 'no-current-user':
        case 'invalid-user-token':
        case 'user-token-expired':
        case 'requires-recent-login':
          return _expire();
      }
      _code.clear();
      setState(
        () => _error = switch (e.code) {
          'invalid-verification-code' ||
          'invalid-totp-code' ||
          'code-expired' ||
          'invalid-credential' => loc.nsAuthenticatorInvalid,
          'too-many-requests' => loc.loginErrorTooMany,
          'network-request-failed' => loc.loginErrorNetwork,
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
        content: !_visible
            ? const SizedBox.shrink()
            : _expired
            ? Semantics(liveRegion: true, child: Text(loc.ahSignInAgain))
            : Column(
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
              ),
        actions: [
          TextButton(
            onPressed: _busy ? null : () => Navigator.pop(context),
            child: Text(_expired ? loc.sheetClose : loc.ncCancel),
          ),
          if (!_expired || _busy)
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
