import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:hive/hive.dart';
import 'package:kumaanime/core/app/logging.dart';
import 'package:kumaanime/core/audio/fx/androidFxChannel.dart';
import 'package:kumaanime/core/audio/fx/audioFxProfile.dart';
import 'package:kumaanime/core/audio/fx/audioFxSettings.dart';
import 'package:kumaanime/core/commons/enums/contentKind.dart';
import 'package:kumaanime/core/commons/enums/hiveEnums.dart';
import 'package:kumaanime/ui/models/playerControllers/videoController.dart';

class AudioFxService extends ChangeNotifier {
  AudioFxService._() {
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
  Timer? _persistDebounce;
  bool _inited = false;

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

  Future<void> init() async {
    if (_inited) return;
    _inited = true;
    try {
      final box = await _box();

      final state = box.get(_stateKey) as Map?;
      if (state != null) {
        _current = AudioFxSettings.fromMap(state['settings'] as Map?);
        _autoProfileEnabled = state['autoProfile'] != false;
        _perDeviceMemoryEnabled = state['perDeviceMemory'] != false;
        _activeDeviceKey = (state['activeDeviceKey'] as String?) ?? 'default';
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

    if (_androidFx) {
      AndroidFxChannel.setDeviceChangedHandler((key, name) {
        onOutputDeviceChanged(key);
      });
      unawaited(AndroidFxChannel.getActiveAudioDevice().then((device) {
        final key = device?['key'];
        if (key != null && key.isNotEmpty) onOutputDeviceChanged(key);
      }));
    }
  }

  void attachPlayer(VideoController controller) {
    _controller = controller;
    _applyToController();
  }

  void detachPlayer(VideoController controller) {
    if (identical(_controller, controller)) {
      _controller = null;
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

  Future<AudioFxProfile> saveCurrentAsProfile(String name) async {
    final id = 'custom_${DateTime.now().millisecondsSinceEpoch}';
    final profile = AudioFxProfile.fromSettings(id, name, _current);
    _customProfiles.add(profile);
    _current = _current.copyWith(profileId: id);
    await _persistProfiles();
    _afterMutation(applyToPlayer: false);
    return profile;
  }

  Future<void> deleteProfile(String id) async {
    final before = _customProfiles.length;
    _customProfiles.removeWhere((p) => p.id == id && !p.isBuiltIn);
    if (_customProfiles.length == before) return;
    if (_current.profileId == id) {
      _current = _current.copyWith(profileId: 'flat');
    }
    await _persistProfiles();
    _afterMutation(applyToPlayer: false);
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
    await _persistState();
    notifyListeners();
  }

  void resetAll() {
    _current = AudioFxSettings.defaults;
    _autoProfileEnabled = true;
    _perDeviceMemoryEnabled = true;
    _deviceMemory = {};
    _afterMutation();
  }

  void _afterMutation({bool applyToPlayer = true}) {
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

  /// True when no player is bound, so nothing can be processed yet
  bool get playerAttached => _controller != null;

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
          (playerAttached && AndroidFxChannel.status.value[effect] == true));

  void _onEngineStatusChanged() {
    if (!_androidFx || !playerAttached) return;
    _engineMode = AndroidFxChannel.lastMode;
    _engineError = AndroidFxChannel.lastError;
    notifyListeners();
  }

  void _applyToController() {
    final controller = _controller;
    if (controller == null) {
      _engineMode = 'idle';
      _engineError = null;
      Logs.app.log("[FX] no player attached; settings stored only");
      return;
    }
    try {
      controller.applyAudioFx(_current);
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

  Future<void> _persistState() async {
    try {
      final box = await _box();
      await box.put(_stateKey, {
        'settings': _current.toMap(),
        'autoProfile': _autoProfileEnabled,
        'perDeviceMemory': _perDeviceMemoryEnabled,
        'activeDeviceKey': _activeDeviceKey,
      });
      await box.put(
        _deviceMemoryKey,
        _deviceMemory.map((key, value) => MapEntry(key, value.toMap())),
      );
    } catch (e) {
      Logs.app.log("[FX] Failed to persist audio fx state: $e");
    }
  }

  Future<void> _persistProfiles() async {
    try {
      final box = await _box();
      await box.put(
          _profilesKey, _customProfiles.map((p) => p.toMap()).toList());
    } catch (e) {
      Logs.app.log("[FX] Failed to persist audio fx profiles: $e");
    }
  }
}
