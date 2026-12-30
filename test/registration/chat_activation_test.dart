import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:kumaanime/core/app/runtimeDatas.dart';
import 'package:kumaanime/core/data/types.dart';
import 'package:kumaanime/core/social/userProfile.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/chat/inbox.dart';
import 'package:kumaanime/features/registration/access.dart';
import 'package:kumaanime/features/registration/checkpoint.dart';
import 'package:kumaanime/features/registration/components.dart';
import 'package:kumaanime/features/registration/privacy_setup.dart';
import 'package:kumaanime/features/registration/verification.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/l10n/generated/app_localizations_en.dart';
import 'package:kumaanime/ui/android/pages/messages/androidMessagesPage.dart';
import 'package:kumaanime/ui/android/pages/messages/androidNChatOnboarding.dart';
import 'package:kumaanime/ui/android/pages/messages/androidPolicyPage.dart';
import 'package:material_ui/material_ui.dart';

class _Access extends ChatRegistrationAccess {
  _Access(this.data);
  final Map<String, dynamic> data;
  bool permission = true;
  bool failSave = false;
  final completed = <String>[];
  final commits = <RegistrationStage>[];
  final changes = StreamController<String?>.broadcast(sync: true);
  final prepared = <String>[];
  @override
  String? uid = 'member-a';
  @override
  bool get supported => true;
  @override
  Stream<String?> get sessions => changes.stream;
  @override
  Stream<String> get completions => const Stream.empty();
  @override
  UserProfile get profile => UserProfile.fromMap(data);
  @override
  Future<RegistrationStatus> status(String owner) async =>
      RegistrationStatus.fromProfile(data);
  @override
  Future<bool> allowed(String owner) async => permission;
  @override
  Future<bool> accepted() async => data['chatPolicyVersion'] == 2;
  @override
  Future<void> prepare(String owner) async => prepared.add(owner);
  @override
  void ready(String owner, RegistrationStatus profile) => completed.add(owner);
  @override
  Future<void> advance(String owner, RegistrationStage stage) async {
    if (failSave) throw const RegistrationFailure('network');
    commits.add(stage);
    data['nchatSetup'] = stage.name;
  }

  @override
  void reset() {
    permission = true;
  }
}

void main() {
  final l = AppLocalizationsEn();
  late _Access gate;
  setUp(() {
    currentUserSettings = SettingsModal.fromMap({'reduceMotion': true});
    appTheme = AppColors.dark;
    gate = _Access({
      'uid': 'member-a',
      'nickname': 'Ayu',
      'username': 'ayu_reads',
      'bio': 'One more page',
      'anonymous': false,
    });
  });
  tearDown(() async {
    await gate.changes.close();
  });

  Future<void> show(WidgetTester tester, {Widget? child}) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(375, 720);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.build(appTheme),
        locale: const Locale('en'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: const [
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        home: Scaffold(body: child ?? AndroidMessagesPage(access: gate)),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, String text) async {
    final target = find.text(text);
    await tester.ensureVisible(target);
    await tester.tap(target);
    await tester.pumpAndSettle();
  }

  test('a handle alone is not completion and incomplete markers override accepted legacy policies', () async {
    Future<ChatDestination> state() =>
        gate.evaluate('member-a', welcomed: true, active: () => true);
    expect((await state()).entry, ChatEntry.policy);
    gate.data['chatPolicyVersion'] = 2;
    for (final step in RegistrationStage.values) {
      gate.data['nchatSetup'] = step.name;
      if (step == RegistrationStage.linking) {
        expect((await state()).entry, ChatEntry.linking);
      } else if (step == RegistrationStage.complete) {
        expect((await state()).entry, ChatEntry.ready);
      } else {
        expect(await state(), (entry: ChatEntry.onboarding, stage: step));
      }
    }
    expect(gate.completed, ['member-a']);
    gate.data.remove('nchatSetup');
    gate.permission = false;
    expect((await state()).entry, ChatEntry.locked);
    gate.permission = true;
    expect((await state()).entry, ChatEntry.ready);
    gate.data.remove('username');
    expect(await state(), (
      entry: ChatEntry.onboarding,
      stage: RegistrationStage.profile,
    ));
    expect(gate.commits, [RegistrationStage.profile]);
    gate.data['username'] = 'ayu_new';
    expect((await state()).entry, ChatEntry.onboarding);
  });

  testWidgets(
    'Nova members activate the same identity without a new login and reach the policy gate',
    (tester) async {
      await show(tester);
      expect(find.byType(NChatWelcome), findsOneWidget);
      expect(find.text(l.nrExisting), findsNothing);
      await tap(tester, l.nrWelcomeBack('Ayu'));
      expect(find.byType(AndroidPolicyPage), findsOneWidget);
      tester.view.physicalSize = const Size(320, 640);
      await tester.pumpAndSettle();
      final agreement = find.byType(CheckboxListTile);
      expect(find.text(l.chatpScrollHint), findsOneWidget);
      expect(tester.widget<CheckboxListTile>(agreement).onChanged, isNull);
      await tester.scrollUntilVisible(
        find.text(l.chatpEnd),
        300,
        scrollable: find.descendant(
          of: find.byType(AndroidPolicyPage),
          matching: find.byType(Scrollable),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text(l.chatpScrollHint), findsNothing);
      await tester.tap(agreement);
      await tester.pumpAndSettle();
      expect(tester.widget<CheckboxListTile>(agreement).value, isTrue);
      expect(gate.completed, isEmpty);
      expect(gate.uid, 'member-a');
    },
  );

  testWidgets(
    'restore checkpoint resumes after interruption, then optional notifications can be skipped',
    (tester) async {
      final restored = <String>[];
      await show(
        tester,
        child: AndroidNChatOnboarding(
          uid: 'member-a',
          initial: RegistrationStage.restore,
          onBack: () => fail('unexpected exit'),
          onComplete: () => gate.completed.add('member-a'),
          advance: gate.advance,
          summary: () => gate.profile,
          restore: (_, uid) async {
            restored.add(uid);
          },
        ),
      );
      await tap(tester, l.nrResume);
      expect(restored, ['member-a']);
      expect(find.byType(NChatPermissionStep), findsOneWidget);
      await tap(tester, l.setupSkip);
      expect(find.text(l.nrReady('Ayu')), findsOneWidget);
      expect(find.text('@ayu_reads'), findsOneWidget);
      expect(find.text('One more page'), findsOneWidget);
      expect(gate.commits.last, RegistrationStage.welcome);
      expect(gate.completed, isEmpty);
    },
  );

  testWidgets(
    'failed synchronization is retriable; only a committed completion opens the real inbox',
    (tester) async {
      gate.data.addAll({'chatPolicyVersion': 2, 'nchatSetup': 'permissions'});
      gate.failSave = true;
      await show(tester);
      await tap(tester, l.setupSkip);
      expect(find.text(l.nrSyncFailed), findsOneWidget);
      expect(find.byType(InboxScreen), findsNothing);
      gate.failSave = false;
      await tap(tester, l.retry);
      expect(find.text(l.nrReady('Ayu')), findsOneWidget);
      expect(gate.prepared, isEmpty);
      gate.failSave = true;
      await tap(tester, l.nrGoToChats);
      expect(find.text(l.nrSaveFailed), findsOneWidget);
      expect(find.byType(InboxScreen), findsNothing);
      gate.failSave = false;
      await tap(tester, l.retry);
      expect(gate.completed, ['member-a']);
      expect(gate.prepared, ['member-a']);
      expect(
        tester.widget<InboxScreen>(find.byType(InboxScreen)).uid,
        'member-a',
      );
      expect(find.byType(AndroidNChatOnboarding), findsNothing);
      gate.uid = null;
      gate.changes.add(null);
      await tester.pumpAndSettle();
      expect(find.byType(InboxScreen), findsNothing);
      expect(find.text(l.nrExisting), findsOneWidget);
      gate.uid = 'member-a';
      gate.changes.add('member-a');
      await tester.pumpAndSettle();
      expect(find.byType(InboxScreen), findsOneWidget);
      expect(gate.commits, [
        RegistrationStage.welcome,
        RegistrationStage.complete,
      ]);
    },
  );
}
