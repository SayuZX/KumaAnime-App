import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:firebase_auth/firebase_auth.dart' show FirebaseAuth, User;
import 'package:flutter/services.dart' show MethodChannel;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:kumaanime/core/commons/enums/hiveEnums.dart';
import 'package:kumaanime/core/database/nova_store.dart';
import 'package:kumaanime/core/messages/messageModels.dart';
import 'package:kumaanime/core/messages/stickerCacheService.dart';
import 'package:kumaanime/core/messages/stickerCatalogService.dart';
import 'package:kumaanime/core/messages/telegramStickerService.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/nchat/settings/controllers/settings.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/messages/androidAttachmentSheet.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatRemoteSticker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

import 'nova_capture.dart';

class _Account extends Fake implements User {
  _Account(this.uid);
  @override
  final String uid;
  @override
  bool get isAnonymous => false;
  @override
  Future<String?> getIdToken([bool forceRefresh = false]) async => 'local-$uid';
}

class _Auth extends Fake implements FirebaseAuth {
  @override
  User? currentUser = _Account('reader');
  @override
  Stream<User?> userChanges() => const Stream.empty();
}

class _Paths extends PathProviderPlatform {
  _Paths(this.folder);
  final String folder;
  @override
  Future<String?> getApplicationSupportPath() async => folder;
}

typedef _Data = Map<String, dynamic>;

_Data _pack(String name) => {
  'source': 'telegram',
  'name': name,
  'title': 'Night Owls',
  'stickers': [
    {
      'file_id': 'video_1',
      'file_unique_id': 'unique',
      'thumbnail_file_id': 'preview',
      'is_video': true,
    },
    {'file_id': 'owl_static', 'file_unique_id': 'unique2'},
  ],
};

http.Response _reply(_Data result) => http.Response.bytes(
  utf8.encode(jsonEncode({'ok': true, 'result': result})),
  200,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  FlutterSecureStorage.setMockInitialValues({});
  setUpAll(loadNovaFonts);
  late _Auth auth;
  late Box box;
  late NovaStore store;
  late TelegramStickerService service;
  late StickerCatalogService catalog;
  late Future<http.Response> Function(_Data) handler;
  late Future<http.Response> Function(String, _Data) post;
  final writes = <_Data>[];
  final remote = <String, _Data>{};
  String? member() => auth.currentUser?.uid;
  TelegramStickerService create() => TelegramStickerService(
    store: store,
    memberUid: member,
    post: (op, payload) => post(op, payload),
  );

  setUp(() async {
    auth = _Auth();
    writes.clear();
    remote.clear();
    box = await Hive.openBox(HiveBox.kumaanime.boxName, bytes: Uint8List(0));
    NChatSettings.instance.attach(box, null);
    store = NovaStore(
      auth: auth,
      client: () => MockClient((request) async {
        final payload = jsonDecode(utf8.decode(request.bodyBytes)) as _Data;
        if (payload['writes'] case [final _Data data]) writes.add(data);
        return handler(payload);
      }),
    );
    handler = (payload) async {
      if (payload['writes'] case [final _Data mutation]) {
        final path = mutation['path'] as String;
        if (mutation['op'] == 'delete') {
          remote.remove(path);
        } else {
          remote[path] = mutation['data'];
        }
        return _reply({'ok': true});
      }
      return _reply({
        'docs': [
          for (final entry in remote.entries)
            if (entry.key.startsWith('${payload['path']}/'))
              {'path': entry.key, 'data': entry.value, 'version': '1'},
        ],
      });
    };
    post = (op, data) async {
      if (op != 'stickers/set') return http.Response('', 404);
      return _reply(_pack(data['name']));
    };
    service = create();
    catalog = StickerCatalogService(memberUid: member);
  });

  tearDown(() async {
    NChatSettings.instance.detach();
    await store.close();
    await Hive.close();
  });

  test(
    'only bare names and complete Telegram pack URLs are eligible',
    () async {
      final name = 'a' * 64;
      for (final value in [
        name,
        't.me/addstickers/$name',
        'https://telegram.me/addstickers/$name/?start=1',
      ]) {
        expect(TelegramStickerService.normalizePackName(value), name);
      }
      for (final value in [
        '',
        '${name}a',
        'https://example.org/addstickers/pack',
        'two words',
        'bad/name',
        'https://t.me/addstickers/pack/more',
        't.me/addstickers/abc%2F',
        '__telegram_recent__',
      ]) {
        expect(await service.importPack(value), StickerPackError.invalidName);
      }
      expect(writes, isEmpty);
    },
  );

  test('invalid upstream or a refused mutation cannot publish a pack or remove the prior version', () async {
    final valid = post;
    for (final result in [
      _pack('Other'),
      {..._pack('Owls'), 'stickers': []},
      {
        ..._pack('Owls'),
        'stickers': [
          {'file_id': '../bad', 'file_unique_id': 'u'},
        ],
      },
    ]) {
      post = (_, _) async => _reply(result);
      expect(await service.importPack('Owls'), StickerPackError.failed);
    }
    expect(writes, isEmpty);
    post = valid;
    final success = handler;
    handler = (_) async => http.Response(
      '{"error":{"code":"failed-precondition","message":"sticker_pack_limit"}}',
      412,
    );
    expect(await service.importPack('Owls'), StickerPackError.limit);
    expect(service.packs, isEmpty);
    expect(box.containsKey('telegram_sticker_packs:reader'), isFalse);
    handler = success;
    expect(await service.importPack('Owls'), isNull);
    expect(await service.importPack('Owls'), isNull);
    expect(service.packs.single.title, 'Night Owls');
    handler = (_) async => _reply({'ok': false});
    expect(await service.removePack('Owls'), StickerPackError.failed);
    expect(service.packs.single.name, 'Owls');
    final restarted = create();
    await restarted.load();
    expect(restarted.packs.single.stickers.first.url, 'tg:video_1');
  });

  test(
    'a replaced account cannot import, see recents or mutate the former owner',
    () async {
      await catalog.load();
      expect(await service.importPack('Original'), isNull);
      await catalog.addRecent(service.packs.single.stickers.first);
      final late = Completer<http.Response>();
      final started = Completer<void>();
      post = (_, _) {
        started.complete();
        return late.future;
      };
      final importing = service.importPack('Slow');
      await started.future;
      auth.currentUser = _Account('other');
      expect(service.packs, isEmpty);
      expect(catalog.recents, isEmpty);
      await Future.wait([service.load(), catalog.load()]);
      late.complete(_reply(_pack('Slow')));
      expect(await importing, StickerPackError.changedAccount);
      expect(writes.single['path'], 'users/reader/stickerPacks/Original');
      expect(catalog.recents, isEmpty);
      expect(await catalog.clearRecents(), isTrue);
      auth.currentUser = _Account('reader');
      await catalog.load();
      expect(catalog.recents.single.url, 'tg:video_1');
      auth.currentUser = null;
      expect(
        await service.importPack('NoSession'),
        StickerPackError.changedAccount,
      );
    },
  );

  test('rotation resolves by pack and unique ID on a recipient with no imported packs', () async {
    var lookups = 0;
    post = (operation, body) async {
      lookups++;
      final updated = _pack(body['name']);
      final first = (updated['stickers'] as List).first as Map;
      first['file_id'] = 'rotated';
      first['thumbnail_file_id'] = 'next_preview';
      return _reply(updated);
    };
    final files = await Future.wait([
      service.renewFile('Owls', 'unique', preview: true),
      service.renewFile('Owls', 'unique', preview: false),
      service.renewFile('Owls', 'unknown', preview: false),
    ]);
    expect(files, ['next_preview', 'rotated', null]);
    expect(lookups, 1);
    expect(service.packs, isEmpty);
    expect(writes, isEmpty);
    expect(box.containsKey('telegram_sticker_packs:reader'), isFalse);
  });

  test('restore reconciles confirmed deletions, retaining legacy packs and offline data', () async {
    await box.put('telegram_sticker_packs:reader', [
      _pack('Legacy'),
      {..._pack('Old'), 'synced': true},
    ]);
    final normal = handler;
    handler = (_) async => http.Response('', 503);
    expect(await service.restoreFromCloud(), isFalse);
    expect(service.packs.map((p) => p.name), ['Legacy', 'Old']);
    handler = normal;
    remote['users/reader/stickerPacks/New'] = _pack('New');
    expect(await service.restoreFromCloud(), isTrue);
    expect(service.packs.map((p) => p.name), ['New', 'Legacy']);
    remote.clear();
    expect(await service.restoreFromCloud(), isTrue);
    expect(service.packs.single.name, 'Legacy');
    final stale = Completer<http.Response>();
    final read = Completer<void>();
    handler = (data) {
      if (data.containsKey('writes')) return normal(data);
      read.complete();
      return stale.future;
    };
    final restore = service.restoreFromCloud();
    await read.future;
    expect(await service.importPack('Fresh'), isNull);
    stale.complete(_reply({'docs': []}));
    expect(await restore, isFalse);
    expect(service.packs.first.name, 'Fresh');
  });

  test(
    'gateway-only links, shared downloads and long IDs survive a cold renderer',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'nova-sticker-cache-',
      );
      final paths = PathProviderPlatform.instance;
      PathProviderPlatform.instance = _Paths(directory.path);
      addTearDown(() async {
        PathProviderPlatform.instance = paths;
        await directory.delete(recursive: true);
      });
      post = (_, _) async =>
          http.Response('{"ok":true,"path":"https://example.org/a.webp"}', 200);
      expect(await service.resolve('tg:full'), isNull);
      post = (_, _) async =>
          http.Response('{"ok":true,"path":"stickers/file/secure.webp"}', 200);
      final ids = ['x' * 512, 'second', 'third'];
      var downloads = 0;
      final bytes = await File('lib/assets/images/ghost.png').readAsBytes();
      final cache = StickerCacheService.instance;
      await http.runWithClient(
        () async {
          final files = await Future.wait(
            [...ids, ids.first].map((id) => cache.ensureCached(id, service)),
          );
          expect(files.toSet(), hasLength(3));
          expect(downloads, 3);
          for (final id in ids) {
            final file = await cache.localPathFor(id);
            expect(await File(file!).readAsBytes(), bytes);
          }
        },
        () => MockClient((request) async {
          downloads++;
          return http.Response.bytes(bytes, 200);
        }),
      );
    },
  );

  testWidgets(
    'empty composer imports a long link, previews a thumbnail, sends the original, removes and clears',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(375, 342);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      addTearDown(tester.view.reset);
      final loc = lookupAppLocalizations(const Locale('id'));
      final picked = <(MessageType, String)>[];
      final file = File('lib/assets/images/broken_heart.png').absolute.path;
      final other = File('lib/assets/images/ghost.png').absolute.path;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/shared_preferences'),
        (call) async => <String, Object>{},
      );
      await box.put('sticker_local_cache', {
        'preview': file,
        'owl_static': other,
      });
      await tester.pumpWidget(
        MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: AppTheme.build(AppColors.dark),
          locale: const Locale('id'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: const [
            AppLocalizations.delegate,
            ...GlobalMaterialLocalizations.delegates,
          ],
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(disableAnimations: true),
            child: child!,
          ),
          home: Scaffold(
            body: AndroidAttachmentSheet(
              telegram: service,
              catalog: catalog,
              onEmojiPicked: (_) {},
              onResult: (type, url) => picked.add((type, url)),
            ),
          ),
        ),
      );
      Future<void> renderTray() async {
        await tester.pump();
        for (var i = 0; i < 20; i++) {
          await tester.runAsync(() => File(file).exists());
          await tester.pump(const Duration(milliseconds: 40));
          if (!service.busy && !tester.binding.hasScheduledFrame &&
              find.byType(AppLoading).evaluate().isEmpty &&
              find.byType(CircularProgressIndicator).evaluate().isEmpty) break;
        }
      }

      Future<void> tap(Finder control) async {
        await tester.ensureVisible(control);
        await tester.pump();
        await tester.tap(control);
        await renderTray();
      }

      await tap(find.text(loc.msgTabStickers));
      expect(find.text(loc.msgStickerPackEmpty), findsOneWidget);
      await tap(find.bySemanticsLabel('Kirim stiker Kelinci melompat'));
      expect(picked.single, (MessageType.sticker, 'nchat.bunny.jump.v1'));
      picked.clear();
      await tap(find.bySemanticsLabel('Kirim stiker Kelinci melambai'));
      expect(picked.single, (MessageType.sticker, 'nchat.bunny.wave.v1'));
      picked.clear();
      await tap(find.bySemanticsLabel('Kirim stiker Kelinci melambai (Nova)'));
      expect(picked.single, (MessageType.sticker, 'nova:greeting/waving'));
      picked.clear();
      await tap(find.text(loc.msgStickerPackImport));
      final input = find.byType(TextField);
      await tester.enterText(
        input,
        'https://invalid.example/addstickers/Wrong',
      );
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(find.text(loc.msgStickerPackInvalid), findsOneWidget);
      expect(writes, isEmpty);
      final name = 'Owl${'s' * 61}';
      await tester.enterText(input, 'https://t.me/addstickers/$name');
      await tester.pumpAndSettle();
      await captureNova(tester, 'telegram-import');
      await tester.runAsync(
        () => Future.wait([
          NChatRemoteSticker.preload('tg:preview', telegram: service),
          NChatRemoteSticker.preload('tg:owl_static', telegram: service),
        ]),
      );
      await tap(find.text(loc.msgStickerPackImport).last);
      expect(find.text('Night Owls'), findsOneWidget);
      expect(writes.single['path'], 'users/reader/stickerPacks/$name');
      expect(catalog.recents, isEmpty);
      expect(find.byTooltip(loc.msgStickerPackImport), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsNothing);
      final previews = find.descendant(of: find.byType(NChatRemoteSticker), matching: find.byType(RawImage));
      for (var i = 0; i < 30; i++) {
        if (previews.evaluate().length >= 3 && previews.evaluate().every((e) => (e.widget as RawImage).image != null)) break;
        await tester.runAsync(() => File(file).readAsBytes());
        await tester.pump(const Duration(milliseconds: 35));
      }
      expect(previews.evaluate().where((e) => (e.widget as RawImage).image != null), hasLength(3));
      await captureNova(tester, 'telegram-composer');
      tester.view.physicalSize = const Size(640, 164);
      await renderTray();
      await tester.drag(find.text('Night Owls'), const Offset(0, -110));
      await renderTray();
      await captureNova(tester, 'telegram-landscape');
      final tile = find.byWidgetPredicate(
        (w) =>
            w is NChatRemoteSticker &&
            w.reference == 'tg:video_1' && w.thumbnail == 'tg:preview' &&
            w.size > 30,
      );
      expect(
        find.descendant(of: tile, matching: find.byType(Image)),
        findsOneWidget,
      );
      await tap(tile);
      expect(picked, [(MessageType.sticker, 'tg:video_1')]);
      tester.view.physicalSize = const Size(375, 342);
      await renderTray();
      expect(catalog.recents.single.url, 'tg:video_1');
      expect(catalog.recents.single.metadata, containsPair('stickerId', 'unique'));
      expect(catalog.recents.single.metadata, containsPair('packId', name));
      expect(catalog.recents.single.metadata, containsPair('thumbnail', 'tg:preview'));
      await tap(find.byTooltip(loc.nfwdRemove('Night Owls')));
      await tap(find.text(loc.friendsRemove));
      expect(service.packs, isEmpty);
      expect(remote, isEmpty);
      expect(catalog.recents.single.url, 'tg:video_1');
      await tap(find.byTooltip(loc.msgStickerClear));
      await tap(find.text(loc.msgStickerClear));
      expect(catalog.recents, isEmpty);
      expect(box.containsKey('sticker_catalog_recents:reader'), isFalse);
      expect(find.text(loc.msgStickerPackEmpty), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}
