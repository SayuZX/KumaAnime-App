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

  int _revision = 0;
  bool _disposed = false;
  List<AudioDevice> _devices = const [];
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
    _sub = _repository.watchAudioDevices().listen((devices) {
      _revision++;
      _receive(devices);
    });
    unawaited(refreshDevices());
  }

  Future<void> refreshDevices() async {
    final request = ++_revision;
    final devices = await _repository.getAudioDevices();
    if (!_disposed && request == _revision) _receive(devices);
  }

  bool _same(AudioDevice? a, AudioDevice? b) =>
      a == b &&
      a?.name == b?.name &&
      a?.status == b?.status &&
      a?.type == b?.type &&
      a?.isDefault == b?.isDefault;

  void _receive(List<AudioDevice> devices) {
    if (_devices.length == devices.length) {
      var i = 0;
      while (i < devices.length && _same(_devices[i], devices[i])) {
        i++;
      }
      if (i == devices.length) return;
    }
    _devices = List.unmodifiable(devices);
    _updateDeviceSelection();
    notifyListeners();
  }

  void _updateDeviceSelection() {
    final saved = currentUserSettings?.audioOutputDevice;
    final available = _devices.where(
      (d) => d.status != AudioDeviceStatus.disconnected,
    );
    AudioDevice? next;
    if (!_isAutoFollowDefault &&
        saved != null &&
        saved.isNotEmpty &&
        saved != 'default') {
      // Older Windows builds persisted a PnP instance path or a friendly name.
      final id = saved
          .replaceFirst(RegExp(r'^SWD\\MMDEVAPI\\', caseSensitive: false), '')
          .toLowerCase();
      next =
          available.where((d) => d.id.toLowerCase() == id).firstOrNull ??
          available.where((d) => d.name == saved).singleOrNull;
    }
    next ??=
        available.where((d) => d.isDefault).firstOrNull ??
        available.firstOrNull;
    if (_same(next, _selectedDevice)) return;
    _selectedDevice = next;
    final key = next?.id ?? 'default';
    _activePlayer?.setAudioDevice(key);
    AudioFxService.instance.onOutputDeviceChanged(key);
  }

  Future<void> selectDevice(AudioDevice device) async {
    final current = _devices.where((d) => d.id == device.id).firstOrNull;
    if (current == null || current.status == AudioDeviceStatus.disconnected)
      return;
    await _saveRoute(
      SettingsModal(
        audioOutputDevice: current.id,
        autoFollowDefaultAudioDevice: current.isDefault,
      ),
    );
  }

  Future<void> setAutoFollowDefault(bool follow) =>
      _saveRoute(SettingsModal(autoFollowDefaultAudioDevice: follow));

  Future<void> _saveRoute(SettingsModal settings) async {
    if (!await saveSettings(settings) || _disposed) return;
    _isAutoFollowDefault =
        currentUserSettings!.autoFollowDefaultAudioDevice ?? true;
    _updateDeviceSelection();
    notifyListeners();
  }

  void setVolume(double vol) async {
    final next = vol.clamp(0.0, 1.0);
    if (!await saveSettings(
          SettingsModal(audioVolume: next, isMuted: next == 0),
        ) ||
        _disposed)
      return;
    _volume = next;
    _isMuted = next == 0;
    _applyAudioToPlayer();
    notifyListeners();
  }

  void toggleMute() async {
    final next = !_isMuted;
    if (!await saveSettings(SettingsModal(isMuted: next)) || _disposed) return;
    _isMuted = next;
    _applyAudioToPlayer();
    notifyListeners();
  }

  void setAudioSyncDelay(int delayMs) async {
    if (!await saveSettings(SettingsModal(audioSyncDelay: delayMs)) ||
        _disposed)
      return;
    _audioSyncDelayMs = delayMs;
    _applyAudioToPlayer();
    notifyListeners();
  }

  void resetToDefault() async {
    if (!await saveSettings(
          SettingsModal(
            audioOutputDevice: 'default',
            autoFollowDefaultAudioDevice: true,
            audioVolume: 1.0,
            isMuted: false,
            audioSyncDelay: 0,
          ),
        ) ||
        _disposed)
      return;
    _loadSettings();
    _updateDeviceSelection();
    _applyAudioToPlayer();
    notifyListeners();
  }

  void _applyAudioToPlayer() {
    final player = _activePlayer;
    if (player == null) return;
    player.setVolume(_volume);
    player.setMute(_isMuted);
    player.setAudioSyncDelay(_audioSyncDelayMs);
    player.setAudioDevice(_selectedDevice?.id ?? 'default');
  }

  @override
  void dispose() {
    _disposed = true;
    _activePlayer = null;
    _sub?.cancel();
    _repository.dispose();
    super.dispose();
  }
}
