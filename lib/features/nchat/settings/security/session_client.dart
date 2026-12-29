import 'dart:async';
import 'dart:io';

import 'package:device_info_plus/device_info_plus.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:kumaanime/core/app/firebaseBootstrap.dart';
import 'package:kumaanime/core/auth/services/second_factor.dart';
import 'package:kumaanime/core/monetization/novaFunctions.dart';
import 'package:kumaanime/core/notifications/pushNotificationService.dart';
import 'package:package_info_plus/package_info_plus.dart';

import 'device_protection.dart';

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
  String? _leaving;
  String? get owner => user?.uid;
  User? get user {
    if (!FirebaseBootstrap.initialized || !FirebaseBootstrap.supportsMobile)
      return null;
    final current = FirebaseAuth.instance.currentUser;
    return current == null || current.isAnonymous ? null : current;
  }

  Future<Map<String, dynamic>> _device() async {
    final info = await PackageInfo.fromPlatform();
    var model = Platform.operatingSystem;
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
      model = device.model;
      os = '${device.systemName} ${device.systemVersion}';
    }
    return {
      'model': String.fromCharCodes(model.runes.take(90)),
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

  Future<Map<String, dynamic>> register(String uid) async {
    final Map<String, dynamic> device;
    try {
      device = await (_details ??= _device());
    } on Exception {
      _details = null;
      rethrow;
    }
    if (_changing || _leaving == uid || uid != owner) throw _changed;
    return request(uid, 'register', {
      ...device,
      'push': PushNotificationService.instance.registeredDeviceId,
      'hidden': DeviceProtection.instance.protected,
    });
  }

  void signedIn() => _leaving = null;

  Future<void> refresh() async {
    final uid = owner;
    if (uid == null ||
        _changing ||
        _leaving == uid ||
        !DeviceProtection.instance.ready)
      return;
    try {
      await register(uid);
    } on NovaMemberException catch (error) {
      if (error.message == 'session_revoked' &&
          uid == owner &&
          !_changing &&
          _leaving != uid) {
        try {
          await FirebaseAuth.instance.signOut();
        } on FirebaseAuthException {
          // Access is already revoked server-side. Retry sign-out on resume.
        }
      }
    } on Exception {
      // Registration is retried on resume; offline access must not become logout.
    }
  }

  Future<void> leave(String uid) async {
    if (owner != uid || _leaving == uid) return;
    _leaving = uid;
    try {
      await request(uid, 'leave');
    } on Exception {
      // A remote outage must not block local sign-out.
    }
  }

  Future<void> reauthenticate(
    String uid,
    String password,
    VerifySecondFactor verify,
  ) async {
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
      final begin = await request(uid, 'begin');
      if (uid != owner) throw _changed;
      final result = await withSecondFactor(
        () => current.reauthenticateWithCredential(
          EmailAuthProvider.credential(
            email: current.email!,
            password: password,
          ),
        ),
        verify,
      );
      if (result.user?.uid != uid) throw _changed;
      if (uid != owner) throw _changed;
      await current.getIdToken(true);
      await request(uid, 'resume', {'proof': begin['proof']});
    } finally {
      _changing = false;
    }
  }
}
