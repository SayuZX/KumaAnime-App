import 'package:flutter/widgets.dart';

enum EmojiTextPresentation {
  normal,
  single,
  shortRun,
}

EmojiTextPresentation emojiTextPresentation(String value) {
  final text = value.trim();
  if (text.isEmpty) return EmojiTextPresentation.normal;

  var emojiCount = 0;
  for (final grapheme in text.characters) {
    if (grapheme.trim().isEmpty) continue;
    if (!_isEmojiGrapheme(grapheme)) return EmojiTextPresentation.normal;

    emojiCount += 1;
    if (emojiCount > 3) return EmojiTextPresentation.normal;
  }

  if (emojiCount == 1) return EmojiTextPresentation.single;
  if (emojiCount == 2 || emojiCount == 3) {
    return EmojiTextPresentation.shortRun;
  }
  return EmojiTextPresentation.normal;
}

bool _isEmojiGrapheme(String grapheme) {
  final points = grapheme.runes.toList(growable: false);
  if (points.isEmpty) return false;

  if (_isKeycapSequence(points)) return true;

  if (points.every(_isRegionalIndicator)) return points.length == 2;

  var index = 0;
  while (index < points.length) {
    final base = points[index];
    if (!_isEmojiBase(base)) return false;
    index += 1;

    if (index < points.length && points[index] == 0xFE0F) {
      index += 1;
    }
    if (index < points.length && _isSkinTone(points[index])) {
      index += 1;
    }

    if (base == 0x1F3F4 &&
        index < points.length &&
        _isTagCharacter(points[index])) {
      var hasTag = false;
      while (index < points.length && _isTagCharacter(points[index])) {
        hasTag = true;
        index += 1;
      }
      if (!hasTag || index >= points.length || points[index] != 0xE007F) {
        return false;
      }
      index += 1;
    }

    if (index == points.length) return true;
    if (points[index] != 0x200D) return false;

    index += 1;
    if (index == points.length) return false;
  }

  return false;
}

bool _isKeycapSequence(List<int> points) {
  if (points.length < 2 || points.length > 3) return false;
  final base = points.first;
  final isKey = base == 0x23 || base == 0x2A || (base >= 0x30 && base <= 0x39);
  if (!isKey || points.last != 0x20E3) return false;
  return points.length == 2 || points[1] == 0xFE0F;
}

bool _isEmojiBase(int point) {
  if (_isRegionalIndicator(point) || _isSkinTone(point)) return false;

  if (point >= 0x1F000 && point <= 0x1FAFF) return true;
  if (point >= 0x2600 && point <= 0x27BF) return true;

  return point == 0x231A ||
      point == 0x231B ||
      point == 0x2328 ||
      point == 0x23CF ||
      (point >= 0x23E9 && point <= 0x23F3) ||
      (point >= 0x23F8 && point <= 0x23FA) ||
      point == 0x24C2 ||
      point == 0x2B50 ||
      point == 0x2B55 ||
      point == 0x3030 ||
      point == 0x303D ||
      point == 0x3297 ||
      point == 0x3299;
}

bool _isRegionalIndicator(int point) => point >= 0x1F1E6 && point <= 0x1F1FF;

bool _isSkinTone(int point) => point >= 0x1F3FB && point <= 0x1F3FF;

bool _isTagCharacter(int point) => point >= 0xE0020 && point <= 0xE007E;
