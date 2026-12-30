import 'dart:math' as math;

import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:kumaanime/features/nchat/calls/session/call_quality.dart';

typedef ShareProfile = ({int height, int fps, int bitrate});

abstract final class RtcService {
  static const profiles = <ShareProfile>[
    (height: 360, fps: 15, bitrate: 450000),
    (height: 480, fps: 24, bitrate: 1000000),
    (height: 720, fps: 30, bitrate: 2200000),
    (height: 1080, fps: 30, bitrate: 4200000),
    (height: 1080, fps: 60, bitrate: 7000000),
  ];

  static List<RTCRtpEncoding> simulcast() {
    final layers = [
      for (final rid in const ['q', 'h', 'f']) RTCRtpEncoding(rid: rid),
    ];
    for (final layer in layers) {
      adaptEncoding(layer, layered: true, bitrate: 1800000, scale: 1, fps: 30);
    }
    return layers;
  }

  // Janus may answer a single encoding. Always adapt the negotiated set,
  // never re-add a rejected RID or multiply the room's budget by layer count.
  static void adaptEncoding(
    RTCRtpEncoding encoding, {
    required bool layered,
    required int bitrate,
    required double scale,
    required int fps,
  }) {
    final (percent, divisor, cap) = switch (layered ? encoding.rid : null) {
      'q' => (10, 4, 15),
      'h' => (25, 2, 24),
      'f' => (65, 1, 60),
      _ => (100, 1, 60),
    };
    encoding.maxBitrate = bitrate * percent ~/ 100;
    encoding.maxFramerate = math.min(fps, cap);
    encoding.scaleResolutionDownBy = scale * divisor;
  }

  static int quality(int requested, int serverLimit, {required bool saver}) =>
      saver ? 0 : requested.clamp(0, serverLimit.clamp(0, profiles.length - 1));

  // WebRTC's congestion controller remains free to send below these ceilings.
  static ShareProfile adaptive(int quality, CallQuality link) {
    final source = profiles[quality];
    return switch (link) {
      CallQuality.poor => (height: 360, fps: 12, bitrate: 240000),
      CallQuality.fair => (
        height: math.min(source.height, 480),
        fps: math.min(source.fps, 20),
        bitrate: math.min(source.bitrate, 650000),
      ),
      _ => source,
    };
  }
}
