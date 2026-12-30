import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_test/flutter_test.dart';
import 'package:kumaanime/core/social/userProfile.dart';
import 'package:kumaanime/features/cosmetics/widgets/nova_nameplate.dart';
import 'package:kumaanime/features/nchat/profile/actions.dart';
import 'package:kumaanime/features/nchat/profile/header.dart';
import 'package:kumaanime/features/nchat/profile/repository.dart';
import 'package:kumaanime/features/nchat/profile/surface.dart';
import 'package:kumaanime/features/badges/badges.dart';
import 'package:kumaanime/ui/models/widgets/profile/wraithAvatarDecoration.dart';
import 'package:material_ui/material_ui.dart';

import 'fixtures/progression_fixture.dart';
import 'nova_capture.dart';

class _ProfileFixture extends ProfileRepository {
  _ProfileFixture({bool owner = false})
    : viewer = owner ? 'writer' : 'reader',
      super('writer');

  @override
  final String viewer;
  @override
  bool get current => true;
  @override
  TestProgressRepository? progression;
  final reads = <String>[];

  @override
  Future<ProfileData> call(String action, [ProfileData data = const {}]) async {
    reads.add(action);
    final item = switch (action) {
      'wishlist' => <String, dynamic>{
        'id': 'favorite',
        'privacy': 'public',
        'version': 2,
        'progress': 8,
        'total': 12,
        'collection': 'Weekend',
        'favorite': true,
        'shared': <String, dynamic>{
          'type': 'anime',
          'title': 'The Paper Sky',
          'source': 'anilist',
          'url': '',
          'poster': '',
          'ref': '7081',
        },
      },
      'board' => <String, dynamic>{
        'id': 'post',
        'privacy': 'friends',
        'version': 1,
        'pinned': true,
        'reacted': false,
        'reactionCount': 8,
        'commentCount': 3,
        'createdAt': DateTime(2026, 10, 10, 16, 15).millisecondsSinceEpoch,
        'body': 'Movie night on Friday. What should we watch next?',
      },
      _ => throw StateError('Unexpected profile read: $action'),
    };
    return {
      'items': [
        item,
        if (action == 'wishlist')
          for (final (ref, title) in [
            ('7125', 'Silver River'),
            ('8360', 'Blue Hour'),
          ])
            <String, dynamic>{
              ...item,
              'id': ref,
              'shared': <String, dynamic>{
                ...(item['shared'] as ProfileData),
                'ref': ref,
                'title': title,
              },
            },
      ],
      'next': null,
    };
  }
}

const _access = {
  'messagePrivacy': true,
  'friendPrivacy': true,
  'callPrivacy': true,
  'videoCallPrivacy': true,
  'boardPrivacy': true,
  'wishlistPrivacy': true,
};

const _visitor = <String, dynamic>{
  'displayName': 'Michael Jackson',
  'nickname': 'Mikey',
  'username': 'michael',
  'role': 'member',
  'badge': 'MEMBER',
  'badges': ['EARLY_SUPPORTER', 'TRANSLATOR'],
  'clanId': 'ht-clan',
  'clanTag': 'HTI',
  'avatarDecorationId': 'wraith',
  'bio': 'Collecting soundtracks and watching anime with friends.',
  'level': 2,
  'xp': 640,
  'createdAt': '2026-09-08',
};

Widget _host(
  Widget child, {
  bool light = false,
  double scale = 1,
  bool reduced = true,
  String locale = 'en',
}) => MaterialApp(
  debugShowCheckedModeBanner: false,
  theme: AppTheme.build(
    light
        ? AppColors.create(brightness: Brightness.light, accent: Colors.teal)
        : AppColors.dark,
  ),
  locale: Locale(locale),
  supportedLocales: AppLocalizations.supportedLocales,
  localizationsDelegates: const [
    AppLocalizations.delegate,
    ...GlobalMaterialLocalizations.delegates,
  ],
  builder: (context, child) => MediaQuery(
    data: MediaQuery.of(context).copyWith(
      disableAnimations: reduced,
      textScaler: TextScaler.linear(scale),
    ),
    child: child!,
  ),
  home: Scaffold(body: child),
);

Widget _layout(
  _ProfileFixture repo,
  ProfileData document,
  ValueChanged<ProfileCommand> onAction, {
  String status = '',
  ProfileData? access = _access,
  Object? failure,
  VoidCallback? retry,
}) {
  final relationship = repo.self ? 'self' : status;
  return ProfileLayout(
    key: ValueKey(repo.viewer),
    repo: repo,
    document: document,
    profile: UserProfile.fromMap(document),
    status: relationship,
    access: access,
    accessFailure: failure,
    onRetry: retry,
    showBack: true,
    heroTag: 'profile-avatar',
    actions: ProfileActionBar(
      status: relationship,
      access: access ?? const {},
      callable: true,
      onAction: onAction,
    ),
  );
}

Future<void> _screen(WidgetTester tester, {double width = 393}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = Size(width, 852);
  addTearDown(tester.view.reset);
  await tester.runAsync(loadNovaFonts);
}

Future<void> _settleArt(WidgetTester tester) async {
  await tester.pumpAndSettle();
  final artwork = find.descendant(
    of: find.byType(NChatProfileHeader),
    matching: find.byType(Image),
  );
  for (final element in artwork.evaluate()) {
    final provider = (element.widget as Image).image;
    await tester.runAsync(() => precacheImage(provider, element));
  }
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
    'visitor identity, permitted contact actions and private sections',
    (tester) async {
      await _screen(tester);
      final actions = <ProfileCommand>[];
      final repo = _ProfileFixture();
      await tester.pumpWidget(
        _host(
          _layout(
            repo,
            _visitor,
            actions.add,
            access: {
              ..._access,
              'boardPrivacy': false,
              'wishlistPrivacy': false,
            },
          ),
        ),
      );
      await _settleArt(tester);
      expect(
        find.byWidgetPredicate((w) => w is Hero && w.tag == 'profile-avatar'),
        findsNothing,
      );
      expect(
        tester.widget<NovaNameplate>(find.byType(NovaNameplate)).animate,
        isFalse,
      );
      expect(find.text('Mikey'), findsNothing);
      expect(find.text('Member'), findsOneWidget);
      expect(find.text('MEMBER'), findsNothing);
      expect(find.byType(WraithAvatarDecoration), findsOneWidget);
      expect(find.text('The Paper Sky'), findsNothing);
      expect(find.text('Edit Profile'), findsNothing);
      await captureNova(tester, '06-visitor-393');
      await tester.tap(find.text('Message'));
      for (final label in ['Add friend', 'Voice call', 'More']) {
        final action = find.byWidgetPredicate(
          (w) => w is AppIconButton && w.tooltip == label,
        );
        expect(tester.getSize(action).shortestSide, greaterThanOrEqualTo(48));
        await tester.tap(action);
      }
      expect(actions, [
        ProfileCommand.message,
        ProfileCommand.add,
        ProfileCommand.voice,
        ProfileCommand.more,
      ]);
      await tester.tap(find.text('Board'));
      await tester.pumpAndSettle();
      expect(find.text('This section is private.'), findsOneWidget);
      expect(find.text('Retry'), findsNothing);
      expect(repo.reads, isEmpty);
    },
  );

  testWidgets('renewal and expiry update credits without auto-equipping legacy grants', (
    tester,
  ) async {
    await _screen(tester);
    final repo = _ProfileFixture();
    Future<void> show(ProfileData membership) async {
      await tester.pumpWidget(
        _host(_layout(repo, {
          'displayName': 'Nora',
          'role': 'member',
          'badges': ['TRANSLATOR', 'EARLY_SUPPORTER'],
          ...membership,
        }, (_) {}, access: const {})),
      );
      await tester.pumpAndSettle();
    }

    const benefits = {
      'subscriptionActive': true,
      'subscriberRole': 'premium',
      'subscriptionBadgeIds': ['PREMIUM', 'EARLY_ACCESS', 'PREMIUM'],
    };
    await show({...benefits, 'clanId': 'clan1', 'clanTag': 'OWL'});
    expect(find.text('OWL'), findsOneWidget);
    expect(find.text('Premium'), findsOneWidget);
    expect(find.text('Early Access'), findsNothing);
    final more = find.textContaining('(+1)');
    await tester.ensureVisible(more);
    await tester.tap(more);
    await tester.pumpAndSettle();
    expect(find.text('Early Access'), findsOneWidget);
    expect(find.byType(NovaBadge), findsNothing);
    expect(find.text('Badge collection'), findsNothing);
    await show({
      ...benefits,
      'subscriptionActiveUntil': DateTime.utc(2000),
      'clanId': '',
      'clanTag': 'OWL',
    });
    expect(find.text('OWL'), findsNothing);
    expect(find.text('Premium'), findsNothing);
    expect(find.text('Early Access'), findsNothing);
    expect(find.text('Translator'), findsOneWidget);
    await show({
      'subscriberRole': 'supporter',
      'subscriptionLifetime': true,
      'socialLinks': ['https://example.org/nora'],
      'connections': [
        {'platform': 'Forum', 'handle': 'Nora Reader', 'verified': true},
      ],
    });
    expect(find.text('Supporter'), findsOneWidget);
    expect(find.text('example.org'), findsOneWidget);
    expect(find.text('Nora Reader'), findsOneWidget);
    await show({});
    expect(find.text('Supporter'), findsNothing);
    expect(find.text('Nora Reader'), findsNothing);
    expect(find.text('example.org'), findsNothing);
    expect(find.text('Translator'), findsOneWidget);
  });

  testWidgets('old account metadata never generates tenure or elevated roles', (
    tester,
  ) async {
    await _screen(tester, width: 375);
    final repo = _ProfileFixture();
    final created = DateTime.now().subtract(const Duration(days: 90));
    Future<void> show(String role, List<String> badges) async {
      await tester.pumpWidget(
        _host(_layout(repo, {
          'displayName': 'Raihan Nugroho',
          'role': role,
          'badge': role,
          'badges': badges,
          'createdAt': created,
          'achievementsVisible': true,
        }, (_) {}, access: const {})),
      );
      await tester.pumpAndSettle();
    }

    await show('member', ['FOUNDING', 'MEMBER_1M']);
    expect(find.text('1 month member'), findsNothing);
    expect(find.text('MEMBER_1M'), findsNothing);
    expect(find.text('Member'), findsOneWidget);
    expect(find.text('Founder'), findsNothing);
    expect(find.byType(NovaBadge), findsNothing);
    await show('founder', ['CONTRIBUTOR']);
    expect(find.text('1 month member'), findsNothing);
    expect(find.text('Founder'), findsOneWidget);
    await show('founder', ['FOUNDING', 'DEVELOPER', 'CONTRIBUTOR', 'MEMBER']);
    for (final label in ['Founding Member', 'Developer', 'Contributor']) {
      expect(find.text(label), findsOneWidget);
    }
    expect(find.textContaining('(+'), findsNothing);
    expect(find.text('1 month member'), findsNothing);
    expect(find.text('MEMBER'), findsNothing);
    await tester.ensureVisible(find.text('Contributor'));
    await tester.pumpAndSettle();
    await captureNova(tester, 'founder-badges-375');
  });

  testWidgets('owner keeps banner, avatar and actions across Main and Board', (
    tester,
  ) async {
    await _screen(tester);
    String art(String path) =>
        'data:image/webp;base64,${base64Encode(File(path).readAsBytesSync())}';
    final repo = _ProfileFixture(owner: true);
    final progression = TestProgressRepository(repo.viewer);
    addTearDown(progression.updates.close);
    progression.data = {
      ...progressData(uid: repo.uid),
      'xp': 14400,
      'level': 12,
      'levelStartXp': 14400,
      'nextLevelXp': 16900,
      'rank': 4,
    };
    repo.progression = progression;
    final actions = <ProfileCommand>[];
    final owner = <String, dynamic>{
      ..._visitor,
      'displayName': 'Raihan Nugroho',
      'username': 'rayh4ze_id',
      'verified': true,
      'role': 'founder',
      'badge': 'Founder',
      'badges': ['FOUNDING', 'DEVELOPER', 'CONTRIBUTOR', 'MEMBER'],
      'createdAt': DateTime.now().subtract(const Duration(days: 90)),
      'level': 12,
      'xp': 14400,
      'customStatus': 'Looking for a new series',
      'bio': 'Weekend watch parties and late-night playlists.',
      'bannerUrl': art('assets/decorations/banners/galaxy.webp'),
      'avatarUrl': art('lib/assets/images/owner.webp'),
      'subscriptionActive': true,
      'subscriberRole': 'early_access',
      'subscriptionBadgeIds': ['EARLY_ACCESS'],
      'serverTag': '',
    };
    await tester.pumpWidget(_host(_layout(repo, owner, actions.add)));
    await _settleArt(tester);
    final avatar = tester.getRect(find.byType(WraithAvatarDecoration));
    final cover = tester.getRect(find.byType(NovaProfileBanner));
    expect(cover.topLeft, Offset.zero);
    expect(cover.right, tester.view.physicalSize.width);
    expect(
      tester.widget<Image>(find.descendant(
        of: find.byType(NovaProfileBanner),
        matching: find.byType(Image),
      )).fit,
      BoxFit.cover,
    );
    expect(avatar.center.dy, closeTo(cover.bottom, 4));
    expect(find.text('Level 12  ·  14,400 XP'), findsOneWidget);
    expect(find.text('2,500 XP to level 13'), findsOneWidget);
    expect(find.text('Nova Diamond'), findsOneWidget);
    expect(find.text('otaku'), findsNothing);
    expect(find.text('The Paper Sky'), findsOneWidget);
    expect(find.text('Mutual friends'), findsNothing);
    expect(find.byWidgetPredicate((w) => w is NovaBadge && w.verified), findsOneWidget);
    expect(find.text('Badge collection'), findsOneWidget);
    await captureNova(tester, '10-owner-393');
    final more = find.textContaining('(+1)');
    await Scrollable.ensureVisible(tester.element(more), alignment: .6);
    await tester.pumpAndSettle();
    await tester.tap(more);
    await tester.pumpAndSettle();
    expect(find.text('Early Access'), findsOneWidget);
    expect(find.text('Founding Member'), findsOneWidget);
    expect(find.text('1 month member'), findsNothing);
    await captureNova(tester, 'founder-owner-badges-393');
    tester.widget<CustomScrollView>(find.byType(CustomScrollView)).controller!.jumpTo(0);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Edit Profile'));
    await tester.tap(find.byTooltip('Settings'));
    await tester.tap(find.byTooltip('Share profile'));
    expect(actions, [
      ProfileCommand.edit,
      ProfileCommand.settings,
      ProfileCommand.share,
    ]);
    await tester.tap(find.text('Board'));
    await tester.pumpAndSettle();
    expect(find.text('New post'), findsOneWidget);
    expect(find.text('The Paper Sky'), findsNothing);
    expect(tester.getRect(find.byType(WraithAvatarDecoration)), avatar);
    expect(repo.reads, ['wishlist', 'board']);
    await captureNova(tester, '09-owner-board-393');
  });

  testWidgets(
    'private identity is redacted even when relationship changes with old data in memory',
    (tester) async {
      await _screen(tester, width: 320);
      final repo = _ProfileFixture();
      final actions = <ProfileCommand>[];
      for (final status in ['blocked', 'unavailable']) {
        await tester.pumpWidget(
          _host(_layout(repo, _visitor, actions.add, status: status)),
        );
        await tester.pumpAndSettle();
        expect(find.text('Michael Jackson'), findsNothing);
        expect(find.text('@michael'), findsNothing);
        expect(find.byType(WraithAvatarDecoration), findsNothing);
        expect(find.text('Board'), findsNothing);
        expect(find.byTooltip('Voice call'), findsNothing);
        expect(find.text('Message'), findsNothing);
        if (status == 'blocked') {
          await tester.tap(find.text('Unblock'));
          expect(actions.single, ProfileCommand.unblock);
        } else {
          expect(find.text('Unblock'), findsNothing);
        }
      }
      expect(repo.reads, isEmpty);
    },
  );

  testWidgets(
    'retrying a failed access read keeps the selected tab and never treats network failure as private',
    (tester) async {
      await _screen(tester, width: 360);
      final repo = _ProfileFixture();
      final actions = <ProfileCommand>[];
      var retries = 0;
      Widget page() => _host(
        _layout(
          repo,
          {..._visitor, 'avatarDecorationId': 'none'},
          actions.add,
          access: retries == 0 ? null : _access,
          failure: retries == 0
              ? TimeoutException('sensitive backend detail')
              : null,
          retry: () => retries++,
        ),
      );
      await tester.pumpWidget(page());
      await tester.pumpAndSettle();
      expect(find.text('Michael Jackson'), findsOneWidget);
      expect(find.text('Message'), findsNothing);
      await tester.tap(find.text('Board'));
      await tester.pumpAndSettle();
      expect(find.text(lookupAppLocalizations(const Locale('en')).novaRequestTimeout), findsOneWidget);
      expect(find.text('This section is private.'), findsNothing);
      expect(find.textContaining('sensitive backend'), findsNothing);
      expect(repo.reads, isEmpty);
      await tester.tap(find.text('Retry'));
      await tester.pumpWidget(page());
      await tester.pumpAndSettle();
      expect(retries, 1);
      expect(repo.reads, ['board']);
      expect(find.text('Retry'), findsNothing);
      expect(find.text('Message'), findsOneWidget);
    },
  );

  testWidgets(
    'large text keeps verification beside the name and expands the collection without revealing private fields',
    (tester) async {
      await _screen(tester, width: 320);
      const displayName = 'Rania Maharani Andriani Rose';
      final repo = _ProfileFixture();
      final actions = <ProfileCommand>[];
      final data = <String, dynamic>{
        ..._visitor,
        'avatarDecorationId': 'none',
        'displayName': displayName,
        'verified': true,
        'badges': [
          'VIP',
          'DONATOR',
          'CONTRIBUTOR',
          'TRANSLATOR',
          'EARLY_SUPPORTER',
        ],
        'customStatus': 'Private message',
        'showStatus': false,
        'showSocialLinks': false,
        'socialLinks': ['https://private.example.org'],
        'online': true,
        'onlineUntil': DateTime(2099, 1, 1),
        'lastSeen': DateTime(2026, 1, 1),
        'nchatPrefs': {'presence': 'offline'},
      };
      for (final width in [320.0, 360.0, 412.0, 430.0, 768.0]) {
        tester.view.physicalSize = Size(width, 900);
        await tester.pumpWidget(
          _host(
            _layout(
              repo,
              data,
              actions.add,
              access: const {'messagePrivacy': true, 'friendPrivacy': true},
            ),
            light: true,
            scale: 2,
            locale: 'id',
          ),
        );
        await tester.pumpAndSettle();
        final name = find.text(displayName);
        expect(
          tester.renderObject<RenderParagraph>(name).didExceedMaxLines,
          isFalse,
        );
        expect(
          tester.getRect(name).right,
          lessThanOrEqualTo(
            tester.getRect(find.byWidgetPredicate((w) => w is NovaBadge && w.verified)).left,
          ),
        );
        expect(find.text('Private message'), findsNothing);
        expect(
          tester.widget<FluentAvatar>(find.byType(FluentAvatar).first).online,
          isFalse,
        );
        expect(find.text('private.example.org'), findsNothing);
        expect(find.byTooltip('Panggilan suara'), findsNothing);
        expect(
          find.byWidgetPredicate(
            (w) => w is AppIconButton && w.tooltip == 'Tambah teman',
          ),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      }
      await captureNova(tester, '06-visitor-large-text-id-768');
      expect(find.text('Pendukung awal'), findsNothing);
      final expand = find.textContaining('Selengkapnya');
      await Scrollable.ensureVisible(tester.element(expand), alignment: .6);
      await tester.pumpAndSettle();
      await tester.tap(expand);
      await tester.pumpAndSettle();
      expect(find.text('Pendukung awal'), findsOneWidget);
      expect(find.text('Penerjemah'), findsOneWidget);
      expect(repo.reads, isEmpty);
    },
  );

  testWidgets(
    'cover reaches the status bar, scales artwork and restores a deep tab offset',
    (tester) async {
      await _screen(tester);
      final repo = _ProfileFixture(owner: true);
      final document = {
        ..._visitor,
        'avatarDecorationId': 'none',
        'bio': List.filled(80, 'Weekend watch party').join('\n'),
        'bannerUrl': 'data:image/webp;base64,${base64Encode(File('assets/decorations/banners/galaxy.webp').readAsBytesSync())}',
      };
      tester.view.padding = FakeViewPadding(top: 32);
      for (final (size, light, reduced) in [
        (const Size(320, 640), false, false),
        (const Size(1024, 768), true, true),
      ]) {
        tester.view.physicalSize = size;
        await tester.pumpWidget(_host(
          _layout(repo, document, (_) {}),
          light: light,
          reduced: reduced,
        ));
        await _settleArt(tester);
        final cover = find.byType(NovaProfileBanner);
        final art = find.descendant(of: cover, matching: find.byType(Image));
        final avatar = find.byType(NovaProfileAvatar);
        final bar = find.byType(NovaCollapsingAppBar);
        final name = find.descendant(of: bar, matching: find.text('Michael Jackson'));
        final scroll = tester.widget<CustomScrollView>(find.byType(CustomScrollView)).controller!;
        final expanded = tester.getRect(cover);
        expect(expanded.topLeft, Offset.zero);
        expect(expanded.right, size.width);
        expect(tester.getTopLeft(find.byTooltip('Back')).dy, greaterThanOrEqualTo(32));
        expect(tester.getRect(avatar).center.dy, closeTo(expanded.bottom, 1));
        expect(name, findsNothing);
        await captureNova(tester, '19-profile-expanded-${size.width.toInt()}');
        final initialWidth = tester.getRect(avatar).width;
        scroll.jumpTo(48);
        await tester.pump();
        final offset = tester.getRect(art).top;
        expect(offset, reduced ? equals(-48.0) : inExclusiveRange(-48, 0));
        expect(tester.getRect(avatar).width, reduced ? equals(initialWidth) : lessThan(initialWidth));
        scroll.jumpTo(460);
        await tester.pumpAndSettle();
        expect(name, findsOneWidget);
        expect(tester.getTopLeft(find.text('Board')).dy, greaterThanOrEqualTo(32 + kToolbarHeight));
        await captureNova(tester, '19-profile-collapsed-${size.width.toInt()}');
        final originalOffset = scroll.offset;
        await tester.tap(find.text('Board'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Main'));
        await tester.pumpAndSettle();
        expect(scroll.offset, closeTo(originalOffset, .1));
        scroll.jumpTo(0);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      }
    },
  );

  testWidgets(
    'leaving the header stops the entrance without replaying it on scroll back',
    (tester) async {
      await _screen(tester, width: 360);
      final actions = <ProfileCommand>[];
      await tester.pumpWidget(
        _host(
          _layout(
            _ProfileFixture(),
            {
              ..._visitor,
              'avatarDecorationId': 'none',
              'bio': List.filled(36, 'Weekend watch party').join('\n'),
            },
            actions.add,
            access: const {},
          ),
          reduced: false,
        ),
      );
      await tester.pumpAndSettle();
      final avatar = find.byWidgetPredicate(
        (w) => w is Hero && w.tag == 'profile-avatar',
      );
      final plate = find.byType(NovaNameplate);
      expect(avatar, findsOneWidget);
      expect(tester.widget<NovaNameplate>(plate).animate, isTrue);
      final scroll = tester.state<ScrollableState>(
        find
            .descendant(
              of: find.byType(CustomScrollView),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      scroll.position.jumpTo(240);
      await tester.pumpAndSettle();
      expect(tester.widget<NovaNameplate>(plate).animate, isFalse);
      scroll.position.jumpTo(0);
      await tester.pumpAndSettle();
      expect(tester.widget<NovaNameplate>(plate).animate, isFalse);
      expect(find.text('Michael Jackson'), findsOneWidget);
    },
  );

  testWidgets(
    'incoming and outgoing requests never offer a second add; calls need both grants and device support',
    (tester) async {
      await _screen(tester, width: 320);
      final actions = <ProfileCommand>[];
      Future<void> show(String status, {bool callable = true}) async {
        await tester.pumpWidget(
          _host(
            ProfileActionBar(
              access: _access,
              callable: callable,
              status: status,
              onAction: actions.add,
            ),
            scale: 1.5,
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byTooltip('Add friend'), findsNothing);
      }

      await show('incoming');
      await tester.tap(find.text('Accept'));
      await tester.tap(find.byTooltip('Decline'));
      await show('outgoing');
      await tester.tap(find.byTooltip('Cancel request'));
      await show('accepted', callable: false);
      expect(find.byTooltip('Voice call'), findsNothing);
      expect(find.byTooltip('Video call'), findsNothing);
      expect(actions, [
        ProfileCommand.accept,
        ProfileCommand.decline,
        ProfileCommand.cancel,
      ]);
    },
  );
}
