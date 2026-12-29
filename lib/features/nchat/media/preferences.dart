import '../settings/controllers/settings.dart';

abstract final class MediaPreferences {
  static int quality(String owner, String room, {required bool video}) {
    final settings = NChatSettings.instance;
    if (settings.owner != owner) return 0;
    return resolveQuality(settings, room, video: video);
  }

  static int resolveQuality(
    NChatSettings settings,
    String room, {
    required bool video,
  }) {
    final key = video ? 'videoTransferQuality' : 'photoTransferQuality';
    if (settings.overridden(key)) {
      return switch (settings.value(key)) {
        1 => 1,
        2 => 2,
        _ => 0,
      };
    }
    // Legacy video "High" was still compressed, unlike an original file.
    if (video) {
      return settings.number('videoUploadQuality', room: room) == 2 ? 1 : 0;
    }
    return settings.flag('compressImages', room: room) ? 0 : 2;
  }

  static Map<String, dynamic> qualityPatch(
    int quality, {
    required bool video,
  }) => video
      ? {
          'videoTransferQuality': quality,
          'videoUploadQuality': quality == 0 ? 0 : 2,
        }
      : {'photoTransferQuality': quality, 'compressImages': quality != 2};

  static bool stripMetadata(String owner) =>
      NChatSettings.instance.owner == owner &&
      NChatSettings.instance.flag('stripMetadata');

  static bool saveToGallery(String owner) =>
      NChatSettings.instance.owner == owner &&
      NChatSettings.instance.flag('saveToGallery');
}
