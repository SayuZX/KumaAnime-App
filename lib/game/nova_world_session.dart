import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:kumaanime/core/audio/audio_session_manager.dart';
import 'package:kumaanime/core/audio/spatial/spatial_audio.dart';
import 'package:kumaanime/core/services/nova_world_cloud.dart';
import 'package:kumaanime/core/services/nova_world_store.dart';
import 'package:kumaanime/core/social/socialService.dart';
import 'package:kumaanime/core/update/update.dart';
import 'package:kumaanime/features/game/widgets/world_photo.dart';
import 'package:kumaanime/features/nova_world/bridge/world_badges.dart';
import 'package:kumaanime/game/nova_world_presence.dart';
import 'package:kumaanime/game/nova_world_resource.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart';

enum WorldPhase {
  loading,
  playing,
  saving,
  conflict,
  saveFailed,
  failed,
  closed,
}

const _asset = 'assets/nova_world/index.html';
const _packed = bool.fromEnvironment('KUMA_PACKED_ASSETS');
const _worldOrigin = 'https://nova-world.invalid/index.html';

/// A cold WebView can spend most of its first frame linking GPU programs.
/// Only forward progress earns another foreground interval, never duplicate events.
final class WorldBootWatch {
  WorldBootWatch(this._onStall);

  final VoidCallback _onStall;
  Timer? _timer;
  int _percent = 0;
  bool _foreground = false;

  double get fraction => _percent / 100;

  void setForeground(bool active) {
    if (_foreground == active) return;
    _foreground = active;
    _arm();
  }

  bool advance(int percent) {
    if (percent <= _percent || percent >= 100) return false;
    _percent = percent;
    _arm();
    return true;
  }

  void _arm() {
    _timer?.cancel();
    if (_foreground) {
      _timer = Timer(const Duration(seconds: 40), _onStall);
    }
  }

  void dispose() {
    _timer?.cancel();
  }
}

bool worldAssetUrl(String value) {
  if (_packed) return value == _worldOrigin;
  final url = Uri.tryParse(value);
  return url != null &&
      url.scheme == 'file' &&
      url.host.isEmpty &&
      url.path.endsWith('/flutter_assets/$_asset') &&
      !url.hasQuery &&
      !url.hasFragment;
}

class NovaWorldSession extends ChangeNotifier {
  NovaWorldSession({
    required String? uid,
    required bool guest,
    required this.reduced,
    required this.saver,
    required this.sharePhoto,
    required this.openGuild,
    required this.locale,
  }) : _owner = worldOwner(uid, guest: guest),
       _cloud = guest ? null : NovaWorldCloud(uid!);

  final String _owner;
  final NovaWorldCloud? _cloud;
  final bool reduced;
  final bool saver;
  final Future<void> Function(Uint8List) sharePhoto;
  final Future<void> Function() openGuild;
  final String locale;
  AudioLease? _audio;
  SpatialAudioService? _spatial;
  List<double>? _sentSpatial;
  bool _audioBusy = false;
  bool get audioBusy => _audioBusy;
  bool _interrupted = false;
  bool _inGuild = false;
  bool _sharing = false;
  bool _logoutOnExit = false;
  bool get logoutOnExit => _logoutOnExit;
  EdgeInsets _insets = EdgeInsets.zero;
  final _haptics = Stopwatch();
  NovaWorldStore? _store;
  WebViewController? _view;
  WorldPresence? _presence;
  WorldBadgeBridge? _badges;
  WorldBootWatch? _boot;
  double? get bootProgress => _boot?.fraction;
  Timer? _heartbeat;
  Timer? _autosave;
  Map<String, dynamic>? _pendingSave;
  Map<String, dynamic>? _bootSave;
  Future<void>? _syncing;
  Future<void> _writes = Future.value();
  WorldSave _save = const WorldSave();
  WorldSave? _conflict;
  Map<String, dynamic>? _pendingExit;
  bool _visible =
      WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
  bool get _foreground => _visible && !_interrupted;
  bool _disposed = false;
  bool _ready = false;
  bool _localWarning = false;
  bool _firstSave = true;
  int _generation = 0;
  WorldPhase _phase = WorldPhase.loading;
  String _message = 'Membuka jurnal perjalanan…';
  Map<String, dynamic> _online = {};

  WorldPhase get phase => _phase;
  String get message => _message;
  WebViewController? get view => _view;
  String get saveStatus {
    if (_phase == WorldPhase.conflict) {
      final remote = _conflict!;
      return 'Perangkat: ${_stamp(_save.savedAt)}\nCloud: ${_stamp(remote.savedAt)}';
    }
    if (_phase == WorldPhase.saveFailed)
      return 'Jika keluar, perubahan terakhir akan hilang.';
    if (_cloud == null) return 'Tamu · Simpanan hanya di perangkat ini';
    if (_online['connected'] == true) return 'Akun Nova · Cloud tersambung';
    return _save.payload == null
        ? 'Akun Nova'
        : 'Perangkat · ${_stamp(_save.savedAt)}';
  }

  static String _stamp(int ms) {
    final dt = DateTime.fromMillisecondsSinceEpoch(ms);
    String two(int n) => n.toString().padLeft(2, '0');
    return '${dt.day}/${dt.month}/${dt.year} · ${two(dt.hour)}.${two(dt.minute)}';
  }

  void _show(WorldPhase phase, String message) {
    if (_disposed) return;
    _phase = phase;
    _publishWorld();
    _message = message;
    notifyListeners();
  }

  bool _current(int generation) => !_disposed && generation == _generation;

  Future<void> _initSpatial(int generation) async {
    final service = SpatialAudioService.instance;
    try {
      await service.init();
    } on Exception {
      // Optional audio preferences must never block loading the world.
      return;
    }
    if (!_current(generation)) return;
    _spatial = service..addListener(_syncSpatial);
    _syncSpatial();
  }

  void _syncSpatial() {
    if (!_foreground || _phase != WorldPhase.playing || _spatial == null) return;
    final values = _spatial!.settings.values;
    if (listEquals(_sentSpatial, values)) return;
    _sentSpatial = values;
    unawaited(_deliver({'type': 'spatial', 'values': values}, optional: true));
  }

  void _stopGame() {
    _flush();
    _spatial?.removeListener(_syncSpatial);
    _spatial = null;
    _sentSpatial = null;
    unawaited(_deliver({'type': 'disposeAudio'}, optional: true));
    unawaited(_audio?.release(resume: !_logoutOnExit));
    _audio = null;
    _interrupted = false;
    ++_generation;
    _ready = false;
    _boot?.dispose();
    _boot = null;
    _heartbeat?.cancel();
    _presence?.dispose();
    _presence = null;
    _badges?.dispose();
    _badges = null;
    _view = null;
    _bootSave = null;
  }

  void windowUnavailable() {
    if (_phase == WorldPhase.loading) {
      _fail('Layar permainan tidak dapat disiapkan. Coba lagi.');
    } else if (_phase == WorldPhase.playing) {
      setForeground(true);
      _status('Mode layar penuh tidak tersedia.');
    }
  }

  void setViewportInsets(EdgeInsets insets) {
    if (_insets == insets) return;
    _insets = insets;
    if (_foreground && _phase == WorldPhase.playing) _sendViewport();
  }

  void _sendViewport() => _send({
    'type': 'viewport',
    'insets': {
      'left': _insets.left,
      'top': _insets.top,
      'right': _insets.right,
      'bottom': _insets.bottom,
    },
  });

  void _fail(String error) {
    _stopGame();
    _show(WorldPhase.failed, error);
  }

  Future<void> start() async {
    _stopGame();
    _logoutOnExit = false;
    final generation = _generation;
    _online = {
      'name': _cloud == null ? 'Tamu' : 'Penjelajah',
      'connected': false,
      'calendar': null,
      'board': [],
      'peers': [],
      'guild': '',
    };
    _audioBusy = false;
    _show(WorldPhase.loading, 'Membuka jurnal perjalanan…');
    final audio = await AudioSessionManager.instance.acquire(
      AudioUse.world,
      onInterrupt: () => _interrupt(generation, true),
      onResume: () => _interrupt(generation, false),
    );
    if (!_current(generation)) {
      await audio?.release();
      return;
    }
    if (audio == null) {
      _audioBusy = true;
      _fail('');
      return;
    }
    _audio = audio;
    unawaited(_initSpatial(generation));
    try {
      if (_store == null) {
        final db = await NovaWorldStore.open(_owner);
        if (!_current(generation)) {
          await db.close();
          return;
        }
        _store = db;
      }
      await _writes;
      await _syncing;
      if (!_current(generation)) return;
      _save = await _store!.read();
      if (!_current(generation)) return;
      if (_cloud != null) {
        _show(WorldPhase.loading, 'Menyelaraskan perjalanan…');
        await _sync(initial: _save);
      }
      if (!_current(generation) || _phase != WorldPhase.loading) return;
      _bootSave = _save.decode();
      final cached = _bootSave?['clock'];
      if (cached is Map && _online['calendar'] == null)
        cached['premium'] = false;
    } on Exception {
      if (_current(generation)) {
        _fail(
          'Jurnal tidak bisa dibuka. Periksa ruang penyimpanan lalu coba lagi.',
        );
      }
      return;
    }
    _boot = WorldBootWatch(() {
      _fail(
        'Pemuatan dunia terhenti. Coba lagi untuk membuka perjalanan terakhir.',
      );
    })..setForeground(_foreground);
    _show(WorldPhase.loading, 'Membuka Nova World…');
    _presence = WorldPresence(_cloud, _send)..setActive(_foreground);
    try {
      final view = WebViewController();
      _view = view;
      notifyListeners();
      // The page must not navigate until the delegate, channel and settings
      // are all installed. Dispatch independent platform calls concurrently.
      await Future.wait<void>([
        view.setJavaScriptMode(JavaScriptMode.unrestricted),
        view.enableZoom(false),
        view.setBackgroundColor(const Color(0xff081b2a)),
        if (view.platform case final AndroidWebViewController android) ...[
          android.setVerticalScrollBarEnabled(false),
          android.setHorizontalScrollBarEnabled(false),
          android.setOverScrollMode(WebViewOverScrollMode.never),
          android.setMediaPlaybackRequiresUserGesture(false),
          android.setGeolocationEnabled(false),
        ],
        view.setNavigationDelegate(
          NavigationDelegate(
            onNavigationRequest: (request) =>
                request.isMainFrame && worldAssetUrl(request.url)
                ? NavigationDecision.navigate
                : NavigationDecision.prevent,
            onWebResourceError: (error) {
              if (_current(generation) && error.isForMainFrame == true) {
                _fail('Berkas permainan tidak bisa dimuat.');
              }
            },
          ),
        ),
        view.addJavaScriptChannel(
          'NovaHost',
          onMessageReceived: (event) {
            if (_current(generation)) _receive(event.message);
          },
        ),
      ]);
      if (!_current(generation)) return;
      if (_packed) {
        final page = await rootBundle.loadString(_asset, cache: false);
        if (_current(generation)) {
          await view.loadHtmlString(page, baseUrl: _worldOrigin);
        }
      } else {
        await view.loadFlutterAsset(_asset);
      }
    } on ArgumentError {
      if (_current(generation))
        _fail('Berkas permainan tidak tersedia. Perbarui aplikasi Nova.');
    } on Exception {
      if (_current(generation))
        _fail('WebView tidak dapat membuka Nova World.');
    }
  }

  Future<void> _bootWorld(int generation) async {
    final updates = UpdateController.instance;
    final resources = updates.resources;
    final high = updates.preferences.quality == 'high';
    try {
      await for (final message in worldResourceMessages(
        read: resources.tryRead,
        installedVersion: resources.installedVersion,
        highQuality: high,
      )) {
        if (!_current(generation)) return;
        await _deliver(message);
        if (!_current(generation)) return;
      }
      if (!_current(generation)) return;
      _sentSpatial = _spatial?.settings.values;
      _send({
        'type': 'boot',
        if (_sentSpatial != null) 'spatial': _sentSpatial,
        'locale': locale,
        'save': _bootSave,
        'online': _online,
        'reduced': reduced,
        'saver': saver,
        'guest': _cloud == null,
        'highQuality': high,
      });
      _bootSave = null;
    } on Exception {
      if (_current(generation)) {
        _fail(
          locale == 'id'
              ? 'Periksa berkas Nova World di Pusat Pembaruan lalu coba lagi.'
              : 'Check Nova World resources in the Update Center and try again.',
        );
      }
    }
  }

  void _send(Map<String, dynamic> data) => unawaited(_deliver(data));

  Future<void> _deliver(
    Map<String, dynamic> data, {
    bool optional = false,
  }) async {
    final controller = _view;
    if (controller == null || !_ready || (_disposed && !optional)) return;
    final generation = _generation;
    // JSON.parse preserves object keys as data rather than JavaScript syntax.
    final json = jsonEncode(jsonEncode(data));
    try {
      await controller.runJavaScript(
        'window.Nova.receive(JSON.parse($json));void 0;',
      );
    } on PlatformException {
      if (!optional && _current(generation) && _phase != WorldPhase.saving) {
        _fail('Permainan berhenti merespons. Buka kembali jurnal terakhir.');
      }
    }
  }

  void _status(String message) => _send({'type': 'status', 'message': message});

  Future<void> _share(Object? encoded) async {
    if (!_foreground || _sharing) return;
    _sharing = true;
    final generation = _generation;
    try {
      await sharePhoto(decodeWorldPhoto(encoded));
    } on Exception {
      if (_current(generation))
        _status('Foto tidak dapat dibagikan. Coba lagi.');
    } finally {
      _sharing = false;
    }
  }

  Future<void> _visitGuild() async {
    if (!_foreground || _inGuild || _cloud == null || _sharing) return;
    _inGuild = true;
    final generation = _generation;
    _send({'type': 'pause'});
    try {
      await openGuild();
    } finally {
      _inGuild = false;
      if (_current(generation) && _foreground && _phase == WorldPhase.playing) {
        _send({'type': 'resume'});
        unawaited(_sync());
      }
    }
  }

  void _receive(String raw) {
    if (raw.length > worldPhotoMaxChars + 128) return;
    final Object? data;
    try {
      data = jsonDecode(raw);
    } on FormatException {
      return;
    }
    if (data is! Map<String, dynamic>) return;
    final type = data['type'];
    if (type != 'photo' && raw.length > worldSaveBytes + 128) return;
    if (type == 'error' &&
        (_phase == WorldPhase.playing || _phase == WorldPhase.loading)) {
      final error = data['message'];
      _fail(
        error is String && error.toLowerCase().contains('webgl')
            ? 'Nova World membutuhkan WebGL 2. Perbarui sistem dan WebView perangkat.'
            : 'Dunia tidak dapat ditampilkan. Coba buka lagi dari simpanan terakhir.',
      );
      return;
    }
    if (_phase == WorldPhase.loading) {
      if (type == 'ready' && !_ready) {
        _ready = true;
        _boot!.advance(5);
        _show(WorldPhase.loading, 'Menyiapkan layar permainan…');
        unawaited(_bootWorld(_generation));
      } else if (type == 'loading' && _ready) {
        final percent = data['percent'];
        final label = data['label'];
        if (percent is int &&
            label is String &&
            label.isNotEmpty &&
            label.length <= 80 &&
            _boot!.advance(percent)) {
          _show(WorldPhase.loading, label);
        }
      } else if (type == 'loaded' && _ready) {
        _boot?.dispose();
        _boot = null;
        _presence?.setActive(_foreground);
        _show(WorldPhase.playing, '');
        _syncSpatial();
        _sendViewport();
        if (!_foreground) _send({'type': 'pause'});
        if (_cloud != null) {
          _badges = WorldBadgeBridge(_cloud.uid, locale, (badges) {
            unawaited(_deliver({'type': 'badges', 'badges': badges}, optional: true));
          })..start();
          _heartbeat = Timer.periodic(const Duration(seconds: 45), (_) {
            if (_foreground && _phase == WorldPhase.playing) unawaited(_sync());
          });
          if (_online['connected'] != true) {
            _status('Mode luring · Simpanan cloud akan dicoba lagi.');
          }
        }
      }
      return;
    }
    if (_phase != WorldPhase.playing &&
        !(_phase == WorldPhase.conflict && type == 'save'))
      return;
    switch (type) {
      case 'photo':
        unawaited(_share(data['jpeg']));
      case 'save':
      case 'exit':
        final save = data['save'];
        if (save is! Map<String, dynamic>) return;
        if (type == 'exit') {
          _logoutOnExit = _cloud != null && data['logout'] == true;
        }
        _pendingSave = save;
        if (type == 'exit' || !_foreground || _phase == WorldPhase.conflict) {
          _flush(exit: type == 'exit');
        } else {
          _autosave ??= Timer(const Duration(milliseconds: 400), _flush);
        }
      case 'sync':
        _flush();
        unawaited(_manualSync());
      case 'clan':
        unawaited(_visitGuild());
      case 'join':
        unawaited(_presence!.join(data['guild']));
      case 'presence':
        unawaited(_presence!.pose(data['pose']));
      case 'haptic':
        if (_foreground &&
            (!_haptics.isRunning || _haptics.elapsedMilliseconds >= 90)) {
          _haptics
            ..reset()
            ..start();
          unawaited(
            data['heavy'] == true
                ? HapticFeedback.heavyImpact()
                : HapticFeedback.lightImpact(),
          );
        }
    }
  }

  void _flush({bool exit = false}) {
    _autosave?.cancel();
    _autosave = null;
    final save = _pendingSave;
    if (save == null) return;
    _pendingSave = null;
    _checkpoint(save, exit: exit);
  }

  void _checkpoint(Map<String, dynamic> save, {required bool exit}) {
    if (exit) {
      _pendingExit = save;
      _show(WorldPhase.saving, 'Menyimpan perjalanan…');
    }
    final generation = _generation;
    final store = _store!;
    _writes = _writes.then((_) async {
      try {
        await store.checkpoint(encodeWorldSave(save));
        if (!_current(generation)) return;
        if (exit) {
          _pendingExit = null;
          unawaited(_finish(generation));
        } else {
          if (_firstSave || _localWarning) {
            _firstSave = false;
            _localWarning = false;
            _status('Perjalanan tersimpan di perangkat.');
          }
          if (!_foreground && _phase == WorldPhase.playing) unawaited(_sync());
        }
      } on Exception {
        if (!_current(generation)) return;
        if (exit) {
          _show(
            WorldPhase.saveFailed,
            'Simpanan gagal ditulis. Periksa ruang penyimpanan.',
          );
        } else if (!_localWarning) {
          _localWarning = true;
          _status('Gagal menyimpan. Periksa ruang penyimpanan perangkat.');
        }
      }
    });
  }

  Future<void> retrySave() async {
    if (_phase == WorldPhase.saveFailed) _checkpoint(_pendingExit!, exit: true);
  }

  Future<void> _finish(int generation) async {
    await _syncing;
    if (!_current(generation) || _phase != WorldPhase.saving) return;
    await _sync();
    if (_current(generation) && _phase == WorldPhase.saving) {
      _show(WorldPhase.closed, 'Perjalanan tersimpan.');
    }
  }

  Future<void> _manualSync() async {
    if (_cloud == null) {
      _status('Simpanan tamu hanya tersedia di perangkat ini.');
      return;
    }
    final generation = _generation;
    await _writes;
    await _syncing;
    if (!_current(generation) || _phase != WorldPhase.playing) return;
    await _sync();
    if (!_current(generation) || _phase != WorldPhase.playing) return;
    _status(
      _localWarning
          ? 'Simpanan perangkat bermasalah.'
          : _online['connected'] != true
          ? 'Cloud belum tersedia. Coba lagi nanti.'
          : _save.dirty
          ? 'Perubahan baru menunggu sinkronisasi.'
          : 'Cloud sudah mutakhir.',
    );
  }

  Future<void> _sync({WorldSave? initial}) => _syncing ??= _exchange(
    _generation,
    initial,
  ).whenComplete(() => _syncing = null);

  Future<void> _exchange(int generation, WorldSave? initial) async {
    final cloud = _cloud;
    if (cloud == null) return;
    final store = _store!;
    try {
      final sent = initial ?? await store.read();
      if (!_current(generation)) return;
      final reply = await cloud.sync(sent);
      if (!_current(generation)) return;
      final next = await store.reconcile(
        sent,
        reply.remote,
        playing: _phase != WorldPhase.loading,
      );
      if (!_current(generation)) return;
      if (next == null) {
        _conflict = reply.remote;
        _send({'type': 'pause'});
        _presence?.setActive(false);
        _flush();
        await _writes;
        if (!_current(generation)) return;
        _save = await store.read();
        if (!_current(generation)) return;
        _show(
          WorldPhase.conflict,
          'Ada dua perjalanan berbeda. Pilih satu untuk dilanjutkan. Simpanan lain akan diganti.',
        );
        return;
      }
      _save = next;
      _online.addAll(reply.online);
      _send({'type': 'online', 'online': reply.online});
    } on Exception {
      if (!_current(generation)) return;
      _online['connected'] = false;
      _send({
        'type': 'online',
        'online': {'connected': false},
      });
    }
  }

  Future<void> resolve({required bool useCloud}) async {
    if (_phase != WorldPhase.conflict) return;
    final remote = _conflict!;
    _stopGame();
    _show(WorldPhase.saving, 'Membuka simpanan pilihanmu…');
    try {
      await _writes;
      if (_disposed) return;
      await _store!.choose(remote, useCloud: useCloud);
      _conflict = null;
      if (!_disposed) await start();
    } on Exception {
      if (!_disposed) _fail('Simpanan belum bisa dipilih. Coba lagi.');
    }
  }

  void back() => _send({'type': 'back'});

  void _publishWorld() {
    if (_cloud != null && _cloud.uid == SocialService.instance.uid) {
      SocialService.instance.setActivity(
        'world',
        !_disposed && _foreground && _phase == WorldPhase.playing
            ? 'Nova World'
            : null,
      );
    }
  }

  void setForeground(bool active) {
    if (_visible == active) return;
    _visible = active;
    if (!_interrupted) unawaited(_applyForeground());
  }

  Future<void> _interrupt(int generation, bool interrupted) async {
    if (!_current(generation) || _interrupted == interrupted) return;
    _interrupted = interrupted;
    if (_visible) await _applyForeground();
  }

  Future<void> _applyForeground() async {
    final active = _foreground;
    _publishWorld();
    _boot?.setForeground(active);
    if (_phase != WorldPhase.playing) return;
    if (!active) _flush();
    _presence?.setActive(active);
    if (active) {
      _syncSpatial();
      _sendViewport();
    }
    if (!_inGuild) {
      final generation = _generation;
      await _deliver({'type': active ? 'resume' : 'pause'});
      if (active &&
          _current(generation) &&
          _foreground &&
          _phase == WorldPhase.playing) {
        unawaited(_sync());
      }
    }
  }

  Future<void> _close() async {
    await _writes;
    await _syncing;
    await _store?.close();
  }

  @override
  void dispose() {
    _disposed = true;
    _publishWorld();
    _stopGame();
    unawaited(_close());
    super.dispose();
  }
}
