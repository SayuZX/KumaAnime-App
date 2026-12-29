import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kumaanime/core/app/runtimeDatas.dart';
import 'package:kumaanime/core/requests/animeRequestModels.dart';
import 'package:kumaanime/core/requests/request_catalog.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/content/browse/discovery.dart';
import 'package:kumaanime/features/content/content.dart';
import 'package:kumaanime/features/content/reader/page_image.dart';
import 'package:kumaanime/features/content/reader/reading.dart';
import 'package:kumaanime/features/requests/widgets/request_availability.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/requests/requestDetails.dart';
import 'package:material_ui/material_ui.dart';

class _Catalog extends ContentRepository {
  @override
  Future<ContentPage> search({
    String query = '',
    String kind = 'all',
    String sort = 'popular',
    int page = 1,
    ContentData filters = const {},
    Future<void>? abortTrigger,
    bool refresh = false,
  }) async => ContentPage(
    items: [
      ContentItem.fromMap({
        'kind': kind,
        'title': '$query · 2026',
        'id': 'book:$query',
      }),
    ],
    more: false,
  );

  @override
  Future<ContentItem> detail(
    String id, {
    bool refresh = false,
    Future<void>? abortTrigger,
  }) async => ContentItem.fromMap({
    'id': id,
    'kind': 'comic',
    'title': 'Senja di Taman',
    'year': 2026,
    'units': [
      {
        'id': 'one',
        'license': 'CC0',
        'pages': ['https://example.org/1.jpg'],
        'expiresAt': 1,
      },
    ],
  });
}

const _stage = String.fromEnvironment('CATALOG_CAPTURE');
const _request = ContentRequest(
  id: 'comic',
  requesterId: 'member',
  title: 'Senja di Taman',
  year: 2026,
  category: RequestCategory.comic,
  type: RequestContentType.comic,
  contentId: 'book:one',
  status: RequestStatus.completed,
  progress: 100,
);

void main() {
  for (final (width, height, scale, dark) in [
    (360, 800, 1.3, true),
    (412, 915, 1.0, false),
    (800, 360, 2.0, true),
  ]) {
    testWidgets(
      'discovery, comic access and page recovery at $width / $scale',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = Size(width.toDouble(), height.toDouble());
        addTearDown(tester.view.reset);
        final previous = appTheme;
        addTearDown(() => appTheme = previous);
        final theme = AppTheme.build(
          appTheme = dark ? AppColors.dark : AppColors.light,
        );
        final key = GlobalKey();
        final repo = _Catalog();
        addTearDown(repo.close);
        if (_stage.isNotEmpty) {
          await tester.runAsync(() async {
            for (final family in ['NotoSans', 'Inter']) {
              await (FontLoader(family)
                    ..addFont(
                      rootBundle.load('lib/assets/fonts/$family-Regular.ttf'),
                    )
                    ..addFont(
                      rootBundle.load('lib/assets/fonts/$family-Bold.ttf'),
                    ))
                  .load();
            }
            await (FontLoader('MaterialIcons')
                  ..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf')))
                .load();
          });
        }
        Future<void> show(Widget screen) async {
          await tester.pumpWidget(
            RepaintBoundary(
              key: key,
              child: MaterialApp(
                theme: theme,
                locale: const Locale('id'),
                debugShowCheckedModeBanner: false,
                localizationsDelegates: const [
                  AppLocalizations.delegate,
                  ...GlobalMaterialLocalizations.delegates,
                ],
                supportedLocales: AppLocalizations.supportedLocales,
                home: Builder(
                  builder: (context) => MediaQuery(
                    data: MediaQuery.of(context).copyWith(
                      disableAnimations: true,
                      textScaler: TextScaler.linear(scale),
                    ),
                    child: screen,
                  ),
                ),
              ),
            ),
          );
          await tester.pump(const Duration(milliseconds: 400));
          await tester.pump(const Duration(milliseconds: 400));
        }

        Future<void> capture(String name) async {
          if (_stage.isEmpty) return;
          await tester.runAsync(() async {
            final image =
                await (key.currentContext!.findRenderObject()
                        as RenderRepaintBoundary)
                    .toImage();
            final bytes = await image.toByteData(
              format: ui.ImageByteFormat.png,
            );
            image.dispose();
            final file = await File(
              'output/nova-rework/$_stage/catalog-$name-$width.png',
            ).create(recursive: true);
            await file.writeAsBytes(bytes!.buffer.asUint8List());
          });
        }

        await show(
          NovaContentPage(kind: 'anime', query: 'Pagi', repository: repo),
        );
        await show(
          NovaContentPage(kind: 'comic', query: 'Senja', repository: repo),
        );
        await capture('discovery');
        final query = tester
            .widget<EditableText>(find.byType(EditableText))
            .controller
            .text;
        await show(
          Scaffold(
            body: SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: Column(
                children: [
                  const RequestHeadline(request: _request),
                  RequestAvailability(
                    request: _request,
                    catalog: RequestCatalog(engine: repo),
                  ),
                ],
              ),
            ),
          ),
        );
        await capture('request');
        final metadata = find
            .text('Lihat detail katalog')
            .evaluate()
            .isNotEmpty;
        final source = await tester.runAsync(
          () => Directory.systemTemp.createTemp('nova-page-'),
        );
        final file = File('${source!.path}/chapter.png');
        addTearDown(() => source.delete(recursive: true));
        final seen = <int>[];
        Widget page(String url) => Scaffold(
          body: PageImage(
            url: url,
            local: true,
            index: 483,
            crop: false,
            budget: const ReaderBudget(
              low: true,
              quality: ReaderQuality.automatic,
            ),
            onVisible: seen.add,
          ),
        );
        await show(page(file.uri.toString()));
        Future<void> waitForRetry() async {
          for (
            var i = 0;
            i < 20 && find.text('Coba lagi halaman 484').evaluate().isEmpty;
            i++
          ) {
            await tester.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 5)),
            );
            await tester.pump();
          }
        }

        await waitForRetry();
        await capture('reader');
        expect(seen, isEmpty);
        expect(find.text('Coba lagi halaman 484'), findsOneWidget);
        await tester.runAsync(() async {
          final recorder = ui.PictureRecorder();
          final canvas = ui.Canvas(recorder);
          canvas.drawColor(const Color(0xffe4e1db), ui.BlendMode.src);
          for (var i = 0; i < 6; i++) {
            canvas.drawRect(
              Rect.fromLTWH(8, 8 + i * 128, 344, 120),
              ui.Paint()
                ..color = i.isEven
                    ? const Color(0xff3d4755)
                    : const Color(0xff766872),
            );
          }
          final picture = recorder.endRecording();
          final image = await picture.toImage(360, 776);
          picture.dispose();
          final png = (await image.toByteData(format: ui.ImageByteFormat.png))!;
          image.dispose();
          await file.writeAsBytes(
            png.buffer.asUint8List(png.offsetInBytes, png.lengthInBytes),
          );
        });
        await tester.tap(find.text('Coba lagi halaman 484'));
        await tester.pump();
        for (var i = 0; i < 20 && seen.isEmpty; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 5)),
          );
          await tester.pump();
        }
        await capture('recovered');
        expect(seen, contains(483));
        await show(page('${file.parent.uri}replaced.png'));
        await waitForRetry();
        await capture('replaced');
        expect(find.text('Coba lagi halaman 484'), findsOneWidget);
        expect(query, 'Senja');
        expect(metadata, isTrue);
      },
    );
  }
}
