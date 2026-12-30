import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kumaanime/core/monetization/novaFunctions.dart';
import 'package:kumaanime/features/nchat/calls/rooms/room_call.dart';
import 'package:kumaanime/features/nchat/calls/rooms/room_downlink.dart';
import 'package:kumaanime/features/nchat/calls/rooms/room_repository.dart';
import 'package:kumaanime/features/nchat/calls/session/call_quality.dart';
import 'package:kumaanime/features/nova_together/services/audio_session_service.dart';
import 'package:kumaanime/features/nova_together/services/connection_service.dart';
import 'package:kumaanime/features/nova_together/services/rtc_service.dart';

void main() {
  final voice = RoomInfo.fromMap({
    'id': 'room',
    'convId': 'clan',
    'title': 'Voice',
    'count': 0,
    'together': true,
    'maxQuality': 2,
  });

  test('voice room offers a video lane without starting the camera', () {
    final call = RoomCall(
      RoomRepository('owner'),
      voice,
      mic: false,
      camera: true,
    );
    expect(call.room.mediaVideo, isTrue);
    expect(call.camera, isFalse);
    expect(call.sharing, isFalse);
    expect(call.mic, isFalse);
    call.dispose();
  });

  test(
    'device and server caps take precedence over a requested stream tier',
    () {
      expect(RtcService.quality(4, 2, saver: false), 2);
      expect(RtcService.quality(3, 4, saver: true), 0);
      expect(RtcService.quality(-1, 4, saver: false), 0);
      for (var tier = 0; tier < RtcService.profiles.length; tier++) {
        final good = RtcService.adaptive(tier, CallQuality.good);
        final fair = RtcService.adaptive(tier, CallQuality.fair);
        final poor = RtcService.adaptive(tier, CallQuality.poor);
        expect(fair.bitrate, lessThanOrEqualTo(good.bitrate));
        expect(fair.height, lessThanOrEqualTo(good.height));
        expect(fair.fps, lessThanOrEqualTo(good.fps));
        expect(poor.bitrate, lessThan(fair.bitrate));
        expect(poor.height, lessThanOrEqualTo(fair.height));
        expect(poor.fps, lessThanOrEqualTo(fair.fps));
      }
    },
  );

  test(
    'all three camera layers share one bitrate budget after screen replacement',
    () {
      final layers = RtcService.simulcast();
      for (final layer in layers) {
        RtcService.adaptEncoding(
          layer,
          layered: true,
          bitrate: 1000000,
          scale: 1.5,
          fps: 24,
        );
      }
      expect(
        layers.map((layer) => layer.maxBitrate!).reduce((a, b) => a + b),
        1000000,
      );
      expect(layers.map((layer) => layer.scaleResolutionDownBy), [6, 3, 1.5]);
      final fallback = layers.first;
      RtcService.adaptEncoding(
        fallback,
        layered: false,
        bitrate: 450000,
        scale: 1,
        fps: 15,
      );
      expect(fallback.scaleResolutionDownBy, 1);
      expect(fallback.maxBitrate, 450000);
    },
  );

  test(
    'gain follows a reconnecting account, not a recycled Janus feed',
    () async {
      final mix = RoomAudioSession();
      final receiver = RoomDownlink(
        RoomSignal(RoomRepository('owner'), voice),
        mix,
        () {},
        () => fail('Unexpected transport failure'),
      );
      Map<String, Object> person(int feed, String uid) => {
        'feed': feed,
        'uid': uid,
        'name': uid,
      };
      await receiver.apply({
        'participants': [person(2, 'one')],
      });
      await receiver.setVolume(2, .25);
      await receiver.setVolume(2, double.nan);
      await receiver.apply({
        'participants': [person(2, 'two'), person(3, 'one')],
      });
      expect(receiver.volume(2), 1);
      expect(receiver.volume(3), .25);
      await receiver.setVolume(3, -2);
      expect(receiver.volume(3), 0);
      await receiver.setVolume(3, 2);
      expect(receiver.volume(3), 1);
      await receiver.dispose();
    },
  );

  test(
    'reconnect budget resets after connectivity, never retries lost access',
    () {
      final recovery = ConnectionService();
      expect(
        recovery.retry(
          const NovaMemberException('permission-denied', 'premium_required'),
        ),
        isNull,
      );
      expect(
        recovery.retry(const SocketException('disconnect')),
        const Duration(seconds: 1),
      );
      expect(
        recovery.retry(TimeoutException('unreachable')),
        const Duration(seconds: 2),
      );
      expect(
        recovery.retry(const NovaMemberException('unavailable', 'offline')),
        const Duration(seconds: 4),
      );
      expect(recovery.retry(TimeoutException('unreachable')), isNull);
      recovery.connected();
      expect(
        recovery.retry(TimeoutException('unreachable')),
        const Duration(seconds: 1),
      );
    },
  );
}
