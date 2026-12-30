import 'dart:io';

import 'package:flutter/services.dart';
import 'package:google_sign_in/google_sign_in.dart';

final class NovaGoogleUnavailable implements Exception {
  const NovaGoogleUnavailable();
}

// The SDK is process-wide. Initialization is shared, never user grants or tokens.
Future<void>? _initialization;
Future<void> initializeNovaGoogle() => _initialization ??= _initialize();

Future<void> _initialize() async {
  if (!Platform.isAndroid && !Platform.isIOS)
    throw const NovaGoogleUnavailable();
  try {
    if (Platform.isIOS &&
        await const MethodChannel('nova/nchat/backup')
                .invokeMethod<bool>('configured') !=
            true) {
      throw const NovaGoogleUnavailable();
    }
    const audience = String.fromEnvironment('NOVA_GOOGLE_CLIENT_ID');
    await GoogleSignIn.instance.initialize(
      serverClientId: audience.isEmpty ? null : audience,
    );
  } on MissingPluginException {
    throw const NovaGoogleUnavailable();
  } on PlatformException {
    throw const NovaGoogleUnavailable();
  } on GoogleSignInException {
    _initialization = null;
    rethrow;
  }
}
