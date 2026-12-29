import 'dart:async';
import 'dart:collection';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter_webrtc/flutter_webrtc.dart';

import 'peer_deadline.dart';

/// One reliable, ordered SCTP stream per encrypted attachment. The receiver
/// grants at most one window and only after the previous window reached disk.
/// This bounds both native send buffering and outstanding asynchronous writes.
final class PeerFrames {
  PeerFrames(this.deadline, {required this.sending});

  static const frameBytes = 16 * 1024;
  static const window = 32;
  final PeerDeadline deadline;
  final bool sending;
  final _queue = Queue<RTCDataChannelMessage>();
  Completer<RTCDataChannelMessage>? _reader;
  int _credit = 0;
  bool _awaitingReceipt = false;
  bool _disconnected = false;
  int transferred = 0;

  void add(RTCDataChannelMessage message) {
    if (!deadline.active) return;
    if (message.isBinary == sending ||
        (message.isBinary
            ? message.binary.isEmpty || message.binary.length > frameBytes
            : message.text.length > 32) ||
        (sending ? _queue.isNotEmpty : _credit == 0)) {
      deadline.stop();
      return;
    }
    if (!sending) _credit--;
    final reader = _reader;
    if (reader == null) {
      _queue.addLast(message);
    } else {
      _reader = null;
      reader.complete(message);
    }
  }

  void disconnected() {
    if (_disconnected) return;
    _disconnected = true;
    // A recipient may close right after committing its receipt. This is only
    // a wakeup for the sender's status request, never evidence of delivery.
    if (!_awaitingReceipt) {
      deadline.stop();
    } else if (sending) {
      _reader?.completeError(StateError('peer_disconnected'));
      _reader = null;
    }
  }

  Future<RTCDataChannelMessage> _next() {
    deadline.check();
    if (_queue.isNotEmpty) return Future.value(_queue.removeFirst());
    return deadline.wait(
      () => (_reader = Completer<RTCDataChannelMessage>()).future,
    );
  }

  Future<void> transmit(
    File ciphertext,
    Future<void> Function(RTCDataChannelMessage) send,
    void Function(double) progress,
  ) async {
    final source = await ciphertext.open();
    try {
      final bytes = await source.length();
      if (bytes <= 0 || (await _next()).text != 'ready:$bytes') {
        throw const FormatException('peer_size');
      }
      while (transferred < bytes) {
        deadline.check();
        final length = math.min(frameBytes, bytes - transferred);
        final data = await source.read(length);
        if (data.length != length) throw const FormatException('peer_eof');
        await deadline.wait(() => send(RTCDataChannelMessage.fromBinary(data)));
        transferred += length;
        if (transferred == bytes) {
          _awaitingReceipt = true;
          deadline.confirming();
        } else if (transferred % (window * frameBytes) == 0) {
          if ((await _next()).text != 'next:$transferred') {
            throw const FormatException('peer_window');
          }
          deadline.advanced();
          progress(transferred / bytes);
        }
      }
    } finally {
      await source.close();
    }
    if (_disconnected) return;
    try {
      if ((await _next()).text != 'stored') {
        throw const FormatException('peer_receipt');
      }
    } on StateError {
      if (!_disconnected || !deadline.active) rethrow;
    }
  }

  Future<void> receive(
    File destination,
    int bytes,
    Future<void> Function(RTCDataChannelMessage) send,
    void Function(double)? progress,
    Future<void> Function() persistAndAck,
  ) async {
    deadline.check();
    if (bytes <= 0) throw const FormatException('peer_size');
    await destination.create(exclusive: true);
    final sink = await destination.open(mode: FileMode.writeOnly);
    Future<void> grant(String message) {
      final outstanding = bytes - transferred;
      _credit = math.min(window, (outstanding + frameBytes - 1) ~/ frameBytes);
      return deadline.wait(() => send(RTCDataChannelMessage(message)));
    }

    try {
      await grant('ready:$bytes');
      while (transferred < bytes) {
        final data = (await _next()).binary;
        if (data.length != math.min(frameBytes, bytes - transferred)) {
          throw const FormatException('peer_frame');
        }
        await sink.writeFrom(data);
        transferred += data.length;
        if (transferred < bytes && transferred % (window * frameBytes) == 0) {
          deadline.advanced();
          await grant('next:$transferred');
          progress?.call(transferred / bytes);
        }
      }
      await sink.flush();
    } finally {
      await sink.close();
    }
    deadline.confirming();
    progress?.call(1);
    deadline.check();
    // Do not race staging cleanup against decryption, local commit or the
    // authenticated server ACK. The coordinator rechecks its session there.
    await persistAndAck();
    deadline.check();
    _awaitingReceipt = true;
    if (!_disconnected) {
      await deadline.wait(() => send(RTCDataChannelMessage('stored')));
    }
  }
}

bool peerReceipt(Map<String, dynamic> status) =>
    status['total'] == 1 &&
    status['delivered'] == 1 &&
    const {'ready', 'published', 'delivered'}.contains(status['state']);
