/// Share one in-flight decision between startup and registration. A shown
/// offer lasts until logout; Task 17 persists explicit skip and completion.
final class RestoreOffer {
  Future<void>? _pending;
  bool _shown = false;

  Future<void> offer({
    required bool Function() current,
    required Future<bool> Function() available,
    required Future<void> Function() present,
  }) {
    if (!current()) return Future.value();
    return _pending ??= _decide(
      current,
      available,
      present,
    ).whenComplete(() => _pending = null);
  }

  Future<void> _decide(
    bool Function() current,
    Future<bool> Function() available,
    Future<void> Function() present,
  ) async {
    if (_shown || !await available() || !current()) return;
    _shown = true;
    await present();
  }
}
