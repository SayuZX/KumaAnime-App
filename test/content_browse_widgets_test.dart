import 'package:flutter_test/flutter_test.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/content/browse/categories.dart';
import 'package:kumaanime/features/content/browse/filters.dart';
import 'package:kumaanime/features/content/content.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

Widget host(Widget child) => MaterialApp(
  localizationsDelegates: const [
    AppLocalizations.delegate,
    ...GlobalMaterialLocalizations.delegates,
  ],
  supportedLocales: AppLocalizations.supportedLocales,
  locale: const Locale('id'),
  theme: ThemeData.dark(),
  home: Scaffold(
    body: MediaQuery(
      data: const MediaQueryData(
        disableAnimations: true,
        textScaler: TextScaler.linear(1.35),
      ),
      child: child,
    ),
  ),
);

void main() {
  testWidgets(
    'a compact category menu reaches author search without horizontal swiping',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(375, 812));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      String? selected;
      await tester.pumpWidget(
        host(CategoryPicker(selected: 'anime', onSelect: (s) => selected = s)),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Jelajahi kategori'));
      await tester.pumpAndSettle();
      final author = find.text('Penulis').last;
      await tester.ensureVisible(author);
      await tester.pumpAndSettle();
      await tester.tap(author);
      await tester.pumpAndSettle();
      expect(selected, 'author');
    },
  );

  testWidgets(
    'applying multi-genre filters preserves selected fields and validates years',
    (tester) async {
      ContentData? answer;
      await tester.pumpWidget(
        host(
          Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                answer = await AppBottomSheet.show<ContentData>(
                  context,
                  scrollable: false,
                  child: NovaContentFilter(
                    filters: const {
                      'country': 'JP',
                      'genres': ['History'],
                    },
                    items: [
                      ContentItem.fromMap({
                        'id': 'a:1',
                        'kind': 'anime',
                        'title': 'A',
                        'genres': ['Drama', 'History'],
                      }),
                    ],
                  ),
                );
              },
              child: const Text('Filter'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Filter'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Drama'));
      await tester.pumpAndSettle();
      final year = find.widgetWithText(TextFormField, 'Tahun rilis');
      await tester.ensureVisible(year);
      await tester.enterText(year, '180');
      await tester.tap(find.text('Lihat hasil'));
      await tester.pumpAndSettle();
      expect(find.text('Masukkan tahun antara 1800 dan 2199.'), findsOneWidget);
      await tester.enterText(year, '2021');
      await tester.tap(find.text('Lihat hasil'));
      await tester.pumpAndSettle();
      expect(answer, {
        'country': 'JP',
        'year': 2021,
        'genres': ['History', 'Drama'],
      });
    },
  );
}
