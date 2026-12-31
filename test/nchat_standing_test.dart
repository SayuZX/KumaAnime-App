import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:kumaanime/core/app/runtimeDatas.dart';
import 'package:kumaanime/core/messages/nchatModels.dart';
import 'package:kumaanime/core/monetization/novaFunctions.dart';
import 'package:kumaanime/core/services/watchQuotaService.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/content/admin/standing.dart';
import 'package:kumaanime/features/nchat/moderation/policy.dart';
import 'package:kumaanime/features/nchat/notifications/moderation_notice.dart';
import 'package:kumaanime/features/nchat/settings/navigation/components.dart';
import 'package:kumaanime/features/nchat/standing/models.dart';
import 'package:kumaanime/features/nchat/standing/panel.dart';
import 'package:kumaanime/features/nchat/standing/presentation.dart';
import 'package:kumaanime/features/nchat/standing/repository.dart';
import 'package:kumaanime/features/nchat/standing/standing_copy.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/messages/androidNChatAccountPage.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatChrome.dart';
import 'package:kumaanime/ui/android/pages/watch/androidStandingRestrictionPage.dart';
import 'package:kumaanime/ui/android/shell/androidRoutes.dart';
import 'package:material_ui/material_ui.dart';

import 'nova_capture.dart';
import 'standing_fixtures.dart';

const _admin = 'moderator';
const _promotion = 'Repeated promotional messages';
const _approval = 'This was an approved announcement.';
const _unavailable = NovaMemberException('unavailable', 'private_message');
final _en = lookupAppLocalizations(const Locale('en'));
final _row = find.byKey(const ValueKey('standing.violation.case-1'));
final _reason = find.byKey(const ValueKey('standing.reason'));

StandingRepository _repository(
  Future<Map<String, dynamic>> Function(Map<String, dynamic>) call, {
  String owner = standingMember,
  StreamController<void>? updates,
  bool Function()? current,
}) => StandingRepository(
  owner: owner,
  call: call,
  changes: () => updates?.stream ?? const Stream.empty(),
  current: current ?? () => true,
);

Widget _panel(StandingRepository repository) => HubScaffold(
  title: _en.ncStanding,
  children: [StandingPanel(uid: repository.owner, repository: repository)],
);

Future<void> _screen(
  WidgetTester tester,
  Widget page, {
  bool compact = false,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = compact
      ? const Size(320, 640)
      : const Size(393, 852);
  addTearDown(tester.view.reset);
  final previous = appTheme;
  appTheme = compact ? AppColors.light : AppColors.dark;
  addTearDown(() => appTheme = previous);
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.build(appTheme),
      supportedLocales: AppLocalizations.supportedLocales,
      locale: Locale(compact ? 'id' : 'en'),
      localizationsDelegates: const [
        AppLocalizations.delegate,
        ...GlobalMaterialLocalizations.delegates,
      ],
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          disableAnimations: compact,
          textScaler: TextScaler.linear(compact ? 2 : 1),
        ),
        child: AppNotificationHost(child: child!),
      ),
      home: page,
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Future<void> _confirm(WidgetTester tester, String title) async {
  final button = find
      .descendant(of: find.byType(Dialog), matching: find.text(title))
      .last;
  await _tap(tester, button);
}

Future<void> _close(WidgetTester tester) async {
  AppNotification.dismiss();
  await tester.pumpWidget(const SizedBox());
  await tester.pump();
}

Map<String, dynamic> _custom(List<String> features) => {
  ...standingFixture(
    NChatStanding.atRisk,
    rows: [
      {
        ...violationFixture(level: NChatStanding.atRisk),
        'features': features,
        'operation': 'violation',
        'category': 'spam',
        'severity': 'high',
      },
    ],
  ),
  'restricted': features,
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(loadNovaFonts);

  test(
    'malformed, contradictory and cross-owner responses cannot grant access',
    () {
      final good = standingFixture(NChatStanding.allGood);
      for (final response in [
        {...good, 'standing': null},
        {...good, 'standing': 'invalid'},
        {
          ...good,
          'restricted': ['watch'],
        },
        {...good, 'violations': null},
        {
          ...good,
          'violations': [violationFixture()],
        },
        standingFixture(
          NChatStanding.limited,
          rows: [violationFixture(uid: 'another')],
        ),
        standingFixture(
          NChatStanding.limited,
          rows: [violationFixture(expires: standingTime)],
        ),
        standingFixture(
          NChatStanding.limited,
          rows: [violationFixture(), violationFixture()],
        ),
        standingFixture(
          NChatStanding.limited,
          rows: [violationFixture(appeal: appealFixture(status: 'approved'))],
        ),
      ]) {
        expect(
          () => StandingSnapshot.parse(response, standingMember),
          throwsFormatException,
        );
      }
    },
  );

  test('active rows supply a union, not the restrictions of the highest level', () {
    final data = _custom(['images', 'friends']);
    final rows = data['violations'] as List<Map<String, dynamic>>;
    rows.addAll([
      violationFixture(id: 'old-level'),
      {
        ...violationFixture(id: 'warning'),
        'operation': 'warning',
        'features': <String>[],
      },
      {
        ...violationFixture(id: 'overlap'),
        'features': ['images', 'stickers'],
      },
      {
        ...violationFixture(id: 'revoked', status: 'revoked'),
        'features': ['calls'],
      },
    ]);
    data['restricted'] = ['friends', 'watch', 'stickers', 'images', 'media'];
    final state = StandingSnapshot.parse(data, standingMember);
    expect(state.level, NChatStanding.atRisk);
    expect(state.violations[2].features, isEmpty);
    expect(state.restricted, {
      StandingRestriction.images,
      StandingRestriction.friends,
      StandingRestriction.stickers,
      StandingRestriction.media,
      StandingRestriction.watch,
    });
    expect(state.violations.last.features, {StandingRestriction.calls});
    expect(state.violations.last.canAppeal, isFalse);
  });

  test('explicit empty masks do not inherit legacy gates; invalid masks fail closed', () {
    final warning = {
      ...standingFixture(NChatStanding.limited, rows: [
        {...violationFixture(), 'features': [], 'operation': 'warning'},
      ]),
      'restricted': [],
    };
    expect(StandingSnapshot.parse(warning, standingMember).restricted, isEmpty);
    final all = StandingSnapshot.parse(_custom(moderationFeatures), standingMember);
    expect(all.restricted.map((f) => f.name), unorderedEquals(moderationFeatures));
    for (final response in [
      _custom(['unsupported']),
      _custom(['images', 'images']),
      {..._custom(['images']), 'restricted': ['images', 'images']},
      {..._custom(['images']), 'restricted': ['watch']},
      {..._custom(['stickers']), 'restricted': []},
      {...warning, 'restricted': ['watch', 'media']},
      for (final invalid in [null, 'messages', ['bogus'], [1], ['calls', 'calls']])
        {
          ...standingFixture(NChatStanding.limited),
          'violations': [{...violationFixture(), 'features': invalid}],
        },
      {
        ...standingFixture(NChatStanding.suspended),
        'restricted': [],
        'violations': [
          {...violationFixture(level: NChatStanding.suspended), 'features': []},
        ],
      },
    ]) {
      expect(() => StandingSnapshot.parse(response, standingMember), throwsFormatException);
    }
  });

  testWidgets('custom restrictions update live at a fixed level without blocking watch', (tester) async {
    final updates = StreamController<void>.broadcast();
    addTearDown(updates.close);
    var features = ['images', 'board'];
    final source = _repository((_) async => _custom(features), updates: updates);
    await _screen(tester, _panel(source));
    expect(find.text(_en.modLabel('images')), findsOneWidget);
    expect(find.text(_en.ncStandingWatch), findsNothing);
    expect(find.text(_en.ncStandingMessages), findsNothing);
    expect(find.textContaining('Case ID: case-1'), findsOneWidget);
    expect(find.textContaining('Violation ·'), findsOneWidget);
    final context = tester.element(find.byType(StandingPanel));
    expect(await AndroidRoutes.checkStanding(context, repository: source), isTrue);
    await _tap(tester, _row);
    expect(find.text('case-1'), findsOneWidget);
    expect(find.text(_en.modLabel('spam')), findsOneWidget);
    expect(find.text(_en.modLabel('high')), findsOneWidget);
    expect(find.text(_en.ncStandingIssued), findsOneWidget);
    expect(find.text(_en.ncStandingEnds), findsOneWidget);
    features = ['profile', 'together'];
    updates.add(null);
    await tester.pumpAndSettle();
    expect(find.text(_en.modLabel('profile')), findsOneWidget);
    expect(find.text(_en.modLabel('together')), findsOneWidget);
    expect(find.text(_en.modLabel('images')), findsNothing);
    expect(find.text(_en.ncStandingWatch), findsNothing);
    await _close(tester);
  });

  testWidgets('a warning changes standing but grants no implicit restrictions', (tester) async {
    final l = lookupAppLocalizations(const Locale('id'));
    final source = _repository((_) async => {
      ...standingFixture(NChatStanding.limited, rows: [
        {...violationFixture(), 'features': [], 'operation': 'warning'},
      ]),
      'restricted': [],
    });
    await _screen(tester, _panel(source), compact: true);
    expect(find.text(l.ncStandingHeadline(l.ncStandingLimited)), findsOneWidget);
    expect(find.text(l.ncStandingClear), findsOneWidget);
    expect(find.textContaining('Peringatan resmi'), findsOneWidget);
    expect(find.byType(StandingRestrictions), findsNothing);
    await _close(tester);
  });

  testWidgets('watch recovers when an unrelated restriction remains', (tester) async {
    final updates = StreamController<void>.broadcast();
    addTearDown(updates.close);
    var data = standingFixture(NChatStanding.limited);
    final source = _repository((_) async => data, updates: updates);
    await _screen(tester, AndroidStandingRestrictionPage(
      repository: source, issue: WatchStandingIssue.restricted,
    ));
    expect(find.text(_en.standingRestricted), findsOneWidget);
    data = _custom(['voice']);
    updates.add(null);
    await tester.pumpAndSettle();
    expect(find.text(_en.standingWatchAvailable), findsOneWidget);
    expect(find.text(_en.ncStandingClear), findsNothing);
    expect(find.text(_en.standingRestricted), findsNothing);
    await _close(tester);
  });

  for (final language in ['en', 'id']) {
    testWidgets('official notice opens standing and the matching appeal ($language)', (tester) async {
      final l = lookupAppLocalizations(Locale(language));
      var marked = false;
      var submitted = false;
      final source = _repository((request) async {
        if (request['action'] == 'appeal') {
          expect(request['id'], 'case-2');
          expect(request['text'], _approval);
          submitted = true;
          return {'id': 'case-2'};
        }
        expect(request['action'], 'get');
        return {
          ...standingFixture(NChatStanding.limited, rows: [
            {...violationFixture(), 'features': ['voice']},
            {
              ...violationFixture(id: 'case-2', appeal: submitted ? appealFixture() : null),
              'operation': 'warning', 'features': [],
            },
          ]),
          'restricted': ['voice'],
        };
      });
      await _screen(
        tester,
        Scaffold(
          body: SingleChildScrollView(
            child: ModerationNotice(
              repository: source,
              createdAt: DateTime.fromMillisecondsSinceEpoch(standingTime),
              payload: const {
                'operation': 'warning',
                'status': 'limited',
                'durationMinutes': '1440',
                'caseId': 'case-2',
                'violationId': 'case-2',
                'reason': _promotion,
                'evidence': 'Private evidence',
                'actor': 'Private moderator',
              },
              onRead: () => marked = true,
            ),
          ),
        ),
        compact: language == 'id',
      );
      expect(find.text('Nova Moderation'), findsOneWidget);
      expect(find.textContaining(language == 'id' ? 'Pedoman Komunitas' : 'Community Guidelines'), findsOneWidget);
      expect(find.text('${l.ncStandingReason}: $_promotion'), findsOneWidget);
      expect(find.text('${l.ncStandingDuration}: ${l.ncStandingDays(1)}'), findsOneWidget);
      expect(find.text('${l.modLabel('standing')}: ${l.ncStandingLimited}'), findsOneWidget);
      expect(find.textContaining('Private'), findsNothing);
      await captureNova(tester, 'moderation-notice-$language');
      await _tap(tester, find.text(l.standingViewDetails));
      expect(marked, isTrue);
      expect(tester.widget<AndroidNChatAccountPage>(find.byType(AndroidNChatAccountPage)).standing, isTrue);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      marked = false;
      await _tap(tester, find.text(l.ncStandingSubmit));
      expect(marked, isTrue);
      expect(find.text('case-2'), findsOneWidget);
      expect(find.text('case-1'), findsNothing);
      expect(find.text(l.standingNoFeatures), findsOneWidget);
      expect(find.text(l.ncStandingWatch), findsNothing);
      expect(find.text(l.modLabel('voice')), findsNothing);
      await tester.enterText(_reason, _approval);
      await _tap(tester, find.byKey(const ValueKey('standing.appeal')));
      expect(submitted, isTrue);
      expect(find.text(l.ncStandingPending), findsOneWidget);
      expect(_reason, findsNothing);
      expect(tester.takeException(), isNull);
      await _close(tester);
    });
  }

  testWidgets('legacy and non-appealable notices omit missing facts and appeal action', (tester) async {
    final source = _repository((_) async => standingFixture(NChatStanding.allGood));
    await _screen(tester, Scaffold(body: SingleChildScrollView(child: Column(
      children: [
        for (final payload in const [
          {'status': 'all_good'},
          {'status': 'all_good', 'operation': 'resolve', 'reason': '', 'durationMinutes': ''},
          {'status': 'suspended', 'operation': 'ban', 'durationMinutes': '0', 'violationId': '../outside'},
        ])
          ModerationNotice(
            repository: source,
            createdAt: DateTime.fromMillisecondsSinceEpoch(standingTime),
            payload: payload,
            onRead: null,
          ),
      ],
    ))));
    expect(find.text(_en.standingViewDetails), findsNWidgets(3));
    expect(find.text(_en.ncStandingSubmit), findsNothing);
    expect(find.textContaining('${_en.ncStandingReason}:'), findsNothing);
    expect(find.textContaining('${_en.ncStandingDuration}:'), findsOneWidget);
    expect(find.text('${_en.ncStandingDuration}: ${_en.ncStandingPermanent}'), findsOneWidget);
    expect(find.text('Report resolved'), findsOneWidget);
    await _close(tester);
  });

  test(
    'session changes invalidate even a successful response still in flight',
    () async {
      var current = true;
      final response = Completer<Map<String, dynamic>>();
      final source = _repository(
        (_) => response.future,
        current: () => current,
      );
      final result = source.fetch();
      current = false;
      response.complete(standingFixture(NChatStanding.allGood));
      await expectLater(result, throwsA(isA<NovaMemberException>()));
    },
  );

  testWidgets(
    'all five live levels use cumulative restrictions and distinct symbols',
    (tester) async {
      var level = NChatStanding.allGood;
      final updates = StreamController<void>.broadcast();
      addTearDown(updates.close);
      final repository = _repository(
        (_) async => standingFixture(level),
        updates: updates,
      );
      await _screen(tester, _panel(repository));
      final features = [
        _en.ncStandingWatch,
        _en.ncStandingMedia,
        _en.ncStandingCalls,
        _en.ncStandingSpaces,
        _en.ncStandingMessages,
        _en.ncStandingNChat,
      ];
      final symbols = <Object>{};
      for (final step in NChatStanding.values) {
        level = step;
        updates.add(null);
        await tester.pumpAndSettle();
        expect(
          find.text(_en.ncStandingHeadline(standingLabel(_en, level))),
          findsOneWidget,
        );
        final emblem = find.descendant(
          of: find.byType(StandingEmblem),
          matching: find.byType(AppIcon),
        );
        symbols.add(tester.widget<AppIcon>(emblem).icon);
        expect(
          tester
              .widget<NChatStandingTrack>(find.byType(NChatStandingTrack))
              .standing,
          level,
        );
        for (var i = 0; i < features.length; i++) {
          expect(
            find.text(features[i]),
            i < [0, 2, 4, 5, 6][level.index] ? findsOneWidget : findsNothing,
          );
        }
        expect(
          find.text(_en.ncStandingEmpty),
          step == NChatStanding.allGood ? findsOneWidget : findsNothing,
        );
        await captureNova(tester, 'standing-${step.name}');
      }
      expect(symbols, hasLength(5));
      await _close(tester);
    },
  );

  testWidgets(
    'expiry uses server time, fetches again, never clears a remaining restriction locally',
    (tester) async {
      final next = Completer<Map<String, dynamic>>();
      var reads = 0;
      final source = _repository((_) async {
        if (++reads == 1) {
          return standingFixture(
            NChatStanding.atRisk,
            rows: [
              violationFixture(
                level: NChatStanding.atRisk,
                expires: standingTime + 5000,
              ),
              violationFixture(id: 'case-2'),
            ],
          );
        }
        return next.future;
      });
      await _screen(tester, _panel(source));
      expect(reads, 1);
      await tester.pump(const Duration(seconds: 6));
      expect(reads, 2);
      expect(find.text(_en.ncStandingClear), findsNothing);
      next.complete(
        standingFixture(
          NChatStanding.limited,
          now: standingTime + 5500,
          rows: [
            violationFixture(
              level: NChatStanding.atRisk,
              expires: standingTime + 5000,
              status: 'expired',
            ),
            violationFixture(id: 'case-2'),
          ],
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.text(_en.ncStandingHeadline(_en.ncStandingLimited)),
        findsOneWidget,
      );
      expect(find.text(_en.ncStandingMessages), findsNothing);
      expect(find.text(_en.ncStandingWatch), findsOneWidget);
      await _tap(tester, _row);
      expect(find.text(_en.ncStandingEnded), findsOneWidget);
      expect(find.text(_en.ncStandingSubmit), findsNothing);
      await _close(tester);
    },
  );

  testWidgets(
    'appeal validates, keeps draft on failure and shows review without resubmission',
    (tester) async {
      final updates = StreamController<void>.broadcast();
      addTearDown(updates.close);
      Map<String, dynamic>? appeal;
      var attempts = 0;
      final source = _repository((data) async {
        expect(data['owner'], standingMember);
        if (data['action'] == 'appeal') {
          expect(data['id'], 'case-1');
          expect(data['text'], _approval);
          if (++attempts == 1) throw _unavailable;
          appeal = appealFixture();
          return {'id': 'case-1'};
        }
        expect(data['action'], 'get');
        return standingFixture(
          NChatStanding.limited,
          rows: [violationFixture(appeal: appeal)],
        );
      }, updates: updates);
      await _screen(tester, _panel(source));
      await _tap(tester, _row);
      expect(find.text(_promotion), findsOneWidget);
      expect(find.text(_en.ncStandingHours(2)), findsOneWidget);
      expect(find.text(_en.ncStandingEnds), findsOneWidget);
      final submit = find.byKey(const ValueKey('standing.appeal'));
      await tester.enterText(_reason, '   ');
      await _tap(tester, submit);
      expect(find.text(_en.ncStandingTextLimit), findsOneWidget);
      expect(attempts, 0);
      await tester.enterText(_reason, '  $_approval  ');
      await _tap(tester, submit);
      expect(find.text(_en.caFailed), findsOneWidget);
      expect(find.textContaining('private_message'), findsNothing);
      expect(find.text('  $_approval  '), findsOneWidget);
      await _tap(tester, submit);
      expect(find.text(_en.ncStandingPending), findsOneWidget);
      expect(submit, findsNothing);
      appeal = appealFixture(
        status: 'rejected',
        reason: 'No permission was granted.',
      );
      updates.add(null);
      await tester.pumpAndSettle();
      expect(find.text(_en.ncStandingRejected), findsOneWidget);
      expect(find.text('No permission was granted.'), findsOneWidget);
      expect(submit, findsNothing);
      await _close(tester);
    },
  );

  testWidgets(
    'legacy restrictions reflow at 200% and redact sensitive detail on sign-out',
    (tester) async {
      final l = lookupAppLocalizations(const Locale('id'));
      final updates = StreamController<void>.broadcast();
      addTearDown(updates.close);
      var current = true;
      final source = _repository(
        (_) async => standingFixture(
          NChatStanding.suspended,
          rows: [
            {
              ...violationFixture(
                level: NChatStanding.suspended,
                expires: null,
                reason: '',
              ),
              'createdAt': null,
              'legacy': true,
            },
          ],
        ),
        current: () => current,
        updates: updates,
      );
      await _screen(tester, _panel(source), compact: true);
      expect(
        find.text(l.ncStandingHeadline(l.ncStandingSuspended)),
        findsOneWidget,
      );
      await _tap(tester, _row);
      expect(find.text(l.ncStandingLegacy), findsOneWidget);
      expect(find.text(l.ncStandingPermanent), findsNothing);
      await tester.enterText(_reason, 'Private draft');
      current = false;
      updates.add(null);
      await tester.pumpAndSettle();
      expect(find.text('Private draft'), findsNothing);
      expect(find.text(l.ncStandingLegacy), findsNothing);
      expect(find.text(l.reqDenied), findsOneWidget);
      expect(tester.takeException(), isNull);
      await _close(tester);
    },
  );

  testWidgets(
    'admin reviews a pending appeal and reloads the authoritative queue',
    (tester) async {
      var reviewed = false;
      final source = _repository((data) async {
        expect(data['owner'], _admin);
        final item = violationFixture(
          status: reviewed ? 'revoked' : 'active',
          appeal: reviewed
              ? appealFixture(
                  status: 'approved',
                  reason: 'Confirmed permission',
                )
              : appealFixture(),
        );
        switch (data['action']) {
          case 'queue':
            return {
              'violations': [if (!reviewed) item],
            };
          case 'inspect':
            expect(data['targetUid'], standingMember);
            return standingFixture(
              reviewed ? NChatStanding.allGood : NChatStanding.limited,
              rows: [item],
            );
          case 'review':
            expect(data['decision'], 'approved');
            expect(data['reason'], 'Confirmed permission');
            expect(data['id'], 'case-1');
            reviewed = true;
            return {'id': 'case-1'};
          default:
            fail('Unexpected moderation operation');
        }
      }, owner: _admin);
      await _screen(tester, StandingAdminPage(repository: source));
      await _tap(tester, _row);
      expect(find.text(_approval), findsOneWidget);
      await tester.enterText(_reason, 'Confirmed permission');
      await _tap(tester, find.byKey(const ValueKey('standing.approve')));
      expect(reviewed, isFalse);
      await _confirm(tester, _en.ncStandingApprove);
      expect(find.text(_en.ncStandingApproved), findsOneWidget);
      expect(find.text('Confirmed permission'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text(_en.ncStandingNoAppeals), findsOneWidget);
      await _close(tester);
    },
  );

  testWidgets(
    'admin checks target, retries issuance idempotently and revokes an active restriction',
    (tester) async {
      final ids = <String>[];
      var active = false;
      final source = _repository((data) async {
        expect(data['owner'], _admin);
        switch (data['action']) {
          case 'queue':
            return {'violations': []};
          case 'inspect':
            expect(data['targetUid'], standingMember);
            return standingFixture(
              active ? NChatStanding.limited : NChatStanding.allGood,
              rows: [
                if (ids.length > 1)
                  violationFixture(status: active ? 'active' : 'revoked'),
              ],
            );
          case 'issue':
            expect(data['targetUid'], standingMember);
            expect(data['durationMinutes'], 120);
            expect(data['level'], 'limited');
            expect(data['reason'], _promotion);
            ids.add(data['requestId']);
            if (ids.length == 1) throw _unavailable;
            active = true;
            return {'id': 'case-1'};
          case 'revoke':
            expect(data['id'], 'case-1');
            expect(data['reason'], 'Mistake');
            active = false;
            return {'id': 'case-1'};
          default:
            fail('Unexpected moderation operation');
        }
      }, owner: _admin);
      await _screen(tester, StandingAdminPage(repository: source));
      final uid = find.byKey(const ValueKey('standing.uid'));
      await tester.enterText(uid, _admin);
      await _tap(tester, find.text(_en.ncStandingLookup));
      expect(find.text(_en.ncStandingOnlyOther), findsOneWidget);
      await tester.enterText(uid, standingMember);
      await _tap(tester, find.text(_en.ncStandingLookup));
      await _tap(tester, find.text(_en.ncStandingIssue));
      final minutes = find.byKey(const ValueKey('standing.minutes'));
      final issue = find.byKey(const ValueKey('standing.issue'));
      await tester.enterText(minutes, '0');
      await tester.enterText(_reason, _promotion);
      await _tap(tester, issue);
      expect(find.text(_en.caRange(1, 5256000)), findsOneWidget);
      await tester.enterText(minutes, '120');
      for (var attempt = 0; attempt < 2; attempt++) {
        await _tap(tester, issue);
        await _confirm(tester, _en.ncStandingIssue);
      }
      expect(ids, hasLength(2));
      expect(ids.first, matches(RegExp(r'^[0-9a-f]{32}$')));
      expect(ids.last, ids.first);
      await _tap(tester, _row);
      await tester.enterText(_reason, 'Mistake');
      await _tap(tester, find.byKey(const ValueKey('standing.revoke')));
      await _confirm(tester, _en.ncStandingRevoke);
      expect(find.textContaining(_en.ncStandingRevoked), findsOneWidget);
      expect(active, isFalse);
      await _close(tester);
    },
  );

  testWidgets(
    'a permanent suspension blocks streaming until a successful retry',
    (tester) async {
      var revoked = false;
      final source = _repository(
        (_) async => standingFixture(
          revoked ? NChatStanding.allGood : NChatStanding.suspended,
          rows: [
            violationFixture(
              level: NChatStanding.suspended,
              expires: null,
              status: revoked ? 'revoked' : 'active',
            ),
          ],
        ),
      );
      await _screen(tester, _panel(source));
      await _tap(tester, _row);
      expect(find.text(_en.ncStandingPermanent), findsOneWidget);
      expect(find.text(_en.ncStandingEnds), findsNothing);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      final context = tester.element(find.byType(StandingPanel));
      final access = AndroidRoutes.checkStanding(context, repository: source);
      await tester.pumpAndSettle();
      expect(find.text(_en.standingRestricted), findsOneWidget);
      expect(find.text(_en.standingViewDetails), findsOneWidget);
      revoked = true;
      await _tap(tester, find.text(_en.retry));
      expect(await access, isTrue);
      await _close(tester);
    },
  );

  testWidgets(
    'watch route allows guests but never bypasses a failed member check',
    (tester) async {
      final source = _repository((_) async => throw _unavailable);
      await _screen(tester, const Scaffold(body: SizedBox()));
      final context = tester.element(find.byType(Scaffold));
      expect(await AndroidRoutes.checkStanding(context), isTrue);
      final access = AndroidRoutes.checkStanding(context, repository: source);
      await tester.pumpAndSettle();
      expect(find.text(_en.ncStandingFailed), findsOneWidget);
      expect(find.text(_en.ncStandingClear), findsNothing);
      expect(find.textContaining('private_message'), findsNothing);
      await _tap(tester, find.text(_en.ncCancel));
      expect(await access, isFalse);
      await _close(tester);
    },
  );
}
