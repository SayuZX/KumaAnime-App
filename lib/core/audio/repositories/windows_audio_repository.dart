import 'dart:async';
import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';

import 'package:ffi/ffi.dart' show using;
import 'package:kumaanime/core/app/logging.dart';
import 'package:kumaanime/core/audio/models/audio_device.dart';
import 'package:kumaanime/core/audio/repositories/audio_repository.dart';
import 'package:win32/win32.dart';

class WindowsAudioRepository implements AudioRepository {
  Timer? _poller;
  late final _controller = StreamController<List<AudioDevice>>.broadcast(
    onListen: _start,
    onCancel: () => _poller?.cancel(),
  );
  Future<List<AudioDevice>>? _request;
  List<AudioDevice> _cached = const [];

  void _start() {
    if (!Platform.isWindows) return;
    _poller = Timer.periodic(const Duration(seconds: 3), (_) async {
      if (_request != null) return;
      final devices = await getAudioDevices();
      if (!_controller.isClosed && _controller.hasListener)
        _controller.add(devices);
    });
  }

  @override
  Future<List<AudioDevice>> getAudioDevices() =>
      _request ??= _enumerate().whenComplete(() {
        _request = null;
      });

  Future<List<AudioDevice>> _enumerate() async {
    if (!Platform.isWindows) {
      return const [
        AudioDevice(
          id: 'default',
          name: 'System Default Audio',
          type: AudioDeviceType.defaultDevice,
          status: AudioDeviceStatus.defaultDevice,
          isDefault: true,
        ),
      ];
    }
    try {
      _cached = await Isolate.run(_endpoints);
    } on WindowsException catch (error) {
      Logs.app.log(
        '[AUDIO_REPO] Cannot enumerate outputs: ${error.hr.toHexString()}',
      );
    }
    return _cached;
  }

  // XAudio2 accepts IMMDevice IDs, not display names or PnP instance paths.
  // Keep COM initialization, native calls and cleanup on the same worker thread.
  static List<AudioDevice> _endpoints() {
    final initialized = CoInitializeEx(COINIT_MULTITHREADED);
    if (initialized.isError && initialized != RPC_E_CHANGED_MODE)
      throw WindowsException(initialized);
    try {
      return using((arena) {
        final audio = arena.com<IMMDeviceEnumerator>(MMDeviceEnumerator);
        final items = audio.enumAudioEndpoints(
          eRender,
          DEVICE_STATE(DEVICE_STATE_ACTIVE | DEVICE_STATE_UNPLUGGED),
        );
        if (items == null) return <AudioDevice>[];
        arena.adopt(items);
        String? defaultId;
        try {
          final output = audio.getDefaultAudioEndpoint(eRender, eMultimedia);
          if (output != null)
            defaultId = arena
                .using(arena.adopt(output).getId(), CoTaskMemFree)
                .toDartString();
        } on WindowsException catch (error) {
          // ERROR_NOT_FOUND: a machine with no active render endpoint.
          if (error.hr != HRESULT(0x80070490 - 0x100000000)) rethrow;
        }
        final key = arena<PROPERTYKEY>()..ref = PKEY_Device_FriendlyName;
        final devices = <AudioDevice>[];
        final count = items.getCount();
        for (var i = 0; i < count; i++) {
          final item = items.item(i);
          if (item == null) continue;
          arena.adopt(item);
          final properties = item.openPropertyStore(STGM_READ);
          if (properties == null) continue;
          final value = PropVariant.fromPointer(
            arena.adopt(properties).getValue(key),
          );
          arena.onReleaseAll(value.free);
          if (value.vt != VT_LPWSTR || value.pwszVal.isNull) continue;
          final name = value.pwszVal.toDartString();
          final id = arena.using(item.getId(), CoTaskMemFree).toDartString();
          final connected = item.getState() == DEVICE_STATE_ACTIVE;
          final primary = connected && id == defaultId;
          devices.add(
            AudioDevice(
              id: id,
              name: name,
              type: AudioDevice.parseType(name, id),
              status: primary
                  ? AudioDeviceStatus.defaultDevice
                  : connected
                  ? AudioDeviceStatus.connected
                  : AudioDeviceStatus.disconnected,
              isDefault: primary,
            ),
          );
        }
        return devices;
      });
    } finally {
      if (!initialized.isError) CoUninitialize();
    }
  }

  @override
  Stream<List<AudioDevice>> watchAudioDevices() => _controller.stream;

  @override
  Future<AudioDevice?> getDefaultAudioDevice() async =>
      (await getAudioDevices()).where((device) => device.isDefault).firstOrNull;

  @override
  void dispose() {
    _poller?.cancel();
    _controller.close();
  }
}
