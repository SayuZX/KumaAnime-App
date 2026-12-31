import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart'
    show RenderParagraph, RenderRepaintBoundary;
import 'package:flutter/services.dart' show FontLoader, rootBundle;
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:kumaanime/core/app/runtimeDatas.dart';
import 'package:kumaanime/core/commons/enums/hiveEnums.dart';
import 'package:kumaanime/core/social/imageCompressor.dart';
import 'package:kumaanime/core/social/socialService.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/avatar_decoration/services/decoration_cache.dart';
import 'package:kumaanime/features/badges/badges.dart';
import 'package:kumaanime/features/nchat/profile/header.dart';
import 'package:kumaanime/features/cosmetics/widgets/nova_profile_effect_overlay.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/pages/settingPages/editProfile.dart';
import 'package:material_ui/material_ui.dart';

import 'nova_capture.dart';

void main() {
  testWidgets('long names keep visitor identity readable without edit controls', (
    tester,
  ) async {
    const capture = String.fromEnvironment('IDENTITY_CAPTURE');
    final boundary = GlobalKey();
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.runAsync(() async {
      final box = await Hive.openBox(
        HiveBox.kumaanime.boxName,
        bytes: Uint8List(0),
      );
      await box.put('socialProfile', {
        'displayName': 'Alya Rose',
        'username': 'alyarose',
        'customStatus': 'Reading a new chapter',
      });
      await SocialService.instance.init();
      await DecorationCache.instance.load();
      await (FontLoader('NotoSans')
            ..addFont(rootBundle.load('lib/assets/fonts/NotoSans-Regular.ttf'))
            ..addFont(rootBundle.load('lib/assets/fonts/NotoSans-Bold.ttf')))
          .load();
      await (FontLoader(
        'MaterialIcons',
      )..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
    });
    addTearDown(Hive.close);
    for (final (size, scale, dark) in [
      (const Size(360, 800), 1.3, true),
      (const Size(412, 915), 1.0, false),
      (const Size(360, 800), 2.0, false),
    ]) {
      tester.view.physicalSize = size;
      Future<void> show(Widget page, String name) async {
        await tester.pumpWidget(
          RepaintBoundary(
            key: boundary,
            child: MaterialApp(
              key: UniqueKey(),
              debugShowCheckedModeBanner: false,
              theme: AppTheme.build(dark ? AppColors.dark : AppColors.light),
              locale: const Locale('en'),
              supportedLocales: AppLocalizations.supportedLocales,
              localizationsDelegates: const [
                AppLocalizations.delegate,
                ...GlobalMaterialLocalizations.delegates,
              ],
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context).copyWith(
                  disableAnimations: true,
                  textScaler: TextScaler.linear(scale),
                ),
                child: child!,
              ),
              home: page,
            ),
          ),
        );
        await tester.pumpAndSettle();
        if (capture.isNotEmpty) {
          for (final element in find.byType(Image).evaluate()) {
            final image = (element.widget as Image).image;
            await tester.runAsync(() => precacheImage(image, element));
          }
          await tester.pumpAndSettle();
          await tester.runAsync(() async {
            final frame =
                await (boundary.currentContext!.findRenderObject()
                        as RenderRepaintBoundary)
                    .toImage();
            final bytes = await frame.toByteData(
              format: ui.ImageByteFormat.png,
            );
            frame.dispose();
            await File(
              'output/nova-rework/$capture/identity-$name-${size.width.toInt()}-$scale.png',
            ).writeAsBytes(bytes!.buffer.asUint8List());
          });
        }
      }

      await show(
        const Scaffold(
          body: SingleChildScrollView(
            child: NChatProfileHeader(
              uid: 'visitor-01',
              document: {
                'displayName': 'Rania Maharani Andriani Rose',
                'username': 'raniamaharani',
                'customStatus': 'Reading a new chapter',
                'pronouns': 'she/her',
              },
            ),
          ),
        ),
        'visitor',
      );
      expect(find.text('@raniamaharani'), findsOneWidget);
      final name = tester.renderObject<RenderParagraph>(
        find.text('Rania Maharani Andriani Rose'),
      );
      expect(name.didExceedMaxLines, isFalse);
      expect(find.byType(AppIconButton), findsNothing);
      await show(const EditProfilePage(), 'editor');
      final cover = tester.getRect(find.byType(NovaProfileBanner));
      expect(cover.topLeft, Offset.zero);
      expect(cover.right, size.width);
      expect(tester.getCenter(find.byType(NovaAvatarOverlay)).dy, cover.bottom);
      expect(find.text('@alyarose'), findsOneWidget);
      expect(
        tester
            .renderObject<RenderParagraph>(find.text('Appearance'))
            .didExceedMaxLines,
        isFalse,
      );
      expect(
        tester.getSize(find.text('Appearance')).height,
        lessThan(13 * 1.5 * scale),
      );
      expect(tester.takeException(), isNull);
    }
  });
  testWidgets(
    'banner encoding preserves the selected crop without surrounding pixels',
    (tester) async {
      await tester.runAsync(() async {
        final recorder = ui.PictureRecorder();
        final canvas = ui.Canvas(recorder);
        canvas.drawColor(const Color(0xffff0000), BlendMode.src);
        const crop = Rect.fromLTWH(24, 32, 288, 96);
        canvas.drawRect(crop, Paint()..color = const Color(0xff00ff00));
        final picture = recorder.endRecording();
        final source = await picture.toImage(400, 200);
        picture.dispose();
        final encoded = await ImageCompressor.cropProfileImage(
          source,
          crop,
          banner: true,
        );
        source.dispose();
        final decoded = await ImageCompressor.decodeProfileImage(encoded);
        try {
          expect(decoded.width, 288);
          expect(decoded.height, 96);
          final pixels = await decoded.toByteData();
          expect(pixels!.getUint32(0), 0x00ff00ff);
          expect(pixels.getUint32(pixels.lengthInBytes - 4), 0x00ff00ff);
        } finally {
          decoded.dispose();
        }
      });
    },
  );

  testWidgets('theme swatches preview real banners and restore the saved accent', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.runAsync(() async {
      final box = await Hive.openBox(
        HiveBox.kumaanime.boxName,
        bytes: Uint8List(0),
      );
      await box.put('socialProfile', {'displayName': 'Alya', 'username': 'alya'});
      await SocialService.instance.init();
      await DecorationCache.instance.load();
      await loadNovaFonts();
    });
    addTearDown(Hive.close);
    Future<void> tap(Finder target) async {
      await Scrollable.ensureVisible(tester.element(target), alignment: .5);
      await tester.pumpAndSettle();
      await tester.tap(target);
      await tester.pumpAndSettle();
    }

    NovaProfileBanner banner() => tester.widget(find.byType(NovaProfileBanner));
    for (final (size, dark, scale) in [
      (const Size(375, 812), false, 1.0),
      (const Size(844, 390), true, 1.5),
    ]) {
      tester.view.physicalSize = size;
      final navigator = GlobalKey<NavigatorState>();
      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: navigator,
          theme: AppTheme.build(dark ? AppColors.dark : AppColors.light),
          locale: const Locale('en'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: const [
            AppLocalizations.delegate,
            ...GlobalMaterialLocalizations.delegates,
          ],
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              disableAnimations: true,
              textScaler: TextScaler.linear(scale),
            ),
            child: child!,
          ),
          home: const Scaffold(),
        ),
      );
      void open() => navigator.currentState!.push(
        MaterialPageRoute<bool>(builder: (_) => const EditProfilePage()),
      );
      open();
      await tester.pumpAndSettle();
      final savedEdge = banner().edgeColor;
      await tap(find.text('Appearance'));
      for (final name in ['Blue', 'Purple', 'Amber', 'Rose']) {
        await tap(find.byTooltip(name));
        await tap(find.byTooltip('Preview'));
        final accent = nchatAccentThemes[name.toLowerCase()]!;
        expect(banner().accent, dark ? accent.dark : accent.light);
      }
      final before = banner().tint;
      final color = dark ? Colors.blue : Colors.red;
      final hex = color.toARGB32().toRadixString(16).substring(2).toUpperCase();
      await tap(find.byTooltip('#$hex'));
      await tap(find.byTooltip('Preview'));
      final tint = banner().tint;
      expect(tint, isNot(before));
      expect(banner().edgeColor, tint);
      final overlay = find.byType(NovaProfileEffectOverlay);
      expect(find.descendant(of: overlay, matching: find.text('Appearance')), findsNothing);
      expect(tester.getRect(overlay).overlaps(tester.getRect(find.text('Appearance'))), isFalse);
      expect(SocialService.instance.profile.accentColor, isNot(color.toARGB32()));
      await captureNova(tester, '19-theme-editor-${size.width.toInt()}');
      await tap(find.byTooltip('Fullscreen preview'));
      expect(find.byType(NovaProfileBanner).hitTestable(), findsOneWidget);
      expect(banner().tint, tint);
      await captureNova(tester, 'customization-fullscreen-${size.width.toInt()}');
      await tap(find.text('Before'));
      expect(banner().tint, isNot(tint));
      expect(banner().edgeColor, savedEdge);
      await tap(find.text('After'));
      expect(banner().tint, tint);
      expect(banner().edgeColor, tint);
      await tap(find.byTooltip('Exit fullscreen'));
      expect(SocialService.instance.profile.accentColor, isNot(color.toARGB32()));
      await tap(find.text('Save changes'));
      expect(find.byType(EditProfilePage), findsNothing);
      await tester.runAsync(SocialService.instance.init);
      final profile = await SocialService.instance.profileForEditing();
      expect(profile.themeId, 4);
      expect(profile.accentColor, color.toARGB32());
      navigator.currentState!.push<void>(MaterialPageRoute<void>(
        builder: (_) => Scaffold(body: SingleChildScrollView(
          child: NChatProfileHeader(uid: 'owner', document: profile.toMap()),
        )),
      ));
      await tester.pumpAndSettle();
      expect(banner().edgeColor, tint);
      expect(tester.widget<NovaBannerGradient>(find.byType(NovaBannerGradient)).edgeColor, tint);
      navigator.currentState!.pop();
      await tester.pumpAndSettle();
      open();
      await tester.pumpAndSettle();
      expect(banner().tint, tint);
      expect(find.byTooltip('Reset'), findsNothing);
    }
  });

  testWidgets('profile drafts stay private until saved and reset on request', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(375, 812);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.runAsync(() async {
      final box = await Hive.openBox(
        HiveBox.kumaanime.boxName,
        bytes: Uint8List(0),
      );
      await box.put('socialProfile', {
        'displayName': 'Alya',
        'username': 'alya',
        'customStatus': 'Away',
      });
      await SocialService.instance.init();
      await DecorationCache.instance.load();
    });
    addTearDown(Hive.close);
    Future<void> settle() async {
      await tester.pumpAndSettle(
        const Duration(milliseconds: 100),
        EnginePhase.sendSemanticsUpdate,
        const Duration(seconds: 4),
      );
    }

    final navigator = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: navigator,
        theme: AppTheme.build(appTheme),
        locale: const Locale('en'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: const [
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(disableAnimations: true),
          child: child!,
        ),
        home: const Scaffold(),
      ),
    );
    navigator.currentState!.push(
      MaterialPageRoute<bool>(builder: (_) => const EditProfilePage()),
    );
    await settle();
    Future<void> tap(Finder finder) async {
      await tester.ensureVisible(finder);
      await settle();
      await tester.tap(finder);
      await settle();
    }

    final handle = find.byType(TextField).at(1);
    bool canSave() =>
        tester
            .widget<AppButton>(find.widgetWithText(AppButton, 'Save changes'))
            .onPressed !=
        null;
    expect(canSave(), isFalse);
    await tester.enterText(handle, 'al ya');
    await settle();
    expect(canSave(), isFalse);
    await tester.enterText(handle, 'alyarose');
    await settle();
    expect(canSave(), isTrue);
    expect(find.byTooltip('Reset'), findsOneWidget);
    await tester.enterText(handle, 'Alya');
    await settle();
    expect(find.byTooltip('Reset'), findsNothing);

    await tester.enterText(find.byType(TextField).first, 'Alya Rose');
    await settle();
    expect(
      find.descendant(
        of: find.byType(NChatProfileHeader),
        matching: find.text('Alya Rose'),
      ),
      findsOneWidget,
    );
    expect(tester.widget<TextField>(find.byType(TextField).first).controller!.text, 'Alya Rose');
    expect(SocialService.instance.nickname, 'Alya');
    await tap(find.byTooltip('Back'));
    await settle();
    expect(find.text('Discard unsaved changes?'), findsOneWidget);
    await tap(find.text('Cancel'));
    await tap(find.byTooltip('Reset'));
    await tap(find.text('Reset'));
    expect(find.text('Alya Rose'), findsNothing);
    await tap(find.text('Appearance'));
    expect(find.text('Nameplate'), findsOneWidget);
    await tap(find.text('Badge collection'));
    expect(find.byType(BadgeCollectionPage), findsOneWidget);
    navigator.currentState!.pop();
    await settle();
    expect(find.text('Nameplate'), findsOneWidget);
    expect(canSave(), isFalse);
    tester.view.physicalSize = const Size(844, 390);
    await settle();
    await tap(find.text('Privacy'));
    await tester.enterText(find.byType(TextField).first, 'invalid');
    await settle();
    expect(canSave(), isFalse);
    expect(find.text('Enter a valid public https:// address.'), findsOneWidget);
    await tester.enterText(
      find.byType(TextField).first,
      'https://example.org/alyarose',
    );
    await settle();
    expect(canSave(), isTrue);
    await tap(find.text('Show links on profile'));
    await tap(find.text('Show status on profile'));
    await tap(find.text('Save changes'));
    expect(find.byType(EditProfilePage), findsNothing);
    await tester.runAsync(SocialService.instance.init);
    final restored = await SocialService.instance.profileForEditing();
    expect(restored.visibleStatus, isEmpty);
    expect(restored.visibleSocialLinks, isEmpty);
    expect(restored.customStatus, 'Away');
    expect(restored.socialLinks, ['https://example.org/alyarose']);
    navigator.currentState!.push(
      MaterialPageRoute<bool>(
        builder: (_) => const EditProfilePage.connections(),
      ),
    );
    await settle();
    expect(find.text('https://example.org/alyarose'), findsOneWidget);
    await tap(find.text('Add link'));
    await tester.enterText(
      find.byType(TextField).last,
      'https://EXAMPLE.ORG/alyarose',
    );
    await settle();
    expect(find.text('You already added this link.'), findsOneWidget);
    expect(canSave(), isFalse);
    await tap(find.byTooltip('Remove').last);
    expect(canSave(), isFalse);
    await tap(find.byTooltip('Remove'));
    expect(canSave(), isTrue);
    await tap(find.text('Save changes'));
    await tester.runAsync(SocialService.instance.init);
    expect(
      (await SocialService.instance.profileForEditing()).socialLinks,
      isEmpty,
    );
  });
}
