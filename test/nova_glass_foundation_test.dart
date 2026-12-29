import 'package:flutter_test/flutter_test.dart';
import 'package:kumaanime/core/app/runtimeDatas.dart';
import 'package:kumaanime/core/data/types.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/ui/android/shell/androidNavBar.dart';
import 'package:material_ui/material_ui.dart';

Widget _wrap(
  Widget child, {
  AppColors? colors,
  Size size = const Size(390, 844),
}) {
  final palette = colors ?? AppColors.dark;
  appTheme = palette;
  return MediaQuery(
    data: MediaQueryData(size: size),
    child: MaterialApp(
      theme: AppTheme.build(palette),
      home: Scaffold(body: child),
    ),
  );
}

void main() {
  setUp(() {
    currentUserSettings = SettingsModal.fromMap({});
    appTheme = AppColors.dark;
  });

  tearDown(() {
    currentUserSettings = null;
    appTheme = AppColors.dark;
  });

  test(
    'Nova palette separates comfortable Dark Mode from pure-black AMOLED Mode',
    () {
      expect(AppColors.dark.isDark, isTrue);
      expect(AppColors.dark.isAmoled, isFalse);
      expect(AppColors.dark.background, isNot(Colors.black));
      expect(AppColors.dark.background.computeLuminance(), greaterThan(0.005));

      expect(AppColors.amoled.isDark, isTrue);
      expect(AppColors.amoled.isAmoled, isTrue);
      expect(AppColors.amoled.background, Colors.black);

      expect(AppColors.light.isDark, isFalse);
      expect(AppColors.light.isAmoled, isFalse);
    },
  );

  test('Compact design system tokens match OpenTune-proportioned bounds', () {
    expect(AndroidNavBar.height, inInclusiveRange(56.0, 64.0));
    expect(AppIconSize.nav, inInclusiveRange(19.0, 23.0));
    expect(AppIconSize.md, inInclusiveRange(16.0, 20.0));
    expect(AppIconSize.sm, inInclusiveRange(16.0, 20.0));
    expect(AppRadius.md, inInclusiveRange(14.0, 20.0));
    expect(AppRadius.lg, inInclusiveRange(14.0, 20.0));
    expect(AppRadius.xl, inInclusiveRange(14.0, 20.0));
    expect(AppSpacing.buttonHeight, inInclusiveRange(38.0, 46.0));
    expect(AppTypography.bodyBase.fontSize, inInclusiveRange(12.0, 14.0));
    expect(AppTypography.subtitleBase.fontSize, inInclusiveRange(16.0, 19.0));
    expect(
      AppTypography.titleBase.fontSize,
      greaterThan(AppTypography.subtitleBase.fontSize!),
    );
    expect(
      AppTypography.displayBase.fontSize,
      greaterThan(AppTypography.titleBase.fontSize!),
    );
  });

  testWidgets(
    'NovaGlassNavigationBar adapts width by item count and keeps 48dp tap targets',
    (tester) async {
      int selected = 0;
      const threeItems = [
        NovaGlassNavItem(icon: AppIcons.home01, label: 'Home'),
        NovaGlassNavItem(icon: AppIcons.headphones, label: 'Music'),
        NovaGlassNavItem(icon: AppIcons.message01, label: 'Chat'),
      ];
      const fiveItems = [
        ...threeItems,
        NovaGlassNavItem(icon: AppIcons.clock01, label: 'Updates'),
        NovaGlassNavItem(icon: AppIcons.bookmark01, label: 'Library'),
      ];

      await tester.pumpWidget(
        _wrap(
          Align(
            alignment: Alignment.bottomCenter,
            child: NovaGlassNavigationBar(
              items: threeItems,
              index: selected,
              onSelect: (i) => selected = i,
            ),
          ),
          size: const Size(430, 900),
        ),
      );
      await tester.pumpAndSettle();

      final threeSize = tester.getSize(find.byType(NovaGlassSurface).first);
      expect(threeSize.height, AndroidNavBar.height);
      expect(
        tester.getSize(find.bySemanticsLabel('Music')).height,
        greaterThanOrEqualTo(48),
      );

      await tester.pumpWidget(
        _wrap(
          Align(
            alignment: Alignment.bottomCenter,
            child: NovaGlassNavigationBar(
              items: fiveItems,
              index: selected,
              onSelect: (i) => selected = i,
            ),
          ),
          size: const Size(430, 900),
        ),
      );
      await tester.pumpAndSettle();

      final fiveSize = tester.getSize(find.byType(NovaGlassSurface).first);
      expect(fiveSize.height, AndroidNavBar.height);
      expect(
        tester.getSize(find.bySemanticsLabel('Library')).width,
        greaterThanOrEqualTo(48),
      );
      expect(fiveSize.width, greaterThan(threeSize.width));
      expect(fiveSize.width, lessThan(400));

      await tester.tap(find.text('Music'));
      await tester.pumpAndSettle();
      expect(selected, 1);
    },
  );

  testWidgets(
    'Landscape triggers NovaResponsive side rail and NovaGlassRail selects tabs',
    (tester) async {
      int selected = 0;
      bool? useRail;
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(844, 390);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(
        _wrap(
          Builder(
            builder: (context) {
              useRail = NovaResponsive.useSideRail(context);
              return Align(
                alignment: Alignment.centerLeft,
                child: NovaGlassRail(
                  index: selected,
                  onSelect: (i) => selected = i,
                  items: const [
                    NovaGlassNavItem(icon: AppIcons.home01, label: 'Home'),
                    NovaGlassNavItem(icon: AppIcons.headphones, label: 'Music'),
                    NovaGlassNavItem(
                      icon: AppIcons.bookmark01,
                      label: 'Library',
                    ),
                  ],
                ),
              );
            },
          ),
          size: const Size(844, 390),
        ),
      );
      await tester.pumpAndSettle();

      expect(useRail, isTrue);
      final railSize = tester.getSize(find.byType(NovaGlassSurface).first);
      expect(railSize.width, AppSpacing.navRailWidth);

      await tester.tap(find.bySemanticsLabel('Music'));
      await tester.pumpAndSettle();
      expect(selected, 1);
    },
  );

  testWidgets('Cards and dialogs remain opaque without backdrop passes', (
    tester,
  ) async {
    var tapped = false;
    bool? confirmed;

    await tester.pumpWidget(
      _wrap(
        Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              AppCard(
                onTap: () => tapped = true,
                padding: AppSpacing.cardInsets,
                child: const Text('Glass Card'),
              ),
              const SizedBox(height: AppSpacing.itemGap),
              Builder(
                builder: (context) => AppButton.primary(
                  label: 'Open Dialog',
                  onPressed: () async {
                    confirmed = await AppDialog.confirm(
                      context,
                      title: 'Confirm Glass',
                      body: 'Verify dialog surface.',
                      confirmLabel: 'OK',
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(BackdropFilter), findsNothing);

    await tester.tap(find.text('Glass Card'));
    await tester.pumpAndSettle();
    expect(tapped, isTrue);

    await tester.tap(find.text('Open Dialog'));
    await tester.pumpAndSettle();
    expect(find.text('Confirm Glass'), findsOneWidget);
    expect(find.byType(BackdropFilter), findsNothing);

    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(confirmed, isTrue);
  });

  testWidgets('Capsule respects disabled translucency and high contrast', (
    tester,
  ) async {
    for (final (translucency, contrast, blur) in [
      (1.0, false, true),
      (0.0, false, false),
      (1.0, true, false),
    ]) {
      currentUserSettings = SettingsModal(navbarTranslucency: translucency);
      await tester.pumpWidget(
        _wrap(
          MediaQuery(
            data: MediaQueryData(
              highContrast: contrast,
              disableAnimations: true,
              textScaler: TextScaler.linear(3),
            ),
            child: Align(
              alignment: Alignment.bottomCenter,
              child: NovaGlassNavigationBar(
                items: const [
                  NovaGlassNavItem(icon: AppIcons.home01, label: 'Home'),
                  NovaGlassNavItem(icon: AppIcons.headphones, label: 'Music'),
                ],
                index: 0,
                onSelect: (_) {},
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(BackdropFilter), blur ? findsOneWidget : findsNothing);
      expect(
        tester.getSize(find.bySemanticsLabel('Music')).height,
        greaterThanOrEqualTo(48),
      );
    }
  });
}
