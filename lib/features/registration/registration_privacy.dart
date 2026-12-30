import 'package:kumaanime/features/nchat/settings/controllers/settings.dart';
import 'package:kumaanime/features/nchat/settings/repositories/settings_repository.dart';

/// The onboarding profile choice groups the same audience fields exposed
/// individually under Settings > Privacy. A mixed audience stays mixed until
/// the member explicitly selects a replacement.
final class RegistrationPrivacy {
  RegistrationPrivacy._(this.uid, this._settings, this._original);

  static const profileKeys = [
    'avatarPrivacy',
    'bannerPrivacy',
    'bioPrivacy',
    'friendsPrivacy',
    'boardPrivacy',
    'wishlistPrivacy',
    'achievementPrivacy',
    'connectionsPrivacy',
    'activityPrivacy',
  ];
  static const _visibility = {
    'onlinePrivacy': 'showOnline',
    'lastSeenPrivacy': 'showLastSeen',
  };
  static const _audiences = {
    'everyone',
    'friends',
    'mutual',
    'selected',
    'nobody',
  };
  static const profile = 'profile';
  final String uid;
  final NChatSettings _settings;
  final SettingsMap _original;
  final _patch = <String, dynamic>{};
  late final _defaults = <String, dynamic>{
    'messagePrivacy': 'friends',
    'friendPrivacy': 'mutual',
    for (final key in profileKeys) key: 'friends',
    for (final entry in _visibility.entries) ...{
      entry.key: _original[entry.value] == true ? 'friends' : 'nobody',
      entry.value:
          _original.containsKey(entry.key) && _original[entry.key] != 'nobody',
    },
    'sendReadReceipts': false,
  };

  static Future<RegistrationPrivacy?> load(
    String uid,
    NChatSettings settings,
  ) async {
    final record = await settings.registrationPrivacy(uid, SettingsDelta({}));
    if (record == null) return null;
    return RegistrationPrivacy._(uid, settings, record.values);
  }

  dynamic _value(String key) => _patch[key] ?? _original[key] ?? _defaults[key];
  bool get receipts => _value('sendReadReceipts') == true;
  bool get hasSelected => (_original['selected'] as List?)?.isNotEmpty == true;
  set receipts(bool value) => _set('sendReadReceipts', value);

  String audience(String key) {
    if (key == profile) {
      final first = _value(profileKeys.first);
      if (profileKeys.any((field) => _value(field) != first)) return 'custom';
      return first as String;
    }
    final flag = _visibility[key];
    if (flag != null && _value(flag) != true) return 'nobody';
    return _value(key) as String;
  }

  void _set(String key, Object value) {
    if (value == (_original[key] ?? _defaults[key])) {
      _patch.remove(key);
    } else {
      _patch[key] = value;
    }
  }

  void choose(String key, String audience) {
    if (!_audiences.contains(audience) ||
        (audience == 'selected' && !hasSelected) ||
        audience == this.audience(key))
      return;
    if (key == profile) {
      for (final field in profileKeys) {
        _set(field, audience);
      }
      return;
    }
    _set(key, audience);
    final flag = _visibility[key];
    if (flag != null) _set(flag, audience != 'nobody');
  }

  Future<bool> save() async {
    // Seed, never patch, untouched defaults. A choice changed on another
    // device after this screen opened must win over an untouched control.
    final delta = SettingsDelta(Map.of(_patch), seed: _defaults);
    final saved = await _settings.registrationPrivacy(uid, delta);
    return saved != null &&
        _defaults.keys.every(saved.values.containsKey) &&
        delta.patch.entries.every((e) => saved.values[e.key] == e.value);
  }
}
