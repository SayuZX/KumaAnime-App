import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kumaanime/core/app/runtimeDatas.dart';
import 'package:kumaanime/core/requests/animeRequestModels.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/requests/androidRequestDetailPage.dart';
import 'package:kumaanime/ui/android/pages/requests/requestCommentThread.dart';
import 'package:kumaanime/ui/android/pages/requests/requestDetails.dart';
import 'package:kumaanime/ui/android/pages/requests/requestReviewPanel.dart';
import 'package:material_ui/material_ui.dart';

Widget _screen(Widget child, {double scale = 1, bool dark = false}) {
  return MaterialApp(
    locale: const Locale('en'),
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    theme: AppTheme.build(appTheme = dark ? AppColors.dark : AppColors.light),
    debugShowCheckedModeBanner: false,
    home: Scaffold(
      body: Builder(
        builder: (context) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: TextScaler.linear(scale),
            disableAnimations: true,
          ),
          child: child,
        ),
      ),
    ),
  );
}

void main() {
  testWidgets(
    'cached request stays readable without sign-in or publishing controls',
    (tester) async {
      const request = ContentRequest(
        id: 'a',
        requesterId: 'b',
        requesterName: 'Mira',
        category: RequestCategory.music,
        type: RequestContentType.music,
        title: 'Live at the concert hall',
        year: 2026,
        creator: 'Ensemble',
        count: 183,
        reason: 'Please include this live recording of the opening theme.',
        votes: 27,
        status: RequestStatus.processing,
        progress: 62,
        timeline: [
          RequestEvent(status: RequestStatus.pending, progress: 0),
          RequestEvent(status: RequestStatus.processing, progress: 62),
        ],
      );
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
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(375, 812);
      addTearDown(tester.view.reset);
      final key = GlobalKey();
      await tester.pumpWidget(
        RepaintBoundary(
          key: key,
          child: _screen(
            const AndroidRequestDetailPage(request: request),
            dark: true,
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump();
      expect(find.text(request.title), findsOneWidget);
      expect(find.text('Progress · 62%'), findsOneWidget);
      expect(find.text('Processing · 62%'), findsOneWidget);
      expect(find.text('Manage request'), findsNothing);
      expect(find.text('Edit'), findsNothing);
      expect(find.byType(TextField), findsNothing);
      if (render) {
        await tester.runAsync(() async {
          final image =
              await (key.currentContext!.findRenderObject()!
                      as RenderRepaintBoundary)
                  .toImage();
          final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
          image.dispose();
          final file = await File('output/nova-ui/request-detail.png')
              .create(recursive: true);
          await file.writeAsBytes(bytes!.buffer.asUint8List());
        });
      }
      await tester.pumpWidget(const SizedBox());
      expect(tester.binding.transientCallbackCount, 0);
    },
  );

  testWidgets(
    'completed requests permit link corrections but cannot be reopened',
    (tester) async {
      const request = ContentRequest(
        id: 'a',
        requesterId: 'b',
        title: 'Concert',
        status: RequestStatus.completed,
        contentUrl: 'https://example.org/recording',
      );
      await tester.pumpWidget(
        _screen(
          const SingleChildScrollView(
            child: RequestReviewPanel(request: request),
          ),
        ),
      );
      await tester.pump();
      expect(find.text(request.contentUrl), findsOneWidget);
      expect(find.text('Progress · 100%'), findsOneWidget);
      expect(find.text('Processing'), findsNothing);
      expect(find.text('Rejected'), findsNothing);
      expect(find.byType(Slider), findsNothing);
      expect(find.text('Save'), findsOneWidget);
    },
  );
  testWidgets(
    'music history shows the rejection once, preserves dates and formats seconds',
    (tester) async {
      final request = ContentRequest(
        id: 'a',
        requesterId: 'b',
        title: 'Live recording from the spring concert',
        altTitle: 'Concert recording',
        category: RequestCategory.music,
        type: RequestContentType.music,
        creator: 'Ensemble',
        count: 183,
        synopsis: 'A performance for string quartet.',
        notes: 'Please use the concert edition.',
        status: RequestStatus.rejected,
        rejectionReason: 'Recording not licensed',
        timeline: [
          RequestEvent(
            status: RequestStatus.underReview,
            progress: 30,
            at: DateTime(2025, 2, 1),
          ),
          RequestEvent(
            status: RequestStatus.rejected,
            progress: 0,
            at: DateTime(2026, 1, 12),
            reason: 'Recording not licensed',
          ),
        ],
      );
      addTearDown(() => tester.binding.setSurfaceSize(null));
      for (final size in const [Size(375, 720), Size(760, 360)]) {
        await tester.binding.setSurfaceSize(size);
        await tester.pumpWidget(
          _screen(
            SingleChildScrollView(
              child: Column(
                children: [
                  RequestHeadline(request: request),
                  RequestDetails(request: request),
                ],
              ),
            ),
            scale: 2,
            dark: size.width > size.height,
          ),
        );
        await tester.pump();
        expect(find.text('Recording not licensed'), findsOneWidget);
        expect(find.text('Under review · 30%'), findsOneWidget);
        expect(find.textContaining('2025'), findsOneWidget);
        expect(find.textContaining('2026'), findsOneWidget);
        expect(find.text('3:03'), findsOneWidget);
        expect(find.text('Artist'), findsOneWidget);
        expect(find.text(request.notes), findsOneWidget);
        expect(find.text(request.synopsis), findsOneWidget);
        expect(tester.takeException(), isNull);
      }
    },
  );

  testWidgets(
    'review prevents regressions and blocks invalid completion or rejection',
    (tester) async {
      const request = ContentRequest(
        id: 'a',
        requesterId: 'b',
        title: 'Spring concert',
        status: RequestStatus.processing,
        progress: 45,
      );
      await tester.pumpWidget(
        _screen(
          const SingleChildScrollView(
            child: RequestReviewPanel(request: request),
          ),
        ),
      );
      await tester.pump();
      expect(find.text('Under review'), findsNothing);
      expect(find.text('Pending'), findsNothing);
      final slider = tester.widget<Slider>(find.byType(Slider));
      expect(slider.value / slider.max, .45);
      slider.onChanged!(10);
      await tester.pump();
      expect(find.text('Progress · 45%'), findsOneWidget);
      slider.onChanged!(100);
      await tester.pump();
      expect(find.text('Progress · 99%'), findsOneWidget);
      await tester.tap(find.text('High'));
      await tester.pump();
      final priority = find.ancestor(
        of: find.text('High'),
        matching: find.byType(FluentChip),
      );
      expect(tester.widget<FluentChip>(priority).selected, isTrue);
      await tester.tap(find.text('Completed'));
      await tester.pump();
      expect(find.text('Progress · 100%'), findsOneWidget);
      await tester.enterText(
        find.byType(TextFormField),
        'http://example.org/content',
      );
      await tester.ensureVisible(find.text('Mark complete'));
      await tester.tap(find.text('Mark complete'));
      await tester.pumpAndSettle();
      expect(find.text('Enter a valid HTTPS link'), findsOneWidget);
      await tester.ensureVisible(find.text('Rejected'));
      await tester.tap(find.text('Rejected'));
      await tester.pump();
      expect(find.text('http://example.org/content'), findsNothing);
      await tester.enterText(find.byType(TextFormField), '   ');
      await tester.ensureVisible(find.text('Reject request'));
      await tester.tap(find.text('Reject request'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Explain the rejection'), findsOneWidget);
    },
  );

  testWidgets(
    'a deleted parent hides its text and keeps long conversations lazy and expandable',
    (tester) async {
      final thread = RequestThread(
        root: const RequestComment(
          id: 'r',
          uid: 'a',
          text: 'Removed message',
          deleted: true,
        ),
        replies: [
          for (var i = 0; i < 100; i++)
            RequestComment(
              id: '$i',
              uid: 'b',
              text: 'Reply $i',
              replyToId: 'r',
            ),
        ],
      );
      final expanded = <String>{};
      await tester.pumpWidget(
        _screen(
          StatefulBuilder(
            builder: (context, setState) => CustomScrollView(
              slivers: [
                RequestThreadList(
                  threads: [thread],
                  expanded: expanded,
                  onExpand: (id) => setState(() => expanded.add(id)),
                  rowBuilder: (context, comment, root, rail) =>
                      SizedBox(height: 60, child: Text(comment.text)),
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pump();
      expect(find.text('Removed message'), findsNothing);
      expect(find.text('Comment deleted'), findsOneWidget);
      expect(find.text('Reply 0'), findsOneWidget);
      expect(find.text('Reply 2'), findsNothing);
      await tester.tap(find.text('Show 98 replies'));
      await tester.pump();
      expect(find.text('Reply 2'), findsOneWidget);
      expect(find.text('Reply 99', skipOffstage: false), findsNothing);
      await tester.scrollUntilVisible(find.text('Reply 99'), 500);
      expect(find.text('Reply 99'), findsOneWidget);
      expect(find.text('Hide replies'), findsOneWidget);
    },
  );
}
