import 'dart:async';
import 'dart:io';

import 'package:device_info_plus/device_info_plus.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/widgets.dart' show WidgetsBinding;
import 'package:kumaanime/core/auth/services/google_identity.dart';
import 'package:kumaanime/core/auth/services/session_tokens.dart';
import 'package:kumaanime/core/app/firebaseBootstrap.dart';
import 'package:kumaanime/core/app/logging.dart';
import 'package:kumaanime/core/database/nova_store.dart' show NovaStore;
import 'package:kumaanime/core/auth/services/nova_session_key.dart';
import 'package:kumaanime/core/auth/services/second_factor.dart';
import 'package:kumaanime/core/monetization/novaFunctions.dart';
import 'package:kumaanime/core/notifications/pushNotificationService.dart';
import 'package:kumaanime/features/nchat/media/gateway.dart';
import 'package:package_info_plus/package_info_plus.dart';

import 'device_protection.dart';
import 'session_registry.dart';

class NChatSessionClient {
  NChatSessionClient._();
  static final instance = NChatSessionClient._();
  static const _timeout = Duration(seconds: 15);
  static const _changed = NovaMemberException(
    'unauthenticated',
    'account_changed',
  );
  Future<Map<String, dynamic>>? _details;
  bool _changing = false;
  String? _refreshing;
  bool _refreshPending = false;
  String? _leaving;
  String? get owner => user?.uid;
  User? get user {
    if (!FirebaseBootstrap.initialized) return null;
    final current = FirebaseAuth.instance.currentUser;
    return current == null || current.isAnonymous ? null : current;
  }

  Future<Map<String, dynamic>> _device() async {
    final info = await PackageInfo.fromPlatform();
    var model = Platform.operatingSystem;
    String? name;
    var os = Platform.operatingSystemVersion.replaceAll(
      RegExp(r'[\r\n\t]'),
      ' ',
    );
    if (Platform.isAndroid) {
      final device = await DeviceInfoPlugin().androidInfo;
      model = '${device.manufacturer} ${device.model}';
      os = 'Android ${device.version.release}';
    } else if (Platform.isIOS) {
      final device = await DeviceInfoPlugin().iosInfo;
      model = device.utsname.machine;
      name = device.model;
      os = '${device.systemName} ${device.systemVersion}';
    } else if (Platform.isMacOS) {
      final device = await DeviceInfoPlugin().macOsInfo;
      model = device.model;
      os = 'macOS ${device.osRelease}';
    } else if (Platform.isWindows) {
      final device = await DeviceInfoPlugin().windowsInfo;
      model = device.productName;
      os = '${device.productName} ${device.displayVersion}';
    } else if (Platform.isLinux) {
      final device = await DeviceInfoPlugin().linuxInfo;
      model = device.name;
      os = device.prettyName;
    }
    return {
      'model': String.fromCharCodes(
        model.trim().replaceAll(RegExp(r'\s+'), ' ').runes.take(90),
      ),
      if (name != null) 'deviceName': name,
      'platform': Platform.operatingSystem,
      'os': String.fromCharCodes(os.runes.take(120)),
      'version': '${info.version} (${info.buildNumber})',
    };
  }

  Future<Map<String, dynamic>> request(
    String uid,
    String action, [
    Map<String, dynamic> data = const {},
  ]) async {
    if (owner != uid) throw _changed;
    return novaMemberCall(
      'nchatSecurity',
      action == 'leave' ? const Duration(seconds: 3) : _timeout,
      {...data, 'action': action, 'owner': uid},
    );
  }

  Stream<NChatSessionRegistry> watch(String uid) {
    if (owner != uid) throw _changed;
    return NovaStore.instance
        .doc('nchat_security/$uid')
        .snapshots(serverOnly: true)
        .where((_) => owner == uid && !_changing && _leaving != uid)
        .map((doc) => NChatSessionRegistry.parse(doc.data()));
  }

  Future<NChatSessionRegistry> register(String uid) async {
    final Map<String, dynamic> device;
    try {
      device = await (_details ??= _device()).timeout(_timeout);
    } on Exception {
      _details = null;
      rethrow;
    }
    if (_changing || _leaving == uid || uid != owner) throw _changed;
    final snapshot = await request(uid, 'register', {
      ...device,
      'push': PushNotificationService.instance.registeredDeviceId,
      'hidden': DeviceProtection.instance.protected,
      'locale': WidgetsBinding.instance.platformDispatcher.locale.languageCode,
    });
    if (owner != uid) throw _changed;
    return NChatSessionRegistry.parse(snapshot);
  }

  void signedIn() => _leaving = null;

  Future<void> refresh() async {
    final uid = owner;
    if (uid != null && _refreshing == uid) {
      _refreshPending = true;
      return;
    }
    if (uid == null ||
        _changing ||
        _leaving == uid ||
        !DeviceProtection.instance.ready)
      return;
    _refreshing = uid;
    try {
      await register(uid);
    } on NovaMemberException catch (error) {
      if (const {'session_revoked', 'invalid_session'}.contains(error.message) &&
          uid == owner &&
          !_changing &&
          _leaving != uid) {
        try {
          await signOut(uid);
        } on FirebaseAuthException catch (failure) {
          Logs.messages.log('Session sign-out failed: ${failure.code}');
        }
      } else if (error != _changed) {
        Logs.messages.log('Session refresh failed: ${error.code}');
      }
    } on Exception catch (error) {
      Logs.messages.log('Session registration failed: ${error.runtimeType}');
    } finally {
      if (_refreshing == uid) {
        _refreshing = null;
        if (_refreshPending) {
          _refreshPending = false;
          if (owner == uid) unawaited(refresh());
        }
      }
    }
  }

  Future<void> signOut(String uid) async {
    final auth = FirebaseAuth.instance;
    final current = auth.currentUser;
    if (current == null || current.uid != uid) throw _changed;
    await auth.signOut();
    if (current.isAnonymous) return;
    MediaGateway.reset();
    try {
      await NovaSessionKey.retire(uid);
    } on Exception catch (error) {
      Logs.messages.log('Session cleanup failed: ${error.runtimeType}');
    }
  }

  Future<void> leave(String uid) async {
    if (owner != uid || _leaving == uid) return;
    _leaving = uid;
    try {
      await request(uid, 'leave');
    } on Exception catch (error) {
      Logs.messages.log('Remote sign-out unavailable: ${error.runtimeType}');
    }
  }

  Future<void> reauthenticate(
    String uid,
    String password,
    VerifySecondFactor verify, {
    bool credentials = false,
  }) async {
    final current = user;
    if (current == null ||
        current.uid != uid ||
        current.email == null ||
        _changing)
      throw _changed;
    await register(uid);
    if (uid != owner || _changing) throw _changed;
    _changing = true;
    try {
      final begin = await request(uid, 'begin', {if (credentials) 'credentials': true});
      if (begin['proof'] is! String)
        throw const FormatException('invalid_response');
      if (credentials) {
        final wait = begin['retryAfterMs'];
        if (wait is! int || wait < 0 || wait > 3000) throw _changed;
        await Future<void>.delayed(Duration(milliseconds: wait));
      }
      if (uid != owner) throw _changed;
      final AuthCredential credential;
      if (current.providerData.any((p) => p.providerId == 'password')) {
        credential = EmailAuthProvider.credential(email: current.email!, password: password);
      } else if (current.providerData.any((p) => p.providerId == 'google.com')) {
        final token = await pickGoogleToken();
        if (token == null) throw FirebaseAuthException(code: 'google-cancelled');
        credential = GoogleAuthProvider.credential(idToken: token);
      } else {
        throw FirebaseAuthException(code: 'operation-not-allowed');
      }
      if (uid != owner) throw _changed;
      final result = await withSecondFactor(
        () => current.reauthenticateWithCredential(credential),
        verify,
      );
      if (result.user?.uid != uid) throw _changed;
      if (uid != owner) throw _changed;
      await SessionTokens.read(current, refresh: true);
      NChatSessionRegistry.parse(
        await request(uid, 'resume', {'proof': begin['proof']}),
      );
      if (owner == uid) MediaGateway.invalidateRegistration(uid);
    } finally {
      _changing = false;
    }
  }
}
