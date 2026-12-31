import 'package:media_kit/media_kit.dart' as kit;

/// One newly allocated player, one trusted local path or validated HTTPS URL.
/// media_kit.open constructs a temporary playlist. Use loadfile instead so
/// mpv can keep external references disabled for the entire attachment.
Future<void> openNChatVideo(kit.Player player, kit.Media media) async {
  final native = player.platform;
  if (native is! kit.NativePlayer) {
    await player.open(media, play: false);
    return;
  }
  await Future.wait([
    native.setProperty('sub-auto', 'no'),
    native.setProperty('audio-file-auto', 'no'),
    native.setProperty('autoload-files', 'no'),
    native.setProperty('ytdl', 'no'),
    native.setProperty('access-references', 'no'),
    native.setProperty('cache-on-disk', 'no'),
    native.setProperty('network-timeout', '12'),
    native.setProperty('vid', 'auto'),
    native.setProperty('aid', 'auto'),
  ]);
  await player.pause();
  await player.add(media);
  await native.setProperty('playlist-pos', '0');
}
