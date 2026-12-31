import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart' show FirebaseAuthException;
import 'package:flutter_test/flutter_test.dart';
import 'package:kumaanime/core/auth/models/app_user.dart';
import 'package:kumaanime/core/auth/models/user_role.dart';
import 'package:kumaanime/core/auth/providers/auth_provider.dart';
import 'package:kumaanime/core/auth/repositories/auth_repository.dart';
import 'package:kumaanime/core/auth/services/google_identity.dart';

AppUser _user(String uid, {bool guest = false, bool staff = false}) => AppUser(
  uid: uid,
  anonymous: guest,
  nickname: uid,
  role: guest ? UserRole.guest : (staff ? UserRole.admin : UserRole.member),
  rawRole: guest ? 'guest' : (staff ? 'admin' : 'member'),
  permissions: staff ? const ['moderate'] : const [],
  badges: const [],
  createdAt: DateTime(2024),
  updatedAt: DateTime(2024),
);

class _Repository implements AuthRepository {
  final identities = StreamController<AppUser?>.broadcast(sync: true);
  final profiles = StreamController<AppUser?>.broadcast(sync: true);
  final reload = Completer<AppUser?>();
  Completer<void>? login;
  Completer<void>? guest;
  int guestAttempts = 0;
  int loginAttempts = 0;
  Exception? guestError;
  Exception? error;

  @override
  AppUser? session;

  @override
  Stream<AppUser?> get sessions => identities.stream;

  void switchTo(AppUser? value) {
    session = value;
    identities.add(value);
  }

  @override
  Stream<AppUser?> watchProfile(String uid) => profiles.stream;

  @override
  Future<AppUser?> loadProfile(String uid) => reload.future;

  @override
  Future<void> signInAnonymously() async {
    guestAttempts++;
    if (guest != null) await guest!.future;
    if (guestError != null) throw guestError!;
    switchTo(_user('visitor', guest: true));
  }

  @override
  Future<void> registerWithEmailPassword(
    String email,
    String password,
    String nickname, {
    String? username,
  }) async {
    if (error != null) throw error!;
    switchTo(_user(session!.uid).copyWith(nickname: nickname, username: username));
  }

  @override
  Future<void> signInWithEmailPassword(String identifier, String password) async {
    loginAttempts++;
    if (login != null) await login!.future;
    if (error != null) throw error!;
    // Firebase may complete the method before delivering a stream event.
    session = _user('member');
  }

  @override
  Future<GoogleOutcome> signInWithGoogle({bool switching = false}) async {
    loginAttempts++;
    if (error != null) throw error!;
    if (!switching) return (step: GoogleStep.cancelled, email: null);
    session = _user('returned').copyWith(provider: 'google.com');
    return (step: GoogleStep.signedIn, email: null);
  }

  @override
  Future<void> sendPasswordReset(String identifier) async {
    if (error != null) throw error!;
  }

  @override
  Future<void> signOut() async {
    if (error != null) throw error!;
    switchTo(null);
  }
}

void main() {
  late _Repository repo;
  late AuthProvider auth;

  setUp(() {
    repo = _Repository();
    auth = AuthProvider(repo);
  });

  tearDown(() async {
    if (repo.identities.hasListener) auth.dispose();
    await repo.identities.close();
    await repo.profiles.close();
  });

  Future<void> restore([AppUser? identity]) {
    final pending = auth.initialize();
    repo.switchTo(identity);
    return pending;
  }

  test('cancelled Google picker and network failure leave the same guest able to switch accounts', () async {
    await restore(_user('saved', guest: true));
    expect((await auth.signInWithGoogle())?.step, GoogleStep.cancelled);
    expect(auth.user?.uid, 'saved');
    expect(auth.isBusy, isFalse);
    expect(auth.errorCode, isNull);
    repo.error = FirebaseAuthException(code: 'network-request-failed');
    expect(await auth.signInWithGoogle(), isNull);
    expect(auth.isAnonymous, isTrue);
    expect(auth.isBusy, isFalse);
    repo.error = null;
    expect((await auth.signInWithGoogle(switching: true))?.step, GoogleStep.signedIn);
    expect(auth.user?.uid, 'returned');
    expect(auth.user?.provider, 'google.com');
    expect(auth.errorCode, isNull);
  });

  test('concurrent restores wait for the same persisted identity', () async {
    final first = auth.initialize();
    final second = auth.initialize();
    expect(auth.isRestoring, isTrue);
    expect(repo.guestAttempts, 0);
    repo.switchTo(_user('saved'));
    await Future.wait([first, second]);
    expect(auth.isInitialized, isTrue);
    expect(auth.user?.uid, 'saved');
    expect(auth.isLoggedIn, isTrue);
    expect(repo.guestAttempts, 0);
  });

  test('concurrent initialization with no credentials creates only one guest', () async {
    final first = restore();
    await Future.wait([first, auth.initialize()]);
    await auth.initialize();
    expect(repo.guestAttempts, 1);
    expect(auth.user?.uid, 'visitor');
    expect(auth.isAnonymous, isTrue);
  });

  test('a persisted guest is not replaced', () async {
    await restore(_user('old-guest', guest: true));
    expect(auth.user?.uid, 'old-guest');
    expect(repo.guestAttempts, 0);
  });

  test('stream failure preserves cached credentials instead of replacing them', () async {
    final pending = auth.initialize();
    repo.session = _user('cached');
    repo.identities.addError(Exception('unavailable'));
    await pending;
    expect(auth.user?.uid, 'cached');
    expect(repo.guestAttempts, 0);
  });

  testWidgets('slow guest authentication leaves local navigation usable and accepts late credentials', (tester) async {
    // Create the session stream and its completers in the widget clock's zone.
    final slow = _Repository()..guest = Completer<void>();
    final local = AuthProvider(slow);
    addTearDown(() async {
      local.dispose();
      await slow.identities.close();
      await slow.profiles.close();
    });
    final pending = local.initialize();
    slow.switchTo(null);
    await tester.pump();
    expect(slow.guestAttempts, 1);
    await tester.pump(const Duration(seconds: 5));
    expect(local.isRestoring, isFalse);
    expect(local.isLoggedIn, isFalse);
    expect(local.user, isNull);
    final retry = local.retryGuest();
    expect(slow.guestAttempts, 1);
    slow.guest!.complete();
    await tester.pump();
    await Future.wait([pending, retry]);
    expect(local.user?.uid, 'visitor');
    expect(slow.guestAttempts, 1);
  });

  test('offline startup is a local guest and can later accept a session', () async {
    repo.guestError = Exception('offline');
    await restore();
    expect(auth.isRestoring, isFalse);
    expect(auth.isAnonymous, isTrue);
    expect(auth.user, isNull);
    repo.switchTo(_user('online'));
    expect(auth.user?.uid, 'online');
  });

  test('stale profiles and late reloads cannot grant a different account access', () async {
    await restore(_user('one'));
    repo.profiles.add(_user('one', staff: true));
    expect(auth.permissions, ['moderate']);
    final pending = auth.reloadProfile();
    repo.switchTo(_user('two'));
    expect(auth.permissions, isEmpty);
    repo.profiles.add(_user('one', staff: true));
    repo.reload.complete(_user('one', staff: true));
    await pending;
    expect(auth.user?.uid, 'two');
    expect(auth.role, UserRole.member);
    expect(auth.permissions, isEmpty);
  });

  test('reload accepts the current member and rejects an older identity epoch', () async {
    await restore(_user('one'));
    final pending = auth.reloadProfile();
    repo.switchTo(_user('two'));
    repo.switchTo(_user('one'));
    repo.reload.complete(_user('one', staff: true));
    await pending;
    expect(auth.permissions, isEmpty);
    await auth.reloadProfile();
    expect(auth.permissions, ['moderate']);
    repo.profiles.add(null);
    expect(auth.permissions, isEmpty);
    expect(auth.isLoggedIn, isTrue);
  });

  test('an external sign-out drops roles and coalesces guest requests', () async {
    await restore(_user('one'));
    repo.profiles.add(_user('one', staff: true));
    repo.guest = Completer<void>();
    repo.switchTo(null);
    repo.switchTo(null);
    expect(auth.permissions, isEmpty);
    expect(auth.user, isNull);
    expect(repo.guestAttempts, 1);
    repo.guest!.complete();
    await repo.identities.stream.first;
    expect(auth.user?.uid, 'visitor');
  });

  test('a live revocation supersedes an earlier reload for the same uid', () async {
    await restore(_user('one'));
    final pending = auth.reloadProfile();
    repo.profiles.add(_user('one'));
    repo.reload.complete(_user('one', staff: true));
    await pending;
    expect(auth.permissions, isEmpty);
    repo.profiles.add(_user('one', staff: true));
    repo.profiles.addError(Exception('denied'));
    expect(auth.role, UserRole.member);
    expect(auth.permissions, isEmpty);
  });

  test('same-uid upgrade rejects guest profile and stale guest stream events', () async {
    await restore();
    final guest = auth.user!;
    final pending = auth.reloadProfile();
    expect(await auth.registerWithEmailPassword(
      'a@b.com', 'long-password', 'Test', username: 'tester',
    ), isTrue);
    repo.identities.add(guest);
    repo.profiles.add(guest);
    repo.reload.complete(guest);
    await pending;
    expect(auth.user?.uid, guest.uid);
    expect(auth.isAnonymous, isFalse);
    expect(auth.role, UserRole.member);
    repo.profiles.add(_user(guest.uid, staff: true));
    expect(auth.role, UserRole.admin);
    repo.switchTo(guest);
    repo.profiles.add(_user(guest.uid, staff: true));
    expect(auth.role, UserRole.guest);
    expect(auth.permissions, isEmpty);
  });

  test('user action waits for restore and excludes concurrent requests', () async {
    final pending = auth.initialize();
    repo.login = Completer<void>();
    final result = auth.signInWithEmailPassword('tester', 'pw');
    expect(auth.isBusy, isTrue);
    expect(await auth.signInWithEmailPassword('another', 'pw'), isFalse);
    expect(repo.loginAttempts, 0);
    repo.switchTo(_user('saved', guest: true));
    await pending;
    repo.login!.complete();
    expect(await result, isTrue);
    expect(repo.loginAttempts, 1);
    expect(auth.user?.uid, 'member');
    expect(auth.isBusy, isFalse);
    expect(auth.errorCode, isNull);
  });

  test('credential and reset failures leave the original identity usable', () async {
    await restore();
    repo.error = FirebaseAuthException(code: 'wrong-password');
    expect(await auth.signInWithEmailPassword('a@b.com', 'bad'), isFalse);
    expect(auth.errorCode, 'wrong-password');
    expect(auth.isBusy, isFalse);
    auth.clearError();
    expect(auth.errorCode, isNull);
    repo.error = FirebaseAuthException(code: 'username-already-in-use');
    expect(await auth.registerWithEmailPassword('a@b.com', 'pw', 'Name'), isFalse);
    expect(auth.errorCode, 'username-already-in-use');
    repo.error = FirebaseAuthException(code: 'email-already-in-use');
    expect(await auth.registerWithEmailPassword('a@b.com', 'pw', 'Name'), isFalse);
    expect(auth.errorCode, 'email-already-in-use');
    repo.error = Exception('unexpected');
    expect(await auth.sendPasswordReset('tester'), isFalse);
    expect(auth.errorCode, 'unknown');
    repo.error = FirebaseAuthException(code: 'too-many-requests');
    expect(await auth.sendPasswordReset('tester'), isFalse);
    expect(auth.errorCode, 'too-many-requests');
    repo.error = null;
    expect(await auth.sendPasswordReset('tester'), isTrue);
    expect(auth.errorCode, isNull);
    expect(auth.user?.uid, 'visitor');
  });

  test('logout revokes roles before anonymous reauthentication finishes', () async {
    await restore(_user('one'));
    repo.profiles.add(_user('one', staff: true));
    repo.guest = Completer<void>();
    final pending = auth.logout();
    expect(auth.permissions, isEmpty);
    expect(auth.isAnonymous, isTrue);
    repo.guest!.complete();
    await pending;
    expect(repo.guestAttempts, 1);
    expect(auth.user?.uid, 'visitor');
    expect(auth.role, UserRole.guest);
  });

  test('failed logout stays signed in; failed guest creation stays signed out', () async {
    await restore(_user('one'));
    repo.error = FirebaseAuthException(code: 'network-request-failed');
    await expectLater(auth.logout(), throwsA(isA<FirebaseAuthException>()));
    expect(auth.user?.uid, 'one');
    expect(repo.guestAttempts, 0);
    repo.error = null;
    repo.guestError = Exception('offline');
    await auth.logout();
    expect(auth.user, isNull);
    expect(auth.isAnonymous, isTrue);
    expect(auth.isBusy, isFalse);
  });

  test('disposing before restore completes does not start a guest session', () async {
    final pending = auth.initialize();
    auth.dispose();
    await pending;
    expect(repo.identities.hasListener, isFalse);
    expect(repo.guestAttempts, 0);
  });

  test('disposing cancels both listeners and ignores late completions', () async {
    await restore(_user('old'));
    repo.login = Completer<void>();
    final result = auth.signInWithEmailPassword('tester', 'pw');
    final profile = auth.reloadProfile();
    auth.dispose();
    repo.login!.complete();
    repo.reload.complete(_user('old', staff: true));
    expect(await result, isFalse);
    await profile;
    expect(repo.identities.hasListener, isFalse);
    expect(repo.profiles.hasListener, isFalse);
    expect(auth.user?.uid, 'old');
    expect(auth.permissions, isEmpty);
  });
}
