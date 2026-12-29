import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/app/runtimeDatas.dart';
import 'package:kumaanime/core/audio/fx/audioFxService.dart';
import 'package:kumaanime/core/audio/models/audio_device.dart';
import 'package:kumaanime/core/audio/repositories/audio_repository.dart';
import 'package:kumaanime/core/audio/repositories/windows_audio_repository.dart';
import 'package:kumaanime/features/settings/controllers/settings_save.dart';
import 'package:kumaanime/core/data/types.dart';
import 'package:kumaanime/ui/models/playerControllers/fvp.dart';

class AudioProvider extends ChangeNotifier {
  final AudioRepository _repository;
  StreamSubscription<List<AudioDevice>>? _sub;

  List<AudioDevice> _devices = [];
  AudioDevice? _selectedDevice;
  bool _isAutoFollowDefault = true;
  double _volume = 1.0;
  bool _isMuted = false;
  int _audioSyncDelayMs = 0;
  FvpWrapper? _activePlayer;

  List<AudioDevice> get devices => _devices;
  AudioDevice? get selectedDevice => _selectedDevice;
  bool get isAutoFollowDefault => _isAutoFollowDefault;
  double get volume => _volume;
  bool get isMuted => _isMuted;
  int get audioSyncDelayMs => _audioSyncDelayMs;

  AudioProvider({AudioRepository? repository})
      : _repository = repository ?? WindowsAudioRepository() {
    _loadSettings();
    _initDeviceListener();
  }

  void attachPlayer(FvpWrapper player) {
    // A new player means a new anime: drop any rendition/decoder state the
    // previous title left behind before applying this session's settings.
    if (!identical(_activePlayer, player)) {
      player.resetAudioState();
      player.resetDecoders();
    }
    _activePlayer = player;
    _applyAudioToPlayer();
  }

  void detachPlayer() {
    _activePlayer = null;
  }

  void _loadSettings() {
    final s = currentUserSettings;
    _volume = s?.audioVolume ?? 1.0;
    _isMuted = s?.isMuted ?? false;
    _audioSyncDelayMs = s?.audioSyncDelay ?? 0;
    _isAutoFollowDefault = s?.autoFollowDefaultAudioDevice ?? true;
  }

  void _initDeviceListener() {
    refreshDevices();
    _sub = _repository.watchAudioDevices().listen((deviceList) {
      _devices = deviceList;
      _updateDeviceSelection();
      notifyListeners();
    });
  }

  Future<void> refreshDevices() async {
    _devices = await _repository.getAudioDevices();
    _updateDeviceSelection();
    notifyListeners();
  }

  void _updateDeviceSelection() {
    if (_devices.isEmpty) return;

    if (_isAutoFollowDefault) {
      _selectedDevice = _devices.firstWhere(
        (d) => d.isDefault,
        orElse: () => _devices.first,
      );
    } else {
      final savedId = currentUserSettings?.audioOutputDevice;
      if (savedId != null && savedId.isNotEmpty) {
        _selectedDevice = _devices.firstWhere(
          (d) => d.id == savedId || d.name == savedId,
          orElse: () => _devices.first,
        );
      } else {
        _selectedDevice = _devices.firstWhere(
          (d) => d.isDefault,
          orElse: () => _devices.first,
        );
      }
    }
    _applyAudioToPlayer();
    AudioFxService.instance.onOutputDeviceChanged(_selectedDevice?.id ?? 'default');
  }

  void selectDevice(AudioDevice device) async {
    if (!await saveSettings(SettingsModal(
      audioOutputDevice: device.id,
      autoFollowDefaultAudioDevice: device.isDefault,
    ))) return;
    _selectedDevice = device;
    _isAutoFollowDefault = device.isDefault;
    _applyAudioToPlayer();
    AudioFxService.instance.onOutputDeviceChanged(device.id);
    notifyListeners();
  }

  void setAutoFollowDefault(bool follow) async {
    if (!await saveSettings(SettingsModal(autoFollowDefaultAudioDevice: follow))) return;
    _isAutoFollowDefault = follow;
    _updateDeviceSelection();
    notifyListeners();
  }

  void setVolume(double vol) async {
    final next = vol.clamp(0.0, 1.0);
    if (!await saveSettings(SettingsModal(audioVolume: next, isMuted: next == 0))) return;
    _volume = next;
    _isMuted = next == 0;
    _applyAudioToPlayer();
    notifyListeners();
  }

  void toggleMute() async {
    final next = !_isMuted;
    if (!await saveSettings(SettingsModal(isMuted: next))) return;
    _isMuted = next;
    _applyAudioToPlayer();
    notifyListeners();
  }

  void setAudioSyncDelay(int delayMs) async {
    if (!await saveSettings(SettingsModal(audioSyncDelay: delayMs))) return;
    _audioSyncDelayMs = delayMs;
    _applyAudioToPlayer();
    notifyListeners();
  }

  void resetToDefault() async {
    if (!await saveSettings(SettingsModal(
      audioOutputDevice: 'default',
      autoFollowDefaultAudioDevice: true,
      audioVolume: 1.0,
      isMuted: false,
      audioSyncDelay: 0,
    ))) return;
    _loadSettings();
    if (_devices.isEmpty) {
      _applyAudioToPlayer();
    } else {
      _updateDeviceSelection();
    }
    notifyListeners();
  }

  void _applyAudioToPlayer() {
    if (_activePlayer == null) return;
    try {
      _activePlayer!.setVolume(_volume);
      _activePlayer!.setMute(_isMuted);
      _activePlayer!.setAudioSyncDelay(_audioSyncDelayMs);

      if (_selectedDevice != null) {
        if (_selectedDevice!.isDefault || _selectedDevice!.id == 'default') {
          _activePlayer!.setAudioDevice('default');
        } else {
          _activePlayer!.setAudioDevice(_selectedDevice!.name);
        }
      }
    } catch (_) {}
  }

  @override
  void dispose() {
    _sub?.cancel();
    _repository.dispose();
    super.dispose();
  }
}
