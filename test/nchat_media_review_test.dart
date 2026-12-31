import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as image;
import 'package:kumaanime/core/app/runtimeDatas.dart';
import 'package:kumaanime/core/data/types.dart';
import 'package:kumaanime/core/messages/mediaUploadService.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/nchat/chat_room/widgets/media/media_review.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

import 'nova_capture.dart';

void main() {
  late Directory root;
  late List<MediaSelection> photos;
  late MediaReview? result;

  setUp(() {
    currentUserSettings = SettingsModal(darkMode: true, cardScale: 1.0);
    appTheme = AppColors.dark;
    root = Directory.systemTemp.createTempSync('nchat-review-widget-');
    final bytes = image.encodePng(image.Image(width: 24, height: 32));
    photos = [
      for (var i = 0; i < 3; i++)
        (
          path: (File('${root.path}/$i.png')..writeAsBytesSync(bytes)).path,
          kind: ChatMediaKind.image,
        ),
    ];
    result = null;
  });

  tearDown(() => root.deleteSync(recursive: true));

  Future<void> review(WidgetTester tester, int count) async {
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('en'),
        theme: AppTheme.build(appTheme),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: const [
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () async {
                result = await Navigator.of(context).push<MediaReview>(
                  MaterialPageRoute(
                    builder: (_) => NChatAttachmentPreview(
                      items: photos.take(count).toList(),
                      caption: 'private draft',
                      room: 'room',
                    ),
                  ),
                );
              },
              child: const Text('review'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('review'));
    await tester.pumpAndSettle();
  }

  testWidgets(
    'compact review keeps the editor and send action reachable after rotation',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(375, 812);
      addTearDown(tester.view.reset);
      await tester.runAsync(loadNovaFonts);
      await review(tester, 3);
      await captureNova(tester, 'attachment-portrait');
      tester.view.physicalSize = const Size(812, 375);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.byTooltip('Send 3').hitTestable(), findsOneWidget);
      await captureNova(tester, 'attachment-landscape');
      await tester.tap(find.byTooltip('Send 3'));
      await tester.pumpAndSettle();
      expect(result?.items, photos);
    },
  );

  testWidgets(
    'view once hides the caption, restores it when cleared, and does not submit it',
    (tester) async {
      await review(tester, 1);
      await tester.tap(find.byTooltip('View once'));
      await tester.pumpAndSettle();
      expect(find.byType(TextField), findsNothing);
      expect(find.text('private draft'), findsNothing);
      await tester.tap(find.byTooltip('View once'));
      await tester.pumpAndSettle();
      expect(find.text('private draft'), findsOneWidget);
      await tester.tap(find.byTooltip('View once'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Send 1'));
      await tester.pumpAndSettle();
      expect(result?.viewOnce, isTrue);
      expect(result?.caption, isEmpty);
      expect(result?.items.single, photos.first);
    },
  );

  testWidgets(
    'long-press dragging the first thumbnail moves it to the end of the sent album',
    (tester) async {
      await review(tester, 3);
      final handles = find.byType(ReorderableDelayedDragStartListener);
      final start = tester.getCenter(handles.first);
      final end = tester.getCenter(handles.last) + const Offset(12, 0);
      final gesture = await tester.startGesture(start);
      await tester.pump(const Duration(milliseconds: 650));
      // Cross each insertion threshold instead of jumping over the final gap.
      for (var step = 1; step <= 12; step++) {
        await gesture.moveTo(Offset.lerp(start, end, step / 12)!);
        await tester.pump(const Duration(milliseconds: 16));
      }
      await tester.pump(const Duration(milliseconds: 300));
      await gesture.up();
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Send 3'));
      await tester.pumpAndSettle();
      expect(result?.items, [photos[1], photos[2], photos[0]]);
    },
  );

  testWidgets('moving the selected photo keeps it selected through deletion', (
    tester,
  ) async {
    await review(tester, 3);
    expect(find.byTooltip('View once'), findsNothing);
    await tester.tap(find.byTooltip('Move right'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Move right'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Delete'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Move left'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Send 2'));
    await tester.pumpAndSettle();
    expect(result?.viewOnce, isFalse);
    expect(result?.items, [photos[2], photos[1]]);
    expect(result?.caption, 'private draft');
    expect(File(photos.first.path).existsSync(), isTrue);
  });
}
