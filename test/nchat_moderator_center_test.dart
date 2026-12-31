import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:kumaanime/core/app/runtimeDatas.dart';
import 'package:kumaanime/core/design_system/design_system.dart';
import 'package:kumaanime/core/monetization/novaFunctions.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/nchat/moderation/center.dart';
import 'package:kumaanime/features/nchat/moderation/policy.dart';
import 'package:kumaanime/features/nchat/moderation/repository.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

import 'nova_capture.dart';
import 'standing_fixtures.dart';

const _owner = 'staff-1';
const _evidence = 'Unsolicited links in the general channel';
const _reason = 'Repeated promotional messages';
const _caseId = 'c54dd3bfee8549cdbd909d4c860caba7';
final _en = lookupAppLocalizations(const Locale('en'));
final _id = lookupAppLocalizations(const Locale('id'));

const _member = <String, dynamic>{
  'uid': standingMember,
  'username': 'selene',
  'displayName': 'Selene Moon',
  'role': 'member',
  'standing': 'all_good',
  'createdAt': standingTime - 28000000,
  'canAct': true,
};

ModRow _dashboard() => {
  'admin': false,
  'counts': {
    'users': 1248,
    'pending': 27,
    'mine': 4,
    'under_review': 12,
    'resolved': 114,
    'dismissed': 5,
    'escalated': 3,
    'violations': 19,
    'restrictions': 14,
    'appeals': 7,
    'history': 364,
    'notes': 43,
    'suspensions': 1,
  },
};

ModRow _dossier({bool restricted = false, bool canAct = true}) => {
  'admin': false,
  'user': {..._member, 'canAct': canAct},
  'standing': restricted ? 'limited' : 'all_good',
  'serverTimeMs': standingTime,
  'restricted': [if (restricted) 'images'],
  'violations': [
    if (restricted)
      {
        ...violationFixture(id: _caseId),
        'features': ['images'],
        'evidence': _evidence,
        'severity': 'low',
        'category': 'spam',
        'actorUid': _owner,
        'canRevoke': true,
      },
    {
      ...violationFixture(id: 'prior', status: 'revoked', reason: 'Old case'),
      'features': ['voice'],
      'actorUid': 'staff-2',
      'revokedBy': _owner,
      'revokeReason': 'Duplicate',
    },
  ],
};

ModerationRepository _source(
  Future<ModRow> Function(ModRow) call, {
  StreamController<void>? updates,
  bool Function()? current,
  String owner = _owner,
}) => ModerationRepository(
  owner: owner,
  call: call,
  changes: () => updates?.stream ?? const Stream.empty(),
  current: current ?? () => true,
);

Finder _key(String key) => find.byKey(ValueKey(key));

Future<void> _show(
  WidgetTester tester,
  Widget screen, {
  bool compact = false,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = compact
      ? const Size(320, 640)
      : const Size(375, 812);
  addTearDown(tester.view.reset);
  final before = appTheme;
  appTheme = compact ? AppColors.light : AppColors.dark;
  addTearDown(() => appTheme = before);
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.build(appTheme),
      debugShowCheckedModeBanner: false,
      locale: Locale(compact ? 'id' : 'en'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        ...GlobalMaterialLocalizations.delegates,
      ],
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          disableAnimations: compact,
          textScaler: TextScaler.linear(compact ? 2 : 1),
        ),
        child: NovaEventScope(
          now: () => DateTime(2027),
          child: AppNotificationHost(child: child!),
        ),
      ),
      home: screen,
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.pumpAndSettle();
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Future<void> _close(WidgetTester tester) async {
  AppNotification.dismiss();
  await tester.pumpWidget(const SizedBox());
  await tester.pump();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(loadNovaFonts);

  testWidgets('a member cannot open the center by navigating directly', (
    tester,
  ) async {
    final repo = _source((request) async {
      expect(request, {'owner': standingMember, 'action': 'dashboard'});
      throw const NovaMemberException('permission-denied', 'staff_only');
    }, owner: standingMember);
    await _show(tester, ModeratorCenter(repository: repo));
    expect(find.text(_en.reqDenied), findsOneWidget);
    expect(find.text(_en.modLabel('reports')), findsNothing);
    await _close(tester);
  });

  testWidgets(
    'directory opens the exact target, issues a violation and shows its effective features',
    (tester) async {
      final issued = <ModRow>[];
      final repo = _source((request) async {
        expect(request['owner'], _owner);
        switch (request['action']) {
          case 'dashboard':
            return _dashboard();
          case 'users':
            expect(request['query'], 'Selene Moon');
            return {
              'rows': [_member],
            };
          case 'dossier':
            expect(request['targetUid'], standingMember);
            return _dossier(restricted: issued.isNotEmpty);
          case 'moderate':
            issued.add(request);
            return {'id': _caseId};
          default:
            fail('Unexpected request: $request');
        }
      });
      await _show(tester, ModeratorCenter(repository: repo));
      expect(find.text(_en.modLabel('dashboard')), findsOneWidget);
      await captureNova(tester, 'moderator-center');
      await _tap(tester, find.text(_en.modLabel('users')));
      await tester.enterText(find.byType(TextField), ' Selene Moon ');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pumpAndSettle();
      await _tap(tester, _key('member.$standingMember'));
      expect(find.textContaining('Selene Moon'), findsOneWidget);
      await _tap(tester, _key('dossier.violation'));
      await tester.enterText(_key('standing.reason'), _reason);
      await _tap(tester, _key('moderation.images'));
      await tester.enterText(_key('moderation.evidence'), _evidence);
      await _tap(tester, _key('moderation.review'));
      expect(issued, isEmpty);
      await _tap(tester, _key('moderation.confirm'));
      expect(issued.single, containsPair('targetUid', standingMember));
      expect(issued.single['operation'], 'violation');
      expect(issued.single['reason'], _reason);
      expect(issued.single['features'], ['images']);
      expect(issued.single['evidence'], _evidence);
      expect(find.text(_en.modLabel('images')), findsOneWidget);
      expect(find.text(_en.modLabel('voice')), findsNothing);
      AppNotification.dismiss();
      await tester.pumpAndSettle();
      await captureNova(tester, 'moderator-dossier');
      await _tap(tester, find.text(_en.modLabel('violationHistory')));
      await _tap(tester, _key('case.$_caseId'));
      expect(
        find.byWidgetPredicate((w) => w is SelectableText && w.data == _caseId),
        findsOneWidget,
      );
      expect(find.text(_evidence), findsOneWidget);
      expect(find.text(_en.modLabel('spam')), findsOneWidget);
      expect(find.text(_en.modLabel('low')), findsOneWidget);
      expect(_key('decision.revoke'), findsOneWidget);
      await _close(tester);
    },
  );

  testWidgets(
    'reported evidence opens standing; claim and resolution require separate confirmed reasons',
    (tester) async {
      final decisions = <ModRow>[];
      final repo = _source((request) async {
        switch (request['action']) {
          case 'work':
            final claimed = decisions.isNotEmpty;
            final visible = !claimed
                ? request['queue'] == 'pending'
                : decisions.length == 1 && request['queue'] == 'mine';
            return {
              'rows': [
                if (visible)
                  {
                    'id': _caseId,
                    'uid': standingMember,
                    'type': 'message',
                    'reason': 'Advertising',
                    'createdAt': standingTime,
                    'status': claimed ? 'under_review' : 'pending',
                    'canClaim': !claimed,
                    'canAct': claimed,
                    'canDecide': claimed,
                    if (claimed) 'assignedTo': _owner,
                    'source': {
                      'type': 'message',
                      'text': _evidence,
                      'createdAt': standingTime - 1234,
                    },
                  },
              ],
              'admin': false,
              'next': null,
            };
          case 'dossier':
            expect(request['targetUid'], standingMember);
            return _dossier(canAct: false);
          case 'decide':
            decisions.add(request);
            return {'id': _caseId};
          default:
            fail('Unexpected request: $request');
        }
      });
      await _show(tester, ModeratorReports(repository: repo));
      await captureNova(tester, 'moderator-report-center');
      await _tap(tester, _key('case.$_caseId'));
      expect(find.text(_evidence), findsOneWidget);
      expect(_key('case.violation'), findsNothing);
      await _tap(tester, _key('case.standing'));
      expect(find.textContaining('Selene Moon'), findsOneWidget);
      expect(_key('dossier.violation'), findsNothing);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await _tap(tester, _key('decision.claim'));
      expect(find.text(_en.ncStandingTextLimit), findsOneWidget);
      await tester.enterText(_key('standing.reason'), 'Investigating');
      await _tap(tester, _key('decision.claim'));
      expect(decisions, isEmpty);
      await _tap(tester, _key('decision.confirm'));
      expect(decisions.single, {
        'owner': _owner,
        'action': 'decide',
        'id': _caseId,
        'decision': 'claim',
        'reason': 'Investigating',
      });
      AppNotification.dismiss();
      await tester.pumpAndSettle();
      await _tap(tester, _key('case.$_caseId'));
      expect(_key('case.violation'), findsOneWidget);
      expect(_key('decision.claim'), findsNothing);
      await captureNova(tester, 'moderator-report-details');
      await tester.enterText(_key('standing.reason'), 'Duplicate report');
      await _tap(tester, _key('decision.dismiss'));
      expect(decisions, hasLength(1));
      await _tap(tester, _key('decision.confirm'));
      expect(decisions.last, {
        'owner': _owner,
        'action': 'decide',
        'id': _caseId,
        'decision': 'dismiss',
        'reason': 'Duplicate report',
      });
      expect(find.text(_en.modLabel('noResults')), findsOneWidget);
      await _close(tester);
    },
  );

  testWidgets(
    'claim-linked action sends only the report reference, never private room or message ids',
    (tester) async {
      final actions = <ModRow>[];
      final repo = _source((request) async {
        if (request['action'] == 'moderate') {
          actions.add(request);
          return {'id': 'new-sanction'};
        }
        expect(request['queue'], 'reports');
        expect(request['targetUid'], standingMember);
        return {
          'rows': [
            {
              'id': _caseId,
              'uid': standingMember,
              'type': 'message',
              'reason': 'Advertising',
              'createdAt': standingTime,
              'status': 'under_review',
              'assignedTo': _owner,
              'canClaim': false,
              'canAct': true,
              'canDecide': true,
              'source': {
                'type': 'message',
                'text': _evidence,
                'createdAt': standingTime - 1234,
                'roomId': 'private-room',
                'messageId': 'reported-message',
              },
            },
          ],
        };
      });
      await _show(
        tester,
        ModeratorReports(repository: repo, targetUid: standingMember),
      );
      await _tap(tester, _key('case.$_caseId'));
      await _tap(tester, _key('case.violation'));
      expect(find.text(_evidence), findsOneWidget);
      await tester.enterText(_key('standing.reason'), _reason);
      await _tap(tester, _key('moderation.review'));
      await _tap(tester, _key('moderation.confirm'));
      expect(actions.single['reportId'], _caseId);
      expect(actions.single['targetUid'], standingMember);
      expect(actions.single['operation'], 'violation');
      expect(actions.single.keys, isNot(contains('roomId')));
      expect(actions.single.keys, isNot(contains('messageId')));
      await _close(tester);
    },
  );

  testWidgets(
    'server expiry clears current restrictions but keeps them in history',
    (tester) async {
      var expired = false;
      final repo = _source((request) async {
        final dossier = _dossier(restricted: !expired);
        if (expired) {
          dossier['serverTimeMs'] = standingTime + 3600000;
          (dossier['violations'] as List).insert(0, {
            ...violationFixture(id: _caseId, status: 'expired'),
            'features': ['images'],
            'actorUid': _owner,
          });
        } else {
          dossier['serverTimeMs'] = standingTime + 3600000 - 5000;
        }
        return dossier;
      });
      await _show(
        tester,
        ModeratorDossier(repository: repo, targetUid: standingMember),
      );
      expect(find.text(_en.modLabel('images')), findsOneWidget);
      expired = true;
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      expect(find.text(_en.modLabel('images')), findsNothing);
      await _tap(tester, find.text(_en.modLabel('violationHistory')));
      expect(find.text(_en.modLabel('previous')), findsOneWidget);
      await _tap(tester, _key('case.$_caseId'));
      expect(find.text(_en.ncStandingExpired), findsOneWidget);
      expect(find.text(_en.modLabel('images')), findsOneWidget);
      expect(_key('decision.revoke'), findsNothing);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await _tap(tester, _key('case.prior'));
      expect(find.text('Duplicate'), findsOneWidget);
      expect(find.text(_en.modLabel('voice')), findsOneWidget);
      expect(_key('decision.revoke'), findsNothing);
      await _close(tester);
    },
  );

  testWidgets(
    'live invalidation and sign-out discard stale private data at large type',
    (tester) async {
      final events = StreamController<void>.broadcast();
      addTearDown(events.close);
      final delayed = Completer<ModRow>();
      var restricted = false;
      var signedIn = true;
      var slow = false;
      final repo = _source(
        (request) async {
          if (slow) return delayed.future;
          return _dossier(restricted: restricted);
        },
        current: () => signedIn,
        updates: events,
      );
      await _show(
        tester,
        ModeratorDossier(repository: repo, targetUid: standingMember),
        compact: true,
      );
      expect(find.text(_id.modLabel('images')), findsNothing);
      restricted = true;
      events.add(null);
      await tester.pumpAndSettle();
      expect(find.text(_id.modLabel('images')), findsOneWidget);
      await captureNova(tester, 'moderator-compact-id');
      tester.view.physicalSize = const Size(680, 320);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      slow = true;
      events.add(null);
      await tester.pump();
      signedIn = false;
      events.add(null);
      await tester.pumpAndSettle();
      delayed.complete(_dossier(restricted: true));
      await tester.pumpAndSettle();
      expect(find.text(_id.reqDenied), findsOneWidget);
      expect(find.textContaining('Selene Moon'), findsNothing);
      expect(find.text(_id.modLabel('images')), findsNothing);
      await _close(tester);
    },
  );

  for (final (queue, action, choice) in [
    ('appeals', 'review', 'approved'),
    ('restrictions', 'revoke', 'revoke'),
    ('suspensions', 'suspension', 'suspend'),
  ]) {
    testWidgets('$queue authorizes and confirms only its permitted action', (
      tester,
    ) async {
      final sent = <ModRow>[];
      final repo = _source((request) async {
        if (request['action'] == 'dashboard') return _dashboard();
        if (request['action'] == action) {
          sent.add(request);
          return {'id': _caseId};
        }
        expect(request['queue'], queue);
        return {
          'admin': queue == 'suspensions',
          'rows': [
            if (sent.isEmpty && queue == 'suspensions')
              {
                'id': _caseId,
                'uid': standingMember,
                'operation': 'requestSuspension',
                'createdAt': standingTime,
                'reason': _reason,
                'actorUid': 'other',
                'status': 'pending',
              }
            else if (sent.isEmpty)
              {
                ...violationFixture(
                  id: _caseId,
                  appeal: queue == 'appeals' ? appealFixture() : null,
                ),
                'actorUid': 'other',
                'canReview': queue == 'appeals',
                'canRevoke': queue == 'restrictions',
                'features': ['messages'],
              },
          ],
        };
      });
      await _show(tester, ModeratorCenter(repository: repo));
      await _tap(tester, _key('queue.$queue'));
      await _tap(tester, _key('case.$_caseId'));
      if (queue == 'appeals') {
        expect(find.text(appealFixture()['text']), findsOneWidget);
        expect(_key('decision.revoke'), findsNothing);
      } else {
        expect(_key('decision.approved'), findsNothing);
      }
      await tester.enterText(_key('standing.reason'), '  Evidence reviewed  ');
      await _tap(tester, _key('decision.$choice'));
      expect(sent, isEmpty);
      await _tap(tester, _key('decision.confirm'));
      expect(sent.single, {
        'owner': _owner,
        'id': _caseId,
        'action': action,
        'reason': 'Evidence reviewed',
        if (action != 'revoke') 'decision': choice,
      });
      expect(find.text(_en.modLabel('noResults')), findsOneWidget);
      await _close(tester);
    });
  }

  testWidgets(
    'a moderator can inspect but cannot approve suspension or permanent ban',
    (tester) async {
      final repo = _source((request) async {
        if (request['action'] == 'dashboard') return _dashboard();
        expect(request['queue'], 'suspensions');
        return {
          'admin': false,
          'rows': [
            {
              'id': _caseId,
              'uid': standingMember,
              'operation': 'requestSuspension',
              'createdAt': standingTime,
              'reason': _reason,
              'actorUid': 'other',
              'status': 'pending',
            },
          ],
        };
      });
      await _show(tester, ModeratorCenter(repository: repo));
      await _tap(tester, _key('queue.suspensions'));
      await _tap(tester, _key('case.$_caseId'));
      expect(find.text(_reason), findsOneWidget);
      expect(_key('decision.suspend'), findsNothing);
      expect(_key('decision.ban'), findsNothing);
      expect(_key('decision.reject'), findsNothing);
      await _close(tester);
    },
  );

  testWidgets(
    'a demoted moderator loses the open internal note on live refresh',
    (tester) async {
      final events = StreamController<void>.broadcast();
      addTearDown(events.close);
      var allowed = true;
      final repo = _source((request) async {
        if (request['action'] == 'dashboard') return _dashboard();
        if (!allowed)
          throw const NovaMemberException('permission-denied', 'staff_only');
        return {
          'rows': [
            {
              'id': _caseId,
              'uid': standingMember,
              'operation': 'note',
              'actorUid': _owner,
              'createdAt': standingTime,
              'reason': 'Private review note',
            },
          ],
        };
      }, updates: events);
      await _show(tester, ModeratorCenter(repository: repo));
      await _tap(tester, _key('queue.notes'));
      await _tap(tester, _key('case.$_caseId'));
      expect(find.text('Private review note'), findsOneWidget);
      allowed = false;
      events.add(null);
      await tester.pumpAndSettle();
      expect(find.text(_en.reqDenied), findsOneWidget);
      expect(find.text('Private review note'), findsNothing);
      await _close(tester);
    },
  );

  testWidgets(
    'history selects the right audit event even when actions share a case id',
    (tester) async {
      final repo = _source((request) async {
        if (request['action'] == 'dashboard') return _dashboard();
        expect(request['queue'], 'history');
        if (request['cursor'] == null) return {'rows': [], 'next': 'cursor-2'};
        expect(request['cursor'], 'cursor-2');
        return {
          'rows': [
            for (final operation in ['claim', 'dismiss'])
              {
                'id': _caseId,
                'eventId': '$operation-id',
                'uid': standingMember,
                'operation': operation,
                'createdAt': standingTime,
                'actorUid': _owner,
                'reason': '$operation reason',
              },
          ],
          'next': null,
        };
      });
      await _show(tester, ModeratorCenter(repository: repo));
      await _tap(tester, _key('queue.history'));
      await _tap(tester, _key('moderator.next'));
      await _tap(tester, _key('case.dismiss-id'));
      expect(find.text('dismiss reason'), findsOneWidget);
      expect(find.text('claim reason'), findsNothing);
      expect(
        find.byWidgetPredicate((w) => w is SelectableText && w.data == _caseId),
        findsOneWidget,
      );
      await _close(tester);
    },
  );
}
