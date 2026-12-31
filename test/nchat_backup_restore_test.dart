import 'dart:async';
import 'dart:io';

import 'package:battery_plus/battery_plus.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:kumaanime/core/app/runtimeDatas.dart';
import 'package:kumaanime/core/messages/messageModels.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/nchat/backup/backup.dart';
import 'package:kumaanime/features/nchat/backup/chat_data.dart';
import 'package:kumaanime/features/nchat/backup/policy.dart';
import 'package:kumaanime/features/nchat/backup/restored_history.dart';
import 'package:kumaanime/features/nchat/settings/storage/controls.dart';
import 'package:kumaanime/features/nchat/settings/storage/usage.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

import 'nova_capture.dart';

void main() {
  test('restored history isolates owners, merges ties, preserves local edits and follows live deletions', () async {
    final root = await Directory.systemTemp.createTemp('nova-restore-');
    Hive.init(root.path);
    final key = Hive.generateSecureKey();
    Future<LazyBox<String>> open() => Hive.openLazyBox<String>(
      'restored',
      encryptionCipher: HiveAesCipher(key),
    );
    final recent = await Hive.openBox('nchat');
    var history = await open();
    addTearDown(() async {
      await history.close();
      await recent.close();
      await root.delete(recursive: true);
    });
    final time = DateTime.utc(2026, 8, 8);
    ChatMessage message(
      String id, {
      String? text,
      bool deleted = false,
      bool hidden = false,
    }) => ChatMessage(
      id: id,
      senderId: 'user',
      text: text ?? id,
      createdAt: time,
      hiddenFor: hidden ? ['a'] : const [],
      deleted: deleted,
    );
    final data = [
      message('m3'),
      message('m2'),
      message('m1'),
      message('m0', hidden: true),
      ChatMessage(
        id: 'once',
        senderId: 'user',
        type: MessageType.image,
        createdAt: time,
        extras: const {'viewOnce': true},
      ),
    ];
    final first = HistoryIndex('a', history);
    await first.insert('one', data);
    await first.insert('one', data);
    await first.insert('two', [message('m4')]);
    await HistoryIndex('b', history).insert('one', [message('m5')]);
    await history.close();
    history = await open();
    final index = HistoryIndex('a', history);
    expect((await index.older('one', limit: 2)).map((m) => m.id), ['m3', 'm2']);
    expect(
      (await index.older('one', before: time, beforeId: 'm2')).map((m) => m.id),
      ['m1'],
    );
    await index.refresh('one', [
      message('m2', text: 'edited'),
      message('m1', deleted: true),
      message('m6'),
    ]);
    await index.insert('one', [message('m2')]);
    expect((await index.older('one')).map((m) => m.text), ['m3', 'edited']);
    await mergeWindow(recent, 'a', 'one', [message('m2', text: 'newer')]);
    await mergeWindow(recent, 'a', 'one', data);
    expect((recent.get('chat_cache_one:a') as List).map((r) => r['text']), [
      'm3',
      'newer',
      'm1',
    ]);
    expect(recent.get('chat_cache_one:b'), isNull);
    await index.clear('one');
    expect(await index.older('one'), isEmpty);
    expect((await index.older('two')).single.id, 'm4');
    expect((await HistoryIndex('b', history).older('one')).single.id, 'm5');
  });

  test('an expired provider deadline requests a network retry, not a new key', () {
    for (final language in ['id', 'en']) {
      final loc = lookupAppLocalizations(Locale(language));
      expect(backupFailureText(loc, TimeoutException('private')), loc.nbNetworkError);
    }
  });

  test('restored pending edits cannot downgrade a private video to a regular attachment', () {
    final message = ChatMessage.fromMap({
      'type': 'video',
      'senderId': 'u',
      'createdAt': DateTime.utc(2026).toIso8601String(),
      'mediaUrl': 'https://media.nchat.invalid/v1/12345678901234567890123456789012',
      'thumbnailUrl': 'https://media.nchat.invalid/cover.jpg',
      'viewOnce': true,
      'viewedBy': ['b'],
      'videoStart': 2000,
      'videoEnd': 6000,
      'videoMuted': true,
      'mediaPrepared': true,
    }, 'once');
    final restored = ChatMessage.fromMap(message.toMap(), message.id);
    expect(restored.extras, {
      'viewOnce': true,
      'viewedBy': ['b'],
      'videoStart': 2000,
      'videoEnd': 6000,
      'videoMuted': true,
      'mediaPrepared': true,
    });
    expect(visibleMessage(restored, 'u', null), isFalse);
    expect(visibleMessage(restored, 'b', null), isFalse);
    expect(() => chatProjection(restored), throwsA(isA<BackupFailure>()));
  });

  test('backup preserves bundled greetings but never arbitrary asset references', () {
    Map<String, dynamic> project(String reference, {MessageType type = MessageType.sticker}) =>
        chatProjection(ChatMessage(
          id: 'greeting',
          senderId: 'peer',
          type: type,
          mediaUrl: reference,
          extras: {'senderAvatar': reference},
        ));
    for (final reference in ['nova:greeting/waving', 'nchat.bunny.wave.v1', 'nchat.bunny.peek.v1']) {
      final saved = project(reference);
      expect(ChatMessage.fromMap(saved, 'greeting').mediaUrl, reference);
      expect(saved.containsKey('senderAvatar'), isFalse);
      expect(project(reference, type: MessageType.image).containsKey('mediaUrl'), isFalse);
    }
    for (final value in ['nova:greeting/unknown', 'nova:greeting/waving?a=private', 'file:///private',
      'nchat.bunny.peek.v2', 'nchat.bunny.wave.v1?token=private']) {
      expect(project(value).containsKey('mediaUrl'), isFalse);
    }
  });

  test('sticker backup preserves stable IDs and strips expiring URLs, even for old Telegram messages', () {
    final telegram = chatProjection(const ChatMessage(
      id: 'legacy', senderId: 'me', type: MessageType.sticker, mediaUrl: 'tg:valid_84',
    ));
    expect(telegram['mediaUrl'], 'tg:valid_84');
    final saved = chatProjection(ChatMessage.fromMap({
      'type': 'sticker', 'mediaUrl': 'https://cdn.example/a?sig=secret',
      'thumbnail': 'https://cdn.example/t?sig=secret', 'stickerId': 'item',
      'packId': 'owl', 'assetVersion': 2, 'format': 'gif', 'animated': true,
    }, 'catalog'));
    expect(saved, isNot(contains('mediaUrl')));
    expect(saved, isNot(contains('thumbnail')));
    expect(ChatMessage.fromMap(saved, 'catalog').extras['stickerId'], 'item');
  });
  test('backup projection does not copy signed URLs, arbitrary grants or hidden reply previews', () {
    const source = ChatMessage(
      id: 'message',
      senderId: 'me',
      text: 'hi',
      replyToId: 'other',
      replyPreview: 'hidden',
      mediaUrl: 'https://cdn.example/doc?sig=private',
      extras: {
        'share': {'accessToken': 'secret', 'title': 'public'},
        'authorization': 'credential',
      },
    );
    final data = chatProjection(source);
    expect(data['text'], 'hi');
    expect(data['share'], {'title': 'public'});
    expect(data.keys, isNot(contains('authorization')));
    expect(data.keys, isNot(contains('mediaUrl')));
    expect(data.keys, isNot(contains('replyPreview')));
  });

  test(
    'automatic backups honor calendar boundaries, charging and data policy',
    () {
      final last = DateTime(2024, 1, 31, 11);
      final monthly = BackupPolicy(
        frequency: BackupFrequency.monthly,
        charging: true,
      );
      expect(monthly.due(last, DateTime(2024, 2, 29, 10, 59)), isFalse);
      expect(monthly.due(last, DateTime(2024, 2, 29, 11)), isTrue);
      expect(
        monthly.permitted(NChatNetwork.wifi, BatteryState.discharging),
        isFalse,
      );
      expect(monthly.permitted(NChatNetwork.wifi, BatteryState.full), isTrue);
      expect(
        monthly.permitted(NChatNetwork.mobile, BatteryState.charging),
        isFalse,
      );
      expect(
        monthly
            .withChanges(wifi: false)
            .permitted(NChatNetwork.mobile, BatteryState.charging),
        isTrue,
      );
      expect(
        monthly
            .withChanges(wifi: false)
            .permitted(NChatNetwork.unknown, BatteryState.charging),
        isFalse,
      );
      for (final value in [BackupFrequency.manual, BackupFrequency.never]) {
        expect(BackupPolicy(frequency: value).due(null, last), isFalse);
      }
      expect(
        BackupPolicy(frequency: BackupFrequency.weekly)
            .due(last, DateTime(2024, 2, 6)),
        isFalse,
      );
      expect(
        BackupPolicy(frequency: BackupFrequency.daily)
            .due(last, DateTime(2024, 2, 1, 11)),
        isTrue,
      );
    },
  );

  for (final (language, size, light) in [
    ('id', const Size(320, 690), false),
    ('en', const Size(740, 375), true),
  ]) {
    testWidgets(
      'backup options reflow and apply selections at 200% ($language)',
      (tester) async {
        await tester.runAsync(loadNovaFonts);
        final previous = appTheme;
        appTheme = light ? AppColors.light : AppColors.dark;
        addTearDown(() {
          appTheme = previous;
        });
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = size;
        addTearDown(tester.view.reset);
        var policy = BackupPolicy();
        await tester.pumpWidget(
          MaterialApp(
            locale: Locale(language),
            theme: AppTheme.build(appTheme),
            debugShowCheckedModeBanner: false,
            localizationsDelegates: const [
              AppLocalizations.delegate,
              ...GlobalMaterialLocalizations.delegates,
            ],
            supportedLocales: AppLocalizations.supportedLocales,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(
                textScaler: TextScaler.linear(2),
                disableAnimations: true,
              ),
              child: child!,
            ),
            home: Scaffold(
              body: StatefulBuilder(
                builder: (context, setState) => UsageBody(
                  children: [
                    BackupOptions(
                      policy: policy,
                      onChanged: (next) => setState(() => policy = next),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final loc = AppLocalizations.of(
          tester.element(find.byType(BackupOptions)),
        );
        await captureNova(tester, 'drive-options-$language');
        await tester.ensureVisible(find.text(loc.nbFrequency));
        await tester.tap(find.text(loc.nbFrequency));
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text(loc.nbMonthly));
        await tester.pumpAndSettle();
        await tester.tap(find.text(loc.nbMonthly));
        await tester.pumpAndSettle();
        expect(policy.frequency, BackupFrequency.monthly);
        await tester.ensureVisible(find.text(loc.nbInclude));
        await tester.pumpAndSettle();
        await tester.tap(find.text(loc.nbInclude));
        await tester.pumpAndSettle();
        expect(policy.includeMedia, isFalse);
        expect(find.text(loc.nstoreVoice), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );
  }
}
