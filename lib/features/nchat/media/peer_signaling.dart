import 'dart:async';

import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:kumaanime/features/nchat/calls/session/call_ice.dart';

import 'gateway.dart';
import 'peer_deadline.dart';
import 'peer_frames.dart';

/// Both endpoints pre-register one reliable, ordered channel before SDP. No
/// track, microphone/camera permission or app-supplied relay is needed.
final class PeerSignaling {
  PeerSignaling(this.api, this.id, this.frames);

  final MediaGateway api;
  final String id;
  final PeerFrames frames;
  PeerDeadline get _deadline => frames.deadline;
  final _open = Completer<void>();
  RTCPeerConnection? _connection;
  RTCDataChannel? _channel;
  RemoteIceQueue? _remote;
  Future<void> _local = Future.value();
  bool get _connecting => !_open.isCompleted && _deadline.active;

  Future<RTCDataChannel> connect(List<dynamic> iceServers) async {
    final pc = await createPeerConnection({
      'iceServers': iceServers,
      'sdpSemantics': 'unified-plan',
    });
    if (!_deadline.active) {
      pc.dispose().ignore();
      throw StateError('peer_stopped');
    }
    _connection = pc;
    _remote = RemoteIceQueue(pc.addCandidate);
    pc.onConnectionState = (state) {
      if (state == RTCPeerConnectionState.RTCPeerConnectionStateDisconnected ||
          state == RTCPeerConnectionState.RTCPeerConnectionStateFailed ||
          state == RTCPeerConnectionState.RTCPeerConnectionStateClosed) {
        frames.disconnected();
      }
    };
    pc.onIceConnectionState = (state) {
      if (state == RTCIceConnectionState.RTCIceConnectionStateDisconnected ||
          state == RTCIceConnectionState.RTCIceConnectionStateFailed ||
          state == RTCIceConnectionState.RTCIceConnectionStateClosed) {
        frames.disconnected();
      }
    };
    pc.onDataChannel = (_) => _deadline.stop();
    pc.onIceCandidate = _gathered;
    final channel = await pc.createDataChannel(
      'nova-media-v1',
      RTCDataChannelInit()
        ..negotiated = true
        ..id = 0
        ..binaryType = 'binary',
    );
    if (!_deadline.active) {
      channel.close().ignore();
      throw StateError('peer_stopped');
    }
    _channel = channel;
    channel.onMessage = frames.add;
    channel.onDataChannelState = _channelState;
    if (channel.state case final state?) _channelState(state);
    if (frames.sending) {
      // An omitted constraints argument requests audio/video in flutter_webrtc.
      await _publish(pc, await pc.createOffer(const {}));
    }
    await Future.any([_open.future, _poll(pc)]);
    _deadline.check();
    return channel;
  }

  void _channelState(RTCDataChannelState state) {
    if (state == RTCDataChannelState.RTCDataChannelOpen) {
      if (!_open.isCompleted) _open.complete();
    } else if (state != RTCDataChannelState.RTCDataChannelConnecting) {
      frames.disconnected();
    }
  }

  Future<void> _signal(Map<String, dynamic> data) async {
    _deadline.check();
    await api.call('signal', {'id': id, 'signal': data});
  }

  void _gathered(RTCIceCandidate candidate) {
    final value = candidate.candidate;
    if (!_connecting || value == null || value.isEmpty) return;
    _local = _local
        .then((_) async {
          if (!_connecting) return;
          await _signal({
            'type': 'ice',
            'candidate': value,
            'sdpMid': candidate.sdpMid ?? '0',
            'sdpMLineIndex': candidate.sdpMLineIndex ?? 0,
          });
        })
        .onError((Object error, _) {
          if (_connecting) _deadline.stop();
        });
  }

  Future<void> _publish(
    RTCPeerConnection pc,
    RTCSessionDescription local,
  ) async {
    _deadline.check();
    await pc.setLocalDescription(local);
    await _signal({'type': local.type, 'sdp': local.sdp});
  }

  Future<void> _poll(RTCPeerConnection pc) async {
    var cursor = 0;
    var described = false;
    while (_connecting) {
      final page = await api.call('signals', {'id': id, 'after': cursor});
      if (!_connecting) break;
      for (final item in page['items'] as List) {
        if (!_connecting) return;
        final seq = item['seq'] as int;
        if (seq <= cursor) throw const FormatException('peer_sequence');
        cursor = seq;
        final signal = item['signal'] as Map;
        final type = signal['type'];
        if (type == 'decline') throw StateError('peer_declined');
        if (type == 'ice') {
          await _remote!.add(
            0,
            RTCIceCandidate(
              signal['candidate'] as String,
              signal['sdpMid'] as String,
              signal['sdpMLineIndex'] as int,
            ),
          );
          continue;
        }
        if (described || type != (frames.sending ? 'answer' : 'offer')) {
          throw const FormatException('peer_description');
        }
        described = true;
        final sdp = signal['sdp'] as String;
        final sections = RegExp(r'^m=\S+', multiLine: true).allMatches(sdp);
        if (sections.length != 1 || sections.first[0] != 'm=application') {
          throw const FormatException('peer_media');
        }
        await pc.setRemoteDescription(RTCSessionDescription(sdp, type));
        if (!_connecting) return;
        await _remote!.ready(0);
        if (!frames.sending && _connecting) {
          await _publish(pc, await pc.createAnswer(const {}));
        }
      }
      if (_connecting)
        await Future<void>.delayed(const Duration(milliseconds: 500));
    }
  }

  void dispose() {
    _remote?.close();
    final channel = _channel;
    if (channel != null) {
      channel.onMessage = null;
      channel.onDataChannelState = null;
    }
    // flutter_webrtc disposes its channels first, before the native peer.
    // Platform teardown must never postpone the store-and-forward path.
    _connection?.dispose().ignore();
  }
}
