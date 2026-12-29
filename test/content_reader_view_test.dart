import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:kumaanime/features/content/content.dart';
import 'package:kumaanime/features/content/reader/controller.dart';
import 'package:kumaanime/features/content/reader/images.dart';
import 'package:kumaanime/features/content/reader/page_image.dart';
import 'package:kumaanime/features/content/reader/reading.dart';
import 'package:kumaanime/features/content/reader/viewport.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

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
