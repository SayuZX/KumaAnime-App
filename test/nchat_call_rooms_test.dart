import 'package:flutter_test/flutter_test.dart';
import 'package:kumaanime/features/nchat/calls/rooms/room_repository.dart';

void main() {
  const id = 'abc_0123456789-ABCDEF0123456789z';
  final starts = DateTime.utc(2027, 1, 2, 23).millisecondsSinceEpoch;
  Map<String, dynamic> room(
    String name, {
    int? start,
    int people = 0,
    bool channel = false,
  }) => {
    'id': id,
    'convId': 'group',
    'title': name,
    'startsAt': start ?? 0,
    'expiresAt': channel ? null : (start ?? starts) + 86400000,
    'channel': channel,
    'count': people,
  };

  test('call link preserves case and rejects foreign domains, ports and ambiguous invite paths', () {
    final info = RoomInfo.fromMap(room('Channel', channel: true));
    expect(RoomLink.parse(info.link), id);
    expect(RoomLink.parse(Uri.parse('kumaanime://call/$id')), id);
    for (final url in [
      'http://n.chat/call/$id',
      'https://n.chat.example/call/$id',
      'https://example@n.chat/call/$id',
      'https://n.chat:444/call/$id',
      'https://n.chat/call/$id?target=other',
      'https://n.chat/call/$id#other',
      'https://n.chat/private/$id',
      'https://n.chat/call/$id/',
      'https://n.chat/call/short',
      'kumaanime://join/$id',
      'kumaanime://call/other/$id',
      'https://n.chat/call/${id}x',
    ]) {
      expect(RoomLink.parse(Uri.parse(url)), isNull, reason: url);
    }
  });

  test('a voice-first Premium channel can present without starting the camera', () {
    final channel = RoomInfo.fromMap({
      ...room('Watch', channel: true),
      'together': true,
      'video': false,
      'private': true,
      'watchSeed': {'contentId': 'cinema:42', 'unitId': 's1:3'},
    });
    expect(channel.mediaVideo, isTrue);
    expect(channel.video, isFalse);
    expect(channel.watchSeed, (contentId: 'cinema:42', unitId: 's1:3'));
    expect(channel.link.toString(), 'https://n.chat/call/$id');
    expect(channel.invitees, isEmpty);
    expect(RoomInfo.fromMap(room('Direct voice')).mediaVideo, isFalse);
  });

  test('server time determines join and expiry boundaries independently of local timezone', () {
    final scheduled = RoomInfo.fromMap(room('Later', start: starts));
    final at = DateTime.fromMillisecondsSinceEpoch(starts, isUtc: true);
    expect(
      scheduled.scheduled(at.subtract(const Duration(milliseconds: 1))),
      isTrue,
    );
    expect(scheduled.scheduled(at), isFalse);
    expect(scheduled.expired(at.add(const Duration(hours: 24))), isTrue);
    expect(
      RoomInfo.fromMap(room('Always open', channel: true))
          .expired(at.add(const Duration(days: 400))),
      isFalse,
    );
  });

  test('live conversations and voice channels precede available links and future calls', () {
    final directory = RoomDirectory.fromMap({
      'serverTime': starts - 60000,
      'rooms': [
        room('Later', start: starts + 3600000),
        room('Earlier', start: starts),
        room('Link'),
        room('Channel', channel: true),
        room('Ongoing', people: 2),
      ],
    });
    expect(directory.rooms.map((entry) => entry.title), [
      'Ongoing',
      'Channel',
      'Link',
      'Earlier',
      'Later',
    ]);
  });
}
