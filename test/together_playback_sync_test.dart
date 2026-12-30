import 'package:flutter_test/flutter_test.dart';
import 'package:kumaanime/features/nchat/calls/rooms/room_repository.dart';
import 'package:kumaanime/features/nova_together/controllers/together_session.dart';
import 'package:kumaanime/features/nova_together/services/playback_sync_service.dart';

TogetherState _state({
  int revision = 1,
  int serverTime = 10000,
  int position = 5000,
  int startsAt = 0,
  bool playing = true,
  double speed = 1,
}) => TogetherState.fromMap({
  'revision': revision,
  'serverTime': serverTime,
  'position': position,
  'startsAt': startsAt,
  'playing': playing,
  'speed': speed,
  'current': {'key': 'episode', 'contentId': 'studio:series', 'unitId': '2'},
  'ready': ['host'],
  'buffering': [],
  'queue': [],
});

void main() {
  late PlaybackSyncService sync;
  const receipt = Duration(seconds: 10);
  const rtt = Duration(milliseconds: 120);
  setUp(() => sync = PlaybackSyncService());

  test('a late arrival during countdown waits until the server start, then advances at room speed', () {
    sync.accept(
      _state(startsAt: 13000, speed: 1.5),
      roundTrip: rtt,
      elapsed: receipt,
    );
    expect(sync.remaining(receipt), 2940);
    expect(
      sync.position(const Duration(seconds: 12)),
      const Duration(seconds: 5),
    );
    expect(
      sync.position(const Duration(milliseconds: 13940)),
      const Duration(milliseconds: 6500),
    );
    expect(sync.remaining(const Duration(milliseconds: 13940)), 0);
  });

  test('a delayed snapshot cannot overwrite a pause or seek', () {
    sync.accept(
      _state(revision: 5, playing: false, position: 400),
      roundTrip: rtt,
      elapsed: receipt,
    );
    expect(
      sync.accept(
        _state(revision: 4, serverTime: 10500),
        roundTrip: rtt,
        elapsed: receipt,
      ),
      isFalse,
    );
    expect(
      sync.accept(
        _state(revision: 5, serverTime: 9900),
        roundTrip: rtt,
        elapsed: receipt,
      ),
      isFalse,
    );
    expect(
      sync.position(const Duration(hours: 1)),
      const Duration(milliseconds: 400),
    );
  });

  test('late join and seek jump, small drift changes rate without starving a stalled decoder', () {
    sync.accept(_state(), roundTrip: Duration.zero, elapsed: receipt);
    ({bool play, Duration? seek, double speed}) plan(
      int local, {
      bool stalled = false,
      bool force = false,
    }) => sync.correction(
      elapsed: receipt,
      local: Duration(milliseconds: local),
      duration: const Duration(minutes: 24),
      buffering: stalled,
      force: force,
    );
    expect(plan(0).seek, const Duration(seconds: 5));
    expect(plan(0, stalled: true).seek, isNull);
    expect(plan(4500).speed, closeTo(1.045, .0001));
    expect(plan(5500).speed, closeTo(.955, .0001));
    expect(plan(4600, force: true).seek, const Duration(seconds: 5));
    expect(plan(5001), (play: true, seek: null, speed: 1.0));
  });

  test('long resolver time is not applied as additional playback time', () {
    sync.accept(_state(), roundTrip: rtt, elapsed: receipt);
    sync.accept(
      _state(revision: 2, position: 45000),
      roundTrip: const Duration(seconds: 9),
      elapsed: receipt,
    );
    expect(
      sync.position(receipt).inMilliseconds,
      inInclusiveRange(45000, 45150),
    );
  });

  test('a live invitation never opts in a viewer, leaks across standing suspension, or activates a personal call', () {
    TogetherSession session({required bool together}) {
      final room = RoomInfo.fromMap({
        'id': 'room',
        'convId': 'thread',
        'title': 'Film club',
        'together': together,
        'count': 2,
      });
      final result = TogetherSession(
        RoomSignal(RoomRepository('viewer'), room),
      );
      addTearDown(result.dispose);
      return result;
    }

    final state = <String, dynamic>{
      'revision': 2,
      'serverTime': 50,
      'position': 6000,
      'speed': 1,
      'playing': true,
      'startsAt': 0,
      'current': {
        'contentId': 'catalog:series',
        'unitId': 'ep1',
        'key': 'first',
      },
      'queue': [],
      'ready': ['host'],
      'buffering': [],
    };
    final direct = session(together: false)..update(state, rtt);
    expect(direct.available, isFalse);
    final group = session(together: true)..update(state, rtt);
    expect(group.available, isTrue);
    expect(group.watching, isFalse);
    expect(group.player, isNull);
    group.suspend(restricted: true);
    expect(group.failure, 'standing_restricted');
    expect(group.available, isFalse);
    group.update({...state, 'revision': 1, 'current': null}, rtt);
    expect(group.failure, isNull);
    expect(group.available, isFalse);
    expect(group.state?.revision, 1);
  });

  test('completion never seeks beyond the local source or restarts it', () {
    sync.accept(_state(position: 98000), roundTrip: rtt, elapsed: receipt);
    final plan = sync.correction(
      elapsed: receipt,
      local: const Duration(seconds: 60),
      duration: const Duration(seconds: 90),
      buffering: false,
    );
    expect(plan.play, isFalse);
    expect(plan.seek, const Duration(seconds: 90));
  });
}
