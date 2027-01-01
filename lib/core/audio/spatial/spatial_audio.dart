import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart'
    show LicenseEntryWithLineBreaks, LicenseRegistry;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:hive/hive.dart';
import 'package:path/path.dart' as path;

import 'engine.dart';
import 'preferences.dart';
import 'preset.dart';
import 'preview.dart';

export 'engine.dart';
export 'preset.dart';

/// The app-lifetime controller. Preset intent, native telemetry and the temporary
/// comparison switch have different lifetimes; only the first is persisted.
class SpatialAudioService extends ChangeNotifier {
  SpatialAudioService._(this._bridge) {
    _preview = AudioSessionCoordinator(_bridge, _previewChanged);
  }

  static final instance = _create();

  static SpatialAudioService _create() {
    LicenseRegistry.addLicense(() async* {
      yield const LicenseEntryWithLineBreaks(
        ['Spatial Audio Framework • saf_hrir'],
        '''
Genelec Aural ID of a KEMAR dummy head, supplied by Aki Mäkivirta and Jaan Johansson.
Adapted from Spatial_Audio_Framework, saf_hrir.c and saf_default_hrirs.c (ISC).
Copyright 2016-2018, 2020 Leo McCormack

Permission to use, copy, modify, and/or distribute this software for any
purpose with or without fee is hereby granted, provided that the above
copyright notice and this permission notice appear in all copies.

THE SOFTWARE IS PROVIDED "AS IS" AND THE AUTHOR DISCLAIMS ALL WARRANTIES WITH
REGARD TO THIS SOFTWARE INCLUDING ALL IMPLIED WARRANTIES OF MERCHANTABILITY
AND FITNESS. IN NO EVENT SHALL THE AUTHOR BE LIABLE FOR ANY SPECIAL, DIRECT,
INDIRECT, OR CONSEQUENTIAL DAMAGES OR ANY DAMAGES WHATSOEVER RESULTING FROM
LOSS OF USE, DATA OR PROFITS, WHETHER IN AN ACTION OF CONTRACT, NEGLIGENCE OR
OTHER TORTIOUS ACTION, ARISING OUT OF OR IN CONNECTION WITH THE USE OR
PERFORMANCE OF THIS SOFTWARE.''',
      );
    });
    return SpatialAudioService._(SpatialAudioNativeBridge());
  }

  @visibleForTesting
  factory SpatialAudioService.withBridge(SpatialAudioNativeBridge bridge) =>
      SpatialAudioService._(bridge);

  final SpatialAudioNativeBridge _bridge;
  final _engine = SpatialAudioEngine();
  late final AudioSessionCoordinator _preview;
  SpatialAudioPreferences _prefs = const SpatialAudioPreferences();
  Future<void>? _initializing;
  AppLifecycleListener? _lifecycle;
  Timer? _poll, _save;
  String? _error;
  bool _original = false, _foreground = true, _closed = false;
  bool _applying = false, _querying = false, _queryAgain = false;
  int _observers = 0, _revision = 0;
  int _acknowledged = -1, _configured = -1, _startToken = 0;
  bool _missing = false;
  SpatialSource _reportedSource = SpatialSource.none;

  SpatialAudioPreset get preset => _prefs.preset;
  SpatialSettings get settings => _prefs.settings;
  SpatialAudioCapabilities get capabilities => _engine.capabilities;
  SpatialSource get source => _engine.resolve(_preview.source);
  bool get busy => _preview.busy;
  bool get previewing => _preview.playing;
  bool get original => _original;
  String? get error => _error;
  int get videoSession => _engine.session;
  String get deviceKey => _engine.deviceKey;
  bool get spatialPlayback =>
      (source == SpatialSource.localVideo || source == SpatialSource.localAudio) &&
      settings.enabled &&
      capabilities.available &&
      !_engine.failed &&
      !_engine.unsupported;
  SpatialAudioStatus get status => !_foreground
      ? SpatialAudioStatus.inactive
      : _engine.evaluate(
          source,
          enabled: !_original && settings.enabled,
          pending: busy || _acknowledged != _revision,
        );

  Future<void> init() => _initializing ??= _initialize();

  Future<void> _initialize() async {
    _lifecycle = AppLifecycleListener(onStateChange: _visibility);
    _bridge.listen(_event);
    try {
      final stored = await SpatialAudioPreferences.load();
      if (_revision == 0) _prefs = stored;
    } on HiveError {
      _error = 'save';
    } on IOException {
      _error = 'save';
    }
    if (_closed) return;
    await _apply();
    if (!_closed) notifyListeners();
  }

  void _visibility(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    if (!_foreground) {
      _startToken++;
      unawaited(_preview.stop(resume: false));
      if (_save != null) unawaited(_persist());
    }
    _pollWhileVisible();
    if (_foreground) unawaited(refresh());
  }

  Future<void> _event(MethodCall event) async {
    if (_closed) return;
    if (event.method == 'ended') {
      final args = event.arguments as Map;
      await _preview.ended(args['id'] as int, args['error'] == true);
    } else if (event.method == 'changed') {
      await refresh();
    }
  }

  void watch() {
    if (++_observers != 1) return;
    unawaited(
      init().then((_) {
        if (_closed || _observers == 0) return;
        _pollWhileVisible();
        unawaited(refresh());
      }),
    );
  }

  void unwatch() {
    if (_observers > 0 && --_observers == 0) {
      _pollWhileVisible();
      if (_save != null) unawaited(_persist());
    }
  }

  void _pollWhileVisible() {
    final needed =
        !_closed && !_missing && _foreground && (_observers > 0 || previewing);
    if (!needed) {
      _poll?.cancel();
      _poll = null;
    } else {
      _poll ??= Timer.periodic(
        const Duration(milliseconds: 400),
        (_) => unawaited(refresh()),
      );
    }
  }

  Future<void> refresh() async {
    if (_closed || _missing) return;
    if (_querying) {
      _queryAgain = true;
      return;
    }
    _querying = true;
    try {
      do {
        _queryAgain = false;
        final requested = _configured;
        final report = await _bridge.status();
        if (_closed || requested != _revision || _applying) continue;
        final changed = _engine.accept(report);
        final next = source;
        if (changed || _reportedSource != next || _acknowledged != requested) {
          _reportedSource = next;
          _acknowledged = requested;
          notifyListeners();
        }
      } while (_queryAgain && !_closed);
    } on MissingPluginException {
      _unsupported();
    } on PlatformException {
      _failure();
    } on TimeoutException {
      _failure();
    } finally {
      _querying = false;
    }
  }

  void _unsupported() {
    _missing = true;
    _engine.accept(const {});
    _pollWhileVisible();
    if (!_closed) notifyListeners();
  }

  void _failure() {
    if (_closed || _engine.unavailable) return;
    _engine.ready = true;
    _engine.unavailable = true;
    notifyListeners();
  }

  Future<void> _apply() async {
    if (_closed || _missing || _applying) return;
    _applying = true;
    try {
      int revision;
      do {
        revision = _revision;
        await _bridge.configure(
          _original ? SpatialAudioPreset.off.settings : settings,
        );
        _configured = revision;
      } while (revision != _revision && !_closed);
    } on MissingPluginException {
      _unsupported();
      return;
    } on PlatformException {
      _failure();
      return;
    } on TimeoutException {
      _failure();
      return;
    } finally {
      _applying = false;
    }
    await refresh();
  }

  void select(SpatialAudioPreset preset) {
    if (preset == this.preset && !_original) return;
    _change(SpatialAudioPreferences(preset: preset, custom: _prefs.custom));
  }

  void change(SpatialParameter parameter, double value) {
    if (!value.isFinite) return;
    final base = preset == SpatialAudioPreset.off
        ? SpatialAudioPreset.custom.settings
        : settings;
    final custom = base.change(parameter, value);
    if (identical(custom, settings)) return;
    _change(
      SpatialAudioPreferences(
        preset: SpatialAudioPreset.custom,
        custom: custom,
      ),
    );
  }

  void reset() => _change(const SpatialAudioPreferences());

  void _change(SpatialAudioPreferences next) {
    _prefs = next;
    _original = false;
    _revision++;
    _error = null;
    _save?.cancel();
    _save = Timer(const Duration(milliseconds: 250), _persist);
    notifyListeners();
    unawaited(_apply());
  }

  Future<void> _persist() async {
    _save?.cancel();
    _save = null;
    final saved = _prefs;
    try {
      await saved.save();
      return;
    } on HiveError {
      _error = 'save';
    } on IOException {
      _error = 'save';
    }
    if (!_closed && identical(saved, _prefs)) notifyListeners();
  }

  void compareOriginal(bool original) {
    if (!previewing || _original == original) return;
    _original = original;
    _revision++;
    notifyListeners();
    unawaited(_apply());
  }

  void _previewChanged(String? failure) {
    if (_closed) return;
    if (failure != null) _error = failure;
    if (_original && !previewing) {
      _original = false;
      _revision++;
      unawaited(_apply());
    } else {
      unawaited(refresh());
    }
    _pollWhileVisible();
    notifyListeners();
  }

  Future<void> startDemo() => _start(null);
  Future<void> playLocal(String file) => _start(file);

  Future<void> _start(String? file) async {
    if (busy || previewing || _closed) return;
    final token = ++_startToken;
    await init();
    if (_closed || token != _startToken || !_foreground || busy || previewing)
      return;
    _error = null;
    if (!capabilities.available || _engine.unavailable) {
      _error = 'unavailable';
    } else if (file != null &&
        (!path.isAbsolute(file) ||
            file.startsWith('//') ||
            file.startsWith(r'\\') ||
            file.contains('\x00') ||
            !const {
              '.wav',
              '.mp3',
              '.aac',
              '.m4a',
              '.flac',
              '.ogg',
              '.opus',
            }.contains(path.extension(file).toLowerCase()))) {
      _error = 'playback';
    } else {
      return _preview.start(file);
    }
    notifyListeners();
  }

  Future<void> stopPreview() {
    _startToken++;
    return _preview.stop();
  }

  @override
  void dispose() {
    _closed = true;
    _lifecycle?.dispose();
    _bridge.listen(null);
    _poll?.cancel();
    if (_save != null) unawaited(_persist());
    unawaited(_preview.stop(resume: false));
    super.dispose();
  }
}
