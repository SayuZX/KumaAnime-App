import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:hive/hive.dart';
import 'package:kumaanime/core/app/logging.dart';
import 'package:kumaanime/core/audio/fx/androidFxChannel.dart';
import 'package:kumaanime/core/audio/fx/audioFxProfile.dart';
import 'package:kumaanime/core/audio/fx/audioFxSettings.dart';
import 'package:kumaanime/core/audio/spatial/spatial_audio.dart';
import 'package:kumaanime/core/commons/enums/contentKind.dart';
import 'package:kumaanime/core/commons/enums/hiveEnums.dart';
import 'package:kumaanime/features/settings/controllers/settings_save.dart';
import 'package:kumaanime/ui/models/playerControllers/videoController.dart';

class AudioFxService extends ChangeNotifier {
  AudioFxService._() {
    _saved = _snapshot();
    AndroidFxChannel.status.addListener(_onEngineStatusChanged);
  }

  static final AudioFxService instance = AudioFxService._();

  static const _stateKey = 'audioFxState';
  static const _profilesKey = 'audioFxProfiles';
  static const _deviceMemoryKey = 'audioFxDeviceMemory';

  AudioFxSettings _current = AudioFxSettings.defaults;
  bool _autoProfileEnabled = true;
  bool _perDeviceMemoryEnabled = true;
  String _activeDeviceKey = 'default';
  List<AudioFxProfile> _customProfiles = [];
  Map<String, AudioFxSettings> _deviceMemory = {};
  VideoController? _controller;
  Object? _musicOwner;
  Timer? _persistDebounce;
  Future<void>? _initializing;
  bool _binauralPlayback = false;
  int _revision = 0;
  late var _saved = _snapshot();

  ({AudioFxSettings current, bool auto, bool memory, String device,
      List<AudioFxProfile> profiles, Map<String, AudioFxSettings> devices}) _snapshot() => (
    current: _current,
    auto: _autoProfileEnabled,
    memory: _perDeviceMemoryEnabled,
    device: _activeDeviceKey,
    profiles: List.of(_customProfiles),
    devices: Map.of(_deviceMemory),
  );

  AudioFxSettings get current => _current;
  bool get autoProfileEnabled => _autoProfileEnabled;
  bool get perDeviceMemoryEnabled => _perDeviceMemoryEnabled;
  String get activeDeviceKey => _activeDeviceKey;
  Map<String, AudioFxSettings> get deviceMemory =>
      Map.unmodifiable(_deviceMemory);

  List<AudioFxProfile> get profiles =>
      [...AudioFxProfile.builtIns, ..._customProfiles];

  AudioFxProfile? profileById(String id) {
    for (final p in profiles) {
      if (p.id == id) return p;
    }
    return null;
  }

  Future<Box> _box() async {
    final name = HiveBox.kumaanime.boxName;
    return Hive.isBoxOpen(name) ? Hive.box(name) : await Hive.openBox(name);
  }

  Future<void> init() => _initializing ??= _initialize();

  Future<void> _initialize() async {
    try {
      final box = await _box();

      final state = box.get(_stateKey) as Map?;
      if (state != null) {
        _current = AudioFxSettings.fromMap(state['settings'] as Map?);
        _autoProfileEnabled = state['autoProfile'] != false;
        _perDeviceMemoryEnabled = state['perDeviceMemory'] != false;
        if (!_androidFx) _activeDeviceKey = (state['activeDeviceKey'] as String?) ?? 'default';
      }

      final profileList = box.get(_profilesKey) as List?;
      _customProfiles = profileList
              ?.whereType<Map>()
              .map((m) => AudioFxProfile.fromMap(m))
              .toList() ??
          [];

      final memory = box.get(_deviceMemoryKey) as Map?;
      _deviceMemory = {};
      memory?.forEach((key, value) {
        if (value is Map) {
          _deviceMemory[key.toString()] = AudioFxSettings.fromMap(value);
        }
      });
    } catch (e) {
      Logs.app.log("[FX] Failed to load audio fx state: $e");
    }

    _saved = _snapshot();
    if (_androidFx) {
      final spatial = SpatialAudioService.instance;
      await spatial.init();
      spatial.addListener(_syncOutput);
      _syncOutput();
    }
    if (playerAttached) _applyToController();
    notifyListeners();
  }

  void _syncOutput() {
    final spatial = SpatialAudioService.instance;
    final changed = _binauralPlayback != spatial.spatialPlayback;
    _binauralPlayback = spatial.spatialPlayback;
    if (spatial.deviceKey != _activeDeviceKey) {
      onOutputDeviceChanged(spatial.deviceKey);
    } else if (changed && playerAttached) {
      _applyToController();
      notifyListeners();
    }
  }

  Future<void> attachMusic(Object owner, int sessionId) async {
    _musicOwner = owner;
    final attached = await AndroidFxChannel.attach(sessionId, musicOwner: owner);
    if (!attached || !identical(_musicOwner, owner)) return;
    _applyToController();
    notifyListeners();
  }

  void detachMusic(Object owner) {
    if (!identical(_musicOwner, owner)) return;
    _musicOwner = null;
    _engineMode = 'idle';
    _engineError = null;
    unawaited(AndroidFxChannel.detach(musicOwner: owner));
    if (_controller != null) _applyToController();
    notifyListeners();
  }

  void attachPlayer(VideoController controller) {
    _controller = controller;
    _applyToController();
  }

  void detachPlayer(VideoController controller) {
    if (identical(_controller, controller)) {
      _controller = null;
      if (_musicOwner != null) return;
      _engineMode = 'idle';
      _engineError = null;
    }
  }

  void setEnabled(bool value) {
    if (_current.enabled == value) return;
    _current = _current.copyWith(enabled: value);
    _afterMutation();
  }

  void selectProfile(String id, {bool auto = false}) {
    final profile = profileById(id);
    if (profile == null) return;
    if (auto && _current.profileId == id) return;

    final gains = FxBands.resample(
        profile.bandGainsDb, profile.bandCount, _current.bandCount);
    _current = _current.copyWith(
      profileId: id,
      bandGainsDb: gains,
      preampDb: profile.preampDb,
      virtualizerStrength: profile.virtualizerStrength,
      dialogueEnhance: profile.dialogueEnhance,
    );
    _afterMutation();
  }

  void setBandCount(int count) {
    if (!FxBands.supportedCounts.contains(count) || count == _current.bandCount)
      return;
    final gains =
        FxBands.resample(_current.bandGainsDb, _current.bandCount, count);
    _current = _current.copyWith(bandCount: count, bandGainsDb: gains);
    _afterMutation();
  }

  void setBandGain(int index, double db) {
    if (index < 0 || index >= _current.bandCount) return;
    final gains = List<double>.from(_current.bandGainsDb);
    gains[index] = db.clamp(-12.0, 12.0);
    _current = _current.copyWith(bandGainsDb: gains);
    _afterMutation();
  }

  void setPreamp(double db) {
    _current = _current.copyWith(preampDb: db.clamp(-12.0, 12.0));
    _afterMutation();
  }

  void setVirtualizer(double strength) {
    _current = _current.copyWith(virtualizerStrength: strength.clamp(0.0, 1.0));
    _afterMutation();
  }

  void setDialogue(double amount) {
    _current = _current.copyWith(dialogueEnhance: amount.clamp(0.0, 1.0));
    _afterMutation();
  }

  void setAutoProfileEnabled(bool value) {
    _autoProfileEnabled = value;
    _afterMutation(applyToPlayer: false);
  }

  void setPerDeviceMemoryEnabled(bool value) {
    _perDeviceMemoryEnabled = value;
    _afterMutation(applyToPlayer: false);
  }

  Future<AudioFxProfile?> saveCurrentAsProfile(String name) async {
    final id = 'custom_${DateTime.now().millisecondsSinceEpoch}';
    final profile = AudioFxProfile.fromSettings(id, name, _current);
    _customProfiles.add(profile);
    _current = _current.copyWith(profileId: id);
    _afterMutation(applyToPlayer: false);
    return await _persistState() ? profile : null;
  }

  Future<void> deleteProfile(String id) async {
    final before = _customProfiles.length;
    _customProfiles.removeWhere((p) => p.id == id && !p.isBuiltIn);
    if (_customProfiles.length == before) return;
    if (_current.profileId == id) {
      _current = _current.copyWith(profileId: 'flat');
    }
    _afterMutation(applyToPlayer: false);
    await _persistState();
  }

  void onOutputDeviceChanged(String deviceKey) {
    if (deviceKey.isEmpty || deviceKey == _activeDeviceKey) return;

    if (_perDeviceMemoryEnabled) {
      _deviceMemory[_activeDeviceKey] = _current;
      _activeDeviceKey = deviceKey;
      final stored = _deviceMemory[deviceKey];
      if (stored != null) {
        _current = stored;
        Logs.app.log("[FX] Restored audio fx snapshot for device '$deviceKey'");
      }
    } else {
      _activeDeviceKey = deviceKey;
    }
    _afterMutation();
  }

  void autoSelectForContent(ContentKind kind) {
    if (!_autoProfileEnabled ||
        !_current.enabled ||
        kind == ContentKind.unknown) return;
    switch (kind) {
      case ContentKind.anime:
        selectProfile('anime', auto: true);
        break;
      case ContentKind.movie:
        selectProfile('movie', auto: true);
        break;
      case ContentKind.music:
        selectProfile('music', auto: true);
        break;
      case ContentKind.unknown:
        break;
    }
  }

  Future<void> forgetDevice(String key) async {
    if (_deviceMemory.remove(key) == null) return;
    _revision++;
    await _persistState();
    notifyListeners();
  }

  Future<bool> resetAll() {
    _current = AudioFxSettings.defaults;
    _autoProfileEnabled = true;
    _perDeviceMemoryEnabled = true;
    _deviceMemory = {};
    _afterMutation();
    return _persistState();
  }

  void _afterMutation({bool applyToPlayer = true}) {
    _revision++;
    if (applyToPlayer) _applyToController();
    if (_perDeviceMemoryEnabled) {
      _deviceMemory[_activeDeviceKey] = _current;
    }
    _schedulePersist();
    notifyListeners();
  }

  String _engineMode = 'idle';
  String? _engineError;

  /// Last engine mode reported by the platform: dynamics | legacy | off | idle
  String get engineMode => _engineMode;

  /// Human readable reason the engine could not apply, if any
  String? get engineError => _engineError;

  bool get playerAttached => _controller != null || _musicOwner != null;

  bool get _androidFx =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  bool get effectsSupported =>
      !kIsWeb &&
      switch (defaultTargetPlatform) {
        TargetPlatform.android ||
        TargetPlatform.windows ||
        TargetPlatform.linux ||
        TargetPlatform.macOS =>
          true,
        _ => false,
      };

  bool supportsEffect(String effect) =>
      effectsSupported &&
      (!_androidFx ||
          (playerAttached && !(effect == 'virtualizer' && _binauralPlayback) &&
              AndroidFxChannel.status.value[effect] == true));

  void _onEngineStatusChanged() {
    if (!_androidFx || !playerAttached) return;
    _engineMode = AndroidFxChannel.lastMode;
    _engineError = AndroidFxChannel.lastError;
    notifyListeners();
  }

  void _applyToController() {
    final settings = _binauralPlayback && _current.virtualizerStrength > 0
        ? _current.copyWith(virtualizerStrength: 0)
        : _current;
    if (_musicOwner case final owner?) {
      unawaited(AndroidFxChannel.applyFx(settings, musicOwner: owner));
      return;
    }
    final controller = _controller;
    if (controller == null) {
      _engineMode = 'idle';
      _engineError = null;
      Logs.app.log("[FX] no player attached; settings stored only");
      return;
    }
    try {
      controller.applyAudioFx(settings);
      if (!_androidFx) _engineMode = effectsSupported ? 'software' : 'off';
    } catch (e) {
      _engineMode = 'off';
      _engineError = '$e';
      Logs.app.log("[FX] Failed to apply audio fx to player: $e");
    }
  }

  void _schedulePersist() {
    _persistDebounce?.cancel();
    _persistDebounce = Timer(const Duration(milliseconds: 500), () {
      unawaited(_persistState());
    });
  }

  Future<bool> _persistState() async {
    _persistDebounce?.cancel();
    final revision = _revision;
    final next = _snapshot();
    try {
      final box = await _box();
      await box.putAll({
        _stateKey: {
          'settings': next.current.toMap(),
          'autoProfile': next.auto,
          'perDeviceMemory': next.memory,
          'activeDeviceKey': next.device,
        },
        _deviceMemoryKey: next.devices.map((key, value) => MapEntry(key, value.toMap())),
        _profilesKey: next.profiles.map((profile) => profile.toMap()).toList(),
      });
      _saved = next;
      return true;
    } on HiveError catch (error) {
      settingsSaveFailed(error);
    } on IOException catch (error) {
      settingsSaveFailed(error);
    }
    if (_revision == revision) {
      _current = _saved.current;
      _autoProfileEnabled = _saved.auto;
      _perDeviceMemoryEnabled = _saved.memory;
      _activeDeviceKey = _saved.device;
      _deviceMemory = Map.of(_saved.devices);
      _customProfiles = List.of(_saved.profiles);
      _applyToController();
      notifyListeners();
    }
    return false;
  }
}
