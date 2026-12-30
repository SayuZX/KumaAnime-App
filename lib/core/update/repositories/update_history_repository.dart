import '../models/update_state.dart';
import '../models/version.dart';
import '../storage/update_store.dart';

class UpdateHistoryRepository {
  UpdateHistoryRepository(this.store);
  final UpdateStore store;
  final _entries = <UpdateRecord>[];
  List<UpdateRecord> get records => List.unmodifiable(_entries);
  UpdateRecord? unread;
  String? _appVersion;

  Future<void> open(
    String version,
    String notes, {
    String? installError,
  }) async {
    final value = await store.load('history');
    for (final item in value['entries'] ?? []) {
      _entries.add(UpdateRecord.fromJson(item));
    }
    if (value['unread'] case final Map item)
      unread = UpdateRecord.fromJson(item);
    final previous = value['appVersion'];
    _appVersion = version;
    if (previous == version) return;
    if (previous is String &&
        VersionComparator.compare(version, previous) > 0) {
      await add(
        'core',
        version,
        notes,
        status: installError == null
            ? UpdateStatus.success
            : UpdateStatus.failed,
      );
    } else {
      await save();
    }
  }

  Future<void> add(
    String id,
    String version,
    String notes, {
    UpdateStatus status = UpdateStatus.success,
  }) async {
    final entry = UpdateRecord(
      id: id,
      version: version,
      date: DateTime.now().toUtc(),
      status: status,
      notes: notes,
    );
    if (status == UpdateStatus.success && (id == 'core' || id == 'world'))
      unread = entry;
    _entries.insert(0, entry);
    if (_entries.length > 60) _entries.removeLast();
    await save();
  }

  Future<void> save() => store.save('history', {
    'appVersion': _appVersion,
    'entries': _entries,
    'unread': unread,
  });
}

class UpdateNotificationService {
  UpdateNotificationService(this.store);
  final UpdateStore store;
  String? _version;
  DateTime? _after;

  Future<void> open() async {
    final value = await store.load('reminder');
    _version = value['version'];
    _after = DateTime.tryParse(value['after'] ?? '');
  }

  bool eligible(String version) =>
      version != _version || _after == null || DateTime.now().isAfter(_after!);

  Future<void> snooze(
    String version, {
    Duration delay = const Duration(days: 1),
  }) async {
    _version = version;
    _after = DateTime.now().toUtc().add(delay);
    await store.save('reminder', {
      'version': version,
      'after': _after!.toIso8601String(),
    });
  }
}

class UpdateScheduler {
  static const interval = Duration(hours: 6);
  bool due(UpdatePreferences preferences, DateTime? last) =>
      preferences.autoCheck &&
      (last == null ||
          DateTime.now().isBefore(last) ||
          DateTime.now().difference(last) >= interval);

  Iterable<String> automatic(
    UpdatePreferences prefs,
    Iterable<ModuleState> modules,
  ) sync* {
    for (final module in modules) {
      if (module.id == 'core' ||
          module.installedVersion == null ||
          module.status != UpdateStatus.available)
        continue;
      if (module.required ? prefs.autoDownload : prefs.autoOptional)
        yield module.id;
    }
  }
}
