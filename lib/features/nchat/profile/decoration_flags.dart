import 'package:flutter/foundation.dart';
import 'package:kumaanime/core/messages/nchatPrefsService.dart';
import 'package:kumaanime/features/nchat/settings/controllers/settings.dart';

abstract final class ProfileDecorationFlags {
  static final _settings = NChatSettings.instance;
  static final _base = Listenable.merge([
    _settings.changes('disableDecorations'),
    _settings.changes('dataSaver'),
    _settings.changes('simplifiedChat'),
    _settings.changes('disableAnimations'),
    _settings.changes('motionPercent'),
  ]);
  static final avatar = Listenable.merge([
    _base,
    _settings.changes('disableAvatarAnimation'),
  ]);
  static final effects = Listenable.merge([
    _base,
    NChatPrefsService.instance,
    _settings.changes('disableProfileEffects'),
  ]);
  static final nameplates = Listenable.merge([
    _base,
    _settings.changes('showNameplatesInChat'),
  ]);
}
