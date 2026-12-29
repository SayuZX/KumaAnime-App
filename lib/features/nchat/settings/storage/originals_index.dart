import 'package:kumaanime/core/messages/messageModels.dart';

import '../../media/local_media.dart';
import 'media_policy.dart';

enum OriginalKind {
  images(CacheCategory.images),
  videos(CacheCategory.videos),
  audio(CacheCategory.audio),
  voice(CacheCategory.voice),
  documents(CacheCategory.documents),
  files(null),
  stickers(CacheCategory.stickers);

  const OriginalKind(this.category);
  final CacheCategory? category;

  static OriginalKind of(MediaEntry entry) {
    final message = ChatMessage.fromMap(entry.metadata, entry.messageId);
    return switch (mediaCategory(message)) {
      CacheCategory.images => images,
      CacheCategory.videos => videos,
      CacheCategory.audio => audio,
      CacheCategory.voice => voice,
      CacheCategory.stickers => stickers,
      _ => switch (mediaExtension(message)) {
        'pdf' || 'txt' || 'rtf' || 'md' || 'csv' || 'doc' || 'docx' ||
        'xls' || 'xlsx' || 'ppt' || 'pptx' || 'odt' || 'ods' || 'odp' ||
        'epub' => documents,
        _ => files,
      },
    };
  }
}

/// A checksum identifies repeated content; a path identifies actual disk use.
/// Two rooms can have separate physical copies with the same checksum.
class OriginalsIndex {
  OriginalsIndex._(this.vault, this.room, this.present, this.missing, this.stagingBytes) {
    for (final item in present) {
      final kind = OriginalKind.of(item);
      kinds[item.id] = kind;
      final path = item.file.path;
      final references = (_references[path] ?? 0) + 1;
      _references[path] = references;
      if (references == 1) {
        bytes[kind] = (bytes[kind] ?? 0) + item.size;
        rooms[item.room] = (rooms[item.room] ?? 0) + item.size;
        total += item.size;
      }
      if (item.messageId.isNotEmpty) {
        _copies[item.checksum] = (_copies[item.checksum] ?? 0) + 1;
      }
    }
    for (final item in missing) {
      kinds[item.id] = OriginalKind.of(item);
    }
  }

  static Future<OriginalsIndex> load(LocalMedia vault, {String? room}) async {
    final snapshot = await vault.inventory(room: room);
    snapshot.missing.removeWhere((item) => item.messageId.isEmpty);
    return OriginalsIndex._(
      vault,
      room,
      snapshot.present,
      snapshot.missing,
      room == null ? await vault.stagingBytes() : 0,
    );
  }

  final LocalMedia vault;
  final String? room;
  final List<MediaEntry> present, missing;
  final int stagingBytes;
  final kinds = <String, OriginalKind>{};
  final bytes = <OriginalKind, int>{};
  final rooms = <String, int>{};
  final _references = <String, int>{};
  final _copies = <String, int>{};
  int total = 0;

  bool shared(MediaEntry entry) => (_references[entry.file.path] ?? 0) > 1;
  bool repeated(MediaEntry entry) => (_copies[entry.checksum] ?? 0) > 1;
}
