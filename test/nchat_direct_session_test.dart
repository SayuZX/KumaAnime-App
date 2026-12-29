import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:kumaanime/core/messages/callModels.dart';
import 'package:kumaanime/features/nchat/calls/session/call_ice.dart';
import 'package:kumaanime/features/nchat/calls/session/call_quality.dart';
import 'package:kumaanime/features/nchat/calls/session/call_session_manager.dart';

void main() {
  test('incoming ownership excludes a room until media release; stale callbacks cannot end the room', () async {
    final manager = CallSessionManager();
    final release = Completer<void>();
    int stops = 0;
    final incoming = manager.reserveDirect(
      id: 'first',
      title: 'First',
      video: true,
      restore: () {},
      leave: () async {
        stops++;
        await release.future;
      },
    )!;
    CallSessionLease? room() => manager.reserveGroup(
      id: 'second',
      title: 'Second',
      video: false,
      restore: (_) => const SizedBox(),
      leave: () async {},
    );
    incoming.connected();
    expect(manager.phase, CallPhase.ringing);
    expect(room(), isNull);
    incoming.connecting();
    incoming.connected();
    incoming.minimize();
    incoming.reconnecting();
    expect(manager.phase, CallPhase.reconnecting);
    expect(incoming.minimized, isTrue);
    incoming.connected();
    expect(manager.phase, CallPhase.ongoing);
    incoming.ending();
    final attempts = [incoming.leave(), incoming.leave()];
    incoming.connected();
    expect(manager.phase, CallPhase.ending);
    expect(room(), isNull);
    release.complete();
    await Future.wait(attempts);
    expect(stops, 1);
    incoming.release();
    final group = room()!;
    incoming.release();
    incoming.connected();
    await incoming.leave();
    expect(stops, 1);
    expect(manager.current, same(group));
    expect(manager.phase, CallPhase.connecting);
    expect(
      manager.reserveDirect(
        id: 'third',
        title: 'Third',
        video: false,
        restore: () {},
        leave: () async {},
      ),
      isNull,
    );
    group.release();
    expect(manager.phase, CallPhase.idle);
  });

  test('a cancelled direct call cannot be presented again by a delayed ringing event', () async {
    final manager = CallSessionManager();
    CallSessionLease? reserve(String id) => manager.reserveDirect(
      id: id,
      title: 'Peer',
      video: true,
      preparing: true,
      restore: () {},
      leave: () async {},
    );
    final call = reserve('outgoing')!;
    expect(call.phase, CallPhase.preparing);
    call.connected();
    expect(call.elapsed, Duration.zero);
    call.ringing();
    expect(call.phase, CallPhase.ringing);
    call.release();
    call.ringing();
    expect(reserve('outgoing'), isNull);
    manager.dismissIncoming('cancel-before-profile');
    expect(reserve('cancel-before-profile'), isNull);
    expect(manager.busy, isFalse);
    final next = reserve('next')!;
    expect(manager.forNativeAction(call.nativeId), isNull);
    expect(manager.forNativeAction(next.nativeId), same(next));
    next.release();
  });

  test('an OS hangup captured before rejoining the same room cannot stop the new session', () async {
    final manager = CallSessionManager();
    var stops = 0;
    CallSessionLease join() => manager.reserveGroup(
      id: 'channel',
      title: 'Room',
      video: false,
      restore: (_) => const SizedBox(),
      leave: () async {
        stops++;
      },
    )!;
    final stale = join()..release();
    final current = join()
      ..connected()
      ..minimize();
    await manager.forNativeAction(stale.nativeId)?.leave();
    expect(stops, 0);
    expect(current.minimized, isTrue);
    await manager.forNativeAction(current.nativeId)?.leave();
    await manager.forNativeAction(current.nativeId)?.leave();
    expect(stops, 1);
    current.release();
  });

  test(
    'speaker activity is only reported for measured inbound audio and expires',
    () {
      final stats = CallStats();
      StatsReport level(String type, String kind) =>
          StatsReport('r', type, 0, {'kind': kind, 'audioLevel': .3});
      stats.sample([
        level('inbound-rtp', 'video'),
        level('outbound-rtp', 'audio'),
      ]);
      expect(stats.speaking, isFalse);
      stats.sample([level('inbound-rtp', 'audio')]);
      expect(stats.speaking, isTrue);
      stats.sample([]);
      expect(stats.speaking, isFalse);
    },
  );

  test('trickled candidates apply only after matching SDP and serialize during an ICE restart', () async {
    final applied = <String>[];
    final delayed = Completer<void>();
    final started = Completer<void>();
    final queue = RemoteIceQueue((candidate) async {
      if (candidate.candidate == 'old-first') {
        started.complete();
        await delayed.future;
      }
      applied.add(candidate.candidate!);
    });
    RTCIceCandidate ice(String value) => RTCIceCandidate(value, 'video', 0);
    await queue.add(0, ice('old-first'));
    await queue.add(0, ice('old-second'));
    expect(applied, isEmpty);
    final first = queue.ready(0);
    await started.future;
    queue.begin(1);
    await queue.add(0, ice('stale'));
    await queue.add(1, ice('relay'));
    expect(applied, isEmpty);
    delayed.complete();
    await first;
    expect(applied, ['old-first']);
    await queue.ready(1);
    await queue.add(1, ice('relay'));
    await queue.add(1, ice('host'));
    queue.close();
    await queue.add(1, ice('late'));
    expect(applied, ['old-first', 'relay', 'host']);
  });

  test('interval loss recovers, ignores unselected ICE and never double-counts traffic on counter reset', () {
    final stats = CallStats();
    List<StatsReport> sample(int bytes, int received, int lost) => [
      StatsReport('receive', 'inbound-rtp', 0, {
        'bytesReceived': bytes,
        'packetsReceived': received,
        'packetsLost': lost,
      }),
      StatsReport('send', 'outbound-rtp', 0, {'bytesSent': bytes * 2}),
      StatsReport('unused', 'candidate-pair', 0, {
        'state': 'succeeded',
        'nominated': false,
        'currentRoundTripTime': .8,
      }),
    ];
    stats.sample(sample(1500, 50, 50));
    expect(stats.quality, CallQuality.poor);
    stats.sample(sample(1510, 100, 50));
    expect((stats.down, stats.up), (10, 20));
    expect(stats.quality, CallQuality.good);
    stats.sample(sample(20, 1, 0));
    expect((stats.down, stats.up), (0, 0));
    expect(stats.quality, CallQuality.unknown);
    stats.sample(sample(30, 19, 2));
    expect((stats.down, stats.up), (10, 20));
    expect(stats.quality, CallQuality.poor);
  });
}
