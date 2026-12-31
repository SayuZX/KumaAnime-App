part of 'local_media.dart';

typedef _Data = Map<String, dynamic>;
typedef _Stamp = ({int size, DateTime modified, DateTime changed});

final _checksumPattern = RegExp(r'^[a-f0-9]{64}$');
final _transferPattern = RegExp(r'^[a-f0-9]{32}$');
String _hash(String value) => sha256.convert(utf8.encode(value)).toString();

// Keep document and player associations, but never install an executable or
// derive directories from a sender-controlled name, path or MIME string.
const _extensions = {
  'jpg',
  'jpeg',
  'png',
  'webp',
  'avif',
  'heic',
  'heif',
  'gif',
  'bmp',
  'tiff',
  'mp4',
  'mov',
  'mkv',
  'webm',
  'avi',
  '3gp',
  'm4v',
  'mp3',
  'm4a',
  'aac',
  'opus',
  'ogg',
  'wav',
  'flac',
  'pdf',
  'txt',
  'csv',
  'doc',
  'docx',
  'xls',
  'xlsx',
  'ppt',
  'pptx',
  'rtf',
  'odt',
  'ods',
  'odp',
  'epub',
  'zip',
  'rar',
  '7z',
  'tar',
  'gz',
  'bz2',
  'xz',
  'md',
  'json',
  'srt',
  'vtt',
  'bin',
};

String _extension(_Data metadata) {
  final name = metadata['fileName'];
  if (name is String && name.contains('.')) {
    final ext = name.substring(name.lastIndexOf('.') + 1).toLowerCase();
    if (_extensions.contains(ext)) return ext;
  }
  final mime = metadata['mime'];
  if (mime is String) {
    final ext = extensionFromMime(mime);
    if (ext != null && _extensions.contains(ext)) return ext;
  }
  return 'bin';
}

// An allowlist, not a blacklist: never persist a grant, box, key, bearer URL,
// local source path or an arbitrary nested object supplied with an attachment.
_Data _message(String id, _Data input, int size) {
  if (input['viewOnce'] == true) throw const FormatException('view_once');
  const fields = {
    'senderId',
    'type',
    'text',
    'replyToId',
    'replyPreview',
    'createdAt',
    'expiresAt',
    'albumId',
    'forwardCaption',
    'subtype',
    'fileName',
    'forwardedFrom',
    'forwardedFromName',
    'forwardedMessageType',
    'clientMessageId',
    'replySenderId',
    'replySenderName',
    'senderName',
    'senderRole',
    'mediaQuality',
    'mime',
  };
  final message = <String, dynamic>{
    for (final key in fields)
      if (input[key] is String) key: input[key],
    for (final key in ['width', 'height', 'duration'])
      if (input[key] is int) key: input[key],
    for (final key in [
      'edited',
      'deleted',
      'hideSender',
      'suppressNotification',
      'noForward',
      'canReshare',
    ])
      if (input[key] is bool) key: input[key],
    if (input['waveform'] case List values)
      'waveform': values.whereType<num>().where((v) => v.isFinite).toList(),
    if (input['hiddenFor'] case List hidden)
      'hiddenFor': hidden.whereType<String>().toList(),
    if (input['reactions'] case Map reactions)
      'reactions': {
        for (final item in reactions.entries)
          if (item.key is String && item.value is List)
            item.key as String: (item.value as List)
                .whereType<String>()
                .toList(),
      },
    'mediaUrl': mediaReference(id),
    'fileSize': size,
  };
  final name = message['fileName'];
  if (name is String) {
    message['fileName'] = name.split(RegExp(r'[/\\]')).last;
  }
  message['mime'] ??=
      lookupMimeType(message['fileName'] ?? '') ?? 'application/octet-stream';
  return message;
}

/// A snapshot, not a delete capability for a path. Several messages in one
/// room can share one file. Removed references remain available for recovery.
final class MediaEntry {
  MediaEntry._({
    required this.id,
    required this.owner,
    required this.room,
    required this.messageId,
    required this.checksum,
    required this.size,
    required this.file,
    required this.sent,
    required this.backedUp,
    required this.metadata,
    required this.created,
    required this.lastAccessed,
    required int revision,
    required bool removed,
  }) : _revision = revision,
       _removed = removed;

  final String id, owner, room, messageId, checksum;
  final int size;
  final File file;
  final bool sent, backedUp;
  final _Data metadata;
  final DateTime created, lastAccessed;
  final int _revision;
  final bool _removed;
  _Stamp? _stamp;

  String get status => sent
      ? (messageId.isEmpty ? 'outbox' : 'sent')
      : (messageId.isEmpty ? 'received' : 'delivered');

  String get _extension => file.path.substring(file.path.lastIndexOf('.') + 1);

  String _encode({
    String? publishedId,
    _Data? updated,
    bool? backup,
    DateTime? accessed,
    bool? removed,
    int? revision,
  }) => jsonEncode({
    'owner': owner,
    'room': room,
    'id': id,
    'messageId': publishedId ?? messageId,
    'checksum': checksum,
    'extension': _extension,
    'size': size,
    'sent': sent,
    'backedUp': backup ?? backedUp,
    'metadata': updated ?? metadata,
    'created': created.microsecondsSinceEpoch,
    'lastAccessed': (accessed ?? lastAccessed).microsecondsSinceEpoch,
    'revision': revision ?? _revision,
    'removed': removed ?? _removed,
  });
}

extension _Index on LocalMedia {
  File _blob(String room, String checksum, String extension) =>
      File('${_root.path}/${_hash(room)}/$checksum.$extension');

  MediaEntry? _read(String id, {String? intent}) {
    final raw = intent ?? _box.get(id);
    if (raw == null) return null;
    final Object? decoded;
    try {
      decoded = jsonDecode(raw);
    } on FormatException {
      return null;
    }
    if (decoded case {
      'owner': String account,
      'room': String room,
      'id': String key,
      'messageId': String messageId,
      'checksum': String checksum,
      'extension': String extension,
      'size': int size,
      'sent': bool sent,
      'backedUp': bool backedUp,
      'metadata': _Data metadata,
      'created': int created,
      'lastAccessed': int accessed,
      'revision': int revision,
      'removed': bool removed,
    }) {
      if (account != owner ||
          key != id ||
          !_transferPattern.hasMatch(id) ||
          room.isEmpty ||
          !_checksumPattern.hasMatch(checksum) ||
          !_extensions.contains(extension) ||
          size <= 0 ||
          revision <= 0 ||
          created <= 0 ||
          created > 8640000000000000000 ||
          accessed <= 0 ||
          accessed > 8640000000000000000 ||
          metadata['viewOnce'] == true ||
          metadata['fileSize'] != size ||
          metadata['mediaUrl'] != mediaReference(id)) {
        return null;
      }
      return MediaEntry._(
        id: id,
        owner: owner,
        room: room,
        messageId: messageId,
        checksum: checksum,
        size: size,
        file: _blob(room, checksum, extension),
        sent: sent,
        backedUp: backedUp,
        metadata: metadata,
        created: DateTime.fromMicrosecondsSinceEpoch(created),
        lastAccessed: DateTime.fromMicrosecondsSinceEpoch(accessed),
        revision: revision,
        removed: removed,
      );
    }
    return null;
  }

  Iterable<MediaEntry> get _rows sync* {
    for (final id in _box.keys.whereType<String>()) {
      if (_transferPattern.hasMatch(id)) {
        final row = _read(id);
        if (row != null) yield row;
      }
    }
  }

  void _index(MediaEntry entry) {
    final key = (entry.room, entry.checksum);
    if (entry._removed) {
      final aliases = _references[key];
      aliases?.remove(entry.id);
      if (aliases != null && aliases.isEmpty) _references.remove(key);
    } else {
      (_references[key] ??= <String>{}).add(entry.id);
    }
  }

  Future<void> _store(MediaEntry entry) async {
    await _box.put(entry.id, entry._encode());
    _index(entry);
    await _box.flush();
  }
}
