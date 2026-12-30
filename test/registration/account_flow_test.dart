import 'dart:async';
import 'dart:typed_data';

import 'package:firebase_auth/firebase_auth.dart' show FirebaseAuthException;
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:kumaanime/core/app/runtimeDatas.dart';
import 'package:kumaanime/core/commons/enums/hiveEnums.dart';
import 'package:kumaanime/core/data/types.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/registration/account.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/l10n/generated/app_localizations_en.dart';
import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/auth/models/app_user.dart';
import 'package:kumaanime/core/auth/models/user_role.dart';
import 'package:kumaanime/core/auth/providers/auth_provider.dart';
import 'package:kumaanime/core/auth/repositories/auth_repository.dart';
import 'package:kumaanime/features/registration/checkpoint.dart';
import 'package:kumaanime/features/registration/controller.dart';
import 'package:kumaanime/features/registration/verification.dart';

AppUser guest(String uid) => AppUser(
  uid: uid,
  anonymous: true,
  nickname: 'Viewer',
  role: UserRole.guest,
  badges: const [],
  createdAt: DateTime(2025),
  updatedAt: DateTime(2025),
);

class _Session extends Fake implements AuthRepository {
  _Session(this.events);
  final List<String> events;
  final stream = StreamController<AppUser?>.broadcast(sync: true);
  int guestRequests = 0;
  bool online = true;
  String? taken;
  @override
  AppUser? session = guest('visitor');
  @override
  Stream<AppUser?> get sessions => stream.stream;
  @override
  Stream<AppUser?> watchProfile(String uid) => const Stream.empty();

  void switchTo(AppUser? identity) {
    session = identity;
    stream.add(identity);
  }

  @override
  Future<void> signInAnonymously() async {
    guestRequests++;
    if (!online) throw FirebaseAuthException(code: 'network-request-failed');
    switchTo(guest('connected'));
  }

  @override
  Future<void> registerWithEmailPassword(
    String email,
    String password,
    String nickname, {
    String? username,
  }) async {
    if (username == taken)
      throw FirebaseAuthException(code: 'username-already-in-use');
    if (session!.anonymous != true)
      fail('registration retried after Firebase link');
    events.add('link:${session!.uid}:$username');
    switchTo(
      session!.copyWith(
        email: email,
        nickname: nickname,
        username: username,
        anonymous: false,
        role: UserRole.member,
      ),
    );
  }
}

class _Verification extends Fake implements RegistrationVerification {
  _Verification(this.events);
  final List<String> events;
  String? proof;
  RegistrationFailure? confirmFailure;
  bool existing = false;
  Completer<void>? pending;
  int requests = 0;
  @override
  Future<int> send(String email) async {
    requests++;
    await pending?.future;
    return 60;
  }

  @override
  Future<bool> proven(String email) async => proof == email;

  @override
  Future<void> verify(String email, String code) async {
    if (code != '246810') throw const RegistrationFailure('invalid-code');
    if (existing) throw const RegistrationFailure('email-already-in-use');
    events.add('verify:$email');
    proof = email;
  }

  @override
  Future<void> confirm(String email) async {
    if (confirmFailure case final failure?) throw failure;
    if (email != proof)
      throw const RegistrationFailure('verification-required');
    events.add('confirm:$email');
  }
}

class _Store extends Fake implements RegistrationCheckpoints {
  _Store(this.events);
  final List<String> events;
  final saved = <String, EmailChallenge>{};
  @override
  Future<EmailChallenge?> challenge(String uid) async => saved[uid];
  @override
  Future<void> saveChallenge(String uid, EmailChallenge value) async {
    saved[uid] = value;
  }

  @override
  Future<void> clearChallenge(String uid) async {
    saved.remove(uid);
  }

  @override
  Future<void> prepareLink(String uid, String handle) async {
    events.add('pending:$uid:$handle');
  }

  @override
  Future<void> finishLink(String uid) async {
    events.add('profile:$uid');
    await clearChallenge(uid);
  }
}

void main() {
  const mail = 'reader@example.org';
  late List<String> events;
  late _Session repo;
  late AuthProvider auth;
  late _Store store;
  late _Verification server;
  late RegistrationController flow;

  RegistrationController open({String? linkedUid}) => RegistrationController(
    auth: auth,
    verification: server,
    checkpoints: store,
    linkedUid: linkedUid,
    onComplete: () => events.add('complete'),
    onExisting: (email) => events.add('login:$email'),
  );

  Future<void> initialize() async {
    final restored = auth.initialize();
    repo.switchTo(repo.session);
    await restored;
    flow = open();
  }

  testWidgets(
    'mailbox proof, password and name are separate steps, and a failed confirmation retries in place',
    (tester) async {
      // The session stream and its initial restoration future are created in setUp.
      await tester.runAsync(initialize);
      final l = AppLocalizationsEn();
      currentUserSettings = SettingsModal.fromMap({'reduceMotion': true});
      appTheme = AppColors.light;
      server.confirmFailure = const RegistrationFailure('network');
      final linked = ValueNotifier(false);
      addTearDown(linked.dispose);
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.build(appTheme),
          locale: const Locale('en'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: const [
            AppLocalizations.delegate,
            ...GlobalMaterialLocalizations.delegates,
          ],
          home: ValueListenableBuilder(
            valueListenable: linked,
            builder: (_, done, _) => done
                ? Text(l.ncProfile)
                : RegistrationAccount(
                    auth: auth,
                    verification: server,
                    checkpoints: store,
                    onBack: () => fail('unexpected exit'),
                    onLogin: (_) => fail('unexpected login'),
                    onExisting: (_) => fail('unexpected existing account'),
                    onComplete: () => linked.value = true,
                    isTaken: (_, _) async => false,
                  ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      Future<void> tap(String label) async {
        final text = find.text(label);
        await tester.ensureVisible(text);
        await tester.tap(text);
        await tester.pumpAndSettle();
      }

      await tester.enterText(find.byType(TextField), mail);
      await tester.pump();
      await tap(l.nrSendCode);
      await tester.enterText(find.byType(TextField), '000000');
      await tester.pumpAndSettle();
      expect(find.text(l.nrInvalidCode), findsOneWidget);
      await tester.enterText(find.byType(TextField), '246810');
      await tester.pumpAndSettle();
      expect(find.text(l.nrVerified), findsOneWidget);
      expect(find.text(l.loginDisplayNameLabel), findsNothing);
      await tester.enterText(
        find.byType(TextField).first,
        'example-passphrase',
      );
      await tester.enterText(find.byType(TextField).last, 'example-passphrase');
      await tester.pump();
      await tap(l.cbContinue);
      expect(find.text(l.loginPasswordLabel), findsNothing);
      await tester.enterText(find.byType(TextField).first, 'Ayu');
      await tester.enterText(find.byType(TextField).last, 'ayu_reads');
      await tester.pump(const Duration(milliseconds: 460));
      await tester.pumpAndSettle();
      await tap(l.registerSubmit);
      expect(find.text(l.loginErrorNetwork), findsOneWidget);
      expect(find.byType(TextField), findsNothing);
      server.confirmFailure = null;
      await tap(l.retry);
      expect(find.text(l.ncProfile), findsOneWidget);
      expect(events.where((event) => event.startsWith('link:')), [
        'link:visitor:ayu_reads',
      ]);
      await tester.pumpWidget(const SizedBox.shrink());
    },
    timeout: const Timeout(Duration(seconds: 20)),
  );

  Future<void> verified() async {
    await flow.send(' Reader@EXAMPLE.org ');
    await flow.verify('246810');
    flow.setPassword();
  }

  Future<void> register([String username = 'Ayu_7']) => flow.register(
    password: 'example-passphrase',
    name: ' Ayu ',
    username: username,
  );

  setUp(() async {
    final misc = await Hive.openBox(HiveBox.misc.boxName, bytes: Uint8List(0));
    addTearDown(misc.close);
    events = [];
    repo = _Session(events);
    auth = AuthProvider(repo);
    store = _Store(events);
    server = _Verification(events);
  });
  tearDown(() async {
    flow.dispose();
    auth.dispose();
    await repo.stream.close();
  });

  test('new signup rejects bad codes and links the verified original UID exactly once', () async {
    await initialize();
    await flow.send(' Reader@EXAMPLE.org ');
    await flow.verify('000000');
    expect(flow.error, 'invalid-code');
    expect(flow.step, AccountStep.code);
    await register();
    expect(auth.isAnonymous, isTrue);
    expect(events, isEmpty);
    await flow.verify('246810');
    flow.setPassword();
    await Future.wait([register(), register()]);
    expect(auth.user?.uid, 'visitor');
    expect(auth.user?.username, 'ayu_7');
    expect(auth.isLoggedIn, isTrue);
    expect(events, [
      'verify:$mail',
      'pending:visitor:ayu_7',
      'link:visitor:ayu_7',
      'confirm:$mail',
      'profile:visitor',
      'complete',
    ]);
    expect(store.saved, isEmpty);
  });

  test('an existing address is disclosed only after mailbox proof and never signed in automatically', () async {
    await initialize();
    server.existing = true;
    await flow.send(mail);
    await flow.verify('000000');
    expect(events, isEmpty);
    await flow.verify('246810');
    expect(events, ['login:$mail']);
    expect(auth.isAnonymous, isTrue);
    expect(store.saved, isEmpty);
  });

  test('web verification advances only the pending mailbox and never skips password entry', () async {
    await initialize();
    await flow.send(mail);
    server.proof = 'other@example.org';
    await flow.refreshVerification();
    expect(flow.step, AccountStep.code);
    server.proof = mail;
    await flow.refreshVerification();
    expect(flow.step, AccountStep.password);
    expect(auth.isAnonymous, isTrue);
    expect(events, isEmpty);
    expect(flow.busy, isFalse);
  });

  test('a username lost between debounce and commit leaves the guest and proof usable', () async {
    await initialize();
    await verified();
    repo.taken = 'ayu_7';
    await register();
    expect(flow.rejectedHandle, 'ayu_7');
    expect(flow.step, AccountStep.identity);
    expect(auth.isAnonymous, isTrue);
    await register('ayu_reads');
    expect(auth.user?.username, 'ayu_reads');
    expect(events.where((event) => event.startsWith('link:')), [
      'link:visitor:ayu_reads',
    ]);
  });

  test('an interrupted pre-link flow restores the latest still valid server step for this guest only', () async {
    await initialize();
    await flow.send(mail);
    final deadline = flow.resendAt;
    flow.dispose();
    flow = open();
    await flow.resume();
    expect(flow.step, AccountStep.code);
    expect(flow.resendAt, deadline);
    await flow.send(mail);
    expect(server.requests, 1);
    await flow.verify('246810');
    flow.dispose();
    flow = open();
    await flow.resume();
    expect(flow.step, AccountStep.password);
    flow.setPassword();
    server.proof = null;
    await register();
    expect(flow.step, AccountStep.code);
    expect(flow.error, 'expired');
    expect(auth.isAnonymous, isTrue);
    flow.dispose();
    repo.switchTo(guest('another'));
    flow = open();
    await flow.resume();
    expect(flow.step, AccountStep.email);
    expect(flow.email, isEmpty);
  });

  test('confirm failure, process exit, expired proof and resend never register a second user', () async {
    await initialize();
    await verified();
    server.confirmFailure = const RegistrationFailure('network');
    await register();
    expect(auth.isLoggedIn, isTrue);
    expect(flow.step, AccountStep.linked);
    expect(flow.error, 'network');
    flow.dispose();
    server.confirmFailure = null;
    server.proof = null;
    store.saved.clear();
    flow = open(linkedUid: 'visitor');
    await flow.resume();
    expect(flow.step, AccountStep.code);
    await flow.send('wrong@example.org');
    expect(flow.error, 'account-changed');
    expect(server.requests, 1);
    await flow.send(mail);
    await flow.verify('246810');
    expect(events.where((event) => event.startsWith('link:')), [
      'link:visitor:ayu_7',
    ]);
    expect(events.last, 'complete');
    expect(auth.user?.uid, 'visitor');
  });

  test(
    'an OTP response cannot reopen the previous identity after a UID change',
    () async {
      await initialize();
      final pending = server.pending = Completer<void>();
      final request = flow.send(mail);
      repo.switchTo(guest('another'));
      pending.complete();
      await request;
      expect(flow.error, 'account-changed');
      expect(store.saved, isEmpty);
      expect(events, isEmpty);
    },
  );

  test('offline startup retries guest creation once and never replaces a restored account', () async {
    repo.session = null;
    repo.online = false;
    await initialize();
    expect(auth.user, isNull);
    await flow.send(mail);
    expect(flow.error, 'network');
    expect(server.requests, 0);
    repo.online = true;
    await Future.wait([flow.send(mail), auth.retryGuest()]);
    expect(flow.step, AccountStep.code);
    expect(store.saved.keys, ['connected']);
    expect(repo.guestRequests, 3);
    await auth.retryGuest();
    expect(repo.guestRequests, 3);
    repo.switchTo(
      guest('member').copyWith(anonymous: false, role: UserRole.member),
    );
    await auth.retryGuest();
    expect(auth.user?.uid, 'member');
    expect(repo.guestRequests, 3);
  });
}
