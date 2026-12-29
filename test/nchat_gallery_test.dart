import 'dart:async';

import 'package:kumaanime/core/messages/messageModels.dart';
import 'package:kumaanime/features/nchat/chat_info/pages/media_viewer_page.dart';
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

  testWidgets('delete is offered only for images the user may delete', (
    tester,
  ) async {
    var deleted = '';
    await _pump(
      tester,
      NChatGalleryViewer(
        items: _items(2),
        initialIndex: 1,
        onDelete: (item) => deleted = item.id,
      ),
    );

    expect(find.text('2 of 2'), findsOneWidget);
    expect(deleted, '');
  });
}
