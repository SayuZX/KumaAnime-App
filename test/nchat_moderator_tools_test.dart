import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:kumaanime/core/app/runtimeDatas.dart';
import 'package:kumaanime/core/design_system/design_system.dart';
import 'package:kumaanime/core/messages/nchatAccountService.dart';
import 'package:kumaanime/core/social/userProfile.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/nchat/moderation/policy.dart';
import 'package:kumaanime/features/nchat/moderation/repository.dart';
import 'package:kumaanime/features/nchat/moderation/tools.dart';
import 'package:kumaanime/features/nchat/settings/navigation/catalog.dart';
import 'package:kumaanime/features/nchat/settings/navigation/member_account.dart';
import 'package:kumaanime/features/nchat/standing/repository.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

import 'nova_capture.dart';

const _owner = 'moderator_01';
const _target = 'member_02';
const _preview = 'Unsolicited promotion';

Future<void> _screen(
  WidgetTester tester,
  Widget home, {
  String language = 'en',
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(360, 740);
  addTearDown(tester.view.reset);
  final previous = appTheme;
  appTheme = AppColors.dark;
  addTearDown(() => appTheme = previous);
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.build(appTheme),
      debugShowCheckedModeBanner: false,
      locale: Locale(language),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        ...GlobalMaterialLocalizations.delegates,
      ],
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(disableAnimations: true),
        child: NovaEventScope(
          now: () => DateTime(2027),
          child: AppNotificationHost(child: child!),
        ),
      ),
      home: home,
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

Finder _key(String id) => find.byKey(ValueKey('moderation.$id'));

Widget _launcher(Future<ModRow> Function(ModRow) call, {bool chat = true}) {
  final repository = ModerationRepository(
    owner: _owner,
    call: call,
    current: () => true,
    changes: () => const Stream.empty(),
  );
  return Scaffold(
    body: Builder(
      builder: (context) => Center(
        child: AppButton.primary(
          label: 'Open',
          onPressed: () => showModerationTools(
            context,
            repository,
            targetUid: _target,
            permitted: () => true,
            roomId: chat ? 'room_01' : null,
            messageId: chat ? 'msg_01' : null,
            preview: chat ? _preview : null,
          ),
        ),
      ),
    ),
  );
}

void main() {
  setUpAll(loadNovaFonts);

  for (final moderator in [false, true]) {
    testWidgets('account and settings visibility: moderator=$moderator', (
      tester,
    ) async {
      final profile = UserProfile(
        username: 'alyarose',
        displayName: 'Alya Rose',
        anonymous: false,
        badge: 'moderator',
        role: moderator ? 'Moderator' : 'member',
      );
      final opened = <String>[];
      late HubCatalog catalog;
      await _screen(
        tester,
        Builder(
          builder: (context) {
            final l = AppLocalizations.of(context);
            catalog = buildHubCatalog(
              l,
              member: true,
              moderator: canModerateNova(profile),
              subscription: false,
              mobile: true,
              emailVerified: true,
              developer: false,
              language: l.localeName,
              version: '',
              emoji: '',
              displayName: profile.displayName,
              handle: '@${profile.username}',
              flag: (_) => false,
              number: (_) => 1024,
              locked: false,
              syncing: false,
            );
            return NChatMemberAccount(
              uid: _owner,
              profile: profile,
              displayName: profile.displayName,
              presence: NChatPresence.online,
              onPresence: (_) {},
              onOpen: (entry) => opened.add(entry.id),
              catalog: catalog,
              standingRepository: StandingRepository.member(_owner),
            );
          },
        ),
      );
      final l = lookupAppLocalizations(const Locale('en'));
      final link = find.text(l.modLabel('center'));
      expect(
        catalog.resolve(Uri.parse('https://n.chat/settings/moderation'))?.id,
        moderator ? 'moderation' : null,
      );
      expect(link, moderator ? findsOneWidget : findsNothing);
      if (moderator) {
        await _tap(tester, link);
        expect(opened, ['moderation']);
        await captureNova(tester, 'moderator-account');
      }
    });
  }

  testWidgets(
    'chat violation confirms exact source and retries one immutable action',
    (tester) async {
      final requests = <ModRow>[];
      final pending = Completer<ModRow>();
      await _screen(
        tester,
        _launcher((fields) async {
          requests.add(fields);
          if (requests.length == 1) throw TimeoutException('offline');
          return pending.future;
        }),
      );
      final l = lookupAppLocalizations(const Locale('en'));
      await _tap(tester, find.text('Open'));
      expect(find.text(l.modLabel('resetName')), findsNothing);
      await captureNova(tester, 'moderator-chat-tools');
      await _tap(tester, find.text(l.modLabel('sendStanding')));
      await tester.enterText(
        find.byKey(const ValueKey('standing.reason')),
        '  repeated ads  ',
      );
      for (final value in ['spam', 'high', '360', 'images', 'voice']) {
        await _tap(tester, _key(value));
      }
      await tester.enterText(_key('evidence'), 'Prior incident 42');
      await _tap(tester, _key('review'));
      expect(requests, isEmpty);
      expect(find.text(_preview), findsOneWidget);
      expect(find.text('repeated ads'), findsOneWidget);
      await captureNova(tester, 'moderator-chat-review');
      await _tap(tester, _key('confirm'));
      final request = requests.single;
      expect(request['requestId'], matches(RegExp(r'^[a-f0-9]{32}$')));
      expect(request, {
        'owner': _owner,
        'targetUid': _target,
        'action': 'moderate',
        'operation': 'violation',
        'reason': 'repeated ads',
        'category': 'spam',
        'severity': 'high',
        'durationMinutes': 360,
        'evidence': 'Prior incident 42',
        'features': ['images', 'voice'],
        'roomId': 'room_01',
        'messageId': 'msg_01',
        'requestId': request['requestId'],
      });
      await tester.ensureVisible(_key('confirm'));
      await tester.pumpAndSettle();
      await tester.tap(_key('confirm'));
      await tester.tap(_key('confirm'), warnIfMissed: false);
      await tester.pump();
      expect(requests, [request, request]);
      pending.complete({'id': 'case-42'});
      await tester.pumpAndSettle();
      expect(find.text('Open'), findsOneWidget);
      await tester.pump(const Duration(seconds: 6));
      await tester.pumpAndSettle();
    },
  );

  for (final media in [false, true]) {
    testWidgets('restriction limits only selected features: media=$media', (
      tester,
    ) async {
      final requests = <ModRow>[];
      await _screen(
        tester,
        _launcher((fields) async {
          requests.add(fields);
          return {'id': 'case-31'};
        }, chat: media),
      );
      final l = lookupAppLocalizations(const Locale('en'));
      await _tap(tester, find.text('Open'));
      await _tap(
        tester,
        find.text(l.modLabel(media ? 'restrictMedia' : 'restriction')),
      );
      await tester.enterText(
        find.byKey(const ValueKey('standing.reason')),
        'Spam',
      );
      await _tap(tester, _key('4320'));
      if (!media) {
        await _tap(tester, _key('review'));
        expect(_key('confirm'), findsNothing);
        expect(requests, isEmpty);
        await _tap(tester, _key('calls'));
        await _tap(tester, _key('board'));
        await _tap(tester, _key('calls'));
      }
      await _tap(tester, _key('review'));
      expect(requests, isEmpty);
      await _tap(tester, _key('confirm'));
      expect(requests.single['operation'], 'restriction');
      expect(requests.single['durationMinutes'], 4320);
      expect(
        requests.single['features'],
        media ? ['images', 'stickers', 'voice'] : ['board'],
      );
      expect(requests.single.containsKey('messageId'), media);
      await tester.pump(const Duration(seconds: 6));
      await tester.pumpAndSettle();
    });
  }

  testWidgets(
    'profile Board picker selects a later post without attaching chat data',
    (tester) async {
      final requests = <ModRow>[];
      await _screen(
        tester,
        _launcher((fields) async {
          requests.add(fields);
          if (fields['action'] == 'posts') {
            final first = fields['cursor'] == null;
            return {
              'rows': [
                <String, dynamic>{
                  'id': first ? 'p1' : 'p2',
                  'text': first ? 'Older' : 'Selected',
                },
              ],
              'next': first ? 'cursor-2' : null,
            };
          }
          return {'id': 'case-12'};
        }, chat: false),
        language: 'id',
      );
      final l = lookupAppLocalizations(const Locale('id'));
      await _tap(tester, find.text('Open'));
      expect(find.text(l.modLabel('removeMember')), findsNothing);
      await captureNova(tester, 'moderator-profile-id');
      await _tap(tester, find.text(l.modLabel('removePost')));
      await _tap(tester, find.text('Berikutnya'));
      expect(requests.last['cursor'], 'cursor-2');
      await _tap(tester, find.text('Selected'));
      await _tap(tester, _key('review'));
      expect(find.text(l.ncStandingTextLimit), findsOneWidget);
      await tester.enterText(
        find.byKey(const ValueKey('standing.reason')),
        'Spam',
      );
      await _tap(tester, _key('review'));
      expect(find.text('Selected'), findsOneWidget);
      expect(requests, hasLength(2));
      await _tap(tester, _key('confirm'));
      expect(requests.last, {
        'owner': _owner,
        'targetUid': _target,
        'action': 'moderate',
        'operation': 'removePost',
        'postId': 'p2',
        'reason': 'Spam',
        'requestId': requests.last['requestId'],
      });
      await tester.pump(const Duration(seconds: 6));
      await tester.pumpAndSettle();
    },
  );
}
