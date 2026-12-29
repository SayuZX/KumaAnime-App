import 'dart:convert';
import 'dart:math';

import 'package:kumaanime/core/monetization/novaFunctions.dart';
import 'package:kumaanime/core/social/socialService.dart';

final class RoomLink {
  static final _id = RegExp(r'^[A-Za-z0-9_-]{32}$');

  static String? parse(Uri uri) {
    if (uri.hasPort ||
        uri.userInfo.isNotEmpty ||
        uri.hasQuery ||
        uri.hasFragment)
      return null;
    final segments = uri.pathSegments;
    if (segments.isEmpty || !_id.hasMatch(segments.last)) return null;
    if (uri.scheme == 'https' &&
            uri.host == 'n.chat' &&
            segments.length == 2 &&
            segments.first == 'call' ||
        uri.scheme == 'kumaanime' &&
            uri.host == 'call' &&
            segments.length == 1) {
      return segments.last;
    }
    return null;
  }
}

final class RoomInfo {
  RoomInfo.fromMap(Map<String, dynamic> data)
    : id = data['id'] as String,
      convId = data['convId'] as String,
      title = data['title'] as String,
      video = data['video'] == true,
      channel = data['channel'] == true,
      count = data['count'] as int,
      canClose = data['close'] == true,
      reminder = data['remind'] == true,
      startsAt = _date(data['startsAt']),
      expiresAt = _date(data['expiresAt']);

  final String id, convId, title;
  final bool video, channel, canClose, reminder;
  final int count;
  final DateTime? startsAt, expiresAt;
  Uri get link => Uri.https('n.chat', '/call/$id');

  static DateTime? _date(Object? ms) =>
      ms is int && ms > 0 ? DateTime.fromMillisecondsSinceEpoch(ms) : null;

  bool scheduled(DateTime now) => startsAt?.isAfter(now) ?? false;
  bool expired(DateTime now) => !(expiresAt?.isAfter(now) ?? true);
}

final class RoomDirectory {
  RoomDirectory.fromMap(Map<String, dynamic> data)
    : manage = data['manage'] == true,
      enabled = data['enabled'] == true,
      _time = DateTime.fromMillisecondsSinceEpoch(data['serverTime'] as int),
      rooms = (data['rooms'] as List)
          .cast<Map<String, dynamic>>()
          .map(RoomInfo.fromMap)
          .toList() {
    int rank(RoomInfo room) => room.count > 0
        ? 0
        : room.channel
        ? 1
        : room.scheduled(_time)
        ? 3
        : 2;
    rooms.sort((a, b) {
      final order = rank(a).compareTo(rank(b));
      if (order != 0) return order;
      if (a.startsAt != null && b.startsAt != null)
        return a.startsAt!.compareTo(b.startsAt!);
      return a.title.compareTo(b.title);
    });
  }

  final bool manage, enabled;
  final List<RoomInfo> rooms;
  final DateTime _time;
  final _clock = Stopwatch()..start();
  DateTime get now => _time.add(_clock.elapsed);
}

final class RoomRepository {
  RoomRepository(this.owner);
  final String owner;

  bool get active => SocialService.instance.memberUid == owner;

  Future<Map<String, dynamic>> _request(
    String action,
    Map<String, dynamic> data,
  ) {
    if (!active)
      throw const NovaMemberException('unauthenticated', 'account_changed');
    return SocialService.instance.callAsMember(owner, 'nchatCallRoom', {
      'action': action,
      ...data,
    });
  }

  Future<String> resolve(String id) async =>
      (await _request('resolve', {'id': id}))['convId'] as String;

  Future<RoomDirectory> list(String convId) async =>
      RoomDirectory.fromMap(await _request('list', {'convId': convId}));

  Future<RoomInfo> create(
    String convId,
    String title, {
    required bool video,
    required bool channel,
    DateTime? startsAt,
  }) async => RoomInfo.fromMap(
    await _request('create', {
      'convId': convId,
      'title': title,
      'video': video,
      'channel': channel,
      'startsAt': startsAt?.millisecondsSinceEpoch ?? 0,
    }),
  );

  Future<void> remindCallback(String callId) async {
    await _request('callback', {'id': callId});
  }

  Future<void> close(String id) async {
    await _request('close', {'id': id});
  }

  Future<void> remind(String id, bool enable) async {
    await _request('remind', {'id': id, 'enable': enable});
  }
}

enum RoomCommand { hand, mute, spotlight, coHost, stage, reaction }

enum RoomReaction { like, love, applause }

enum RoomRole { host, coHost, member }

typedef RoomPresence = ({
  RoomRole role,
  bool hand,
  bool restricted,
  RoomReaction? reaction,
});

final _roles = RoomRole.values.asNameMap();
final _reactions = RoomReaction.values.asNameMap();

RoomPresence roomPresence(Map<String, dynamic> data) => (
  role: _roles[data['role']] ?? RoomRole.member,
  hand: data['hand'] == true,
  restricted: data['restricted'] == true,
  reaction: _reactions[data['reaction']],
);

final class RoomSignal {
  RoomSignal(this.repository, this.room) {
    final random = Random.secure();
    _device = base64UrlEncode(List.generate(24, (_) => random.nextInt(256)));
  }
  final RoomRepository repository;
  final RoomInfo room;
  late final String _device;
  String? _ticket;
  int? feed;
  bool restricted = false;

  Future<String> join(String offer, bool reduced) async {
    final response = await repository._request('join', {
      'id': room.id,
      'device': _device,
      'sdp': offer,
      'reduced': reduced,
    });
    _ticket = response['ticket'] as String;
    feed = response['feed'] as int;
    restricted = response['restricted'] == true;
    return response['answer'] as String;
  }

  Future<Map<String, dynamic>> sync({
    required bool mic,
    required bool camera,
    required bool sharing,
    List<int>? visible,
  }) => repository._request('sync', {
    'id': room.id,
    'ticket': _ticket,
    'mic': mic,
    'camera': camera,
    'sharing': sharing,
    if (visible != null) 'visible': visible,
  });

  Future<void> control(
    RoomCommand command, {
    bool? enable,
    int? target,
    RoomReaction? reaction,
  }) async {
    await repository._request('control', {
      'id': room.id,
      'ticket': _ticket,
      'command': command.name,
      if (enable != null) 'enable': enable,
      if (target != null) 'feed': target,
      if (reaction != null) 'reaction': reaction.name,
    });
  }

  Future<void> listen(String revision, String sdp) async {
    await repository._request('listen', {
      'id': room.id,
      'ticket': _ticket,
      'revision': revision,
      'sdp': sdp,
    });
  }

  Future<void> leave() async {
    final ticket = _ticket;
    _ticket = null;
    if (ticket == null || !repository.active) return;
    await repository._request('leave', {'id': room.id, 'ticket': ticket});
  }
}
