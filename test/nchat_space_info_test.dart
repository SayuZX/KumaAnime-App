import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kumaanime/core/app/runtimeDatas.dart';
import 'package:kumaanime/core/data/types.dart';
import 'package:kumaanime/core/messages/messageModels.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/badges/badges.dart';
import 'package:kumaanime/features/nchat/chat_info/widgets/group_details.dart';
import 'package:kumaanime/features/nchat/chat_info/widgets/info_scaffold.dart';
import 'package:kumaanime/features/nchat/chat_info/widgets/media/media_toolbar.dart';
import 'package:kumaanime/features/nchat/groups/space_media.dart';
import 'package:kumaanime/features/nchat/members/space_members.dart';
import 'package:kumaanime/features/nchat/profile/header.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/messages/nchatBadge.dart';
import 'package:material_ui/material_ui.dart';

import 'nova_capture.dart';

const _names = [
  ('Raihan Nugroho', 'rayh4ze_id'),
  ('testing', 'testingja'),
  ('rust', 'rust'),
  ('Arek Ngantok #Club', 'minxed'),
  ('pavelc4', 'pavelc4'),
  ('reyy', 'reeyyy'),
  ('Dara', 'daraluna'),
  ('Aulia', 'aulia'),
  ('Wahyu', 'wahyup'),
];

String _art(String name) =>
    'data:image/jpeg;base64,${base64Encode(File('lib/assets/images/$name').readAsBytesSync())}';

Widget _app(Widget page, {double scale = 1, String language = 'en'}) =>
    MaterialApp(
      debugShowCheckedModeBanner: false,
      locale: Locale(language),
      theme: AppTheme.build(appTheme),
      themeAnimationDuration: Duration.zero,
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        ...GlobalMaterialLocalizations.delegates,
      ],
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          padding: const EdgeInsets.only(top: 24, bottom: 24),
          textScaler: TextScaler.linear(scale),
          disableAnimations: true,
        ),
        child: child!,
      ),
      home: page,
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(loadNovaFonts);
  setUp(() {
    final theme = appTheme;
    final settings = currentUserSettings;
    appTheme = AppColors.dark;
    currentUserSettings = SettingsModal(darkMode: true);
    addTearDown(() {
      appTheme = theme;
      currentUserSettings = settings;
    });
  });

  testWidgets('contact banner updates without moving the reader or toolbar', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(375, 720);
    addTearDown(tester.view.reset);
    final loc = lookupAppLocalizations(const Locale('en'));
    const room = Conversation(
      id: 'contact',
      participants: ['reader', 'friend'],
    );
    Widget page(String banner) => _app(
      NChatInfoScaffold(
        room: room,
        title: loc.nciContact,
        compactTitle: 'Raihan',
        primaryTab: loc.ncProfile,
        header: NChatInfoHeader(
          room: room,
          actions: const [],
          identity: NChatProfileHeader(
            uid: 'friend',
            document: {'displayName': 'Raihan', 'bannerUrl': banner},
            focalPoint: Alignment.topRight,
          ),
        ),
        slivers: const [SliverToBoxAdapter(child: SizedBox(height: 1200))],
        media: SpaceMedia(room: room),
      ),
    );
    await tester.pumpWidget(page(_art('profile_banner.jpg')));
    await tester.pumpAndSettle();
    final cover = find.byType(NovaProfileBanner);
    final artwork = find.descendant(of: cover, matching: find.byType(Image));
    final original = tester.widget<Image>(artwork);
    expect(original.alignment, Alignment.topRight);
    expect(original.fit, BoxFit.cover);
    expect(tester.getTopLeft(cover), Offset.zero);
    expect(tester.getSize(cover).width, 375);
    await tester.runAsync(
      () => precacheImage(original.image, tester.element(artwork)),
    );
    await tester.pumpAndSettle();
    await captureNova(tester, '19-contact-375');
    final scroll = tester
        .widget<CustomScrollView>(find.byType(CustomScrollView))
        .controller!;
    scroll.jumpTo(32);
    await tester.pumpAndSettle();
    final before = tester.getRect(cover);
    await tester.pumpWidget(page(_art('mitsuha.jpg')));
    await tester.pumpAndSettle();
    expect(tester.widget<Image>(artwork).image, isNot(original.image));
    expect(tester.getRect(cover), before);
    expect(scroll.offset, 32);
    await tester.pumpWidget(page(''));
    await tester.pumpAndSettle();
    expect(artwork, findsNothing);
    expect(tester.getRect(cover), before);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'public group art can change and clear without moving the header',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(393, 852);
      addTearDown(tester.view.reset);
      final online = ValueNotifier<int?>(1);
      addTearDown(online.dispose);
      final loc = lookupAppLocalizations(const Locale('en'));
      Future<void> show(String banner, String avatar) async {
        final room = Conversation(
          id: 'public-club',
          kind: 'group',
          visibility: 'public',
          name: 'Langit Senja',
          banner: banner,
          avatar: avatar,
          participants: [for (final name in _names) name.$2],
        );
        await tester.pumpWidget(
          _app(
            NChatInfoScaffold(
              room: room,
              title: loc.ncGroupInfo,
              compactTitle: room.name,
              primaryTab: loc.ncMembers,
              header: NovaGroupHeader(room: room, online: online),
              actions: [
                AppIconButton(
                  icon: AppIcons.moreHorizontal,
                  tooltip: loc.navMore,
                  onPressed: () {},
                ),
              ],
              slivers: const [],
              media: SpaceMedia(room: room),
            ),
          ),
        );
        await tester.pumpAndSettle();
        for (final element in find.byType(Image).evaluate().toList()) {
          final provider = (element.widget as Image).image;
          await tester.runAsync(() => precacheImage(provider, element));
        }
        await tester.pumpAndSettle();
      }

      final cover = find.byType(NovaProfileBanner);
      final portrait = find.byType(NovaAvatarOverlay);
      await show(_art('profile_banner.jpg'), _art('owner.webp'));
      final first = tester.widget<NovaProfileBanner>(cover).image;
      final bounds = tester.getRect(cover);
      final face = tester.getRect(portrait);
      expect(bounds.topLeft, Offset.zero);
      expect(bounds.right, 393);
      expect(face.center, Offset(bounds.center.dx, bounds.bottom));
      expect(find.text(loc.ncOnlineCount('1')), findsOneWidget);
      await captureNova(tester, 'group-393');
      await show(_art('mitsuha.jpg'), _art('chisato.jpeg'));
      expect(tester.widget<NovaProfileBanner>(cover).image, isNot(first));
      await show('', '');
      expect(tester.widget<NovaProfileBanner>(cover).image, isNull);
      expect(find.text('LS'), findsOneWidget);
      expect(tester.getRect(cover), bounds);
      expect(tester.getRect(portrait), face);
    },
  );

  testWidgets(
    'clan tabs keep member and media queries, category, sort, disclosure and scroll independently',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(393, 852);
      addTearDown(tester.view.reset);
      final loc = lookupAppLocalizations(const Locale('en'));
      final room = Conversation(
        id: 'club',
        kind: 'group',
        clanId: 'hti',
        name: 'Hujatan Teknologi',
        avatar: _art('owner.webp'),
        banner: _art('profile_banner.jpg'),
        participants: [for (final name in _names) name.$2],
      );
      final members = TextEditingController();
      final online = ValueNotifier<int?>(1);
      addTearDown(members.dispose);
      addTearDown(online.dispose);
      final events = <String>[];
      final cards = [
        for (final (i, name) in _names.indexed)
          <String, String>{
            'uid': name.$2,
            'username': name.$2,
            'nickname': name.$1,
            'verified': '${i == 0 || i == 3}',
            'clanTag': 'HTI',
            if (i == 0) 'avatar': _art('profile_banner.jpg'),
            if (i == 2) 'avatar': _art('mitsuha.jpg'),
            if (i == 3) 'avatar': _art('chisato.jpeg'),
          },
      ];
      await tester.pumpWidget(
        _app(
          NChatInfoScaffold(
            room: room,
            title: loc.ncClanInfo,
            compactTitle: room.name,
            primaryTab: loc.ncMembers,
            header: NovaGroupHeader(
              room: room,
              online: online,
              onCall: () => events.add('call'),
              onMessage: () => events.add('message'),
            ),
            actions: [
              AppIconButton(
                icon: AppIcons.moreHorizontal,
                tooltip: loc.navMore,
                onPressed: () => events.add('more'),
              ),
            ],
            slivers: [
              SliverToBoxAdapter(
                child: NovaMemberSearch(
                  controller: members,
                  roles: {'all': loc.msgFilterAll},
                  role: 'all',
                  onRole: events.add,
                  onChanged: events.add,
                ),
              ),
              SliverPadding(
                padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
                sliver: SliverList.builder(
                  itemCount: cards.length,
                  itemBuilder: (context, i) => Material(
                    color: context.appColors.layer,
                    child: NovaMemberTile(
                      member: cards[i],
                      online: i == 0,
                      role: i == 0 ? 'Leader' : '',
                      roleColor: context.appColors.warning,
                      roleDetails: i == 0 ? loc.ncOwnerRowLabel : '',
                      onTap: () => events.add(_names[i].$2),
                    ),
                  ),
                ),
              ),
            ],
            media: SpaceMedia(room: room),
          ),
        ),
      );
      await tester.pumpAndSettle();
      for (final element in find.byType(Image).evaluate().toList()) {
        final provider = (element.widget as Image).image;
        await tester.runAsync(() => precacheImage(provider, element));
      }
      await tester.pumpAndSettle();
      final buttons = find.byType(NChatQuickAction);
      expect(buttons, findsNWidgets(4));
      final top = tester.getTopLeft(buttons.first).dy;
      for (var i = 0; i < 4; i++) {
        expect(tester.getTopLeft(buttons.at(i)).dy, top);
        expect(
          tester.getSize(buttons.at(i)).shortestSide,
          greaterThanOrEqualTo(48),
        );
      }
      expect(find.text(loc.nciMedia), findsNothing);
      expect(find.text(loc.ncSearchMembers), findsOneWidget);
      expect(find.text(loc.ncOwnerRowLabel), findsNothing);
      expect(find.text(loc.ncOnlineCount('1')), findsOneWidget);
      await captureNova(tester, '03-clan-members-393');
      for (final width in [320.0, 360.0, 412.0, 430.0, 768.0]) {
        tester.view.physicalSize = Size(width, 852);
        await tester.pumpAndSettle();
        expect(
          tester.getTopLeft(buttons.first).dy,
          tester.getTopLeft(buttons.last).dy,
        );
        expect(tester.getRect(find.text('Leader')).right, lessThan(width));
        final cover = tester.getRect(find.byType(NovaProfileBanner));
        final avatar = tester.getRect(find.byType(NovaAvatarOverlay));
        expect(cover.topLeft, Offset.zero);
        expect(cover.right, width);
        expect(avatar.center, Offset(width / 2, cover.bottom));
        expect(
          tester.getTopLeft(find.byTooltip(loc.navMore)).dy,
          greaterThanOrEqualTo(24),
        );
        await captureNova(tester, '03-clan-members-${width.toInt()}');
      }
      tester.view.physicalSize = const Size(393, 600);
      await tester.pumpAndSettle();
      await tester.tap(find.text(loc.ntEntryTitle));
      await tester.tap(find.text(loc.ncMessage));
      await tester.tap(find.byTooltip(loc.navMore));
      expect(events, ['call', 'message', 'more']);
      await tester.tap(find.text('Leader'));
      await tester.pumpAndSettle();
      expect(find.text(loc.ncOwnerRowLabel), findsOneWidget);
      expect(events, ['call', 'message', 'more']);
      await tester.enterText(find.byType(TextField), 'Rai');
      await tester.pump(const Duration(milliseconds: 400));
      expect(events.last, 'Rai');
      final scroll = tester
          .widget<CustomScrollView>(find.byType(CustomScrollView))
          .controller!;
      scroll.jumpTo(107);
      await tester.pumpAndSettle();
      final membersOffset = scroll.offset;
      expect(membersOffset, greaterThan(100));
      expect(find.text(loc.ncClanInfo), findsNothing);
      expect(
        find.descendant(
          of: find.byType(NovaCollapsibleAppBar),
          matching: find.text(room.name),
        ),
        findsOneWidget,
      );
      await tester.tap(find.text(loc.ncMedia));
      await tester.pumpAndSettle();
      expect(find.byType(NovaMemberSearch), findsNothing);
      expect(find.byType(NovaMemberTile), findsNothing);
      expect(find.text(loc.roomUnavailable), findsOneWidget);
      expect(find.text(loc.ncNoMedia), findsNothing);
      await tester.tap(find.text(loc.ncmVideos));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('${loc.ncmSort} · ${loc.ncmNewest}'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(loc.ncmOldest));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'screening');
      await tester.pump(const Duration(milliseconds: 400));
      final mediaOffset = scroll.offset;
      await tester.tap(find.text(loc.ncSettings));
      await tester.pumpAndSettle();
      expect(find.byType(TextField), findsNothing);
      expect(find.text(loc.settingsStorage), findsOneWidget);
      scroll.jumpTo(50);
      await tester.pumpAndSettle();
      final settingsOffset = scroll.offset;
      expect(settingsOffset, greaterThan(0));
      await tester.tap(find.text(loc.ncMembers));
      await tester.pumpAndSettle();
      expect(scroll.offset, closeTo(membersOffset, .1));
      expect(find.text(loc.ncOwnerRowLabel), findsOneWidget);
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller!.text,
        'Rai',
      );
      await tester.tap(find.text(loc.ncMedia));
      await tester.pumpAndSettle();
      expect(scroll.offset, closeTo(mediaOffset, .1));
      expect(
        tester
            .widget<NovaMediaCategories>(find.byType(NovaMediaCategories))
            .selected,
        SpaceMediaTab.videos,
      );
      expect(
        find.byTooltip('${loc.ncmSort} · ${loc.ncmOldest}'),
        findsOneWidget,
      );
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller!.text,
        'screening',
      );
      await tester.tap(find.text(loc.ncSettings));
      await tester.pumpAndSettle();
      expect(scroll.offset, closeTo(settingsOffset, .1));
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'role filters expose the active selection and clearing does not discard the text query',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 640);
      addTearDown(tester.view.reset);
      final loc = lookupAppLocalizations(const Locale('id'));
      final controller = TextEditingController(text: 'Mika');
      addTearDown(controller.dispose);
      var role = 'all';
      final queries = <String>[];
      await tester.pumpWidget(
        _app(
          Scaffold(
            body: StatefulBuilder(
              builder: (_, update) => NovaMemberSearch(
                controller: controller,
                roles: {'all': loc.msgFilterAll, 'owner': loc.ncOwnerRowLabel},
                role: role,
                onRole: (next) => update(() => role = next),
                onChanged: queries.add,
              ),
            ),
          ),
          scale: 1.5,
          language: 'id',
        ),
      );
      await tester.tap(find.byTooltip('${loc.ncRoles} · ${loc.msgFilterAll}'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(loc.ncOwnerRowLabel));
      await tester.pumpAndSettle();
      expect(role, 'owner');
      expect(
        find.descendant(
          of: find.byType(InputChip),
          matching: find.text(loc.ncOwnerRowLabel),
        ),
        findsOneWidget,
      );
      final context = tester.element(find.byType(InputChip));
      await tester.tap(
        find.byTooltip(MaterialLocalizations.of(context).deleteButtonTooltip),
      );
      await tester.pumpAndSettle();
      expect(role, 'all');
      expect(find.byType(InputChip), findsNothing);
      expect(controller.text, 'Mika');
      expect(queries, isEmpty);
    },
  );

  testWidgets(
    'large verified member identity, custom role and management remain separate and tappable',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      const name = 'Nama anggota yang sangat panjang dalam ruang komunitas';
      const handle = 'anggota_komunitas_yang_sangat_panjang';
      const role = 'Koordinator diskusi komunitas';
      const extra = 'Pemilik · Ketua';
      final events = <String>[];
      for (final (width, scale) in [
        (320.0, 2.0),
        (360.0, 1.3),
        (393.0, 1.0),
        (412.0, 1.3),
        (430.0, 1.0),
        (768.0, 1.6),
      ]) {
        tester.view.physicalSize = Size(width, 820);
        appTheme = width == 320 || width == 412
            ? AppColors.light
            : AppColors.dark;
        await tester.pumpWidget(
          _app(
            Scaffold(
              body: ListView(
                padding: const EdgeInsets.all(AppSpacing.lg),
                children: [
                  NovaMemberTile(
                    key: ValueKey(width),
                    member: const {
                      'uid': 'andini',
                      'nickname': name,
                      'username': handle,
                      'clanTag': 'HTI',
                      'verified': 'true',
                    },
                    role: role,
                    roleDetails: extra,
                    online: true,
                    trailing: AppIconButton(
                      icon: AppIcons.moreHorizontal,
                      tooltip: 'Kelola',
                      onPressed: () => events.add('manage'),
                    ),
                    onTap: () => events.add('profile'),
                  ),
                ],
              ),
            ),
            scale: scale,
            language: 'id',
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        final nameRect = tester.getRect(find.text(name));
        final verified = tester.getRect(
          find.byWidgetPredicate(
            (widget) => widget is NovaBadge && widget.verified,
          ),
        );
        expect(verified.size, const Size.square(18));
        final clan = tester.getRect(find.byType(NChatClanTag));
        expect(verified.left, greaterThanOrEqualTo(nameRect.right));
        expect(clan.top, greaterThan(nameRect.bottom));
        expect(find.text(extra), findsNothing);
        await tester.tap(find.text(role));
        await tester.pumpAndSettle();
        expect(find.text(extra), findsOneWidget);
        await tester.tap(find.byTooltip('Kelola'));
        await tester.tap(find.text(name));
        await tester.pump();
        expect(events, ['manage', 'profile']);
        events.clear();
      }
    },
  );
}
