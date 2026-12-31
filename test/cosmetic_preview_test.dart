import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:kumaanime/core/app/runtimeDatas.dart';
import 'package:kumaanime/core/commons/enums/hiveEnums.dart';
import 'package:kumaanime/core/data/types.dart';
import 'package:kumaanime/core/social/userProfile.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/avatar_decoration/avatar_decoration.dart';
import 'package:kumaanime/features/cosmetics/widgets/nova_nameplate.dart';
import 'package:kumaanime/features/cosmetics/widgets/nova_profile_effect_overlay.dart';
import 'package:kumaanime/features/nchat/profile/header.dart';
import 'package:kumaanime/features/profile/nova_banner_generator.dart';
import 'package:kumaanime/features/profile_customization/models/customization_strings.dart';
import 'package:kumaanime/features/profile_customization/widgets/member_identity.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatBubbles.dart';
import 'package:material_ui/material_ui.dart';
import 'package:visibility_detector/visibility_detector.dart';

import 'fixtures/profile_effect_catalog.dart' show aceEffect;

class _PreviewAccount extends DecorationService {
  final writes = <String>[];

  @override
  DecorationSession get session => (uid: 'owner', member: true);

  @override
  Stream<Map<String, dynamic>?> config() => const Stream.empty();

  @override
  Stream<DecorationSnapshot?> selection(String uid) => Stream.value((
    avatar: (id: 'headset', until: null),
    effect: null,
    nameplate: null,
  ));

  @override
  Future<DecorationAccess> access(String uid) async => (
    access: const {'cat': (allowed: true, kind: 'free')},
    refreshIn: null,
  );

  @override
  Future<void> apply(String uid, String id, DecorationSlot slot) async {
    writes.add(id);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late _PreviewAccount account;
  late DecorationController controller;
  late UserProfile profile;
  late List<String?> results;

  setUp(() async {
    final visibility = VisibilityDetectorController.instance;
    final interval = visibility.updateInterval;
    visibility.updateInterval = Duration.zero;
    final previous = currentUserSettings;
    currentUserSettings = SettingsModal(darkMode: true, cardScale: 1);
    final box = await Hive.openBox(HiveBox.kumaanime.boxName, bytes: Uint8List(0));
    account = _PreviewAccount();
    controller = DecorationController(account);
    DecorationController.testController = controller;
    profile = UserProfile(
      displayName: 'Alya Rose',
      username: 'alyarose',
      avatarFrameId: 'neon',
      bannerSeed: 73,
      bio: 'Reading a new chapter',
    );
    results = [];
    addTearDown(() async {
      visibility.updateInterval = interval;
      currentUserSettings = previous;
      DecorationController.testController = null;
      controller.dispose();
      await box.close();
    });
  });

  Future<void> tap(WidgetTester tester, String text) async {
    final target = find.text(text);
    await tester.ensureVisible(target);
    await tester.pumpAndSettle();
    await tester.tap(target);
    await tester.pumpAndSettle();
  }

  Future<void> open(
    WidgetTester tester, {
    String draft = 'prisma',
    double scale = 1,
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(375, 812);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.runAsync(DecorationCache.instance.load);
    await controller.refresh();
    final item = controller.productFor(DecorationSlot.avatar, 'cat')!;
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.build(AppColors.dark),
      locale: const Locale('en'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        ...GlobalMaterialLocalizations.delegates,
      ],
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
        child: child!,
      ),
      home: Scaffold(
        body: Builder(builder: (context) => TextButton(
          onPressed: () async {
            final result = await Navigator.push<String>(context, MaterialPageRoute(
              builder: (_) => DecorationDetails(
                item: item,
                profile: profile,
                draftId: draft,
                selection: (slot) => switch (slot) {
                  DecorationSlot.avatar => draft,
                  DecorationSlot.effect => aceEffect,
                  DecorationSlot.nameplate => 'nameplate_snow',
                },
              ),
            ));
            results.add(result);
          },
          child: const Text('Edit'),
        )),
      ),
    ));
    await tap(tester, 'Edit');
  }

  testWidgets('comparison follows the private avatar across surfaces', (tester) async {
    await open(tester);
    expect(find.text('@alyarose'), findsOneWidget);
    expect(tester.widget<NovaBannerGenerator>(find.byType(NovaBannerGenerator)).seed, profile.bannerSeed);
    expect(tester.widget<NovaProfileEffectOverlay>(find.byType(NovaProfileEffectOverlay)).effectId, aceEffect);
    expect(find.byType(NovaNameplate), findsNothing);
    await tap(tester, 'Sizes');
    final avatars = find.byType(NovaAvatarDecoration);
    final sizes = tester.widgetList<NovaAvatarDecoration>(avatars).toList();
    expect(sizes.map((avatar) => avatar.decorationId), ['cat', 'cat', 'cat']);
    expect(sizes.first.size, lessThan(sizes[1].size));
    expect(sizes[1].size, lessThan(sizes.last.size));
    expect(find.byType(NovaProfileEffectOverlay), findsNothing);
    await tap(tester, 'Before');
    expect(
      tester.widgetList<NovaAvatarDecoration>(avatars).map((avatar) => avatar.decorationId),
      ['prisma', 'prisma', 'prisma'],
    );
    await tap(tester, 'Chat room');
    expect(tester.widget<NovaAvatarDecoration>(avatars).decorationId, 'prisma');
    expect(tester.widget<NovaAvatarDecoration>(avatars).inChat, isTrue);
    expect(find.byType(NChatBubble), findsNWidgets(2));
    expect(tester.widget<NovaNameplate>(find.byType(NovaNameplate)).previewId, 'nameplate_snow');
    expect(find.byType(NovaProfileEffectOverlay), findsNothing);
    await tap(tester, 'After');
    expect(tester.widget<NovaAvatarDecoration>(avatars).decorationId, 'cat');
    await tap(tester, 'Member list');
    expect(find.byType(NChatBubble), findsNothing);
    expect(tester.widget<MemberIdentity>(find.byType(MemberIdentity)).name, 'Alya Rose');
    expect(tester.widget<NovaNameplate>(find.byType(NovaNameplate)).previewId, 'nameplate_snow');
    expect(tester.widget<NovaAvatarDecoration>(avatars).inChat, isFalse);
    expect(tester.widget<NovaAvatarDecoration>(avatars).decorationId, 'cat');
    expect(controller.selectedId, 'headset');
    expect(results, isEmpty);
    await tap(tester, 'Apply');
    expect(results, ['cat']);
    expect(account.writes, isEmpty);
    expect(controller.selectedId, 'headset');
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('profile border stays with the banner and clear of the shop in both orientations', (tester) async {
    profile.themeId = 3;
    profile.accentColor = Colors.red.toARGB32();
    await open(tester);
    final loc = AppLocalizations.of(tester.element(find.byType(DecorationDetails)));
    final info = find.text(loc.decorationDraftHint);
    final frame = find.byType(NovaProfileEffectOverlay);
    final banner = find.byType(NovaProfileBanner);
    final avatar = find.byType(NovaAvatarOverlay);
    final tint = tester.widget<NovaProfileBanner>(banner).tint;
    expect(tester.widget<NovaProfileBanner>(banner).edgeColor, tint);
    for (final size in [const Size(375, 812), const Size(844, 390), const Size(1024, 768)]) {
      tester.view.physicalSize = size;
      await tester.pumpAndSettle();
      final bounds = tester.getRect(frame);
      final cover = tester.getRect(banner);
      expect(cover.topLeft, bounds.topLeft);
      expect(cover.width, bounds.width);
      expect(tester.getCenter(avatar).dy, closeTo(cover.bottom, .01));
      expect(bounds.width / bounds.height, closeTo(450 / 880, .001));
      expect(bounds.overlaps(tester.getRect(info)), isFalse);
      expect(find.descendant(of: frame, matching: info), findsNothing);
      await tester.tap(find.byTooltip('Fullscreen preview'));
      await tester.pumpAndSettle();
      expect(find.text('Apply'), findsNothing);
      expect(info, findsNothing);
      expect(tester.getRect(banner).topLeft, tester.getRect(frame).topLeft);
      expect(tester.widget<NovaProfileBanner>(banner).edgeColor, tint);
      await tester.tap(find.byTooltip('Exit fullscreen'));
      await tester.pumpAndSettle();
      expect(tester.getRect(frame), bounds);
    }
    expect(account.writes, isEmpty);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('replay returns to the draft avatar after scrolling past it', (tester) async {
    profile.bio = List.generate(30, (i) => 'Part $i').join('\n');
    await open(tester);
    final avatar = find.byType(NovaAvatarDecoration);
    final origin = tester.getCenter(avatar);
    final frame = find.byType(NovaProfileEffectOverlay);
    final start = tester.getTopLeft(frame);
    await tester.drag(avatar, const Offset(0, -600));
    await tester.pumpAndSettle();
    expect(tester.getCenter(avatar).dy, lessThan(origin.dy - tester.getSize(avatar).height));
    expect((tester.getTopLeft(frame) - start).dy,
        closeTo((tester.getCenter(avatar) - origin).dy, .01));
    await tester.tap(find.byTooltip('Replay Preview'));
    await tester.pumpAndSettle();
    expect(tester.getCenter(avatar), origin);
    expect(tester.widget<NovaAvatarDecoration>(avatar).decorationId, 'cat');
    expect(results, isEmpty);
    expect(account.writes, isEmpty);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('high density catalog avatars only request thumbnails', (tester) async {
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.runAsync(DecorationCache.instance.load);
    await controller.refresh();
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.build(AppColors.dark),
      home: Center(
        child: SizedBox.square(
          dimension: 120,
          child: NovaCosmeticPreview(
            item: controller.productFor(DecorationSlot.avatar, 'cat')!,
            imageUrl: '',
            name: profile.resolvedName,
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    final image = find.descendant(
      of: find.byType(NovaCosmeticPreview),
      matching: find.byWidgetPredicate(
        (widget) => widget is Image && widget.image is AssetImage,
      ),
    );
    final sources = tester.widgetList<Image>(image)
        .map((widget) => (widget.image as AssetImage).assetName);
    expect(sources, contains(DecorationCache.instance.catalog['cat']!.thumbnailAsset));
    expect(sources, isNot(contains(DecorationCache.instance.catalog['cat']!.staticAsset)));
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('removal comparison starts equipped and does not publish on cancel', (tester) async {
    await open(tester, draft: 'cat', scale: 1.5);
    expect(find.byType(NovaAvatarDecoration), findsOneWidget);
    await tap(tester, 'After');
    expect(find.byType(NovaAvatarDecoration), findsNothing);
    await tap(tester, 'Before');
    expect(tester.widget<NovaAvatarDecoration>(find.byType(NovaAvatarDecoration)).decorationId, 'cat');
    await tap(tester, 'Cancel');
    expect(results, [null]);
    await tap(tester, 'Edit');
    await tap(tester, 'Remove');
    expect(results, [null, 'none']);
    expect(account.writes, isEmpty);
    expect(controller.selectedId, 'headset');
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('animation quality and data saver persist without applying a profile change', (tester) async {
    await tester.runAsync(DecorationCache.instance.load);
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.build(AppColors.dark),
      locale: const Locale('en'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: const [AppLocalizations.delegate, ...GlobalMaterialLocalizations.delegates],
      home: const DecorationSettings(),
    ));
    await tester.pumpAndSettle();
    final loc = AppLocalizations.of(tester.element(find.byType(DecorationSettings)));
    await tester.scrollUntilVisible(find.text(loc.ahDataSaver), 150, scrollable: find.byType(Scrollable).first);
    await tap(tester, loc.ahDataSaver);
    await tester.scrollUntilVisible(find.text('Balanced'), 150, scrollable: find.byType(Scrollable).first);
    await tap(tester, 'Balanced');
    expect(account.readPreferences().dataSaver, isTrue);
    expect(account.readPreferences().quality, AnimationQuality.balanced);
    expect(account.writes, isEmpty);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('data saver and chat visibility update an already open preview', (tester) async {
    await open(tester);
    await tap(tester, 'Chat room');
    expect(find.byTooltip('Replay Preview'), findsOneWidget);
    await controller.updatePreferences(const DecorationPreferences(dataSaver: true));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Replay Preview'), findsNothing);
    expect(find.byType(NovaAvatarDecoration), findsOneWidget);
    await tap(tester, 'Profile');
    expect(tester.widget<NovaProfileEffectOverlay>(find.byType(NovaProfileEffectOverlay)).duration, Duration.zero);
    await tap(tester, 'Chat room');
    await controller.updatePreferences(const DecorationPreferences(showInChat: false));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Replay Preview'), findsNothing);
    expect(find.byType(NovaAvatarDecoration), findsNothing);
    await tap(tester, 'Member list');
    expect(find.byType(NovaAvatarDecoration), findsOneWidget);
    expect(find.byTooltip('Replay Preview'), findsOneWidget);
    await tap(tester, 'Cancel');
    expect(account.writes, isEmpty);
    await tester.pumpWidget(const SizedBox());
  });
}
