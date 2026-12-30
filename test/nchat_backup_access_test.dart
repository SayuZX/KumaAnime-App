import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:google_sign_in_platform_interface/google_sign_in_platform_interface.dart';
import 'package:hive/hive.dart';
import 'package:kumaanime/core/commons/enums/hiveEnums.dart';
import 'package:kumaanime/features/nchat/backup/account.dart';
import 'package:kumaanime/features/nchat/backup/archive.dart';
import 'package:kumaanime/features/nchat/backup/chat_data.dart';
import 'package:kumaanime/features/nchat/backup/codec.dart';
import 'package:kumaanime/features/nchat/backup/drive.dart';
import 'package:kumaanime/features/nchat/backup/policy.dart';
import 'package:kumaanime/features/nchat/backup/restore.dart';

class _Google extends GoogleSignInPlatform {
  var id = 'google-a';
  var email = 'a@example.invalid';
  var signOuts = 0;
  var restores = 0;
  var selections = 0;
  final requests = <AuthorizationRequestDetails>[];
  final cleared = <String>[];
  final grants = <String?>[];
  void Function()? onGrant;
  void Function()? onClear;

  AuthenticationResults get result => AuthenticationResults(
    user: GoogleSignInUserData(email: email, id: id),
    authenticationTokens: const AuthenticationTokenData(idToken: null),
  );

  @override
  Future<void> init(InitParameters params) async {}

  @override
  bool supportsAuthenticate() => true;

  @override
  Future<AuthenticationResults> authenticate(AuthenticateParameters params) async {
    selections++;
    return result;
  }

  @override
  Future<AuthenticationResults?> attemptLightweightAuthentication(
    AttemptLightweightAuthenticationParameters params,
  ) async {
    restores++;
    return result;
  }

  @override
  Future<ClientAuthorizationTokenData?> clientAuthorizationTokensForScopes(
    ClientAuthorizationTokensForScopesParameters params,
  ) async {
    requests.add(params.request);
    onGrant?.call();
    final grant = grants.removeAt(0);
    return grant == null ? null : ClientAuthorizationTokenData(accessToken: grant);
  }

  @override
  Future<void> clearAuthorizationToken(ClearAuthorizationTokenParams params) async {
    cleared.add(params.accessToken);
    onClear?.call();
  }

  @override
  Future<void> signOut(SignOutParams params) async {
    signOuts++;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final original = GoogleSignInPlatform.instance;
  final account = BackupAccount('nova-a', 'google-a', 'a@example.invalid');
  late _Google sdk;
  late BackupGoogle google;
  late bool current;
  void guard() {
    if (!current) throw accountChanged;
  }

  BackupDrive drive({BackupGoogle? client, BackupAccount? link}) {
    final result = (client ?? google).drive(
      link ?? account,
      guard: guard,
      check: () async {},
    );
    addTearDown(result.close);
    return result;
  }

  setUp(() async {
    FlutterSecureStorage.setMockInitialValues({});
    current = true;
    sdk = _Google();
    GoogleSignInPlatform.instance = sdk;
    final initialized = GoogleSignIn.instance.initialize();
    google = BackupGoogle(initialize: () => initialized, restoreSignIn: false);
    await initialized;
  });

  tearDown(() => GoogleSignInPlatform.instance = original);

  test('leaving Nova during silent lookup prevents an interactive Drive grant', () async {
    sdk.grants.add(null);
    sdk.onGrant = () => current = false;
    await expectLater(
      google.connect('nova-a', switching: false, guard: guard),
      throwsA(same(accountChanged)),
    );
    expect(sdk.requests.single.promptIfUnauthorized, isFalse);
    expect(await BackupAccount.read('nova-a'), isNull);
  });

  test('an account picker without a usable identity does not request consent', () async {
    sdk.email = '';
    await expectLater(
      google.connect('nova-a', switching: false, guard: guard),
      throwsA(same(disconnected)),
    );
    expect(sdk.requests, isEmpty);
  });

  test('partial consent cannot replace a previously linked backup account', () async {
    await account.save();
    sdk.id = 'google-b';
    sdk.email = 'b@example.invalid';
    sdk.grants.addAll([null, 'partial', null]);
    await expectLater(
      google.connect('nova-a', switching: true, guard: guard),
      throwsA(same(disconnected)),
    );
    expect((await BackupAccount.read('nova-a'))?.id, account.id);
    expect(sdk.requests.map((r) => r.promptIfUnauthorized), [false, true, false]);
    for (final request in sdk.requests) {
      expect(request.userId, 'google-b');
      expect(request.email, 'b@example.invalid');
      expect(request.scopes, [driveScope]);
    }
  });

  test('renewal clears only the rejected token and never opens an account sheet', () async {
    sdk.grants.addAll(['initial', 'renewed', null, null]);
    final client = drive();
    expect(await client.token(false), 'initial');
    expect(await client.token(false), 'initial');
    expect(await client.token(true), 'renewed');
    await expectLater(client.token(true), throwsA(same(disconnected)));
    await expectLater(client.token(false), throwsA(same(disconnected)));
    expect(sdk.cleared, ['initial', 'renewed']);
    expect(sdk.restores, 0);
    expect(sdk.selections, 0);
    for (final request in sdk.requests) {
      expect(request.promptIfUnauthorized, isFalse);
      expect(request.scopes, [driveScope]);
      expect(request.userId, account.id);
      expect(request.email, account.email);
    }
  });

  test('a Nova account change during renewal stops the next token request', () async {
    sdk.grants.add('initial');
    final client = drive();
    await client.token(false);
    sdk.onClear = () => current = false;
    await expectLater(client.token(true), throwsA(same(accountChanged)));
    expect(sdk.requests, hasLength(1));
  });

  test('a different restored Google account cannot authorize a scheduled job', () async {
    sdk.id = 'google-b';
    final ios = BackupGoogle(initialize: () async {}, restoreSignIn: true);
    await expectLater(drive(client: ios).token(false), throwsA(same(disconnected)));
    expect(sdk.restores, 1);
    expect(sdk.requests, isEmpty);
    expect(sdk.selections, 0);
  });

  test('Google account switch invalidates cached access and restore writes', () async {
    sdk.grants.add('initial');
    final client = drive();
    await client.token(false);
    sdk.id = 'google-b';
    final event = GoogleSignIn.instance.authenticationEvents.first;
    await GoogleSignIn.instance.authenticate();
    await event;
    await expectLater(client.token(false), throwsA(same(disconnected)));
    await expectLater(client.check(), throwsA(same(disconnected)));
    expect(sdk.requests, hasLength(1));
  });

  test('suspended access survives restart; unlink is local and account scoped', () async {
    final other = BackupAccount('nova-b', account.id, account.email);
    await other.save();
    await other.remember('other');
    await account.remember('local');
    await account.save();
    await account.suspend();
    final restored = (await BackupAccount.read(account.owner))!;
    expect(() => drive(link: restored), throwsA(same(disconnected)));
    expect(await restored.recovery(), 'local');
    expect(sdk.requests, isEmpty);
    await restored.disconnect();
    expect(await BackupAccount.read(account.owner), isNull);
    expect(await account.recovery(), isNull);
    expect(await other.recovery(), 'other');
    expect((await BackupAccount.read(other.owner))?.id, other.id);
    expect(sdk.signOuts, 0);
  });

  test('a stale unlink cannot erase a replacement account or its key', () async {
    final replacement = BackupAccount('nova-a', 'google-b', 'b@example.invalid');
    await replacement.save();
    await replacement.remember('replacement');
    await expectLater(account.suspend(), throwsA(same(accountChanged)));
    expect((await BackupAccount.read('nova-a'))?.needsConsent, isFalse);
    await expectLater(account.disconnect(), throwsA(same(accountChanged)));
    expect((await BackupAccount.read('nova-a'))?.id, replacement.id);
    expect(await replacement.recovery(), 'replacement');
  });

  test('restore rejects another Nova owner and a stale version before any chat reads', () async {
    final client = drive();
    final key = await BackupKey.unlock(client.scope, await BackupKey.generate());
    addTearDown(key.destroy);
    final archive = await BackupArchive.open(client, key, files: const []);
    final version = BackupVersion(
      DriveFile('head', '${client.scope}.v', 1, 'hash'),
      DateTime.utc(2026),
      0,
      const [],
      const [],
    );
    final checked = <String>[];
    BackupRestore restore(String owner) => BackupRestore(
      archive,
      BackupChats(owner, () async => checked.add(owner)),
      (_, _) => fail('Restore should not have started'),
    );
    await expectLater(restore(account.owner).restore(version), throwsA(same(accountChanged)));
    archive.versions.add(version);
    await expectLater(restore('nova-b').restore(version), throwsA(same(accountChanged)));
    expect(checked, isEmpty);
    expect(sdk.requests, isEmpty);
  });

  test('switching the backup destination stops automatic uploads for that owner only', () async {
    final box = await Hive.openBox(HiveBox.kumaanime.boxName, bytes: Uint8List(0));
    addTearDown(box.close);
    final daily = BackupPolicy(frequency: BackupFrequency.daily, includeMedia: false);
    await daily.save('nova-a');
    await daily.save('nova-b');
    await daily.stopAutomatic('nova-a');
    final changed = await BackupPolicy.read('nova-a');
    expect(changed.due(null, DateTime(2026)), isFalse);
    expect(changed.includeMedia, isFalse);
    expect((await BackupPolicy.read('nova-b')).due(null, DateTime(2026)), isTrue);
    expect(daily.canResume({'paused': false}), isFalse);
    expect(daily.canResume({'target': 'backup', 'paused': true}), isFalse);
    final disabled = daily.withChanges(frequency: BackupFrequency.never);
    expect(disabled.canResume({'target': 'backup', 'paused': false}), isFalse);
    expect(disabled.canResume({'target': 'snapshot', 'paused': false}), isTrue);
  });

  test('a new owner gets a scheduler pass when the previous check finishes', () async {
    final gate = Completer<void>();
    final runs = <String>[];
    var owner = 'nova-a';
    final scheduler = BackupScheduler(() async {
      runs.add(owner);
      await gate.future;
    });
    final initial = scheduler.tick();
    owner = 'nova-b';
    await scheduler.tick();
    await scheduler.tick();
    expect(runs, ['nova-a']);
    gate.complete();
    await initial;
    expect(runs, ['nova-a', 'nova-b']);
  });
}
