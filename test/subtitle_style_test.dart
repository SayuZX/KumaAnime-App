import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kumaanime/core/commons/subtitleParsers/assParser.dart';
import 'package:kumaanime/ui/models/widgets/subtitles/subtitleFontResolver.dart';
import 'package:kumaanime/ui/models/widgets/subtitles/subtitleSettings.dart';

void main() {
  group('ASS embedded styles', () {
    test('a real SubSource .ass exposes font, colour and weight per cue', () {
      final raw = File('test/fixtures/subsource_anime.ass').readAsStringSync();
      final subs = ASSRIPPER().parseASS(raw);

      expect(subs, isNotEmpty, reason: 'fixture must parse');
      print('cues: ${subs.length}');

      final styled = subs.where((s) => s.style != null).toList();
      expect(styled, isNotEmpty,
          reason: 'every cue in this file references a declared style');
      expect(styled.length, subs.length,
          reason: 'no cue should lose its style');

      final first = styled.first.style!;
      print('first cue style: $first');
      expect(first.fontFamily, 'Arial');
      expect(first.fontSize, 60);
      // &H00FFFFFF -> opaque white
      expect(first.primaryColor, 0xFFFFFFFF);
      // &H00000000 -> opaque black outline
      expect(first.outlineColor, 0xFF000000);
      expect(first.bold, false);
      expect(first.outlineWidth, 2);
    });

    test('the Italics style is actually carried as italic', () {
      final raw = File('test/fixtures/subsource_anime.ass').readAsStringSync();
      final subs = ASSRIPPER().parseASS(raw);
      final italics = subs.where((s) => s.style?.italic == true).toList();
      print('italic cues: ${italics.length}');
      expect(italics, isNotEmpty,
          reason: 'the file declares an Italics style used by 246 lines');
    });

    test('ASS &HAABBGGRR is converted to ARGB, not read as RGB', () {
      // pure red in ASS is &H000000FF (BB=00 GG=00 RR=FF)
      const ass = '''
[V4+ Styles]
Format: Name, Fontname, Fontsize, PrimaryColour, SecondaryColour, OutlineColour, BackColour, Bold, Italic, Underline, StrikeOut, ScaleX, ScaleY, Spacing, Angle, BorderStyle, Outline, Shadow, Alignment, MarginL, MarginR, MarginV, Encoding
Style: Red,Verdana,48,&H000000FF,&H000000FF,&H0000FF00,&H80000000,-1,0,0,0,100,100,0,0,1,3,0,2,10,10,60,1

[Events]
Format: Layer, Start, End, Style, Name, MarginL, MarginR, MarginV, Effect, Text
Dialogue: 0,0:00:01.00,0:00:02.00,Red,,0,0,0,,red line
''';
      final subs = ASSRIPPER().parseASS(ass);
      expect(subs.length, 1);
      final s = subs.first.style!;
      expect(s.primaryColor, 0xFFFF0000, reason: 'RR=FF must land in the red channel');
      expect(s.outlineColor, 0xFF00FF00, reason: 'GG=FF must land in the green channel');
      expect(s.bold, true, reason: 'ASS uses -1 for true');
      expect(s.fontFamily, 'Verdana');
      // &H80000000 -> half transparent black back colour
      expect(Color(s.backColor!).a, closeTo(0.498, 0.01));
    });

    test('inline override tags beat the named style', () {
      const ass = '''
[V4+ Styles]
Format: Name, Fontname, Fontsize, PrimaryColour, SecondaryColour, OutlineColour, BackColour, Bold, Italic, Underline, StrikeOut, ScaleX, ScaleY, Spacing, Angle, BorderStyle, Outline, Shadow, Alignment, MarginL, MarginR, MarginV, Encoding
Style: Default,Arial,60,&H00FFFFFF,&H000000FF,&H00000000,&H00000000,0,0,0,0,100,100,0,0,1,2,0,2,10,10,60,1

[Events]
Format: Layer, Start, End, Style, Name, MarginL, MarginR, MarginV, Effect, Text
Dialogue: 0,0:00:01.00,0:00:02.00,Default,,0,0,0,,{\\fnPoppins\\fs90\\c&H0000FF&\\b1\\i1}overridden
''';
      final subs = ASSRIPPER().parseASS(ass);
      expect(subs.length, 1);
      final s = subs.first.style!;
      expect(s.fontFamily, 'Poppins');
      expect(s.fontSize, 90);
      expect(s.primaryColor, 0xFFFF0000);
      expect(s.bold, true);
      expect(s.italic, true);
      expect(subs.first.dialogue, 'overridden',
          reason: 'override tags must still be stripped from the text');
    });

    test('an @-prefixed vertical font name is normalised', () {
      const ass = '''
[V4+ Styles]
Format: Name, Fontname, Fontsize, PrimaryColour, SecondaryColour, OutlineColour, BackColour, Bold, Italic, Underline, StrikeOut, ScaleX, ScaleY, Spacing, Angle, BorderStyle, Outline, Shadow, Alignment, MarginL, MarginR, MarginV, Encoding
Style: V,@MS Gothic,40,&H00FFFFFF,&H000000FF,&H00000000,&H00000000,0,0,0,0,100,100,0,0,1,2,0,2,10,10,60,1

[Events]
Format: Layer, Start, End, Style, Name, MarginL, MarginR, MarginV, Effect, Text
Dialogue: 0,0:00:01.00,0:00:02.00,V,,0,0,0,,vertical
''';
      final s = ASSRIPPER().parseASS(ass).first.style!;
      expect(s.fontFamily, 'MS Gothic');
    });

    test('a file with no styles block still parses and simply has no style', () {
      const ass = '''
[Events]
Format: Layer, Start, End, Style, Name, MarginL, MarginR, MarginV, Effect, Text
Dialogue: 0,0:00:01.00,0:00:02.00,Nope,,0,0,0,,plain line
''';
      final subs = ASSRIPPER().parseASS(ass);
      expect(subs.length, 1);
      expect(subs.first.style, isNull);
      expect(subs.first.dialogue, 'plain line');
    });
  });

  group('font resolution', () {
    test('desktop-only fonts map onto a bundled family', () {
      expect(SubtitleFontResolver.resolve('Arial'), 'Inter');
      expect(SubtitleFontResolver.resolve('Times New Roman'), 'PlayfairDisplay');
      expect(SubtitleFontResolver.resolve('Verdana'), 'OpenSans');
      expect(SubtitleFontResolver.resolve('  arial  '), 'Inter');
    });

    test('bundled families pass through untouched', () {
      for (final f in SubtitleFontResolver.bundled) {
        expect(SubtitleFontResolver.resolve(f), f);
      }
    });

    test('an unknown family is kept, never silently blanked', () {
      expect(SubtitleFontResolver.resolve('Some Unknown Face'), 'Some Unknown Face');
      expect(SubtitleFontResolver.resolve(null), 'Rubik');
      expect(SubtitleFontResolver.resolve(''), 'Rubik');
    });

    test('fallbacks never repeat the resolved family', () {
      for (final f in ['Arial', 'Rubik', 'Unknown']) {
        final resolved = SubtitleFontResolver.resolve(f);
        expect(SubtitleFontResolver.fallbacks(f), isNot(contains(resolved)));
      }
    });
  });

  group('settings persistence', () {
    test('useEmbeddedStyles round-trips and defaults to on', () {
      const s = SubtitleSettings();
      expect(s.useEmbeddedStyles, true);

      final off = s.copyWith(useEmbeddedStyles: false);
      expect(off.useEmbeddedStyles, false);
      expect(SubtitleSettings.fromMap(off.toMap()).useEmbeddedStyles, false);

      // a legacy stored map has no such key and must not crash
      final legacy = off.toMap()..remove('useEmbeddedStyles');
      expect(SubtitleSettings.fromMap(legacy).useEmbeddedStyles, true);
    });
  });
}
