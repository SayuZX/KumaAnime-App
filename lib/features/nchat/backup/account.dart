import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:google_sign_in_platform_interface/google_sign_in_platform_interface.dart'
    as platform;

import '../settings/storage/usage.dart';
import 'drive.dart';

class BackupAccount {
  const BackupAccount(this.owner, this.id, this.email);
  final String owner, id, email;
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
    if (jsonDecode(value) case [String id, String email])
      return BackupAccount(owner, id, email);
    throw disconnected;
  }

  Future<void> save() =>
      _secure.write(key: _accountKey(owner), value: jsonEncode([id, email]));
  static const _scopes = [driveScope];
  static final _google = GoogleSignIn.instance;
  static Future<void>? _initialization;
  static Future<void> _initialize() => _initialization ??= _configure();
  static Future<void> _configure() async {
    if (Platform.isIOS) {
      const channel = MethodChannel('nova/nchat/backup');
      try {
        if (await channel.invokeMethod<bool>('configured') != true) {
          throw const BackupFailure(BackupIssue.unsupported);
        }
      } on MissingPluginException {
        throw const BackupFailure(BackupIssue.unsupported);
      } on PlatformException {
        throw const BackupFailure(BackupIssue.unsupported);
      }
    }
    await _google.initialize();
  }

  static bool get supported => Platform.isIOS || Platform.isAndroid;

  static Future<BackupAccount> connect(
    String owner, {
    required bool switching,
  }) async {
    await _initialize();
    if (!_google.supportsAuthenticate())
      throw const BackupFailure(BackupIssue.unsupported);
    if (switching) await _google.signOut();
    final selected = await _google.authenticate(scopeHint: _scopes);
    final client = selected.authorizationClient;
    if (await client.authorizationForScopes(_scopes) == null)
      await client.authorizeScopes(_scopes);
    return BackupAccount(owner, selected.id, selected.email);
  }

  Future<void> disconnect() async {
    await _initialize();
    // GoogleSignIn.disconnect revokes *all* cached accounts on Android. Detach
    // just this owner's local link; never revoke another account or Nova auth.
    await _google.signOut();
    await _secure.delete(key: _accountKey(owner));
    await forget();
  }

  BackupDrive drive(Future<void> Function() check) {
    String? access;
    DateTime? expires;
    return BackupDrive(
      owner: owner,
      googleId: id,
      check: check,
      transfer: (up, down) => NChatUsage.instance.transfer(
        owner,
        kind: TrafficKind.media,
        up: up,
        down: down,
      ),
      token: (renew) async {
        final current = access;
        if (!renew && current != null && expires!.isAfter(DateTime.now()))
          return current;
        await _initialize();
        if (renew && current != null)
          await _google.authorizationClient.clearAuthorizationToken(
            accessToken: current,
          );
        // The Android lightweight authentication flow may present an account
        // sheet. A scheduler must never show one or guess a default account.
        if (Platform.isIOS) {
          final restored = await _google.attemptLightweightAuthentication();
          if (restored?.id != id) throw disconnected;
        }
        final auth = await platform.GoogleSignInPlatform.instance
            .clientAuthorizationTokensForScopes(
              platform.ClientAuthorizationTokensForScopesParameters(
                request: platform.AuthorizationRequestDetails(
                  scopes: _scopes,
                  email: email,
                  userId: id,
                  promptIfUnauthorized: false,
                ),
              ),
            );
        if (auth == null || auth.accessToken.isEmpty) throw disconnected;
        expires = DateTime.now().add(const Duration(minutes: 45));
        return access = auth.accessToken;
      },
    );
  }
}
