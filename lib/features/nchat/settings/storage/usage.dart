import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:hive/hive.dart';
import 'package:kumaanime/core/commons/enums/hiveEnums.dart';

enum TrafficKind { messages, media, streaming, voice, video }

enum NChatNetwork { unknown, mobile, wifi, roaming, cellular }

/// Count only whole requests attributable to NChat. Profile reads, mixed
/// transactions and the rest of Nova share the same transport.
bool isNChatPath(Object? path) {
  if (path is! String) return false;
  final root = path.split('/');
  return switch (root.first) {
    'chats' || 'calls' || 'stickerCatalog' => true,
    'users' =>
      root.length >= 3 &&
          const {
            'nchatSettings',
            'mutedChats',
            'callHistory',
            'roomCalls',
          }.contains(root[2]),
    _ => root.first.startsWith('nchat_'),
  };
}

bool isNChatPayload(Map<String, dynamic> payload) {
  if (payload.containsKey('path')) return isNChatPath(payload['path']);
  var any = false;
  for (final key in const ['writes', 'reads']) {
    final rows = payload[key];
    if (rows is! List) continue;
    for (final row in rows) {
      if (row is! Map || !isNChatPath(row['path'])) return false;
      any = true;
    }
  }
  return any;
}

/// UTF-8 payload length without allocating a second copy of a socket frame.
int frameBytes(String frame) {
  var count = frame.length;
  for (var i = 0; i < frame.length; i++) {
    final c = frame.codeUnitAt(i);
    if (c < 0x80) continue;
    if (c < 0x800) {
      count++;
      continue;
    }
    if (c >= 0xd800 &&
        c < 0xdc00 &&
        i + 1 < frame.length &&
        frame.codeUnitAt(i + 1) & 0xfc00 == 0xdc00) {
      i++;
    }
    count += 2;
  }
  return count;
}

int localDay(DateTime date) =>
    DateTime.utc(date.year, date.month, date.day).millisecondsSinceEpoch ~/
    Duration.millisecondsPerDay;

/// Days are calendar days, not elapsed 24-hour periods, including at DST.
class TrafficLedger {
  TrafficLedger([Map? saved]) {
    if (saved == null) return;
    for (final item in saved.entries) {
      final row = item.value;
      if (item.key is int && row is Map) {
        _buckets[item.key as int] = {
          for (final e in row.entries)
            if (e.key is String && e.value is int && e.value >= 0)
              e.key as String: e.value as int,
        };
      }
    }
  }

  final _buckets = <int, Map<String, int>>{};
  static const _allTime = -1;

  void add(
    DateTime at,
    NChatNetwork network,
    TrafficKind kind, {
    required int up,
    required int down,
    required bool background,
  }) {
    if (up < 0 || down < 0 || up + down == 0) return;
    final day = localDay(at);
    if (!_buckets.containsKey(day)) {
      _buckets.removeWhere((d, _) => d != _allTime && d < day - 29);
    }
    for (final d in [_allTime, day]) {
      final stats = _buckets[d] ??= {};
      void add(String key, int bytes) => stats[key] = (stats[key] ?? 0) + bytes;
      add('up', up);
      add('down', down);
      add(kind.name, up + down);
      add(network.name, up + down);
      if (background) add('background', up + down);
    }
  }

  Map<String, int> totals(DateTime now, {int days = 0}) {
    if (days == 0)
      return Map.unmodifiable(_buckets[_allTime] ?? const <String, int>{});
    final total = <String, int>{};
    final today = localDay(now);
    for (var i = 0; i < days; i++) {
      _buckets[today - i]?.forEach(
        (key, n) => total[key] = (total[key] ?? 0) + n,
      );
    }
    return total;
  }

  Map<int, Map<String, int>> snapshot() => {
    for (final entry in _buckets.entries) entry.key: Map.of(entry.value),
  };
}

class NChatUsage extends ChangeNotifier with WidgetsBindingObserver {
  NChatUsage._();
  static final instance = NChatUsage._();
  static const _channel = MethodChannel('kumaanime.app/nchat_device');
  static String key(String uid) => 'nchat_traffic_v1:$uid';
  final syncPaused = ValueNotifier(false);
  final _ledgers = <String, TrafficLedger>{};
  final _dirty = <String>{};
  NChatNetwork network = NChatNetwork.unknown;
  bool background = false;
  bool _started = false;
  bool _allowSync = true;
  Timer? _flushTimer;
  Future<void>? _refresh;
  bool _staleNetwork = false;

  void start() {
    if (_started) return;
    _started = true;
    WidgetsBinding.instance.addObserver(this);
    didChangeAppLifecycleState(
      WidgetsBinding.instance.lifecycleState ?? AppLifecycleState.resumed,
    );
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'changed') {
        _staleNetwork = true;
        await refreshNetwork();
      }
    });
  }

  set allowBackgroundSync(bool value) {
    _allowSync = value;
    syncPaused.value = background && !value;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    background =
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached;
    syncPaused.value = background && !_allowSync;
    if (background) {
      unawaited(_flush());
    } else if (state == AppLifecycleState.resumed) {
      unawaited(refreshNetwork());
    }
    notifyListeners();
  }

  Future<T?> _platform<T>(String method) async {
    if (!Platform.isIOS && !Platform.isAndroid) return null;
    try {
      return await _channel.invokeMethod<T>(method);
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  Future<int?> availableSpace() => _platform<int>('available');

  Future<void> refreshNetwork() =>
      _refresh ??= _updateNetwork().whenComplete(() => _refresh = null);

  Future<void> _updateNetwork() async {
    do {
      _staleNetwork = false;
      final value = await _platform<String>('network');
      final next = NChatNetwork.values.firstWhere(
        (n) => n.name == value,
        orElse: () => NChatNetwork.unknown,
      );
      if (network != next) {
        network = next;
        notifyListeners();
      }
    } while (_staleNetwork);
  }

  Box? get _box {
    final name = HiveBox.kumaanime.boxName;
    return Hive.isBoxOpen(name) ? Hive.box(name) : null;
  }

  TrafficLedger _ledger(String uid) => _ledgers.putIfAbsent(uid, () {
    final stored = _box?.get(key(uid));
    return TrafficLedger(stored is Map ? stored : null);
  });

  Map<String, int> totals(String uid, {int days = 0}) =>
      _ledger(uid).totals(DateTime.now(), days: days);

  void transfer(
    String uid, {
    int up = 0,
    int down = 0,
    required TrafficKind kind,
  }) {
    if (!_started || uid.isEmpty || up < 0 || down < 0 || up + down == 0)
      return;
    _ledger(uid).add(
      DateTime.now(),
      network,
      kind,
      up: up,
      down: down,
      background: background,
    );
    _dirty.add(uid);
    _flushTimer ??= Timer(const Duration(seconds: 2), _flush);
  }

  Future<void> _flush() async {
    _flushTimer?.cancel();
    _flushTimer = null;
    final box = _box;
    if (_dirty.isEmpty || box == null) return;
    final ids = _dirty.toList(growable: false);
    _dirty.clear();
    notifyListeners();
    try {
      await box.putAll({
        for (final uid in ids) key(uid): _ledgers[uid]!.snapshot(),
      });
    } on HiveError {
      _dirty.addAll(ids);
    } on FileSystemException {
      _dirty.addAll(ids);
    }
  }

  Future<void> reset(String uid) async {
    final box = _box;
    if (box == null) throw HiveError('Chat storage unavailable');
    final previous = _ledger(uid);
    _dirty.remove(uid);
    final fresh = _ledgers[uid] = TrafficLedger();
    notifyListeners();
    var committed = false;
    try {
      await box.delete(key(uid));
      committed = true;
    } finally {
      if (!committed && _ledgers[uid] == fresh) {
        for (final row in fresh._buckets.entries) {
          final bucket = previous._buckets[row.key] ??= {};
          row.value.forEach(
            (key, bytes) => bucket[key] = (bucket[key] ?? 0) + bytes,
          );
        }
        _ledgers[uid] = previous;
        _dirty.add(uid);
        notifyListeners();
      }
    }
  }
}
