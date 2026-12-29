import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/core/app/runtimeDatas.dart';
import 'package:kumaanime/core/data/types.dart';
import 'package:kumaanime/core/messages/messageModels.dart';
import 'package:kumaanime/core/messages/nchatModels.dart';
import 'package:kumaanime/features/nchat/chat_room/widgets/media/media_bubble.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatBubbles.dart';

void main() {
  setUp(() {
    currentUserSettings = SettingsModal(darkMode: true, cardScale: 1.0);
    appTheme = AppColors.dark;
  });

  Future<void> showReply(
    WidgetTester tester, {
    required bool mine,
    required String body,
    required String quote,
    String author = 'Raihan Nugroho',
    double scale = 1,
    bool edited = false,
    TextDirection direction = TextDirection.ltr,
    void Function(String)? onLinkTap,
    VoidCallback? onTapReply,
    MessageType type = MessageType.text,
    VoidCallback? onTapImage,
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 1000);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: const [
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        builder: (context, child) =>
            Directionality(textDirection: direction, child: child!),
        home: Builder(
          builder: (context) {
            return MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(textScaler: TextScaler.linear(scale)),
              child: Scaffold(
                body: SingleChildScrollView(
                  child: NChatBubble(
                    message: ChatMessage(
                      id: 'reply',
                      senderId: 'sender',
                      type: type,
                      mediaUrl: type == MessageType.video ? 'clip.mp4' : '',
                      text: body,
                      createdAt: DateTime(2026, 9, 23, 13, 37),
                      edited: edited,
                    ),
                    mine: mine,
                    delivery: NChatDelivery.read,
                    showSender: !mine,
                    senderName: 'Sender',
                    replyName: author,
                    replyText: quote,
                    onTapReply: onTapReply,
                    onTapImage: onTapImage,
                    onLinkTap: onLinkTap,
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Finder bodyFinder(String body) => find.byWidgetPredicate(
    (widget) =>
        widget is RichText &&
        (widget.text.toPlainText() == body ||
            widget.text.toPlainText().startsWith('$body\uFFFC')),
  );

  Rect quoteBounds(WidgetTester tester, String author) => tester.getRect(
    find.ancestor(of: find.text(author), matching: find.byType(Material)).first,
  );

  Rect paintedBounds(WidgetTester tester, Finder finder) {
    final box = tester.renderObject<RenderBox>(finder);
    return MatrixUtils.transformRect(
      box.getTransformTo(null),
      Offset.zero & box.size,
    );
  }

  void expectSafeMetadata(
    WidgetTester tester,
    String body, {
    required bool mine,
  }) {
    final finder = bodyFinder(body);
    final paragraph = tester.renderObject<RenderParagraph>(finder);
    final time = paintedBounds(tester, find.text('13:37'));
    final boxes = paragraph.getBoxesForSelection(
      TextSelection(baseOffset: 0, extentOffset: body.length),
    );
    final timeAndTicks = mine
        ? time.expandToInclude(
            paintedBounds(
              tester,
              find.byWidgetPredicate(
                (w) => w is AppIcon && identical(w.icon, AppIcons.tickDouble01),
              ),
            ),
          )
        : time;
    for (final box in boxes) {
      final rect = Rect.fromPoints(
        paragraph.localToGlobal(Offset(box.left, box.top)),
        paragraph.localToGlobal(Offset(box.right, box.bottom)),
      );
      expect(
        rect.overlaps(timeAndTicks),
        isFalse,
        reason:
            'The timestamp and delivery mark must not cover message glyphs.',
      );
    }
    expect(
      timeAndTicks.bottom,
      lessThanOrEqualTo(tester.getRect(find.byType(NChatBubble)).bottom),
    );
    expect(timeAndTicks.left, greaterThanOrEqualTo(0));
    expect(timeAndTicks.right, lessThanOrEqualTo(320));
    if (mine) {
      final ticks = paintedBounds(
        tester,
        find.byWidgetPredicate(
          (w) => w is AppIcon && identical(w.icon, AppIcons.tickDouble01),
        ),
      );
      if (Directionality.of(tester.element(finder)) == TextDirection.rtl) {
        expect(ticks.right, lessThanOrEqualTo(time.left));
      } else {
        expect(time.right, lessThanOrEqualTo(ticks.left));
      }
    }
  }

  testWidgets(
    'short incoming reply aligns with its quote without a full-width bubble',
    (tester) async {
      var openedOriginal = false;
      await showReply(
        tester,
        mine: false,
        body: 'Mau',
        quote: 'Photo',
        onTapReply: () => openedOriginal = true,
      );
      final body = tester.getRect(bodyFinder('Mau'));
      final quote = quoteBounds(tester, 'Raihan Nugroho');
      expect(
        body.left,
        closeTo(tester.getRect(find.text('Raihan Nugroho')).left, 0.5),
      );
      expect(quote.right, greaterThanOrEqualTo(body.right));
      expect(quote.width, lessThan(320 * 0.78 - 24));
      expectSafeMetadata(tester, 'Mau', mine: false);
      final time = tester.getRect(find.text('13:37'));
      expect(time.top, greaterThanOrEqualTo(body.top));
      expect(
        time.bottom,
        lessThanOrEqualTo(body.bottom + 0.5),
        reason: 'A short reply must not acquire an extra metadata-only line.',
      );
      await tester.tap(find.text('Photo'));
      expect(openedOriginal, isTrue);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'short outgoing reply keeps quote, text and delivery metadata compact',
    (tester) async {
      await showReply(
        tester,
        mine: true,
        body: 'Ya',
        quote: 'Mau',
        author: 'rust',
      );
      final body = tester.getRect(bodyFinder('Ya'));
      final quote = quoteBounds(tester, 'rust');
      expect(body.left, closeTo(tester.getRect(find.text('rust')).left, 0.5));
      expect(quote.right, greaterThanOrEqualTo(body.right));
      expectSafeMetadata(tester, 'Ya', mine: true);
      final time = tester.getRect(find.text('13:37'));
      expect(time.top, greaterThanOrEqualTo(body.top));
      expect(time.bottom, lessThanOrEqualTo(body.bottom + 0.5));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'wrapped replies use the last line when it has room for receipts',
    (tester) async {
      const body = 'Kita bertemu di depan stasiun nanti sore.\nYa';
      for (final direction in TextDirection.values) {
        await showReply(
          tester,
          mine: true,
          body: body,
          quote: 'Jam berapa?',
          direction: direction,
        );
        final paragraph = tester.getRect(bodyFinder(body));
        final time = paintedBounds(tester, find.text('13:37'));
        expect(time.bottom, closeTo(paragraph.bottom, 1.5));
        expectSafeMetadata(tester, body, mine: true);
      }
    },
  );

  testWidgets('video clock stays on the media without stealing the tap', (
    tester,
  ) async {
    var opened = 0;
    await showReply(
      tester,
      mine: true,
      body: '',
      quote: '',
      author: '',
      type: MessageType.video,
      onTapImage: () => opened++,
    );
    final play = find.byWidgetPredicate(
      (w) => w is AppIcon && identical(w.icon, AppIcons.play),
    );
    final media = tester.getRect(find.byType(NChatMediaBubble));
    expect(media.contains(tester.getCenter(play)), isTrue);
    final time = tester.getCenter(find.text('13:37'));
    expect(media.contains(time), isTrue);
    await tester.tapAt(time);
    expect(opened, 1);
  });

  testWidgets(
    'video captions share their final line with metadata and keep links tappable',
    (tester) async {
      String? opened;
      await showReply(
        tester,
        mine: false,
        body: '[Watch](https://example.org)',
        quote: 'Video',
        type: MessageType.video,
        onLinkTap: (value) => opened = value,
      );
      expectSafeMetadata(tester, 'Watch', mine: false);
      expect(
        tester.getRect(find.text('13:37')).bottom,
        lessThanOrEqualTo(tester.getRect(bodyFinder('Watch')).bottom + 0.5),
      );
      await tester.tap(bodyFinder('Watch'));
      expect(opened, 'https://example.org');
    },
  );

  testWidgets(
    'long quotes and edited replies wrap safely at large phone text sizes in both directions',
    (tester) async {
      const body =
          'Balasan panjang tetap terbaca dengan rapi ketika teks membungkus ke beberapa baris. '
          'Waktu dan tanda terkirim tidak boleh menutupi bagian terakhir pesan ini.';
      const quote =
          'Kutipan yang panjang dari pesan sebelumnya perlu dibatasi sebagai preview '
          'tanpa memaksa bubble melampaui layar ponsel.';
      for (final mine in [false, true]) {
        await showReply(
          tester,
          mine: mine,
          body: body,
          quote: quote,
          scale: 1.4,
          edited: true,
        );
        final card = quoteBounds(tester, 'Raihan Nugroho');
        expect(card.left, greaterThanOrEqualTo(0));
        expect(card.right, lessThanOrEqualTo(320));
        expect(
          tester.getRect(bodyFinder(body)).left,
          closeTo(tester.getRect(find.text('Raihan Nugroho')).left, 0.5),
        );
        expectSafeMetadata(tester, body, mine: mine);
        expect(tester.takeException(), isNull);
      }
    },
  );

  testWidgets(
    'shared room keeps anonymous photo replies compact in both directions',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 800);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      for (final mine in [false, true]) {
        await tester.pumpWidget(
          MaterialApp(
            locale: const Locale('en'),
            localizationsDelegates: const [
              AppLocalizations.delegate,
              ...GlobalMaterialLocalizations.delegates,
            ],
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: NChatBubble(
                message: ChatMessage(
                  id: 'alternate-reply',
                  senderId: 'sender',
                  text: 'Yes',
                  replyPreview: 'Photo',
                  createdAt: DateTime(2026, 9, 23, 13, 37),
                ),
                mine: mine,
                delivery: NChatDelivery.read,
                replyText: 'Photo',
                onLongPress: () => fail('Layout must not trigger a long press'),
                onReactionTap: (_) => fail('Layout must not react'),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final body = tester.getRect(bodyFinder('Yes'));
        final quote = tester.getRect(find.text('Photo'));
        final time = tester.getRect(find.text('13:37'));
        expect(body.left, closeTo(quote.left, 0.5));
        expect(time.top, greaterThanOrEqualTo(body.top));
        expect(time.bottom, lessThanOrEqualTo(body.bottom + 0.5));
        expect(body.width, lessThan(200));
        expect(tester.takeException(), isNull);
      }
    },
  );

  testWidgets(
    'large RTL reply preserves quote alignment and keeps edited metadata in bounds',
    (tester) async {
      await showReply(
        tester,
        mine: true,
        body: 'Ya',
        quote: 'Pesan sebelumnya',
        scale: 2,
        edited: true,
        direction: TextDirection.rtl,
      );
      final body = tester.getRect(bodyFinder('Ya'));
      final author = tester.getRect(find.text('Raihan Nugroho'));
      expect(body.right, closeTo(author.right, 0.5));
      expectSafeMetadata(tester, 'Ya', mine: true);
      final time = paintedBounds(tester, find.text('13:37'));
      expect(time.top, greaterThanOrEqualTo(body.bottom));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'links in compact replies remain tappable at their rendered position',
    (tester) async {
      String? opened;
      const url = 'https://example.org';
      await showReply(
        tester,
        mine: false,
        body: url,
        quote: 'Link',
        onLinkTap: (value) => opened = value,
      );
      final paragraph = tester.renderObject<RenderParagraph>(bodyFinder(url));
      final glyph = paragraph
          .getBoxesForSelection(
            const TextSelection(baseOffset: 0, extentOffset: 1),
          )
          .first;
      await tester.tapAt(paragraph.localToGlobal(glyph.toRect().center));
      expect(opened, url);
      expect(tester.takeException(), isNull);
    },
  );
}
