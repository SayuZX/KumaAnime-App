import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:crypto/crypto.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:kumaanime/core/app/runtimeDatas.dart';
import 'package:kumaanime/core/commons/enums/hiveEnums.dart';
import 'package:kumaanime/core/data/types.dart';
import 'package:kumaanime/core/messages/messageModels.dart';
import 'package:kumaanime/core/messages/nchatModels.dart';
import 'package:kumaanime/core/social/profile_effect.dart';
import 'package:kumaanime/core/social/userProfile.dart';
import 'package:kumaanime/features/nchat/profile/header.dart';
import 'package:kumaanime/features/nchat/profile/overview.dart' show ProfileBio;
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/cosmetics/animation/cosmetic_art.dart';
import 'package:kumaanime/features/cosmetics/animation/cosmetic_frame.dart';
import 'package:kumaanime/features/cosmetics/widgets/nova_nameplate.dart';
import 'package:kumaanime/features/cosmetics/services/cosmetic_cdn_service.dart';
import 'package:kumaanime/features/cosmetics/models/cosmetic_item.dart';
import 'package:kumaanime/features/avatar_decoration/avatar_decoration.dart';
import 'package:kumaanime/features/cosmetics/widgets/nova_profile_effect_overlay.dart';
import 'package:kumaanime/features/nchat/members/space_members.dart';
import 'package:kumaanime/features/nchat/settings/controllers/settings.dart';
import 'package:kumaanime/features/nchat/widgets/room_members.dart';
import 'package:kumaanime/features/profile/nova_default_avatar.dart';
import 'package:kumaanime/features/profile_customization/widgets/member_identity.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatBubbles.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatTiles.dart';
import 'package:material_ui/material_ui.dart';
import 'package:visibility_detector/visibility_detector.dart';

import 'fixtures/profile_effect_catalog.dart';
import 'nova_capture.dart';

Finder get _decorationImage => find.byWidgetPredicate(
  (w) => w is Image && w.image is AssetImage &&
      (w.image as AssetImage).assetName.startsWith('assets/decorations/'),
);

class _Account extends DecorationService {
  final projections = StreamController<DecorationSnapshot>.broadcast();
  String avatar = 'none', effect = 'none', plate = 'none';
  final stars = StreamController<Set<String>>.broadcast();
  final changes = StreamController<void>.broadcast();
  final saved = <String>[];
  bool premium = false;
  final grants = <String, DecorationGrant>{};
  bool reject = false;
  int watches = 0;

  @override
  DecorationSession get session => (uid: 'owner', member: true);
  @override
  Stream<Map<String, dynamic>?> config() => const Stream.empty();
  @override
  Stream<void> accessChanges(String path) =>
      path.startsWith('entitlements/') ? changes.stream : const Stream.empty();
  @override
  Stream<Set<String>> favorites(String uid) => stars.stream;
  @override
  Future<void> favorite(String uid, String id, bool add) async =>
      stars.add(add ? {id} : {});
  @override
  Stream<DecorationSnapshot?> selection(String uid) {
    watches++;
    if (uid == 'owner') return projections.stream;
    return Stream.value((
      avatar: (id: 'cat', until: null),
      effect: null,
      nameplate: null,
    ));
  }

  void publish(String id) {
    avatar = id;
    projections.add((
      avatar: (id: avatar, until: null),
      effect: (id: effect, until: null),
      nameplate: (id: plate, until: null),
    ));
  }

  @override
  Future<DecorationAccess> access(String uid) async => (
    access: {
      for (final item in await DecorationRepository().catalog())
        item.id: (
          allowed: free.contains(item.id) || premium,
          kind: free.contains(item.id) ? 'free' : 'premium',
        ),
      for (final item in NovaCosmeticCdnService.instance.catalog.value.values)
        item.id: (
          allowed: free.contains(item.id) || premium,
          kind: free.contains(item.id) ? 'free' : 'premium',
        ),
      ...grants,
    },
    refreshIn: null,
  );
  static const free = {'prisma', 'cat', aceEffect, 'headset', 'wraith'};
  @override
  Future<void> reset(String uid) async {
    effect = plate = 'none';
    publish('none');
  }

  @override
  Future<void> apply(String uid, String id, DecorationSlot slot) async {
    if (reject) throw Exception('denied');
    saved.add(id);
    if (slot == DecorationSlot.nameplate) {
      plate = id;
      publish(avatar);
    } else if (slot == DecorationSlot.effect) {
      effect = id;
      publish(avatar);
    } else {
      publish(id);
    }
  }
}

Widget _host(
  Widget child, {
  double scale = 1,
  bool reduce = false,
  String language = 'en',
}) => MaterialApp(
  debugShowCheckedModeBanner: false,
  theme: AppTheme.build(appTheme),
  locale: Locale(language),
  supportedLocales: AppLocalizations.supportedLocales,
  localizationsDelegates: const [
    AppLocalizations.delegate,
    ...GlobalMaterialLocalizations.delegates,
  ],
  builder: (context, page) => MediaQuery(
    data: MediaQuery.of(
      context,
    ).copyWith(disableAnimations: reduce, textScaler: TextScaler.linear(scale)),
    child: page!,
  ),
  home: Scaffold(body: Center(child: child)),
);

Future<void> _start(
  WidgetTester tester, {
  Size size = const Size(375, 812),
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.runAsync(DecorationCache.instance.load);
}

Future<void> _previewFrame(WidgetTester tester, Finder preview) async {
  // Native WebP decoding needs real event-loop time; the loading indicator
  // otherwise keeps the fake test clock ticking while the codec is pending.
  final fade = find.descendant(of: preview, matching: find.byType(FadeTransition));
  for (var i = 0; i < 30 && fade.evaluate().isEmpty; i++) {
    await tester.pump();
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );
  }
  await tester.pump();
  expect(fade, findsWidgets);
}

Future<void> _shot(WidgetTester tester, GlobalKey key, String name) async {
  if (!const bool.fromEnvironment('AVATAR_SCREENSHOTS')) return;
  await tester.runAsync(() async {
    final image =
        await (key.currentContext!.findRenderObject() as RenderRepaintBoundary)
            .toImage();
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    await File('output/avatar-v2/$name.png')
        .create(recursive: true)
        .then((file) => file.writeAsBytes(bytes!.buffer.asUint8List()));
  });
}

CosmeticItem _primeNameplates() {
  final cdn = NovaCosmeticCdnService.instance;
  const render = bool.fromEnvironment('NOVA_RENDER_CATALOG');
  if (render) {
    const base = 'output/cosmetics';
    final remote = CosmeticItem.decode(
      File('$base/manifests/catalog-v3.1.json').readAsBytesSync(),
    );
    final plates = remote.values.where(
      (i) => i.slot == DecorationSlot.nameplate,
    );
    final plate = plates.firstWhere((i) => i.title == 'Snow Day');
    for (final asset in [
      plate.motion,
      ...plates.take(25).map((i) => i.thumbnail),
    ]) {
      cdn.primeForTest(asset, File('$base/${asset.path}').readAsBytesSync());
    }
    cdn.catalog.value = remote;
    return plate;
  }
  CosmeticAsset prime(String folder, String path) {
    final bytes = File(path).readAsBytesSync();
    final hash = sha256.convert(bytes).toString();
    final asset = CosmeticAsset('$folder/$hash.webp', hash, bytes.length);
    cdn.primeForTest(asset, bytes);
    return asset;
  }

  final thumb = prime('thumbnails', 'assets/decorations/thumbnails/cat.webp');
  final motion = prime('nameplates', 'assets/decorations/animated/cat.webp');
  cdn.catalog.value = {
    for (final (key, title, collection) in [
      ('snow', 'Snow Day', 'Winter'),
      ('spring', 'Spring Day', 'Spring'),
    ])
      'nameplate_$key': CosmeticItem(
        'nameplate_$key',
        title,
        collection,
        DecorationSlot.nameplate,
        thumb,
        motion,
      ),
  };
  return cdn.catalog.value.values.first;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late _Account api;
  late DecorationController controller;
  final visibility = VisibilityDetectorController.instance;
  final interval = visibility.updateInterval;
  setUp(() async {
    visibility.updateInterval = Duration.zero;
    appTheme = AppColors.dark;
    currentUserSettings = SettingsModal(darkMode: true, cardScale: 1);
    final box = await Hive.openBox(
      HiveBox.kumaanime.boxName,
      bytes: Uint8List(0),
    );
    addTearDown(box.close);
    api = _Account();
    controller = DecorationController(api);
    DecorationController.testController = controller;
  });
  tearDown(() async {
    visibility.updateInterval = interval;
    DecorationController.testController = null;
    controller.dispose();
    await api.projections.close();
    await api.stars.close();
    await api.changes.close();
    NovaCosmeticCdnService.instance.catalog.value = const {};
  });

  testWidgets(
    'all V2 effects decode natively and loop to the transparent first frame',
    (tester) async {
      await _start(tester);
      final effects = DecorationCache.instance.catalog.values.where(
        (m) => m.id != 'wraith',
      );
      expect(effects.length, 16);
      expect(effects.fold<int>(0, (n, m) => n + m.frames), 1035);
      await tester.runAsync(() async {
        for (final effect in effects) {
          final codec = await ui.instantiateImageCodec(
            await File('assets/decorations/animated/${effect.id}.webp')
                .readAsBytes(),
          );
          expect(codec.frameCount, effect.frames, reason: effect.title);
          expect(codec.repetitionCount, -1);
          Uint8List? first;
          int time = 0;
          for (var i = 0; i <= codec.frameCount; i++) {
            final frame = await codec.getNextFrame();
            final image = frame.image;
            if (i == 0 || i == codec.frameCount) {
              expect((image.width, image.height), (288, 288));
              final data = (await image.toByteData())!.buffer.asUint8List();
              if (first == null) {
                first = data;
                expect([
                  for (var p = 3; p < data.length; p += 4) data[p],
                ], contains(0));
              } else {
                expect(data, orderedEquals(first), reason: effect.title);
              }
            }
            image.dispose();
            if (i < codec.frameCount) {
              time += frame.duration.inMicroseconds;
              expect(
                (time - effect.endMicros(i)).abs(),
                lessThanOrEqualTo(500),
                reason: '${effect.title} frame $i',
              );
            }
          }
          expect(time, effect.durationMs * 1000);
          codec.dispose();
        }
      });
      final headset = DecorationCache.instance.catalog['headset']!;
      expect(headset.endMicros(29 * 30 - 1), 29000000);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    '24–128 dp: photo centered at 5/6, presence on top, no lost taps',
    (tester) async {
      await _start(tester);
      int taps = 0;
      for (final size in <double>[24, 32, 40, 48, 64, 96, 128]) {
        await tester.pumpWidget(
          _host(
            GestureDetector(
              onTap: () => taps++,
              child: NovaAvatarDecoration(
                name: 'Nova',
                size: size,
                decorationId: 'cat',
                showPresence: true,
                isOnline: true,
              ),
            ),
            reduce: true,
          ),
        );
        final face = tester.getRect(find.byType(ClipOval));
        final overlay = tester.getRect(_decorationImage);
        expect(face.width, closeTo(size * 5 / 6, .001));
        expect(
          overlay,
          Rect.fromCenter(center: face.center, width: size, height: size),
        );
        expect(
          tester.getSize(find.byType(PresenceIndicator)).width,
          closeTo(.24 * size, .001),
        );
        await tester.tap(find.byType(NovaAvatarDecoration));
      }
      expect(taps, 7);
      expect(find.byType(CosmeticArt), findsNothing);
      await tester.pumpWidget(
        _host(
          const NovaAvatarDecoration(
            size: 48,
            imageUrl: 'data:invalid',
            name: 'Nova',
            decorationId: 'unknown',
          ),
        ),
      );
      expect(tester.getSize(find.byType(ClipOval)).width, 48);
      expect(find.byType(NovaDefaultAvatar), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'picker previews locked items, synchronizes changes, handles rejection, Apply, Cancel and Remove',
    (tester) async {
      await _start(tester);
      await tester.pumpWidget(
        _host(
          Builder(
            builder: (context) => TextButton(
              onPressed: () {
                Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const NovaCosmeticPicker(name: 'Nova'),
                  ),
                );
              },
              child: const Text('Open'),
            ),
          ),
          reduce: true,
        ),
      );
      Future<void> tap(Finder target) async {
        await tester.tap(target);
        await tester.pumpAndSettle();
      }

      await tap(find.text('Open'));
      await tap(find.byKey(const ValueKey('pearl')));
      expect(
        find.descendant(
          of: find.byType(DecorationDetails),
          matching: find.text('Black Hole'),
        ),
        findsOneWidget,
      );
      expect(find.text('Premium subscribers only'), findsOneWidget);
      expect(controller.canApply('pearl'), false);
      await tap(find.byTooltip('Add to favorites'));
      expect(controller.favorites, {'pearl'});
      await tap(find.text('Cancel'));
      expect(api.saved, isEmpty);
      expect(find.byType(DecorationDetails), findsNothing);
      await tap(find.byKey(const ValueKey('pearl')));
      api.premium = true;
      api.changes.add(null);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 160));
      await tester.pumpAndSettle();
      expect(controller.canApply('pearl'), true);
      api.reject = true;
      await tap(find.text('Apply'));
      expect(controller.selectedId, 'none');
      expect(
        find.descendant(
          of: find.byType(DecorationDetails),
          matching: find.text('Black Hole'),
        ),
        findsOneWidget,
      );
      api.reject = false;
      await tap(find.text('Apply'));
      expect(controller.selectedId, 'pearl');
      expect(find.text('Equipped'), findsOneWidget);
      await tap(find.byKey(const ValueKey('pearl')));
      expect(controller.selectedId, 'pearl');
      await tap(find.text('Remove'));
      expect(api.saved, ['pearl', 'none']);
      expect(controller.selectedId, 'none');
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'live selections stay isolated, pause offscreen, respect preferences and interaction',
    (tester) async {
      await _start(tester);
      final scroll = ScrollController();
      addTearDown(scroll.dispose);
      await tester.pumpWidget(
        _host(
          SizedBox(
            height: 120,
            child: SingleChildScrollView(
              controller: scroll,
              child: const Column(
                children: [
                  Row(
                    children: [
                      FluentAvatar(
                        userId: 'owner',
                        avatar: '',
                        name: 'A',
                        size: 48,
                        inChat: true,
                      ),
                      FluentAvatar(
                        userId: 'owner',
                        avatar: '',
                        name: 'A',
                        size: 48,
                        onProfile: true,
                      ),
                      FluentAvatar(
                        userId: 'friend',
                        avatar: '',
                        name: 'B',
                        size: 48,
                        inChat: true,
                      ),
                    ],
                  ),
                  SizedBox(height: 400),
                ],
              ),
            ),
          ),
        ),
      );
      Future<void> settle() async {
        for (var i = 0; i < 4; i++) {
          await tester.pump();
        }
      }

      api.publish('cat');
      await settle();
      expect(_decorationImage, findsNWidgets(3));
      expect(find.byType(NovaDefaultAvatar), findsNWidgets(3));
      expect(api.watches, 2);
      api.publish('headset');
      await settle();
      expect(find.byType(CosmeticArt), findsNothing);
      expect(
        tester
            .widgetList<NovaAvatarDecoration>(find.byType(NovaAvatarDecoration))
            .map((w) => w.decorationId),
        ['headset', 'headset', 'cat'],
      );
      scroll.jumpTo(200);
      await settle();
      expect(find.byType(CosmeticArt), findsNothing);
      scroll.jumpTo(0);
      await settle();
      expect(find.byType(CosmeticArt), findsNothing);
      await controller.updatePreferences(
        const DecorationPreferences(motion: DecorationMotion.profileOnly),
      );
      await settle();
      expect(find.byType(CosmeticArt), findsNothing);
      await controller.updatePreferences(
        const DecorationPreferences(showInChat: false),
      );
      await settle();
      expect(tester.getSize(find.byType(ClipOval).first).width, 48);
      expect(find.byType(CosmeticArt), findsNothing);
      await controller.updatePreferences(
        const DecorationPreferences(motion: DecorationMotion.interaction),
      );
      await settle();
      expect(find.byType(CosmeticArt), findsNothing);
      await tester.tap(find.byType(FluentAvatar).first);
      await settle();
      expect(find.byType(CosmeticArt), findsNothing);
      await tester.pump(const Duration(seconds: 1));
      expect(find.byType(CosmeticArt), findsNothing);
      await controller.updatePreferences(
        const DecorationPreferences(batterySaver: true),
      );
      await settle();
      expect(api.readPreferences().batterySaver, true);
      expect(find.byType(CosmeticArt), findsNothing);
      await controller.updatePreferences(
        const DecorationPreferences(enabled: false),
      );
      await settle();
      expect(_decorationImage, findsNothing);
      expect(find.byType(NovaDefaultAvatar), findsNWidgets(3));
      await tester.pumpWidget(const SizedBox());
      expect(find.byType(CosmeticArt), findsNothing);
    },
  );

  testWidgets(
    'chat: 300 messages, visible avatars share one stream without animation decoders',
    (tester) async {
      await _start(tester);
      final scroll = ScrollController();
      addTearDown(scroll.dispose);
      await tester.pumpWidget(
        _host(
          ListView.builder(
            controller: scroll,
            itemCount: 300,
            itemBuilder: (_, i) => NChatBubble(
              message: ChatMessage(
                id: 'm$i',
                senderId: 'friend',
                text: 'Message $i',
              ),
              delivery: NChatDelivery.sent,
              mine: false,
              showSender: true,
              showTail: true,
              senderName: 'Arum',
            ),
          ),
        ),
      );
      for (var i = 0; i < 4; i++) {
        await tester.pump();
      }
      expect(find.byType(CosmeticArt), findsNothing);
      expect(find.byType(NovaNameplate), findsNothing);
      final watch = Stopwatch()..start();
      for (int frame = 1; frame <= 45; frame++) {
        scroll.jumpTo(80.0 * frame);
        await tester.pump(const Duration(milliseconds: 16));
      }
      watch.stop();
      expect(api.watches, 2);
      expect(find.text('Message 0', findRichText: true), findsNothing);
      expect(find.byType(CosmeticArt), findsNothing);
      expect(find.byType(NovaNameplate), findsNothing);
      debugPrint(
        'Chat viewport: 45 steps, ${watch.elapsedMilliseconds}ms debug test, ${find.byType(FluentAvatar).evaluate().length} visible avatars',
      );
      await tester.pumpWidget(const SizedBox());
      expect(find.byType(CosmeticArt), findsNothing);
    },
  );

  test(
    'V2 transparencies match originals and precomposed Nova avatars',
    () async {
      final manifest = jsonDecode(
        File('assets/decorations/manifest.json').readAsStringSync(),
      );
      for (final row in manifest['items']) {
        final id = row['id'];
        const root = 'test/fixtures/nova_avatar_v2';
        final original = File('$root/original/$id.png').readAsBytesSync();
        expect(
          sha256.convert(original).toString(),
          row['sourceSha256'],
          reason: id,
        );
        final example = await ui.instantiateImageCodec(
          File('$root/avatars/$id.webp').readAsBytesSync(),
        );
        try {
          expect(example.frameCount, row['frames'], reason: id);
          expect(example.repetitionCount, -1, reason: id);
        } finally {
          example.dispose();
        }
      }
    },
  );

  testWidgets(
    'effect expiration keeps avatar active with one shared subscription',
    (tester) async {
      // Register inside the widget test's clock zone so pump advances expiry.
      final account = _Account();
      final selections = DecorationSelections(account)..bind('owner');
      final avatar = selections.retain('owner');
      final effect = selections.retain('owner', slot: DecorationSlot.effect);
      final plate = selections.retain('owner', slot: DecorationSlot.nameplate);
      account.projections.add((
        avatar: (id: 'cat', until: null),
        nameplate: (id: 'nameplate_cloud', until: null),
        effect: (
          id: sweetheartEffect,
          until: DateTime.now().add(const Duration(seconds: 2)),
        ),
      ));
      await tester.pump();
      expect(effect.value, sweetheartEffect);
      expect(account.watches, 1);
      await tester.pump(const Duration(seconds: 3));
      expect(effect.value, 'none');
      expect(avatar.value, 'cat');
      expect(plate.value, 'nameplate_cloud');
      selections.release('owner');
      selections.release('owner');
      selections.release('owner');
      await account.projections.close();
      await account.stars.close();
      await account.changes.close();
    },
  );

  testWidgets('old selections and URLs fall back without hiding the plate', (
    tester,
  ) async {
    await _start(tester);
    api.effect = 'effect_sakura';
    api.plate = 'nameplate_cloud';
    api.publish('nova_fern');
    await tester.pumpWidget(
      _host(
        const FluentAvatar(
          userId: 'owner',
          avatar: '',
          name: 'Nova',
          decorationId: 'nova_fern',
          decorationUrl: 'https://cdn.example.test/old.webp',
        ),
      ),
    );
    await tester.pump();
    expect(controller.selectedId, 'none');
    expect(controller.selectedEffectId, 'none');
    expect(controller.selectedNameplateId, 'nameplate_cloud');
    expect(tester.getSize(find.byType(ClipOval)).width, 48);
    expect(find.byType(NovaDefaultAvatar), findsOneWidget);
    expect(tester.widget<Image>(find.byType(Image)).image, isA<AssetImage>());
    expect(find.byType(CosmeticArt), findsNothing);
    expect(tester.binding.transientCallbackCount, 0);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
    'filter owned, search and independently equip or remove a profile effect',
    (tester) async {
      await _start(tester);
      primeProfileEffects();
      api.publish('prisma');
      await tester.pumpWidget(
        _host(const NovaCosmeticPicker(name: 'Ray'), reduce: true),
      );
      await tester.pumpAndSettle();
      Future<void> tap(Finder finder) async {
        await tester.ensureVisible(finder);
        await tester.tap(finder);
        await tester.pumpAndSettle();
      }

      await tap(find.byTooltip('Filter collection'));
      await tap(find.text('Owned'));
      await tap(find.text('Show results'));
      expect(find.byKey(const ValueKey('prisma')), findsOneWidget);
      expect(find.byKey(const ValueKey('pearl')), findsNothing);
      await tap(find.text('Profile Effects'));
      expect(find.byKey(const ValueKey(sweetheartEffect)), findsNothing);
      await tap(find.byKey(const ValueKey(aceEffect)));
      expect(
        find.descendant(
          of: find.byType(DecorationDetails),
          matching: find.byType(NovaProfileEffectOverlay),
        ),
        findsOneWidget,
      );
      await tap(find.text('Apply'));
      expect(controller.selectedEffectId, aceEffect);
      expect(controller.selectedId, 'prisma');
      await tap(find.byKey(const ValueKey(aceEffect)));
      await tap(find.text('Remove effect'));
      expect(controller.selectedEffectId, 'none');
      expect(controller.selectedId, 'prisma');
      await tap(find.byType(ActionChip));
      await tap(find.byTooltip('Search'));
      await tester.enterText(find.byType(TextField), 'mIsSiNg');
      await tester.pumpAndSettle();
      expect(find.text('No matching decorations.'), findsOneWidget);
      await tester.enterText(find.byType(TextField), '  sweetheart  ');
      await tester.pumpAndSettle();
      expect(find.text('Sweetheart Bundle'), findsOneWidget);
      expect(find.text('ACE Bundle'), findsNothing);
      await tap(find.text('Avatar Decorations'));
      await tester.enterText(find.byType(TextField), 'Nature');
      await tester.pumpAndSettle();
      expect(find.text('No matching decorations.'), findsOneWidget);
      await tester.enterText(find.byType(TextField), 'Fantasy');
      await tester.pumpAndSettle();
      await tap(find.byType(DecorationBanner));
      expect(find.text('Nova Wraith'), findsOneWidget);
      await tap(find.byTooltip('Back'));
      await tap(find.byTooltip('Filter collection'));
      expect(find.text('Seasonal'), findsNothing);
      expect(find.text('Nature'), findsNothing);
      await tap(find.text('Anime'));
      await tap(find.text('Show results'));
      expect(find.text('Cat Ears'), findsOneWidget);
      expect(find.text('Nova Wraith'), findsNothing);
      await tap(find.byKey(const ValueKey('cat')));
      await tap(find.text('Apply'));
      expect(controller.selectedId, 'cat');
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'WebP preview preserves source aspect, fades by six seconds and only replays explicitly',
    (tester) async {
      await _start(tester);
      const full = bool.fromEnvironment('NOVA_RENDER_CATALOG');
      final cdn = NovaCosmeticCdnService.instance;
      final still = File('assets/decorations/thumbnails/headset.webp')
          .readAsBytesSync();
      final animated = File('assets/decorations/animated/headset.webp')
          .readAsBytesSync();
      CosmeticAsset asset(Uint8List bytes) => CosmeticAsset(
        'headset',
        sha256.convert(bytes).toString(),
        bytes.length,
      );
      final items = full
          ? CosmeticItem.decode(
              File('output/cosmetics/manifests/catalog-v3.1.json')
                  .readAsBytesSync(),
            )
          : null;
      final key = GlobalKey();
      for (final slot in [DecorationSlot.effect, DecorationSlot.nameplate]) {
        final item =
            items?.values.firstWhere((item) => item.slot == slot) ??
            CosmeticItem(
              '${slot.name}_sky',
              'Sky',
              'Sky',
              slot,
              asset(still),
              asset(animated),
            );
        for (final ref in [item.motion, item.thumbnail]) {
          cdn.primeForTest(
            ref,
            full
                ? File('output/cosmetics/${ref.path}').readAsBytesSync()
                : ref == item.motion
                ? animated
                : still,
          );
        }
        final rss = ProcessInfo.currentRss;
        Widget page(int play, {bool reduced = false}) => _host(
          RepaintBoundary(
            key: key,
            child: SizedBox(
              width: 352,
              height: slot == DecorationSlot.effect ? 780 : 66,
              child: CosmeticArt(
                item: item,
                animate: true,
                showStill: false,
                playId: (item.id, play),
              ),
            ),
          ),
          reduce: reduced,
        );
        final motion = find.byType(
          slot == DecorationSlot.effect ? CosmeticFrame : RawImage,
        );
        Future<void> start() async {
          for (var i = 0; i < 12; i++) {
            await tester.pump();
            await tester.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 12)),
            );
            if (motion.evaluate().isNotEmpty &&
                tester.binding.transientCallbackCount > 0)
              break;
          }
          await tester.pump();
          expect(tester.binding.transientCallbackCount, greaterThan(0));
        }

        await tester.pumpWidget(page(1));
        await start();
        for (var frame = 0; frame < 15; frame++) {
          await tester.pump(const Duration(milliseconds: 40));
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 5)),
          );
        }
        if (slot == DecorationSlot.effect) {
          final frame = tester.getRect(motion);
          final viewport = tester.getRect(find.byKey(key));
          expect(
            (frame.topCenter - viewport.topCenter).distance,
            lessThan(.001),
          );
          expect(frame.width, closeTo(viewport.width, .001));
          final source = tester.widget<CosmeticFrame>(motion).image;
          expect(frame.width / frame.height, closeTo(source.width / source.height, .0001));
        }
        if (full) await _shot(tester, key, 'v31-${slot.name}');
        final during = ProcessInfo.currentRss;
        await tester.pump(const Duration(milliseconds: 5400));
        await tester.pump();
        expect(tester.binding.transientCallbackCount, 0);
        await tester.pumpWidget(page(1));
        await tester.pumpAndSettle();
        expect(motion, findsNothing);
        await tester.pumpWidget(page(2));
        await start();
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
        await tester.pump();
        expect(tester.binding.transientCallbackCount, 0);
        await tester.pumpWidget(page(3, reduced: true));
        await tester.pump();
        expect(tester.binding.transientCallbackCount, 0);
        await tester.pumpWidget(const SizedBox());
        debugPrint(
          'V3.1 ${slot.name}: test RSS before=$rss during=$during disposed=${ProcessInfo.currentRss}',
        );
      }
    },
  );

  testWidgets('chat visibility persists independently of avatar visibility and live member lists', (tester) async {
    await _start(tester);
    final plate = _primeNameplates();
    if (const String.fromEnvironment('NOVA_CAPTURE_DIR').isNotEmpty) {
      await tester.runAsync(loadNovaFonts);
    }
    final box = Hive.box(HiveBox.kumaanime.boxName);
    final settings = NChatSettings.instance..attach(box, null);
    addTearDown(settings.detach);
    await controller.updatePreferences(const DecorationPreferences(showInChat: false));
    const person = {'uid': 'owner', 'nickname': 'Arum', 'username': 'arum', 'clanTag': 'LUN', 'level': '9'};
    Widget rows() => _host(
      Column(children: [
        const NChatBubble(
          message: ChatMessage(id: 'first', senderId: 'owner', text: 'Hi'),
          mine: true,
          delivery: NChatDelivery.sent,
          showSender: true,
          senderName: 'Arum',
          roomSender: RoomSender(person, '', '', null),
        ),
        NovaMemberTile(member: person, onTap: () {}),
        const MemberIdentity.row(
          uid: 'owner',
          name: 'Arum',
          verified: false,
          clanTag: 'LUN',
          subtitle: '@arum',
          rank: 3,
          level: 9,
          avatar: FluentAvatar(userId: 'owner', name: 'Arum', avatar: ''),
        ),
      ]),
      reduce: true,
    );
    await tester.pumpWidget(rows());
    api.plate = plate.id;
    api.publish('none');
    await tester.pumpAndSettle();
    expect(api.watches, 1);
    expect(find.byType(CosmeticArt), findsNWidgets(3));
    for (final element in find.byType(CosmeticArt).evaluate()) {
      final art = find.byWidget(element.widget);
      final edge = find.descendant(of: art, matching: find.byType(ClipRRect));
      final frame = tester.getRect(edge);
      expect(frame.width, greaterThanOrEqualTo(140));
      expect(frame.height, greaterThanOrEqualTo(26));
      final radii = tester.widget<ClipRRect>(edge).borderRadius.resolve(TextDirection.ltr);
      expect(radii.topRight.x, greaterThan(0));
      expect(radii.bottomRight, radii.topRight);
      expect(radii.topLeft, Radius.zero);
      for (final tag in find.text('LUN').evaluate()) {
        expect(frame.overlaps(tester.getRect(find.byWidget(tag.widget))), isFalse);
      }
    }
    expect(find.text('#3'), findsOneWidget);
    expect(find.text('LUN'), findsNWidgets(3));
    final loc = AppLocalizations.of(tester.element(find.byType(NovaMemberTile)));
    expect(find.text(loc.ncLevel(9)), findsNWidgets(2));
    if (const String.fromEnvironment('NOVA_CAPTURE_DIR').isNotEmpty) {
      for (final element in find.byType(Image).evaluate().toList()) {
        final provider = (element.widget as Image).image;
        await tester.runAsync(() => precacheImage(provider, element));
      }
      await tester.pumpAndSettle();
      await captureNova(tester, 'chat-member-identity');
    }
    await tester.pumpWidget(_host(const DecorationSettings(name: 'Arum'), reduce: true));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Show nameplates in chat'));
    await tester.pumpAndSettle();
    expect(settings.flag('showNameplatesInChat'), isFalse);
    await tester.tap(find.text('Show avatar decorations in chat'));
    await tester.pumpAndSettle();
    expect(api.readPreferences().showInChat, isTrue);
    settings.detach();
    settings.attach(box, null);
    expect(settings.flag('showNameplatesInChat'), isFalse);
    await tester.pumpWidget(rows());
    await tester.pumpAndSettle();
    expect(find.byType(CosmeticArt), findsNWidgets(2));
    expect(find.descendant(of: find.byType(NChatBubble), matching: find.byType(CosmeticArt)), findsNothing);
    expect(find.text('Arum'), findsNWidgets(3));
    api.plate = 'none';
    api.publish('none');
    await tester.pumpAndSettle();
    expect(find.byType(CosmeticArt), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('nameplate stills load only in the visible part of a cached list', (tester) async {
    await _start(tester);
    final plate = _primeNameplates();
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    await tester.pumpWidget(_host(SizedBox(
      height: 80,
      child: ListView.builder(
        controller: scroll,
        itemCount: 3,
        itemExtent: 80,
        itemBuilder: (_, index) => NovaNameplate.preview(
          previewId: plate.id,
          animate: false,
          child: Text('Member $index'),
        ),
      ),
    )));
    Finder still(int index) => find.descendant(
      of: find.ancestor(
        of: find.text('Member $index', skipOffstage: false),
        matching: find.byType(NovaNameplate, skipOffstage: false),
      ),
      matching: find.byType(Image, skipOffstage: false),
      skipOffstage: false,
    );
    await tester.pumpAndSettle();
    expect(find.text('Member 1', skipOffstage: false), findsOneWidget);
    expect(still(0), findsOneWidget);
    expect(still(1), findsNothing);
    scroll.jumpTo(80);
    await tester.pumpAndSettle();
    expect(still(0), findsNothing);
    expect(still(1), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('chat entrance is bounded, remembers recycled groups and replays only on a tap', (tester) async {
    await _start(tester);
    final plate = _primeNameplates();
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    var taps = 0;
    Widget list({bool reduced = false}) => _host(
      ListView.builder(
        itemCount: 300,
        itemExtent: 68,
        controller: scroll,
        itemBuilder: (context, index) => GestureDetector(
          onTap: () => taps++,
          child: NovaNameplate(
            uid: 'owner',
            inChat: true,
            animate: true,
            chatEntryId: 'run-$index',
            child: Align(alignment: Alignment.centerLeft, child: Text('Sender $index')),
          ),
        ),
      ),
      reduce: reduced,
    );
    final fades = find.descendant(of: find.byType(CosmeticArt), matching: find.byType(FadeTransition));
    Future<void> waitFor(int count) async {
      for (var n = 0; n < 50 && fades.evaluate().length != count; n++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 8)));
        await tester.pump();
      }
      expect(fades, findsNWidgets(count));
    }
    await tester.pumpWidget(list());
    api.plate = plate.id;
    api.publish('none');
    await tester.pump();
    await tester.pump();
    await waitFor(6); // Three simultaneous crossfades, not 300 decoders.
    expect(api.watches, 1);
    expect(find.byType(NovaNameplate).evaluate().length, lessThan(30));
    scroll.jumpTo(68.0 * 100);
    await tester.pump();
    await tester.pump();
    await waitFor(6);
    scroll.jumpTo(0);
    await tester.pump();
    await tester.pump();
    await tester.pumpAndSettle();
    expect(fades, findsNothing);
    expect(find.descendant(of: find.byType(CosmeticArt), matching: find.byType(Image)), findsWidgets);
    await tester.tap(find.text('Sender 0'));
    await tester.pump();
    await waitFor(2);
    expect(taps, 1);
    await tester.pump(const Duration(seconds: 6));
    await tester.pump();
    expect(fades, findsNothing);
    await tester.pumpWidget(list(reduced: true));
    await tester.tap(find.text('Sender 0'));
    await tester.pumpAndSettle();
    expect(fades, findsNothing);
    expect(taps, 2);
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
    expect(tester.binding.transientCallbackCount, 0);
  });

  testWidgets(
    'nameplate follows live identity, not group ownership or recycled rows',
    (tester) async {
      await _start(tester);
      final plate = _primeNameplates();
      var opened = false;
      Widget rows(String peer) => _host(
        Column(
          children: [
            NChatConversationTile(
              name: 'Arum',
              userId: peer,
              preview: 'Latest episode',
              time: '21:40',
              onTap: () => opened = true,
            ),
            NChatContactTile(
              name: 'Arum',
              userId: peer,
              subtitle: '@arum',
              onTap: () {},
            ),
            NChatConversationTile(
              name: 'Cinema',
              userId: peer,
              kind: NChatKind.group,
              preview: 'Showing now',
              time: '21:41',
              onTap: () {},
            ),
          ],
        ),
        scale: 1.5,
      );
      await tester.pumpWidget(rows('owner'));
      api.plate = plate.id;
      api.publish('none');
      await tester.pumpAndSettle();
      expect(api.watches, 1);
      final plates = find.byType(CosmeticArt);
      expect(plates, findsNWidgets(2));
      for (final art in tester.widgetList<CosmeticArt>(plates)) {
        expect(art.item.id, plate.id);
        expect(art.thumbnail, isTrue);
        expect(art.animate, isFalse);
      }
      final background = tester.getRect(plates.first);
      expect(background.contains(tester.getCenter(find.text('Arum', findRichText: true).first)), isTrue);
      expect(background.overlaps(tester.getRect(find.text('Latest episode'))), isFalse);
      expect(background.overlaps(tester.getRect(find.text('21:40'))), isFalse);
      expect(background.overlaps(tester.getRect(find.byType(FluentAvatar).first)), isFalse);
      await tester.tap(find.text('Latest episode'));
      expect(opened, isTrue);
      api.plate = 'none';
      api.publish('none');
      await tester.pumpAndSettle();
      expect(plates, findsNothing);
      api.plate = plate.id;
      api.publish('none');
      await tester.pumpAndSettle();
      await tester.pumpWidget(rows('friend'));
      await tester.pumpAndSettle();
      expect(plates, findsNothing);
      expect(api.watches, 2);
      await tester.pumpWidget(const SizedBox());
      expect(tester.binding.transientCallbackCount, 0);
    },
  );

  testWidgets('exclusive grants filter independently from ownership and lock state', (tester) async {
    await _start(tester);
    primeProfileEffects();
    api.grants[aceEffect] = (allowed: false, kind: 'event');
    api.grants[sweetheartEffect] = (allowed: true, kind: 'achievement');
    await controller.refresh();
    Iterable<String> matches(DecorationFilter filter) => controller
        .groupsFor(DecorationSlot.effect, filter: filter)
        .expand((group) => group)
        .map((item) => item.id);
    expect(matches(DecorationFilter.exclusive), [aceEffect, sweetheartEffect]);
    expect(matches(DecorationFilter.premium), isEmpty);
    expect(matches(DecorationFilter.owned), [sweetheartEffect]);
    expect(matches(DecorationFilter.locked), [aceEffect]);
    expect(controller.canApply(aceEffect), isFalse);
  });

  testWidgets('effect comparison keeps the private draft, theme and avatar until Apply', (tester) async {
    await _start(tester);
    primeProfileEffects();
    if (const String.fromEnvironment('NOVA_CAPTURE_DIR').isNotEmpty) {
      await tester.runAsync(loadNovaFonts);
    }
    final profile = UserProfile(
      displayName: 'Alya Rose',
      username: 'alyarose',
      bio: 'Reading a new chapter',
      customStatus: 'Online',
      bannerSeed: 73,
      profileEffect: const ProfileEffectSettings(seconds: 4, intensity: .6),
    );
    String? chosen;
    await tester.pumpWidget(_host(Builder(builder: (context) => TextButton(
      onPressed: () => Navigator.push<void>(context, MaterialPageRoute(
        builder: (_) => NovaCosmeticPicker(
          initialSlot: DecorationSlot.effect,
          initialId: sweetheartEffect,
          profile: profile,
          selection: (slot) => slot == DecorationSlot.avatar ? 'cat' : 'none',
          onSelect: (id) => chosen = id,
        ),
      )),
      child: const Text('Edit'),
    )), reduce: true));
    Future<void> tap(Finder finder) async {
      await tester.ensureVisible(finder);
      await tester.tap(finder);
      await tester.pumpAndSettle();
    }
    await tap(find.text('Edit'));
    await tap(find.byKey(const ValueKey(aceEffect)));
    final header = find.byType(NChatProfileHeader);
    NovaProfileEffectOverlay effect() => tester.widget(find.byType(NovaProfileEffectOverlay));
    expect(tester.widget<NChatProfileHeader>(header).profile, same(profile));
    expect(find.text('@alyarose'), findsOneWidget);
    expect(tester.widget<ProfileBio>(find.byType(ProfileBio)).text, profile.bio);
    expect(tester.widget<NovaAvatarDecoration>(find.byType(NovaAvatarDecoration)).decorationId, 'cat');
    expect(effect().effectId, aceEffect);
    expect(effect().duration, Duration.zero);
    expect(effect().intensity, .6);
    if (const String.fromEnvironment('NOVA_CAPTURE_DIR').isNotEmpty) {
      for (final element in find.byType(Image).evaluate()) {
        final image = (element.widget as Image).image;
        await tester.runAsync(() => precacheImage(image, element));
      }
      await tester.pumpAndSettle();
      await captureNova(tester, 'profile-effect-detail');
    }
    await tap(find.text('Before'));
    expect(effect().effectId, sweetheartEffect);
    expect(tester.widget<AppButton>(find.widgetWithText(AppButton, 'Apply')).onPressed, isNull);
    await tap(find.text('After'));
    await tap(find.byTooltip('Light mode preview'));
    expect(tester.element(header).appColors.isDark, isFalse);
    expect(tester.element(find.byType(DecorationDetails)).appColors.isDark, isTrue);
    await tap(find.byTooltip('Fullscreen preview'));
    expect(find.text('Apply'), findsNothing);
    expect(effect().effectId, aceEffect);
    await captureNova(tester, 'profile-effect-fullscreen');
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(chosen, isNull);
    await tap(find.text('Apply'));
    expect(chosen, aceEffect);
    expect(api.saved, isEmpty);
    expect(controller.selectedEffectId, 'none');
    await tester.pumpWidget(const SizedBox());
  });
  testWidgets('mixed favorites stage the tapped slot, not the opening slot', (
    tester,
  ) async {
    await _start(tester);
    primeProfileEffects();
    final draft = {DecorationSlot.avatar: 'cat', DecorationSlot.effect: aceEffect};
    Map<DecorationSlot, String>? changes;
    await tester.pumpWidget(_host(Builder(builder: (context) => TextButton(
      onPressed: () => Navigator.push<void>(context, MaterialPageRoute(
        builder: (_) => NovaCosmeticPicker(
          name: 'Ray',
          selection: (slot) => draft[slot] ?? 'none',
          onDraft: (value) => changes = value,
        ),
      )),
      child: const Text('Edit'),
    )), reduce: true));
    Future<void> tap(Finder finder) async {
      await tester.ensureVisible(finder);
      await tester.tap(finder);
      await tester.pumpAndSettle();
    }

    await tap(find.text('Edit'));
    api.stars.add({'cat', aceEffect, sweetheartEffect});
    await tester.pumpAndSettle();
    await tap(find.text('Favorites'));
    expect(find.text('Equipped'), findsNWidgets(2));
    await tap(find.byKey(const ValueKey(aceEffect)));
    await tap(find.text('Remove effect'));
    expect(changes, {DecorationSlot.effect: 'none'});
    expect(api.saved, isEmpty);
    expect(controller.selectedEffectId, 'none');

    await tap(find.text('Edit'));
    await tap(find.byTooltip('Reset'));
    await tap(find.text('Reset'));
    expect(changes, {DecorationSlot.avatar: 'none', DecorationSlot.effect: 'none'});
    expect(api.saved, isEmpty);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('favorite cards sort collections by their source release IDs', (
    tester,
  ) async {
    await _start(tester);
    primeProfileEffects();
    await tester.pumpWidget(_host(const NovaCosmeticPicker(
      initialSlot: DecorationSlot.effect,
      name: 'Ray',
    ), reduce: true));
    await tester.pumpAndSettle();
    Future<void> tap(Finder finder) async {
      await tester.ensureVisible(finder);
      await tester.tap(finder);
      await tester.pumpAndSettle();
    }
    final ace = find.byKey(const ValueKey(aceEffect));
    final sweetheart = find.byKey(const ValueKey(sweetheartEffect));
    await tap(find.byTooltip('Sort'));
    await tap(find.text('Collections A–Z'));
    expect(tester.getTopLeft(sweetheart).dy, lessThan(tester.getTopLeft(ace).dy));
    await tap(find.byTooltip('Sort'));
    await tap(find.text('Newest collections'));
    expect(tester.getTopLeft(sweetheart).dy, lessThan(tester.getTopLeft(ace).dy));
    await tap(find.descendant(of: sweetheart, matching: find.byTooltip('Add to favorites')));
    expect(controller.favorites, {sweetheartEffect});
    await tap(find.text('Favorites'));
    expect(ace, findsNothing);
    expect(sweetheart, findsOneWidget);
    await tap(find.byTooltip('Remove from favorites'));
    expect(sweetheart, findsNothing);
    expect(find.text('Tap the heart on a decoration to save it here.'), findsOneWidget);
    await tap(find.text('My Collection'));
    expect(find.byKey(const ValueKey('prisma')), findsOneWidget);
    await tap(find.byTooltip('Search'));
    await tester.enterText(find.byType(TextField), 'bundle');
    await tester.pumpAndSettle();
    expect(ace, findsOneWidget);
    expect(sweetheart, findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('the open effect shelf follows late catalog publication without granting access', (tester) async {
    await _start(tester);
    await tester.pumpWidget(_host(const NovaCosmeticPicker(initialSlot: DecorationSlot.effect), reduce: true));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey(aceEffect)), findsNothing);
    primeProfileEffects();
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey(aceEffect)), findsOneWidget);
    expect(controller.canApply(aceEffect), isFalse);
    await controller.refresh();
    await tester.pumpAndSettle();
    expect(controller.canApply(aceEffect), isTrue);
    expect(controller.canApply(sweetheartEffect), isFalse);
    await tester.pumpWidget(const SizedBox());
  });

  test('a cached originals pin survives sign-in without a legacy manifest or an explicit host', () async {
    final pin = sha256.convert([1, 2, 3]).toString();
    await api.rememberCatalogConfig({'originalsSha256': pin});
    expect(api.cachedCatalogConfig(), {'originalsSha256': pin});
    await api.rememberCatalogConfig({'enabled': false, 'originalsSha256': pin});
    expect(api.cachedCatalogConfig(), {'enabled': false});
  });

  testWidgets('picker tracks catalog replacements, grants and draft overrides', (
    tester,
  ) async {
    await _start(tester);
    primeProfileEffects();
    final cdn = NovaCosmeticCdnService.instance;
    const slot = DecorationSlot.effect;
    final ace = cdn.catalog.value[aceEffect]!;
    final other = cdn.catalog.value[sweetheartEffect]!;
    Iterable<String> ids({
      DecorationFilter filter = DecorationFilter.all,
      String? draftId,
    }) => controller
        .groupsFor(slot, filter: filter, draftId: draftId)
        .expand((group) => group)
        .map((item) => item.id);

    await controller.refresh();
    expect(ids(), [ace.id, other.id]);
    expect(controller.productFor(slot, other.id)?.title, other.title);
    expect(controller.productFor(DecorationSlot.avatar, other.id), isNull);
    expect(ids(filter: DecorationFilter.locked), [other.id]);
    expect(ids(filter: DecorationFilter.locked, draftId: other.id), isEmpty);
    expect(ids(filter: DecorationFilter.equipped, draftId: other.id), [other.id]);
    expect(ids(filter: DecorationFilter.equipped), isEmpty);

    api.premium = true;
    await controller.refresh();
    expect(ids(filter: DecorationFilter.locked), isEmpty);
    cdn.catalog.value = {ace.id: ace};
    await controller.refresh();
    expect(ids(), [ace.id]);
    expect(controller.productFor(slot, other.id), isNull);
  });

  testWidgets(
    'draft preview replays the active identity and returns without publishing',
    (tester) async {
      await _start(tester, size: const Size(320, 640));
      final plate = _primeNameplates();
      final settings = NChatSettings.instance..attach(Hive.box(HiveBox.kumaanime.boxName), null);
      addTearDown(settings.detach);
      await settings.update({'disableProfileEffects': true, 'disableAvatarAnimation': true});
      api.premium = true;
      String? result;
      await tester.pumpWidget(
        _host(
          Builder(
            builder: (context) => TextButton(
              onPressed: () => Navigator.push<void>(
                context,
                MaterialPageRoute(
                  builder: (_) => NovaCosmeticPicker(
                    initialSlot: DecorationSlot.nameplate,
                    initialId: 'none',
                    name: 'Ray',
                    onSelect: (id) => result = id,
                  ),
                ),
              ),
              child: const Text('Edit'),
            ),
          ),
          scale: 1.5,
        ),
      );
      Future<void> tap(Finder target) async {
        await tester.ensureVisible(target);
        await tester.tap(target);
        await tester.pumpAndSettle();
      }

      await tap(find.text('Edit'));
      await tap(find.byTooltip('Search'));
      await tester.enterText(find.byType(TextField), plate.title);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(ValueKey(plate.id)));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      final preview = find.descendant(
        of: find.byType(NameplatePreview),
        matching: find.byType(CosmeticArt),
      );
      await _previewFrame(tester, preview);
      await tester.pumpAndSettle();
      expect(
        tester.widgetList<CosmeticArt>(preview).where((art) => art.animate),
        hasLength(1),
      );
      final before = tester.widget<CosmeticArt>(preview.last).playId;
      final replay = AppLocalizations.of(
        tester.element(find.byType(DecorationDetails)),
      ).epReplayPreview;
      await tester.tap(find.byTooltip(replay));
      await tester.pump();
      await _previewFrame(tester, preview);
      expect(tester.widget<CosmeticArt>(preview.last).playId, isNot(before));
      await tap(find.text('Apply'));
      expect(result, plate.id);
      expect(find.text('Edit'), findsOneWidget);
      expect(api.saved, isEmpty);
      expect(controller.selectedNameplateId, 'none');
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'nameplates: compare all five placements, apply, remove and reset all slots',
    (tester) async {
      await _start(tester);
      final plate = _primeNameplates();
      if (const String.fromEnvironment('NOVA_CAPTURE_DIR').isNotEmpty) {
        await tester.runAsync(loadNovaFonts);
      }
      const render = bool.fromEnvironment('NOVA_RENDER_CATALOG');
      if (render) {
        await tester.runAsync(() async {
          for (final (font, file) in [
            ('NotoSans', 'lib/assets/fonts/NotoSans-Regular.ttf'),
            ('Inter', 'lib/assets/fonts/Inter-Bold.ttf'),
            ('Poppins', 'lib/assets/fonts/Poppins-Bold.ttf'),
            ('MaterialIcons', 'fonts/MaterialIcons-Regular.otf'),
          ]) {
            await (FontLoader(font)..addFont(rootBundle.load(file))).load();
          }
        });
      }
      api.premium = true;
      api.effect = aceEffect;
      api.publish('cat');
      final key = GlobalKey();
      await tester.pumpWidget(
        RepaintBoundary(
          key: key,
          child: _host(const NovaCosmeticPicker(name: 'Ray'), reduce: true),
        ),
      );
      await tester.pumpAndSettle();
      Future<void> tap(Finder target) async {
        await tester.ensureVisible(target);
        await tester.tap(target);
        await tester.pumpAndSettle();
      }

      await tap(find.text('Nameplates'));
      if (render) {
        for (var frame = 0; frame < 6; frame++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 40)),
          );
          await tester.pump();
        }
        await _shot(tester, key, 'nameplates');
      }
      await tap(find.byTooltip('Filter collection'));
      await tap(
        find.descendant(
          of: find.byType(ChoiceChip),
          matching: find.text(plate.collection),
        ),
      );
      await tap(find.text('Show results'));
      await tap(find.byTooltip('Search'));
      await tester.enterText(find.byType(TextField), 'snow day');
      await tester.pumpAndSettle();
      final identity = find.byType(MemberIdentity);
      final plateArt = find.descendant(of: identity, matching: find.byType(NovaNameplate));
      await tap(find.byKey(ValueKey(plate.id)));
      for (final label in ['Group chat', 'Clan chat', 'Group members', 'Clan members', 'Leaderboard']) {
        await tap(find.text(label));
        expect(tester.widget<MemberIdentity>(identity).name, 'Ray');
        expect(tester.widget<NovaNameplate>(plateArt).previewId, plate.id);
        expect(tester.widget<NovaNameplate>(plateArt).animate, isFalse);
        if (label.endsWith('chat')) {
          expect(find.byType(MessageBubbleSurface), findsNWidgets(2));
          final bounds = tester.getRect(plateArt);
          for (final surface in find.byType(MessageBubbleSurface).evaluate()) {
            expect(bounds.overlaps(tester.getRect(find.byWidget(surface.widget))), isFalse);
          }
        } else {
          expect(find.byType(MessageBubbleSurface), findsNothing);
          if (label.endsWith('members')) {
            final roster = find.byType(NameplatePreview);
            final avatars = find.descendant(of: roster, matching: find.byType(FluentAvatar));
            expect(avatars, findsNWidgets(2));
            expect(tester.getRect(plateArt).overlaps(tester.getRect(avatars.first)), isFalse);
          }
        }
        if (const String.fromEnvironment('NOVA_CAPTURE_DIR').isNotEmpty) {
          for (final element in find.descendant(of: plateArt, matching: find.byType(Image)).evaluate().toList()) {
            final image = (element.widget as Image).image;
            await tester.runAsync(() => precacheImage(image, element));
          }
          await tester.pumpAndSettle();
          final suffix = label == 'Group chat' ? 'chat' : label.toLowerCase().replaceAll(' ', '-');
          await captureNova(tester, 'nameplate-$suffix');
        }
      }
      if (render) await _shot(tester, key, 'nameplate-detail');
      await tap(find.byTooltip('Fullscreen preview'));
      expect(find.byType(MessageBubbleSurface), findsNothing);
      expect(tester.widget<MemberLabel>(find.byType(MemberLabel)).ranked, isTrue);
      await tap(find.byTooltip('Exit fullscreen'));
      await tap(find.text('Before'));
      expect(tester.widget<NovaNameplate>(plateArt).previewId, 'none');
      expect(api.saved, isEmpty);
      expect(controller.selectedNameplateId, 'none');
      await tap(find.text('After'));
      expect(api.saved, isEmpty);
      await tap(find.text('Apply'));
      expect(controller.selectedNameplateId, plate.id);
      await tap(find.byKey(ValueKey(plate.id)));
      await tap(find.text('Remove'));
      expect(controller.selectedNameplateId, 'none');
      expect(controller.selectedId, 'cat');
      expect(controller.selectedEffectId, aceEffect);
      await tap(find.byTooltip('Back'));
      await tap(find.byTooltip('Reset'));
      await tap(find.text('Reset'));
      expect(controller.selectedId, 'none');
      expect(controller.selectedEffectId, 'none');
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'profile tab uses V3.1 thumbnails and supports replay without submitting locked previews',
    (tester) async {
      await _start(tester, size: const Size(960, 700));
      primeProfileEffects();
      final key = GlobalKey();
      await tester.pumpWidget(
        RepaintBoundary(
          key: key,
          child: _host(
            const NovaCosmeticPicker(
              initialSlot: DecorationSlot.effect,
              name: 'Nova',
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey(aceEffect)), findsOneWidget);
      expect(find.byKey(const ValueKey(sweetheartEffect)), findsOneWidget);
      expect(
        tester
            .widgetList<CosmeticArt>(find.byType(CosmeticArt))
            .every((art) => art.thumbnail && !art.animate),
        isTrue,
      );
      final locked = find.byKey(const ValueKey(sweetheartEffect));
      await tester.ensureVisible(locked);
      await tester.pumpAndSettle();
      await tester.tap(locked);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      final preview = find.descendant(
        of: find.byType(DecorationDetails),
        matching: find.byType(NovaProfileEffectOverlay),
      );
      final first = tester.widget<NovaProfileEffectOverlay>(preview);
      expect(first.effectId, sweetheartEffect);
      expect(find.byType(NovaNameplate), findsNothing);
      final banner = tester.getRect(find.byType(NovaProfileBanner));
      final avatar = tester.getCenter(find.byType(NovaAvatarOverlay));
      expect(avatar.dx, lessThan(banner.center.dx));
      expect(avatar.dy, closeTo(banner.bottom, .01));
      expect(first.duration, ProfileEffectSettings.maxDuration);
      await _previewFrame(tester, preview);
      await tester.pumpAndSettle();
      expect(tester.binding.transientCallbackCount, 0);
      await tester.tap(find.byTooltip('Replay Preview'));
      await tester.pump();
      expect(
        tester.widget<NovaProfileEffectOverlay>(preview).playId,
        isNot(first.playId),
      );
      await _previewFrame(tester, preview);
      await tester.pump(const Duration(milliseconds: 600));
      final motion = tester.widget<CosmeticArt>(
        find.descendant(of: preview, matching: find.byType(CosmeticArt)),
      );
      expect(motion.animate, isTrue);
      expect(motion.item.id, sweetheartEffect);
      await _shot(tester, key, 'profile-position');
      await tester.tap(find.text('Apply'));
      await tester.pump();
      expect(api.saved, isEmpty);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets('native picker at phone, tablet, landscape and 200% text scale', (
    tester,
  ) async {
    await _start(tester);
    final key = GlobalKey();
    if (const bool.fromEnvironment('AVATAR_SCREENSHOTS')) {
      primeProfileEffects();
      await tester.runAsync(() async {
        for (final (font, file) in [
          ('NotoSans', 'lib/assets/fonts/NotoSans-Regular.ttf'),
          ('NotoSans', 'lib/assets/fonts/NotoSans-Bold.ttf'),
          ('Poppins', 'lib/assets/fonts/Poppins-Bold.ttf'),
          ('Inter', 'lib/assets/fonts/Inter-Regular.ttf'),
          ('PlayfairDisplay', 'lib/assets/fonts/PlayfairDisplay.ttf'),
          ('Inter', 'lib/assets/fonts/Inter-Bold.ttf'),
          ('MaterialIcons', 'fonts/MaterialIcons-Regular.otf'),
        ]) {
          await (FontLoader(font)..addFont(rootBundle.load(file))).load();
        }
      });
    }
    const referencePhoto = String.fromEnvironment('AVATAR_REFERENCE_PHOTO');
    final photo = referencePhoto.isEmpty
        ? ''
        : 'data:image/png;base64,${base64Encode(File(referencePhoto).readAsBytesSync())}';
    for (final (size, scale, dark, label) in [
      (const Size(375, 812), 1.0, true, 'phone'),
      (const Size(812, 375), 1.0, false, 'landscape'),
      (const Size(1024, 768), 1.0, true, 'tablet'),
      (const Size(320, 640), 2.0, false, 'large-text'),
      (const Size(375, 812), 1.0, true, 'shop'),
    ]) {
      tester.view.physicalSize = size;
      appTheme = dark ? AppColors.dark : AppColors.light;
      await tester.pumpWidget(
        RepaintBoundary(
          key: key,
          child: _host(
            NovaCosmeticPicker(name: 'Nova', imageUrl: photo),
            reduce: true,
            language: 'id',
            scale: scale,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('Stardust'), findsOneWidget);
      expect(find.byType(NovaMark), findsOneWidget);
      expect(find.byType(DecorationBanner), findsWidgets);
      expect(
        tester.getTopLeft(find.byKey(const ValueKey('pearl'))).dy,
        tester
            .getTopLeft(
              find.descendant(
                of: find.byType(DecorationGrid),
                matching: find.byKey(const ValueKey('prisma')),
              ),
            )
            .dy,
      );
      if (const bool.fromEnvironment('AVATAR_SCREENSHOTS')) {
        for (var i = 0; i < 5; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 40)),
          );
          await tester.pump();
        }
        await tester.pumpAndSettle();
        await _shot(tester, key, label);
      }
      if (scale > 1) {
        await tester.drag(
          find.byKey(const ValueKey('pearl')),
          const Offset(-202, 0),
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('fire')).hitTestable(),
          findsOneWidget,
        );
        await tester.drag(
          find.byKey(const ValueKey('fire')),
          const Offset(260, 0),
        );
        await tester.pumpAndSettle();
      }
    }
    if (const bool.fromEnvironment('AVATAR_SCREENSHOTS')) {
      await tester.tap(find.text('Efek Profil'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey(aceEffect)));
      await tester.pumpAndSettle();
      for (var i = 0; i < 6; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 60)),
        );
        await tester.pump();
      }
      await tester.pumpAndSettle();
      await _shot(tester, key, 'effect-detail');
      await tester.tap(find.text('Batal'));
      await tester.pumpAndSettle();
      await _shot(tester, key, 'effects');
    }
    await tester.tap(find.byTooltip('Pengaturan dekorasi'));
    await tester.pumpAndSettle();
    final reduce = find.text('Kurangi gerakan');
    final settingsList = find
        .descendant(
          of: find.byType(DecorationSettings),
          matching: find.byType(Scrollable),
        )
        .first;
    await tester.scrollUntilVisible(
      reduce.hitTestable(),
      160,
      scrollable: settingsList,
    );
    await tester.pumpAndSettle();
    await tester.tap(reduce);
    await tester.pumpAndSettle();
    expect(controller.preferences.reduceMotion, true);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });
}
