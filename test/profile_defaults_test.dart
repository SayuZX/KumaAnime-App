import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:kumaanime/core/commons/enums/hiveEnums.dart';
import 'package:kumaanime/core/social/socialService.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/avatar_decoration/services/decoration_cache.dart';
import 'package:kumaanime/features/nchat/profile/header.dart';
import 'package:kumaanime/features/profile/profile.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/pages/settingPages/editProfile.dart';
import 'package:kumaanime/ui/pages/settingPages/profileBannerEditor.dart';
import 'package:material_ui/material_ui.dart';

import 'nova_capture.dart';

void main() {
  testWidgets(
    'missing and unavailable account photos fall back at physical resolution without replacing icons',
    (tester) async {
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.resetDevicePixelRatio);
      Future<void> avatar(
        String value, {
        String? uid = 'member-1',
        double size = 44,
      }) async {
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.build(AppColors.light),
            home: Center(
              child: FluentAvatar(
                avatar: value,
                name: 'River',
                size: size,
                userId: uid,
              ),
            ),
          ),
        );
        await tester.pump();
      }

      for (final (size, asset) in [
        (24.0, 48),
        (44.0, 96),
        (64.0, 192),
        (112.0, 384),
        (256.0, 768),
      ]) {
        await avatar('', size: size);
        final image = tester.widget<Image>(find.byType(Image));
        expect(
          (image.image as AssetImage).assetName,
          'assets/img/bunny/$asset.webp',
        );
        await tester.runAsync(
          () => precacheImage(image.image, tester.element(find.byType(Image))),
        );
        await tester.pump();
        expect(tester.getSize(find.byType(ClipOval)), Size.square(size));
      }
      await avatar('data:image/webp;base64,***');
      expect(find.byType(NovaDefaultAvatar), findsOneWidget);
      await avatar('https://ucarecdn.com/missing');
      expect(find.byType(NovaDefaultAvatar), findsOneWidget);
      await avatar('★');
      expect(find.text('★'), findsOneWidget);
      await avatar('', uid: null);
      expect(find.text('R'), findsOneWidget);
      final data = base64Encode(
        File('lib/assets/images/owner.webp').readAsBytesSync(),
      );
      await avatar('data:image/webp;base64,$data');
      expect(find.byType(NovaDefaultAvatar), findsNothing);
      expect(
        tester.widget<Image>(find.byType(Image)).image,
        isA<ResizeImage>(),
      );
    },
  );

  testWidgets(
    'banner preview, cancel and Apply are isolated from the unsaved profile and persist after restart',
    (tester) async {
      final social = SocialService.instance;
      const uid = 'reader-45';
      final avatar =
          'data:image/webp;base64,${base64Encode(File('lib/assets/images/owner.webp').readAsBytesSync())}';
      final cover =
          'data:image/webp;base64,${base64Encode(File('assets/decorations/banners/galaxy.webp').readAsBytesSync())}';
      await tester.runAsync(() async {
        final box = await Hive.openBox(
          HiveBox.kumaanime.boxName,
          bytes: Uint8List(0),
        );
        await box.putAll({
          'socialLocalUid': uid,
          'socialProfile': {
            'displayName': 'Alya',
            'username': 'alya',
            'avatar': avatar,
            'banner': cover,
          },
        });
        await social.init();
        await DecorationCache.instance.load();
        await loadNovaFonts();
      });
      addTearDown(Hive.close);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final navigator = GlobalKey<NavigatorState>();
      Future<void> open(Size size, bool dark) async {
        tester.view.physicalSize = size;
        await tester.pumpWidget(
          MaterialApp(
            debugShowCheckedModeBanner: false,
            navigatorKey: navigator,
            theme: AppTheme.build(dark ? AppColors.dark : AppColors.light),
            locale: Locale(dark ? 'id' : 'en'),
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: const [
              AppLocalizations.delegate,
              ...GlobalMaterialLocalizations.delegates,
            ],
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(
                disableAnimations: true,
                textScaler: TextScaler.linear(dark ? 2 : 1),
              ),
              child: child!,
            ),
            home: const Scaffold(),
          ),
        );
        navigator.currentState!.push(
          MaterialPageRoute<bool>(builder: (_) => const EditProfilePage()),
        );
        await tester.pumpAndSettle();
      }

      Future<void> tap(Finder target) async {
        await Scrollable.ensureVisible(tester.element(target), alignment: .5);
        await tester.pumpAndSettle();
        await tester.tap(target);
        await tester.pumpAndSettle();
      }

      final sheet = find.byType(ProfileBannerEditor);
      int previewSeed() => tester
          .widget<NovaBannerGenerator>(
            find.descendant(
              of: sheet,
              matching: find.byType(NovaBannerGenerator),
            ),
          )
          .seed;
      await open(const Size(375, 812), false);
      for (final element in find.byType(Image).evaluate()) {
        await tester.runAsync(
          () => precacheImage((element.widget as Image).image, element),
        );
      }
      await tester.enterText(find.byType(TextField).first, 'Alya Rose');
      await tester.pumpAndSettle();
      await tap(find.byTooltip('Change Banner'));
      await tap(find.text('Regenerate Banner'));
      expect(previewSeed(), isNonZero);
      expect(social.profile.banner, cover);
      await tap(find.text('Cancel'));
      expect(social.profile.banner, cover);
      expect(social.profile.bannerSeed, 0);
      await tap(find.byTooltip('Change Banner'));
      await tap(find.text('Regenerate Banner'));
      final first = previewSeed();
      await tap(find.text('Regenerate Banner'));
      final second = previewSeed();
      expect(second, isNot(first));
      await captureNova(tester, 'banner-preview');
      await tap(find.text('Preview Banner'));
      expect(find.byType(InteractiveViewer), findsOneWidget);
      expect(
        tester
            .widget<NovaBannerGenerator>(find.byType(NovaBannerGenerator))
            .seed,
        second,
      );
      await tap(find.byTooltip('Back'));
      await tap(find.text('Apply'));
      expect(sheet, findsNothing);
      expect(social.profile.banner, isEmpty);
      expect(social.profile.bannerSeed, second);
      expect(social.profile.resolvedName, 'Alya');
      expect(find.text('Alya Rose'), findsWidgets);
      await tap(find.byType(NovaAvatarOverlay));
      await captureNova(tester, 'avatar-picker');
      await tap(find.text('Restore Default Avatar'));
      expect(social.profile.avatar, avatar);
      expect(find.byType(NovaDefaultAvatar), findsOneWidget);
      await tap(find.text('Save changes'));
      expect(find.byType(EditProfilePage), findsNothing);
      await tester.runAsync(social.init);
      expect(social.profile.avatar, isEmpty);
      expect(social.profile.resolvedName, 'Alya Rose');
      expect(social.profile.bannerSeed, second);
      await open(const Size(844, 390), true);
      expect(
        tester
            .widget<NovaBannerGenerator>(find.byType(NovaBannerGenerator))
            .seed,
        second,
      );
      await tap(find.byTooltip('Ganti Banner'));
      await captureNova(tester, 'banner-landscape-id');
      await tap(find.text('Pulihkan Banner Bawaan'));
      expect(previewSeed(), NovaBannerGenerator.resolve(uid, 0));
      expect(social.profile.bannerSeed, second);
      await tap(find.text('Terapkan'));
      await tester.runAsync(social.init);
      expect(social.profile.bannerSeed, 0);
      expect(social.profile.banner, isEmpty);
      expect(tester.takeException(), isNull);
    },
  );
}
