import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:kumaanime/core/app/runtimeDatas.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/nchat/media/local_media.dart';
import 'package:kumaanime/features/nchat/media/preferences.dart';
import 'package:kumaanime/features/nchat/media/reference.dart';
import 'package:kumaanime/features/nchat/settings/controllers/settings.dart';
import 'package:kumaanime/features/nchat/settings/storage/cache.dart';
import 'package:kumaanime/features/nchat/settings/storage/controls.dart';
import 'package:kumaanime/features/nchat/settings/storage/inventory.dart';
import 'package:kumaanime/features/nchat/settings/storage/media_policy.dart';
import 'package:kumaanime/features/nchat/settings/storage/originals_index.dart';
import 'package:kumaanime/features/nchat/settings/storage/storage_page.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

import 'nova_capture.dart';

void main() {
  late Directory root;
  late LocalMedia vault;
  late Box box;
  late File pixels, note;
  late String checksum;
  late MediaEntry photo, copy, document;

  Future<MediaEntry> save(
    String room,
    String id,
    String name, {
    bool image = true,
    bool pending = false,
  }) async {
    return vault.persist(
      room: room,
      id: attachmentId(vault.owner, room, id),
      messageId: pending ? '' : id,
      metadata: {
        'type': image ? 'image' : 'file',
        'fileName': name,
        'senderId': vault.owner,
      },
      checksum: image
          ? checksum
          : (await sha256.bind(note.openRead()).single).toString(),
      source: image ? pixels : note,
      sent: true,
    );
  }

  setUp(() async {
    root = await Directory.systemTemp.createTemp('nova-media-settings-');
    Hive.init(root.path);
    box = await Hive.openBox('settings');
    vault = await LocalMedia.open('alice', support: root);
    pixels = File('lib/assets/icons/logo.png');
    note = await File('${root.path}/note.txt')
        .writeAsString('Meeting: 10 December, 9:45');
    checksum = (await sha256.bind(pixels.openRead()).single).toString();
    photo = await save('design', 'first', 'Brand.png');
    copy = await save('design', 'second', 'Launch.png');
    document = await save('design', 'notes', 'Meeting.txt', image: false);
    await vault.markBackedUp(document.id, document.checksum);
  });

  tearDown(() async {
    await Hive.close();
    await root.delete(recursive: true);
  });

  test('cache cleanup never targets private bytes and room totals count physical copies once', () async {
    final other = await save('marketing', 'team', 'Brand.png');
    final cache = ChatCache(vault.owner, root, box);
    await cache.prepare();
    final preview = CacheRecord(
      room: 'design',
      id: cacheDigest('preview'),
      extension: 'jpg',
      name: 'Brand.png',
      category: CacheCategory.thumbnails,
    );
    await cache.register(preview, null);
    await cache.file(preview).writeAsBytes([1, 2, 3]);
    await cache.file(preview, partial: true).writeAsBytes([4, 5]);
    final stagingId = attachmentId(vault.owner, 'design', 'in-progress');
    final dir = await vault.staging(stagingId);
    final part = await File('${dir.path}/download.part')
        .writeAsBytes([1, 2, 3, 4]);
    final index = await OriginalsIndex.load(vault);
    final report = StorageReport(
      vault.owner,
      null,
      await cache.scan(),
      null,
      originals: index,
    );
    expect(index.bytes[OriginalKind.images], 2 * photo.size);
    expect(index.bytes[OriginalKind.documents], document.size);
    expect(index.shared(copy), isTrue);
    expect(index.repeated(other), isTrue);
    expect(index.shared(other), isFalse);
    expect(report.rooms, {
      'design': photo.size + document.size + 5,
      'marketing': other.size,
    });
    expect(index.stagingBytes, 4);
    expect(report.total, photo.size + other.size + document.size + 5 + 4);
    final plan = StorageCleanup(report.files, (_) => false);
    expect(plan.total, 5);
    for (final item in plan.files) {
      expect(await cache.remove(item, allowed: () => true), isTrue);
    }
    expect(await cache.scan(), isEmpty);
    expect(await part.readAsBytes(), [1, 2, 3, 4]);
    await vault.clearStaging(stagingId, finished: true);
    expect(await vault.stagingBytes(), 0);
    for (final item in [photo, copy, document, other]) {
      final local = await vault.find(item.room, item.id);
      expect(
        (await sha256.bind(local!.openRead()).single).toString(),
        item.checksum,
      );
    }
    expect(
      () => StorageReport('bob', null, const [], null, originals: index),
      throwsArgumentError,
    );
    expect(
      () => StorageReport(
        vault.owner,
        'design',
        const [],
        null,
        originals: index,
      ),
      throwsArgumentError,
    );
    final room = await OriginalsIndex.load(vault, room: 'design');
    expect(room.total, photo.size + document.size);
    expect(
      await vault.remove(room.present.singleWhere((e) => e.id == copy.id)),
      isTrue,
    );
    final updated = await OriginalsIndex.load(vault, room: 'design');
    expect(updated.total, room.total);
    expect(updated.missing.single.id, copy.id);
    expect(updated.repeated(photo), isFalse);
    expect(
      await vault.remove(updated.present.singleWhere((e) => e.id == photo.id)),
      isTrue,
    );
    expect(await photo.file.exists(), isFalse);
    expect(await other.file.exists(), isTrue);
    expect(
      (await OriginalsIndex.load(vault)).total,
      document.size + other.size,
    );
  });

  Future<void> show(
    WidgetTester tester,
    Widget body, {
    String language = 'en',
    double scale = 1,
    Size size = const Size(375, 812),
  }) async {
    final old = appTheme;
    appTheme = language == 'id' ? AppColors.light : AppColors.dark;
    addTearDown(() => appTheme = old);
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: AppTheme.build(appTheme),
        locale: Locale(language),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: const [
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: TextScaler.linear(scale),
            disableAnimations: true,
            padding: const EdgeInsets.only(top: 24, bottom: 28),
            viewPadding: const EdgeInsets.only(top: 24, bottom: 28),
          ),
          child: AppNotificationHost(child: child!),
        ),
        home: body,
      ),
    );
    await tester.pumpAndSettle();
  }

  Widget browser(
    OriginalsIndex index,
    OriginalOrder order, {
    required Future<void> Function() refresh,
  }) => Builder(
    builder: (context) => Scaffold(
      appBar: FluentAppBar(title: AppLocalizations.of(context).nstoreOriginals),
      body: SafeArea(
        top: false,
        child: OriginalMediaList(
          index: index,
          names: const {'design': 'Studio'},
          order: order,
          active: () => vault.owner == 'alice',
          onRefresh: refresh,
        ),
      ),
    ),
  );

  testWidgets(
    'originals contribute to usage but never to the clear-cache selection',
    (tester) async {
      await tester.runAsync(loadNovaFonts);
      final index = (await tester.runAsync(
        () => OriginalsIndex.load(vault, room: 'design'),
      ))!;
      final report = StorageReport(
        vault.owner,
        'design',
        const [],
        723 * mib,
        originals: index,
      )..names['design'] = 'Studio';
      final loc = lookupAppLocalizations(const Locale('en'));
      await show(
        tester,
        NChatStorageView(
          report: report,
          onRefresh: () => fail('Nothing to clear'),
          onRemove: (_) => fail('No cache files'),
        ),
      );
      final indicator = tester.widget<NovaStorageIndicator>(
        find.byType(NovaStorageIndicator),
      );
      expect(report.total, photo.size + document.size);
      expect(indicator.parts.map((part) => part.$1), [
        photo.size,
        document.size,
      ]);
      await captureNova(tester, 'storage-private-summary');
      await tester.ensureVisible(find.text(loc.nstoreClearAll));
      await tester.pumpAndSettle();
      final clear = find.ancestor(
        of: find.text(loc.nstoreClearAll),
        matching: find.byType(AppPressable),
      );
      expect(tester.widget<AppPressable>(clear).enabled, isFalse);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'local files can be filtered and multi-selected but risky removal requires explicit approval',
    (tester) async {
      await tester.runAsync(loadNovaFonts);
      final index = (await tester.runAsync(() => OriginalsIndex.load(vault)))!;
      final loc = lookupAppLocalizations(const Locale('en'));
      await show(
        tester,
        browser(
          index,
          OriginalOrder.largest,
          refresh: () async => fail('Cancelled deletion'),
        ),
      );
      expect(
        tester.getTopLeft(find.text('Meeting.txt')).dy,
        greaterThan(tester.getTopLeft(find.text('Brand.png')).dy),
      );
      expect(find.textContaining(loc.nstoreBackupOk), findsOneWidget);
      await captureNova(tester, 'storage-local-files');
      await tester.tap(find.text(loc.ncFilter));
      await tester.pumpAndSettle();
      await tester.tap(find.text(loc.nstoreImages));
      await tester.pumpAndSettle();
      expect(find.text('Meeting.txt'), findsNothing);
      await tester.tap(find.text('Launch.png'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Brand.png'));
      await tester.pumpAndSettle();
      expect(find.text(loc.ncSelected(2)), findsOneWidget);
      await tester.tap(find.byTooltip(loc.nstoreDeleteSelected));
      await tester.pumpAndSettle();
      expect(find.text(loc.nstoreLoss), findsOneWidget);
      await captureNova(tester, 'storage-originals-confirm');
      await tester.tap(find.text(loc.ncCancel));
      await tester.pumpAndSettle();
      expect(find.text(loc.nstoreLoss), findsNothing);
      expect(
        (await tester.runAsync(vault.entries))!.map((e) => e.id),
        containsAll([photo.id, copy.id]),
      );
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('only true duplicates appear and pending files stay protected', (
    tester,
  ) async {
    await tester.runAsync(
      () => save('design', 'pending', 'Outbox.png', pending: true),
    );
    final index = (await tester.runAsync(() => OriginalsIndex.load(vault)))!;
    Future<void> refresh() async => fail('Browsing must not change files');
    await show(
      tester,
      browser(index, OriginalOrder.duplicates, refresh: refresh),
    );
    expect(find.text('Outbox.png'), findsNothing);
    expect(find.text('Meeting.txt'), findsNothing);
    expect(find.text('Launch.png'), findsOneWidget);
    expect(find.text('Brand.png'), findsOneWidget);
    await show(tester, browser(index, OriginalOrder.recent, refresh: refresh));
    await tester.tap(find.text('Outbox.png'));
    await tester.pumpAndSettle();
    expect(find.textContaining('selected'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
    'recovery offers backup for removed sender originals, never an unusable download',
    (tester) async {
      await tester.runAsync(loadNovaFonts);
      final index = (await tester.runAsync(() async {
        final current = (await vault.entries()).singleWhere(
          (item) => item.id == document.id,
        );
        expect(await vault.remove(current), isTrue);
        return OriginalsIndex.load(vault);
      }))!;
      final loc = lookupAppLocalizations(const Locale('id'));
      await show(
        tester,
        browser(
          index,
          OriginalOrder.missing,
          refresh: () async => fail('Cancelled restore'),
        ),
        size: const Size(320, 640),
        language: 'id',
        scale: 2,
      );
      await tester.tap(find.text('Meeting.txt'));
      await tester.pumpAndSettle();
      expect(find.text(loc.nstoreRestoreMedia), findsOneWidget);
      expect(find.text(loc.nstoreDownloadAgain), findsNothing);
      expect(find.text(loc.ncmRequestResend), findsNothing);
      expect(tester.takeException(), isNull);
      await captureNova(tester, 'storage-recovery-id-200');
      await tester.ensureVisible(find.text(loc.ncCancel));
      await tester.tap(find.text(loc.ncCancel));
      await tester.pumpAndSettle();
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'upload controls change stored quality, metadata and gallery consent',
    (tester) async {
      await tester.runAsync(loadNovaFonts);
      // Widget callbacks run on the test clock. Use Hive's in-memory backend
      // here; file-backed preference persistence is covered by the restart test.
      final preferences = await Hive.openBox(
        'widget-settings',
        bytes: Uint8List(0),
      );
      final settings = NChatSettings()..attach(preferences, null);
      addTearDown(settings.dispose);
      expect(await settings.update({'saveToGallery': true}), isTrue);
      final loc = lookupAppLocalizations(const Locale('en'));
      Widget page() => Scaffold(
        appBar: FluentAppBar(title: loc.nstoreData, showBack: false),
        body: ListenableBuilder(
          listenable: settings,
          builder: (_, child) => UsageBody(
            children: [
              UploadPreferences(settings: settings, gallerySupported: true),
            ],
          ),
        ),
      );
      await show(tester, page());
      for (final (label, next) in [
        (loc.nstoreImageQuality, loc.ncmHd),
        (loc.nstoreVideoQuality, loc.ncmNatural),
      ]) {
        await tester.tap(find.text(label));
        await tester.pumpAndSettle();
        await tester.tap(
          find.descendant(
            of: find.byType(BottomSheet),
            matching: find.text(next),
          ),
        );
        await tester.pumpAndSettle();
      }
      for (final label in [loc.nstoreMetadata, loc.nstoreGallery]) {
        await tester.tap(find.text(label));
        await tester.pumpAndSettle();
      }
      await captureNova(tester, 'storage-upload-preferences');
      await tester.pumpWidget(const SizedBox.shrink());
      settings.detach();
      settings.attach(preferences, null);
      expect(
        MediaPreferences.resolveQuality(settings, 'design', video: false),
        1,
      );
      expect(
        MediaPreferences.resolveQuality(settings, 'design', video: true),
        2,
      );
      expect(settings.flag('saveToGallery'), isFalse);
      expect(settings.flag('stripMetadata'), isTrue);
      for (final size in [const Size(320, 640), const Size(844, 390)]) {
        await show(tester, page(), language: 'id', scale: 2, size: size);
        final footer = find.text(
          lookupAppLocalizations(const Locale('id')).nstoreGalleryNote,
        );
        await tester.ensureVisible(footer);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
      }
    },
  );
}
