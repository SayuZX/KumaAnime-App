import 'package:flutter_test/flutter_test.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/content/content.dart';
import 'package:kumaanime/features/nova_together/presentation/watch_together/together_catalog.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

class _Catalog extends ContentRepository {
  final _series = ContentItem.fromMap({
    'id': 'studio:series',
    'kind': 'series',
    'title': 'Pilot',
    'provider': 'studio',
    'collections': ['asian-drama'],
    'playable': true,
    'trailer': 'https://example.org/external',
    'units': [
      {'id': '1:1', 'season': 1, 'number': 1, 'title': 'First'},
      {'id': '1:2', 'season': 1, 'number': 2, 'title': 'Blocked', 'drm': true},
      {'id': '2:1', 'season': 2, 'number': 1, 'title': 'Next'},
      {
        'id': '2:2',
        'season': 2,
        'number': 2,
        'title': 'Future',
        'release': '2099-01-01',
      },
    ],
  });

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
        'id': 'studio:comic',
        'kind': 'manga',
        'title': 'Comic',
      }),
      _series,
    ],
    more: false,
  );

  @override
  Future<ContentItem> detail(
    String id, {
    bool refresh = false,
    Future<void>? abortTrigger,
  }) async => _series;
}

void main() {
  for (final size in [const Size(375, 730), const Size(760, 330)]) {
    testWidgets(
      'catalog excludes nonvideo, protected and unreleased media at $size',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = size;
        addTearDown(tester.view.reset);
        final catalog = _Catalog();
        addTearDown(catalog.close);
        TogetherChoice? chosen;
        await tester.pumpWidget(
          MaterialApp(
            locale: const Locale('id'),
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: const [
              AppLocalizations.delegate,
              ...GlobalMaterialLocalizations.delegates,
            ],
            theme: AppTheme.build(AppColors.dark),
            home: Scaffold(
              body: SafeArea(
                child: MediaQuery(
                  data: MediaQueryData(
                    size: size,
                    textScaler: const TextScaler.linear(1.35),
                    disableAnimations: true,
                  ),
                  child: TogetherCatalog(
                    repository: catalog,
                    onSelect: (value) => chosen = value,
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Comic'), findsNothing);
        await tester.tap(find.text('Pilot'));
        await tester.pumpAndSettle();
        expect(find.textContaining('Blocked'), findsNothing);
        expect(find.textContaining('Future'), findsNothing);
        expect(find.textContaining('external'), findsNothing);
        final next = find.textContaining('Next');
        await tester.ensureVisible(next);
        await tester.tap(next);
        await tester.pump();
        expect(chosen, (
          contentId: 'studio:series',
          unitId: '2:1',
          title: 'Pilot',
        ));
      },
    );
  }
}
