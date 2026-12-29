import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:hive/hive.dart';

/// Small, device-local playback preferences, separate from the queue and library.
class MusicPreferences extends ChangeNotifier {
  MusicPreferences(Box box, this._save) {
    final saved = box.get('music.preferences');
    if (saved is Map) {
      for (final entry in saved.entries) {
        if (entry.key is String &&
            (entry.value is bool || entry.value is num)) {
          _values[entry.key as String] = entry.value as Object;
        }
      }
    }
    if (box.get('music.playerStyle') == 'edgeToEdge') {
      fullBleed = true;
      _save('playerStyle', 'classic');
    }
  }

  final void Function(String key, Object value) _save;
  final _values = <String, Object>{};

  bool _flag(String key, [bool fallback = true]) =>
      _values[key] is bool ? _values[key] as bool : fallback;

  double _number(String key, double min, double max, [double fallback = 1]) {
    final value = _values[key];
    return value is num && value.isFinite
        ? value.toDouble().clamp(min, max)
        : fallback;
  }

  void _set(String key, Object value) {
    if (_values[key] == value) return;
    _values[key] = value;
    _save('preferences', Map<String, Object>.of(_values));
    notifyListeners();
  }

  bool get dynamicColors => _flag('dynamicColors');
  set dynamicColors(bool v) => _set('dynamicColors', v);
  bool get animatedBackground => _flag('animatedBackground');
  set animatedBackground(bool v) => _set('animatedBackground', v);
  bool get syncTheme => _flag('syncTheme');
  set syncTheme(bool v) => _set('syncTheme', v);
  bool get compactMini => _flag('compactMini', false);
  set compactMini(bool v) => _set('compactMini', v);
  bool get fullBleed => _flag('fullBleed', false);
  set fullBleed(bool v) => _set('fullBleed', v);
  double get artworkScale => _number('artworkScale', .6, 1);
  set artworkScale(double v) => _set('artworkScale', v.clamp(.6, 1.0));
  int get artworkMotion => switch (_values['artworkMotion']) {
    0 => 0,
    2 => 2,
    _ => 1,
  };
  set artworkMotion(int v) => _set('artworkMotion', v);
  double get blur => _number('blur', 0, 40, 20);
  set blur(double v) => _set('blur', v.clamp(0.0, 40.0));
  double get lyricsScale => _number('lyricsScale', .8, 1.6);
  set lyricsScale(double v) => _set('lyricsScale', v.clamp(.8, 1.6));
  bool get centeredLyrics => _flag('centeredLyrics', false);
  set centeredLyrics(bool v) => _set('centeredLyrics', v);
  bool get boldLyrics => _flag('boldLyrics', false);
  set boldLyrics(bool v) => _set('boldLyrics', v);
  bool get wavySeek => _flag('wavySeek', false);
  set wavySeek(bool v) => _set('wavySeek', v);
  bool get scrubLyrics => _flag('scrubLyrics');
  set scrubLyrics(bool v) => _set('scrubLyrics', v);
  bool get remainingTime => _flag('remainingTime');
  set remainingTime(bool v) => _set('remainingTime', v);

  bool get swipeTracks => _flag('swipeTracks');
  set swipeTracks(bool v) => _set('swipeTracks', v);
  bool get swipeMinimize => _flag('swipeMinimize');
  set swipeMinimize(bool v) => _set('swipeMinimize', v);
  bool get swipeQueue => _flag('swipeQueue');
  set swipeQueue(bool v) => _set('swipeQueue', v);
  bool get doubleTapFavorite => _flag('doubleTapFavorite');
  set doubleTapFavorite(bool v) => _set('doubleTapFavorite', v);
  bool get haptics => _flag('haptics');
  set haptics(bool v) => _set('haptics', v);
  double get sensitivity => _number('sensitivity', .5, 2);
  set sensitivity(double v) => _set('sensitivity', v.clamp(.5, 2.0));

  void feedback() {
    if (haptics) HapticFeedback.selectionClick();
  }

  static const crossfadeOptions = [0, 2, 4, 6, 8];
  int get crossfadeSeconds {
    final value = _values['crossfadeSeconds'];
    return value is int && crossfadeOptions.contains(value) ? value : 0;
  }

  set crossfadeSeconds(int v) => _set('crossfadeSeconds', v);
  bool get backgroundAudio => _flag('backgroundAudio');
  set backgroundAudio(bool v) => _set('backgroundAudio', v);
  bool get resumeSession => _flag('resumeSession');
  set resumeSession(bool v) => _set('resumeSession', v);
  bool get windDown => _flag('windDown');
  set windDown(bool v) => _set('windDown', v);
  bool get normalize => _flag('normalize', false);
  set normalize(bool v) => _set('normalize', v);
  bool get preloadNext => _flag('preloadNext');
  set preloadNext(bool v) => _set('preloadNext', v);
  bool get resumeOnFocus => _flag('resumeOnFocus');
  set resumeOnFocus(bool v) => _set('resumeOnFocus', v);
  bool get skipSilence => _flag('skipSilence', false);
  set skipSilence(bool v) => _set('skipSilence', v);
  bool get pauseOnDisconnect => _flag('pauseOnDisconnect');
  set pauseOnDisconnect(bool v) => _set('pauseOnDisconnect', v);
  double get speed => _number('speed', .25, 2);
  set speed(double v) => _set('speed', v.clamp(.25, 2.0));

  bool get dataSaver => _flag('dataSaver', false);
  set dataSaver(bool v) => _set('dataSaver', v);
  bool get wifiSaver => _flag('wifiSaver', false);
  set wifiSaver(bool v) => _set('wifiSaver', v);
  bool get meteredSaver => _flag('meteredSaver', false);
  set meteredSaver(bool v) => _set('meteredSaver', v);
  bool get listenHistory => _flag('listenHistory');
  set listenHistory(bool v) => _set('listenHistory', v);
  int get cacheLimit => switch (_values['cacheLimit']) {
    32 => 32,
    192 => 192,
    _ => 96,
  };
  set cacheLimit(int v) => _set('cacheLimit', v);
}
