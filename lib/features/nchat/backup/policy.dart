import 'dart:async';
import 'dart:math' as math;

import 'package:battery_plus/battery_plus.dart';
import 'package:flutter/widgets.dart';
import 'package:kumaanime/core/data/hive.dart';

import '../settings/storage/media_policy.dart';
import '../settings/storage/usage.dart';
import 'drive.dart';

enum BackupFrequency { never, manual, daily, weekly, monthly }

const backupMedia = {
  CacheCategory.images,
  CacheCategory.videos,
  CacheCategory.audio,
  CacheCategory.voice,
  CacheCategory.documents,
  CacheCategory.stickers,
};

class BackupPolicy {
  BackupPolicy({
    this.frequency = BackupFrequency.manual,
    this.wifi = true,
    this.charging = false,
    this.preferences = true,
    this.wallpapers = true,
    this.includeMedia = true,
    this.media = backupMedia,
  });
  final BackupFrequency frequency;
  final bool wifi, charging, preferences, wallpapers, includeMedia;
  final Set<CacheCategory> media;
  bool allows(CacheCategory category) =>
      includeMedia && media.contains(category);

  static String _key(String owner) => 'nchat.drive.policy.v1:$owner';
  static Future<BackupPolicy> read(String owner) async {
    final raw = (await appBox()).get(_key(owner));
    if (raw is! Map) return BackupPolicy();
    return BackupPolicy(
      frequency:
          BackupFrequency.values
              .where((v) => v.name == raw['frequency'])
              .firstOrNull ??
          BackupFrequency.manual,
      wifi: raw['wifi'] != false,
      charging: raw['charging'] == true,
      preferences: raw['preferences'] != false,
      wallpapers: raw['wallpapers'] != false,
      includeMedia: raw['includeMedia'] != false,
      media: {
        for (final category in backupMedia)
          if ((raw['media'] as List).contains(category.name)) category,
      },
    );
  }

  Future<void> save(String owner) async => (await appBox()).put(_key(owner), {
    'frequency': frequency.name,
    'wifi': wifi,
    'charging': charging,
    'preferences': preferences,
    'wallpapers': wallpapers,
    'includeMedia': includeMedia,
    'media': media.map((e) => e.name).toList(),
  });

  BackupPolicy withChanges({
    BackupFrequency? frequency,
    bool? wifi,
    bool? charging,
    bool? preferences,
    bool? wallpapers,
    bool? includeMedia,
    Set<CacheCategory>? media,
  }) => BackupPolicy(
    frequency: frequency ?? this.frequency,
    wifi: wifi ?? this.wifi,
    charging: charging ?? this.charging,
    preferences: preferences ?? this.preferences,
    wallpapers: wallpapers ?? this.wallpapers,
    includeMedia: includeMedia ?? this.includeMedia,
    media: media ?? this.media,
  );

  Future<void> stopAutomatic(String owner) async {
    if (frequency != BackupFrequency.manual && frequency != BackupFrequency.never) {
      await withChanges(frequency: BackupFrequency.manual).save(owner);
    }
  }

  bool canResume(Object job) {
    if (job case {'target': String target, 'paused': false}) {
      return target.isNotEmpty &&
          (target != 'backup' || frequency != BackupFrequency.never);
    }
    return false;
  }

  bool due(DateTime? last, DateTime now) {
    if (frequency == BackupFrequency.never ||
        frequency == BackupFrequency.manual)
      return false;
    if (last == null) return true;
    final next = switch (frequency) {
      BackupFrequency.monthly => DateTime(
        last.year,
        last.month + 1,
        math.min(last.day, DateTime(last.year, last.month + 2, 0).day),
        last.hour,
        last.minute,
      ),
      _ => DateTime(
        last.year,
        last.month,
        last.day + (frequency == BackupFrequency.weekly ? 7 : 1),
        last.hour,
        last.minute,
      ),
    };
    return !now.isBefore(next);
  }

  bool permitted(NChatNetwork network, BatteryState battery) {
    if (charging &&
        battery != BatteryState.charging &&
        battery != BatteryState.full)
      return false;
    return network == NChatNetwork.wifi ||
        (!wifi && network != NChatNetwork.unknown);
  }

  Future<void> check() async {
    final usage = NChatUsage.instance;
    await usage.refreshNetwork();
    final battery = charging
        ? await Battery().batteryState
        : BatteryState.unknown;
    if (!permitted(usage.network, battery))
      throw const BackupFailure(BackupIssue.conditions);
  }
}

/// One scheduler per app process. The persisted due time and job survive OS
/// suspension, and are reconsidered at launch, on resume and on network change.
class BackupScheduler with WidgetsBindingObserver {
  BackupScheduler(this.run);
  final Future<void> Function() run;
  Timer? _timer;
  bool _running = false, _pending = false;
  NChatNetwork? _last;
  void start() {
    if (_timer != null) return;
    WidgetsBinding.instance.addObserver(this);
    NChatUsage.instance.addListener(_network);
    _timer = Timer.periodic(const Duration(minutes: 10), (_) => tick());
    tick();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) tick();
  }

  void _network() {
    final value = NChatUsage.instance.network;
    if (_last == value) return;
    _last = value;
    if (value != NChatNetwork.unknown) tick();
  }

  Future<void> tick() async {
    if (_running) {
      _pending = true;
      return;
    }
    _running = true;
    try {
      do {
        _pending = false;
        await run();
      } while (_pending);
    } finally {
      _running = false;
    }
  }
}
