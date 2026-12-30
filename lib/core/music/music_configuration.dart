import 'package:flutter/foundation.dart';

enum MusicEnvironment { development, staging, production }

/// The build resolves exactly one restricted client key. No reads from Hive,
/// generated assets, Firebase application credentials or remote update data.
abstract final class MusicConfiguration {
  static const _environment = String.fromEnvironment('NOVA_MUSIC_ENV');
  static const _channel = String.fromEnvironment(
    'NOVA_RELEASE_CHANNEL',
    defaultValue: 'stable',
  );
  static const _compiled = String.fromEnvironment('YOUTUBE_API_KEY');
  static final _key = RegExp(r'^AIza[A-Za-z0-9_-]{35}$');

  static MusicEnvironment? environmentFor({
    required bool release,
    required String channel,
    String explicit = '',
  }) {
    final expected = !release
        ? MusicEnvironment.development
        : switch (channel) {
            'stable' => MusicEnvironment.production,
            'internal' || 'nightly' || 'beta' => MusicEnvironment.staging,
            _ => null,
          };
    if (explicit.isEmpty) return expected;
    final requested = MusicEnvironment.values
        .where((e) => e.name == explicit)
        .firstOrNull;
    if (release && requested != expected) return null;
    return requested;
  }

  static final environment = environmentFor(
    release: kReleaseMode,
    channel: _channel,
    explicit: _environment,
  );
  static bool validKey(String value) => _key.hasMatch(value);
  static final String currentKey =
      environment != null && validKey(_compiled.trim()) ? _compiled.trim() : '';
  static Future<String> resolveKey() => SynchronousFuture(currentKey);
}
