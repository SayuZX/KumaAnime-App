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

import '../nova_capture.dart';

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
  Future<bool> accept(String owner) async {
    if (failSave || owner != uid) return false;
    data['chatPolicyVersion'] = 2;
    data['nchatSetup'] ??= 'profile';
    return true;
  }

  @override
  Future<void> activate(String owner) async {
    await prepare(owner);
    await advance(owner, RegistrationStage.complete);
  }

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
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(loadNovaFonts);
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
        debugShowCheckedModeBanner: false,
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
        gate.evaluate('member-a', active: () => true);
    expect((await state()).entry, ChatEntry.welcome);
    gate.data['chatPolicyVersion'] = 2;
    for (final step in RegistrationStage.values) {
      gate.data['nchatSetup'] = step.name;
      if (step == RegistrationStage.linking) {
        expect((await state()).entry, ChatEntry.linking);
      } else if (step == RegistrationStage.complete ||
          step == RegistrationStage.profile) {
        expect((await state()).entry, ChatEntry.ready);
      } else {
        expect(await state(), (entry: ChatEntry.onboarding, stage: step));
      }
    }
    expect(gate.completed, ['member-a', 'member-a']);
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
    expect(gate.commits, [
      RegistrationStage.complete,
      RegistrationStage.profile,
    ]);
    gate.data['username'] = 'ayu_new';
    expect((await state()).entry, ChatEntry.ready);
  });

  testWidgets(
    'Nova members explicitly agree once inline, recover a failed write and enter their inbox',
    (tester) async {
      await show(tester);
      expect(find.byType(NChatWelcome), findsOneWidget);
      expect(find.text(l.nrExisting), findsNothing);
      expect(find.text(l.aiPrivacy), findsOneWidget);
      expect(find.text(l.aiTerms), findsOneWidget);
      expect(find.text(l.chatpTitle), findsOneWidget);
      expect(
        tester
            .widget<NChatRegistrationButton>(
              find.byType(NChatRegistrationButton),
            )
            .onPressed,
        isNull,
      );
      await captureNova(tester, 'activation-consent');
      await tester.tap(find.byType(CheckboxListTile));
      await tester.pumpAndSettle();
      gate.failSave = true;
      await tap(tester, l.nrWelcomeBack('Ayu'));
      expect(find.text(l.chatpAcceptFailed), findsOneWidget);
      expect(gate.completed, isEmpty);
      gate.failSave = false;
      await tap(tester, l.nrWelcomeBack('Ayu'));
      expect(gate.uid, 'member-a');
      expect(gate.completed, ['member-a']);
      expect(gate.commits, [RegistrationStage.complete]);
      expect(find.byType(InboxScreen), findsOneWidget);
      expect(find.byType(CheckboxListTile), findsNothing);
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
