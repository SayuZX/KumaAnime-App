import 'dart:async';
import 'dart:io' show File;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/services.dart' show MethodCall, MethodChannel;
import 'package:flutter_cache_manager/file.dart' as cache;
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart' show XFile;
import 'package:kumaanime/core/messages/mediaUploadService.dart';
import 'package:kumaanime/core/social/imageCompressor.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/nchat/profile/immersive.dart';
import 'package:kumaanime/features/nchat/profile/nova_banner_editor.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/pages/settingPages/profileImage.dart';
import 'package:material_ui/material_ui.dart';

const _url = 'https://ucarecdn.com/11c216bd-4372-46db-be61-10cf746cc17a/';

class _Original extends Fake implements cache.File {
  @override
  String get path => File('lib/assets/images/profile_banner.jpg').absolute.path;
}

class _Images extends Fake implements BaseCacheManager {
  late final original = Completer<cache.File>();
  final requests = <String>[];

  @override
  Future<cache.File> getSingleFile(
    String url, {
    String? key,
    Map<String, String>? headers,
  }) {
    requests.add(key ?? url);
    return original.future;
  }
}

Future<BuildContext> _mount(
  WidgetTester tester, {
  String language = 'en',
}) async {
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.build(AppColors.dark),
      locale: Locale(language),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        ...GlobalMaterialLocalizations.delegates,
      ],
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(disableAnimations: true),
        child: AppNotificationHost(child: child!),
      ),
      home: const Scaffold(),
    ),
  );
  await tester.pumpAndSettle();
  return tester.element(find.byType(Scaffold));
}

Future<void> _until(WidgetTester tester, bool Function() ready) async {
  for (var i = 0; i < 80 && !ready(); i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 5)),
    );
    await tester.pump(const Duration(milliseconds: 16));
  }
  expect(ready(), isTrue);
}

void main() {
  late _Images images;
  setUp(() {
    // Keep this test isolate off platform disk caches and network providers.
    images = _Images();
    CachedNetworkImageProvider.defaultCacheManager = images;
  });

  testWidgets('a revoked editor cannot open the menu or clear an image', (
    tester,
  ) async {
    final context = await _mount(tester, language: 'id');
    final loc = AppLocalizations.of(context);
    var allowed = false;
    Future<String?> edit() => NovaBannerEditor.edit(
      context,
      current: _url,
      banner: true,
      canEdit: () => allowed,
    );
    expect(await edit(), isNull);
    await tester.pumpAndSettle();
    expect(find.text(loc.reqDenied), findsOneWidget);
    expect(find.text(loc.ncDelete), findsNothing);
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();
    allowed = true;
    final pending = edit();
    await tester.pumpAndSettle();
    allowed = false;
    await tester.tap(find.text(loc.ncDelete));
    await tester.pumpAndSettle();
    expect(await pending, isNull);
    expect(find.text(loc.reqDenied), findsOneWidget);
    expect(images.requests, isEmpty);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('dismissing keeps the draft; only explicit removal clears it', (
    tester,
  ) async {
    final context = await _mount(tester);
    final loc = AppLocalizations.of(context);
    for (final banner in [true, false]) {
      Future<String?> edit() => NovaBannerEditor.edit(
        context,
        current: _url,
        banner: banner,
        canEdit: () => true,
      );
      final cancelled = edit();
      await tester.pumpAndSettle();
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(await cancelled, isNull);
      final removed = edit();
      await tester.pumpAndSettle();
      await tester.tap(find.text(loc.ncDelete));
      await tester.pumpAndSettle();
      expect(await removed, isEmpty);
    }
    expect(images.requests, isEmpty);
  });

  testWidgets(
    'cancelled replacement never resizes or overwrites the original',
    (tester) async {
      final context = await _mount(tester);
      final loc = AppLocalizations.of(context);
      const picker = MethodChannel('plugins.flutter.io/image_picker');
      final messenger = tester.binding.defaultBinaryMessenger;
      final picks = <MethodCall>[];
      messenger.setMockMethodCallHandler(picker, (call) async {
        picks.add(call);
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(picker, null));
      final pending = NovaBannerEditor.edit(
        context,
        current: _url,
        banner: true,
        canEdit: () => true,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text(loc.clanChangeBanner));
      await tester.pumpAndSettle();
      await tester.tap(find.text(loc.cbContinue));
      await tester.pumpAndSettle();
      expect(await pending, isNull);
      expect(picks.single.method, 'pickImage');
      expect(picks.single.arguments['imageQuality'], isNull);
      expect(picks.single.arguments['maxWidth'], isNull);
      expect(picks.single.arguments['requestFullMetadata'], isFalse);
      expect(images.requests, isEmpty);
      expect(find.byType(ProfileCropPage), findsNothing);
    },
  );

  for (final revoked in [false, true]) {
    testWidgets(
      revoked ? 'permission loss during cache lookup stops repositioning' : 'reposition opens the full cached image and back leaves it untouched',
      (tester) async {
        final context = await _mount(tester);
        final loc = AppLocalizations.of(context);
        var allowed = true;
        final pending = NovaBannerEditor.edit(
          context,
          current: _url,
          banner: true,
          canEdit: () => allowed,
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text(loc.naZoom));
        await tester.pumpAndSettle();
        expect(images.requests, [_url]);
        allowed = !revoked;
        images.original.complete(_Original());
        await tester.pumpAndSettle();
        if (revoked) {
          await _until(
            tester,
            () => find.text(loc.reqDenied).evaluate().isNotEmpty,
          );
          expect(find.byType(ProfileCropPage), findsNothing);
          expect(find.text(loc.reqDenied), findsOneWidget);
        } else {
          await _until(tester, () => find.byType(Slider).evaluate().isNotEmpty);
          final raw = find.byType(RawImage);
          final initial = tester.getSize(raw);
          await tester.tap(find.byType(Slider));
          await tester.pumpAndSettle();
          expect(tester.getSize(raw).width, greaterThan(initial.width));
          await tester.tap(find.byTooltip(loc.epReset));
          await tester.pumpAndSettle();
          expect(tester.getSize(raw), initial);
          await tester.binding.handlePopRoute();
          await tester.pumpAndSettle();
        }
        expect(await pending, isNull);
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  }

  testWidgets('the saved cover matches the panned viewport corner to corner', (
    tester,
  ) async {
    final context = await _mount(tester);
    final loc = AppLocalizations.of(context);
    final bytes = await tester.runAsync(() async {
      final recorder = ui.PictureRecorder();
      final canvas = ui.Canvas(recorder);
      canvas.drawColor(const Color(0xffff0000), BlendMode.src);
      // The initial crop is y=80..240. Move up one tenth of its height.
      canvas.drawRect(
        const Rect.fromLTWH(0, 64, 400, 160),
        Paint()..color = const Color(0xff00ff00),
      );
      final picture = recorder.endRecording();
      final image = await picture.toImage(400, 320);
      picture.dispose();
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      return data!.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
    });
    final result = Navigator.of(context).push<ProfileImage>(
      MaterialPageRoute(
        builder: (_) => ProfileCropPage(
          file: XFile.fromData(bytes!),
          banner: true,
          aspect: NovaProfileMetrics.bannerAspect,
        ),
      ),
    );
    await tester.pumpAndSettle();
    await _until(tester, () => find.byType(Slider).evaluate().isNotEmpty);
    await tester.tap(find.byTooltip(loc.epMoveUp));
    await tester.pumpAndSettle();
    final frame = find.ancestor(
      of: find.byType(RawImage),
      matching: find.byWidgetPredicate(
        (w) => w is GestureDetector && w.onScaleUpdate != null,
      ),
    );
    final visible = tester.getRect(frame);
    final imageRect = tester.getRect(find.byType(RawImage));
    expect(
      visible.width / visible.height,
      closeTo(NovaProfileMetrics.bannerAspect, .001),
    );
    expect(
      (visible.top - imageRect.top) * 320 / imageRect.height,
      closeTo(64, .001),
    );
    await tester.tap(find.text(loc.pcFitCover));
    await tester.pump();
    await _until(tester, () => find.byType(ProfileCropPage).evaluate().isEmpty);
    final saved = await result;
    await tester.runAsync(() async {
      final crop = await ImageCompressor.decodeProfileImage(saved!.bytes);
      try {
        expect(crop.width, 400);
        expect(crop.height, 160);
        final pixels = await crop.toByteData();
        expect(pixels!.getUint32(0), 0x00ff00ff);
        expect(pixels.getUint32(pixels.lengthInBytes - 4), 0x00ff00ff);
      } finally {
        crop.dispose();
      }
    });
  });

  testWidgets('a large fractional crop stays exact at the output size cap', (
    tester,
  ) async {
    await tester.runAsync(() async {
      final recorder = ui.PictureRecorder();
      ui.Canvas(recorder).drawColor(const Color(0xff405060), BlendMode.src);
      final picture = recorder.endRecording();
      final image = await picture.toImage(1612, 800);
      picture.dispose();
      final bytes = await ImageCompressor.cropProfileImage(
        image,
        const Rect.fromLTWH(.5, 32.25, 1601, 640.4),
        banner: true,
        aspect: NovaProfileMetrics.bannerAspect,
      );
      image.dispose();
      final decoded = await ImageCompressor.decodeProfileImage(bytes);
      try {
        expect(decoded.width / decoded.height, NovaProfileMetrics.bannerAspect);
        expect(decoded.width, lessThan(1601));
        expect(bytes.length, lessThanOrEqualTo(ImageCompressor.maxBytes));
      } finally {
        decoded.dispose();
      }
    });
  });

  test(
    'size limit is inclusive and a signed-out editor cannot upload',
    () async {
      Future<String?> failure(int size) async {
        final result = await MediaUploadService.uploadAvatarBytes(
          Uint8List(size),
          uid: 'former-owner',
          canEdit: () => true,
        );
        return result.code;
      }

      expect(await failure(0), 'empty-file');
      expect(await failure(ImageCompressor.maxBytes + 1), 'too-large');
      expect(await failure(ImageCompressor.maxBytes), 'no-auth');
    },
  );
}
