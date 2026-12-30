import 'package:kumaanime/core/auth/providers/auth_provider.dart';
import 'package:kumaanime/core/monetization/novaFunctions.dart';

/// Suppress duplicate lifecycle requests locally. Only the server can book XP.
final class DailyLogin {
  static final instance = DailyLogin();
  String? _owner;
  int _generation = 0;
  int _next = 0;
  final _elapsed = Stopwatch()..start();
  Future<void>? _pending;

  void clear() {
    _generation++;
    _owner = null;
    _pending = null;
    _next = 0;
  }

  Future<void> sync(AuthProvider? auth) async {
    final uid = auth?.user?.uid;
    if (uid == null || auth!.isAnonymous || auth.isRestoring) return;
    if (uid != _owner) {
      clear();
      _owner = uid;
    }
    if (_elapsed.elapsedMilliseconds < _next) return;
    final generation = _generation;
    await (_pending ??= _record(uid, generation).whenComplete(() {
      if (_generation == generation) _pending = null;
    }));
  }

  Future<void> _record(String owner, int generation) async {
    try {
      final response = await novaMemberCall(
        'novaProgression',
        const Duration(seconds: 12),
        {'owner': owner, 'action': 'login'},
      );
      if (generation != _generation) return;
      if (response case {'now': int now, 'resetAt': int reset}
          when reset > now) {
        _next = _elapsed.elapsedMilliseconds + reset - now;
      }
    } on NovaMemberException {
      // Offline or the guest upgrade is not committed yet. Resume and the
      // progression center both re-check the authoritative login date.
    }
  }
}
