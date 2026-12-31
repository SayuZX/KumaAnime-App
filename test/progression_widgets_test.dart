import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kumaanime/core/app/runtimeDatas.dart';
import 'package:kumaanime/core/data/types.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/badges/badges.dart';
import 'package:kumaanime/features/progression/achievement_center.dart';
import 'package:kumaanime/features/progression/achievement_detail.dart';
import 'package:kumaanime/features/progression/progress_text.dart';
import 'package:kumaanime/features/progression/progression.dart';
import 'package:kumaanime/features/progression/showcase.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

import 'fixtures/progression_fixture.dart';

void main() {
  const capture = bool.fromEnvironment('NOVA_ACHIEVEMENT_CAPTURE');
  for (final (size, scale, dark, locale) in [
    (const Size(412, 915), 1.0, true, 'en'),
    (const Size(375, 812), 2.0, false, 'id'),
    (const Size(812, 375), 1.3, true, 'id'),
    (const Size(1024, 768), 1.0, false, 'en'),
  ]) {
    testWidgets(
      'progress navigation, rank and achievement states at $size / $scale',
      (tester) async {
        final oldTheme = appTheme;
        final oldSettings = currentUserSettings;
        final repo = TestProgressRepository();
        addTearDown(() async {
          appTheme = oldTheme;
          currentUserSettings = oldSettings;
          tester.view.reset();
          await repo.updates.close();
        });
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = size;
        currentUserSettings = SettingsModal(darkMode: dark, reduceMotion: true);
        appTheme = dark ? AppColors.dark : AppColors.light;
        final boundary = GlobalKey();
        final loc = lookupAppLocalizations(Locale(locale));
        if (capture) {
          await tester.runAsync(() async {
            await BadgeRegistry.instance.load();
            await (FontLoader('NotoSans')
                  ..addFont(
                    rootBundle.load('lib/assets/fonts/NotoSans-Regular.ttf'),
                  )
                  ..addFont(
                    rootBundle.load('lib/assets/fonts/NotoSans-Bold.ttf'),
                  ))
                .load();
            await (FontLoader('Inter')
                  ..addFont(rootBundle.load('lib/assets/fonts/Inter-Bold.ttf')))
                .load();
          });
        }
        Future<void> render(Widget child) async {
          await tester.pumpWidget(
            RepaintBoundary(
              key: boundary,
              child: MaterialApp(
                debugShowCheckedModeBanner: false,
                theme: AppTheme.build(appTheme),
                locale: Locale(locale),
                supportedLocales: AppLocalizations.supportedLocales,
                localizationsDelegates: const [
                  AppLocalizations.delegate,
                  ...GlobalMaterialLocalizations.delegates,
                ],
                builder: (context, child) => MediaQuery(
                  data: MediaQuery.of(context).copyWith(
                    textScaler: TextScaler.linear(scale),
                    disableAnimations: true,
                  ),
                  child: child!,
                ),
                home: child,
              ),
            ),
          );
          await tester.pumpAndSettle();
        }

        Future<void> save(String key) async {
          if (!capture) return;
          final context = tester.element(find.byType(MaterialApp));
          final artwork = tester.widgetList<Image>(find.byType(Image))
              .map((image) => image.image).whereType<ExactAssetImage>().toSet();
          await tester.runAsync(() => Future.wait([
            for (final image in artwork) precacheImage(image, context),
          ]));
          await tester.pumpAndSettle();
          await tester.runAsync(() async {
            final render =
                boundary.currentContext!.findRenderObject()
                    as RenderRepaintBoundary;
            final image = await render.toImage();
            final png = await image.toByteData(format: ui.ImageByteFormat.png);
            final file = File(
              'build/qa35/progression/after/$key-${size.width.toInt()}-$locale.png',
            );
            await file.parent.create(recursive: true);
            await file.writeAsBytes(png!.buffer.asUint8List());
            image.dispose();
          });
        }

        await render(
          ProgressWorkspace(repository: repo, section: ProgressSection.rank),
        );
        expect(
          find.descendant(
            of: find.byType(RankSummary),
            matching: find.text(NovaRank.gold.label(loc)),
          ),
          findsOneWidget,
        );
        expect(find.text(loc.toLevel(190, 6)), findsOneWidget);
        await save('center');
        final tab = find.text(loc.novaRankAchievements);
        await tester.ensureVisible(tab);
        await tester.pumpAndSettle();
        await tester.tap(tab);
        await tester.pumpAndSettle();
        final state = ProgressState(repo.data);
        expect(find.text(state.achievement('start')!.title(loc)), findsWidgets);
        await save('showcase');
        Widget scroll(Widget child) => Scaffold(
          backgroundColor: appTheme.background,
          body: SingleChildScrollView(
            padding: AppSpacing.cardInsets,
            child: child,
          ),
        );
        await render(
          scroll(
            AchievementComparison(
              peer: ProgressState(
                progressData(uid: 'other', pinned: ['movie']),
              ),
              mine: state,
              name: 'Kirana Putri',
            ),
          ),
        );
        expect(find.text(loc.rankingYou), findsOneWidget);
        expect(find.textContaining('${loc.rankingYou} ·'), findsOneWidget);
        expect(
          find.text(state.achievement('movie')!.title(loc)),
          findsOneWidget,
        );
        await save('compare');
        await render(
          scroll(
            Wrap(
              spacing: AppSpacing.lg,
              runSpacing: AppSpacing.lg,
              children: [
                for (final rank in NovaRank.values)
                  NovaRankBadge(rank: rank.index, size: ProgressArt.profile),
                for (final item in state.achievements)
                  AchievementArt(
                    item: item,
                    label: item.title(loc),
                    size: ProgressArt.profile,
                  ),
              ],
            ),
          ),
        );
        expect(
          tester.widgetList<NovaBadge>(find.byType(NovaBadge)).map((art) => art.id),
          containsAll([...BadgeRegistry.rankIds, 'nova_episode_explorer', 'nova_first_light']),
        );
        expect(find.byType(ColorFiltered), findsNWidgets(3));
        await save('art');
        final controller = ProgressionController(repo);
        addTearDown(controller.dispose);
        await controller.refresh();
        await render(
          scroll(
            AchievementDetail(
              controller: controller,
              item: state.achievement('start')!,
              achievement: true,
            ),
          ),
        );
        await save('reward');
        final claim = find.text(loc.ncClaim);
        await tester.ensureVisible(claim);
        await tester.pumpAndSettle();
        await tester.tap(claim);
        await tester.pumpAndSettle();
        expect(repo.calls.last, 'claim:achievement_start_0');
        expect(find.text(loc.novaQuestClaimed), findsOneWidget);
        expect(find.text(loc.ncClaim), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );
  }
}
