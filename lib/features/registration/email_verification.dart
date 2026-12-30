import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart' show FirebaseAuthException;
import 'package:kumaanime/core/auth/providers/auth_provider.dart';
import 'package:kumaanime/core/auth/services/nova_auth_api.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import 'components.dart';
import 'verification.dart';
import 'verification_field.dart';

enum NovaAccountLink { verify, reset }

typedef AccountLink = ({NovaAccountLink kind, String token});

AccountLink? parseAccountLink(Uri uri) {
  if (uri.scheme != 'https' ||
      uri.host != 'nova.axiomcreative.xyz' ||
      uri.hasPort ||
      uri.userInfo.isNotEmpty ||
      uri.hasQuery)
    return null;
  final kind = switch (uri.path) {
    '/verify-email' => NovaAccountLink.verify,
    '/reset-password' => NovaAccountLink.reset,
    _ => null,
  };
  final match = RegExp(r'^token=([a-zA-Z0-9_-]{43})$').firstMatch(uri.fragment);
  if (kind == null || match == null) return null;
  return (kind: kind, token: match[1]!);
}

/// Poll only the foreground code step. Success signals a new server read,
/// never a locally trusted verification or a transfer to a different UID.
class VerificationRefresh extends StatefulWidget {
  const VerificationRefresh({
    super.key,
    required this.refresh,
    required this.child,
  });
  final Future<void> Function() refresh;
  final Widget child;
  static final _links = StreamController<void>.broadcast();
  static bool get hasPendingView => _links.hasListener;

  @override
  State<VerificationRefresh> createState() => _VerificationRefreshState();
}

class _VerificationRefreshState extends State<VerificationRefresh>
    with WidgetsBindingObserver {
  Timer? _timer;
  late final StreamSubscription<void> _links;
  bool _checking = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _links = VerificationRefresh._links.stream.listen(
      (_) => _check(fromLink: true),
    );
    _timer = Timer.periodic(const Duration(seconds: 8), (_) => _check());
  }

  Future<void> _check({bool fromLink = false}) async {
    if (!mounted ||
        _checking ||
        (!fromLink &&
            (ModalRoute.isCurrentOf(context) != true ||
                WidgetsBinding.instance.lifecycleState !=
                    AppLifecycleState.resumed)))
      return;
    _checking = true;
    try {
      await widget.refresh();
    } on RegistrationFailure {
      // A background status read must not disable or clear the manual OTP form.
    } finally {
      _checking = false;
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(_check());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    _links.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

class NovaEmailVerificationView extends StatefulWidget {
  const NovaEmailVerificationView({
    super.key,
    required this.email,
    required this.uid,
    required this.member,
    this.verification = const RegistrationVerification(),
  });
  final String email, uid;
  final bool member;
  final RegistrationVerification verification;

  @override
  State<NovaEmailVerificationView> createState() =>
      _NovaEmailVerificationViewState();
}

class _NovaEmailVerificationViewState extends State<NovaEmailVerificationView> {
  bool _busy = false;
  int _deadline = 0;
  String? _error;

  @override
  void initState() {
    super.initState();
    unawaited(_send());
  }

  bool get _current {
    if (!mounted) return false;
    final auth = context.read<AuthProvider>();
    return auth.user?.uid == widget.uid && auth.isLoggedIn == widget.member;
  }

  Future<void> _run(Future<void> Function() operation) async {
    if (!mounted || _busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      if (!_current) throw const RegistrationFailure('account-changed');
      await operation();
    } on RegistrationFailure catch (error) {
      if (!mounted) return;
      if (error.retryAfter > 0) _setDeadline(error.retryAfter);
      _error = error.code;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _setDeadline(int seconds) {
    _deadline = DateTime.now().millisecondsSinceEpoch + seconds * 1000;
  }

  Future<void> _send() => _run(() async {
    _setDeadline(await widget.verification.send(widget.email));
  });

  Future<void> _complete() async {
    if (!_current) throw const RegistrationFailure('account-changed');
    if (widget.member) await widget.verification.confirm(widget.email);
    if (!_current || !mounted || ModalRoute.isCurrentOf(context) != true)
      return;
    AppNotification.success(AppLocalizations.of(context).nrVerified);
    Navigator.pop(context, true);
  }

  Future<void> _refresh() async {
    if (!_busy &&
        _current &&
        await widget.verification.proven(widget.email) &&
        _current) {
      await _run(_complete);
    }
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final message = switch (_error) {
      null => null,
      'expired' => loc.nrExpired,
      'invalid-code' => loc.nrInvalidCode,
      'email-already-in-use' => loc.nrGoogleConflict,
      'account-changed' => loc.nrAccountChanged,
      'too-many-requests' => loc.loginErrorTooMany,
      'network' => loc.loginErrorNetwork,
      _ => loc.nrUnavailable,
    };
    return PopScope(
      canPop: !_busy,
      child: NChatOnboardingScaffold(
        step: 1,
        onBack: _busy ? null : () => Navigator.pop(context, false),
        child: NChatRegistrationStep(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              NChatRegistrationHeader(
                title: loc.nrVerify,
                description: loc.nrCodeHint(widget.email),
              ),
              const SizedBox(height: AppSpacing.xxxl),
              VerificationRefresh(
                refresh: _refresh,
                child: NChatVerificationField(
                  busy: _busy,
                  error: message,
                  resendAt: _deadline,
                  onVerify: (code) => _run(() async {
                    await widget.verification.verify(widget.email, code);
                    await _complete();
                  }),
                  onResend: _send,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class NovaVerifyLinkPage extends StatefulWidget {
  const NovaVerifyLinkPage({
    super.key,
    required this.token,
    this.verify = NovaAuthApi.verifyEmail,
  });
  final String token;
  final Future<void> Function(String) verify;

  @override
  State<NovaVerifyLinkPage> createState() => _NovaVerifyLinkPageState();
}

class _NovaVerifyLinkPageState extends State<NovaVerifyLinkPage> {
  bool _busy = false;
  bool _verified = false;
  String? _failure;

  Future<void> _verify() async {
    if (_busy || _verified) return;
    setState(() {
      _busy = true;
      _failure = null;
    });
    try {
      await widget.verify(widget.token);
      _verified = true;
    } on FirebaseAuthException catch (failure) {
      _failure = failure.code;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _close() {
    if (_busy) return;
    Navigator.pop(context, _verified);
    if (_verified) VerificationRefresh._links.add(null);
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final terminal =
        _verified ||
        _failure == 'expired' ||
        _failure == 'email-already-in-use';
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (popped, _) {
        if (!popped) _close();
      },
      child: NChatOnboardingScaffold(
        step: 1,
        onBack: _busy ? null : _close,
        child: NChatRegistrationStep(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              AppEntrance(
                child: Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: _verified
                      ? AppIcon(
                          AppIcons.checkmarkCircle02,
                          color: context.appColors.success,
                          size: AppIconSize.illustration,
                        )
                      : const NovaMark(size: AppSpacing.touchTarget),
                ),
              ),
              const SizedBox(height: AppSpacing.xxl),
              NChatRegistrationHeader(
                title: _verified ? loc.nrVerified : loc.ahVerifyEmail,
                description: _verified ? loc.nrVerifySuccess : loc.nrVerifyLink,
              ),
              NChatRegistrationError(switch (_failure) {
                null => null,
                'expired' => loc.nrVerifyExpired,
                'email-already-in-use' => loc.nrAlreadyLinked,
                'too-many-requests' => loc.loginErrorTooMany,
                'network-request-failed' => loc.loginErrorNetwork,
                _ => loc.nrUnavailable,
              }),
              const SizedBox(height: AppSpacing.xxxl),
              NChatRegistrationButton(
                label: terminal
                    ? (_verified ? loc.nrContinueSetup : loc.cbContinue)
                    : _failure == null
                    ? loc.ahVerify
                    : loc.retry,
                loading: _busy,
                onPressed: _busy
                    ? null
                    : terminal
                    ? _close
                    : _verify,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
