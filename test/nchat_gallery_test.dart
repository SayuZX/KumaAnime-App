import 'dart:async';
import 'dart:io';

import 'package:image/image.dart' as img;
import 'package:kumaanime/core/messages/messageModels.dart';
import 'package:kumaanime/features/nchat/chat_info/pages/media_viewer_page.dart';
import 'package:kumaanime/features/nchat/media/reference.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kumaanime/core/app/runtimeDatas.dart';
import 'package:kumaanime/core/data/types.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatGallery.dart';
import 'package:kumaanime/core/ui/ui.dart';

List<NChatGalleryItem> _items(int n) => [
  for (var i = 0; i < n; i++)
    NChatGalleryItem(
      id: 'm$i',
      url: 'https://example.com/$i.jpg',
      senderId: i.isEven ? 'me' : 'them',
      senderName: i.isEven ? 'Rayhan' : 'Budi',
      createdAt: DateTime(2026, 9, 18, 10, i),
      canDelete: i.isEven,
    ),
];

Future<void> _pump(WidgetTester tester, Widget child) async {
  await tester.pumpWidget(
    MaterialApp(
      localizationsDelegates: const [
        AppLocalizations.delegate,
        ...GlobalMaterialLocalizations.delegates,
      ],
      supportedLocales: AppLocalizations.supportedLocales,
      home: child,
    ),
  );
  await tester.pump();
}

void main() {
  setUp(() {
    currentUserSettings = SettingsModal(darkMode: true, cardScale: 1.0);
    appTheme = AppColors.dark;
  });

  for (final reason in ['removed', 'cleared', 'switched']) {
    testWidgets('open gallery closes when $reason without a message event', (
      tester,
    ) async {
      final owners = StreamController<String?>();
      final rooms = StreamController<Conversation?>();
      addTearDown(owners.close);
      addTearDown(rooms.close);
      await _pump(tester, const Scaffold(body: Text('Original room')));
      final closed = NChatGalleryViewer.open(
        tester.element(find.text('Original room')),
        items: _items(2),
        initialIndex: 0,
        accessRevoked: galleryRevocations(
          uid: 'me',
          owners: owners.stream,
          rooms: rooms.stream,
          clearedAt: null,
        ),
      );
      await tester.pumpAndSettle();
      rooms.add(const Conversation(id: 'room', participants: ['me', 'them']));
      await tester.pump();
      expect(find.text('1 of 2'), findsOneWidget);
      if (reason == 'switched') {
        owners.add('other');
      } else {
        rooms.add(
          Conversation(
            id: 'room',
            participants: [if (reason != 'removed') 'me', 'them'],
            clearedAt: {if (reason == 'cleared') 'me': DateTime(2026)},
          ),
        );
      }
      await tester.pumpAndSettle();
      expect(find.byType(NChatGalleryViewer), findsNothing);
      expect(find.text('Original room'), findsOneWidget);
      await closed;
      expect(owners.hasListener, isFalse);
      expect(rooms.hasListener, isFalse);
    });
  }

  testWidgets('opens on the tapped image and reports an accurate position', (
    tester,
  ) async {
    await _pump(tester, NChatGalleryViewer(items: _items(5), initialIndex: 2));

    expect(tester.takeException(), isNull);
    expect(find.text('3 of 5'), findsOneWidget);
  });

  testWidgets('the gallery returns to the current media tile after swiping', (tester) async {
    final items = [
      for (final item in _items(2))
        NChatGalleryItem(id: item.id, url: item.url, heroTag: 'media:room:${item.id}'),
    ];
    await _pump(tester, NChatGalleryViewer(items: items, initialIndex: 0));
    final hero = find.descendant(of: find.byType(PageView), matching: find.byType(Hero));
    expect(tester.widget<Hero>(hero).tag, items.first.heroTag);
    await tester.drag(find.byType(PageView), const Offset(-500, 0));
    await tester.pumpAndSettle();
    expect(tester.widget<Hero>(hero).tag, items.last.heroTag);
    expect(tester.takeException(), isNull);
  });

  testWidgets('swiping left and right walks the whole chat gallery', (
    tester,
  ) async {
    await _pump(tester, NChatGalleryViewer(items: _items(4), initialIndex: 0));
    expect(find.text('1 of 4'), findsOneWidget);

    await tester.drag(find.byType(PageView), const Offset(-500, 0));
    await tester.pumpAndSettle();
    expect(find.text('2 of 4'), findsOneWidget);

    await tester.drag(find.byType(PageView), const Offset(-500, 0));
    await tester.pumpAndSettle();
    expect(find.text('3 of 4'), findsOneWidget);

    await tester.drag(find.byType(PageView), const Offset(500, 0));
    await tester.pumpAndSettle();
    expect(find.text('2 of 4'), findsOneWidget);
  });

  testWidgets('sender name and time follow the active image', (tester) async {
    await _pump(tester, NChatGalleryViewer(items: _items(3), initialIndex: 0));
    expect(find.textContaining('Rayhan'), findsOneWidget);

    await tester.drag(find.byType(PageView), const Offset(-500, 0));
    await tester.pumpAndSettle();
    expect(find.textContaining('Budi'), findsOneWidget);
    expect(find.textContaining('Rayhan'), findsNothing);
  });

  testWidgets('a single image hides the filmstrip', (tester) async {
    await _pump(tester, NChatGalleryViewer(items: _items(1), initialIndex: 0));
    expect(find.text('1 of 1'), findsOneWidget);
    expect(find.byType(ListView), findsNothing);
  });

  testWidgets('swiping down dismisses the viewer', (tester) async {
    await _pump(tester, const Scaffold(body: Text('Chat')));
    NChatGalleryViewer.open(
      tester.element(find.text('Chat')),
      items: _items(3),
      initialIndex: 1,
    );
    await tester.pumpAndSettle();
    expect(find.text('2 of 3'), findsOneWidget);

    await tester.drag(find.byType(PageView), const Offset(0, 320));
    await tester.pumpAndSettle();

    expect(
      find.text('2 of 3'),
      findsNothing,
      reason: 'swipe down should close the viewer',
    );
  });

  testWidgets(
    'zoomed photos pan without changing the active message or dismissing the viewer',
    (tester) async {
      await _pump(
        tester,
        NChatGalleryViewer(items: _items(3), initialIndex: 1),
      );
      final surface = find.byType(PageView);
      Future<void> doubleTap() async {
        final point = tester.getCenter(surface) + const Offset(120, 0);
        await tester.tapAt(point);
        await tester.pump(const Duration(milliseconds: 80));
        await tester.tapAt(point);
        await tester.pumpAndSettle();
      }

      await doubleTap();
      final photo = tester.widget<InteractiveViewer>(
        find.byType(InteractiveViewer).first,
      );
      expect(
        photo.transformationController!.value.getMaxScaleOnAxis(),
        greaterThan(1),
      );
      await tester.drag(surface, const Offset(-520, 0));
      await tester.pumpAndSettle();
      expect(find.text('2 of 3'), findsOneWidget);
      await tester.drag(surface, const Offset(0, 260));
      await tester.pumpAndSettle();
      expect(find.text('2 of 3'), findsOneWidget);
      await doubleTap();
      await tester.drag(surface, const Offset(-520, 0));
      await tester.pumpAndSettle();
      expect(find.text('3 of 3'), findsOneWidget);
    },
  );

  testWidgets('pinching then panning keeps the active image and route', (tester) async {
    await _pump(tester, NChatGalleryViewer(items: _items(3), initialIndex: 1));
    final surface = find.byType(PageView);
    final center = tester.getCenter(surface);
    final left = await tester.startGesture(center - const Offset(70, 0), pointer: 1);
    final right = await tester.startGesture(center + const Offset(70, 0), pointer: 2);
    for (var step = 0; step < 7; step++) {
      await left.moveBy(const Offset(-12, 0));
      await right.moveBy(const Offset(12, 0));
      await tester.pump();
    }
    await left.up();
    await right.up();
    await tester.pumpAndSettle();
    final transform = tester.widget<InteractiveViewer>(find.byType(InteractiveViewer)).transformationController!;
    expect(transform.value.getMaxScaleOnAxis(), greaterThan(1));
    final before = transform.value.getTranslation().x;
    await tester.timedDrag(surface, const Offset(-300, 0), const Duration(milliseconds: 320));
    await tester.pumpAndSettle();
    expect(transform.value.getTranslation().x, lessThan(before));
    expect(find.text('2 of 3'), findsOneWidget);
  });

  testWidgets('a cancelled downward pull restores the viewer and a quick pull dismisses it', (tester) async {
    await _pump(tester, const Scaffold(body: Text('Chat')));
    final closed = NChatGalleryViewer.open(tester.element(find.text('Chat')),
        items: _items(2), initialIndex: 0);
    await tester.pumpAndSettle();
    final surface = find.byType(PageView);
    final center = tester.getCenter(surface);
    final pull = await tester.startGesture(center);
    await pull.moveBy(const Offset(0, 60));
    await tester.pump();
    expect(tester.getCenter(surface).dy, greaterThan(center.dy));
    await pull.cancel();
    await tester.pumpAndSettle();
    expect(tester.getCenter(surface), center);
    final flick = await tester.startGesture(center);
    await flick.moveBy(const Offset(0, 225));
    await flick.up();
    await tester.pumpAndSettle();
    expect(find.byType(NChatGalleryViewer), findsNothing);
    await closed;
  });

  testWidgets('a tap hides and restores controls without activating a hidden action', (tester) async {
    var shared = false;
    await _pump(tester, NChatGalleryViewer(
      items: _items(2), initialIndex: 0, onShare: (_) => shared = true,
    ));
    final share = find.byTooltip('Share');
    final target = tester.getCenter(share);
    await tester.tapAt(tester.getCenter(find.byType(PageView)) + const Offset(120, 0));
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pumpAndSettle();
    expect(share.hitTestable(), findsNothing);
    await tester.tapAt(target);
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pumpAndSettle();
    expect(shared, isFalse);
    await tester.tap(share);
    expect(shared, isTrue);
  });

  testWidgets('favorites await persistence, follow selection and leave the viewer open', (tester) async {
    final write = Completer<void>();
    final favorites = <String>{};
    var saves = 0;
    await _pump(tester, NChatGalleryViewer(
      items: _items(3), initialIndex: 0,
      isFavorite: (item) => favorites.contains(item.id),
      onFavorite: (item) async {
        saves++;
        await write.future;
        favorites.add(item.id);
      },
    ));
    final add = find.byTooltip('Add to favorites');
    await tester.tap(add);
    await tester.pump();
    await tester.tap(add);
    expect(saves, 1);
    await tester.drag(find.byType(PageView), const Offset(-500, 0));
    await tester.pumpAndSettle();
    write.complete();
    await tester.pumpAndSettle();
    expect(favorites, {'m0'});
    expect(find.text('2 of 3'), findsOneWidget);
    expect(add, findsOneWidget);
    await tester.drag(find.byType(PageView), const Offset(500, 0));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Remove from favorites'), findsOneWidget);
  });

  for (final label in ['Reply', 'Forward', 'Shared media']) {
    testWidgets('$label targets the selected thumbnail and returns to the room', (tester) async {
      await _pump(tester, const Scaffold(body: Text('Chat')));
      String? result;
      final closed = NChatGalleryViewer.open(
        tester.element(find.text('Chat')),
        items: _items(3), initialIndex: 0,
        onReply: (item) => result = 'Reply:${item.id}',
        onForward: (item) => result = 'Forward:${item.id}',
        onViewAll: (item) => result = 'Shared media:${item.id}',
      );
      await tester.pumpAndSettle();
      await tester.tap(find.descendant(of: find.byType(ListView), matching: find.byType(InkWell)).last);
      await tester.pumpAndSettle();
      expect(find.text('3 of 3'), findsOneWidget);
      await tester.tap(find.byTooltip(label));
      await tester.pumpAndSettle();
      expect(result, '$label:m2');
      expect(find.byType(NChatGalleryViewer), findsNothing);
      await closed;
    });
  }

  testWidgets('delete is only offered and dispatched for an eligible image', (tester) async {
    await _pump(tester, const Scaffold(body: Text('Chat')));
    var deleted = '';
    final closed = NChatGalleryViewer.open(
      tester.element(find.text('Chat')),
      items: _items(2), initialIndex: 1,
      onInfo: (_) {}, onDelete: (item) => deleted = item.id,
    );
    await tester.pumpAndSettle();
    final menu = find.byTooltip(MaterialLocalizations.of(tester.element(find.byType(PageView))).showMenuTooltip);
    await tester.tap(menu);
    await tester.pumpAndSettle();
    expect(find.text('Media information'), findsOneWidget);
    expect(find.text('Delete'), findsNothing);
    await tester.tapAt(tester.getBottomLeft(find.byType(PageView)) + const Offset(20, -30));
    await tester.pumpAndSettle();
    await tester.drag(find.byType(PageView), const Offset(500, 0));
    await tester.pumpAndSettle();
    await tester.tap(menu);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    expect(deleted, 'm0');
    await closed;
  });

  testWidgets('rotation, large text and reduced motion retain tappable media actions', (tester) async {
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 568);
    final shared = <String>[];
    final photo = NChatGalleryItem(
      id: 'photo', url: 'https://example.com/photo.jpg',
      caption: 'Long caption ' * 60, senderName: 'Very long sender name ' * 4,
      createdAt: DateTime(2026, 9, 18), heroTag: 'photo',
    );
    await _pump(tester, Builder(builder: (context) => MediaQuery(
      data: MediaQuery.of(context).copyWith(disableAnimations: true,
          textScaler: const TextScaler.linear(2), padding: const EdgeInsets.symmetric(vertical: 24)),
      child: NChatGalleryViewer(
        items: [photo, ..._items(2)], initialIndex: 0, onShare: (item) => shared.add(item.id),
        onFavorite: (_) async {}, onReply: (_) {}, onForward: (_) {}, onViewAll: (_) {},
      ),
    )));
    await tester.pumpAndSettle();
    expect(find.text(photo.caption.trim()), findsOneWidget);
    expect(find.descendant(of: find.byType(PageView), matching: find.byType(Hero)), findsNothing);
    await tester.tap(find.byTooltip('Share'));
    tester.view.physicalSize = const Size(568, 320);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Share'));
    expect(shared, ['photo', 'photo']);
    expect(tester.takeException(), isNull);
  });

  testWidgets('an opaque attachment without a room never loads as a network photo', (tester) async {
    final url = mediaReference('a' * 32);
    await _pump(tester, NChatGalleryViewer(
      items: [NChatGalleryItem(id: 'attachment', url: url)], initialIndex: 0,
    ));
    final surface = find.byType(PageView);
    expect(find.text(AppLocalizations.of(tester.element(surface)).ncmMissing), findsOneWidget);
    expect(find.descendant(of: surface, matching: find.byType(Image)), findsNothing);
  });

  testWidgets('view once never resolves a download or exposes ordinary gallery actions and evicts pixels on close', (tester) async {
    final dir = Directory.systemTemp.createTempSync('nova-gallery-');
    addTearDown(() => dir.deleteSync(recursive: true));
    final file = File('${dir.path}/private.png')..writeAsBytesSync(img.encodePng(img.Image(width: 8, height: 8)));
    final provider = FileImage(file);
    await _pump(tester, const Scaffold(body: Text('Chat')));
    final context = tester.element(find.text('Chat'));
    await tester.runAsync(() => precacheImage(provider, context));
    final cache = PaintingBinding.instance.imageCache;
    expect(cache.containsKey(provider), isTrue);
    final closed = NChatGalleryViewer.open(
      context,
      items: [NChatGalleryItem(
        id: 'private', url: mediaReference('a' * 32), viewOnceFile: file,
        resolveDownload: () => throw StateError('private file requested a download'),
      ), ..._items(2)],
      initialIndex: 0,
      onShare: (_) => fail('cannot share private files'),
      onFavorite: (_) async => fail('cannot save private files'),
      onDownload: (_) => fail('cannot download private files'),
    );
    await tester.pumpAndSettle();
    expect(find.byType(ListView), findsNothing);
    expect(find.byTooltip('Share'), findsNothing);
    expect(find.byTooltip('Add to favorites'), findsNothing);
    expect(find.byTooltip(MaterialLocalizations.of(context).showMenuTooltip), findsNothing);
    expect(find.byWidgetPredicate((widget) => widget is Image && widget.image == provider), findsOneWidget);
    await tester.drag(find.byType(PageView), const Offset(0, 320));
    await tester.pumpAndSettle();
    await closed;
    expect(cache.containsKey(provider), isFalse);
  });
}
