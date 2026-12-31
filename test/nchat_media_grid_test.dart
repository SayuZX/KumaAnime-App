import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data' show Uint8List;

import 'package:firebase_auth_platform_interface/firebase_auth_platform_interface.dart'
    show InternalUserInfo;
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_core_platform_interface/test.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:image/image.dart' as image;
import 'package:kumaanime/core/app/firebaseBootstrap.dart';
import 'package:kumaanime/core/app/runtimeDatas.dart';
import 'package:kumaanime/core/data/types.dart';
import 'package:kumaanime/core/database/nova_store.dart';
import 'package:kumaanime/core/messages/messageModels.dart';
import 'package:kumaanime/core/messages/nchatModels.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/nchat/chat_info/widgets/group_details.dart';
import 'package:kumaanime/features/nchat/chat_info/widgets/info_scaffold.dart';
import 'package:kumaanime/features/nchat/chat_info/widgets/media/media_grid.dart';
import 'package:kumaanime/features/nchat/chat_info/widgets/media/media_viewport.dart';
import 'package:kumaanime/features/nchat/chat_info/widgets/media/media_index.dart';
import 'package:kumaanime/features/nchat/chat_info/widgets/media/media_toolbar.dart';
import 'package:kumaanime/features/nchat/media/preparation.dart';
import 'package:kumaanime/features/nchat/media/reference.dart';
import 'package:kumaanime/features/nchat/performance/performance.dart';
import 'package:kumaanime/features/nchat/settings/controllers/settings.dart';
import 'package:kumaanime/features/nchat/settings/repositories/settings_repository.dart';
import 'package:kumaanime/features/nchat/settings/storage/data_page.dart';
import 'package:kumaanime/features/nchat/settings/storage/usage.dart';
import 'package:kumaanime/features/nchat/settings/storage/downloads.dart';
import 'package:kumaanime/features/nchat/chat_room/widgets/media/media_bubble.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatBubbles.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

import 'nova_capture.dart';

class _CachePaths extends PathProviderPlatform {
  _CachePaths(this.path);
  final String path;
  @override
  Future<String?> getTemporaryPath() async => path;
  @override
  Future<String?> getApplicationSupportPath() async => path;
}

class _CacheOwner extends MockFirebaseApp {
  @override
  Future<List<CoreInitializeResponse>> initializeCore() async {
    final apps = await super.initializeCore();
    final user = InternalUserInfo(
      uid: 'reader',
      isAnonymous: false,
      isEmailVerified: true,
    );
    apps.single.pluginConstants['plugins.flutter.io/firebase_auth'] = {
      'APP_CURRENT_USER': [user.encode(), <Object?>[]],
    };
    return apps;
  }
}

const _room = 'club';
final _photos = [
  for (final (i, type) in [
    MessageType.image,
    MessageType.video,
    MessageType.gif,
  ].indexed)
    ChatMessage(
      id: 'image-$i',
      senderId: 'reader',
      type: type,
      createdAt: DateTime(2026, i == 2 ? 8 : 9, 10),
      mediaUrl: 'https://cdn.example.org/$i',
      extras: const {'duration': 45},
    ),
];

Future<ImageProvider> _cache(
  ChatMessage message,
  String source, {
  bool thumbnail = true,
}) async {
  final manager = NChatDownloads.instance;
  final cache = await manager.cacheFor('reader');
  final task = manager.task(_room, message, thumbnail: thumbnail);
  await task.cached;
  await cache.register(task.record, null);
  final file = cache.file(task.record);
  await File('lib/assets/images/$source').copy(file.path);
  expect((await task.cached)?.path, file.path);
  return ResizeImage.resizeIfNeeded(
    manager.thumbnailWidth(_room),
    null,
    FileImage(file),
  );
}

Widget _app(Widget page, {bool reduced = true}) => MaterialApp(
  debugShowCheckedModeBanner: false,
  locale: const Locale('en'),
  theme: AppTheme.build(appTheme),
  supportedLocales: AppLocalizations.supportedLocales,
  localizationsDelegates: const [
    AppLocalizations.delegate,
    ...GlobalMaterialLocalizations.delegates,
  ],
  builder: (context, child) => MediaQuery(
    data: MediaQuery.of(context).copyWith(
      padding: const EdgeInsets.only(top: 24, bottom: 24),
      disableAnimations: reduced,
    ),
    child: child!,
  ),
  home: page,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final paths = PathProviderPlatform.instance;
  final theme = appTheme;
  final settings = currentUserSettings;
  final initialized = FirebaseBootstrap.initialized;
  late Directory root;
  late List<ImageProvider> previews;
  late ImageProvider full;
  setUpAll(() async {
    await loadNovaFonts();
    TestFirebaseCoreHostApi.setUp(_CacheOwner());
    await Firebase.initializeApp();
    FirebaseBootstrap.initialized = true;
    currentUserSettings = SettingsModal(darkMode: true);
    appTheme = AppColors.dark;
    root = await Directory.systemTemp.createTemp('nova-media-');
    PathProviderPlatform.instance = _CachePaths(root.path);
    Hive.init(root.path);
    final manager = NChatDownloads.instance;
    final cache = await manager.cacheFor('reader');
    await cache.prepare();
    previews = [
      await _cache(_photos.first, 'mitsuha.jpg'),
      await _cache(_photos[1], 'profile_banner.jpg'),
      await _cache(_photos.last, 'chisato.jpeg'),
    ];
    // A lookup started inside a widget's fake clock cannot be awaited from
    // another test's runAsync zone. Seed the original with the previews.
    full = await _cache(_photos.first, 'owner.webp', thumbnail: false);
  });
  tearDownAll(() async {
    FirebaseBootstrap.initialized = initialized;
    TestFirebaseCoreHostApi.setUp(null);
    currentUserSettings = settings;
    appTheme = theme;
    PathProviderPlatform.instance = paths;
    await Hive.close();
    await root.delete(recursive: true);
  });

  testWidgets('data controls persist and gate actual media across network changes', (tester) async {
    final prefs = NChatSettings.instance;
    final usage = NChatUsage.instance;
    final downloads = NChatDownloads.instance;
    final box = await Hive.openBox('data-controls', bytes: Uint8List(0));
    final previousNetwork = usage.network;
    usage.syncPaused.value = true;
    addTearDown(() async {
      prefs.detach();
      await NovaStore.instance.close();
      await box.close();
      usage.syncPaused.value = false;
      usage.network = previousNetwork;
    });
    const uid = 'reader';
    await box.put('nchat_settings_v1:$uid', {
      'version': 1,
      // The widget clock and disk mtimes differ; this test must not expire
      // the previews shared with the gallery scenarios.
      'device': {'account': {'autoCleanup': false}},
      'records': {
        'account': const SettingsRecord(1, {'autoMobile': true}).encode(),
        'room_travel': const SettingsRecord(1, {'autoRoaming': true}).encode(),
      },
    });
    prefs.attach(box, uid);
    final loc = lookupAppLocalizations(const Locale('en'));
    await tester.pumpWidget(_app(const NChatDataPage()));
    await tester.pumpAndSettle();
    Future<void> tap(String text) async {
      final target = find.text(text);
      await tester.ensureVisible(target);
      await tester.pumpAndSettle();
      await tester.tap(target);
      await tester.pumpAndSettle();
    }
    final message = ChatMessage(
      id: 'incoming', senderId: 'peer', type: MessageType.image,
      mediaUrl: mediaReference('a' * 32), extras: const {'fileSize': 1024},
    );
    final incoming = (await tester.runAsync(() async {
      final task = downloads.task('travel', message);
      await task.cached;
      return task;
    }))!;
    usage.network = NChatNetwork.unknown;
    expect(incoming.autoReceiveAllowed, isFalse);
    usage.network = NChatNetwork.mobile;
    expect(incoming.autoReceiveAllowed, isTrue);
    usage.network = NChatNetwork.roaming;
    expect(incoming.autoReceiveAllowed, isTrue);
    final other = (await tester.runAsync(() async {
      final task = downloads.task('home', message);
      await task.cached;
      return task;
    }))!;
    expect(other.autoReceiveAllowed, isFalse);
    usage.network = NChatNetwork.cellular;
    expect(incoming.autoReceiveAllowed, isTrue);
    expect(other.autoReceiveAllowed, isFalse);
    await tap(loc.nstoreSaver);
    expect(incoming.autoReceiveAllowed, isFalse);
    expect(downloads.thumbnailWidth('travel'), 240);
    usage.network = NChatNetwork.wifi;
    expect(incoming.autoReceiveAllowed, isTrue);
    await tap(loc.nstoreLowBandwidth);
    expect(incoming.autoReceiveAllowed, isFalse);
    expect(downloads.thumbnailWidth('travel'), 160);
    await tap(loc.nstoreImageQuality);
    await tap(loc.ncmHd);
    await tap(loc.nstoreMetadata);
    await tester.pumpWidget(const SizedBox.shrink());
    prefs.detach();
    await tester.pump();
    prefs.attach(box, uid);
    expect(incoming.autoReceiveAllowed, isFalse);
    expect(downloads.thumbnailWidth('travel'), 160);
    await tester.runAsync(() async {
      final frame = image.Image(width: 80, height: 1330);
      frame.exif.imageIfd.make = 'Private camera';
      final original = image.encodeJpg(frame);
      final source = await File('${root.path}/photo.jpg').writeAsBytes(original);
      final metadata = <String, dynamic>{};
      final prepared = await MediaPreparation.prepare(
        source, Directory('${root.path}/staging'),
        const ChatMessage(id: 'outgoing', senderId: uid, type: MessageType.image),
        original: false, room: 'travel', metadata: metadata, active: () => true,
      );
      final bytes = await prepared.readAsBytes();
      expect(metadata['mediaQuality'], 'hd');
      expect(metadata['fileSize'], bytes.length);
      final encoded = image.decodeJpg(bytes)!;
      expect(encoded.height, frame.height);
      expect(encoded.exif.imageIfd.make, isNull);
      expect(await source.readAsBytes(), original);
    });
    await prefs.update({'lowBandwidth': false, 'dataSaver': false});
    expect(incoming.autoReceiveAllowed, isTrue);
    await tester.runAsync(() async {
      await downloads.holdOriginal(uid, 'a' * 32);
      expect(incoming.autoReceiveAllowed, isFalse);
      expect(await incoming.resumePending(direct: false), isNull);
    });
    prefs.detach();
    await tester.pump();
  });

  testWidgets('view-once grid and pinned tiles never request thumbnails or expose media details', (tester) async {
    final calls = <String>[];
    final protected = ChatMessage(
      id: 'once-only',
      senderId: 'peer',
      type: MessageType.video,
      mediaUrl: mediaReference('e' * 32),
      text: 'Hidden caption',
      extras: const {'viewOnce': true, 'duration': 45},
    );
    await tester.pumpWidget(_app(Scaffold(body: CustomScrollView(
      slivers: [
        NovaMediaGrid(
          roomId: _room,
          items: [(message: protected, uri: Uri.parse(protected.mediaUrl))],
          onOpen: (item) => calls.add(item.message.id),
          onSelect: (_) => fail('Protected items cannot enter bulk selection'),
          selected: const {},
          tag: (_) => fail('Protected media has no preview transition'),
        ),
        SliverToBoxAdapter(child: SizedBox.square(
          dimension: 48,
          child: NChatMediaThumbnail(room: _room, message: protected),
        )),
      ],
    )), reduced: false));
    await tester.pumpAndSettle();
    expect(find.byType(Image), findsNothing);
    expect(find.text('0:45'), findsNothing);
    expect(find.bySemanticsLabel(RegExp('Hidden caption')), findsNothing);
    expect(NChatDownloads.instance.tasksFor(_room).where((task) => task.message.id == protected.id), isEmpty);
    final tile = find.byKey(ValueKey(protected.id));
    await tester.longPress(tile);
    expect(calls, isEmpty);
    await tester.pumpAndSettle();
    await tester.tap(tile);
    expect(calls, [protected.id]);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('cached visual messages share a single clipped surface with the clock or caption', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(375, 812);
    addTearDown(tester.view.reset);
    final previous = appTheme;
    addTearDown(() {
      appTheme = previous;
    });
    await tester.pumpWidget(_app(const Scaffold(body: SizedBox())));
    final context = tester.element(find.byType(Scaffold));
    await tester.runAsync(() async {
      for (final provider in previews.take(2)) {
        await precacheImage(provider, context);
      }
    });
    final original = _photos.first;
    final photo = ChatMessage(
      id: original.id,
      type: original.type,
      senderId: original.senderId,
      mediaUrl: original.mediaUrl,
      createdAt: original.createdAt,
      extras: const {'width': 1600, 'height': 900},
    );
    final album = [
      ChatMessage(
        id: original.id,
        type: original.type,
        senderId: original.senderId,
        mediaUrl: original.mediaUrl,
        createdAt: original.createdAt,
        text: 'Sore di kota',
      ),
      _photos[1],
    ];
    for (final colors in [AppColors.light, AppColors.dark]) {
      appTheme = colors;
      await tester.pumpWidget(_app(Scaffold(body: SafeArea(child: Column(children: [
        NChatBubble(message: photo, mine: true, conversationId: _room, delivery: NChatDelivery.read),
        NChatBubble(
          message: album.first,
          album: album,
          mine: false,
          conversationId: _room,
          delivery: NChatDelivery.sent,
        ),
      ])))));
      await tester.pumpAndSettle();
      final surfaces = find.byType(MessageBubbleSurface);
      final tiles = find.byType(NChatMediaBubble);
      final previews = find.descendant(of: tiles, matching: find.byType(Image));
      expect(previews, findsNWidgets(3));
      expect(tester.getRect(previews.first), tester.getRect(surfaces.first));
      expect(tester.getRect(surfaces.first).contains(tester.getCenter(find.byType(NChatMessageStatus).first)), isTrue);
      expect(tester.getRect(previews.at(1)).left, tester.getRect(surfaces.last).left);
      expect(tester.getRect(previews.last).right, closeTo(tester.getRect(surfaces.last).right, .01));
      expect(tester.getRect(previews.last).bottom, lessThan(tester.getRect(find.text('Sore di kota', findRichText: true)).top));
      expect(tester.takeException(), isNull);
      await captureNova(tester, '19-media-bubbles-${colors.isDark ? 'dark' : 'light'}');
    }
  });

  testWidgets(
    'cached media, calendar sections and video actions match their source message',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(393, 852);
      addTearDown(tester.view.reset);
      final loc = lookupAppLocalizations(const Locale('en'));
      final room = Conversation(
        id: _room,
        kind: 'group',
        clanId: 'hti',
        name: 'Hujatan Teknologi',
        avatar:
            'data:image/webp;base64,${base64Encode(File('lib/assets/images/owner.webp').readAsBytesSync())}',
        participants: const [
          'reader',
          'dara',
          'pavel',
          'aulia',
          'reyy',
          'ari',
          'rust',
          'nara',
          'sari',
        ],
      );
      final online = ValueNotifier<int?>(1);
      final controller = TextEditingController();
      addTearDown(online.dispose);
      addTearDown(controller.dispose);
      final actions = <String>[];
      final items = sharedAttachments(
        _photos.take(2),
        SpaceMediaTab.visuals,
        'reader',
        null,
      ).toList();
      await tester.pumpWidget(
        _app(
          NChatInfoScaffold(
            room: room,
            title: loc.ncClanInfo,
            compactTitle: room.name,
            primaryTab: loc.ncMembers,
            header: NovaGroupHeader(
              room: room,
              online: online,
              onCall: () => actions.add('call'),
            ),
            actions: [
              AppIconButton(
                icon: AppIcons.moreHorizontal,
                tooltip: loc.navMore,
                onPressed: () => actions.add('more'),
              ),
            ],
            slivers: [SliverToBoxAdapter(child: Text(loc.ncMemberCount('9')))],
            media: SliverMainAxisGroup(
              slivers: [
                SliverToBoxAdapter(
                  child: NovaMediaCategories(
                    selected: SpaceMediaTab.visuals,
                    onChanged: (tab) => actions.add(tab.name),
                  ),
                ),
                SliverToBoxAdapter(
                  child: NovaMediaSearch(
                    controller: controller,
                    links: false,
                    sort: MediaSort.newest,
                    options: () => [
                      FluentMenuEntry(
                        icon: AppIcons.grid,
                        label: loc.ncmColumns,
                        onTap: () => actions.add('columns'),
                      ),
                    ],
                    onSort: () => actions.add('sort'),
                    onChanged: actions.add,
                  ),
                ),
                SliverPadding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.lg,
                  ),
                  sliver: NovaMediaGrid(
                    roomId: _room,
                    items: items,
                    onSelect: (item) =>
                        actions.add('select:${item.message.id}'),
                    onOpen: (item) => actions.add('open:${item.message.id}'),
                    selected: const {},
                    tag: (message) => message.id,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
      final context = tester.element(find.byType(NovaGroupHeader));
      final avatar = tester.widget<Image>(find.byType(Image).first).image;
      await tester.runAsync(() async {
        for (final provider in [avatar, ...previews]) {
          await precacheImage(provider, context);
        }
      });
      await tester.tap(find.text(loc.ncMedia));
      await tester.pumpAndSettle();
      expect(find.text('September 2026'), findsOneWidget);
      expect(find.text('0:45'), findsOneWidget);
      final tiles = find.byType(NChatMediaThumbnail);
      expect(
        find.descendant(of: tiles, matching: find.byType(Image)),
        findsNWidgets(2),
      );
      expect(
        find.descendant(
          of: find.byType(NovaMediaGrid),
          matching: find.byType(Hero),
        ),
        findsNothing,
      );
      expect(
        tester.getSize(tiles.first).width,
        closeTo((393 - 32 - 8) / 3, .1),
      );
      await captureNova(tester, '02-clan-media-393');
      final controls = find.descendant(
        of: find.byType(NovaMediaGrid),
        matching: find.byType(InkWell),
      );
      await tester.tap(controls.last);
      await tester.longPress(controls.first);
      expect(actions, ['open:image-1', 'select:image-0']);
      expect(NChatDownloads.instance.task(_room, _photos[1]).file, isNull);
      expect(NChatDownloads.instance.task(_room, _photos[1]).running, isFalse);
      for (final width in [320.0, 360.0, 412.0, 430.0, 768.0]) {
        tester.view.physicalSize = Size(width, 852);
        await tester.pumpAndSettle();
        final tile = tester.getSize(tiles.first);
        expect(tile.width, tile.height);
        expect(tile.width, inInclusiveRange(88.0, 132.0));
        expect(tester.getRect(tiles.last).right, lessThan(width));
        expect(tester.takeException(), isNull);
        await captureNova(tester, '02-clan-media-${width.toInt()}');
      }
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'decode failure uses a local original, never a video transfer; dense grids keep a 48dp hit area',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 760);
      addTearDown(tester.view.reset);
      await tester.pumpWidget(_app(const Scaffold(body: SizedBox())));
      final context = tester.element(find.byType(Scaffold));
      final columns = NovaMediaGrid.columnsFor(320, 8);
      final width = (320 - (columns - 1) * AppSpacing.xs) / columns;
      ImageProvider gridImage(ImageProvider provider) => ResizeImage.resizeIfNeeded(
        thumbnailDecodeWidth(width, 1, NChatDownloads.instance.thumbnailWidth(_room), NChatTier.balanced),
        null, (provider as ResizeImage).imageProvider,
      );
      await tester.runAsync(() async {
        await precacheImage(gridImage(full), context);
        await precacheImage(gridImage(previews.last), context);
      });
      final failures = <Completer<ImageInfo>>[];
      for (final provider in previews.take(2).map(gridImage)) {
        final key = await provider.obtainKey(ImageConfiguration.empty);
        imageCache.evict(key);
        final frame = Completer<ImageInfo>();
        failures.add(frame);
        imageCache.putIfAbsent(
          key,
          () => OneFrameImageStreamCompleter(frame.future),
        );
        addTearDown(() => imageCache.evict(key));
      }
      final opened = <String>[];
      await tester.pumpWidget(
        _app(
          Scaffold(
            body: CustomScrollView(
              slivers: [
                NovaMediaGrid(
                  roomId: _room,
                  columns: 8,
                  items: sharedAttachments(
                    _photos,
                    SpaceMediaTab.visuals,
                    'reader',
                    null,
                  ).toList(),
                  onSelect: (item) => opened.add('select:${item.message.id}'),
                  onOpen: (item) => opened.add(item.message.id),
                  selected: const {},
                  tag: (message) => message.id,
                ),
              ],
            ),
          ),
          reduced: false,
        ),
      );
      for (final frame in failures) {
        frame.completeError(const FormatException('corrupt preview'));
      }
      await tester.pump();
      await tester.pump();
      await tester.pump();
      expect(find.text('September 2026'), findsOneWidget);
      expect(find.text('August 2026'), findsOneWidget);
      final first = find.byKey(const ValueKey('image-0'));
      final second = find.byKey(const ValueKey('image-1'));
      expect(tester.getSize(first).shortestSide, greaterThanOrEqualTo(48));
      expect(
        find.descendant(of: first, matching: find.byType(Hero)),
        findsOneWidget,
      );
      final recovered = tester.widget<Image>(
        find.descendant(of: first, matching: find.byType(Image)),
      );
      expect((recovered.image as ResizeImage).imageProvider, (full as ResizeImage).imageProvider);
      expect(
        find.descendant(
          of: second,
          matching: find.byWidgetPredicate(
            (w) => w is AppIcon && w.icon == AppIcons.videoOff,
          ),
        ),
        findsOneWidget,
      );
      expect(find.textContaining('corrupt preview'), findsNothing);
      await tester.tap(second);
      expect(opened, ['image-1']);
      expect(NChatDownloads.instance.task(_room, _photos[1]).running, isFalse);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}
