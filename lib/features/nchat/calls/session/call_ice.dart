import 'dart:async';

import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:kumaanime/core/app/logging.dart';
import 'package:kumaanime/core/database/nova_store.dart';

final class RemoteIceQueue {
  RemoteIceQueue(this._apply);

  final Future<void> Function(RTCIceCandidate) _apply;
  final Map<int, List<RTCIceCandidate>> _waiting = {};
  final Set<(int, String?, int?, String?)> _seen = {};
  int _target = 0;
  int _ready = -1;
  bool _closed = false;
  Future<void> _tail = Future.value();

  void begin(int revision) {
    if (_closed || revision <= _target) return;
    _target = revision;
    _waiting.removeWhere((key, _) => key < revision);
    _seen.removeWhere((key) => key.$1 < revision);
  }

  Future<void> add(int revision, RTCIceCandidate candidate) {
    if (_closed || revision < _target || (candidate.candidate ?? '').isEmpty) {
      return Future.value();
    }
    final key = (
      revision,
      candidate.sdpMid,
      candidate.sdpMLineIndex,
      candidate.candidate,
    );
    if (!_seen.add(key)) return _tail;
    if (revision == _ready) return _schedule(candidate, revision);
    (_waiting[revision] ??= []).add(candidate);
    return Future.value();
  }

  Future<void> ready(int revision) {
    if (_closed || revision < _target) return _tail;
    begin(revision);
    _ready = revision;
    for (final candidate
        in _waiting.remove(revision) ?? const <RTCIceCandidate>[]) {
      _schedule(candidate, revision);
    }
    return _tail;
  }

  Future<void> _schedule(RTCIceCandidate candidate, int revision) {
    return _tail = _tail.then((_) async {
      if (!_closed && revision == _target) await _apply(candidate);
    });
  }

  void close() {
    _closed = true;
    _waiting.clear();
    _seen.clear();
  }
}

final class CallIce {
  CallIce(
    NovaDocument doc,
    bool caller,
    Future<void> Function(RTCIceCandidate) apply,
  ) : _local = doc.collection(caller ? 'callerCandidates' : 'calleeCandidates'),
      _remote = doc.collection(
        caller ? 'calleeCandidates' : 'callerCandidates',
      ),
      remote = RemoteIceQueue(apply);

  final NovaCollection _local;
  final NovaCollection _remote;
  final RemoteIceQueue remote;
  final List<Map<String, dynamic>> _pending = [];
  StreamSubscription<NovaPage>? _subscription;
  Timer? _flush;
  bool _published = false;
  bool _closed = false;
  int _revision = 0;

  void listen() {
    _subscription ??= _remote
        .snapshots(serverOnly: true)
        .listen(
          (page) {
            for (final change in page.docChanges) {
              if (change.type != NovaChangeType.added) continue;
              final data = change.doc.data();
              unawaited(
                remote.add(
                  (data['revision'] as num?)?.toInt() ?? 0,
                  RTCIceCandidate(
                    data['candidate'] as String?,
                    data['sdpMid'] as String?,
                    (data['sdpMLineIndex'] as num?)?.toInt(),
                  ),
                ),
              );
            }
          },
          onError: (Object error) {
            Logs.messages.log('ICE watch: ${error.runtimeType}');
          },
        );
  }

  void begin(int revision) {
    _published = false;
    _revision = revision;
    _pending.clear();
    remote.begin(revision);
  }

  void gathered(RTCIceCandidate candidate) {
    if (_closed || (candidate.candidate ?? '').isEmpty) return;
    _pending.add({
      'candidate': candidate.candidate,
      'sdpMid': candidate.sdpMid,
      'sdpMLineIndex': candidate.sdpMLineIndex,
      if (_revision != 0) 'revision': _revision,
    });
    if (_published) _schedule();
  }

  void published() {
    if (_closed) return;
    _published = true;
    if (_pending.isNotEmpty) _schedule();
  }

  void _schedule() {
    _flush ??= Timer(const Duration(milliseconds: 60), () {
      _flush = null;
      if (!_closed && _published && _pending.isNotEmpty) unawaited(_send());
    });
  }

  Future<void> _send() async {
    final batch = NovaStore.instance.batch();
    for (final data in _pending) {
      batch.set(_local.doc(), data);
    }
    _pending.clear();
    try {
      await batch.commit();
    } on FirebaseException catch (error) {
      Logs.messages.log('ICE publication: ${error.code}');
    }
  }

  Future<void> close() async {
    _closed = true;
    _flush?.cancel();
    remote.close();
    _pending.clear();
    await _subscription?.cancel();
  }

  Future<void> clearHistory() async {
    for (final collection in [_local, _remote]) {
      while (true) {
        final documents = await collection.limit(200).get(serverOnly: true);
        if (documents.docs.isEmpty) break;
        final batch = NovaStore.instance.batch();
        for (final item in documents.docs) {
          batch.delete(item.reference);
        }
        await batch.commit();
        if (documents.docs.length < 200) break;
      }
    }
  }
}
