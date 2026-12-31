import 'package:flutter_test/flutter_test.dart';
import 'package:kumaanime/core/messages/messageModels.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatBubbles.dart';

const double _screen = 411;

void main() {
  group('NChatPhotoSizing adapts to the conversation pane', () {
    test('a tall phone screenshot is narrowed by the height cap', () {
      final s = NChatPhotoSizing.fit(1080, 2400, _screen);

      expect(s.height <= NChatPhotoSizing.maxHeight + 0.5, true);
      expect(
        s.width < NChatPhotoSizing.maxWidth(_screen),
        true,
        reason: 'a tall image must be narrower than the max width',
      );
      expect(s.width / s.height, closeTo(1080 / 2400, 0.001));
    });

    test('aspect ratio is preserved', () {
      for (final dims in [
        [1080.0, 2400.0],
        [1920.0, 1080.0],
        [800.0, 800.0],
        [1200.0, 1600.0],
      ]) {
        final s = NChatPhotoSizing.fit(dims[0], dims[1], _screen);
        final want = dims[0] / dims[1];
        final got = s.width / s.height;
        expect(
          (want - got).abs() < 0.02,
          true,
          reason:
              'ratio drifted for ${dims[0]}x${dims[1]}: want $want got $got',
        );
      }
    });

    test('landscape fills the max width and stays short', () {
      final s = NChatPhotoSizing.fit(1920, 1080, _screen);
      expect(s.width, closeTo(NChatPhotoSizing.maxWidth(_screen), 0.5));
      expect(s.height < NChatPhotoSizing.maxHeight, true);
    });

    test('square uses the full width', () {
      final s = NChatPhotoSizing.fit(800, 800, _screen);
      expect(s.width, closeTo(NChatPhotoSizing.maxWidth(_screen), 0.5));
      expect(s.height, closeTo(NChatPhotoSizing.maxWidth(_screen), 0.5));
    });

    test('a group avatar or narrow side pane constrains both axes, not just width', () {
      final size = NChatPhotoSizing.fit(1920, 1080, _screen, available: 200);
      expect(size.width, 200);
      expect(size.width / size.height, closeTo(16 / 9, .001));
    });

    test('never collapses below the minimum width', () {
      final s = NChatPhotoSizing.fit(200, 4000, _screen);
      expect(s.width >= NChatPhotoSizing.minWidth - 0.5, true);
      expect(s.height <= NChatPhotoSizing.maxHeight + 0.5, true);
    });

    test(
      'narrow embedded conversations take precedence over the photo minimum',
      () {
        const pane = 120.0;
        final size = NChatPhotoSizing.fit(200, 4000, pane);
        expect(size.width, lessThanOrEqualTo(NChatPhotoSizing.maxWidth(pane)));
        expect(size.height, lessThanOrEqualTo(NChatPhotoSizing.maxHeight));
      },
    );

    test('a landscape viewport keeps portrait video controls onscreen without distortion', () {
      const clip = ChatMessage(
        id: 'portrait', senderId: 'peer', type: MessageType.video,
        extras: {'width': 1080, 'height': 1920},
      );
      final size = NChatPhotoSizing.forMessage(clip, 740, 440, viewportHeight: 375);
      expect(size.height, lessThan(375 - 80));
      expect(size.width / size.height, closeTo(9 / 16, .001));
    });

    test('missing or malformed image dimensions reserve a finite preview', () {
      for (final hint in [0.0, double.infinity, double.nan]) {
        final s = NChatPhotoSizing.fit(1080, hint, _screen);
        expect(s.width.isFinite && s.height.isFinite, isTrue);
        expect(s.width > 0 && s.height > 0, isTrue);
      }
    });
  });
}
