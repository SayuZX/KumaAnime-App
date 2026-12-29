import 'package:kumaanime/core/security/securityBindings.dart';

class IntegrityCheck {
  static const int expectedChecksum = 0xc313a344;
  static const int expectedHash = 0x861d5490;

  static bool verify() {
    try {
      final chk = SecurityBindings.selfChecksum();
      final hsh = SecurityBindings.copyrightHash();
      if (chk != expectedChecksum) return false;
      if (hsh != expectedHash) return false;
      return true;
    } catch (_) {
      return false;
    }
  }
}
