import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:kumaanime/core/app/runtimeDatas.dart';
import 'package:kumaanime/core/commons/enums.dart';
import 'package:kumaanime/core/commons/subtitleParsers/subtitleParsers.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/content/playback/captions.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/models/playerControllers/videoController.dart';
import 'package:kumaanime/ui/models/widgets/subtitles/subViewer.dart';
import 'package:kumaanime/ui/models/widgets/subtitles/subtitle.dart';
import 'package:kumaanime/ui/models/widgets/subtitles/subtitleSettings.dart';
import 'package:kumaanime/ui/models/widgets/subtitles/subtitleText.dart';
import 'package:material_ui/material_ui.dart';

class _Video extends Fake with ChangeNotifier implements VideoController {
  @override
  int position = 1200;
  bool get listening => hasListeners;
  void seek(int ms) {
    position = ms;
    notifyListeners();
  }
}

void main() {
  const dialogue = 'Malam & pagi <senja> — 日本';
  const encoded = 'Malam &amp; pagi &lt;senja&gt; — 日本';
  for (final (format, raw) in [
    (
      SubtitleFormat.SRT,
      '1\r\n00:00:01,200 --> 00:00:02,500\r\n<i>$encoded</i>\r\n',
    ),
    (
      SubtitleFormat.VTT,
      'WEBVTT\r\n\r\n00:01.200 --> 00:02.500\r\n<i>$encoded</i>\r\n',
    ),
    (
      SubtitleFormat.ASS,
      '[Events]\nFormat: Layer, Start, End, Style, Name, MarginL, MarginR, MarginV, Effect, Text\nDialogue: 0,0:00:01.20,0:00:02.50,Default,,0,0,0,,$dialogue',
    ),
    (
      SubtitleFormat.SSA,
      '[Events]\nFormat: Marked, Start, End, Style, Name, MarginL, MarginR, MarginV, Effect, Text\nDialogue: Marked=0,0:00:01.20,0:00:02.50,Default,,0,0,0,,$dialogue',
    ),
  ]) {
    test(
      '${format.name} preserves Unicode and cue boundaries after reverse seek',
      () async {
        final cues = CaptionIndex(
          await Subtitleparsers().parseSubs(raw, format),
        );
        expect(cues.at(const Duration(milliseconds: 1199)), isEmpty);
        expect(
          cues.at(const Duration(milliseconds: 1200)).single.dialogue,
          dialogue,
        );
        expect(cues.at(const Duration(milliseconds: 2500)), isEmpty);
        expect(
          cues.at(const Duration(milliseconds: 2499)).single.dialogue,
          dialogue,
        );
      },
    );
  }

  testWidgets(
    'a late subtitle download cannot overwrite a new track or controller',
    (tester) async {
      appTheme = AppColors.dark;
      final first = _Video();
      final next = _Video();
      final old = Completer<http.Response>();
      final selected = [
        Subtitle(
          start: const Duration(seconds: 1),
          end: const Duration(seconds: 2),
          dialogue: 'Terpilih',
        ),
      ];
      Widget app(_Video video, {List<Subtitle>? cues, double offset = 0}) =>
          MaterialApp(
            localizationsDelegates: const [
              AppLocalizations.delegate,
              ...GlobalMaterialLocalizations.delegates,
            ],
            home: Scaffold(
              body: SubViewer(
                controller: video,
                subtitleSource: cues == null
                    ? 'https://example.test/first.vtt'
                    : null,
                subs: cues,
                settings: SubtitleSettings(offset: offset),
              ),
            ),
          );
      await http.runWithClient(
        () => tester.pumpWidget(app(first)),
        () => MockClient((_) => old.future),
      );
      await tester.pumpWidget(app(next, cues: selected));
      old.complete(
        http.Response.bytes(
          utf8.encode('WEBVTT\n\n00:01.000 --> 00:04.000\nLama'),
          200,
        ),
      );
      await tester.pump();
      String text() =>
          tester.widget<SubtitleText>(find.byType(SubtitleText)).text;
      expect(text(), 'Terpilih');
      next.seek(2000);
      await tester.pump();
      expect(find.byType(SubtitleText), findsNothing);
      next.seek(1500);
      await tester.pump();
      expect(text(), 'Terpilih');
      await tester.pumpWidget(app(next, cues: selected, offset: .5));
      expect(find.byType(SubtitleText), findsNothing);
      expect(first.listening, isFalse);
      await tester.pumpWidget(const SizedBox());
      expect(next.listening, isFalse);
      first.dispose();
      next.dispose();
    },
  );
}
