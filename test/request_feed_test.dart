import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:kumaanime/core/app/runtimeDatas.dart';
import 'package:kumaanime/core/commons/enums/hiveEnums.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/requests/requests.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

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

  for (final (size, scale, dark) in [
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
        final colors = appTheme = dark ? AppColors.dark : AppColors.light;
        final box = await Hive.openBox(
          HiveBox.kumaanime.boxName,
          bytes: Uint8List(0),
        );
        addTearDown(box.close);
        await box.put('content_requests_cache', [
          for (final item in [music, series, cancelled])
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
              localizationsDelegates: AppLocalizations.localizationsDelegates,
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
        await tap(find.byTooltip('Search requests...'));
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
