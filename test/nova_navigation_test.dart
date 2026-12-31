import 'package:flutter_test/flutter_test.dart';
import 'package:kumaanime/core/app/runtimeDatas.dart';
import 'package:kumaanime/core/data/types.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/content/browse/browse.dart';
import 'package:kumaanime/features/content/browse/discovery_labels.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/home/explore_sheet.dart';
import 'package:material_ui/material_ui.dart';

import 'nova_capture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(loadNovaFonts);
  final original = currentUserSettings;
  setUp(() => currentUserSettings = SettingsModal(reduceMotion: true));
  tearDown(() => currentUserSettings = original);

  Widget host(
    Widget screen, {
    required AppColors colors,
    String language = 'en',
    double scale = 1,
  }) => MaterialApp(
    theme: AppTheme.build(colors),
    debugShowCheckedModeBanner: false,
    locale: Locale(language),
    supportedLocales: AppLocalizations.supportedLocales,
    localizationsDelegates: const [
      AppLocalizations.delegate,
      ...GlobalMaterialLocalizations.delegates,
    ],
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(
        context,
      ).copyWith(disableAnimations: true, textScaler: TextScaler.linear(scale)),
      child: child!,
    ),
    home: screen,
  );

  for (final (width, height, night, language, scale) in const [
    (320, 640, false, 'id', 2.0),
    (360, 800, true, 'en', 1.0),
    (393, 852, true, 'en', 1.0),
    (412, 915, false, 'id', 1.3),
    (430, 932, false, 'en', 1.0),
    (800, 1120, true, 'id', 1.5),
    (844, 390, true, 'en', 1.3),
  ]) {
    testWidgets(
      'Explore: scoped search, IME, dismiss and guest access at $width',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = Size(width.toDouble(), height.toDouble());
        tester.view.viewPadding = const FakeViewPadding(bottom: 24);
        tester.view.padding = tester.view.viewPadding;
        addTearDown(tester.view.reset);
        final loc = lookupAppLocalizations(Locale(language));
        final colors = width == 412
            ? AppColors.create(
                brightness: Brightness.light,
                accent: const Color(0xff994a75),
              )
            : night
            ? AppColors.dark
            : AppColors.light;
        Widget? result;
        final start = Builder(
          builder: (context) => AppIconButton(
            icon: AppIcons.layers01,
            tooltip: loc.cbDiscover,
            onPressed: () async =>
                result = await NovaExploreSheet.show(context),
          ),
        );
        await tester.pumpWidget(
          host(
            Scaffold(body: Center(child: start)),
            colors: colors,
            language: language,
            scale: scale,
          ),
        );
        Future<void> open() async {
          await tester.tap(find.byTooltip(loc.cbDiscover));
          await tester.pumpAndSettle();
          expect(find.text(loc.nvAdmin), findsNothing);
          expect(find.text(loc.nvComics), findsOneWidget);
          expect(find.text(loc.nvWebcomics), findsOneWidget);
          expect(find.byType(TextField), findsOneWidget);
        }

        await open();
        await captureNova(tester, '04-explore-$width');
        expect(find.text(loc.dramaTitle), findsOneWidget);
        await tester.enterText(find.byType(TextField), '  Solar  ');
        final keyboard = height < 500 ? 176.0 : 260.0;
        tester.view.viewInsets = FakeViewPadding(bottom: keyboard);
        tester.view.padding = const FakeViewPadding();
        await tester.pumpAndSettle();
        expect(
          tester.getBottomLeft(find.byType(TextField)).dy,
          lessThanOrEqualTo(height - keyboard),
        );
        if (width == 320) await captureNova(tester, '04-explore-keyboard-320');
        await tester.testTextInput.receiveAction(TextInputAction.search);
        await tester.pumpAndSettle();
        expect((result as NovaContentPage).query, 'Solar');
        expect((result as NovaContentPage).kind, 'all');
        tester.view.resetViewInsets();
        tester.view.padding = tester.view.viewPadding;
        await tester.pumpAndSettle();
        await open();
        await tester.enterText(find.byType(TextField), '  Atlas ');
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text(loc.nvComics));
        await tester.pumpAndSettle();
        await tester.tap(find.text(loc.nvComics));
        await tester.pumpAndSettle();
        expect((result as NovaContentPage).kind, 'manga');
        expect((result as NovaContentPage).query, 'Atlas');
        await open();
        await tester.ensureVisible(find.text(loc.dramaTitle));
        await tester.pumpAndSettle();
        await tester.tap(find.text(loc.dramaTitle));
        await tester.pumpAndSettle();
        expect((result as NovaContentPage).kind, 'series');
        expect((result as NovaContentPage).filters, {'collection': 'asian-drama'});
        await open();
        await tester.ensureVisible(find.text(loc.nvAiring));
        await tester.pumpAndSettle();
        await tester.tap(find.text(loc.nvAiring));
        await tester.pumpAndSettle();
        expect((result as NovaContentPage).sort, 'schedule');
        expect((result as NovaContentPage).kind, 'anime');
        await open();
        await tester.flingFrom(
          tester.getRect(find.byType(BottomSheet)).topCenter +
              const Offset(0, 8),
          Offset(0, height * .8),
          1600,
        );
        await tester.pumpAndSettle();
        expect(find.byType(NovaExploreSheet), findsNothing);
        expect(result, isNull);
      },
    );
  }

  testWidgets(
    'the overflow menu reveals a remote profile tab without moving the outer scroll',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 640);
      addTearDown(tester.view.reset);
      const names = [
        'Overview',
        'Board',
        'Wishlist',
        'Mutual friends',
        'Mutual communities',
        'Shared media',
      ];
      final selected = ValueNotifier(names.first);
      final scroll = ScrollController(initialScrollOffset: 340);
      addTearDown(scroll.dispose);
      addTearDown(selected.dispose);
      await tester.pumpWidget(
        host(
          Scaffold(
            body: ListView(
              controller: scroll,
              children: [
                const SizedBox(height: 600),
                ValueListenableBuilder<String>(
                  valueListenable: selected,
                  builder: (_, value, _) => NovaTabBar<String>(
                    values: names,
                    selected: value,
                    labelOf: (name) => name,
                    onChanged: (item) => selected.value = item,
                  ),
                ),
                const SizedBox(height: 800),
              ],
            ),
          ),
          colors: AppColors.dark,
          scale: 1.5,
        ),
      );
      await tester.pumpAndSettle();
      final offset = scroll.offset;
      await tester.tap(find.byType(PopupMenuButton<int>));
      await tester.pumpAndSettle();
      final last = find.widgetWithText(CheckedPopupMenuItem<int>, names.last);
      await tester.ensureVisible(last);
      await tester.pumpAndSettle();
      await tester.tap(last);
      await tester.pumpAndSettle();
      expect(selected.value, names.last);
      expect(find.text(names.last).hitTestable(), findsOneWidget);
      expect(scroll.offset, offset);
      selected.value = names.first;
      await tester.pumpAndSettle();
      expect(find.text(names.first).hitTestable(), findsOneWidget);
      expect(tester.binding.transientCallbackCount, 0);
    },
  );

  testWidgets(
    'short and tall players, dock, system inset and keyboard are counted exactly once',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(360, 800);
      tester.view.padding = const FakeViewPadding(bottom: 28);
      tester.view.viewPadding = tester.view.padding;
      addTearDown(tester.view.reset);
      const items = [
        NovaGlassNavItem(icon: AppIcons.home01, label: 'Home'),
        NovaGlassNavItem(icon: NovaIcons.music, label: 'Music'),
      ];
      double? clearance;
      for (final h in <double?>[null, 68, 0, 104]) {
        await tester.pumpWidget(
          host(
            NovaScaffold(
              body: Builder(
                builder: (context) {
                  clearance = NovaResponsive.shellBottomClearance(context);
                  return ListView(
                    padding: EdgeInsets.only(bottom: clearance!),
                    children: const [SizedBox(height: 980), Text('Last title')],
                  );
                },
              ),
              navigation: NovaGlassNavigationBar(
                items: items,
                index: 0,
                onSelect: (_) => fail('Unexpected selection'),
              ),
              player: h == null
                  ? null
                  : h == 0
                  ? const SizedBox.shrink()
                  : SizedBox(
                      height: h,
                      child: const Align(
                        alignment: Alignment.topCenter,
                        child: Text('Playing'),
                      ),
                    ),
            ),
            colors: AppColors.dark,
          ),
        );
        await tester.pumpAndSettle();
        await tester.drag(find.byType(ListView), const Offset(0, -620));
        await tester.pumpAndSettle();
        final overlay = h == null || h == 0
            ? find.byType(NovaGlassSurface)
            : find.text('Playing');
        final top = tester.getTopLeft(overlay).dy;
        expect(
          top - tester.getBottomLeft(find.text('Last title')).dy,
          closeTo(AppSpacing.lg, .1),
        );
        expect(clearance, closeTo(800 - top + AppSpacing.lg, .1));
      }
      tester.view.viewInsets = const FakeViewPadding(bottom: 300);
      tester.view.padding = const FakeViewPadding();
      await tester.pumpAndSettle();
      expect(find.byType(NovaGlassSurface), findsNothing);
      expect(find.text('Playing'), findsNothing);
      expect(clearance, AppSpacing.lg);
    },
  );
}
