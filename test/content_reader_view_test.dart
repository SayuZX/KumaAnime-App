import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/content/content.dart';
import 'package:kumaanime/features/content/reader/controller.dart';
import 'package:kumaanime/features/content/reader/images.dart';
import 'package:kumaanime/features/content/reader/page_image.dart';
import 'package:kumaanime/features/content/reader/reading.dart';
import 'package:kumaanime/features/content/reader/viewport.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

Future<File> _illustration(WidgetTester tester) async {
  final root = await tester.runAsync(
    () => Directory.systemTemp.createTemp('nova-illustration-'),
  );
  addTearDown(() => root!.delete(recursive: true));
  final page = File('${root!.path}/page.png');
  await tester.runAsync(() async {
    final recorder = ui.PictureRecorder();
    ui.Canvas(recorder).drawColor(const Color(0xff5c6454), ui.BlendMode.src);
    final picture = recorder.endRecording();
    final image = await picture.toImage(120, 90);
    picture.dispose();
    final data = (await image.toByteData(format: ui.ImageByteFormat.png))!;
    image.dispose();
    await page.writeAsBytes(
      data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
    );
  });
  return page;
}

Future<void> _decodeVisiblePages(WidgetTester tester) async {
  // Drain the adjacent page too. Leaving its decode in a disposed FakeAsync
  // zone would hold the process-wide decoder slot for the next widget test.
  final pages = find.byType(PageImage, skipOffstage: false);
  final images = find.byType(RawImage, skipOffstage: false);
  await tester.pump(const Duration(milliseconds: 40));
  for (var frame = 0; frame < 100; frame++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );
    await tester.pump(const Duration(milliseconds: 32));
    if (images.evaluate().isNotEmpty &&
        images.evaluate().length == pages.evaluate().length) {
      await tester.pump();
      return;
    }
  }
  fail('Decoded ${images.evaluate().length} of ${pages.evaluate().length} mounted pages');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('a real local page decodes only the requested source area without network access', () async {
    final root = await Directory.systemTemp.createTemp('novaReader');
    addTearDown(() => root.delete(recursive: true));
    final page = File('${root.path}/page.png');
    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(recorder);
    canvas.drawColor(const ui.Color(0xff112233), ui.BlendMode.src);
    canvas.drawRect(
      const ui.Rect.fromLTRB(0, 2048, 48, 4096),
      ui.Paint()..color = const ui.Color(0xff446688),
    );
    final picture = recorder.endRecording();
    final source = await picture.toImage(48, 4096);
    picture.dispose();
    final data = (await source.toByteData(format: ui.ImageByteFormat.png))!;
    source.dispose();
    await page.writeAsBytes(
      data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
    );
    final image = (await ReaderImage.open(
      page.uri.toString(),
      local: true,
      crop: false,
      visible: () => true,
    ))!;
    const budget = ReaderBudget(low: true, quality: ReaderQuality.automatic);
    final tile = (await image.load(
      image.region.slice(3072, 256),
      48,
      budget,
      () => true,
    ))!;
    addTearDown(tile.dispose);
    expect(tile.width, 48);
    expect(tile.height, 256);
    expect((await tile.toByteData())!.getUint32(0), 0x446688ff);
  });
  for (final mode in [ReadingMode.horizontal, ReadingMode.webtoon]) {
    testWidgets('offline ${mode.name} keeps book text aligned with its illustration', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = mode == ReadingMode.horizontal
          ? const Size(812, 375)
          : const Size(375, 812);
      addTearDown(tester.view.reset);
      final page = await _illustration(tester);
      final text = 'Kupu-kupu terbang di atas pohon. ' * 6;
      final item = ContentItem.fromMap({'id': 'archive:book', 'kind': 'comic'});
      final unit = ContentUnit.fromMap({
        'id': 'story',
        'license': 'CC0',
        'downloadable': true,
        'pages': [page.uri.toString(), page.uri.toString()],
        'pageCaptions': [text, ''],
      });
      final reader = NovaReaderController(item: item, unit: unit, units: [unit])
        ..active = unit;
      reader.settings.mode = mode;
      addTearDown(reader.dispose);
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.build(mode.paged ? AppColors.light : AppColors.dark),
        localizationsDelegates: const [
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        home: MediaQuery(
          data: const MediaQueryData(
            textScaler: TextScaler.linear(1.5),
            disableAnimations: true,
          ),
          child: ReaderViewport(
            reader: reader,
            budget: const ReaderBudget(low: false, quality: ReaderQuality.automatic),
            urls: unit.pages,
            local: true,
            onChrome: () {},
            onBoundary: (_) {},
          ),
        ),
      ));
      await _decodeVisiblePages(tester);
      final first = find.byWidgetPredicate((w) => w is PageImage && w.index == 0);
      final caption = find.text(text, findRichText: true);
      expect(caption, findsOneWidget);
      expect(find.descendant(of: first, matching: find.byType(RawImage)), findsOneWidget);
      expect(tester.getTopLeft(caption).dy, greaterThanOrEqualTo(tester.getBottomLeft(first).dy));
      expect(reader.complete, isFalse);
      expect(reader.index, 0);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }
  testWidgets('long translated captions resume and page controls read to the end before leaving', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(812, 375);
    addTearDown(tester.view.reset);
    final page = await _illustration(tester);
    final unit = ContentUnit.fromMap({
      'id': 'story', 'pages': [page.uri.toString()],
      'pageCaptions': [List.generate(28, (n) => 'Panel $n').join('\n')],
    });
    final reader = NovaReaderController(
      item: ContentItem.fromMap({'id': 'archive:book', 'kind': 'manga'}),
      unit: unit,
      units: [unit],
    )
      ..active = unit
      ..fraction = .35;
    addTearDown(reader.dispose);
    final key = GlobalKey<ReaderViewportState>();
    final boundaries = <int>[];
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.build(AppColors.dark),
      localizationsDelegates: const [
        AppLocalizations.delegate,
        ...GlobalMaterialLocalizations.delegates,
      ],
      home: MediaQuery(
        data: const MediaQueryData(disableAnimations: true, textScaler: TextScaler.linear(1.5)),
        child: ReaderViewport(
          key: key,
          reader: reader,
          budget: const ReaderBudget(low: true, quality: ReaderQuality.automatic),
          urls: unit.pages,
          local: true,
          onChrome: () {},
          onBoundary: boundaries.add,
        ),
      ),
    ));
    await _decodeVisiblePages(tester);
    expect(find.byType(RawImage), findsOneWidget);
    final text = tester.widget<SingleChildScrollView>(find.byType(SingleChildScrollView)).controller!.position;
    expect(text.pixels, closeTo(.35 * text.maxScrollExtent, .1));
    expect(reader.complete, isFalse);
    key.currentState!.step(1);
    await tester.pump();
    expect(reader.fraction, greaterThan(.35));
    expect(boundaries, isEmpty);
    for (var i = 0; i < 12 && !reader.complete; i++) {
      key.currentState!.step(1);
      await tester.pump();
    }
    expect(reader.complete, isTrue);
    expect(boundaries, isEmpty);
    key.currentState!.step(1);
    expect(boundaries, [1]);
    key.currentState!.step(-1);
    await tester.pump();
    expect(reader.complete, isFalse);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('pinch and double tap zoom never advance a horizontal page', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(812, 375);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    final item = ContentItem.fromMap({'id': 'book', 'kind': 'comic'});
    final unit = ContentUnit.fromMap({
      'id': 'issue',
      'pages': ['file:///pages/1.jpg', 'file:///pages/2.jpg'],
    });
    final reader = NovaReaderController(item: item, unit: unit, units: [unit]);
    addTearDown(reader.dispose);
    final key = GlobalKey<ReaderViewportState>();
    final edges = <int>[];
    await tester.pumpWidget(MaterialApp(
      localizationsDelegates: const [
        AppLocalizations.delegate,
        ...GlobalMaterialLocalizations.delegates,
      ],
      home: ReaderViewport(
        key: key,
        reader: reader,
        budget: const ReaderBudget(low: false, quality: ReaderQuality.automatic),
        urls: unit.pages,
        local: true,
        onChrome: () => edges.add(0),
        onBoundary: edges.add,
      ),
    ));
    final left = await tester.startGesture(const Offset(310, 180), pointer: 1);
    final right = await tester.startGesture(const Offset(440, 180), pointer: 2);
    await right.moveBy(const Offset(90, 0));
    await tester.pump();
    await left.up();
    await right.up();
    expect(key.currentState!.resetZoom(), isTrue);
    await tester.pump();
    await tester.tapAt(const Offset(405, 174));
    await tester.pump(const Duration(milliseconds: 80));
    await tester.tapAt(const Offset(405, 174));
    await tester.pump();
    expect(key.currentState!.resetZoom(), isTrue);
    expect(edges, isEmpty);
    expect(tester.widget<PageView>(find.byType(PageView)).controller!.page, 0);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 50));
  });
  for (final mode in [ReadingMode.spread, ReadingMode.webtoon]) {
    testWidgets(
      'jump to a distant page of an offline ${mode.name} without loading the chapter',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(375, 812);
        addTearDown(tester.view.resetDevicePixelRatio);
        addTearDown(tester.view.resetPhysicalSize);
        final item = ContentItem.fromMap({'id': 'book', 'kind': 'manga'});
        final unit = ContentUnit.fromMap({
          'id': 'volume',
          'pages': [for (var i = 0; i < 601; i++) 'file:///pages/$i.jpg'],
        });
        final reader = NovaReaderController(
          item: item,
          unit: unit,
          units: [unit],
        );
        reader.settings.mode = mode;
        final key = GlobalKey<ReaderViewportState>();
        final edges = <int>[];
        await tester.pumpWidget(
          MaterialApp(
            localizationsDelegates: const [
              AppLocalizations.delegate,
              ...GlobalMaterialLocalizations.delegates,
            ],
            home: MediaQuery(
              data: const MediaQueryData(disableAnimations: true),
              child: ReaderViewport(
                key: key,
                reader: reader,
                budget: const ReaderBudget(
                  low: true,
                  quality: ReaderQuality.automatic,
                ),
                urls: unit.pages,
                local: true,
                onChrome: () => edges.add(0),
                onBoundary: edges.add,
              ),
            ),
          ),
        );
        List<int> pages() => tester
            .widgetList<PageImage>(find.byType(PageImage))
            .map((w) => w.index)
            .toList();
        expect(pages(), contains(0));
        if (mode == ReadingMode.spread) {
          final first = find.byWidgetPredicate(
            (w) => w is PageImage && w.index == 0,
          );
          final second = find.byWidgetPredicate(
            (w) => w is PageImage && w.index == 1,
          );
          expect(
            tester.getCenter(first).dx,
            greaterThan(tester.getCenter(second).dx),
          );
        }
        key.currentState!.jump(600);
        await tester.pump();
        expect(pages(), contains(600));
        expect(pages(), isNot(contains(0)));
        expect(pages().length, lessThan(5));
        key.currentState!.step(1);
        expect(edges, [1]);
        key.currentState!.step(-1);
        await tester.pump();
        expect(pages(), contains(mode == ReadingMode.spread ? 598 : 599));
        expect(
          reader.index,
          0,
          reason: 'A jump alone is not a successful image decode',
        );
        await tester.pumpWidget(const SizedBox.shrink());
        reader.dispose();
      },
    );
  }
}
