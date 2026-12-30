import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:kumaanime/core/auth/services/google_session.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:google_sign_in_platform_interface/google_sign_in_platform_interface.dart'
    as platform;

import '../settings/storage/usage.dart';
import 'drive.dart';

class BackupAccount {
  BackupAccount(this.owner, this.id, this.email, {this.needsConsent = false}) {
    if (owner.isEmpty) throw accountChanged;
    if (id.trim().isEmpty || email.trim().isEmpty) throw disconnected;
  }
  final String owner, id, email;
  final bool needsConsent;
  String get scope => backupScope(owner, id);
  static const _secure = FlutterSecureStorage(
    iOptions: IOSOptions(
      accessibility: KeychainAccessibility.unlocked_this_device,
    ),
  );
  static String _accountKey(String owner) =>
      'nchat.backup.account.${backupScope(owner, '')}';
  String get _key => 'nchat.backup.key.$scope';
  Future<String?> recovery() => _secure.read(key: _key);
  Future<void> remember(String recovery) =>
      _secure.write(key: _key, value: recovery);
  Future<void> forget() => _secure.delete(key: _key);

  static Future<BackupAccount?> read(String owner) async {
    final value = await _secure.read(key: _accountKey(owner));
    if (value == null) return null;
    return switch (jsonDecode(value)) {
      [String id, String email] => BackupAccount(owner, id, email),
      [String id, String email, 'revoked'] =>
        BackupAccount(owner, id, email, needsConsent: true),
      _ => throw disconnected,
    };
  }

  Future<void> save() => _secure.write(
    key: _accountKey(owner),
    value: jsonEncode([id, email, if (needsConsent) 'revoked']),
  );

  static bool get supported => Platform.isIOS || Platform.isAndroid;

  Future<BackupAccount> suspend() async {
    if ((await read(owner))?.id != id) throw accountChanged;
    final suspended = BackupAccount(owner, id, email, needsConsent: true);
    await suspended.save();
    return suspended;
  }

  Future<void> disconnect() async {
    // The SDK is shared with Nova and music. Even signOut acts on the current
    // Google identity, not necessarily the Drive account being detached.
    if ((await read(owner))?.id != id) throw accountChanged;
    await _secure.delete(key: _accountKey(owner));
    await forget();
  }
}

class BackupGoogle {
  BackupGoogle({
    Future<void> Function() initialize = initializeNovaGoogle,
    bool? restoreSignIn,
  }) : _initialize = initialize,
       _restoreSignIn = restoreSignIn ?? Platform.isIOS;

  final Future<void> Function() _initialize;
  final bool _restoreSignIn;
  static const _scopes = [driveScope];
  static final _google = GoogleSignIn.instance;

  Future<void> _ready() async {
    try {
      await _initialize();
    } on NovaGoogleUnavailable {
      throw const BackupFailure(BackupIssue.unsupported);
    }
  }

  Future<BackupAccount> connect(
    String owner, {
    required bool switching,
    required void Function() guard,
  }) async {
    await _ready();
    guard();
    if (!_google.supportsAuthenticate())
      throw const BackupFailure(BackupIssue.unsupported);
    if (switching) {
      await _google.signOut();
      guard();
    }
    final selected = await _google.authenticate(scopeHint: _scopes);
    guard();
    final account = BackupAccount(owner, selected.id, selected.email);
    final client = selected.authorizationClient;
    var grant = await client.authorizationForScopes(_scopes);
    guard();
    if (grant == null) {
      await client.authorizeScopes(_scopes);
      guard();
      // A completed consent sheet can still leave the requested scope absent.
      grant = await client.authorizationForScopes(_scopes);
      guard();
    }
    if (grant == null || grant.accessToken.isEmpty) throw disconnected;
    return account;
  }

  BackupDrive drive(
    BackupAccount account, {
    required void Function() guard,
    required Future<void> Function() check,
  }) {
    if (account.needsConsent) throw disconnected;
    String? access;
    DateTime? expires;
    var invalidated = false;
    void invalidate() {
      invalidated = true;
      access = null;
    }

    void active() {
      guard();
      if (invalidated) throw disconnected;
    }

    final events = _google.authenticationEvents.listen((event) {
      if (event is! GoogleSignInAuthenticationEventSignIn ||
          event.user.id != account.id) {
        invalidate();
      }
    }, onError: (Object _) => invalidate());
    return BackupDrive(
      owner: account.owner,
      googleId: account.id,
      check: () async {
        active();
        await check();
        active();
      },
      onClose: () {
        invalidate();
        unawaited(events.cancel());
      },
      transfer: (up, down) => NChatUsage.instance.transfer(
        account.owner,
        kind: TrafficKind.media,
        up: up,
        down: down,
      ),
      token: (renew) async {
        active();
        final current = access;
        if (!renew && current != null && expires!.isAfter(DateTime.now()))
          return current;
        access = null;
        await _ready();
        active();
        if (renew && current != null) {
          await _google.authorizationClient.clearAuthorizationToken(
            accessToken: current,
          );
          active();
        }
        // The Android lightweight authentication flow may present an account
        // sheet. A scheduler must never show one or guess a default account.
        if (_restoreSignIn) {
          final restored = await _google.attemptLightweightAuthentication();
          active();
          if (restored?.id != account.id) throw disconnected;
        }
        final auth = await platform.GoogleSignInPlatform.instance
            .clientAuthorizationTokensForScopes(
              platform.ClientAuthorizationTokensForScopesParameters(
                request: platform.AuthorizationRequestDetails(
                  scopes: _scopes,
                  email: account.email,
                  userId: account.id,
                  promptIfUnauthorized: false,
                ),
              ),
            );
        active();
        if (auth == null || auth.accessToken.isEmpty) throw disconnected;
        expires = DateTime.now().add(const Duration(minutes: 45));
        return access = auth.accessToken;
      },
    );
  }
}
