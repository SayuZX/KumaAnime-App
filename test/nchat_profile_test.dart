import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter/services.dart' show FontLoader, rootBundle;
import 'package:flutter_test/flutter_test.dart';
import 'package:kumaanime/core/social/userProfile.dart';
import 'package:kumaanime/features/nchat/profile/actions.dart';
import 'package:kumaanime/features/nchat/profile/board.dart';
import 'package:kumaanime/features/nchat/profile/content.dart';
import 'package:kumaanime/features/nchat/profile/repository.dart';
import 'package:kumaanime/features/nchat/profile/surface.dart';
import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/features/nchat/profile/overview.dart';
import 'package:kumaanime/features/nchat/profile/wishlist.dart';

class _ProfileFixture extends ProfileRepository {
  _ProfileFixture(this.viewer, {this.items = const []}) : super('writer');
  final List<ProfileData> items;
  @override
  final String viewer;
  @override
  bool get current => true;
  @override
  Future<ProfileData> call(
    String action, [
    ProfileData data = const {},
  ]) async => {'items': items, 'next': null};
}

Widget _host(Widget child) => MaterialApp(
  debugShowCheckedModeBanner: false,
  theme: AppTheme.build(AppColors.dark),
  locale: const Locale('en'),
  supportedLocales: AppLocalizations.supportedLocales,
  localizationsDelegates: const [
    AppLocalizations.delegate,
    ...GlobalMaterialLocalizations.delegates,
  ],
  home: Scaffold(body: child),
);

void main() {
  testWidgets(
    'wishlist keeps progress, music and owner controls reachable at phone width',
    (tester) async {
      const capture = String.fromEnvironment('IDENTITY_CAPTURE');
      final boundary = GlobalKey();
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(360, 800);
      addTearDown(tester.view.reset);
      if (capture.isNotEmpty) {
        await tester.runAsync(() async {
          await (FontLoader('NotoSans')
                ..addFont(
                  rootBundle.load('lib/assets/fonts/NotoSans-Regular.ttf'),
                )
                ..addFont(
                  rootBundle.load('lib/assets/fonts/NotoSans-Bold.ttf'),
                ))
              .load();
          await (FontLoader('MaterialIcons')
                ..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf')))
              .load();
        });
      }
      final repo = _ProfileFixture(
        'writer',
        items: [
          for (final (type, title) in [
            ('anime', 'The Paper Sky'),
            ('series', 'A Season in the City'),
            ('music', 'Silver River'),
          ])
            {
              'id': type,
              'shared': {'type': type, 'title': title, 'poster': ''},
              'privacy': 'private',
              'progress': 3,
              'total': 8,
              'collection': 'Weekend',
            },
        ],
      );
      await tester.pumpWidget(
        RepaintBoundary(
          key: boundary,
          child: _host(
            CustomScrollView(
              slivers: [
                SliverPadding(
                  padding: const EdgeInsets.all(16),
                  sliver: ProfileWishlist(repo: repo, revision: 1),
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      if (capture.isNotEmpty) {
        await tester.runAsync(() async {
          final image =
              await (boundary.currentContext!.findRenderObject()
                      as RenderRepaintBoundary)
                  .toImage();
          final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
          image.dispose();
          await File(
            'output/nova-rework/$capture/identity-wishlist-360-1.0.png',
          ).writeAsBytes(bytes!.buffer.asUint8List());
        });
      }
      expect(find.text('Silver River'), findsOneWidget);
      expect(find.byType(AppContentCard), findsNWidgets(2));
      expect(
        tester.getTopLeft(find.text('The Paper Sky')).dy,
        tester.getTopLeft(find.text('A Season in the City')).dy,
      );
      expect(
        find.descendant(
          of: find.byType(ListTile),
          matching: find.text('Silver River'),
        ),
        findsOneWidget,
      );
      expect(find.byType(LinearProgressIndicator), findsNWidgets(2));
      await tester.tap(find.byType(PopupMenuButton<String>).first);
      await tester.pumpAndSettle();
      expect(find.text('Edit'), findsOneWidget);
      expect(find.text('Delete'), findsOneWidget);
    },
  );

  testWidgets('the owner alone can add to the board and wishlist', (
    tester,
  ) async {
    for (final viewer in ['writer', 'visitor']) {
      final repo = _ProfileFixture(viewer);
      await tester.pumpWidget(
        _host(
          CustomScrollView(
            slivers: [
              ProfileBoard(repo: repo, revision: 1),
              ProfileWishlist(repo: repo, revision: 1),
            ],
          ),
        ),
      );
      await tester.pumpAndSettle();
      final permission = viewer == 'writer' ? findsOneWidget : findsNothing;
      expect(find.text('New post'), permission);
      expect(find.text('Add a title'), permission);
      expect(find.text('No posts yet.'), findsOneWidget);
    }
  });

  testWidgets(
    'signed-out deep links cannot paint a previous viewer’s name or board',
    (tester) async {
      await tester.pumpWidget(
        _host(
          const ProfileSurface(
            uid: 'writer',
            fallbackName: 'Previous contact',
            heroTag: 'hero',
            initialTab: ProfileTab.board,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Sign in to find and add friends.'), findsOneWidget);
      expect(find.text('Previous contact'), findsNothing);
      expect(find.byType(ProfileBoard), findsNothing);
    },
  );

  test('tracked titles and playlist shares keep their actual kind in wishlist filters', () {
    final loc = lookupAppLocalizations(const Locale('en'));
    for (final (type, source, label) in [
      ('nova', 'manga', 'Manga'),
      ('music', 'youtube-playlist', 'Playlist'),
      ('anime', 'anilist', 'Anime'),
    ]) {
      final kind = profileContentKind({'type': type, 'source': source});
      expect(contentType(loc, kind), label);
    }
  });

  test('profile links only route one trusted, unambiguous UID', () {
    const uid = 'novA_person-01';
    expect(profileUidFromLink(novaProfileLink(uid)), uid);
    for (final uri in [
      'https://n.chat/profile/$uid/extra',
      'https://n.chat/profile/$uid?viewer=someone-else',
      'https://n.chat/profile/$uid#private',
      'https://n.chat/profile/name%2Ffriend',
      'https://n.chat/profile/',
      'https://n.chat/profile/has%20spaces',
      'https://another.example/profile/$uid',
      'https://account@n.chat/profile/$uid',
      'https://n.chat:3000/profile/$uid',
      'http://n.chat/profile/$uid',
    ]) {
      expect(profileUidFromLink(Uri.parse(uri)), isNull, reason: uri);
    }
  });

  test(
    'changing sharing opt-in cannot resurrect owner-only status or links',
    () {
      final profile =
          UserProfile.fromMap({'showStatus': false, 'showSocialLinks': false})
            ..restorePrivate({
              'customStatus': 'Off duty',
              'socialLinks': ['https://example.org/me'],
            });
      final edited = profile.copy()..shareActivity = true;
      expect(edited.publicChangesSince(profile), {'shareActivity': true});
      expect(edited.privateChangesSince(profile), isEmpty);
      expect(edited.visibleStatus, isEmpty);
      expect(edited.visibleSocialLinks, isEmpty);
      expect(profile.shareActivity, isFalse);
      expect(
        UserProfile.fromMap({'shareActivity': 'true'}).shareActivity,
        isFalse,
      );
    },
  );

  test(
    'unknown episode count permits progress but a known total is a hard bound',
    () {
      expect(validProfileProgress(102, 0), isTrue);
      expect(validProfileProgress(5, 5), isTrue);
      for (final (n, total) in [
        (6, 5),
        (-1, 0),
        (0, -1),
        (100001, 0),
        (0, 100001),
        (null, 1),
        (1, null),
      ]) {
        expect(validProfileProgress(n, total), isFalse);
      }
    },
  );

  test(
    'membership dates preserve legacy seconds, milliseconds and ISO instants',
    () {
      final date = DateTime.utc(2024, 2, 29, 11, 15);
      final ms = date.millisecondsSinceEpoch;
      for (final value in [date, ms, ms ~/ 1000, date.toIso8601String()]) {
        expect(profileDate(value)?.toUtc(), date);
      }
      expect(profileDate(0), isNull);
      expect(profileDate('not a date'), isNull);
    },
  );
}
