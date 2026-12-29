import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:kumaanime/core/app/runtimeDatas.dart';
import 'package:kumaanime/core/commons/enums/hiveEnums.dart';
import 'package:kumaanime/core/database/nova_store.dart' show FirebaseException;
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/requests/requests.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import 'nova_capture.dart';

class _Source implements RequestFeedSource {
  _Source({this.staff = false, this.access});

  final bool staff;
  final Future<bool>? access;
  @override
  final ValueNotifier<String?> sessionChanges = ValueNotifier('member');
  @override
  String? get uid => sessionChanges.value;
  final cache = Completer<List<ContentRequest>>();
  final windows = <StreamController<RequestWindow>>[];
  final limits = <int>[];
  final queries = <String>[];
  final filters = <RequestFilter>[];

  @override
  Future<bool> canModerate() async =>
      uid == 'member' && (await access ?? staff);

  @override
  Future<List<ContentRequest>> cachedRequests() => cache.future;

  @override
  Stream<RequestWindow> watchFeed(
    RequestFilter filter,
    int limit,
    String search,
  ) {
    final window = StreamController<RequestWindow>();
    windows.add(window);
    limits.add(limit);
    queries.add(search);
    filters.add(filter);
    return window.stream;
  }

  void emit(
    List<ContentRequest> items, {
    bool more = false,
    bool saved = false,
  }) {
    windows.last.add((items: items, hasMore: more, cached: saved));
  }

  Future<void> dispose() async {
    sessionChanges.dispose();
    for (final window in windows) {
      if (!window.isClosed) await window.close();
    }
  }
}

Future<_Source> _live(
  WidgetTester tester, {
  bool staff = false,
  bool review = false,
  bool motion = false,
  bool indonesian = false,
  Size size = const Size(393, 852),
  double scale = 1,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  tester.view.padding = const FakeViewPadding(top: 24, bottom: 20);
  addTearDown(tester.view.reset);
  final source = _Source(staff: staff);
  addTearDown(source.dispose);
  final colors = indonesian
      ? AppColors.create(brightness: Brightness.light, accent: Colors.teal)
      : AppColors.dark;
  final previous = appTheme;
  appTheme = colors;
  addTearDown(() => appTheme = previous);
  await tester.pumpWidget(
    Provider<RequestFeedSource>.value(
      value: source,
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        locale: Locale(indonesian ? 'id' : 'en'),
        theme: AppTheme.build(colors),
        localizationsDelegates: const [
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            disableAnimations: !motion,
            textScaler: TextScaler.linear(scale),
          ),
          child: child!,
        ),
        home: AndroidRequestsPage(review: review),
      ),
    ),
  );
  await tester.pump();
  return source;
}

Future<String> _cover(WidgetTester tester, String path) async {
  final url = 'https://covers.invalid/$path';
  final key = await ResizeImage.resizeIfNeeded(
    64,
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
  return url;
}

void main() {
  const music = ContentRequest(
    id: 'track',
    title: 'The night is young',
    requesterId: 'sora',
    requesterName: 'Sora',
    category: RequestCategory.music,
    type: RequestContentType.music,
    notes: 'Live performance',
    creator: 'Mira',
    year: 2025,
    votes: 42,
    commentCount: 7,
    genre: 'Indie',
    status: RequestStatus.processing,
    progress: 50,
    trendingScore: 27,
  );
  const series = ContentRequest(
    id: 'show',
    title: 'Midnight Station',
    requesterId: 'ren',
    requesterName: 'Ren',
    category: RequestCategory.series,
    type: RequestContentType.series,
    year: 2024,
    votes: 103,
    commentCount: 18,
    genre: 'Mystery',
    status: RequestStatus.underReview,
  );
  const cancelled = ContentRequest(
    id: 'cancelled',
    title: 'Cancelled title',
    requesterId: 'ren',
    status: RequestStatus.cancelled,
  );
  test(
    'personal history never leaks to another requester or the public feed',
    () {
      const mine = RequestFilter(mine: true);
      expect(mine.accepts(cancelled, 'ren', ''), isTrue);
      expect(mine.accepts(cancelled, 'sora', ''), isFalse);
      expect(const RequestFilter().accepts(cancelled, 'ren', ''), isFalse);
      const filtered = RequestFilter(
        mine: true,
        category: RequestCategory.music,
        status: RequestStatus.processing,
      );
      expect(filtered.accepts(music, 'sora', 'mira'), isTrue);
      expect(filtered.accepts(series, 'sora', ''), isFalse);
      expect(filtered.accepts(music, 'sora', 'indie'), isTrue);
      expect(filtered.accepts(music, 'sora', 'ren'), isFalse);
      expect(RequestFilter.searchKey(' 𠮷田さん '), '𠮷田さ');
      expect(RequestFilter.searchKey('AB CD'), 'ab');
    },
  );

  test('clearing filters and switching views keeps cancelled rows private', () {
    const personal = RequestFilter(
      category: RequestCategory.music,
      status: RequestStatus.cancelled,
      mine: true,
    );
    final history = personal.withCategory(null).withOrder(RequestOrder.updated);
    expect(history.accepts(cancelled, 'ren', ''), isTrue);
    expect(history.accepts(series, 'ren', ''), isFalse);
    expect(history.withStatus(null).accepts(series, 'ren', ''), isTrue);
    for (final next in [history.toggleMine(), history.forReview(true)]) {
      expect(next.accepts(cancelled, 'ren', ''), isFalse);
      expect(next.accepts(series, 'ren', ''), isTrue);
    }
    final review = personal.forReview(true);
    expect(review.accepts(series, 'ren', '', reviewing: true), isFalse);
    expect(review.accepts(music, 'ren', '', reviewing: true), isTrue);
  });

  test('manual validation and thread sorting across legacy nested replies', () {
    final service = AnimeRequestService.instance;
    final data = {...music.toMap(), 'reason': 'Please add this song.'};
    RequestError? validate(Map<String, dynamic> changes) => service.validate(
      ContentRequest.fromMap({...data, ...changes}, 'track'),
    );
    expect(validate({}), isNull);
    expect(validate({'count': 10001}), RequestError.duration);
    expect(validate({'year': 1899}), RequestError.year);
    expect(validate({'year': 2200}), isNull);
    expect(validate({'title': 'a'}), RequestError.title);
    expect(validate({'reason': 'too short'}), RequestError.reason);
    expect(validate({'notes': 'a' * 501}), RequestError.sendFailed);
    final replies = [
      const RequestComment(id: 'r', uid: 'ren', text: 'Review'),
      const RequestComment(
        id: 'a',
        uid: 'sora',
        replyToId: 'r',
        text: 'Thanks',
      ),
      const RequestComment(id: 'b', uid: 'ren', replyToId: 'a', text: 'Update'),
      const RequestComment(
        id: 'c',
        uid: 'sora',
        replyToId: 'missing',
        text: 'Orphan',
      ),
    ];
    final threads = service.buildThreads(replies, sort: RequestCommentSort.top);
    expect(threads.first.root.id, 'r');
    expect(threads.first.replies.map((r) => r.id), ['a', 'b']);
    expect(threads.last.root.id, 'c');
  });

  testWidgets(
    'slow request window replaces the skeleton and stays live while idle',
    (tester) async {
      await tester.runAsync(loadNovaFonts);
      final source = await _live(tester, staff: true, motion: true);
      final rows = [
        ContentRequest(
          id: 'sky',
          requesterId: 'akira',
          requesterName: 'Akira Sato',
          title: 'The Paper Sky',
          poster: await _cover(tester, 'lib/assets/images/mitsuha.jpg'),
          year: 2026,
          genre: 'Adventure, Fantasy',
          votes: 38,
          commentCount: 5,
          createdAt: DateTime(2026, 8, 24),
        ),
        ContentRequest.fromMap({
          ...series.toMap(),
          'poster': await _cover(
            tester,
            'lib/assets/images/profile_banner.jpg',
          ),
          'createdAt': DateTime(2026, 8, 23),
        }, series.id),
        ContentRequest.fromMap({
          ...music.toMap(),
          'poster': await _cover(
            tester,
            'assets/decorations/banners/neon.webp',
          ),
          'createdAt': DateTime(2026, 8, 20),
        }, music.id),
        ContentRequest(
          id: 'fall',
          requesterId: 'mira',
          requesterName: 'Mira',
          title: 'After the Rain',
          poster: await _cover(
            tester,
            'assets/decorations/banners/fantasy.webp',
          ),
          category: RequestCategory.film,
          type: RequestContentType.movie,
          status: RequestStatus.completed,
          genre: 'Drama',
          year: 2025,
          votes: 86,
          commentCount: 12,
          createdAt: DateTime(2026, 8, 19),
        ),
      ];
      await tester.pump(const Duration(seconds: 5));
      expect(find.byType(RequestSkeleton), findsOneWidget);
      expect(find.byTooltip('Review queue'), findsOneWidget);
      expect(find.text('Search requests...'), findsOneWidget);
      expect(find.byTooltip('New request'), findsOneWidget);
      await captureNova(tester, '08-requests-loading');
      source.emit(rows);
      await tester.pumpAndSettle();
      expect(find.byType(RequestSkeleton), findsNothing);
      expect(find.text('Pending'), findsOneWidget);
      expect(find.text('Under review'), findsOneWidget);
      expect(find.text('Processing'), findsOneWidget);
      expect(find.text('Completed'), findsOneWidget);
      final material = MaterialLocalizations.of(
        tester.element(find.byType(RequestCard).first),
      );
      expect(
        find.text(material.formatShortDate(rows.first.createdAt!)),
        findsOneWidget,
      );
      await captureNova(tester, '08-requests-success');
      await tester.pump(const Duration(minutes: 2));
      expect(find.text('Retry'), findsNothing);
      source.emit([
        ContentRequest.fromMap({
          ...series.toMap(),
          'status': 'rejected',
        }, series.id),
      ]);
      await tester.pumpAndSettle();
      expect(find.text('Rejected'), findsOneWidget);
      expect(find.text('Pending'), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'empty cache cannot hide a stalled request; retry ignores late responses',
    (tester) async {
      final source = await _live(tester, review: true);
      expect(find.byTooltip('Review queue'), findsNothing);
      expect(find.text('Review queue'), findsNothing);
      source.emit([], saved: true);
      await tester.pump();
      expect(find.byType(RequestSkeleton), findsOneWidget);
      await tester.pump(const Duration(seconds: 13));
      expect(find.byType(RequestSkeleton), findsNothing);
      expect(find.text('Requests took too long to load.'), findsOneWidget);
      await tester.tap(find.text('Retry'));
      await tester.pump();
      expect(find.byType(RequestSkeleton), findsOneWidget);
      source.emit([]);
      await tester.pumpAndSettle();
      source.windows.first.add((items: [music], hasMore: false, cached: false));
      await tester.pump();
      expect(find.text('No requests yet'), findsOneWidget);
      expect(find.text(music.title), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'partial results survive failed pagination and retry the same window',
    (tester) async {
      final source = await _live(tester);
      source.emit([series], more: true);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Load more requests'));
      await tester.pump();
      source.windows.last.addError(Exception('internal-db-error'));
      await tester.pumpAndSettle();
      expect(find.text('Couldn’t load more requests.'), findsOneWidget);
      expect(find.textContaining('internal-db-error'), findsNothing);
      expect(find.text(series.title), findsOneWidget);
      await tester.tap(find.byTooltip('Retry'));
      await tester.pump();
      final first = source.limits.first;
      expect(source.limits, [first, first * 2, first * 2]);
      source.emit([series, music]);
      await tester.pumpAndSettle();
      expect(find.text(music.title), findsOneWidget);
      expect(find.text(series.title), findsOneWidget);
      expect(find.text('Load more requests'), findsNothing);
      await tester.drag(
        find.byType(CustomScrollView).first,
        const Offset(0, 360),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(source.limits.last, AnimeRequestService.pageSize);
      source.emit([series]);
      await tester.pumpAndSettle();
      expect(find.text(music.title), findsNothing);
      expect(find.text(series.title), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('a stalled refresh settles without discarding visible requests', (
    tester,
  ) async {
    final source = await _live(tester);
    source.emit([music]);
    await tester.pumpAndSettle();
    final indicator = tester.state<RefreshIndicatorState>(
      find.byType(RefreshIndicator),
    );
    final refresh = indicator.show();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text(music.title), findsOneWidget);
    expect(find.byType(RequestSkeleton), findsNothing);
    await tester.pump(const Duration(seconds: 13));
    await tester.pumpAndSettle();
    await refresh;
    expect(find.text('Requests took too long to load.'), findsOneWidget);
    expect(find.text(music.title), findsOneWidget);
    await tester.tap(find.byTooltip('Retry'));
    await tester.pump();
    source.emit([series]);
    await tester.pumpAndSettle();
    expect(find.text(series.title), findsOneWidget);
    expect(find.text(music.title), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('closed or failing streams leave search and recovery usable', (
    tester,
  ) async {
    final source = await _live(tester);
    unawaited(source.windows.last.close());
    await tester.pumpAndSettle();
    expect(
      find.text('Couldn’t load requests. Check your connection.'),
      findsOneWidget,
    );
    await tester.enterText(find.byType(TextField), 'Midnight');
    await tester.pump(const Duration(milliseconds: 350));
    expect(source.queries.last, 'midnight');
    source.emit([music], more: true);
    await tester.pumpAndSettle();
    expect(find.text('No results'), findsNothing);
    await tester.tap(find.text('Load more requests'));
    await tester.pump();
    expect(find.byType(RequestSkeleton), findsNothing);
    expect(find.text('No matches on this page.'), findsOneWidget);
    source.emit([music, series]);
    await tester.pumpAndSettle();
    expect(find.text(series.title), findsOneWidget);
    source.windows.last.addError(Exception('private-provider-message'));
    await tester.pumpAndSettle();
    expect(find.textContaining('private-provider-message'), findsNothing);
    expect(find.text(series.title), findsOneWidget);
    expect(find.byTooltip('Retry'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
    'status choices keep the public feed separate from personal history',
    (tester) async {
      final source = await _live(tester);
      source.emit([music, series]);
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Status'));
      await tester.pumpAndSettle();
      Finder option(String label) => find.descendant(
        of: find.byType(AppSheetOption),
        matching: find.text(label),
      );
      expect(option('Cancelled'), findsNothing);
      await tester.tap(option('Under review'));
      await tester.pumpAndSettle();
      expect(source.filters.last.status, RequestStatus.underReview);
      source.emit([series, music]);
      await tester.pumpAndSettle();
      expect(find.text(series.title), findsOneWidget);
      expect(find.text(music.title), findsNothing);
      await tester.tap(find.text('Mine'));
      await tester.pump();
      source.emit([]);
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Status'));
      await tester.pumpAndSettle();
      expect(option('Cancelled'), findsOneWidget);
      await tester.tap(option('Cancelled'));
      await tester.pumpAndSettle();
      expect(source.filters.last.mine, isTrue);
      expect(source.filters.last.status, RequestStatus.cancelled);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'access revocation hides earlier results and the moderator action',
    (tester) async {
      final source = await _live(tester, staff: true);
      source.emit([series], saved: true);
      await tester.pumpAndSettle();
      expect(find.text(series.title), findsOneWidget);
      expect(find.byTooltip('Review queue'), findsOneWidget);
      source.windows.last.addError(
        FirebaseException(
          plugin: 'nova_store',
          code: 'permission-denied',
          message: 'private reason',
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text(series.title), findsNothing);
      expect(find.byTooltip('Review queue'), findsNothing);
      expect(find.textContaining('private reason'), findsNothing);
      expect(find.text('This account can’t view requests.'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'a delayed moderator check cannot reopen the queue for another account',
    (tester) async {
      final access = Completer<bool>();
      final source = _Source(access: access.future);
      addTearDown(source.dispose);
      final feed = RequestFeed(source: source, review: true)..resume(true);
      addTearDown(feed.dispose);
      source.sessionChanges.value = 'other';
      source.emit([music]);
      await tester.pump();
      access.complete(true);
      await tester.pump();
      expect(feed.canReview, isFalse);
      expect(feed.reviewing, isFalse);
      expect(feed.results.single.id, music.id);
      feed.select(
        next: const RequestFilter(order: RequestOrder.priority),
        admin: true,
      );
      expect(source.filters.last.order, RequestOrder.newest);
    },
  );

  testWidgets('leaving an account clears staff, search and cancelled history', (
    tester,
  ) async {
    final source = await _live(tester, staff: true);
    source.emit([series, cancelled]);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Review queue'));
    await tester.pump();
    expect(source.filters.last.order, RequestOrder.priority);
    source.emit([series, cancelled]);
    await tester.pumpAndSettle();
    expect(find.text('Review queue'), findsOneWidget);
    expect(find.text(cancelled.title), findsNothing);
    source.sessionChanges.value = 'ren';
    await tester.pump();
    expect(find.byTooltip('Review queue'), findsNothing);
    await tester.tap(find.text('Mine'));
    await tester.pump();
    await tester.enterText(find.byType(TextField), 'Cancelled');
    await tester.pump(const Duration(milliseconds: 350));
    source.emit([cancelled]);
    await tester.pumpAndSettle();
    expect(find.text(cancelled.title), findsOneWidget);
    source.sessionChanges.value = null;
    await tester.pump();
    expect(find.text(cancelled.title), findsNothing);
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.text,
      isEmpty,
    );
    await tester.pump(const Duration(seconds: 13));
    expect(find.byType(RequestSkeleton), findsNothing);
    source.sessionChanges.value = 'next';
    source.emit([series]);
    source.cache.complete([music]);
    await tester.pumpAndSettle();
    expect(find.text(series.title), findsOneWidget);
    expect(find.text(music.title), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
    'large Indonesian labels, overflow selection, and keyboard at 320 dp',
    (tester) async {
      await tester.runAsync(loadNovaFonts);
      final source = await _live(
        tester,
        indonesian: true,
        size: const Size(320, 710),
        scale: 2,
      );
      source.emit([]);
      await tester.pumpAndSettle();
      await tester.tap(find.byType(PopupMenuButton<int>));
      await tester.pumpAndSettle();
      final novel = find.widgetWithText(CheckedPopupMenuItem<int>, 'Novel');
      await tester.ensureVisible(novel);
      await tester.pumpAndSettle();
      await tester.tap(novel);
      await tester.pumpAndSettle();
      expect(source.filters.last.category, RequestCategory.novel);
      const title = 'The Last House at the End of a Very Long Road';
      source.emit([
        ContentRequest(
          id: 'book',
          requesterId: 'author',
          requesterName: 'A reader with a particularly long name',
          category: RequestCategory.novel,
          type: RequestContentType.novel,
          status: RequestStatus.underReview,
          title: title,
          year: 2026,
          votes: 38000,
          commentCount: 29300,
          createdAt: DateTime(2026, 2, 20),
        ),
      ]);
      await tester.pumpAndSettle();
      await captureNova(tester, '08-requests-320-id-large');
      expect(find.text('Novel').hitTestable(), findsOneWidget);
      final tabs = find.byType(RequestCategories);
      final start = tester.getTopLeft(tabs).dx;
      final end = tester.getTopLeft(find.byType(PopupMenuButton<int>)).dx;
      for (final label
          in find
              .descendant(of: tabs, matching: find.byType(Text))
              .evaluate()) {
        final box = label.renderObject! as RenderBox;
        final left = box.localToGlobal(Offset.zero).dx;
        final right = left + box.size.width;
        if (right > start && left < end) {
          expect(left, greaterThanOrEqualTo(start));
          expect(right, lessThanOrEqualTo(end));
        }
      }
      expect(
        tester
            .renderObject<RenderParagraph>(find.text(title))
            .didExceedMaxLines,
        isFalse,
      );
      expect(find.text('Ditinjau'), findsOneWidget);
      await tester.showKeyboard(find.byType(TextField));
      tester.view.viewInsets = const FakeViewPadding(bottom: 260);
      await tester.pumpAndSettle();
      expect(find.byType(TextField).hitTestable(), findsOneWidget);
      await tester.enterText(find.byType(TextField), 'Kosong');
      await tester.pump(const Duration(milliseconds: 350));
      source.emit([]);
      await tester.pumpAndSettle();
      final clear = find.text('Hapus filter');
      await tester.ensureVisible(clear);
      await tester.pumpAndSettle();
      await tester.tap(clear);
      await tester.pump();
      expect(source.queries.last, isEmpty);
      expect(source.filters.last.category, isNull);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  for (final (size, scale, dark) in [
    (const Size(360, 800), 1.0, false),
    (const Size(412, 915), 1.0, true),
    (const Size(430, 932), 1.3, true),
    (const Size(800, 1120), 1.3, false),
    (const Size(375, 812), 1.0, true),
    (const Size(812, 375), 1.0, false),
    (const Size(320, 640), 2.0, false),
  ]) {
    testWidgets(
      'offline feed filters, orders and refreshes cached public rows at $size',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = size;
        addTearDown(tester.view.reset);
        final previous = appTheme;
        final colors = appTheme = dark ? AppColors.dark : AppColors.light;
        addTearDown(() => appTheme = previous);
        final box = await Hive.openBox(
          HiveBox.kumaanime.boxName,
          bytes: Uint8List(0),
        );
        addTearDown(box.close);
        await box.put('content_requests_cache', [
          {'id': '', 'title': 'Incomplete cache entry'},
          {...music.toMap(), 'id': music.id, 7: 'old cache field'},
          for (final item in [series, cancelled])
            {...item.toMap(), 'id': item.id},
        ]);
        const render = bool.fromEnvironment('REQUEST_SCREENSHOTS');
        if (render) {
          await tester.runAsync(() async {
            for (final weight in ['Regular', 'Bold']) {
              await (FontLoader('NotoSans')..addFont(
                    rootBundle.load('lib/assets/fonts/NotoSans-$weight.ttf'),
                  ))
                  .load();
            }
          });
        }
        final key = GlobalKey();
        await tester.pumpWidget(
          RepaintBoundary(
            key: key,
            child: MaterialApp(
              debugShowCheckedModeBanner: false,
              locale: const Locale('en'),
              theme: AppTheme.build(colors),
              localizationsDelegates: const [
                AppLocalizations.delegate,
                ...GlobalMaterialLocalizations.delegates,
              ],
              supportedLocales: AppLocalizations.supportedLocales,
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context).copyWith(
                  disableAnimations: true,
                  textScaler: TextScaler.linear(scale),
                ),
                child: child!,
              ),
              home: const AndroidRequestsPage(),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(
          tester.getTopLeft(find.text('All')).dy,
          closeTo(tester.getTopLeft(find.text('Series')).dy, 1),
        );
        expect(find.text(music.title), findsOneWidget);
        expect(find.text(cancelled.title), findsNothing);
        expect(find.text('Incomplete cache entry'), findsNothing);
        expect(find.text('Showing saved requests'), findsOneWidget);
        if (render) {
          await tester.runAsync(() async {
            final image =
                await (key.currentContext!.findRenderObject()!
                        as RenderRepaintBoundary)
                    .toImage();
            final bytes = await image.toByteData(
              format: ui.ImageByteFormat.png,
            );
            image.dispose();
            await File('output/nova-ui/requests-${size.width.toInt()}.png')
                .create(recursive: true)
                .then((file) => file.writeAsBytes(bytes!.buffer.asUint8List()));
          });
        }
        Future<void> tap(Finder finder) async {
          await tester.ensureVisible(finder);
          await tester.pumpAndSettle();
          await tester.tap(finder);
          await tester.pumpAndSettle();
        }

        await tap(find.text('Series'));
        expect(find.text(series.title), findsOneWidget);
        expect(find.text(music.title), findsNothing);
        await tap(find.text('All'));
        await tap(find.text('Newest'));
        await tap(find.text('Most requested'));
        expect(
          tester.getTopLeft(find.byType(RequestCard).first).dy,
          lessThan(size.height + 100),
        );
        expect(
          tester.widget<RequestCard>(find.byType(RequestCard).first).request.id,
          series.id,
        );
        await tap(find.byType(TextField));
        expect(tester.testTextInput.isVisible, isTrue);
        await tester.enterText(find.byType(TextField), 'MIRA');
        await tester.pump(const Duration(milliseconds: 350));
        await tester.pumpAndSettle();
        expect(find.text(series.title), findsNothing);
        expect(find.text(music.title), findsOneWidget);
        await tester.drag(
          find.byType(CustomScrollView).first,
          const Offset(0, 300),
        );
        await tester.pumpAndSettle();
        expect(find.text(music.title), findsOneWidget);
        await tester.pumpWidget(const SizedBox());
        expect(tester.binding.transientCallbackCount, 0);
      },
    );
  }
}
