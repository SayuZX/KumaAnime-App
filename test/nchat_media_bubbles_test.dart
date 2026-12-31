import 'package:flutter/gestures.dart' show kDoubleTapTimeout, kDoubleTapMinTime;
import 'package:flutter_test/flutter_test.dart';
import 'package:kumaanime/core/app/runtimeDatas.dart';
import 'package:kumaanime/core/data/types.dart';
import 'package:kumaanime/core/messages/messageModels.dart';
import 'package:kumaanime/core/messages/nchatModels.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/nchat/chat_info/widgets/media/media_grid.dart';
import 'package:kumaanime/features/nchat/chat_info/widgets/media/media_index.dart';
import 'package:kumaanime/features/nchat/chat_room/widgets/media/media_bubble.dart';
import 'package:kumaanime/features/nchat/chat_room/widgets/message_list.dart';
import 'package:kumaanime/features/nchat/chat_info/widgets/media/transfer_control.dart';
import 'package:kumaanime/features/nchat/media/coordinator.dart';
import 'package:kumaanime/features/nchat/media/upload_indicator.dart';
import 'package:kumaanime/features/nchat/widgets/room_outbox.dart';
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

  PendingText stage(String caption, {String? album}) => PendingText(
    sender: 'me',
    text: caption,
    reply: null,
    replyName: '',
    type: MessageType.image,
    localPath: 'lib/assets/images/mitsuha.jpg',
    extras: {'width': 1600, 'height': 900, if (album != null) 'albumId': album},
  )..saving = false;

  ChatMessage published(PendingText item, String id) => ChatMessage(
    id: id,
    senderId: item.message.senderId,
    createdAt: item.message.createdAt,
    type: item.message.type,
    text: item.message.text,
    mediaUrl: marker,
    extras: {...item.message.extras, 'clientMessageId': item.message.id},
  );

  testWidgets('a photo fills its surface and keeps geometry as transfer and receipt change', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(375, 720);
    addTearDown(tester.view.reset);
    final queued = stage('');
    queued.phase.value = TransferPhase.uploading;
    queued.progress.value = .2;
    final remote = published(queued, 'server-photo');
    Widget photo(NChatDelivery delivery) {
      final pending = delivery == NChatDelivery.sending;
      return app(NChatBubble(
        message: pending ? queued.message : remote,
        mine: true,
        delivery: delivery,
        pending: pending ? [queued] : const [],
        canRetry: true,
        conversationId: 'room',
        selected: delivery == NChatDelivery.delivered,
      ));
    }
    await tester.pumpWidget(photo(NChatDelivery.sending));
    await tester.pumpAndSettle();
    final surface = find.byType(MessageBubbleSurface);
    final tile = find.byType(NChatMediaBubble);
    final stamp = find.byType(NChatMessageStatus);
    final bounds = tester.getRect(surface);
    expect(bounds.width / bounds.height, closeTo(16 / 9, .001));
    expect(tester.getRect(tile), bounds);
    expect(bounds.contains(tester.getCenter(stamp)), isTrue);
    expect(find.descendant(of: tile, matching: find.byType(Image)), findsOneWidget);
    expect(find.byType(MediaUploadIndicator), findsOneWidget);
    final ring = find.descendant(of: tile, matching: find.byType(CircularProgressIndicator));
    queued.progress.value = .8;
    await tester.pump();
    await tester.pump(AppAnimations.fast * .5);
    expect(tester.widget<CircularProgressIndicator>(ring).value, allOf(greaterThan(.2), lessThan(.8)));
    await tester.pumpAndSettle();
    expect(tester.widget<CircularProgressIndicator>(ring).value, closeTo(.8, .001));
    expect(tester.getRect(surface), bounds);
    final loc = AppLocalizations.of(tester.element(tile));
    expect(find.byTooltip(loc.dlPause), findsOneWidget);
    queued.failed = true;
    queued.error = 'waiting_keys';
    queued.phase.value = TransferPhase.failed;
    await tester.pumpAndSettle();
    expect(find.text(loc.nxWaitingKeys), findsOneWidget);
    expect(find.byTooltip(loc.nxRetry), findsOneWidget);
    expect(find.byTooltip(loc.ncCancel), findsOneWidget);
    expect(tester.getRect(surface), bounds);
    queued.failed = false;
    queued.error = null;
    queued.phase.value = TransferPhase.uploading;
    await tester.pumpAndSettle();
    for (final delivery in [NChatDelivery.sent, NChatDelivery.delivered, NChatDelivery.read]) {
      await tester.pumpWidget(photo(delivery));
      await tester.pumpAndSettle();
      expect(find.byType(MediaUploadIndicator), findsNothing);
      expect(tester.getRect(tile), bounds);
      expect(tester.getRect(surface), bounds);
      expect(tester.widget<NChatMessageStatus>(stamp).delivery, delivery);
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('reduced motion reflects transfer progress immediately without an indeterminate spinner', (tester) async {
    Widget transfer(double? value) => app(NChatTransferRing(
      value: value,
      label: 'Transfer',
      color: AppTokens.overlayIcon,
    ), reduced: true);
    final indicator = find.byType(CircularProgressIndicator);
    await tester.pumpWidget(transfer(null));
    expect(tester.widget<CircularProgressIndicator>(indicator).value, isNotNull);
    await tester.pumpWidget(transfer(.75));
    expect(tester.widget<CircularProgressIndicator>(indicator).value, .75);
    await tester.pumpAndSettle();
  });

  testWidgets('mixed acknowledgments preserve the caption, pending controls, item actions and album frame', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 760);
    addTearDown(tester.view.reset);
    final first = stage('Satu sore', album: 'set');
    final last = stage('', album: 'set')..paused = true;
    first.progress.value = .5;
    final outbox = RoomOutbox()..stage(first)..stage(last);
    addTearDown(outbox.dispose);
    final controller = ScrollController();
    addTearDown(controller.dispose);
    final opened = <String>[];
    final actions = <String>[];
    final reacted = <String>[];
    Widget timeline(List<ChatMessage> rows) {
      outbox.acknowledge(rows);
      Widget bubble(ChatMessage message, List<ChatMessage> album) => NChatBubble(
        message: message,
        album: album,
        conversationId: 'room',
        mine: true,
        delivery: outbox.length > 0 ? NChatDelivery.sending : NChatDelivery.sent,
        pending: album.isNotEmpty ? outbox.snapshot : const [],
        canRetry: true,
        openAlbumItem: (m) => opened.add(m.id),
        albumActions: (m) => actions.add(m.id),
        onAlbumDoubleTap: (m) => reacted.add(m.id),
      );
      return app(SizedBox(
        height: 640,
        child: NChatMessageList(
          room: 'room',
          owner: 'me',
          messages: rows,
          pending: outbox.snapshot,
          controller: controller,
          loading: false,
          selecting: false,
          removing: const {},
          anchors: const {},
          unread: '',
          indexOf: (id) {
            final index = rows.indexWhere((m) => m.id == id);
            return index < 0 ? null : index;
          },
          signature: (_, m) => m,
          builder: (index, album) => bubble(rows[index], album),
          pendingBuilder: (item, album, _) => bubble(item.message, album),
        ),
      ));
    }
    final publishedFirst = published(first, 'one');
    final publishedLast = published(last, 'two');
    await tester.pumpWidget(timeline([]));
    await tester.pumpAndSettle();
    final frame = find.byType(MessageBubbleSurface);
    final caption = find.text('Satu sore', findRichText: true);
    final original = tester.getRect(frame);
    expect(find.byType(MediaUploadIndicator), findsNWidgets(2));
    final uploads = find.byType(NChatMediaBubble);
    final firstFrame = tester.getRect(uploads.first);
    final secondFrame = tester.getRect(uploads.last);
    expect(firstFrame.width / firstFrame.height, closeTo(16 / 9, .001));
    expect(firstFrame.bottom, lessThan(secondFrame.top));
    expect(firstFrame.left, secondFrame.left);
    expect(firstFrame.right, secondFrame.right);
    expect(find.descendant(of: frame, matching: caption), findsOneWidget);
    expect(tester.getRect(find.byType(NChatAlbum)).bottom, lessThan(tester.getTopLeft(caption).dy));
    await tester.pumpWidget(timeline([publishedFirst]));
    await tester.pumpAndSettle();
    expect(tester.getRect(frame), original);
    expect(tester.widget<MediaUploadIndicator>(find.byType(MediaUploadIndicator)).item, same(last));
    final loc = AppLocalizations.of(tester.element(frame));
    expect(find.byTooltip(loc.dlResume), findsOneWidget);
    expect(find.byTooltip(loc.ncCancel), findsOneWidget);
    final one = find.descendant(of: frame, matching: find.byKey(const ValueKey('one')));
    await tester.tapAt(tester.getTopLeft(one) + const Offset(8, 12));
    await tester.pumpAndSettle();
    await tester.pump(kDoubleTapTimeout);
    expect(opened, ['one']);
    await tester.pumpWidget(timeline([publishedLast, publishedFirst]));
    await tester.pumpAndSettle();
    expect(tester.getRect(frame), original);
    expect(find.byType(MediaUploadIndicator), findsNothing);
    expect(find.descendant(of: frame, matching: caption), findsOneWidget);
    final two = find.descendant(of: frame, matching: find.byKey(const ValueKey('two')));
    final hero = find.descendant(of: two, matching: find.byType(Hero));
    expect(tester.widget<Hero>(hero).tag, 'media:room:two');
    await tester.longPressAt(tester.getTopLeft(two) + const Offset(10, 12));
    expect(actions, ['two']);
    final point = tester.getTopLeft(two) + const Offset(10, 12);
    await tester.tapAt(point);
    await tester.pump(kDoubleTapMinTime);
    await tester.tapAt(point);
    await tester.pump(kDoubleTapTimeout);
    expect(reacted, ['two']);
    expect(opened, ['one']);
    expect(tester.takeException(), isNull);
  });

  testWidgets('only an unconsumed recipient can open view-once media and no state previews it', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 720);
    addTearDown(tester.view.reset);
    var opened = 0;
    for (final (mine, viewedBy) in [
      (false, ['somebody-else']),
      (false, ['me']),
      (true, <String>[]),
    ]) {
      final message = ChatMessage(
        id: 'protected',
        senderId: mine ? 'me' : 'peer',
        type: MessageType.video,
        mediaUrl: marker,
        text: 'Private caption',
        extras: {
          ...movie.extras,
          'fileName': 'private.mp4',
          'viewOnce': true,
          'viewedBy': viewedBy,
        },
      );
      await tester.pumpWidget(app(NChatBubble(
        message: message,
        mine: mine,
        myUid: 'me',
        conversationId: 'room',
        delivery: NChatDelivery.sent,
        onTapImage: () => opened++,
      ), reduced: true));
      await tester.pumpAndSettle();
      final card = find.byType(NChatViewOnceCard);
      final l = AppLocalizations.of(tester.element(card));
      expect(find.text(viewedBy.contains('me') ? l.ncmViewed : l.ncmViewOnce), findsOneWidget);
      expect(find.text('Private caption', findRichText: true), findsNothing);
      expect(find.textContaining('private.mp4'), findsNothing);
      expect(find.textContaining('1:23'), findsNothing);
      expect(find.byType(NChatMediaThumbnail), findsNothing);
      expect(find.byType(NChatTransferControl), findsNothing);
      expect(find.byType(Image), findsNothing);
      await tester.tap(card);
      expect(opened, 1);
    }
  });

  testWidgets('a pending private upload keeps recovery controls but not the local photo', (tester) async {
    final pending = PendingText(
      sender: 'me', text: 'private', type: MessageType.image,
      localPath: 'lib/assets/images/mitsuha.jpg', reply: null, replyName: '',
      extras: const {'viewOnce': true, 'fileName': 'mitsuha.jpg'},
    )
      ..saving = false
      ..failed = true;
    await tester.pumpWidget(app(NChatBubble(
      message: pending.message,
      pending: [pending],
      canRetry: true,
      mine: true,
      delivery: NChatDelivery.sending,
      conversationId: 'room',
    )));
    final l = AppLocalizations.of(tester.element(find.byType(NChatViewOnceCard)));
    expect(find.byTooltip(l.nxRetry), findsOneWidget);
    expect(find.byTooltip(l.ncCancel), findsOneWidget);
    expect(find.byType(Image), findsNothing);
    expect(find.textContaining('mitsuha'), findsNothing);
    expect(find.text('private', findRichText: true), findsNothing);
  });

  testWidgets('the central play button opens the viewer before a local copy exists', (tester) async {
    var opened = 0;
    await tester.pumpWidget(app(NChatBubble(
      message: movie,
      mine: false,
      delivery: NChatDelivery.sent,
      conversationId: 'room',
      onTapImage: () => opened++,
    )));
    await tester.pumpAndSettle();
    final tile = find.byType(NChatMediaBubble);
    final l = AppLocalizations.of(tester.element(tile));
    expect(tester.getCenter(find.byTooltip(l.ncmPlay)), tester.getCenter(tile));
    await tester.tap(tile);
    expect(opened, 1);
  });

  testWidgets('joined media corners follow the sender and never add an inset', (tester) async {
    for (final mine in [true, false]) {
      await tester.pumpWidget(app(NChatBubble(
        message: ChatMessage(
          id: 'photo', senderId: mine ? 'me' : 'peer', type: MessageType.image,
          mediaUrl: marker, extras: const {'width': 640, 'height': 480},
        ),
        mine: mine,
        joinedAbove: true,
        showTail: false,
        delivery: NChatDelivery.sent,
        conversationId: 'room',
      )));
      final surface = find.byType(MessageBubbleSurface);
      final media = find.byType(NChatMediaBubble);
      expect(tester.getRect(media), tester.getRect(surface));
      final box = tester.widget<Container>(find.descendant(
        of: surface,
        matching: find.byWidgetPredicate((w) => w is Container && w.clipBehavior == Clip.antiAlias),
      ).first);
      final decoration = box.decoration! as BoxDecoration;
      final radius = decoration.borderRadius! as BorderRadius;
      expect(decoration.border, isNull);
      expect(mine ? radius.topRight.x : radius.topLeft.x,
          lessThan(mine ? radius.topLeft.x : radius.topRight.x));
      expect(radius.topLeft, radius.bottomLeft);
      expect(radius.topRight, radius.bottomRight);
    }
  });

  testWidgets('a portrait lead spans both landscape cells and their actions remain separate', (tester) async {
    final items = [
      movie,
      for (final id in ['upper', 'lower'])
        ChatMessage(id: id, senderId: 'peer', type: MessageType.image,
            mediaUrl: marker, extras: const {'width': 1280, 'height': 720}),
    ];
    final opened = <ChatMessage>[];
    await tester.pumpWidget(app(NChatAlbum(
      items: items, room: 'room', width: 300, open: opened.add,
    )));
    await tester.pumpAndSettle();
    Rect bounds(String id) => tester.getRect(find.byKey(ValueKey(id)));
    final lead = bounds(movie.id);
    final upper = bounds('upper');
    final lower = bounds('lower');
    expect(lead.top, upper.top);
    expect(lead.bottom, closeTo(lower.bottom, .01));
    expect(lead.right, lessThan(upper.left));
    expect(upper.left, lower.left);
    expect(upper.bottom, lessThan(lower.top));
    await tester.tapAt(lower.topLeft + const Offset(8, 12));
    expect(opened.single, items.last);
  });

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
