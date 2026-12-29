import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:kumaanime/core/app/logging.dart';
import 'package:kumaanime/core/monetization/novaFunctions.dart';

import 'call_record.dart';

final class HistoryCache {
  HistoryCache(this.owner)
    : _namespace = sha256
          .convert(utf8.encode('$novaApiBaseUrl:$owner'))
          .toString();

  final String owner;
  final String _namespace;
  static const _storage = FlutterSecureStorage();
  static Future<void> _pending = Future.value();
  final _saved = <CallLane, String>{};

  String _key(CallLane lane) => 'nchat.history.v1.$_namespace.${lane.name}';
  String get _hiddenKey => 'nchat.history.v1.$_namespace.hidden';

  Future<Set<String>> _readRemoved() async {
    final raw = await _storage.read(key: _hiddenKey);
    if (raw == null) return <String>{};
    final values = jsonDecode(raw);
    if (values is! List || values.any((entry) => entry is! String)) {
      throw const FormatException('Invalid call history selection');
    }
    return values.cast<String>().toSet();
  }

  Future<Set<String>> removed() async {
    await _pending;
    return _readRemoved();
  }

  Future<Set<String>> remove(Iterable<CallRecord> selected) {
    final keys = {
      for (final row in selected)
        if (!row.live) row.key,
    };
    final task = _pending.then((_) async {
      final removed = await _readRemoved();
      final previous = removed.length;
      removed.addAll(keys);
      if (previous != removed.length) {
        await _storage.write(
          key: _hiddenKey,
          value: jsonEncode(removed.toList(growable: false)),
        );
      }
      return removed;
    });
    _pending = task.then<void>((_) {}, onError: (Object _) {});
    return task;
  }

  Future<List<CallRecord>> load(CallLane lane) async {
    try {
      await _pending;
      final raw = await _storage.read(key: _key(lane));
      if (raw == null) return const [];
      final list = jsonDecode(raw);
      if (list is! List) return const [];
      _saved.putIfAbsent(lane, () => raw);
      return [
        for (final data in list.whereType<Map<String, dynamic>>())
          if (data['id'] case final String id)
            if (CallRecord.parse(owner, lane, id, data) case final row?) row,
      ];
    } on PlatformException catch (error) {
      Logs.messages.log('Call history unavailable locally: ${error.code}');
    } on FormatException {
      Logs.messages.log('Invalid local call history');
    }
    return const [];
  }

  Future<void> store(
    CallLane lane,
    List<CallRecord> rows,
    Map<String, Map<String, String>> profiles,
  ) {
    final key = _key(lane);
    final encoded = jsonEncode([
      for (final row in rows)
        if (!row.live)
          row.forCache(owner, peerName: profiles[row.peer]?['nickname']),
    ]);
    if (_saved[lane] == encoded) return Future.value();
    _saved[lane] = encoded;
    return _pending = _pending.then((_) async {
      try {
        if (encoded == '[]') {
          await _storage.delete(key: key);
        } else {
          await _storage.write(key: key, value: encoded);
        }
      } on PlatformException catch (error) {
        if (_saved[lane] == encoded) _saved.remove(lane);
        Logs.messages.log('Call history cache write failed: ${error.code}');
      }
    });
  }
}
