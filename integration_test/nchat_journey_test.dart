import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:firebase_auth/firebase_auth.dart' hide AuthProvider;
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:integration_test/integration_test.dart';
import 'package:kumaanime/core/app/firebaseBootstrap.dart';
import 'package:kumaanime/core/app/runtimeDatas.dart';
import 'package:kumaanime/core/auth/providers/auth_provider.dart';
import 'package:kumaanime/core/auth/repositories/auth_repository_impl.dart';
import 'package:kumaanime/core/auth/repositories/user_repository.dart';
import 'package:kumaanime/core/commons/enums/hiveEnums.dart';
import 'package:kumaanime/core/data/types.dart';
import 'package:kumaanime/core/database/anilist/types.dart';
import 'package:kumaanime/core/database/nova_store.dart';
import 'package:kumaanime/core/design_system/design_system.dart';
import 'package:kumaanime/core/messages/chatService.dart';
import 'package:kumaanime/core/messages/messageModels.dart';
import 'package:kumaanime/core/messages/nchatAccountService.dart';
import 'package:kumaanime/core/messages/nchatModels.dart';
import 'package:kumaanime/core/monetization/novaFunctions.dart';
import 'package:kumaanime/core/music/musicController.dart';
import 'package:kumaanime/core/social/socialService.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/features/chat/conversation.dart';
import 'package:kumaanime/features/nchat/chat_room/services/room_delivery.dart';
import 'package:kumaanime/features/nchat/settings/controllers/settings.dart';
import 'package:kumaanime/features/nchat/settings/storage/downloads.dart';
import 'package:kumaanime/features/nchat/settings/storage/storage_page.dart';
import 'package:kumaanime/features/nchat/profile/repository.dart'
    show ProfileRepository;
import 'package:kumaanime/features/requests/requests.dart'
    show AndroidRequestsPage;
import 'package:kumaanime/ui/android/pages/account/androidAccountPage.dart';
import 'package:kumaanime/ui/android/pages/messages/androidNChatAccountPage.dart';
import 'package:kumaanime/ui/android/pages/messages/androidUserProfilePage.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatBubbles.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatChrome.dart';
import 'package:kumaanime/ui/android/pages/messages/androidNChatSearchPage.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatInbox.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatTiles.dart';
import 'package:kumaanime/ui/android/shell/androidNavBar.dart';
import 'package:kumaanime/ui/android/shell/androidShell.dart';
import 'package:kumaanime/ui/models/providers/appProvider.dart';
import 'package:kumaanime/ui/models/providers/mainNavProvider.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

// Keep the production HTTPS/WSS contract intact. Only this test isolate can
// route the reserved test origin to the loopback-only SQLite gateway.
class _Loopback extends HttpOverrides {
  bool offline = false;
  @override
  HttpClient createHttpClient(SecurityContext? context) =>
      _LocalClient(super.createHttpClient(context), this);
}

class _LocalClient extends Fake implements HttpClient {
  _LocalClient(this.client, this.transport);
  final HttpClient client;
  final _Loopback transport;

  @override
  set connectionTimeout(Duration? timeout) =>
      client.connectionTimeout = timeout;
  @override
  set idleTimeout(Duration timeout) => client.idleTimeout = timeout;
  @override
  set findProxy(String Function(Uri)? value) => client.findProxy = value;
  @override
  set connectionFactory(
    Future<ConnectionTask<Socket>> Function(Uri, String?, int?)? value,
  ) => throw const SocketException('offline');
  @override
  set userAgent(String? value) => client.userAgent = value;
  @override
  set badCertificateCallback(bool Function(X509Certificate, String, int)? _) =>
      throw const SocketException('offline');
  @override
  Future<HttpClientRequest> getUrl(Uri url) => openUrl('GET', url);
  @override
  Future<HttpClientRequest> openUrl(String method, Uri url) async {
    if (url.host != 'nova.invalid' ||
        url.scheme != 'https' ||
        !url.path.startsWith('/nchat/v2/') ||
        (transport.offline && url.path.endsWith('/nchatMessage'))) {
      throw const SocketException('offline');
    }
    final route = url.path.substring('/nchat'.length);
    return client.openUrl(method, Uri.http('127.0.0.1:38766', route));
  }

  @override
  void close({bool force = false}) => client.close(force: force);
}

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  binding.framePolicy = LiveTestWidgetsFlutterBindingFramePolicy.fullyLive;
  if (novaApiBaseUrl != 'https://nova.invalid') return;
  testWidgets(
    'Android shell → unread DM → reply offline → reconnect → inbox → draft',
    (tester) async {
      final bridge = await Socket.connect(
        InternetAddress.loopbackIPv4,
        38767,
        timeout: const Duration(seconds: 5),
      );
      final replies = StreamIterator(
        bridge
            .cast<List<int>>()
            .transform(utf8.decoder)
            .transform(const LineSplitter()),
      );
      Future<void> request(String key, String value) async {
        bridge.writeln(jsonEncode({key: value}));
        expect(
          // Each command checks the current Android user before invoking ADB.
          await replies.moveNext().timeout(const Duration(seconds: 35)),
          isTrue,
        );
        expect(replies.current, 'ok', reason: key);
      }

      final previous = HttpOverrides.current;
      final local = _Loopback();
      HttpOverrides.global = local;
      final root = await Directory.systemTemp.createTemp('nchat-journey-');
      Hive.init(root.path);
      for (final box in HiveBox.values) {
        await Hive.openBox(box.boxName);
      }
      await Firebase.initializeApp();
      final auth = FirebaseAuth.instance;
      await auth.useAuthEmulator(
        '127.0.0.1',
        9099,
        automaticHostMapping: false,
      );
      expect(
        auth.currentUser,
        isNull,
        reason: 'Run in a fresh emulator profile.',
      );
      final stamp = DateTime.now().microsecondsSinceEpoch;
      final random = Random.secure();
      final credential = await auth.createUserWithEmailAndPassword(
        email: 'nova-journey-$stamp@example.test',
        password: base64Url.encode(
          List.generate(24, (_) => random.nextInt(256)),
        ),
      );
      addTearDown(() async {
        NChatSettings.instance.detach();
        await auth.signOut();
        await NovaStore.instance.close();
        await Hive.close();
        await root.delete(recursive: true);
        await replies.cancel();
        bridge.destroy();
        HttpOverrides.global = previous;
      });
      await request('uid', credential.user!.uid);
      FirebaseBootstrap.initialized = true;
      currentUserSettings = SettingsModal(
        darkMode: true,
        locale: 'id',
        cardScale: 1,
      );
      userPreferences = UserPreferencesModal.defaults();
      await SocialService.instance.init();
      await NChatAccountService.instance.load();
      await ChatService.instance.loadPrefs();
      final theme = AppProvider();
      final feed = MainNavProvider()
        ..trendingList.add(
          TrendingResult(
            id: 1,
            title: const {'english': 'Solstice'},
            genres: const [],
            cover: '',
            banner: null,
            rating: null,
          ),
        );
      final music = MusicController(
        storage: Hive.box(HiveBox.kumaanime.boxName),
      );
      addTearDown(theme.dispose);
      addTearDown(music.dispose);
      addTearDown(feed.dispose);
      final compact = ValueNotifier(false);
      addTearDown(compact.dispose);
      final firstFrame = Stopwatch()..start();
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider.value(value: theme),
            ChangeNotifierProvider.value(value: feed),
            ChangeNotifierProvider.value(value: music),
          ],
          child: ValueListenableBuilder<bool>(
            valueListenable: compact,
            builder: (context, narrow, _) => MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: theme.materialTheme,
              locale: narrow ? const Locale('en') : const Locale('id'),
              localizationsDelegates: const [
                AppLocalizations.delegate,
                ...GlobalMaterialLocalizations.delegates,
              ],
              supportedLocales: AppLocalizations.supportedLocales,
              builder: (context, child) {
                final app = AppNotificationHost(
                  child: NovaEventScope(child: child!),
                );
                final media = MediaQuery.of(context);
                return Center(
                  child: SizedBox(
                    width: narrow ? 320 : media.size.width,
                    height: narrow ? 640 : media.size.height,
                    child: MediaQuery(
                      data: narrow
                          ? media.copyWith(
                              size: const Size(320, 640),
                              textScaler: const TextScaler.linear(1.5),
                              disableAnimations: true,
                            )
                          : media,
                      child: app,
                    ),
                  ),
                );
              },
              home: AndroidShell(key: AndroidShell.shellKey),
            ),
          ),
        ),
      );
      debugPrint(
        'JOURNEY shell first pump ms: ${firstFrame.elapsedMilliseconds}',
      );
      Future<void> until(String label, bool Function() ready) async {
        final elapsed = Stopwatch()..start();
        while (!ready()) {
          if (elapsed.elapsed > const Duration(seconds: 35)) {
            await request(
              'shot',
              'failure-${label.replaceAll(' ', '-').toLowerCase()}',
            );
            fail('Timed out: $label');
          }
          await tester.pump(const Duration(milliseconds: 100));
        }
        await tester.pump(const Duration(milliseconds: 500));
        debugPrint('JOURNEY $label');
      }

      Future<void> shot(String label) async {
        await tester.pump(const Duration(milliseconds: 400));
        await request('shot', label);
      }

      if (const bool.fromEnvironment('NOVA_VISUAL_JOURNEY')) {
        await request('action', 'catalog');
        final owner = credential.user!.uid;
        final account = AuthProvider(
          AuthRepositoryImpl(
            UserRepository(),
            verifySecondFactor: (_) =>
                fail('Unexpected second factor for temporary identity'),
          ),
        );
        await account.initialize();
        addTearDown(account.dispose);
        final labels = lookupAppLocalizations(const Locale('en'));
        final box = Hive.box(HiveBox.kumaanime.boxName);
        final chat = ChatService.instance;
        final room = (await chat.getConversation(
          'group-$owner-1',
          throwOnError: true,
        ))!;
        final peer = room.participants.singleWhere((id) => id != owner);
        final cache = await NChatDownloads.instance.cacheFor(owner);
        await cache.prepare();
        addTearDown(() async {
          if (await cache.directory.exists())
            await cache.directory.delete(recursive: true);
        });
        for (final (i, banner) in ['galaxy', 'fantasy'].indexed) {
          final message = ChatMessage(
            id: 'media$i',
            senderId: peer,
            type: MessageType.image,
            mediaUrl: 'https://media.invalid/title-$i.jpg',
          );
          final task = NChatDownloads.instance.task(
            room.id,
            message,
            thumbnail: true,
          );
          await task.cached;
          final bytes = await rootBundle.load(
            'assets/decorations/banners/$banner.webp',
          );
          await cache.register(task.record, null);
          await cache
              .file(task.record)
              .writeAsBytes(bytes.buffer.asUint8List());
          expect(await task.cached, isNotNull);
        }
        await box.put('chat_conversations:$owner', [
          {'id': room.id, 'name': room.name},
        ]);
        final repo = ProfileRepository(owner);
        const thought = 'What are we watching together this weekend?';
        final post = await repo.call('savePost', {
          'body': thought,
          'privacy': 'public',
          'pinned': true,
          'shared': null,
          'media': null,
        });
        await repo.call('saveWish', {
          'shared': {
            'type': 'anime',
            'source': 'anilist',
            'ref': '11',
            'title': 'The Paper Sky',
            'poster': '',
            'url': '',
          },
          'collection': 'Weekend',
          'favorite': true,
          'privacy': 'private',
          'progress': 3,
          'total': 12,
        });
        Future<void> show(Widget page) async {
          await tester.pumpWidget(
            MultiProvider(
              providers: [
                ChangeNotifierProvider.value(value: theme),
                ChangeNotifierProvider.value(value: feed),
                ChangeNotifierProvider.value(value: music),
                ChangeNotifierProvider.value(value: account),
              ],
              child: MaterialApp(
                key: ValueKey(page.runtimeType),
                debugShowCheckedModeBanner: false,
                theme: theme.materialTheme,
                locale: const Locale('en'),
                supportedLocales: AppLocalizations.supportedLocales,
                localizationsDelegates: const [
                  AppLocalizations.delegate,
                  ...GlobalMaterialLocalizations.delegates,
                ],
                builder: (_, child) =>
                    AppNotificationHost(child: NovaEventScope(child: child!)),
                home: page,
              ),
            ),
          );
          await tester.pump(const Duration(milliseconds: 450));
        }

        Future<void> see(String text) =>
            until('content', () => find.text(text).evaluate().isNotEmpty);
        await show(NChatStoragePage(room: room.id));
        await see(labels.nstoreLocal);
        await shot('01-storage');
        await show(AndroidGroupInfoPage(conversation: room, initialOnline: 1));
        await see(labels.ncMembers);
        await shot('03-members');
        await tester.tap(find.text(labels.ncMedia));
        await see(labels.ncmAll);
        await shot('02-media');
        await show(const AndroidNChatAccountPage());
        await see(labels.ncStanding);
        await shot('05-account');
        await show(AndroidUserProfilePage(peerUid: peer, peerInfo: const {}));
        await see(labels.spOverview);
        await shot('06-visitor');
        await show(const AndroidRequestsPage());
        await see('Midnight Station');
        expect(find.text(labels.reqAdmin), findsNothing);
        await shot('08-requests');
        await show(const AndroidAccountPage());
        await see(labels.profileBoard);
        await see('The Paper Sky');
        await shot('10-owner');
        await tester.tap(find.text(labels.profileBoard));
        await see(thought);
        await shot('09-board');
        final revised = await repo.call('savePost', {
          ...post,
          'body': 'Saturday at seven.',
          'privacy': 'public',
          'pinned': false,
          'shared': null,
          'media': null,
        });
        await see('Saturday at seven.');
        await repo.call('deletePost', revised);
        await see(labels.spEmptyBoard);
        await tester.tap(find.text(labels.profileWishlist));
        await see('The Paper Sky');
        await shot('10-wishlist');
        await show(const AndroidShell());
        await tester.tap(find.byTooltip(labels.cbDiscover));
        await see(labels.nvSeries);
        expect(find.text(labels.nvAdmin), findsNothing);
        await shot('04-explore');
        await tester.binding.handlePopRoute();
        await tester.pump(const Duration(milliseconds: 500));
        final musicTab = find.descendant(
          of: find.byType(AndroidNavBar),
          matching: find.byWidgetPredicate(
            (w) => w is Tooltip && w.message == labels.navMusic,
          ),
        );
        await until(
          'music tab',
          () => musicTab.hitTestable().evaluate().isNotEmpty,
        );
        await tester.tap(musicTab);
        await until(
          'music search',
          () => find.byType(TextField).evaluate().isNotEmpty,
        );
        await tester.pump(const Duration(seconds: 2));
        await shot('07-music');
        await tester.pumpWidget(const SizedBox.shrink());
        return;
      }

      final loc = lookupAppLocalizations(const Locale('id'));
      final nav = find.byType(AndroidNavBar);
      await until('home', () => nav.evaluate().isNotEmpty);
      final dock = tester.getRect(nav);
      await tester.tapAt(Offset(dock.right - dock.width * .11, dock.center.dy));
      Finder tile(String name) => find.byWidgetPredicate(
        (w) => w is NChatConversationTile && w.name == name,
      );
      const name = 'Nara Prameswari';
      await until('inbox', () => tile(name).evaluate().isNotEmpty);
      await shot('inbox');
      final inbox = tester
          .widget<NChatInboxView>(find.byType(NChatInboxView))
          .scroll;
      expect(tester.widget<NChatConversationTile>(tile(name)).unread, 2);
      expect(
        tester.getTopLeft(tile('Klub Sinema Nusantara')).dy,
        lessThan(tester.getTopLeft(tile(name)).dy),
      );
      inbox.jumpTo(inbox.position.maxScrollExtent);
      await tester.pump(const Duration(milliseconds: 500));
      expect(
        tester.getBottomRight(tile('Klub akhir pekan')).dy,
        lessThanOrEqualTo(dock.top + .5),
      );
      await shot('last-row');
      inbox.jumpTo(inbox.position.maxScrollExtent.clamp(0.0, 36.0));
      await tester.pump(const Duration(milliseconds: 400));
      final offset = inbox.offset;
      expect(offset, greaterThan(0));
      await tester.tap(tile(name));
      final field = find.descendant(
        of: find.byType(NChatMessageComposer),
        matching: find.byType(TextField),
      );
      final source = find.byWidgetPredicate(
        (w) => w is NChatBubble && w.message.id == 'm5',
      );
      await until('room', () => source.evaluate().isNotEmpty);
      await tester.drag(source, const Offset(135, 0));
      await until('IME', () => tester.view.viewInsets.bottom > 0);
      await request('input', 'Setuju, sampai nanti.');
      final send = find.byTooltip(loc.ncSend);
      await until('quoted input', () => send.evaluate().isNotEmpty);
      await shot('keyboard');
      await request('action', 'concurrent');
      await until(
        'concurrent messages',
        () => find
            .byWidgetPredicate(
              (w) => w is NChatBubble && w.message.text == 'Sampai nanti!',
            )
            .evaluate()
            .isNotEmpty,
      );
      expect(
        tester.widget<NChatMessageComposer>(find.byType(NChatMessageComposer)).replyText,
        'Kita mulai jam delapan?',
      );
      expect(
        tester.getBottomRight(send).dy,
        lessThanOrEqualTo(
          (tester.view.physicalSize.height - tester.view.viewInsets.bottom) /
              tester.view.devicePixelRatio,
        ),
      );
      local.offline = true;
      await tester.tap(send);
      await until(
        'offline queue',
        () => find.text(loc.roomOfflineQueued).evaluate().isNotEmpty,
      );
      await shot('offline');
      local.offline = false;
      await RoomDelivery.instance.resume();
      final sent = find.byWidgetPredicate(
        (w) =>
            w is NChatBubble &&
            w.mine &&
            w.message.text == 'Setuju, sampai nanti.' &&
            w.delivery != NChatDelivery.sending,
      );
      await until('delivered', () => sent.evaluate().isNotEmpty);
      await request('action', 'verify');
      await request('action', 'back');
      await until('hide IME', () => tester.view.viewInsets.bottom == 0);
      expect(sent, findsOneWidget);
      expect(find.byType(NChatUnreadDivider), findsNothing);
      await shot('reply');
      await request('action', 'back');
      await until(
        'back',
        () =>
            tile(name).evaluate().isNotEmpty &&
            find.byType(NChatMessageComposer).evaluate().isEmpty,
      );
      await shot('returned');
      final row = tester.widget<NChatConversationTile>(tile(name));
      expect(row.preview, 'Setuju, sampai nanti.');
      expect(row.unread, 0);
      expect(
        tester.getTopLeft(tile(name)).dy,
        lessThan(tester.getTopLeft(tile('Klub Sinema Nusantara')).dy),
      );
      expect(inbox.offset, closeTo(offset, .5));
      await tester.tap(tile(name));
      await until('reopen', () => sent.evaluate().isNotEmpty);
      await request('action', 'delete');
      await until(
        'deleted quote',
        () =>
            tester.widget<NChatBubble>(sent).replyText == loc.roomMissingReply,
      );
      await tester.tap(field);
      await until('reopen IME', () => tester.view.viewInsets.bottom > 0);
      await request('input', 'Draf lokal');
      await until(
        'draft',
        () => tester.widget<TextField>(field).controller?.text == 'Draf lokal',
      );
      await request('action', 'back');
      await until('close keyboard', () => tester.view.viewInsets.bottom == 0);
      await request('action', 'back');
      await until(
        'draft in inbox',
        () => find.text(loc.homeDraft('Draf lokal')).evaluate().isNotEmpty,
      );
      await request('action', 'rename');
      await until(
        'live identity',
        () => tile('Nara Putri').evaluate().isNotEmpty,
      );
      expect(tile(name), findsNothing);
      await shot('live-identity');
      await tester.tap(tile('Nara Putri'));
      await until(
        'restored draft',
        () =>
            field.evaluate().isNotEmpty &&
            tester.widget<TextField>(field).controller?.text == 'Draf lokal',
      );
      await request('action', 'block');
      await until(
        'live block',
        () => find.text(loc.msgBlockedByPeer).evaluate().isNotEmpty,
      );
      expect(field, findsNothing);
      await request('action', 'unblock');
      await until('live unblock', () => field.evaluate().isNotEmpty);
      expect(tester.widget<TextField>(field).controller?.text, 'Draf lokal');
      await request('action', 'back');
      const group = 'Klub Sinema Nusantara';
      await until('return for search', () => tile(group).evaluate().isNotEmpty);
      final search = find.descendant(
        of: find.byType(NChatInboxView),
        matching: find.byType(TextField),
      );
      await tester.tap(search);
      await until('search IME', () => tester.view.viewInsets.bottom > 0);
      await request('input', 'Sinema');
      await until(
        'filter',
        () => find.byTooltip(loc.homeSearchAll).evaluate().isNotEmpty,
      );
      await tester.tap(find.byTooltip(loc.homeSearchAll));
      await until(
        'search all',
        () =>
            find.byType(AndroidNChatSearchPage).evaluate().isNotEmpty &&
            tile(group).evaluate().isNotEmpty,
      );
      await tester.tap(tile(group));
      final header = find.byWidgetPredicate(
        (w) => w is NChatFloatingHeader && w.title == group,
      );
      await until('group room', () => header.evaluate().isNotEmpty);
      await tester.tap(find.descendant(of: header, matching: find.text(group)));
      await until(
        'group info',
        () => find.text(loc.ncMedia).evaluate().isNotEmpty,
      );
      compact.value = true;
      final english = lookupAppLocalizations(const Locale('en'));
      await until(
        'English group',
        () => find.text(english.ncSearchMembers).evaluate().isNotEmpty,
      );
      await shot('group-info');
      final groupScroll = find
          .byWidgetPredicate(
            (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
          )
          .first;
      await tester.scrollUntilVisible(
        find.text(english.ncMedia),
        200,
        scrollable: groupScroll,
        maxScrolls: 8,
      );
      await tester.pump(const Duration(milliseconds: 450));
      await shot('group-tabs');
      await tester.tap(find.text(english.ncMedia));
      await until(
        'empty group media',
        () => find.text(english.ncNoMedia).evaluate().isNotEmpty,
      );
      expect(find.text(english.ncSearchMembers), findsNothing);
      await tester.tap(find.text(english.ncMembers));
      await until(
        'member controls',
        () => find.text(english.ncSearchMembers).evaluate().isNotEmpty,
      );
      final memberSearch = find.byType(TextField);
      await tester.ensureVisible(memberSearch);
      await tester.pump(const Duration(milliseconds: 450));
      await tester.tap(memberSearch);
      await until(
        'member search',
        () =>
            find.byType(TextField).evaluate().isNotEmpty &&
            tester.view.viewInsets.bottom > 0,
      );
      await request('input', 'Mika');
      await until(
        'typed member query',
        () =>
            tester.widget<TextField>(find.byType(TextField)).controller?.text ==
            'Mika',
      );
      expect(find.text(english.ncNoMedia), findsNothing);
      await until(
        'empty member results',
        () => find
            .text(english.ncNoMembersFound)
            .hitTestable()
            .evaluate()
            .isNotEmpty,
      );
      await shot('group-search');
      await tester.tap(find.text(english.ncMedia));
      await until(
        'member keyboard dismissed',
        () =>
            find.text(english.ncNoMedia).evaluate().isNotEmpty &&
            tester.view.viewInsets.bottom == 0,
      );
      await tester.tap(find.text(english.ncMembers));
      await until(
        'retained member search',
        () =>
            find.byType(TextField).evaluate().isNotEmpty &&
            tester.widget<TextField>(find.byType(TextField)).controller?.text ==
                'Mika',
      );
      final fieldContext = tester.element(find.byType(TextField));
      await tester.tap(
        find.byTooltip(
          MaterialLocalizations.of(fieldContext).clearButtonTooltip,
        ),
      );
      await until(
        'cleared member search',
        () =>
            tester.widget<TextField>(find.byType(TextField)).controller?.text ==
            '',
      );
      expect(find.text(group), findsWidgets);
      compact.value = false;
      await until(
        'Indonesian group',
        () => find.text(loc.ncSearchMembers).evaluate().isNotEmpty,
      );
      await request('action', 'back');
      await until('group controls closed', () => header.evaluate().isNotEmpty);
      await request('action', 'back');
      await until(
        'restored global results',
        () => tile(group).evaluate().isNotEmpty,
      );
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller?.text,
        'Sinema',
      );
      await request('action', 'kick');
      await until(
        'revoked global result',
        () => tile(group).evaluate().isEmpty,
      );
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller?.text,
        'Sinema',
      );
      await shot('revoked-search');
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 500));
    },
  );
}
