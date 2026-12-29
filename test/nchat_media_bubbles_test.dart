import 'package:flutter_test/flutter_test.dart';
import 'package:kumaanime/core/app/runtimeDatas.dart';
import 'package:kumaanime/core/data/types.dart';
import 'package:kumaanime/core/messages/messageModels.dart';
import 'package:kumaanime/core/messages/nchatModels.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/nchat/chat_info/widgets/media/media_index.dart';
import 'package:kumaanime/features/nchat/chat_room/widgets/media/media_bubble.dart';
import 'package:kumaanime/features/nchat/chat_room/widgets/voice_notes/waveform.dart';
import 'package:kumaanime/features/nchat/media/reference.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatBubbles.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  final marker = mediaReference('0123456789abcdef0123456789abcdef');
  final movie = ChatMessage(
    id: 'clip', senderId: 'peer', type: MessageType.video, mediaUrl: marker,
    text: 'First morning',
    extras: const {'width': 720, 'height': 1280, 'duration': 83, 'fileSize': 2097152, 'mediaQuality': 'hd'},
  );

  test('the internal attachment locator is usable by media views but never linkified or displayed as a filename', () {
    expect(safeMediaUri(marker)?.toString(), marker);
    expect(safeMediaUri(marker, link: true), isNull);
    expect(safeMediaUri('$marker?data=x'), isNull);
    expect(mediaName(movie), isEmpty);
    expect(sharedAttachments([movie], SpaceMediaTab.videos, 'me', null).single.message, movie);
    expect(messageLinks(ChatMessage(id: 'posted', senderId: 'peer', text: marker)), isEmpty);
  });

  Widget app(Widget child, {bool reduced = false}) {
    currentUserSettings = SettingsModal(darkMode: reduced, cardScale: 1);
    appTheme = reduced ? AppColors.dark : AppColors.light;
    return MaterialApp(
      theme: AppTheme.build(appTheme),
      locale: Locale(reduced ? 'id' : 'en'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: const [AppLocalizations.delegate, ...GlobalMaterialLocalizations.delegates],
      home: Scaffold(body: Builder(builder: (context) => MediaQuery(
        data: MediaQuery.of(context).copyWith(disableAnimations: reduced, textScaler: TextScaler.linear(reduced ? 2 : 1)),
        child: SingleChildScrollView(child: child),
      ))),
    );
  }

  testWidgets('portrait video keeps caption, HD, duration and file size before download, with motion opt-out', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 760);
    addTearDown(tester.view.reset);
    final tapped = <String>[];
    for (final reduced in [false, true]) {
      await tester.pumpWidget(app(NChatBubble(message: movie, mine: false,
        delivery: NChatDelivery.sent, conversationId: 'room', onTapImage: () => tapped.add('clip')), reduced: reduced));
      await tester.pumpAndSettle();
      final tile = find.byType(NChatMediaBubble);
      final size = tester.getSize(tile);
      expect(size.width / size.height, closeTo(.5625, .01));
      expect(find.text('HD · 1:23 · 2.0 MB'), findsOneWidget);
      expect(find.text('First morning', findRichText: true), findsOneWidget);
      expect(find.descendant(of: tile, matching: find.byType(Hero)), reduced ? findsNothing : findsOneWidget);
      await tester.tapAt(tester.getTopLeft(tile) + const Offset(18, 82));
      expect(tester.takeException(), isNull);
    }
    expect(tapped, ['clip', 'clip']);
  });

  testWidgets('an odd collage fills both rows; tapping the final cell opens the correct attachment', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(740, 375);
    addTearDown(tester.view.reset);
    final items = List.generate(5, (i) => ChatMessage(id: 'photo-$i', type: MessageType.image, senderId: 'peer', mediaUrl: marker));
    final opened = <ChatMessage>[];
    await tester.pumpWidget(app(NChatAlbum(items: items, width: 240, room: 'room', open: opened.add), reduced: true));
    await tester.pumpAndSettle();
    final first = tester.getRect(find.byKey(const ValueKey('photo-0')));
    final second = tester.getRect(find.byKey(const ValueKey('photo-1')));
    final last = find.byKey(const ValueKey('photo-4'));
    final end = tester.getRect(last);
    expect(tester.takeException(), isNull);
    expect(first.right, lessThan(second.left));
    expect(first.bottom, lessThan(end.top));
    expect(second.right, closeTo(end.right, .01));
    expect(end.size.shortestSide, greaterThanOrEqualTo(48));
    await tester.tapAt(end.topLeft + const Offset(8, 12));
    expect(opened.single, items.last);
  });

  testWidgets('voice timeline and document type remain distinct at 200% scaling', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 760);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(app(Column(children: [
      NChatBubble(message: ChatMessage(id:'voice', senderId:'peer', type:MessageType.audio, mediaUrl: marker,
        extras: const {'subtype':'voice', 'duration':82, 'waveform':[10, 34, 89, 61]}),
        mine:false, delivery:NChatDelivery.sent, conversationId:'room'),
      NChatBubble(message: ChatMessage(id:'report', senderId:'peer', type:MessageType.file, mediaUrl: marker,
        extras: const {'fileName':'Quarterly report.pdf', 'fileSize':2048}),
        mine:false, delivery:NChatDelivery.sent, conversationId:'room', onOpenAttachment: () {}),
    ]), reduced:true));
    await tester.pumpAndSettle();
    expect(find.byType(VoiceWaveform), findsOneWidget);
    expect(find.text('1:22'), findsOneWidget);
    expect(find.text('PDF · 2 KB'), findsOneWidget);
    expect(find.text('Quarterly report.pdf'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
