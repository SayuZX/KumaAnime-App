import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kumaanime/core/commons/subtitleParsers/srtParser.dart';

void main() {
  group('SRT markup is never shown to the viewer', () {
    test('a font colour tag is stripped and kept as a real colour', () {
      const srt = '''
1
00:00:01,000 --> 00:00:02,000
<font color="#ffff00">Translate</font> by someone

2
00:00:03,000 --> 00:00:04,000
hello <i>world</i> mid-line

3
00:00:05,000 --> 00:00:06,000
<b>bold start</b> and <u>underline</u>
''';
      final subs = SrtRipper().parseSrt(srt);
      expect(subs.length, 3);

      for (final s in subs) {
        expect(s.dialogue, isNot(contains('<')),
            reason: 'raw markup reached the screen: "${s.dialogue}"');
        expect(s.dialogue, isNot(contains('>')),
            reason: 'raw markup reached the screen: "${s.dialogue}"');
      }

      expect(subs[0].dialogue, 'Translate by someone');
      expect(subs[0].style?.primaryColor, 0xFFFFFF00,
          reason: 'the #ffff00 the author asked for must survive as yellow');

      expect(subs[1].dialogue, 'hello world mid-line',
          reason: 'mid-line tags were previously left untouched');
      expect(subs[1].style?.italic, true);

      expect(subs[2].dialogue, 'bold start and underline');
      expect(subs[2].style?.bold, true);
      expect(subs[2].style?.underline, true);
    });

    test('named html colours and 3-digit hex are understood', () {
      const srt = '''
1
00:00:01,000 --> 00:00:02,000
<font color="yellow">named</font>

2
00:00:03,000 --> 00:00:04,000
<font color="#f00">short hex</font>

3
00:00:05,000 --> 00:00:06,000
<font color=cyan>unquoted</font>
''';
      final subs = SrtRipper().parseSrt(srt);
      expect(subs.length, 3);
      expect(subs[0].style?.primaryColor, 0xFFFFFF00);
      expect(subs[1].style?.primaryColor, 0xFFFF0000);
      expect(subs[2].style?.primaryColor, 0xFF00FFFF);
      for (final s in subs) {
        expect(s.dialogue, isNot(contains('font')));
      }
    });

    test('an {\anN} alignment tag still positions and is removed', () {
      const srt = '''
1
00:00:01,000 --> 00:00:02,000
{\\an8}top line
''';
      final subs = SrtRipper().parseSrt(srt);
      expect(subs.length, 1);
      expect(subs.first.dialogue, 'top line');
      expect(subs.first.alignment.name, 'topCenter');
    });

    test('html entities are decoded', () {
      const srt = '''
1
00:00:01,000 --> 00:00:02,000
Tom &amp; Jerry &quot;quoted&quot;
''';
      final subs = SrtRipper().parseSrt(srt);
      expect(subs.first.dialogue, 'Tom & Jerry "quoted"');
    });

    test('plain cues carry no style at all', () {
      const srt = '''
1
00:00:01,000 --> 00:00:02,000
just text
''';
      final subs = SrtRipper().parseSrt(srt);
      expect(subs.first.style, isNull);
    });

    test('a dot-separated timestamp is accepted', () {
      const srt = '''
1
00:00:01.500 --> 00:00:02.250
dotted
''';
      final subs = SrtRipper().parseSrt(srt);
      expect(subs.length, 1);
      expect(subs.first.start.inMilliseconds, 1500);
      expect(subs.first.end.inMilliseconds, 2250);
    });
  });

  group('a real SubSource srt', () {
    test('no cue leaks markup', () {
      final f = File('test/fixtures/subsource_italic.srt');
      if (!f.existsSync()) {
        print('NOTE: fixture missing, skipping live-file assertion');
        return;
      }
      final subs = SrtRipper().parseSrt(f.readAsStringSync());
      expect(subs, isNotEmpty, reason: 'fixture must produce cues');
      print('cues: ${subs.length}');
      final italic = subs.where((s) => s.style?.italic == true).length;
      print('italic cues: $italic');
      expect(italic, greaterThan(0),
          reason: 'this release uses <i> tags, they must be captured');
      for (final s in subs) {
        expect(RegExp(r'</?[a-zA-Z]').hasMatch(s.dialogue), false,
            reason: 'markup leaked: "${s.dialogue}"');
      }
    });
  });
}
