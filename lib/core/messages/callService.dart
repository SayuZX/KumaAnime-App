import 'dart:async';
import 'dart:io';

import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:kumaanime/core/app/firebaseBootstrap.dart';
import 'package:kumaanime/core/app/logging.dart';
import 'package:kumaanime/core/database/nova_store.dart';
import 'package:kumaanime/core/messages/callEngine.dart';
import 'package:kumaanime/core/messages/callModels.dart';
import 'package:kumaanime/core/messages/chatService.dart';
import 'package:kumaanime/core/monetization/verifiedClaimService.dart';
import 'package:kumaanime/core/notifications/notification_policy.dart';
import 'package:kumaanime/core/social/socialService.dart';
import 'package:kumaanime/features/nchat/calls/session/call_controller.dart';
import 'package:kumaanime/features/nchat/calls/session/call_session_manager.dart';
import 'package:kumaanime/features/nchat/settings/controllers/settings.dart';
import 'package:kumaanime/features/nchat/settings/security/device_protection.dart';
import 'package:kumaanime/ui/models/notification.dart';

export 'package:kumaanime/features/nchat/calls/session/call_controller.dart';

class CallService {
  CallService._();
  static final instance = CallService._();
  static Map<String, String?>? pendingNotificationAction;
  final active = ValueNotifier<CallController?>(null);
  void Function(CallController controller)? onPresent;
  final _sessions = CallSessionManager.instance;
  final _pending = <String, Future<void>>{};
  StreamSubscription<NovaPage>? _incoming;
  String? _watching;
  int _generation = 0;

  String? get _uid => FirebaseBootstrap.supportsMobile
      ? SocialService.instance.memberUid
      : null;
  bool get available => (Platform.isAndroid || Platform.isIOS) && _uid != null;
  NovaCollection get _calls => NovaStore.instance.collection('calls');
  Future<List<Map<String, dynamic>>> iceServers() => CallConfig.iceServers();

  Future<void> start() async {
    final owner = _uid;
    if (!available || owner == null || _watching == owner) return;
    if (_watching != null) stop();
    _watching = owner;
    final generation = ++_generation;
    _incoming = _calls
        .where('calleeId', isEqualTo: owner)
        .where('status', isEqualTo: 'ringing')
        .snapshots(serverOnly: true)
        .listen(
          (page) {
            if (_generation != generation || owner != _uid) return;
            for (final change in page.docChanges) {
              if (change.type != NovaChangeType.added) continue;
              unawaited(_incomingDoc(change.doc.reference, change.doc.data()));
            }
          },
          onError: (Object error) {
            Logs.messages.log('Incoming calls: ${error.runtimeType}');
          },
          onDone: () {
            if (_generation == generation) _watching = null;
          },
        );
  }

  void stop() {
    _generation++;
    _watching = null;
    _pending.clear();
    pendingNotificationAction = null;
    unawaited(_incoming?.cancel());
    _incoming = null;
    unawaited(_sessions.current?.leave());
  }

  bool _expired(CallDoc call) =>
      call.createdAt != null &&
      DateTime.now().difference(call.createdAt!) >= const Duration(seconds: 45);

  Map<String, String> _peer(
    String chatId,
    String uid,
    Map<String, String> peer,
  ) {
    final nickname = NChatSettings.instance
        .text('nickname', room: chatId)
        .trim();
    return {...peer, 'uid': uid, if (nickname.isNotEmpty) 'nickname': nickname};
  }

  CallController? _reserve(
    NovaDocument doc,
    String owner,
    String chatId,
    Map<String, String> peer,
    CallType type, {
    required bool caller,
  }) {
    late final CallController controller;
    final lease = _sessions.reserveDirect(
      id: doc.id,
      title: peer['nickname'] ?? '',
      video: type == CallType.video,
      preparing: caller,
      restore: () => onPresent?.call(controller),
      leave: () => controller.hangUp(),
    );
    if (lease == null) return null;
    controller = CallController(
      doc: doc,
      selfUid: owner,
      chatId: chatId,
      type: type,
      isCaller: caller,
      peer: peer,
      lease: lease,
      onFinished: (value) {
        if (active.value == value) active.value = null;
      },
    );
    active.value = controller;
    return controller;
  }

  Future<CallStartResult> startCall({
    required String chatId,
    required String peerUid,
    required Map<String, String> peerInfo,
    required CallType type,
  }) async {
    final owner = _uid;
    if (!available || owner == null || onPresent == null)
      return CallStartResult.offline;
    if (peerUid == owner ||
        peerUid == VerifiedClaimService.botUid ||
        peerUid.isEmpty) {
      return CallStartResult.blocked;
    }
    if (_sessions.busy) return CallStartResult.busy;
    final controller = _reserve(
      _calls.doc(),
      owner,
      chatId,
      _peer(chatId, peerUid, peerInfo),
      type,
      caller: true,
    );
    if (controller == null) return CallStartResult.busy;
    return controller.dial(() => onPresent?.call(controller));
  }

  Future<void> _incomingDoc(
    NovaDocument ref,
    Map<String, dynamic> data, {
    bool notify = true,
  }) {
    final generation = _generation;
    return _pending.putIfAbsent(
      ref.id,
      () => _receive(ref, data, notify: notify).whenComplete(() {
        if (generation == _generation) _pending.remove(ref.id);
      }),
    );
  }

  static Future<void> acknowledgeRing(NovaDocument ref) async {
    try {
      await ref.update({'calleeSeen': NovaField.serverTimestamp()});
    } on FirebaseException catch (error) {
      // Another device can acknowledge, answer or decline first.
      if (error.code != 'permission-denied') {
        Logs.messages.log('Call alert delivery: ${error.code}');
      }
    }
  }

  Future<void> _receive(
    NovaDocument ref,
    Map<String, dynamic> data, {
    required bool notify,
  }) async {
    final owner = _uid;
    final generation = _generation;
    final call = CallDoc.fromMap(data, ref.id);
    if (owner == null ||
        call.calleeId != owner ||
        call.status != CallStatus.ringing ||
        call.callerId == VerifiedClaimService.botUid ||
        !_sessions.canReceive(ref.id))
      return;
    CallController? controller;
    var presented = false;
    try {
      if (_expired(call)) return;
      final video = call.type == CallType.video;
      if (!allowIncomingCall(call.convId, video)) return;
      if (onPresent == null) {
        pendingNotificationAction ??= {'action': 'open', 'callId': ref.id};
        return;
      }
      if (_sessions.busy) {
        await ref.update({'status': 'busy'});
        return;
      }
      final info = await ChatService.instance.peerInfo(call.callerId);
      if (generation != _generation ||
          owner != _uid ||
          _expired(call) ||
          !_sessions.canReceive(ref.id))
        return;
      // Profile lookup can outlive a cancellation or an answer on another device.
      final latest = (await ref.get(serverOnly: true)).data();
      if (generation != _generation ||
          owner != _uid ||
          !_sessions.canReceive(ref.id))
        return;
      if (latest == null ||
          latest['status'] != 'ringing' ||
          latest['calleeId'] != owner ||
          _expired(call)) {
        _sessions.dismissIncoming(ref.id);
        await NotificationService().cancelIncomingCall(ref.id);
        return;
      }
      if (!allowIncomingCall(call.convId, video)) return;
      final peer = _peer(call.convId, call.callerId, info);
      controller = _reserve(
        ref,
        owner,
        call.convId,
        peer,
        call.type,
        caller: false,
      );
      if (controller == null) {
        await ref.update({'status': 'busy'});
        return;
      }
      if (!await controller.ring(call) || !controller.lease.current) return;
      onPresent?.call(controller);
      presented = true;
      if (latest['calleeSeen'] == null &&
          controller.phase == CallPhase.ringing) {
        unawaited(acknowledgeRing(ref));
      }
      if (!notify ||
          controller.nativeIncoming ||
          controller.silenced ||
          controller.phase != CallPhase.ringing)
        return;
      final name = peer['nickname'] ?? '';
      final avatar = peer['avatar'] ?? '';
      await NotificationService().pushIncomingCall(
        callId: call.id,
        callerName: name,
        callerAvatar: avatar,
        video: video,
        silent: controller.ringtonePlaying,
        payload: foregroundPolicy({
          'kind': 'call',
          'callId': call.id,
          'chatId': call.convId,
          'callerUid': call.callerId,
          'calleeUid': owner,
          'callType': call.type.name,
          'callerName': name,
          'callerAvatar': avatar,
          if (call.createdAt case final created?)
            'expiresAt': '${created.millisecondsSinceEpoch + 45000}',
        }, owner),
      );
      if (controller.phase != CallPhase.ringing || controller.silenced) {
        await NotificationService().cancelIncomingCall(ref.id);
      }
    } catch (error) {
      Logs.messages.log('Incoming call: ${error.runtimeType}');
      if (!presented && controller != null && controller.lease.current) {
        await controller.hangUp();
      }
    }
  }

  Future<void> handleRemoteMessage(Map<String, dynamic> data) async {
    final id = data['callId']?.toString() ?? '';
    if (id.isEmpty || id.contains('/')) return;
    if (data['kind'] == 'call_cancel') {
      _sessions.dismissIncoming(id);
      if (pendingNotificationAction?['callId'] == id)
        pendingNotificationAction = null;
      final current = active.value;
      if (current != null &&
          !current.isCaller &&
          current.callId == id &&
          current.phase == CallPhase.ringing) {
        await current.silence();
        try {
          await current.reconcileIncoming();
        } on FirebaseException catch (error) {
          Logs.messages.log('Incoming call refresh: ${error.code}');
          if (!current.accepting) await current.dismissIncoming();
        }
      } else {
        await NotificationService().cancelIncomingCall(id);
      }
    } else if (data['kind'] == 'call' && available) {
      await _openIncoming(id, notify: true);
    }
  }

  Future<void> _openIncoming(String id, {required bool notify}) async {
    final pending = _pending[id];
    if (pending != null) return pending;
    if (!_sessions.canReceive(id)) return;
    try {
      final snapshot = await _calls.doc(id).get(serverOnly: true);
      final data = snapshot.data();
      if (data == null ||
          data['status'] != 'ringing' ||
          data['calleeId'] != _uid) {
        await NotificationService().cancelIncomingCall(id);
        return;
      }
      await _incomingDoc(snapshot.reference, data, notify: notify);
    } on FirebaseException catch (error) {
      Logs.messages.log('Call notification: ${error.code}');
    }
  }

  Future<void> handleNotificationAction(
    String actionKey,
    Map<String, String?> payload,
  ) async {
    if (!available || onPresent == null) {
      pendingNotificationAction = {...payload, 'action': actionKey};
      return;
    }
    final id = (payload['callId'] ?? '').trim();
    if (id.isEmpty || id.contains('/')) return;
    if (actionKey == 'decline' || actionKey == 'CALL_DECLINE') {
      await declineFromNotification(payload);
      return;
    }
    final recipient = payload['recipientUid'] ?? payload['calleeUid'];
    if (recipient != null && recipient != _uid) return;
    final generation = _generation;
    await _openIncoming(id, notify: false);
    final current = active.value;
    if (_generation != generation ||
        current == null ||
        current.isCaller ||
        current.callId != id ||
        current.selfUid != _uid)
      return;
    if (actionKey == 'accept' || actionKey == 'CALL_ACCEPT') {
      final guard = DeviceProtection.instance;
      if (guard.ready &&
          !guard.locked(chat: true) &&
          !guard.locked(chat: false)) {
        await current.accept();
      }
    } else if (current.lease.minimized) {
      current.lease.restorePageShown();
      onPresent?.call(current);
    }
  }

  static Future<void> declineFromNotification(
    Map<String, String?> payload,
  ) async {
    final id = (payload['callId'] ?? '').trim();
    if (id.isEmpty || id.contains('/')) return;
    final current = instance.active.value;
    final recipient = payload['recipientUid'] ?? payload['calleeUid'];
    if (current != null && current.callId == id) {
      if (current.isCaller || recipient != null && recipient != current.selfUid)
        return;
      await current.decline();
      return;
    }
    try {
      if (Firebase.apps.isEmpty) await Firebase.initializeApp();
      final store = NovaStore.instance;
      if (recipient != null && recipient != store.currentUid) return;
      await store.collection('calls').doc(id).update({'status': 'declined'});
      instance._sessions.dismissIncoming(id);
      await NotificationService().cancelIncomingCall(id);
    } on FirebaseException catch (error) {
      Logs.messages.log('Notification decline: ${error.code}');
    }
  }
}
