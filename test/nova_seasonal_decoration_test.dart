import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kumaanime/core/app/runtimeDatas.dart';
import 'package:kumaanime/core/data/types.dart';
import 'package:kumaanime/core/design_system/design_system.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/avatar_decoration/avatar_decoration.dart';
import 'package:kumaanime/features/content/browse/cards.dart';
import 'package:kumaanime/features/content/content.dart';
import 'package:kumaanime/features/nchat/profile/immersive.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/models/widgets/cards/resumeBanner.dart';
import 'package:kumaanime/ui/models/widgets/infoPageWidgets/detailHero.dart';
import 'package:material_ui/material_ui.dart';
import 'package:visibility_detector/visibility_detector.dart';

import 'nova_capture.dart';

const _asset = ExactAssetImage('assets/seasonal/badges/01.webp');

Widget _app(Widget child, {bool reduced = false, DateTime Function()? now}) =>
    MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: AppTheme.build(appTheme),
      localizationsDelegates: const [
        AppLocalizations.delegate,
        ...GlobalMaterialLocalizations.delegates,
      ],
      supportedLocales: AppLocalizations.supportedLocales,
      builder: (context, page) => NovaEventScope(
        now: now ?? () => DateTime.utc(2027, 1, 1),
        child: MediaQuery(
          data: MediaQuery.of(context).copyWith(disableAnimations: reduced),
          child: page!,
        ),
      ),
      home: Scaffold(body: child),
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(loadNovaFonts);
  setUpAll(() async {
    await SeasonalCalendar.load();
  });
  setUp(() {
    final controller = VisibilityDetectorController.instance;
    final interval = controller.updateInterval;
    controller.updateInterval = Duration.zero;
    final settings = currentUserSettings;
    final theme = appTheme;
    currentUserSettings = SettingsModal(darkMode: true);
    appTheme = AppColors.dark;
    addTearDown(() {
      controller.updateInterval = interval;
      currentUserSettings = settings;
      appTheme = theme;
    });
  });

  test(
    'the mobile WebP has visible artwork on a transparent first frame',
    () async {
      final bytes = await rootBundle.load(_asset.assetName);
      expect(bytes.lengthInBytes, lessThan(220 * 1024));
      final codec = await ui.instantiateImageCodec(
        Uint8List.sublistView(bytes),
      );
      addTearDown(codec.dispose);
      expect(codec.frameCount, 1);
      final image = (await codec.getNextFrame()).image;
      addTearDown(image.dispose);
      final data = (await image.toByteData())!;
      expect(image.width, 144);
      expect(image.height, 144);
      expect(data.getUint8(3), 0);
      expect(data.getUint8(data.lengthInBytes - 1), 0);
      expect(
        data.getUint8(
          ((image.height ~/ 2) * image.width + image.width ~/ 2) * 4 + 3,
        ),
        greaterThan(0),
      );
    },
  );

  testWidgets(
    'cached banners pause independently, on background and on Reduce Motion',
    (tester) async {
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      final scroll = ScrollController();
      addTearDown(scroll.dispose);
      final list = SingleChildScrollView(
        controller: scroll,
        child: Column(
          children: [
            for (var i = 0; i < 2; i++)
              SeasonalBannerDecoration.overlay(
                const SizedBox(width: 280, height: 120),
              ),
            const SizedBox(height: 1000),
          ],
        ),
      );
      final images = find.image(_asset);
      List<bool> playback() => images
          .evaluate()
          .map((e) => TickerMode.getValuesNotifier(e).value.enabled)
          .toList();
      await tester.pumpWidget(_app(list));
      await tester.pump();
      expect(playback(), [true, true]);
      scroll.jumpTo(120);
      await tester.pump();
      await tester.pump();
      expect(playback(), [false, true]);
      scroll.jumpTo(300);
      await tester.pump();
      await tester.pump();
      expect(playback(), [false, false]);
      scroll.jumpTo(0);
      await tester.pump();
      await tester.pump();
      expect(playback(), [true, true]);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pump();
      expect(playback(), [false, false]);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      expect(playback(), [true, true]);
      await tester.pumpWidget(_app(list, reduced: true));
      expect(playback(), [false, false]);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'banners crossfade together and pin the holiday on Reduce Motion',
    (tester) async {
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      var time = DateTime.utc(2027, 1, 5);
      DateTime now() => time;
      const primary = ExactAssetImage('assets/seasonal/badges/02.webp');
      const other = ExactAssetImage('assets/seasonal/badges/82.webp');
      final banners = Column(
        children: [
          for (var i = 0; i < 2; i++)
            SeasonalBannerDecoration.overlay(
              const SizedBox(width: 320, height: 144),
            ),
        ],
      );
      await tester.pumpWidget(_app(banners, now: now));
      await tester.pump();
      expect(find.image(primary), findsNWidgets(2));
      expect(find.image(other), findsNothing);
      time = time.add(const Duration(seconds: 10));
      await tester.pump(const Duration(seconds: 10));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.image(primary), findsNWidgets(2));
      expect(find.image(other), findsNWidgets(2));
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.image(primary), findsNothing);
      expect(find.image(other), findsNWidgets(2));
      await tester.pumpWidget(_app(banners, now: now, reduced: true));
      expect(find.image(primary), findsNWidgets(2));
      expect(find.image(other), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('a quiet day leaves the original banner fully tappable', (
    tester,
  ) async {
    var taps = 0;
    await tester.pumpWidget(
      _app(
        SeasonalBannerDecoration.overlay(
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => taps++,
            child: const SizedBox(width: 300, height: 120),
          ),
        ),
        now: () => DateTime.utc(2027, 1, 2),
      ),
    );
    await tester.pump();
    expect(find.byType(NovaDayBadge), findsNothing);
    await tester.tapAt(const Offset(25, 25));
    expect(taps, 1);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  for (final size in const [
    Size(320, 710),
    Size(375, 812),
    Size(812, 375),
    Size(800, 1120),
  ]) {
    testWidgets(
      'other routes have no seasonal paint or reserved space at $size',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = size;
        addTearDown(tester.view.reset);
        var taps = 0;
        final badge = find.image(_asset);
        Future<void> display(Widget child) async {
          await tester.pumpWidget(
            _app(
              SingleChildScrollView(
                child: SizedBox(width: double.infinity, child: child),
              ),
              reduced: true,
            ),
          );
          await tester.pump();
          expect(badge, findsNothing);
          expect(find.byType(SeasonalBannerDecoration), findsNothing);
        }

        await display(
          DecorationBanner(
            collection: DecorationCollection.galaxy,
            expanded: false,
            onTap: () => taps++,
          ),
        );
        await tester.tap(find.text('GALAXY'));
        expect(taps, 1);
        await display(
          Builder(
            builder: (context) => SizedBox(
              height: ResumeCard.height(context),
              child: ResumeCard(
                cover: null,
                title: 'Train',
                subtitle: 'Episode 4',
                progress: .5,
                onTap: () => taps++,
                resume: true,
              ),
            ),
          ),
        );
        await tester.tap(find.text('Train'));
        expect(taps, 2);
        await display(
          const DetailHero(
            title: 'Detail',
            poster: 'poster',
            banner: 'cover',
            metadata: ['Adventure'],
            actions: Text('Open'),
            rating: '8.9',
          ),
        );
        expect(find.text('Detail'), findsOneWidget);
        await display(
          NovaContentBanner(
            item: ContentItem.fromMap({
              'kind': 'anime',
              'id': 'a',
              'title': 'Story',
              'banner': 'cover',
            }),
          ),
        );
        expect(find.text('Story'), findsOneWidget);
        await display(
          NovaProfileHeader(
            banner: NovaProfileBanner(
              image: null,
              label: 'Banner',
              accent: Colors.blue,
              tint: Colors.black,
              onTap: () => taps++,
            ),
            avatar: const NovaProfileAvatar(
              label: 'Avatar',
              child: SizedBox.square(dimension: 80),
            ),
            child: const Text('Profile'),
          ),
        );
        final cover = tester.getRect(find.byType(NovaProfileBanner));
        expect(cover.width, size.width);
        expect(find.byType(NovaProfileAvatar), findsOneWidget);
        await tester.tapAt(cover.topLeft + const Offset(24, 24));
        expect(taps, 3);
        await tester.pumpWidget(const SizedBox());
      },
    );
  }
}
