import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:kumaanime/core/database/nova_store.dart';
import 'package:kumaanime/features/nchat/backup/restore_offer.dart';
import 'package:kumaanime/features/nchat/settings/controllers/settings.dart';
import 'package:kumaanime/features/nchat/settings/repositories/settings_repository.dart';
import 'package:kumaanime/features/registration/registration_privacy.dart';

class _Accounts implements SettingsRepository {
  final records = <String, SettingsRecord>{};
  Completer<void>? pending;
  bool offline = false;

  @override
  Stream<Map<String, SettingsRecord>> watch(String uid) => const Stream.empty();

  @override
  Future<SettingsRecord> commit(
    String uid,
    String scope,
    SettingsDelta changes,
  ) async {
    await pending?.future;
    if (offline) throw FirebaseException(plugin: 'nchat', code: 'unavailable');
    final current = records[uid] ?? SettingsRecord.empty;
    final patch = changes.resolve(current.values);
    if (patch.isEmpty) return current;
    return records[uid] = SettingsRecord(current.revision + 1, {
      ...current.values,
      ...patch,
    });
  }
}

void main() {
  group('registration privacy', () {
    late Directory directory;
    late Box box;
    late NChatSettings store;
    late _Accounts accounts;

    setUp(() async {
      directory = await Directory.systemTemp.createTemp(
        'registration-privacy-',
      );
      box = await Hive.openBox('registration', path: directory.path);
      accounts = _Accounts();
      store = NChatSettings(repository: accounts)..attach(box, 'alice');
    });

    tearDown(() async {
      store.dispose();
      await box.close();
      await directory.delete(recursive: true);
    });

    test('conservative choices survive restart without crossing account boundaries', () async {
      final first = (await RegistrationPrivacy.load('alice', store))!;
      expect(first.audience('messagePrivacy'), 'friends');
      expect(first.audience('friendPrivacy'), 'mutual');
      expect(first.audience(RegistrationPrivacy.profile), 'friends');
      expect(first.audience('lastSeenPrivacy'), 'nobody');
      expect(first.receipts, isFalse);
      first.choose('onlinePrivacy', 'friends');
      first.choose('messagePrivacy', 'nobody');
      first.choose(RegistrationPrivacy.profile, 'nobody');
      expect(await first.save(), isTrue);
      store.detach();
      await box.close();
      box = await Hive.openBox('registration', path: directory.path);
      store.attach(box, 'bob');
      expect(await first.save(), isFalse);
      expect(accounts.records.containsKey('bob'), isFalse);
      expect(store.overridden('messagePrivacy'), isFalse);
      store.attach(box, 'alice');
      expect(store.text('messagePrivacy'), 'nobody');
      expect(store.flag('showOnline'), isTrue);
      expect(store.text('onlinePrivacy'), 'friends');
      expect(store.flag('showLastSeen'), isFalse);
      expect(store.flag('sendReadReceipts'), isFalse);
      expect(store.text('avatarPrivacy'), 'nobody');
      expect(store.text('bioPrivacy'), 'nobody');
      expect(store.text('connectionsPrivacy'), 'nobody');
    });

    test(
      'mixed audiences and concurrent server choices are preserved',
      () async {
        accounts.records['alice'] = const SettingsRecord(3, {
          'bioPrivacy': 'nobody',
          'avatarPrivacy': 'selected',
          'selected': ['reader'],
          'showOnline': false,
          'onlinePrivacy': 'friends',
          'friendPrivacy': 'everyone',
          'sendReadReceipts': true,
          'neverAllow': ['blocked'],
        });
        final draft = (await RegistrationPrivacy.load('alice', store))!;
        expect(draft.audience(RegistrationPrivacy.profile), 'custom');
        expect(draft.audience('onlinePrivacy'), 'nobody');
        expect(draft.hasSelected, isTrue);
        expect(draft.receipts, isTrue);
        final concurrent = {
          ...accounts.records['alice']!.values,
          'messagePrivacy': 'nobody',
          'friendPrivacy': 'mutual',
        };
        accounts.records['alice'] = SettingsRecord(4, concurrent);
        draft.receipts = false;
        expect(await draft.save(), isTrue);
        final saved = accounts.records['alice']!.values;
        expect(saved['avatarPrivacy'], 'selected');
        expect(saved['bioPrivacy'], 'nobody');
        expect(saved['neverAllow'], ['blocked']);
        expect(saved['messagePrivacy'], 'nobody');
        expect(saved['friendPrivacy'], 'mutual');
        expect(saved['showOnline'], isFalse);
        expect(saved['sendReadReceipts'], isFalse);
      },
    );

    test(
      'offline edits cannot be mistaken for server-confirmed onboarding',
      () async {
        final draft = (await RegistrationPrivacy.load('alice', store))!;
        accounts.offline = true;
        await store.update({'messagePrivacy': 'nobody'});
        expect(await draft.save(), isFalse);
        expect(store.syncing, isTrue);
        accounts.offline = false;
        expect(await draft.save(), isTrue);
        expect(accounts.records['alice']!.values['messagePrivacy'], 'nobody');
      },
    );

    test(
      'a response from a previous identity cannot advance a new session',
      () async {
        final draft = (await RegistrationPrivacy.load('alice', store))!;
        accounts.pending = Completer<void>();
        final saving = draft.save();
        store.attach(box, 'bob');
        accounts.pending!.complete();
        expect(await saving, isFalse);
        expect(store.overridden('sendReadReceipts'), isFalse);
        expect(accounts.records.containsKey('bob'), isFalse);
      },
    );
  });

  test('registration and session startup share a single restore decision until logout', () async {
    final offer = RestoreOffer();
    final backup = Completer<bool>();
    final decision = Completer<void>();
    var checks = 0;
    var presented = 0;
    Future<void> ask(RestoreOffer session) => session.offer(
      current: () => true,
      available: () {
        checks++;
        return backup.future;
      },
      present: () {
        presented++;
        return decision.future;
      },
    );
    final startup = ask(offer);
    final registration = ask(offer);
    backup.complete(true);
    await pumpEventQueue();
    expect(checks, 1);
    expect(presented, 1);
    var advanced = false;
    unawaited(registration.then((_) => advanced = true));
    await pumpEventQueue();
    expect(advanced, isFalse);
    decision.complete();
    await Future.wait([startup, registration]);
    await ask(offer);
    expect(presented, 1);
    await ask(RestoreOffer());
    expect(presented, 2);
  });

  test('a missing backup or stale session never opens Drive', () async {
    final offer = RestoreOffer();
    var current = true;
    var presented = 0;
    Future<void> run(Future<bool> available) => offer.offer(
      current: () => current,
      available: () => available,
      present: () async {
        presented++;
      },
    );
    await run(Future.value(false));
    final checking = run(Future.value(true));
    current = false;
    await checking;
    expect(presented, 0);
    current = true;
    await run(Future.value(true));
    expect(presented, 1);
  });
}
