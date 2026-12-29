import 'dart:convert';

import 'package:kumaanime/ui/models/widgets/subtitles/subtitle.dart';
import 'package:collection/collection.dart';

class VttRipper {
  List<Subtitle> parseVtt(String rawSource) {
    final lines = const LineSplitter().convert(rawSource);
    final subtitles = <Subtitle>[];

    String? currentDialogue;
    Duration? start;
    Duration? end;

    SubtitleAlignment alignment = SubtitleAlignment.bottomCenter;

    for (final line in lines) {
      if (line.startsWith('WEBVTT') || line.trim().isEmpty) {
        if (currentDialogue != null && start != null && end != null) {
          subtitles.add(
            Subtitle(
              start: start,
              end: end,
              dialogue: _removeHtml(currentDialogue),
              alignment: alignment,
            ),
          );
          currentDialogue = null;
          start = null;
          end = null;
          alignment = SubtitleAlignment.bottomCenter;
        }
        continue;
      }

      if (line.contains('-->')) {
        final times = line.split('-->');
        if (times.length != 2) {
          throw FormatException('Invalid timestamp line: $line');
        }
        final formatting = times[1].trim().split(' ');

        if (formatting.isNotEmpty) {
          final position = formatting
              .firstWhereOrNull((e) => e.startsWith('line:'))
              ?.replaceAll(RegExp(r"line:|%"), "");
          alignment = position != null
              ? (int.tryParse(position) ?? 100) > 50
                    ? SubtitleAlignment.bottomCenter
                    : SubtitleAlignment.topCenter
              : SubtitleAlignment.bottomCenter;
        }

        start = _parseTime(times[0].trim());
        end = _parseTime(formatting[0].trim());
      } else if (start != null && end != null) {
        currentDialogue = (currentDialogue == null)
            ? line
            : '$currentDialogue\n$line';
      }
    }

    if (start != null && end != null && currentDialogue != null) {
      subtitles.add(
        Subtitle(
          start: start,
          end: end,
          dialogue: _removeHtml(currentDialogue),
          alignment: alignment,
        ),
      );
    }

    return subtitles;
  }

  static final _markup = RegExp(r'<[^>]*>');
  static final _escapes = RegExp(r'&(amp|lt|gt|nbsp|lrm|rlm);');
  static const _entities = {
    'amp': '&',
    'lt': '<',
    'gt': '>',
    'nbsp': '\u00A0',
    'lrm': '\u200E',
    'rlm': '\u200F',
  };

  String _removeHtml(String dialogue) => dialogue
      .replaceAll(_markup, '')
      .replaceAllMapped(_escapes, (m) => _entities[m[1]]!);

  Duration _parseTime(String time) {
    final parts = time.split(':');
    if (parts.length == 3) {
      return Duration(
        hours: int.parse(parts[0]),
        minutes: int.parse(parts[1]),
        milliseconds: (double.parse(parts[2]) * 1000).round(),
      );
    } else if (parts.length == 2) {
      return Duration(
        minutes: int.parse(parts[0]),
        milliseconds: (double.parse(parts[1]) * 1000).round(),
      );
    }
    throw FormatException('Invalid time format: $time');
  }
}
