import 'dart:async';

import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:kumaanime/core/app/logging.dart';
import 'package:kumaanime/core/database/nova_store.dart';
import 'package:kumaanime/core/messages/callEngine.dart';
import 'package:kumaanime/core/messages/callModels.dart';
import 'package:kumaanime/features/nchat/calls/session/call_ice.dart';

final class CallSignaling {
  CallSignaling(this.doc, this.caller, this.engine, this.fail)
    : ice = CallIce(doc, caller, engine.addRemoteCandidate) {
    engine.onIceCandidate = ice.gathered;
  }

  final NovaDocument doc;
  final bool caller;
  final CallEngine engine;
  final void Function() fail;
  final CallIce ice;
  int _localRevision = 0;
  int _remoteRevision = -1;
  Future<void> _serial = Future.value();
  Timer? _restart;
  Timer? _deadline;
  Timer? _presence;
  bool _closed = false;
  bool _reporting = false;
  bool _active = false;
  bool initialAnswerSent = false;
  Map<String, dynamic>? _unpublished;
  String get role => caller ? 'caller' : 'callee';

  void start() {
    ice.listen();
    ice.published();
  }

  Future<void> _apply(Map<String, dynamic> description, int revision) async {
    await engine.setRemoteDescription(
      RTCSessionDescription(
        description['sdp'] as String,
        description['type'] as String,
      ),
    );
    if (_closed) return;
    _remoteRevision = revision;
    await ice.remote.ready(revision);
  }

  Future<void> answer(CallDoc call) async {
    ice.listen();
    await _apply(call.offer, 0);
    if (_closed) return;
    final sdp = await engine.createAnswer();
    if (_closed) return;
    await doc.update({
      'answer': {'sdp': sdp.sdp, 'type': sdp.type},
      'status': 'ongoing',
      'answeredAt': NovaField.serverTimestamp(),
    });
    initialAnswerSent = true;
    ice.published();
    activate();
  }

  void activate() {
    if (_closed || _active) return;
    _active = true;
    if (!engine.connected) _scheduleRecovery(const Duration(seconds: 12));
    _presence = Timer.periodic(
      const Duration(seconds: 15),
      (_) => _heartbeat(),
    );
    _heartbeat();
  }

  void _heartbeat() {
    if (_closed || _reporting) return;
    _reporting = true;
    unawaited(
      publish(
        'Seen',
        NovaField.serverTimestamp(),
      ).whenComplete(() => _reporting = false),
    );
  }

  Future<void> publish(String field, dynamic value) async {
    if (_closed) return;
    try {
      await doc.update({'$role$field': value});
    } on FirebaseException catch (error) {
      Logs.messages.log('Call $field: ${error.code}');
    }
  }

  void update(CallDoc call) {
    if (_closed) return;
    final ownSeen = caller ? call.callerSeen : call.calleeSeen;
    final peerSeen = caller ? call.calleeSeen : call.callerSeen;
    if (ownSeen != null &&
        peerSeen != null &&
        ownSeen.difference(peerSeen) > const Duration(seconds: 75) &&
        !engine.connected) {
      fail();
      return;
    }
    if (_unpublished != null &&
        (caller ? call.offerRevision : call.answerRevision) >= _localRevision) {
      _unpublished = null;
      ice.published();
    }
    if (caller) {
      activate();
      if (call.answerRevision > _remoteRevision ||
          call.restartRequested > _localRevision) {
        _enqueue(() async {
          if (call.answerRevision > _remoteRevision &&
              call.answerRevision == _localRevision) {
            await _apply(call.answer, call.answerRevision);
          }
          if (call.restartRequested > _localRevision) await _offer();
        });
      }
    } else if (call.offerRevision > _localRevision) {
      _enqueue(() async {
        if (call.offerRevision <= _localRevision) return;
        _localRevision = call.offerRevision;
        ice.begin(_localRevision);
        await _apply(call.offer, _localRevision);
        if (_closed) return;
        final answer = await engine.createAnswer();
        await _publishDescription('answer', answer);
      });
    }
  }

  void _enqueue(Future<void> Function() work) {
    _serial = _serial.then((_) async {
      if (_closed) return;
      try {
        await work();
      } on FirebaseException catch (error) {
        if (const {
          'unavailable',
          'deadline-exceeded',
          'aborted',
          'resource-exhausted',
        }.contains(error.code)) {
          _scheduleRecovery(const Duration(seconds: 3));
        } else if (!_closed) {
          fail();
        }
      } catch (error) {
        Logs.messages.log('Call negotiation: ${error.runtimeType}');
        if (!_closed) fail();
      }
    });
  }

  Future<void> _publishDescription(
    String key,
    RTCSessionDescription description,
  ) async {
    _unpublished = {
      key: {'sdp': description.sdp, 'type': description.type},
      '${key}Revision': _localRevision,
    };
    await _commit();
  }

  Future<void> _commit() async {
    if (_closed) return;
    final patch = _unpublished!;
    await doc.update(patch);
    _unpublished = null;
    ice.published();
  }

  Future<void> _offer() async {
    if (_remoteRevision != _localRevision || _closed) return;
    ice.begin(++_localRevision);
    final offer = await engine.createOffer(restart: true);
    await _publishDescription('offer', offer);
  }

  void connected() {
    if (_closed || _unpublished == null) {
      _restart?.cancel();
      _restart = null;
    }
    _deadline?.cancel();
    _deadline = null;
  }

  void disconnected() {
    if (_closed || !_active) return;
    _restart?.cancel();
    _restart = null;
    _scheduleRecovery(const Duration(seconds: 3));
  }

  void _scheduleRecovery(Duration delay) {
    if (_closed) return;
    _deadline ??= Timer(const Duration(seconds: 42), () {
      if (!_closed && !engine.connected) fail();
    });
    _restart ??= Timer(delay, () {
      _restart = null;
      _enqueue(() async {
        final snapshot = await doc.get(serverOnly: true);
        if (_closed ||
            !snapshot.exists ||
            (engine.connected && _unpublished == null))
          return;
        final latest = CallDoc.fromMap(snapshot.data()!, doc.id);
        if (latest.status != CallStatus.ongoing) return;
        if (_unpublished != null) {
          final revision = caller
              ? latest.offerRevision
              : latest.answerRevision;
          if (revision < _localRevision) {
            await _commit();
          } else {
            _unpublished = null;
            ice.published();
          }
        } else if (caller) {
          await _offer();
        } else if (latest.restartRequested <= _localRevision &&
            latest.offerRevision == _localRevision) {
          await doc.update({'restartRequested': _localRevision + 1});
        }
        update(latest);
        if (!engine.connected) _scheduleRecovery(const Duration(seconds: 10));
      });
    });
  }

  Future<void> close() async {
    _closed = true;
    connected();
    _presence?.cancel();
    await ice.close();
  }
}
