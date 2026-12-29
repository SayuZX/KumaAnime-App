import 'dart:async';

import 'package:kumaanime/core/monetization/novaFunctions.dart' show NovaMemberException;
import 'package:kumaanime/core/services/nova_world_cloud.dart';

typedef WorldMessage = void Function(Map<String, dynamic> data);

/// Only an explicit room join enables pose uploads. The ticket and the Firebase
/// identity stay on the native side; the engine only sees public avatars.
class WorldPresence {
  WorldPresence(this.cloud, this.send);
  final NovaWorldCloud? cloud;
  final WorldMessage send;
  String _guild = '';
  String? _ticket;
  int _generation = 0;
  int _sequence = 0;
  bool _busy = false;
  bool _active = true;
  final _pace = Stopwatch();
  Timer? _expiry;

  void _update(List<Map<String, dynamic>> peers) => send({
    'type': 'online',
    'online': {'guild': _guild, 'peers': peers},
  });

  void _status(String message) => send({'type': 'status', 'message': message});

  Future<void> _leave(String guild, String ticket) async {
    try {
      await cloud!.presence('leave', guild, ticket: ticket);
    } on Exception {
      // A disconnected player's pose also expires without a leave packet.
    }
  }

  void _clear() {
    ++_generation;
    _expiry?.cancel();
    final ticket = _ticket;
    if (ticket != null) unawaited(_leave(_guild, ticket));
    _ticket = null;
    _guild = '';
    _busy = false;
    _pace.stop();
  }

  Future<void> join(Object? code) async {
    final room = worldGuild(code);
    final service = cloud;
    _clear();
    _update(const []);
    if (room == '' || !_active) return;
    if (room == null) {
      _status('Kode grup: 1–24 huruf, angka, tanda hubung, atau garis bawah.');
      return;
    }
    if (service == null) {
      _status('Masuk ke akun Nova untuk bermain bersama.');
      return;
    }
    final generation = _generation;
    try {
      final result = await service.presence('join', room);
      final ticket = result['ticket'];
      if (ticket is! String || ticket.isEmpty || result['guild'] != room) {
        throw const FormatException('invalid_room');
      }
      if (generation != _generation) {
        unawaited(_leave(room, ticket));
        return;
      }
      _guild = room;
      _ticket = ticket;
      _sequence = 0;
      _receive(result);
    } on Exception {
      if (generation != _generation) return;
      _clear();
      _update(const []);
      _status('Grup belum tersambung. Coba gabung lagi.');
    }
  }

  void _receive(Map result) {
    final now = result['now'];
    if (now is! int || result['guild'] != _guild || result['peers'] is! List) {
      throw const FormatException('invalid_peers');
    }
    _expiry?.cancel();
    final peers = worldPeers(result['peers'], now);
    _update(peers);
    if (peers.isNotEmpty) {
      final rows = result['peers'] as List;
      final elapsed = Stopwatch()..start();
      void expire() {
        final sample = now + elapsed.elapsedMilliseconds;
        var remaining = worldPeerLifetime.inMilliseconds;
        for (final row in rows.take(worldPeerLimit)) {
          if (row is! Map || row['at'] is! int) continue;
          final delta =
              (row['at'] as int) + worldPeerLifetime.inMilliseconds - sample;
          if (delta > 0 && delta < remaining) remaining = delta;
        }
        _expiry = Timer(Duration(milliseconds: remaining), () {
          final live = worldPeers(rows, now + elapsed.elapsedMilliseconds);
          _update(live);
          if (live.isNotEmpty) expire();
        });
      }

      expire();
    }
  }

  Future<void> pose(Object? value) async {
    final ticket = _ticket;
    if (ticket == null ||
        !_active ||
        _busy ||
        (_pace.isRunning && _pace.elapsedMilliseconds < 1400))
      return;
    final pose = worldPose(value);
    if (pose == null) return;
    final generation = _generation;
    _busy = true;
    _pace
      ..reset()
      ..start();
    try {
      final result = await cloud!.presence(
        'pulse',
        _guild,
        ticket: ticket,
        pose: pose,
        sequence: ++_sequence,
      );
      if (generation == _generation && _active) _receive(result);
    } on NovaMemberException catch (e) {
      if (generation != _generation) return;
      if (e.code == 'failed-precondition' || e.code == 'permission-denied') {
        _clear();
        _update(const []);
        _status('Sesi grup berakhir. Gabung lagi untuk melanjutkan.');
      }
    } on Exception {
      if (generation == _generation) _update(const []);
    } finally {
      if (generation == _generation) _busy = false;
    }
  }

  void setActive(bool active) {
    if (_active == active) return;
    _active = active;
    if (!active) {
      _expiry?.cancel();
      _update(const []);
    }
  }

  void dispose() {
    _active = false;
    _clear();
  }
}
