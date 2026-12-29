import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatRichText.dart';

List<String> _linkedUrls(String text) {
  final tapped = <String>[];
  final spans = nchatFormatSpans(
    text,
    const TextStyle(),
    linkColor: const Color(0xFF00FF00),
    onLink: tapped.add,
  );
  final out = <String>[];
  for (final s in spans) {
    if (s is TextSpan && s.recognizer != null) out.add(s.text ?? '');
  }
  return out;
}

String _plainText(String text) {
  final buf = StringBuffer();
  for (final s in nchatFormatSpans(text, const TextStyle(), onLink: (_) {})) {
    if (s is TextSpan) buf.write(s.text ?? '');
  }
  return buf.toString();
}

void main() {
  group('bare link autodetection', () {
    test('detects a clan invite deep link', () {
      const msg = 'kumaanime://clan?invite=227xr753mfur';
      expect(_linkedUrls(msg), [msg]);
    });

    test('detects the deep link inside a sentence and keeps surrounding text', () {
      const msg = 'join dong kumaanime://clan?invite=227xr753mfur ya';
      expect(_linkedUrls(msg), ['kumaanime://clan?invite=227xr753mfur']);
      expect(_plainText(msg), msg);
    });

    test('detects http and www links', () {
      expect(_linkedUrls('lihat https://n.chat/abc deh'), ['https://n.chat/abc']);
      expect(_linkedUrls('buka www.example.com sekarang'), ['www.example.com']);
    });

    test('www links are normalised to https when opened', () {
      final tapped = <String>[];
      final spans = nchatFormatSpans('www.example.com', const TextStyle(), onLink: tapped.add);
      final span = spans.whereType<TextSpan>().firstWhere((s) => s.recognizer != null);
      (span.recognizer! as TapGestureRecognizer).onTap!();
      expect(tapped.single, 'https://www.example.com');
    });

    test('trailing punctuation is not swallowed into the url', () {
      expect(_linkedUrls('cek kumaanime://clan?invite=abc123.'), ['kumaanime://clan?invite=abc123']);
      expect(_linkedUrls('(https://example.com/x)'), ['https://example.com/x']);
    });

    test('plain text without a url stays untouched', () {
      expect(_linkedUrls('halo apa kabar'), isEmpty);
      expect(_plainText('halo apa kabar'), 'halo apa kabar');
    });

    test('markdown links still win and render their label', () {
      expect(_linkedUrls('[klik](https://example.com)'), ['klik']);
    });

    test('multiple bare links are all detected', () {
      const msg = 'a https://one.com b kumaanime://clan?invite=zz c';
      expect(_linkedUrls(msg), ['https://one.com', 'kumaanime://clan?invite=zz']);
      expect(_plainText(msg), msg);
    });
  });
}
