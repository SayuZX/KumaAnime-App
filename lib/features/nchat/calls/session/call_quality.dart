import 'package:flutter_webrtc/flutter_webrtc.dart';

enum CallQuality { unknown, good, fair, poor }

final class CallStats {
  final _previous = <String, int>{};
  int _samples = 0;
  int get sampleCount => _samples;
  int up = 0;
  int down = 0;
  int? roundTripMs;
  double? loss;
  CallQuality quality = CallQuality.unknown;
  bool speaking = false;

  int _delta(String id, String metric, num? raw) {
    if (raw == null) return 0;
    final key = '$id:$metric';
    final value = raw.toInt();
    final previous = _previous[key] ?? 0;
    _previous[key] = value;
    return value < previous ? 0 : value - previous;
  }

  void sample(Iterable<StatsReport> reports) {
    _samples++;
    up = down = 0;
    speaking = false;
    int received = 0, lost = 0;
    double? rtt, jitter;
    for (final report in reports) {
      final data = report.values;
      switch (report.type) {
        case 'inbound-rtp':
          final level = data['audioLevel'];
          if ((data['kind'] ?? data['mediaType']) == 'audio' &&
              level is num &&
              level > .02) {
            speaking = true;
          }
          down += _delta(report.id, 'bytes', data['bytesReceived'] as num?);
          received += _delta(
            report.id,
            'received',
            data['packetsReceived'] as num?,
          );
          lost += _delta(report.id, 'lost', data['packetsLost'] as num?);
          final seconds = data['jitter'];
          if (seconds is num && seconds > (jitter ?? 0))
            jitter = seconds.toDouble();
        case 'outbound-rtp':
          up += _delta(report.id, 'bytes', data['bytesSent'] as num?);
        case 'candidate-pair':
          if (data['state'] == 'succeeded' &&
              (data['nominated'] == true || data['selected'] == true)) {
            rtt = (data['currentRoundTripTime'] as num?)?.toDouble() ?? rtt;
          }
        case 'remote-inbound-rtp':
          rtt ??= (data['roundTripTime'] as num?)?.toDouble();
      }
    }
    roundTripMs = rtt == null ? null : (rtt * 1000).round();
    loss = received + lost == 0 ? null : lost / (received + lost);
    final fraction = loss ?? 0;
    final latency = roundTripMs ?? 0;
    final variation = jitter ?? 0;
    if (loss == null && rtt == null && jitter == null) {
      quality = CallQuality.unknown;
    } else if (latency >= 400 || fraction >= .08 || variation >= .08) {
      quality = CallQuality.poor;
    } else if (latency >= 180 || fraction >= .025 || variation >= .04) {
      quality = CallQuality.fair;
    } else {
      quality = CallQuality.good;
    }
  }
}
