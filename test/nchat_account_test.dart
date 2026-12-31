import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kumaanime/core/app/runtimeDatas.dart';
import 'package:kumaanime/core/design_system/design_system.dart';
import 'package:kumaanime/core/messages/nchatAccountService.dart';
import 'package:kumaanime/core/messages/nchatModels.dart';
import 'package:kumaanime/core/messages/nchatStandingService.dart';
import 'package:kumaanime/core/monetization/novaFunctions.dart';
import 'package:kumaanime/features/nchat/standing/repository.dart';
import 'package:kumaanime/core/social/userProfile.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/policies/policies.dart';
import 'package:kumaanime/features/avatar_decoration/avatar_decoration.dart';
import 'package:kumaanime/features/cosmetics/widgets/nova_nameplate.dart';
import 'package:kumaanime/features/cosmetics/widgets/nova_profile_effect_overlay.dart';
import 'package:kumaanime/features/nchat/settings/navigation/catalog.dart';
import 'package:kumaanime/features/nchat/settings/navigation/member_account.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/messages/androidNChatAccountPage.dart';
import 'package:material_ui/material_ui.dart';

import 'nova_capture.dart';
import 'standing_fixtures.dart';

const _uid = '7afgT63b9NwqazE50cnAqPJoH112';

class _Decorations extends DecorationService {
  @override
  DecorationSession get session => (uid: _uid, member: true);

  @override
  Stream<Map<String, dynamic>?> config() => const Stream.empty();

  @override
  Stream<DecorationSnapshot?> selection(String uid) => Stream.value((
    avatar: (id: 'prisma', until: null),
    effect: (id: 'effect_rain', until: null),
    nameplate: null,
  ));
}

Future<void> _screen(
  WidgetTester tester,
  Widget page, {
  Size size = const Size(393, 852),
  double scale = 1,
  String language = 'en',
  bool dark = true,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.reset);
  final previous = appTheme;
  appTheme = dark ? AppColors.dark : AppColors.light;
  addTearDown(() => appTheme = previous);
  await tester.pumpWidget(
    MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: AppTheme.build(appTheme),
      locale: Locale(language),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        ...GlobalMaterialLocalizations.delegates,
      ],
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          disableAnimations: true,
          textScaler: TextScaler.linear(scale),
          padding: const EdgeInsets.only(top: 24, bottom: 24),
        ),
        child: NovaEventScope(
          now: () => DateTime(2027, 1, 1),
          child: AppNotificationHost(child: child!),
        ),
      ),
      home: page,
    ),
  );
  await tester.pumpAndSettle();
}

Widget _member({
  String uid = _uid,
  String username = 'alyarose',
  String displayName = 'Alya Rose',
  String avatar = '',
  String email = 'alya.rose@example.com',
  bool emailVerified = true,
  bool standing = false,
  int themeId = 1,
  StandingRepository? repository,
  List<String>? actions,
}) {
  final profile = UserProfile(
    username: username,
    displayName: displayName,
    avatarUrl: avatar,
    themeId: themeId,
    anonymous: false,
  );
  final events = actions ?? <String>[];
  return Builder(
    builder: (context) {
      final l = AppLocalizations.of(context);
      return NChatMemberAccount(
        uid: uid,
        profile: profile,
        displayName: displayName,
        email: email,
        presence: NChatPresence.online,
        onPresence: (value) => events.add(value.name),
        initialStanding: standing,
        standingRepository: repository ?? StandingRepository.member(uid),
        onOpen: (entry) => events.add(entry.id),
        catalog: buildHubCatalog(
          l,
          member: true,
          subscription: false,
          mobile: true,
          emailVerified: emailVerified,
          developer: false,
          language: l.localeName,
          version: '',
          emoji: '',
          displayName: displayName,
          handle: '@$username',
          flag: (_) => false,
          number: (_) => 1024,
          locked: false,
          syncing: false,
        ),
      );
    },
  );
}

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(loadNovaFonts);

  testWidgets('guest standing link shows sign-in, never member details', (
    tester,
  ) async {
    await _screen(tester, const AndroidNChatAccountPage(standing: true));
    final l = lookupAppLocalizations(const Locale('en'));
    expect(find.text(l.loginSubmit), findsOneWidget);
    expect(find.text(l.ahUid), findsNothing);
    expect(find.text(l.ncDeleteAccount), findsNothing);
    expect(find.text(l.ncStandingHeadline(l.ncStandingAllGood)), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
    'decorated member profile, edit, status and sessions stay distinct',
    (tester) async {
      await tester.runAsync(DecorationCache.instance.load);
      final controller = DecorationController(_Decorations());
      DecorationController.testController = controller;
      addTearDown(() {
        DecorationController.testController = null;
        controller.dispose();
      });
      final actions = <String>[];
      final photo = File('lib/assets/images/owner.webp').readAsBytesSync();
      await _screen(
        tester,
        _member(
          avatar: 'data:image/webp;base64,${base64Encode(photo)}',
          themeId: 4,
          actions: actions,
        ),
      );
      expect(find.byType(NovaNameplate), findsNothing);
      final overlay = tester.widget<NovaProfileEffectOverlay>(
        find.byType(NovaProfileEffectOverlay),
      );
      expect(overlay.effectId, 'effect_rain');
      expect(overlay.playId, _uid);
      expect(tester.widget<NovaProfileCard>(find.byType(NovaProfileCard)).color,
          AppColors.dark.tint(nchatAccentThemes['rose']!.dark));
      final avatar = find.byType(NovaAvatarDecoration);
      final images = find.descendant(of: avatar, matching: find.byType(Image));
      for (final element in images.evaluate()) {
        final image = (element.widget as Image).image;
        await tester.runAsync(() => precacheImage(image, element));
      }
      await tester.pumpAndSettle();
      final art = tester.getRect(avatar);
      final card = tester.getRect(find.byType(NovaProfileCard));
      expect(find.byType(NovaDayBadge), findsNothing);
      expect(find.byType(Nova2027Decoration), findsNothing);
      final edit = find.ancestor(
        of: find.byTooltip('Edit Profile'),
        matching: find.byType(AppIconButton),
      );
      expect(card.deflate(4).contains(art.topLeft), isTrue);
      expect(card.deflate(4).contains(art.bottomRight), isTrue);
      expect(art.overlaps(tester.getRect(edit)), isFalse);
      expect(art.right, lessThan(tester.getTopLeft(find.text('Alya Rose')).dx));
      expect(tester.getSize(edit).shortestSide, greaterThanOrEqualTo(48));
      expect(find.text('Premium'), findsNothing);
      await captureNova(tester, '05-account-393');

      await tester.tap(avatar);
      await tester.tap(edit);
      await _tap(tester, find.text('Status'));
      await _tap(tester, find.text('Away'));
      await _tap(tester, find.text('Connected devices'));
      await _tap(tester, find.text('Sign-in activity'));
      expect(actions, [
        'profile',
        'edit',
        'away',
        'devices',
        'devices/activity',
      ]);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'long identity and UID reflow at 200% and copy exactly with feedback',
    (tester) async {
      const longUid = 'Kp6QRqFqNn6Djb810aD3M2Eg1JpZBocCu9zXVd243ACUj2cm';
      const name = 'Dian Maharani Putri Kusumawati';
      const handle = 'dianmaharani.putri';
      const email = 'dianmaharaniputrikusumawati@example.com';
      final actions = <String>[];
      final copied = <String>[];
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') {
          copied.add((call.arguments as Map)['text'] as String);
        }
        return null;
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
      );
      await _screen(
        tester,
        _member(
          uid: longUid,
          displayName: name,
          username: handle,
          email: email,
          emailVerified: false,
          actions: actions,
        ),
        size: const Size(320, 640),
        scale: 2,
        language: 'id',
        dark: false,
      );
      final l = lookupAppLocalizations(const Locale('id'));
      for (final value in [name, '@$handle', email, longUid]) {
        final text = tester.renderObject<RenderParagraph>(find.text(value));
        expect(text.didExceedMaxLines, isFalse, reason: value);
        expect(text.size.height, greaterThan(36), reason: value);
      }
      expect(
        tester
            .getRect(find.text(name))
            .overlaps(tester.getRect(find.byTooltip(l.accountEditProfile))),
        isFalse,
      );
      expect(
        tester.getTopLeft(find.text(l.ahUid)).dx,
        tester.getTopLeft(find.text(longUid)).dx,
      );
      await tester.ensureVisible(find.text(longUid));
      await tester.pumpAndSettle();
      expect(
        tester.getSemantics(find.text(longUid)),
        isSemantics(isButton: true, hasTapAction: true, hint: l.ncCopy),
      );
      await _tap(tester, find.text(longUid));
      expect(copied, [longUid]);
      expect(find.text(l.ncCopiedUserId), findsOneWidget);
      await tester.pump(const Duration(seconds: 4));
      await tester.pumpAndSettle();
      await _tap(tester, find.text(handle));
      expect(copied, [longUid, handle]);
      expect(find.text(l.nchatAccountCopiedId), findsOneWidget);
      AppNotification.dismiss();
      await tester.pumpAndSettle();
      await _tap(tester, find.text(l.ahVerifyEmail));
      expect(actions, ['security/email']);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets('clipboard rejection shows no success or platform details', (
    tester,
  ) async {
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        throw PlatformException(code: 'platform-clipboard-failure');
      }
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );
    await _screen(tester, _member());
    final tile = find.ancestor(
      of: find.text(_uid),
      matching: find.byType(FluentTile),
    );
    await _tap(
      tester,
      find.descendant(
        of: tile,
        matching: find.byWidgetPredicate(
          (widget) => widget is AppIcon && widget.icon == AppIcons.copy01,
        ),
      ),
    );
    expect(find.text('Couldn’t copy the ID.'), findsOneWidget);
    expect(find.text('User ID copied'), findsNothing);
    expect(find.textContaining('platform-clipboard-failure'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  test('standing rejects unavailable reads and unrecognized values', () async {
    final service = NChatStandingService.instance;
    await expectLater(StandingRepository.member(_uid).fetch(), throwsA(isA<NovaMemberException>()));
    await expectLater(service.changes(_uid), emitsError(isA<NovaMemberException>()));
    expect(() => nchatStandingFrom('unexpected'), throwsFormatException);
    expect(() => nchatStandingFrom(null), throwsFormatException);
    expect(nchatStandingFrom('active'), NChatStanding.allGood);
    expect(nchatStandingFrom('all_good'), NChatStanding.allGood);
    expect(nchatStandingFrom('very-limited'), NChatStanding.veryLimited);
    expect(nchatStandingFrom('at_risk'), NChatStanding.atRisk);
  });

  testWidgets('direct standing route opens policy details on a tablet', (
    tester,
  ) async {
    await _screen(
      tester,
      _member(standing: true, repository: StandingRepository(
        owner: _uid,
        call: (_) async => standingFixture(NChatStanding.atRisk),
        current: () => true,
        changes: () => const Stream.empty(),
      )),
      size: const Size(1024, 768),
      dark: false,
    );
    final l = lookupAppLocalizations(const Locale('en'));
    expect(find.text(l.ncStandingHeadline(l.ncStandingAtRisk)), findsOneWidget);
    expect(find.text(_uid), findsNothing);
    expect(
      tester.getTopLeft(find.text(l.ncStandingAllGood)).dx,
      lessThan(tester.getTopLeft(find.text(l.ncStandingSuspended)).dx),
    );
    await _tap(tester, find.text('How to appeal'));
    expect(find.text('Appeals'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await _tap(tester, find.text(l.ncCommunityGuidelines));
    expect(find.byType(NovaPolicyReader), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await _tap(tester, find.text(l.ncTermsOfService));
    expect(find.byType(NovaPolicyReader), findsOneWidget);
    expect(find.text('Using Nova'), findsWidgets);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
    'standing failure leaves policy links usable, retry restores live status',
    (tester) async {
      final updates = StreamController<void>.broadcast();
      addTearDown(updates.close);
      final retry = Completer<Map<String, dynamic>>();
      var attempts = 0;
      await _screen(
        tester,
        _member(
          repository: StandingRepository(
            owner: _uid,
            current: () => true,
            changes: () => updates.stream,
            call: (_) async => switch (++attempts) {
              2 => await retry.future,
              3 => standingFixture(NChatStanding.allGood),
              _ => throw const NovaMemberException('unavailable', 'sensitive backend details'),
            },
          ),
        ),
        size: const Size(360, 800),
        scale: 1.5,
      );
      final l = lookupAppLocalizations(const Locale('en'));
      await _tap(tester, find.text(l.ncStanding));
      expect(
        find.text(l.ncStandingHeadline(l.ncStandingAllGood)),
        findsNothing,
      );
      expect(find.textContaining('sensitive backend'), findsNothing);
      expect(find.text(l.ncCommunityGuidelines), findsOneWidget);
      await _tap(tester, find.text(l.retry));
      expect(find.byType(AppLoading), findsOneWidget);
      retry.complete(standingFixture(NChatStanding.veryLimited));
      await tester.pumpAndSettle();
      expect(
        find.text(l.ncStandingHeadline(l.ncStandingVeryLimited)),
        findsOneWidget,
      );
      expect(find.text(l.retry), findsNothing);
      for (final label in [l.ncStandingVeryLimited, l.ncStandingSuspended]) {
        final text = tester.renderObject<RenderParagraph>(find.text(label));
        expect(text.didExceedMaxLines, isFalse);
      }
      updates.add(null);
      await tester.pumpAndSettle();
      expect(
        find.text(l.ncStandingHeadline(l.ncStandingAllGood)),
        findsOneWidget,
      );
      updates.addError(const NovaMemberException('unavailable', 'disconnected'));
      await tester.pumpAndSettle();
      expect(
        find.text(l.ncStandingHeadline(l.ncStandingAllGood)),
        findsNothing,
      );
      expect(find.text(l.retry), findsOneWidget);
      await _tap(tester, find.text(l.nchatAccountSection));
      expect(find.text(_uid), findsOneWidget);
      expect(updates.hasListener, isFalse);
      await tester.pumpWidget(const SizedBox());
    },
  );
}
