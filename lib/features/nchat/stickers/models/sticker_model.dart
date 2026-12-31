import 'package:kumaanime/core/monetization/novaFunctions.dart'
    show novaApiBaseUrl;
import 'package:kumaanime/l10n/generated/app_localizations.dart';

/// The versioned ID resolves to packaged artwork, never to a sender-supplied path.
final class StickerModel {
  StickerModel({
    required this.packId,
    required this.version,
    required String name,
    required this.fileName,
    required this.label,
  }) : stickerId = 'nchat.$packId.$name.v$version';

  final String stickerId;
  final String packId;
  final int version;
  final String fileName;
  final String Function(AppLocalizations) label;

  static final _origin = const String.fromEnvironment(
    'NOVA_CDN_BASE_URL',
    defaultValue: novaApiBaseUrl,
  ).replaceFirst(RegExp(r'/+$'), '');
  String get assetUrl => '$_origin/nchat/v2/stickers/art/$stickerId.webp';
  String get original => '$packId/v$version/$fileName.webp';
  String get animation =>
      'assets/stickers/$packId/compact/v$version/$fileName.webp';
  String get still => 'assets/stickers/$packId/v$version/$fileName.png';
}
