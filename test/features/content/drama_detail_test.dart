import 'dart:async';
import 'dart:io';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/content/browse/cards.dart';
import 'package:kumaanime/features/content/browse/detail.dart';
import 'package:kumaanime/features/content/browse/units.dart';
import 'package:kumaanime/features/content/content.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

import '../../nova_capture.dart';

const _art = 'https://media.example.org/banner.jpg';

ContentUnit _episode(int n, {int season = 1, bool playable = false}) =>
    ContentUnit.fromMap({
      'id': '$season:$n',
      'title': 'Episode $season/$n',
      'number': n,
      'season': season,
      'provider': playable ? 'edition' : 'metadata',
      'playable': playable,
    });

ContentItem _drama(String provider, {ContentData data = const {}}) =>
    ContentItem.fromMap({
      'id': '$provider:42',
      'title': 'Bayangan di Tepi Laut',
      'banner': _art,
      'kind': 'series',
      'collections': ['asian-drama'],
      'status': 'ongoing',
      'genres': ['Mystery'],
      'country': 'Korea',
      'countryCode': 'KR',
      'provider': provider,
      'providerName': provider == 'edition' ? 'Studio' : 'Catalog',
      'rating': 8.5,
      'synopsis': 'Dua sahabat mengungkap rahasia sebuah desa pesisir.',
      'cast': ['Jo Min'],
      'crew': ['Lee Su · Producer'],
      'trailer': 'https://media.example.org/trailer',
      'playable': provider == 'edition',
      ...data,
    });

class _Catalog extends ContentRepository {
  final requests = <(int?, int)>[];
  final lookups = <String>[];
  ContentData? relatedFilters;
  final pending = Completer<ContentUnits>();

  @override
  Future<ContentItem> detail(
    String id, {
    bool refresh = false,
    Future<void>? abortTrigger,
  }) async {
    lookups.add(id);
    if (id == 'removed:42') throw const ContentFailure('permission-denied');
    if (id == 'edition:42') {
      return _drama(
        'edition',
        data: {
          'language': 'Silent',
          'languageCode': 'zxx',
          'units': [_episode(1, playable: true).data],
        },
      );
    }
    return _drama(
      'metadata',
      data: {
        'seasons': [
          {'number': 1},
          {'number': 2},
        ],
        'scheduledEpisode': {
          'id': '2:4',
          'season': 2,
          'number': 4,
          'release': '2099-02-14',
        },
      },
    );
  }

  @override
  Future<ContentUnits> units(
    String id, {
    int page = 1,
    int? season,
    Future<void>? abortTrigger,
  }) async {
    requests.add((season, page));
    if (season == 1) return pending.future;
    if (id == 'edition:42') {
      return ContentUnits(
        items: [_episode(page, playable: true)],
        more: page < 4,
      );
    }
    return ContentUnits(items: [_episode(2, season: season ?? 1)], more: false);
  }

  @override
  Future<ContentPage> search({
    String query = '',
    String kind = 'all',
    String sort = 'popular',
    int page = 1,
    ContentData filters = const {},
    Future<void>? abortTrigger,
    bool refresh = false,
  }) async {
    relatedFilters = filters;
    return ContentPage(
      items: [
        _drama('metadata'),
        _drama('metadata', data: {'id': 'metadata:43', 'title': 'Dawn'}),
      ],
      more: false,
    );
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(loadNovaFonts);
  test('no spoken language does not imply the soundtrack is absent', () {
    expect(_drama('edition', data: {'languageCode': 'zxx'}).silentEdition, isFalse);
    expect(_drama('edition', data: {'language': 'Silent'}).silentEdition, isTrue);
  });
  test('a completed saved episode advances to a later page, not back to the first episode', () async {
    final api = _Catalog();
    addTearDown(api.close);
    final catalog = UnitCatalog(_drama('edition'), api);
    addTearDown(catalog.dispose);
    await catalog.load();
    await catalog.loadForResume('1:3', (id) => false);
    expect(catalog.episodes.last.id, '1:3');
    expect(api.requests, [(null, 1), (null, 2), (null, 3)]);
    await catalog.loadForResume('1:3', (id) => id == '1:3');
    expect(catalog.episodes.last.id, '1:4');
    expect(catalog.nextPage, isNull);
  });

  test('switching seasons invalidates late units, and local filters do not alter the player cursor', () async {
    final api = _Catalog();
    addTearDown(api.close);
    final remote = UnitCatalog(await api.detail('metadata:42'), api);
    addTearDown(remote.dispose);
    remote.change(selected: 1);
    remote.change(selected: 2);
    api.pending.complete(ContentUnits(items: [_episode(4)], more: true));
    await Future<void>.delayed(Duration.zero);
    expect(remote.serverSeason, 2);
    expect(remote.visible.single.id, '2:2');
    expect(remote.nextPage, isNull);
    final embedded = UnitCatalog(
      _drama(
        'edition',
        data: {
          'units': [_episode(1, playable: true).data],
          'moreUnits': true,
        },
      ),
      api,
    );
    addTearDown(embedded.dispose);
    embedded.change(selected: 1);
    expect(embedded.serverSeason, isNull);
    expect(embedded.nextPage, 1);
  });

  for (final (locale, size, scale) in [
    ('id', const Size(375, 812), 1.15),
    ('en', const Size(812, 375), 2.0),
  ]) {
    testWidgets(
      '$locale drama offers a real edition separately from metadata, schedule and related titles',
      (tester) async {
        final api = _Catalog();
        addTearDown(api.close);
        final strings = lookupAppLocalizations(Locale(locale));
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = size;
        addTearDown(tester.view.reset);
        final cacheKey = await ResizeImage.resizeIfNeeded(
          (size.width / 32).ceil() * 32,
          null,
          const CachedNetworkImageProvider(_art),
        ).obtainKey(ImageConfiguration.empty);
        await tester.runAsync(() async {
          final image = await decodeImageFromList(
            File('lib/assets/images/profile_banner.jpg').readAsBytesSync(),
          );
          imageCache.putIfAbsent(
            cacheKey,
            () => OneFrameImageStreamCompleter(
              Future.value(ImageInfo(image: image)),
            ),
          );
        });
        addTearDown(() => imageCache.evict(cacheKey));
        final item = _drama(
          'metadata',
          data: {
            'providers': [
              {
                'id': 'metadata:42',
                'providerName': 'Catalog',
                'playable': false,
              },
              {'id': 'removed:42', 'providerName': 'Archive', 'playable': true},
              {'id': 'edition:42', 'providerName': 'Studio', 'playable': true},
            ],
          },
        );
        await tester.pumpWidget(
          MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: AppTheme.build(
              locale == 'id' ? AppColors.dark : AppColors.light,
            ),
            locale: Locale(locale),
            localizationsDelegates: const [
              AppLocalizations.delegate,
              ...GlobalMaterialLocalizations.delegates,
            ],
            supportedLocales: AppLocalizations.supportedLocales,
            home: MediaQuery(
              data: MediaQueryData(
                size: size,
                textScaler: TextScaler.linear(scale),
                disableAnimations: true,
              ),
              child: NovaContentDetailPage(
                id: item.id,
                initial: item,
                repository: api,
              ),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 200));
        await tester.pump();
        expect(tester.takeException(), isNull);
        expect(find.text(locale == 'id' ? '8,5' : '8.5'), findsOneWidget);
        await captureNova(tester, 'drama-$locale');
        await tester.scrollUntilVisible(
          find.text(item.synopsis),
          160,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pump();
        expect(find.text(item.synopsis), findsOneWidget);
        expect(find.text(strings.cbTrailer), findsOneWidget);
        expect(find.byType(ReleaseClock), findsOneWidget);
        expect(find.textContaining(strings.cbEpisode(4)), findsOneWidget);
        expect(api.relatedFilters, {
          'collection': 'asian-drama',
          'genre': 'Mystery',
        });
        Future<void> tap(String label) async {
          final button = find.text(label).first;
          await tester.ensureVisible(button);
          await tester.pump();
          await tester.tap(button);
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 200));
          expect(tester.takeException(), isNull);
        }

        await tap(strings.cbSeasonNumber(2));
        expect(api.requests.last, (2, 1));
        expect(find.textContaining('Episode 2/2'), findsOneWidget);
        expect(find.textContaining('${strings.cbPlay} ·'), findsNothing);
        await captureNova(tester, 'episodes-$locale');
        await tap(strings.adAboutTab);
        expect(find.text('Jo Min'), findsOneWidget);
        expect(find.text('Lee Su · Producer'), findsOneWidget);
        await tap(strings.imRelated);
        await tester.scrollUntilVisible(
          find.text('Dawn'),
          120,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pump();
        expect(find.text('Dawn'), findsOneWidget);
        await tester.scrollUntilVisible(
          find.text(strings.cbProvider('Archive')),
          -120,
          scrollable: find.byType(Scrollable).first,
        );
        await tap(strings.cbProvider('Archive'));
        expect(api.lookups, ['metadata:42', 'removed:42']);
        expect(find.text(item.synopsis), findsOneWidget);
        expect(find.text(strings.cbProvider('Archive')), findsNothing);
        expect(find.textContaining(strings.nvpAudioEmpty), findsNothing);
        await tap(strings.cbProvider('Studio'));
        expect(api.lookups, ['metadata:42', 'removed:42', 'edition:42']);
        expect(find.textContaining(strings.nvpAudioEmpty), findsOneWidget);
        expect(
          find.text('${strings.cbPlay} · ${strings.cbEpisode(1)}'),
          findsOneWidget,
        );
        expect(find.text(strings.cbTrailer), findsOneWidget);
      },
    );
  }
}
