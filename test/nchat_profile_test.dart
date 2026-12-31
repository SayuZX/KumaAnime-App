import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter/services.dart' show FontLoader, rootBundle;
import 'package:flutter_test/flutter_test.dart';
import 'package:kumaanime/core/monetization/novaFunctions.dart';
import 'package:kumaanime/core/social/userProfile.dart';
import 'package:kumaanime/features/nchat/profile/actions.dart';
import 'package:kumaanime/features/nchat/profile/board.dart';
import 'package:kumaanime/features/nchat/profile/content.dart';
import 'package:kumaanime/features/nchat/profile/repository.dart';
import 'package:kumaanime/features/nchat/profile/surface.dart';
import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/features/nchat/profile/overview.dart';
import 'package:kumaanime/features/nchat/profile/wishlist.dart';

import 'nova_capture.dart';

class _ProfileFixture extends ProfileRepository {
  _ProfileFixture(this.viewer, {this.items = const [], this.reply})
    : super('writer');
  final List<ProfileData> items;
  final FutureOr<ProfileData> Function(String action, ProfileData data)? reply;
  bool active = true;
  @override
  final String viewer;
  @override
  bool get current => active;
  @override
  Future<ProfileData> call(
    String action, [
    ProfileData data = const {},
  ]) async => reply?.call(action, data) ?? {'items': items, 'next': null};
}

ProfileData _post(String body, {String id = 'post', int version = 1}) => {
  'id': id,
  'body': body,
  'createdAt': DateTime(2026, 9, 14, 18, 40).millisecondsSinceEpoch,
  'privacy': 'friends',
  'version': version,
  'pinned': true,
  'reacted': false,
  'reactionCount': 18,
  'commentCount': 5,
  'media': null,
  'shared': null,
};

ProfileData _wish(
  String id,
  String title, {
  String type = 'anime',
  String poster = '',
}) => {
  'id': id,
  'shared': {
    'type': type,
    'title': title,
    'ref': id,
    'source': type == 'anime' ? 'anilist' : 'catalog',
    'url': '',
    'poster': poster,
  },
  'privacy': 'private',
  'progress': 3,
  'total': 8,
  'collection': 'Weekend',
  'favorite': true,
  'version': 1,
};

Widget _host(
  Widget child, {
  String locale = 'en',
  bool light = false,
  double scale = 1,
}) => MaterialApp(
  debugShowCheckedModeBanner: false,
  theme: AppTheme.build(
    light
        ? AppColors.create(brightness: Brightness.light, accent: Colors.teal)
        : AppColors.dark,
  ),
  locale: Locale(locale),
  builder: (context, child) => MediaQuery(
    data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
    child: child!,
  ),
  supportedLocales: AppLocalizations.supportedLocales,
  localizationsDelegates: const [
    AppLocalizations.delegate,
    ...GlobalMaterialLocalizations.delegates,
  ],
  home: Scaffold(body: child),
);

Widget _board(_ProfileFixture repo, {int revision = 1}) => _host(
  CustomScrollView(
    slivers: [ProfileBoard(repo: repo, revision: revision)],
  ),
);

Future<void> _press(WidgetTester tester, Finder target) async {
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
  await tester.tap(target);
  await tester.pumpAndSettle();
}

Future<void> _cachePoster(
  WidgetTester tester,
  String url,
  String path,
  int width,
) async {
  final key = await ResizeImage.resizeIfNeeded(
    width,
    null,
    CachedNetworkImageProvider(url),
  ).obtainKey(ImageConfiguration.empty);
  await tester.runAsync(() async {
    final image = await decodeImageFromList(File(path).readAsBytesSync());
    imageCache.putIfAbsent(
      key,
      () => OneFrameImageStreamCompleter(Future.value(ImageInfo(image: image))),
    );
  });
  addTearDown(() => imageCache.evict(key));
}

void main() {
  testWidgets(
    'owner board and favorites show real content, not a save error on retrieval',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(393, 852);
      addTearDown(tester.view.reset);
      await tester.runAsync(loadNovaFonts);
      String art(String path) =>
          'data:image/webp;base64,${base64Encode(File(path).readAsBytesSync())}';
      final document = <String, dynamic>{
        'displayName': 'Raihan Nugroho',
        'username': 'rayh4ze_id',
        'verified': true,
        'role': 'founder',
        'badges': ['FOUNDING', 'DEVELOPER', 'CONTRIBUTOR', 'MEMBER'],
        'xp': 14400,
        'level': 12,
        'serverTag': '',
        'customStatus': 'Movie night on Friday',
        'bio': 'I collect soundtracks and trade film recommendations.',
        'avatarUrl': art('lib/assets/images/owner.webp'),
        'bannerUrl': art('assets/decorations/banners/galaxy.webp'),
      };
      final titles = <ProfileData>[];
      for (final (i, (title, image)) in const [
        ('The Paper Sky', 'mitsuha.jpg'),
        ('Beyond the City', 'chisato.jpeg'),
        ('Nightfall', 'profile_banner.jpg'),
      ].indexed) {
        final url = 'https://profiles.invalid/$image';
        await _cachePoster(tester, url, 'lib/assets/images/$image', 128);
        titles.add(_wish('${i + 1}', title, poster: url));
      }
      final posts = [
        _post('Friday screening at eight. Which film should we start with?'),
        {
          ..._post(
            'Finally caught up on the last two episodes. That ending!',
            id: 'second',
          ),
          'pinned': false,
          'privacy': 'public',
          'reacted': true,
        },
      ];
      final loc = lookupAppLocalizations(const Locale('en'));
      final unavailable = {'wishlist', 'board'};
      final repo = _ProfileFixture(
        'writer',
        reply: (action, data) {
          if (unavailable.remove(action)) {
            throw const NovaMemberException('internal', 'backend_unavailable');
          }
          return {'items': action == 'board' ? posts : titles, 'next': null};
        },
      );
      final commands = <ProfileCommand>[];
      const access = {'boardPrivacy': true, 'wishlistPrivacy': true};
      await tester.pumpWidget(
        _host(
          ProfileLayout(
            repo: repo,
            profile: UserProfile.fromMap(document),
            document: document,
            status: 'self',
            access: access,
            actions: ProfileActionBar(
              status: 'self',
              access: access,
              callable: true,
              onAction: commands.add,
            ),
            heroTag: 'profile-photo',
            showBack: true,
          ),
        ),
      );
      await tester.pumpAndSettle();
      for (final element in find.byType(Image).evaluate()) {
        final provider = (element.widget as Image).image;
        await tester.runAsync(() => precacheImage(provider, element));
      }
      await tester.pumpAndSettle();
      expect(find.text(loc.novaServiceUnavailable), findsOneWidget);
      expect(find.textContaining("Couldn't save"), findsNothing);
      await captureNova(tester, '10-favorites-read-error-393');
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();
      expect(find.text('The Paper Sky'), findsOneWidget);
      expect(find.text('Favorite anime and movies'), findsOneWidget);
      await captureNova(tester, '10-favorites-393');
      await tester.tap(find.text('Edit Profile'));
      await tester.pumpAndSettle();
      expect(commands, [ProfileCommand.edit]);
      await tester.tap(find.text('Board'));
      await tester.pumpAndSettle();
      expect(find.text(loc.novaServiceUnavailable), findsOneWidget);
      expect(find.textContaining("Couldn't save"), findsNothing);
      await captureNova(tester, '09-board-read-error-393');
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();
      expect(find.text(posts[0]['body'] as String), findsOneWidget);
      expect(find.text('New post'), findsOneWidget);
      expect(find.textContaining("Couldn't save"), findsNothing);
      await captureNova(tester, '09-board-393');
      await tester.tap(find.text('Wishlist'));
      await tester.pumpAndSettle();
      expect(find.byType(AppContentCard), findsNWidgets(3));
      await captureNova(tester, '10-wishlist-393');
    },
  );

  testWidgets(
    'board and favorites handle server, malformed and permission failures as reads',
    (tester) async {
      var request = 0;
      final loc = lookupAppLocalizations(const Locale('en'));
      final repo = _ProfileFixture(
        'visitor',
        reply: (action, data) {
          switch (++request) {
            case 1:
              throw const NovaMemberException(
                'internal',
                'private_database_detail',
              );
            case 2:
              return {
                'items': [
                  _post('partial row'),
                  {'id': 'bad'},
                ],
              };
            case 3:
              return {
                'items': [_post('online again')],
                'next': null,
              };
            case 4:
              throw const NovaMemberException(
                'deadline-exceeded',
                'request_timeout',
              );
            default:
              throw const NovaMemberException(
                'permission-denied',
                'not_allowed',
              );
          }
        },
      );
      await tester.pumpWidget(_board(repo));
      await tester.pumpAndSettle();
      expect(find.text(loc.novaServiceUnavailable), findsOneWidget);
      expect(find.text(loc.ncActionFailed), findsNothing);
      expect(find.textContaining('private_database_detail'), findsNothing);
      await _press(tester, find.text(loc.retry));
      expect(find.text('partial row'), findsNothing);
      expect(find.text(loc.spEmptyBoard), findsNothing);
      await _press(tester, find.text(loc.retry));
      expect(find.text('online again'), findsOneWidget);
      await tester.pumpWidget(_host(ProfileFavorites(repo: repo, revision: 1)));
      await tester.pumpAndSettle();
      expect(find.text(loc.novaRequestTimeout), findsOneWidget);
      expect(find.text(loc.ncActionFailed), findsNothing);
      await _press(tester, find.text(loc.retry));
      expect(find.text(loc.spHidden), findsOneWidget);
      expect(find.text(loc.retry), findsNothing);
    },
  );

  testWidgets('refresh keeps a valid page on timeout, replaces it on retry and redacts on denial', (tester) async {
    final loc = lookupAppLocalizations(const Locale('en'));
    var reads = 0;
    final repo = _ProfileFixture('reader', reply: (_, _) {
      switch (++reads) {
        case 1:
          return {'items': [_post('First showing')]};
        case 2:
          throw TimeoutException('internal');
        case 3:
          return {'items': [_post('Late showing', id: 'late')]};
        default:
          throw const NovaMemberException('permission-denied', 'revoked');
      }
    });
    await tester.pumpWidget(_board(repo));
    await tester.pumpAndSettle();
    await _press(tester, find.byTooltip(loc.cbRefresh));
    expect(find.text('First showing'), findsOneWidget);
    expect(find.text(loc.novaRequestTimeout), findsOneWidget);
    await _press(tester, find.text(loc.retry));
    expect(find.text('First showing'), findsNothing);
    expect(find.text('Late showing'), findsOneWidget);
    await _press(tester, find.byTooltip(loc.cbRefresh));
    expect(find.text('Late showing'), findsNothing);
    expect(find.text(loc.spHidden), findsOneWidget);
  });

  testWidgets(
    'a new revision rejects old responses and a revoked page clears previously visible posts',
    (tester) async {
      final first = Completer<ProfileData>();
      var reads = 0;
      final repo = _ProfileFixture(
        'reader',
        reply: (action, data) {
          if (++reads == 1) return first.future;
          if (data['after'] != null)
            throw const NovaMemberException('permission-denied', 'revoked');
          return {
            'items': [_post('latest')],
            'next': [0, 1, 'post'],
          };
        },
      );
      await tester.pumpWidget(_board(repo));
      expect(find.byType(AppLoading), findsOneWidget);
      await tester.pumpWidget(_board(repo, revision: 2));
      await tester.pumpAndSettle();
      first.complete({
        'items': [_post('no longer shared')],
        'next': null,
      });
      await tester.pumpAndSettle();
      expect(find.text('no longer shared'), findsNothing);
      expect(find.text('latest'), findsOneWidget);
      await _press(tester, find.text('Load more'));
      expect(find.text('latest'), findsNothing);
      expect(find.text('This section is private.'), findsOneWidget);
    },
  );

  testWidgets(
    'an account switch during retrieval cannot publish old private data',
    (tester) async {
      final response = Completer<ProfileData>();
      final repo = _ProfileFixture('writer', reply: (_, _) => response.future);
      await tester.pumpWidget(_board(repo));
      repo.active = false;
      response.complete({
        'items': [_post('personal note')],
      });
      await tester.pumpAndSettle();
      expect(find.text('personal note'), findsNothing);
      expect(find.text('Please sign in again.'), findsOneWidget);
      expect(find.text('New post'), findsNothing);
    },
  );

  testWidgets(
    'failed create and edit retain the draft; successful retries refresh one post and delete it',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(360, 800);
      addTearDown(tester.view.reset);
      final posts = <ProfileData>[];
      final writes = <ProfileData>[];
      final repo = _ProfileFixture(
        'writer',
        reply: (action, data) {
          if (action == 'board') return {'items': posts, 'next': null};
          if (action == 'deletePost') {
            expect(data['version'], 2);
            posts.clear();
            return {'ok': true};
          }
          expect(action, 'savePost');
          writes.add({...data});
          if (writes.length == 1)
            throw const NovaMemberException('internal', 'db_path');
          if (writes.length == 3) return {};
          final version = data['id'] == null ? 1 : 2;
          posts
            ..clear()
            ..add(_post(data['body'] as String, version: version));
          return {'id': 'post', 'version': version};
        },
      );
      final loc = lookupAppLocalizations(const Locale('en'));
      await tester.pumpWidget(_board(repo));
      await tester.pumpAndSettle();
      await _press(tester, find.text(loc.spPost));
      await tester.enterText(find.byType(TextFormField), 'Friday screening');
      tester.view.viewInsets = const FakeViewPadding(bottom: 280);
      await tester.pumpAndSettle();
      await _press(tester, find.text('Post'));
      expect(find.text(loc.novaServiceUnavailable), findsOneWidget);
      expect(find.text('Friday screening'), findsOneWidget);
      expect(find.textContaining('db_path'), findsNothing);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text(loc.epDiscardQuestion), findsOneWidget);
      await _press(tester, find.text(loc.msgCancel).last);
      expect(find.text('Friday screening'), findsOneWidget);
      await _press(tester, find.text('Post'));
      expect(find.byType(TextFormField), findsNothing);
      expect(find.text('Friday screening'), findsOneWidget);
      tester.view.resetViewInsets();
      await tester.pumpAndSettle();
      expect(writes.first['clientPostId'], isNotEmpty);
      expect(writes[1]['clientPostId'], writes.first['clientPostId']);
      await _press(tester, find.byType(PopupMenuButton<String>));
      await _press(tester, find.text(loc.msgEdit));
      await tester.enterText(find.byType(TextFormField), 'Saturday screening');
      await _press(tester, find.text(loc.epSave));
      expect(find.text(loc.novaInvalidResponse), findsOneWidget);
      expect(find.text('Saturday screening'), findsOneWidget);
      await _press(tester, find.text(loc.epSave));
      expect(writes.last['version'], 1);
      expect(find.text('Saturday screening'), findsOneWidget);
      expect(find.text('Friday screening'), findsNothing);
      await _press(tester, find.byType(PopupMenuButton<String>));
      await _press(tester, find.text(loc.msgDelete));
      await _press(tester, find.text(loc.msgDelete));
      expect(find.text(loc.spEmptyBoard), findsOneWidget);
      expect(find.text('Saturday screening'), findsNothing);
    },
  );

  testWidgets(
    'saving a wish refreshes the parallel owner Library and favorites only after acknowledgement',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(360, 800);
      addTearDown(tester.view.reset);
      final ack = Completer<ProfileData>();
      final original = _wish('1', 'The Paper Sky');
      final data = [original];
      final repo = _ProfileFixture(
        'writer',
        reply: (action, query) {
          if (action == 'saveWish') return ack.future;
          return {
            'items': [
              for (final item in data)
                if (query['favorite'] != true || item['favorite'] == true) item,
            ],
            'next': null,
          };
        },
      );
      await tester.pumpWidget(
        _host(
          CustomScrollView(
            slivers: [
              SliverToBoxAdapter(
                child: ProfileFavorites(repo: repo, revision: 1),
              ),
              ProfileWishlist(repo: repo, revision: 1),
            ],
          ),
        ),
      );
      await tester.pumpAndSettle();
      final context = tester.element(find.byType(ProfileWishlist));
      final changed = {...original, 'favorite': false, 'watchStatus': 'paused'};
      final result = repo.save(context, 'saveWish', changed);
      await tester.pump();
      expect(find.text('The Paper Sky'), findsNWidgets(2));
      data[0] = {...changed, 'version': 2};
      ack.complete({'id': '1', 'version': 2});
      expect(await result, isTrue);
      await tester.pumpAndSettle();
      expect(find.text('The Paper Sky'), findsOneWidget);
      expect(find.textContaining('Paused'), findsOneWidget);
      expect(find.text('Favorite anime and movies'), findsOneWidget);
    },
  );

  testWidgets(
    'editing a wish retains its private audience, rejects bad progress and persists the chosen status',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(360, 800);
      addTearDown(tester.view.reset);
      final loc = lookupAppLocalizations(const Locale('en'));
      var wish = _wish('17', 'River Night');
      var writes = 0;
      final repo = _ProfileFixture(
        'writer',
        reply: (action, data) {
          if (action == 'wishlist')
            return {
              'items': [wish],
              'next': null,
            };
          writes++;
          expect(action, 'saveWish');
          expect(data['privacy'], 'private');
          expect(data['progress'], 5);
          expect(data['total'], 8);
          expect(data['watchStatus'], 'paused');
          wish = {...data, 'version': 2};
          return {'id': '17', 'version': 2};
        },
      );
      await tester.pumpWidget(
        _host(
          CustomScrollView(slivers: [ProfileWishlist(repo: repo, revision: 1)]),
        ),
      );
      await tester.pumpAndSettle();
      await _press(tester, find.byTooltip('Private · More'));
      await _press(tester, find.text(loc.msgEdit));
      final progress = find.byType(TextFormField).at(1);
      await tester.enterText(progress, '12');
      await _press(tester, find.text(loc.epSave));
      expect(find.text(loc.spInvalidProgress), findsOneWidget);
      expect(writes, 0);
      await tester.enterText(progress, '5');
      await _press(tester, find.text(loc.trackingStatus).last);
      await _press(tester, find.text(loc.trackingPaused));
      await _press(tester, find.text(loc.epSave));
      expect(find.text('Paused · 5 / 8'), findsOneWidget);
      expect(find.byTooltip('Private · More'), findsOneWidget);
      expect(writes, 1);
    },
  );

  testWidgets(
    'sort changes reload from page one and local status search includes later pages',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(412, 915);
      addTearDown(tester.view.reset);
      final requests = <ProfileData>[];
      final repo = _ProfileFixture(
        'writer',
        reply: (action, data) {
          requests.add(data);
          if (data['after'] == null) {
            return {
              'items': [_wish('1', 'Paper Sky')],
              'next': ['paper sky', '1'],
            };
          }
          return {
            'items': [
              {..._wish('2', 'River Night'), 'watchStatus': 'paused'},
            ],
            'next': null,
          };
        },
      );
      await tester.pumpWidget(
        _host(
          CustomScrollView(slivers: [ProfileWishlist(repo: repo, revision: 1)]),
        ),
      );
      await tester.pumpAndSettle();
      await _press(tester, find.byTooltip('Sort wishlist: Recently updated'));
      await _press(tester, find.text('Alphabetical (A-Z)').last);
      expect(requests.last, {'sort': 'title'});
      await _press(tester, find.text('Collection status'));
      await _press(tester, find.text('Paused'));
      expect(requests.last['after'], ['paper sky', '1']);
      expect(find.text('Paper Sky'), findsNothing);
      expect(find.text('River Night'), findsOneWidget);
      await tester.enterText(find.byType(TextField), 'no match');
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pumpAndSettle();
      expect(find.text('No results'), findsOneWidget);
      await _press(tester, find.text('Reset'));
      expect(find.text('River Night'), findsOneWidget);
      expect(find.text('Paper Sky'), findsOneWidget);
      expect(
        find.byTooltip('Sort wishlist: Alphabetical (A-Z)'),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'a repeated cursor stops pagination and a viewer never sees a private wishlist response',
    (tester) async {
      var calls = 0;
      final repo = _ProfileFixture(
        'writer',
        reply: (_, _) {
          if (++calls > 2)
            throw StateError('Repeated page was requested again');
          return {
            'items': [],
            'next': [1, 'cursor'],
          };
        },
      );
      await tester.pumpWidget(_host(ProfileFavorites(repo: repo, revision: 1)));
      await tester.pumpAndSettle();
      expect(find.text('Retry'), findsOneWidget);
      expect(calls, 2);
      await tester.pumpWidget(
        _host(
          ProfileFavorites(
            repo: _ProfileFixture(
              'visitor',
              items: [_wish('3', 'Private title')],
            ),
            revision: 2,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Private title'), findsNothing);
      expect(find.text('This section is private.'), findsOneWidget);
      expect(find.byType(PopupMenuButton<String>), findsNothing);
    },
  );

  testWidgets(
    'poster actions and composer adapt to small screens, large text and Indonesian',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.runAsync(loadNovaFonts);
      final repo = _ProfileFixture(
        'writer',
        reply: (action, _) => {
          'items': action == 'board'
              ? [_post('Lagi nonton serial apa minggu ini?')]
              : [
                  _wish('1', 'Langit di Akhir Pekan yang Panjang'),
                  _wish('2', 'Amanat'),
                ],
          'next': null,
        },
      );
      final loc = lookupAppLocalizations(const Locale('id'));
      for (final width in [320.0, 360.0, 393.0, 412.0, 430.0, 800.0]) {
        tester.view.physicalSize = Size(width, width >= 600 ? 1150 : 915);
        await tester.pumpWidget(
          _host(
            CustomScrollView(
              slivers: [
                SliverPadding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  sliver: ProfileBoard(repo: repo, revision: 1),
                ),
                SliverPadding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  sliver: ProfileWishlist(repo: repo, revision: 1),
                ),
              ],
            ),
            locale: 'id',
            light: width != 360,
            scale: width == 320 ? 1.8 : 1.25,
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text(loc.spPost), findsOneWidget);
        expect(find.text(loc.spNewWish), findsOneWidget);
        expect(find.text(loc.ncShareTabAnime), findsNWidgets(2));
        expect(
          tester
              .getSize(find.byType(PopupMenuButton<String>).last)
              .shortestSide,
          greaterThanOrEqualTo(48),
        );
        expect(tester.takeException(), isNull, reason: 'width=$width');
      }
    },
  );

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
          _wish('1', 'The Paper Sky'),
          _wish('2', 'A Season in the City', type: 'series'),
          _wish('3', 'Silver River', type: 'music'),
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
