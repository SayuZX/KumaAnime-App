import 'dart:async';

import 'package:flutter/foundation.dart' show mapEquals;
import 'package:flutter/widgets.dart';
import 'package:kumaanime/core/app/logging.dart';
import 'package:kumaanime/core/social/socialService.dart';
import 'package:kumaanime/core/messages/nchatModels.dart';
import 'package:kumaanime/features/nchat/performance/performance.dart';

/// A profile can be replaced in place in the desktop split view. Discard the
/// previous peer's data immediately, including any pending presence expiry.
mixin PeerProfile<T extends StatefulWidget> on State<T> {
  String get profileUid;
  String? _boundUid;
  StreamSubscription<Map<String, dynamic>?>? _subscription;
  Timer? _expiry;
  Map<String, dynamic>? _document;
  Map<String, dynamic>? get peerDocument => _document;
  VoidCallback? get onPeerPrivacyChanged => null;

  bool _enabled = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _enabled = NChatPerformance.active(context);
    _bind();
  }

  @override
  void didUpdateWidget(covariant T oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_boundUid != profileUid) _bind();
  }

  void _bind() {
    final uid = profileUid;
    if (_boundUid != uid || !_enabled) {
      _subscription?.cancel();
      _subscription = null;
      _expiry?.cancel();
      if (_boundUid != uid) _document = null;
      _boundUid = uid;
    }
    if (!_enabled || _subscription != null) return;
    _scheduleExpiry();
    _subscription = SocialService.instance
        .watchProfileDocument(uid)
        .listen(
          _update,
          onError: (Object error) {
            Logs.messages.log(
              '[NCHAT] Profile unavailable: ${error.runtimeType}',
            );
            _update(null);
          },
        );
  }

  void _update(Map<String, dynamic>? data) {
    if (!mounted || !_enabled) return;
    final previous = _document;
    setState(() => _document = data);
    if (previous == null || data == null ||
        !mapEquals(previous['profileAccess'] as Map?, data['profileAccess'] as Map?) ||
        data['profileAccess'] == null && previous['socialRevision'] != data['socialRevision']) {
      onPeerPrivacyChanged?.call();
    }
    _scheduleExpiry();
  }

  void _scheduleExpiry() {
    _expiry?.cancel();
    final remaining = nchatOnlineUntil(_document)?.difference(DateTime.now());
    if (remaining != null && remaining > Duration.zero) {
      _expiry = Timer(remaining, () => setState(() {}));
    }
  }

  @override
  void dispose() {
    _subscription?.cancel();
    _expiry?.cancel();
    super.dispose();
  }
}
