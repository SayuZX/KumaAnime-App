import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter/services.dart' show FontLoader, rootBundle;
import 'package:flutter_test/flutter_test.dart';
import 'package:kumaanime/core/requests/animeRequestModels.dart';
import 'package:kumaanime/core/requests/request_catalog.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/requests/request_input.dart';
import 'package:kumaanime/features/requests/widgets/request_availability.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/requests/androidRequestFormPage.dart';
import 'package:material_ui/material_ui.dart';

class _Catalog extends RequestCatalog {
  final results = <String, Completer<List<RequestSuggestion>>>{};
  final details = Completer<RequestSuggestion>();
  final availability = <String, Completer<NovaMatch?>>{};

  @override
  Future<List<RequestSuggestion>> search(
    RequestCategory category,
    String query,
  ) => (results[query] ??= Completer()).future;

  @override
  Future<RequestSuggestion> enrich(RequestSuggestion item) => details.future;

  @override
  Future<NovaMatch?> available(
    ContentRequest request, {
    RequestSuggestion? selected,
  }) => (availability[request.title] ??= Completer()).future;
}

Widget _host(Widget child, {double scale = 1, bool dark = false}) =>
    MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: const Locale('en'),
      theme: AppTheme.build(dark ? AppColors.dark : AppColors.light),
      home: Builder(
        builder: (context) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            disableAnimations: true,
            textScaler: TextScaler.linear(scale),
          ),
          child: child,
        ),
      ),
    );

Finder _field(RequestInput input) => find.descendant(
  of: find.byKey(ValueKey(input)),
  matching: find.byType(TextFormField),
);

Future<void> _tap(WidgetTester tester, String label) async {
  final text = find.text(label);
  FocusManager.instance.primaryFocus?.unfocus();
  await tester.pumpAndSettle();
  await Scrollable.ensureVisible(tester.element(text), alignment: .5);
  await tester.pumpAndSettle();
  await tester.tap(text);
  await tester.pump();
}

void main() {
  testWidgets(
    'empty search shortcut prefills the reading form and starts lookup',
    (tester) async {
      final catalog = _Catalog();
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(360, 800);
      addTearDown(tester.view.reset);
      const capture = String.fromEnvironment('CATALOG_FORM_CAPTURE');
      await tester.runAsync(() async {
        await (FontLoader('NotoSans')
              ..addFont(
                rootBundle.load('lib/assets/fonts/NotoSans-Regular.ttf'),
              )
              ..addFont(rootBundle.load('lib/assets/fonts/NotoSans-Bold.ttf')))
            .load();
      });
      final boundary = GlobalKey();
      await tester.pumpWidget(
        RepaintBoundary(
          key: boundary,
          child: _host(
            AndroidRequestFormPage(
              initialTitle: ' Moonlight ',
              initialCategory: RequestCategory.manhwa,
              catalog: catalog,
            ),
            scale: 1.3,
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 550));
      expect(catalog.results.keys, ['Moonlight']);
      catalog.results['Moonlight']!.complete(const []);
      await tester.pump();
      if (capture.isNotEmpty) {
        await tester.runAsync(() async {
          final image =
              await (boundary.currentContext!.findRenderObject()
                      as RenderRepaintBoundary)
                  .toImage();
          final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
          image.dispose();
          final file = await File(
            'output/nova-rework/$capture/catalog-form-360.png',
          ).create(recursive: true);
          await file.writeAsBytes(bytes!.buffer.asUint8List());
        });
      }
      expect(find.text('Manhwa').hitTestable(), findsOneWidget);
      await _tap(tester, 'Details · Optional');
      expect(find.text('Chapters'), findsOneWidget);
      expect(find.text('Author'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'late suggestions cannot overwrite a new query, and manual edits win over delayed details',
    (tester) async {
      final catalog = _Catalog();
      await tester.pumpWidget(_host(AndroidRequestFormPage(catalog: catalog)));
      const old = RequestSuggestion(
        ContentRequest(id: '', requesterId: '', title: 'Spring'),
      );
      const next = RequestSuggestion(
        ContentRequest(
          id: '',
          requesterId: '',
          title: 'Summertime',
          year: 2025,
        ),
      );
      for (final text in ['Spr', 'Sum']) {
        await tester.enterText(_field(RequestInput.title), text);
        await tester.pump(const Duration(milliseconds: 550));
      }
      catalog.results['Sum']!.complete([next]);
      await tester.pump();
      catalog.results['Spr']!.complete([old]);
      await tester.pump();
      expect(find.text('Spring'), findsNothing);
      await _tap(tester, 'Summertime');
      await _tap(tester, 'Details · Optional');
      await tester.enterText(_field(RequestInput.creator), 'My correction');
      catalog.details.complete(
        const RequestSuggestion(
          ContentRequest(
            id: '',
            requesterId: '',
            title: 'Summertime',
            year: 2025,
            creator: 'Source',
            genre: 'Comedy',
            synopsis: 'Two friends reunite.',
          ),
        ),
      );
      await tester.pump();
      expect(find.text('My correction'), findsOneWidget);
      expect(find.text('Comedy'), findsOneWidget);
      expect(find.text('2025'), findsOneWidget);
      await tester.enterText(
        _field(RequestInput.reason),
        'Please add this show.',
      );
      await tester.enterText(_field(RequestInput.notes), 'Subtitles please.');
      await tester.enterText(_field(RequestInput.title), 'Another title');
      await tester.pump();
      expect(find.text('Comedy'), findsNothing);
      expect(find.text('2025'), findsNothing);
      expect(find.text('Two friends reunite.'), findsNothing);
      expect(find.text('Please add this show.'), findsOneWidget);
      expect(find.text('Subtitles please.'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'changing category discards stale enrichment but keeps the request reason',
    (tester) async {
      final catalog = _Catalog();
      await tester.pumpWidget(_host(AndroidRequestFormPage(catalog: catalog)));
      await tester.enterText(
        _field(RequestInput.reason),
        'Please add this title.',
      );
      await tester.enterText(_field(RequestInput.title), 'Rain');
      await tester.pump(const Duration(milliseconds: 520));
      catalog.results['Rain']!.complete([
        const RequestSuggestion(
          ContentRequest(
            id: '',
            requesterId: '',
            title: 'Rainfall',
            year: 2022,
          ),
        ),
      ]);
      await tester.pump();
      await _tap(tester, 'Rainfall');
      await _tap(tester, 'Movie');
      catalog.details.complete(
        const RequestSuggestion(
          ContentRequest(
            id: '',
            requesterId: '',
            title: 'Rainfall',
            synopsis: 'Wrong category',
          ),
        ),
      );
      await tester.pump();
      await _tap(tester, 'Details · Optional');
      expect(find.text('Duration (minutes)'), findsOneWidget);
      expect(find.text('Wrong category'), findsNothing);
      expect(find.text('2022'), findsNothing);
      expect(find.text('Please add this title.'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('manual entry checks the typed title, not a partial suggestion', (
    tester,
  ) async {
    final catalog = _Catalog();
    await tester.pumpWidget(_host(AndroidRequestFormPage(catalog: catalog)));
    await tester.enterText(_field(RequestInput.title), 'Summer');
    await tester.pump(const Duration(milliseconds: 510));
    catalog.results['Summer']!.complete([
      const RequestSuggestion(
        ContentRequest(id: '', requesterId: '', title: 'Summer Rain'),
      ),
    ]);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byType(RequestAvailability), findsNothing);
    await _tap(tester, 'Enter details manually');
    await tester.pump(const Duration(milliseconds: 400));
    expect(catalog.availability.keys, ['Summer']);
    expect(_field(RequestInput.altTitle), findsOneWidget);
    await tester.enterText(_field(RequestInput.title), 'S');
    await tester.pump();
    catalog.availability['Summer']!.complete(null);
    await tester.pump();
    expect(find.byType(RequestAvailability), findsNothing);
    expect(find.textContaining('No exact match'), findsNothing);
  });

  testWidgets(
    'offline catalog leaves the manual form usable and focuses invalid fields',
    (tester) async {
      final catalog = _Catalog();
      await tester.pumpWidget(
        _host(
          AndroidRequestFormPage(
            initialCategory: RequestCategory.series,
            catalog: catalog,
          ),
        ),
      );
      await tester.enterText(_field(RequestInput.title), 'A new series');
      await tester.pump(const Duration(milliseconds: 510));
      catalog.results['A new series']!.completeError(
        TimeoutException('Offline'),
      );
      await tester.pump();
      expect(find.textContaining('Search unavailable'), findsOneWidget);
      await _tap(tester, 'Details · Optional');
      expect(find.text('Creator'), findsOneWidget);
      await tester.enterText(_field(RequestInput.year), '1800');
      await tester.enterText(_field(RequestInput.reason), 'short');
      await _tap(tester, 'Details · Optional');
      expect(_field(RequestInput.year), findsNothing);
      await _tap(tester, 'Send request');
      await tester.pumpAndSettle();
      expect(find.text('Invalid year'), findsOneWidget);
      expect(
        tester
            .widget<TextFormField>(_field(RequestInput.reason))
            .controller!
            .text,
        'short',
      );
      expect(find.textContaining('10–1,000'), findsOneWidget);
      final field = tester.widget<TextFormField>(_field(RequestInput.year));
      expect(field.controller!.text, '1800');
      expect(
        tester
            .widget<EditableText>(
              find.descendant(
                of: _field(RequestInput.year),
                matching: find.byType(EditableText),
              ),
            )
            .focusNode
            .hasFocus,
        isTrue,
      );
    },
  );

  testWidgets(
    'prefills all editable music fields in narrow portrait and landscape',
    (tester) async {
      const request = ContentRequest(
        id: 'track',
        requesterId: 'a',
        title: 'An evening at the lake',
        category: RequestCategory.music,
        type: RequestContentType.music,
        count: 162,
        year: 2024,
        creator: 'Ensemble',
        genre: 'Classical',
        priority: RequestPriority.high,
        reason: 'Please add this concert.',
        notes: 'Original version',
        synopsis: 'Studio premiere',
      );
      addTearDown(() => tester.binding.setSurfaceSize(null));
      for (final size in [const Size(375, 740), const Size(812, 375)]) {
        await tester.binding.setSurfaceSize(size);
        await tester.pumpWidget(
          _host(
            AndroidRequestFormPage(request: request, catalog: _Catalog()),
            scale: 2,
            dark: size.width > size.height,
          ),
        );
        await tester.pump();
        expect(find.text('Artist'), findsOneWidget);
        expect(find.text('Duration (seconds)'), findsOneWidget);
        for (final value in [
          '162',
          '2024',
          'Ensemble',
          'Classical',
          request.notes,
          request.reason,
        ]) {
          expect(find.text(value), findsOneWidget);
        }
        expect(
          tester
              .widget<FluentChip>(
                find.ancestor(
                  of: find.text('High'),
                  matching: find.byType(FluentChip),
                ),
              )
              .selected,
          isTrue,
        );
        expect(find.text('Save changes'), findsOneWidget);
        expect(tester.takeException(), isNull);
      }
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'only completed requests expose a valid admin link; late checks cannot replace a newer title',
    (tester) async {
      final catalog = _Catalog();
      Future<void> show(String title, RequestStatus status, String url) async {
        await tester.pumpWidget(
          _host(
            Scaffold(
              body: RequestAvailability(
                catalog: catalog,
                request: ContentRequest(
                  id: '1',
                  requesterId: 'a',
                  title: title,
                  status: status,
                  contentUrl: url,
                ),
              ),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 400));
      }

      await show('First', RequestStatus.processing, 'https://example.org');
      expect(find.textContaining('Open link'), findsNothing);
      await show('Second', RequestStatus.completed, 'http://example.org');
      expect(find.textContaining('Open link'), findsNothing);
      await show('Second', RequestStatus.completed, 'https://example.org/path');
      expect(find.textContaining('Open link · example.org'), findsOneWidget);
      catalog.availability['Second']!.complete(null);
      await tester.pump();
      catalog.availability['First']!.completeError(TimeoutException('stale'));
      await tester.pump();
      expect(find.textContaining('No exact match'), findsOneWidget);
      expect(find.textContaining('Could not check'), findsNothing);
    },
  );
}
