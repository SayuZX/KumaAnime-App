import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:kumaanime/core/messages/attachmentModels.dart';

String discussionId(NChatShareData title) {
  final source = title.source.trim().toLowerCase();
  final ref = title.refId.trim();
  if (title.isArticle ||
      title.title.trim().isEmpty ||
      ref.isEmpty ||
      (title.isAnime && title.animeId <= 0)) {
    throw ArgumentError('Invalid discussion title');
  }
  final identity = jsonEncode([title.kind.name, source, ref]);
  return 'discussion_${sha256.convert(utf8.encode(identity))}';
}
