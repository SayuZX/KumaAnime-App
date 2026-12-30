import 'package:kumaanime/core/database/nova_store.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:kumaanime/core/app/logging.dart';
import 'package:kumaanime/core/commons/enums/hiveEnums.dart';
import 'package:kumaanime/core/social/socialService.dart';
import 'package:kumaanime/features/nchat/settings/controllers/settings.dart';

enum NChatPresence { online, away, busy, offline }

class NChatPresenceCodec {
  NChatPresenceCodec._();

  static String encode(NChatPresence presence) => presence.name;

  static NChatPresence decode(String? raw) {
    switch (raw) {
      case 'away':
        return NChatPresence.away;
      case 'busy':
        return NChatPresence.busy;
      case 'offline':
        return NChatPresence.offline;
      default:
        return NChatPresence.online;
    }
  }
}

class NChatAccountPrefs {
  final NChatPresence presence;
  final bool showLastSeen;
  final bool sendReadReceipts;
  final bool showOnline;
  final bool messagePreview;

  const NChatAccountPrefs({
    this.presence = NChatPresence.online,
    this.showLastSeen = true,
    this.sendReadReceipts = true,
    this.showOnline = true,
    this.messagePreview = true,
  });

  NChatAccountPrefs copyWith({
    NChatPresence? presence,
    bool? showLastSeen,
    bool? sendReadReceipts,
    bool? showOnline,
    bool? messagePreview,
  }) {
    return NChatAccountPrefs(
      presence: presence ?? this.presence,
      showLastSeen: showLastSeen ?? this.showLastSeen,
      sendReadReceipts: sendReadReceipts ?? this.sendReadReceipts,
      showOnline: showOnline ?? this.showOnline,
      messagePreview: messagePreview ?? this.messagePreview,
    );
  }

  Map<String, dynamic> toMap() => {
    'presence': NChatPresenceCodec.encode(presence),
    'showLastSeen': showLastSeen,
    'sendReadReceipts': sendReadReceipts,
    'showOnline': showOnline,
    'messagePreview': messagePreview,
  };

  factory NChatAccountPrefs.fromMap(Map<dynamic, dynamic> map) {
    return NChatAccountPrefs(
      presence: NChatPresenceCodec.decode(map['presence']?.toString()),
      showLastSeen: (map['showLastSeen'] ?? map['showOnline']) != false,
      sendReadReceipts: map['sendReadReceipts'] != false,
      showOnline: map['showOnline'] != false,
      messagePreview: map['messagePreview'] != false,
    );
  }
}

class NChatAccountService {
  NChatAccountService._();

  static final NChatAccountService instance = NChatAccountService._();

  static const String _prefsKey = 'nchat_account_prefs';
  static const String _remoteField = 'nchatPrefs';

  final _settings = NChatSettings.instance;
  bool _loaded = false;
  String? _loadedUid;
  int _loadGeneration = 0;

  NChatAccountPrefs get prefs => !_settings.loaded || _settings.owner != _uid
      ? const NChatAccountPrefs()
      : NChatAccountPrefs(
          presence: NChatPresenceCodec.decode(_settings.text('presence')),
          showLastSeen: _settings.flag('showLastSeen'),
          showOnline: _settings.flag('showOnline'),
          sendReadReceipts: _settings.flag('sendReadReceipts'),
          messagePreview: _settings.flag('messagePreview'),
        );
  bool get isLoaded => isLoadedFor(_uid);
  bool isLoadedFor(String? uid) => _loaded && _loadedUid == uid;

  NovaStore get _db => NovaStore.instance;
  String? get _uid => SocialService.instance.memberUid;
  String _prefsKeyFor(String? uid) =>
      '${_prefsKey}_${uid == null || uid.isEmpty ? 'local' : uid}';

  Future<Box> _box() async {
    final name = HiveBox.kumaanime.boxName;
    return Hive.isBoxOpen(name) ? Hive.box(name) : await Hive.openBox(name);
  }

  Future<void> load() async {
    final uid = _uid;
    final generation = ++_loadGeneration;
    final box = await _box();
    if (generation != _loadGeneration || uid != _uid) return;
    _settings.attach(box, uid);
    final old = box.get(_prefsKeyFor(uid));
    Map? source = old is Map ? old : null;
    if (uid != null && !_settings.overridden('presence')) {
      try {
        final remote = (await _db.collection('users').doc(uid).get())
            .data()?[_remoteField];
        if (remote is Map) source = remote;
      } on FirebaseException catch (e) {
        Logs.messages.log('Account preferences: ${e.code}');
      }
    }
    if (generation != _loadGeneration || uid != _uid) return;
    if (source != null) {
      final legacy = source;
      final seed = NChatAccountPrefs.fromMap(legacy).toMap()
        ..removeWhere(
          (key, _) =>
              !legacy.containsKey(key) &&
              !(key == 'showLastSeen' && legacy['showOnline'] == false),
        );
      await _settings.migrate(seed);
    }
    if (generation != _loadGeneration || uid != _uid) return;
    _loadedUid = uid;
    _loaded = true;
  }

  Future<bool> save(NChatAccountPrefs next) async {
    if (!_settings.loaded || _settings.owner != _uid) return false;
    final before = prefs.toMap();
    final changed = next.toMap()
      ..removeWhere((key, value) => before[key] == value);
    return _settings.update(changed);
  }

  Future<bool> setPresence(NChatPresence presence) =>
      save(prefs.copyWith(presence: presence));
}
