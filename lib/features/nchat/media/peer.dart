import 'dart:io';

import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:kumaanime/features/nchat/settings/storage/usage.dart';

import 'gateway.dart';
import 'peer_deadline.dart';
import 'peer_frames.dart';
import 'peer_signaling.dart';

/// The coordinator decides eligibility and owns recovery. A successful send
/// means the server verified the recipient's per-device receipt, not that SCTP
/// merely queued the last encrypted frame.
final class MediaPeer {
  MediaPeer(this._api, this._iceServers);
  final MediaGateway _api;
  final List<dynamic> _iceServers;

  Future<bool> send(
    String id,
    File ciphertext, {
    required bool Function() active,
    required void Function(double) progress,
  }) => _attempt(
    id,
    active,
    sending: true,
    transfer: (frames, channel) async {
      Future<void> sendFrame(RTCDataChannelMessage frame) async {
        // The remote credit cannot override the native queue ceiling.
        if (frames.transferred % (PeerFrames.frameBytes * PeerFrames.window) ==
            0) {
          while (await channel.getBufferedAmount() > PeerFrames.frameBytes) {
            frames.deadline.check();
            await Future<void>.delayed(const Duration(milliseconds: 20));
          }
          frames.deadline.check();
        }
        await channel.send(frame);
      }

      await frames.transmit(ciphertext, sendFrame, progress);
      final status = await frames.deadline.wait(
        () => _api.call('status', {'id': id}),
      );
      if (!peerReceipt(status)) return false;
      progress(1);
      return true;
    },
  );

  Future<bool> receive(
    String id,
    File destination, {
    required int bytes,
    required bool Function() active,
    void Function(double)? progress,
    required Future<void> Function() persistAndAck,
  }) => _attempt(
    id,
    active,
    sending: false,
    transfer: (frames, channel) async {
      await frames.receive(
        destination,
        bytes,
        channel.send,
        progress,
        persistAndAck,
      );
      return true;
    },
  );

  Future<bool> _attempt(
    String id,
    bool Function() active, {
    required bool sending,
    required Future<bool> Function(PeerFrames, RTCDataChannel) transfer,
  }) async {
    final usage = NChatUsage.instance;
    final network = usage.network;
    final deadline = PeerDeadline(
      () =>
          !usage.background &&
          !usage.syncPaused.value &&
          usage.network == network &&
          _api.current &&
          active(),
    );
    final frames = PeerFrames(deadline, sending: sending);
    final signal = PeerSignaling(_api, id, frames);
    void onChange() {
      if (!deadline.active) deadline.stop();
    }

    usage.addListener(onChange);
    try {
      final channel = await deadline.wait(() => signal.connect(_iceServers));
      deadline.connected();
      return await transfer(frames, channel) && deadline.active;
    } on Object {
      // Native WebRTC also throws strings. Never log SDP, ICE or user data.
      if (!sending && !usage.syncPaused.value && _api.current) {
        _api.call('signal', {
          'id': id,
          'signal': {'type': 'decline'},
        }).ignore();
      }
      return false;
    } finally {
      usage.removeListener(onChange);
      deadline.stop();
      signal.dispose();
      usage.transfer(
        _api.owner,
        up: sending ? frames.transferred : 0,
        down: sending ? 0 : frames.transferred,
        kind: TrafficKind.media,
      );
    }
  }
}
