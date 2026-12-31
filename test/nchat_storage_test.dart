import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data' show Uint8List;

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:kumaanime/core/app/runtimeDatas.dart';
import 'package:kumaanime/core/commons/enums/hiveEnums.dart';
import 'package:kumaanime/core/messages/messageModels.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/nchat/media/coordinator.dart';
import 'package:kumaanime/features/nchat/media/local_media.dart';
import 'package:kumaanime/features/nchat/media/reference.dart';
import 'package:kumaanime/features/nchat/media/services/media_download_service.dart';
import 'package:kumaanime/features/nchat/settings/storage/cache.dart';
import 'package:kumaanime/features/nchat/settings/storage/downloads.dart';
import 'package:kumaanime/features/nchat/settings/storage/inventory.dart';
import 'package:kumaanime/features/nchat/settings/storage/media_policy.dart';
import 'package:kumaanime/features/nchat/settings/storage/storage_page.dart';
import 'package:kumaanime/features/nchat/settings/storage/usage.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatSettingsKit.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

import 'nova_capture.dart';

class _PrivateStorage extends PathProviderPlatform {
  _PrivateStorage(this.root);
  final Directory root;

  @override
  Future<String?> getApplicationSupportPath() async => root.path;
}

Future<void> _showStorage(
  WidgetTester tester,
  StorageReport report, {
  required Future<int> Function(List<CacheFile>) remove,
  required VoidCallback refresh,
  Size size = const Size(393, 852),
  double scale = 1,
  String language = 'en',
  bool light = false,
}) async {
  final old = appTheme;
  appTheme = light ? AppColors.light : AppColors.dark;
  addTearDown(() {
    appTheme = old;
  });
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      debugShowCheckedModeBanner: false,
      locale: Locale(language),
      theme: AppTheme.build(appTheme),
      themeAnimationDuration: Duration.zero,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        ...GlobalMaterialLocalizations.delegates,
      ],
      supportedLocales: AppLocalizations.supportedLocales,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          padding: const EdgeInsets.only(top: 24, bottom: 28),
          viewPadding: const EdgeInsets.only(top: 24, bottom: 28),
          textScaler: TextScaler.linear(scale),
          disableAnimations: true,
        ),
        child: AppNotificationHost(child: child!),
      ),
      home: NChatStorageView(
        report: report,
        onRefresh: refresh,
        onRemove: remove,
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  group('Scoped NChat storage', () {
    late Directory root;
    late Box box;
    late ChatCache alice;
    late ChatCache bob;

    setUp(() async {
      root = await Directory.systemTemp.createTemp('nchat-managed-');
      Hive.init(root.path);
      box = await Hive.openBox('downloads');
      alice = ChatCache('alice', root, box);
      bob = ChatCache('bob', root, box);
      await alice.prepare();
      await bob.prepare();
    });

    tearDown(() async {
      await Hive.close();
      await root.delete(recursive: true);
    });

    Future<CacheRecord> download(
      ChatCache cache,
      String room,
      String id,
      List<int> bytes, {
      bool partial = false,
    }) async {
      final record = CacheRecord(
        room: room,
        id: cacheDigest(id),
        extension: 'png',
        name: 'file.png',
        category: CacheCategory.images,
      );
      await cache.register(record, null);
      await cache.file(record, partial: partial).writeAsBytes(bytes);
      return record;
    }

    test('verified originals survive restart without a grant or a sender', () async {
      final provider = PathProviderPlatform.instance;
      PathProviderPlatform.instance = _PrivateStorage(root);
      addTearDown(() => PathProviderPlatform.instance = provider);
      final coordinator = MediaCoordinator.instance;
      const content = 'private media';
      final source = await File('${root.path}/source').writeAsString(content);
      for (final sent in [true, false]) {
        final sender = sent ? 'alice' : 'bob';
        final id = attachmentId(sender, 'room', 'operation');
        ChatMessage row({int? bytes, bool once = false}) => ChatMessage(
          id: 'published',
          type: MessageType.video,
          senderId: sender,
          mediaUrl: mediaReference(id),
          extras: {'fileSize': bytes ?? content.length, 'viewOnce': once},
        );
        final vault = await LocalMedia.open('alice');
        final item = await vault.persist(
          room: 'room',
          id: id,
          messageId: 'published',
          source: source,
          metadata: row().toMap(),
          checksum: cacheDigest(content),
          sent: sent,
        );
        await Hive.close();
        final replay = await coordinator.local('alice', 'room', row());
        expect(replay?.path, item.file.path);
        expect(await replay!.readAsString(), content);
        expect(await coordinator.local('alice', 'room', row(bytes: 1)), isNull);
        expect(await coordinator.local('alice', 'other', row()), isNull);
        expect(await coordinator.local('alice', 'room', row(once: true)), isNull);
      }
    });

    test('cancelling inbound chunks cannot discard a pending upload plan', () async {
      final provider = PathProviderPlatform.instance;
      PathProviderPlatform.instance = _PrivateStorage(root);
      addTearDown(() => PathProviderPlatform.instance = provider);
      final vault = await LocalMedia.open('alice');
      final id = attachmentId('alice', 'room', 'operation');
      final staging = await vault.staging(id);
      final upload = await File('${staging.path}/upload.bin').writeAsBytes([1, 2]);
      final plan = await File('${staging.path}/upload.json').writeAsString('{}');
      final incoming = await File('${staging.path}/download.part').writeAsBytes([3]);
      vault.releaseStaging(id);
      await MediaCoordinator.instance.cancelDownload('alice', id);
      expect(await incoming.exists(), isFalse);
      expect(await upload.readAsBytes(), [1, 2]);
      expect(await plan.readAsString(), '{}');
    });

    test('only a committed, unchanged legacy copy reopens offline', () async {
      final record = CacheRecord(
        room: 'chat',
        id: cacheDigest('audio'),
        extension: 'm4a',
        name: 'sound.m4a',
        category: CacheCategory.audio,
        revision: 'audio-v1',
      );
      await alice.beginTransfer(record, '"v1"', 4);
      final partial = alice.file(record, partial: true);
      await partial.writeAsBytes([1, 2]);
      expect(await alice.verified(record, expected: 4), isNull);
      await expectLater(
        alice.commitTransfer(record, allowed: () => true),
        throwsA(isA<HttpException>()),
      );
      expect(await partial.readAsBytes(), [1, 2]);
      await partial.writeAsBytes([3, 4], mode: FileMode.append);
      expect(await alice.commitTransfer(record, allowed: () => false), isNull);
      expect(await alice.file(record).exists(), isFalse);
      final local = (await alice.commitTransfer(record, allowed: () => true))!;
      final reopened = ChatCache('alice', root, box);
      expect(await (await reopened.verified(record, expected: 4))!.readAsBytes(),
          [1, 2, 3, 4]);
      expect(await reopened.verified(record, expected: 5), isNull);
      final revised = CacheRecord(
        room: record.room,
        id: record.id,
        extension: record.extension,
        name: record.name,
        category: record.category,
        revision: 'audio-v2',
      );
      expect(await reopened.verified(revised, expected: 4), isNull);
      await local.writeAsBytes([4, 3, 2, 1]);
      await local.setLastModified(DateTime.utc(2020));
      expect(await reopened.verified(record, expected: 4), isNull);
      await local.writeAsBytes([1]);
      expect(await reopened.verified(record, expected: 0), isNull);
    });

    test('legacy movie without a remote length rejects truncated boxes and error pages', () async {
      final record = CacheRecord(
        room: 'chat',
        id: cacheDigest('movie'),
        extension: 'mp4',
        name: 'movie.mp4',
        category: CacheCategory.videos,
      );
      await alice.register(record, null);
      final movie = alice.file(record);
      for (final bytes in <List<int>>[
        [],
        utf8.encode('<html>Expired link</html>'),
        [0, 0, 0, 12, ...ascii.encode('ftypisom'),
          0, 0, 0, 20, ...ascii.encode('mdatshort')],
      ]) {
        await movie.writeAsBytes(bytes);
        expect(await alice.verified(record, expected: 0), isNull);
      }
    });

    test('a movie with trailing metadata replays until its last box is cut', () async {
      final record = CacheRecord(
        room: 'chat',
        id: cacheDigest('tail'),
        extension: 'mp4',
        name: 'tail.mp4',
        category: CacheCategory.videos,
      );
      final bytes = [
        0, 0, 0, 12, ...ascii.encode('ftypisom'),
        0, 0, 0, 12, ...ascii.encode('mdatdata'),
        0, 0, 0, 16, ...ascii.encode('moov'),
        0, 0, 0, 8, ...ascii.encode('free'),
      ];
      await alice.beginTransfer(record, '"movie"', bytes.length);
      await alice.file(record, partial: true).writeAsBytes(bytes);
      final movie = (await alice.commitTransfer(record, allowed: () => true))!;
      final reopened = ChatCache('alice', root, box);
      expect((await reopened.verified(record, expected: 0))?.path, movie.path);
      await movie.writeAsBytes(bytes.sublist(0, bytes.length - 1));
      expect(await reopened.verified(record, expected: 0), isNull);
      expect((await reopened.scan()).single.category, CacheCategory.temporary);
    });

    test('the cache cap protects a resumable interruption until retention elapses', () async {
      final paused = CacheRecord(
        room: 'one',
        id: cacheDigest('pending'),
        extension: 'mp4',
        name: 'clip.mp4',
        category: CacheCategory.videos,
      );
      await alice.beginTransfer(paused, '"movie"', 10);
      await alice.file(paused, partial: true).writeAsBytes([1, 2, 3, 4]);
      final files = await alice.scan();
      List<CacheFile> plan(Duration elapsed) => cleanupPlan(
        files,
        now: files.single.modified.add(elapsed),
        limit: 2,
        days: (_) => 0,
        active: (_) => false,
      );
      expect(plan(const Duration(hours: 4)), isEmpty);
      expect(plan(const Duration(days: 1)).single.record.id, paused.id);
    });

    test('cache migration pins length and checksum without a new download', () async {
      final record = await download(alice, 'one', 'legacy', [1, 2, 3]);
      expect(await alice.verified(record, expected: 0), isNotNull);
      await alice.file(record).writeAsBytes([1, 2, 4]);
      expect(await ChatCache('alice', root, box).verified(record, expected: 0), isNull);
    });

    Future<StorageReport> measuredChat() async {
      for (final (category, extension, bytes) in [
        (CacheCategory.images, 'jpg', 18 * mib + mib ~/ 2),
        (CacheCategory.videos, 'mp4', 46 * mib),
        (CacheCategory.audio, 'mp3', 8 * mib),
        (CacheCategory.voice, 'm4a', 2 * mib + mib ~/ 4),
        (CacheCategory.documents, 'pdf', mib + 3 * mib ~/ 4),
        (CacheCategory.stickers, 'gif', mib ~/ 2),
        (CacheCategory.thumbnails, 'jpg', mib ~/ 8),
      ]) {
        final record = CacheRecord(
          room: 'one',
          id: cacheDigest(category.name),
          extension: extension,
          name: '${category.name}.$extension',
          category: category,
        );
        await alice.register(record, null);
        final handle = await alice.file(record).open(mode: FileMode.write);
        try {
          await handle.truncate(bytes);
        } finally {
          await handle.close();
        }
      }
      return StorageReport(
          'alice',
          'one',
          await alice.scan(room: 'one'),
          84 * 1024 * mib + 128 * mib,
        )
        ..names['one'] = 'Hujatan Teknologi'
        ..bytes[CacheCategory.database] = 3 * mib + 3 * mib ~/ 8
        ..bytes[CacheCategory.wallpapers] = mib + mib ~/ 2;
    }

    testWidgets(
      'chat storage confirms only the measured selection and reports actual freed bytes',
      (tester) async {
        await tester.runAsync(loadNovaFonts);
        final report = (await tester.runAsync(measuredChat))!;
        final result = Completer<int>();
        List<CacheFile>? confirmed;
        var scans = 0;
        await _showStorage(
          tester,
          report,
          remove: (files) {
            confirmed = files;
            return result.future;
          },
          refresh: () => scans++,
        );
        expect(find.text('82 MiB'), findsOneWidget);
        expect(find.text('84.1 GiB'), findsOneWidget);
        expect(find.text('77.1 MiB'), findsNWidgets(2));
        final bar = find.byType(NovaStorageIndicator);
        final track = tester.getRect(bar);
        final card = tester.getRect(find.byType(AppSurface).first);
        expect(track.left - card.left, greaterThanOrEqualTo(12));
        expect(card.right - track.right, greaterThanOrEqualTo(12));
        double segmentWidth(Color color) => tester
            .getSize(
              find.descendant(
                of: bar,
                matching: find.byWidgetPredicate(
                  (widget) => widget is ColoredBox && widget.color == color,
                ),
              ),
            )
            .width;
        expect(
          segmentWidth(appTheme.sky),
          closeTo(track.width * 18.5 / 82, .1),
        );
        expect(segmentWidth(appTheme.iris), closeTo(track.width * 46 / 82, .1));
        await tester.tap(find.text('Images'));
        await tester.pumpAndSettle();
        expect(find.text('18.5 MiB'), findsNWidgets(2));
        await tester.tap(find.byType(Checkbox).at(2));
        await tester.pumpAndSettle();
        expect(find.text('26.5 MiB'), findsOneWidget);
        await tester.tap(find.text('Images'));
        await tester.pumpAndSettle();
        expect(find.text('8 MiB'), findsNWidgets(2));
        await tester.tap(find.text('Images'));
        await tester.pumpAndSettle();
        await captureNova(tester, '01-chat-storage');
        await tester.tap(find.text('Clear selected'));
        await tester.pumpAndSettle();
        expect(find.text('Free up 26.5 MiB?'), findsOneWidget);
        expect(confirmed, isNull);
        await captureNova(tester, '01-chat-storage-confirm');
        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();
        expect(confirmed, isNull);
        expect(scans, 0);
        expect(find.text('26.5 MiB'), findsOneWidget);

        await tester.tap(find.text('Clear selected'));
        await tester.pumpAndSettle();
        await tester.runAsync(() async {
          final image = report.files.singleWhere(
            (f) => f.category == CacheCategory.images,
          );
          await alice.register(image.record, 'replaced-while-confirming');
          await download(alice, 'one', 'new-image', [5]);
        });
        await tester.tap(find.text('Clear cache'));
        await tester.pumpAndSettle();
        expect(
          confirmed!.map((f) => f.category),
          unorderedEquals([CacheCategory.images, CacheCategory.audio]),
        );
        final freed = await tester.runAsync(() async {
          var bytes = 0;
          for (final file in confirmed!) {
            if (await alice.remove(file, allowed: () => true))
              bytes += file.size;
          }
          final left = await alice.scan();
          expect(
            left.where((f) => f.category == CacheCategory.images),
            hasLength(2),
          );
          expect(left.where((f) => f.category == CacheCategory.audio), isEmpty);
          return bytes;
        });
        expect(fileBytes(confirmed!), 26 * mib + mib ~/ 2);
        result.complete(freed!);
        await tester.pumpAndSettle();
        expect(find.text('Freed 8 MiB'), findsOneWidget);
        expect(scans, 1);
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );

    testWidgets('protected-only storage and empty files do not offer cleanup', (
      tester,
    ) async {
      await tester.runAsync(loadNovaFonts);
      final report = (await tester.runAsync(() async {
        await download(alice, 'one', 'empty', []);
        return StorageReport('alice', 'one', await alice.scan(), null)
          ..bytes[CacheCategory.database] = 9600;
      }))!;
      await _showStorage(
        tester,
        report,
        remove: (_) => fail('No downloadable bytes were selected'),
        refresh: () => fail('Disabled cleanup triggered a scan'),
      );
      expect(find.text('100% · Local database'), findsOneWidget);
      expect(find.text('Free on device'), findsNothing);
      for (final box in tester.widgetList<Checkbox>(find.byType(Checkbox))) {
        expect(box.onChanged, isNull);
      }
      for (final label in ['Clear selected', 'Clear all cache']) {
        final button = find.ancestor(
          of: find.text(label),
          matching: find.byType(AppPressable),
        );
        expect(tester.widget<AppPressable>(button).enabled, isFalse);
      }
      await captureNova(tester, '01-chat-storage-protected');
    });

    testWidgets(
      'clear all keeps protected data out of confirmation and shields local paths on failure',
      (tester) async {
        await tester.runAsync(loadNovaFonts);
        final report = (await tester.runAsync(measuredChat))!;
        var scans = 0;
        var attempts = 0;
        await _showStorage(
          tester,
          report,
          remove: (files) async {
            attempts++;
            expect(fileBytes(files), 77 * mib + mib ~/ 8);
            throw const FileSystemException('private-path');
          },
          refresh: () => scans++,
        );
        final loc = lookupAppLocalizations(const Locale('en'));
        await tester.tap(find.text(loc.nstoreClearAll));
        await tester.pumpAndSettle();
        expect(find.text('Free up 77.1 MiB?'), findsOneWidget);
        expect(attempts, 0);
        final sheet = find.byType(BottomSheet);
        expect(
          find.descendant(of: sheet, matching: find.text(loc.nstoreVideos)),
          findsOneWidget,
        );
        expect(
          find.descendant(of: sheet, matching: find.text(loc.nstoreDatabase)),
          findsNothing,
        );
        await tester.tap(find.text(loc.nstoreClear));
        await tester.pumpAndSettle();
        expect(attempts, 1);
        expect(scans, 1);
        expect(find.text(loc.nsMediaChangeFailed), findsOneWidget);
        expect(find.textContaining('private-path'), findsNothing);
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );

    testWidgets(
      'trailing byte columns remain aligned and last preferences clear the safe area',
      (tester) async {
        await tester.runAsync(loadNovaFonts);
        final report = (await tester.runAsync(measuredChat))!;
        for (final (width, height, scale, language) in [
          (320, 640, 1.6, 'id'),
          (360, 760, 1.3, 'en'),
          (393, 852, 1.0, 'en'),
          (412, 915, 1.0, 'id'),
          (430, 932, 1.0, 'en'),
          (768, 1024, 2.0, 'id'),
          (844, 390, 1.3, 'en'),
        ]) {
          final loc = lookupAppLocalizations(Locale(language));
          await _showStorage(
            tester,
            report,
            size: Size(width.toDouble(), height.toDouble()),
            scale: scale,
            language: language,
            light: language == 'id',
            remove: (_) => fail('Layout triggered deletion'),
            refresh: () => fail('Layout triggered a refresh'),
          );
          final group = tester.getRect(find.byType(NChatSettingsSection).first);
          final checks = find.byType(Checkbox);
          expect(checks, findsNWidgets(8));
          for (final (index, value) in [
            (0, language == 'id' ? '18,5 MiB' : '18.5 MiB'),
            (1, '46 MiB'),
            (2, '8 MiB'),
            (5, '512 KiB'),
            (6, '128 KiB'),
          ]) {
            final check = tester.getRect(checks.at(index));
            final size = tester.getRect(find.text(value));
            expect(group.right - check.center.dx, closeTo(24, 2));
            expect(check.left - size.right, inInclusiveRange(0, 8));
            expect(check.center.dy, closeTo(size.center.dy, 1));
          }
          if (width == 320)
            await captureNova(tester, '01-chat-storage-id-large');
          final footer = find.text(loc.nstoreAutoNote);
          await tester.ensureVisible(footer);
          await tester.pumpAndSettle();
          expect(
            tester.getBottomRight(footer).dy,
            lessThanOrEqualTo(height - 28),
          );
          expect(tester.takeException(), isNull);
          await tester.pumpWidget(const SizedBox.shrink());
        }
      },
    );

    test('clear measured copies only, preserving room history, drafts, other accounts and uploads', () async {
      await box.putAll({
        'chat_cache_one:alice': [
          {'id': 'abc', 'text': 'Offline'},
        ],
        'chatDrafts:alice': {'one': 'Do not remove'},
        'nchat_settings_v1:alice': {'pending': true},
      });
      final a = await download(alice, 'one', 'first', [1, 2, 3]);
      final b = await download(bob, 'one', 'first', [42]);
      final c = await download(alice, 'two', 'other', [9]);
      await download(alice, 'one', 'unfinished', [7, 8], partial: true);
      final upload = await File('${alice.directory.path}/draft.part')
          .writeAsString('unsent');
      final files = await alice.scan(room: 'one');
      expect(fileBytes(files), 5);
      expect(
        files
            .singleWhere((item) => item.category == CacheCategory.temporary)
            .size,
        2,
      );
      for (final f in files) {
        expect(await alice.remove(f, allowed: () => true), isTrue);
      }
      expect(await alice.file(a).exists(), isFalse);
      expect(await bob.file(b).readAsBytes(), [42]);
      expect(await alice.file(c).readAsBytes(), [9]);
      expect(await upload.readAsString(), 'unsent');
      expect(box.get('chatDrafts:alice')['one'], 'Do not remove');
      expect(box.get('chat_cache_one:alice').first['text'], 'Offline');
      expect(box.get('nchat_settings_v1:alice')['pending'], isTrue);
    });

    test('a previous account scan cannot delete an identical file in the active namespace', () async {
      final guest = ChatCache('alice', root, box, guest: true);
      await guest.prepare();
      final date = DateTime.utc(2026, 1, 1);
      for (final cache in [alice, bob, guest]) {
        final record = await download(cache, 'support_alice', 'same', [42]);
        await cache.file(record).setLastModified(date);
      }
      final measured = (await alice.scan()).single;
      for (final cache in [guest, bob]) {
        expect(await cache.remove(measured, allowed: () => true), isFalse);
        expect(await cache.file(measured.record).readAsBytes(), [42]);
      }
      await alice.register(measured.record, 'new-version');
      expect(await alice.remove(measured, allowed: () => true), isFalse);
      expect(await alice.file(measured.record).readAsBytes(), [42]);
    });

    test('an untrusted index cannot authorize deletion outside the download namespace', () async {
      final record = await download(alice, 'one', 'forged', [1]);
      final index = '${alice.prefix}${record.id}';
      final measured = (await alice.scan()).single;
      await box.put(index, {...record.toMap(null), 'extension': '../draft'});
      expect(await alice.scan(), isEmpty);
      expect(await alice.remove(measured, allowed: () => true), isFalse);
      await box.put(index, {...record.toMap(null), 'category': 'database'});
      expect(await alice.remove(measured, allowed: () => true), isFalse);
      expect(await alice.file(record).readAsBytes(), [1]);
    });

    test('linking a guest account with the same UID does not expose or erase its member files', () async {
      final guest = ChatCache('alice', root, box, guest: true);
      await guest.prepare();
      final memberCopy = await download(alice, 'support_alice', 'same', [1]);
      expect(await guest.scan(), isEmpty);
      await download(guest, 'support_alice', 'same', [2, 3]);
      final copy = (await guest.scan()).single;
      expect(copy.size, 2);
      expect(await guest.remove(copy, allowed: () => true), isTrue);
      expect(await alice.file(memberCopy).readAsBytes(), [1]);
      expect(alice.get(memberCopy.id), isNotNull);
    });
    test(
      'OS eviction removes only the matching inactive account index',
      () async {
        final a = await download(alice, 'one', 'evicted', [1]);
        final b = await download(bob, 'one', 'evicted', [2]);
        await alice.file(a).delete();
        await alice.forgetEvicted(await alice.scan(), (_) => false);
        expect(alice.get(a.id), isNotNull);
        await alice.forgetEvicted(await alice.scan(), (_) => true);
        expect(alice.get(a.id), isNull);
        expect(bob.get(b.id), isNotNull);
      },
    );
    test(
      'stale size estimates and session changes cannot delete a replacement',
      () async {
        final record = await download(alice, 'room', 'one', [1]);
        final old = (await alice.scan()).single;
        expect(await alice.remove(old, allowed: () => false), isFalse);
        await alice.file(record).writeAsBytes([3, 2, 1]);
        expect(await alice.remove(old, allowed: () => true), isFalse);
        expect(await alice.file(record).readAsBytes(), [3, 2, 1]);
      },
    );

    test(
      'an outbox link cannot replace a measured download during cleanup',
      () async {
        final record = await download(alice, 'one', 'link', [8, 9]);
        final measured = (await alice.scan()).single;
        final outbox = await Directory('${root.path}/nchat_outbox').create();
        final upload = await File('${outbox.path}/pending.jpg')
            .writeAsBytes([8, 9]);
        final target = alice.file(record);
        await target.delete();
        await Link(target.path).create(upload.path);
        expect(await alice.scan(), isEmpty);
        expect(await alice.remove(measured, allowed: () => true), isFalse);
        expect(await upload.readAsBytes(), [8, 9]);
        expect(await Link(target.path).exists(), isTrue);
      },
      skip: Platform.isWindows,
    );

    test('an old report cannot clear files after sign-out', () async {
      final record = await download(alice, 'one', 'signed-out', [2, 7]);
      final report = StorageReport('alice', 'one', await alice.scan(), null);
      expect(await report.clear(report.files), 0);
      expect(await alice.file(record).readAsBytes(), [2, 7]);
    });

    test(
      'a transfer or reindex during the stat invalidates deletion',
      () async {
        final record = await download(alice, 'one', 'active', [2, 7]);
        final measured = (await alice.scan()).single;
        var checks = 0;
        expect(
          await alice.remove(measured, allowed: () => ++checks == 1),
          isFalse,
        );
        expect(await alice.file(record).readAsBytes(), [2, 7]);

        final pending = alice.remove(measured, allowed: () => true);
        await alice.register(record, 'new-download');
        expect(await pending, isFalse);
        expect(alice.get(record.id)?.validator, 'new-download');
        expect(await alice.file(record).readAsBytes(), [2, 7]);
      },
    );

    test(
      'partial and complete downloads keep distinct categories and index',
      () async {
        final record = CacheRecord(
          room: 'one',
          id: cacheDigest('movie.part'),
          extension: 'part',
          name: 'movie.part',
          category: CacheCategory.documents,
        );
        await alice.register(record, null);
        await alice.file(record).writeAsBytes([1, 2, 3]);
        await alice.file(record, partial: true).writeAsBytes([1]);
        final files = await alice.scan();
        final report = StorageReport('alice', 'one', files, null);
        expect(report.total, 4);
        expect(report.bytes, {
          CacheCategory.documents: 3,
          CacheCategory.temporary: 1,
        });
        final partial = files.singleWhere((f) => f.partial);
        expect(await alice.remove(partial, allowed: () => true), isTrue);
        expect(alice.get(record.id), isNotNull);
        expect(await alice.file(record).readAsBytes(), [1, 2, 3]);
      },
    );

    test(
      'media sent as documents matches previously indexed files by format',
      () async {
        for (final (name, expected) in [
          ('report.jpg.zip', CacheCategory.documents),
          ('album.JPEG', CacheCategory.images),
          ('clip.Mp4', CacheCategory.videos),
          ('loop.gif', CacheCategory.stickers),
          ('track.flac', CacheCategory.audio),
        ]) {
          final message = ChatMessage(
            id: name,
            senderId: 'alice',
            type: MessageType.file,
            mediaUrl: 'https://cdn.example.com/opaque',
            extras: {'fileName': name},
          );
          expect(mediaCategory(message), expected);
          final record = CacheRecord(
            room: name,
            id: cacheDigest(name),
            extension: mediaExtension(message),
            name: name,
            category: CacheCategory.documents,
          );
          await alice.register(record, null);
          await alice.file(record).writeAsBytes([1, 2]);
          final measured = (await alice.scan(room: name)).single;
          expect(measured.category, expected);
        }
      },
    );

    test(
      'selection excludes active bytes, empty copies and protected data',
      () async {
        await download(alice, 'one', 'saved', [1, 2, 3]);
        await download(alice, 'one', 'empty', []);
        final active = await download(alice, 'one', 'active', [4, 5]);
        await download(alice, 'one', 'preview', [1], partial: true);
        final report = StorageReport('alice', 'one', await alice.scan(), 4096)
          ..bytes[CacheCategory.database] = 100
          ..bytes[CacheCategory.wallpapers] = 20;
        final plan = StorageCleanup(report.files, (id) => id == active.id);
        expect(report.total, 126);
        expect(report.bytes[CacheCategory.images], 5);
        expect(plan.total, 4);
        expect(
          plan.files.map((f) => f.record.id),
          unorderedEquals([cacheDigest('saved'), cacheDigest('preview')]),
        );
        expect(plan.selectedBytes({CacheCategory.images}), 3);
        expect(
          plan.selectedBytes({
            CacheCategory.wallpapers,
            CacheCategory.database,
          }),
          0,
        );
        expect(
          plan.selectedBytes({CacheCategory.temporary, CacheCategory.images}),
          4,
        );
      },
    );

    test('duplicate removal leaves newest identical content, not merely equal-length files', () async {
      final original = await download(alice, 'one', 'old', [1, 2, 3]);
      await alice.file(original).setLastModified(DateTime.utc(2020));
      await download(alice, 'one', 'different', [1, 2, 4]);
      await download(alice, 'two', 'new', [1, 2, 3]);
      expect(await alice.duplicates(await alice.scan(room: 'one')), isEmpty);
      final duplicates = await alice.duplicates(await alice.scan());
      expect(duplicates.single.record.id, original.id);
    });

    test('auto cleanup honors per-room retention, active files and oldest-first cap', () async {
      final now = DateTime.utc(2026, 6, 9);
      Future<CacheRecord> aged(String room, int age) async {
        final r = await download(alice, room, room, [1, 2, 3]);
        await alice.file(r).setLastModified(now.subtract(Duration(days: age)));
        return r;
      }

      final active = await aged('active', 80);
      await aged('keep', 50);
      await aged('expired', 10);
      await aged('recent', 1);
      final files = await alice.scan();
      List<String> plan(int cap) => cleanupPlan(
        files,
        limit: cap,
        now: now,
        days: (room) => room == 'keep' ? 0 : 7,
        active: (id) => id == active.id,
      ).map((item) => item.record.room).toList();
      expect(plan(0), ['expired']);
      expect(plan(6), ['expired', 'keep']);
    });
  });

  group('HTTPS media resume', () {
    MediaDownloadResponse suffix({
      String range = 'bytes 4-9/10',
      int length = 6,
      String? etag,
      int expected = 10,
      String? encoding,
    }) => MediaDownloadResponse.validate(
      status: HttpStatus.partialContent,
      offset: 4,
      contentLength: length,
      expected: expected,
      range: range,
      etag: etag,
      validator: '"clip"',
      previousTotal: 10,
      encoding: encoding,
    );

    test('a range-ignoring origin restarts rather than appending', () {
      final replacement = MediaDownloadResponse.validate(
        status: HttpStatus.ok,
        offset: 4,
        contentLength: 12,
        expected: 0,
        previousTotal: 10,
        validator: '"v1"',
        etag: '"v2"',
      );
      expect(replacement.offset, 0);
      expect(replacement.total, 12);
      expect(replacement.validator, '"v2"');
      expect(() => replacement.checkLength(16, complete: true),
          throwsA(isA<HttpException>()));
    });

    test('an initial 206 must cover the entire movie even with chunked transport', () {
      MediaDownloadResponse open(String range) => MediaDownloadResponse.validate(
        status: HttpStatus.partialContent,
        offset: 0,
        contentLength: -1,
        expected: 0,
        range: range,
      );
      final response = open('bytes 0-9/10');
      expect(response.total, 10);
      expect(() => open('bytes 0-8/10'), throwsA(isA<HttpException>()));
      expect(() => open('bytes 1-9/10'), throwsA(isA<HttpException>()));
      expect(() => response.checkLength(9, complete: true),
          throwsA(isA<HttpException>()));
    });

    test('only an exact suffix of the same representation can finish', () {
      final valid = suffix();
      expect(valid.offset, 4);
      expect(valid.total, 10);
      expect(valid.validator, '"clip"');
      for (final invalid in [
        () => suffix(length: 5),
        () => suffix(length: 7),
        () => suffix(expected: 9),
        () => suffix(range: 'bytes 5-9/10'),
        () => suffix(range: 'bytes 4-8/10'),
        () => suffix(range: 'bytes 4-3/4', length: 0, expected: 0),
        () => suffix(range: 'bytes 4-10/11', length: 7, expected: 0),
        () => suffix(range: 'bytes 4-9/*'),
        () => suffix(etag: '"new"'),
        () => suffix(encoding: 'gzip'),
        () => valid.checkLength(9, complete: true),
        () => valid.checkLength(11, complete: false),
      ]) {
        expect(invalid, throwsA(isA<HttpException>()));
      }
    });

    test('an unknown response length cannot override message size', () {
      final plan = MediaDownloadResponse.validate(
        status: HttpStatus.ok,
        offset: 0,
        contentLength: -1,
        expected: 12,
        etag: 'W/"weak"',
      );
      expect(plan.validator, isNull);
      expect(plan.total, 12);
      expect(() => plan.checkLength(11, complete: true),
          throwsA(isA<HttpException>()));
      expect(() => MediaDownloadResponse.validate(
        status: HttpStatus.ok,
        offset: 0,
        contentLength: 11,
        expected: 12,
      ), throwsA(isA<HttpException>()));
    });
  });

  test('a replacement or private message cannot reuse an older download task', () {
    ChatMessage video(String url, int size, {bool once = false}) => ChatMessage(
      id: 'attachment',
      senderId: 'owner',
      type: MessageType.video,
      mediaUrl: url,
      extras: {'fileSize': size, 'viewOnce': once},
    );
    const url = 'https://res.cloudinary.com/demo/video/upload/clip.mp4';
    final manager = NChatDownloads.instance;
    final first = manager.task('chat', video(url, 10));
    expect(manager.task('chat', video(url, 10)), same(first));
    expect(manager.task('chat', video(url, 11)), isNot(same(first)));
    expect(manager.task('chat', video('$url?v=2', 10)).record.id,
        isNot(first.record.id));
    final private = video(url, 10, once: true);
    expect(manager.task('chat', private).record.id, isNot(first.record.id));
    expect(thumbnailUri(private, 320), isNull);
    expect(mediaUri(mediaReference('a' * 32)), isNull);
  });

  test('anonymous media is limited to the exact support conversation for that guest', () {
    expect(guestSupportRoom('guest12', 'support_guest12'), isTrue);
    expect(guestSupportRoom('guest12', 'support_guest123'), isFalse);
    expect(guestSupportRoom('guest12', 'guest12_peer'), isFalse);
    expect(guestSupportRoom('', 'support_'), isFalse);
  });
  test(
    'protected Hive binary payloads are counted by the stored byte length',
    () {
      final bytes = Uint8List.fromList([5, 2, 1]);
      expect(logicalBytes({'voice': bytes, 'text': 'é'}), 5 + 3 + 4 + 2);
    },
  );

  test('account-qualified inbox and message keys cannot cross accounts', () {
    final digest = cacheDigest('r1');
    expect(
      roomForKey('chat_index:alex:$digest', 'alex', row: {'id': 'r1'}),
      'r1',
    );
    expect(
      roomForKey('chat_index:alex:$digest', 'alex', row: {'id': 'r2'}),
      isNull,
    );
    expect(
      roomForKey('chat_index:alex2:$digest', 'alex', row: {'id': 'r1'}),
      isNull,
    );
    expect(roomForKey('boardRead:alex:r1', 'alex'), 'r1');
    expect(roomForKey('chat_cache_dm:123:alex', 'alex'), 'dm:123');
    expect(roomForKey('chat_cache_dm:alex2', 'alex'), isNull);
    expect(roomForKey('chatDrafts:alex', 'alex'), isNull);
    expect(roomForKey('chat_cache_:alex', 'alex'), isNull);
  });

  test('background roaming and reconnect bytes persist per account and reset selectively', () async {
    final root = await Directory.systemTemp.createTemp('nova-meter-');
    Hive.init(root.path);
    final name = HiveBox.kumaanime.boxName;
    var box = await Hive.openBox(name);
    final usage = NChatUsage.instance;
    addTearDown(() async {
      usage.allowBackgroundSync = true;
      usage.didChangeAppLifecycleState(AppLifecycleState.resumed);
      WidgetsBinding.instance.removeObserver(usage);
      await box.close();
      await root.delete(recursive: true);
    });
    usage.start();
    await usage.refreshNetwork();
    usage.allowBackgroundSync = false;
    usage.didChangeAppLifecycleState(AppLifecycleState.paused);
    expect(usage.syncPaused.value, isTrue);
    usage.network = NChatNetwork.roaming;
    usage.transfer('travel', kind: TrafficKind.media, down: 513);
    usage.transfer('home', kind: TrafficKind.messages, up: frameBytes('界'));
    usage.didChangeAppLifecycleState(AppLifecycleState.resumed);
    await usage.refreshNetwork();
    expect(usage.syncPaused.value, isFalse);
    expect(usage.network, NChatNetwork.unknown);
    usage.network = NChatNetwork.wifi;
    usage.transfer('travel', kind: TrafficKind.media, up: 1027, down: 1);
    usage.didChangeAppLifecycleState(AppLifecycleState.paused);
    await box.flush();
    await box.close();
    box = await Hive.openBox(name);
    Map<String, int> persisted(String uid) => TrafficLedger(
      box.get(NChatUsage.key(uid)) as Map?,
    ).totals(DateTime.now());
    expect(persisted('travel'), {
      'roaming': 513, 'wifi': 1028, 'background': 513,
      'media': 1541, 'up': 1027, 'down': 514,
    });
    await usage.reset('travel');
    expect(persisted('travel'), isEmpty);
    expect(usage.totals('travel'), isEmpty);
    expect(persisted('home')['messages'], 3);
  });

  test('calendar totals persist; account totals survive the 30-day window', () {
    final stats = TrafficLedger();
    final now = DateTime(2026, 1, 2);
    for (final age in [31, 7, 6, 0]) {
      stats.add(
        DateTime(now.year, now.month, now.day - age),
        NChatNetwork.wifi,
        TrafficKind.video,
        up: 3,
        down: 7,
        background: age > 0,
      );
    }
    final back = TrafficLedger(stats.snapshot());
    expect(back.totals(now, days: 1)['video'], 10);
    expect(back.totals(now, days: 7)['down'], 14);
    expect(back.totals(now, days: 30)['wifi'], 30);
    expect(back.totals(now)['background'], 30);
    expect(back.totals(now)['up'], 12);
  });

  test('only scoped chat traffic is counted; unrelated and mixed writes are excluded', () {
    expect(isNChatPayload({'path': 'chats/r/messages'}), isTrue);
    expect(isNChatPayload({'path': 'users/a/nchatSettings/account'}), isTrue);
    expect(isNChatPayload({'path': 'users/a'}), isFalse);
    expect(
      isNChatPayload({
        'writes': [
          {'path': 'chats/r'},
          {'path': 'stars/x'},
        ],
      }),
      isFalse,
    );
    expect(
      isNChatPayload({
        'writes': [
          {'path': 'calls/room'},
        ],
        'reads': [
          {'path': 'chats/r'},
        ],
      }),
      isTrue,
    );
    const text = 'é界\u{1D11E}\uD811';
    expect(frameBytes(text), utf8.encode(text).length);
  });

  test('automatic transfers fail closed on ambiguous mobile and respect saver overrides', () {
    bool allow(
      NChatNetwork network, {
      bool roaming = false,
      bool saver = false,
      bool low = false,
      bool thumb = false,
    }) => autoDownloadAllowed(
      network,
      wifi: true,
      mobile: true,
      roaming: roaming,
      saver: saver,
      lowBandwidth: low,
      thumbnail: thumb,
    );
    expect(allow(NChatNetwork.mobile), isTrue);
    expect(allow(NChatNetwork.mobile, saver: true), isFalse);
    expect(allow(NChatNetwork.cellular), isFalse);
    expect(allow(NChatNetwork.cellular, roaming: true), isTrue);
    expect(allow(NChatNetwork.unknown, roaming: true), isFalse);
    expect(allow(NChatNetwork.wifi, low: true), isFalse);
    expect(allow(NChatNetwork.wifi, low: true, thumb: true), isTrue);
  });

  test(
    'signed attachments are not rewritten and CDN videos request images only',
    () {
      ChatMessage video(String url) => ChatMessage(
        id: 'm',
        senderId: 'u',
        type: MessageType.video,
        mediaUrl: url,
      );
      const url = 'https://res.cloudinary.com/demo/video/upload/v1/demo.mp4';
      expect(thumbnailUri(video('$url?token=abc'), 240), isNull);
      expect(
        thumbnailUri(video(url), 240)?.path,
        '/demo/video/upload/w_240,so_0/v1/demo.jpg',
      );
      expect(mediaUri('file:///tmp/doc'), isNull);
      expect(mediaUri('https://127.0.0.1/img.jpg'), isNull);
      expect(mediaUri('https://user@cdn.example.com/img.jpg'), isNull);
      expect(
        mediaCategory(
          const ChatMessage(
            id: 'a',
            senderId: 'u',
            type: MessageType.audio,
            extras: {'subtype': 'voice'},
          ),
        ),
        CacheCategory.voice,
      );
    },
  );
}
