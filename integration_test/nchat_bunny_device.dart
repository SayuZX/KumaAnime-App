import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart' show kDebugMode, listEquals;
import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter_test/flutter_test.dart'
    show Finder, LiveWidgetController, find;
import 'package:hive/hive.dart';
import 'package:kumaanime/core/app/firebaseBootstrap.dart';
import 'package:kumaanime/core/app/runtimeDatas.dart';
import 'package:kumaanime/core/commons/enums/hiveEnums.dart';
import 'package:kumaanime/core/data/types.dart';
import 'package:kumaanime/core/database/nova_store.dart';
import 'package:kumaanime/core/design_system/design_system.dart'
    show NovaEventScope;
import 'package:kumaanime/core/messages/chatService.dart';
import 'package:kumaanime/core/messages/messageModels.dart';
import 'package:kumaanime/core/messages/nchatAccountService.dart';
import 'package:kumaanime/core/messages/nchatModels.dart';
import 'package:kumaanime/core/monetization/novaFunctions.dart';
import 'package:kumaanime/core/social/socialService.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/core/ui/ui.dart' show AppTheme;
import 'package:kumaanime/features/nchat/chat_room/services/room_delivery.dart';
import 'package:kumaanime/features/nchat/services/space_service.dart';
import 'package:kumaanime/features/nchat/settings/controllers/settings.dart';
import 'package:kumaanime/features/nchat/settings/security/device_protection.dart';
import 'package:kumaanime/features/nchat/performance/performance.dart';
import 'package:kumaanime/features/nchat/settings/security/session_client.dart';
import 'package:kumaanime/features/nchat/settings/storage/usage.dart';
import 'package:kumaanime/features/nchat/stickers/stickers.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/messages/androidChatRoomPage.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatBubbles.dart';
import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider/path_provider.dart';

typedef _Data = Map<String, dynamic>;

// WebSocket.connect upgrades through the same HttpClient as ordinary calls.
// No other origins, proxy, redirects, or synthetic responses in this isolate.
class _Transport extends HttpOverrides {
  bool offline = false;
  int blockedSends = 0;

  @override
  HttpClient createHttpClient(SecurityContext? context) =>
      _LocalClient(super.createHttpClient(context)..findProxy = null, this);
}

class _LocalClient implements HttpClient {
  _LocalClient(this.client, this.transport);
  final HttpClient client;
  final _Transport transport;

  @override
  set connectionTimeout(Duration? value) => client.connectionTimeout = value;
  @override
  set idleTimeout(Duration value) => client.idleTimeout = value;
  @override
  set userAgent(String? value) => client.userAgent = value;
  @override
  set findProxy(String Function(Uri)? value) => client.findProxy = null;
  @override
  Future<HttpClientRequest> getUrl(Uri url) => openUrl('GET', url);
  @override
  Future<HttpClientRequest> openUrl(String method, Uri url) async {
    // Dart reconstructs a portless wss URI as https with explicit port 0.
    if (url.scheme != 'https' ||
        url.host != 'nova.invalid' ||
        !url.path.startsWith('/nchat/v2/') ||
        url.userInfo.isNotEmpty ||
        (url.port != 443 && !(url.port == 0 && url.path == '/nchat/v2/live'))) {
      throw const SocketException('QA origin only');
    }
    if (transport.offline) {
      if (method == 'POST' && url.path.endsWith('/nchatMessage')) {
        transport.blockedSends++;
      }
      throw const SocketException('offline');
    }
    final target = Uri.http(
      '127.0.0.1:38766',
      url.path.substring('/nchat'.length),
    );
    return (await client.openUrl(method, target))..followRedirects = false;
  }

  @override
  void close({bool force = false}) => client.close(force: force);
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnsupportedError('${invocation.memberName}');
}

final _network = _Transport();
final _driver = LiveWidgetController(WidgetsBinding.instance);
final _view = GlobalKey();
final _page = ValueNotifier<Widget>(const Scaffold());
final _empty = find.byType(NChatEmptyConversation);
final _greeting = find.descendant(
  of: _empty,
  matching: find.byType(AnimatedSticker),
);
String? _frameError;

void _check(bool valid, String reason) {
  if (_frameError case final error?) throw StateError(error);
  if (!valid) throw StateError(reason);
}

Future<void> _until(String label, bool Function() ready) async {
  final clock = Stopwatch()..start();
  while (!ready()) {
    if (clock.elapsed > const Duration(seconds: 20)) {
      final text = find
          .byType(Text)
          .evaluate()
          .map((e) => (e.widget as Text).data)
          .whereType<String>();
      throw StateError(
        'Timeout: $label; lifecycle: ${WidgetsBinding.instance.lifecycleState}; '
        'empty: ${_empty.evaluate().length}, bubbles: ${find.byType(NChatBubble).evaluate().length}, '
        'outbox restored: ${RoomDelivery.instance.restored(ChatService.instance.uid ?? '')}; '
        'QA labels: ${text.take(10).join(' / ')}',
      );
    }
    if (_frameError case final error?) throw StateError(error);
    await _driver.pump(const Duration(milliseconds: 70));
  }
}

Finder _bubble(String sender, NChatDelivery? status, {String? id}) =>
    find.byWidgetPredicate(
      (widget) =>
          widget is NChatBubble &&
          widget.message.senderId == sender &&
          widget.message.type == MessageType.sticker &&
          (status == null || widget.delivery == status) &&
          (id == null || widget.message.id == id),
    );

Future<Uint8List> _pixels(ui.Image image) async {
  final snapshot = image.clone();
  try {
    final data = await snapshot.toByteData();
    return Uint8List.sublistView(data!);
  } finally {
    snapshot.dispose();
  }
}

// Compare decoded RGBA, not widget rebuilds or movement of the whole bubble.
Future<String> _animated(Finder art, {bool hd = false}) async {
  final raw = find.descendant(of: art, matching: find.byType(RawImage));
  ui.Image? frame() =>
      raw.evaluate().length == 1 ? _driver.widget<RawImage>(raw).image : null;
  await _until(
    'decoded Bunny',
    () => frame() != null && (!hd || frame()!.width == 512),
  );
  final sticker = _driver.widget<AnimatedSticker>(art).sticker.stickerId;
  var first = await _pixels(frame()!);
  var transparent = false;
  var opaque = false;
  for (var i = 3; i < first.length && !(transparent && opaque); i += 4) {
    transparent |= first[i] == 0;
    opaque |= first[i] == 255;
  }
  _check(transparent && opaque, '$sticker has no visible alpha cutout');
  for (var i = 0; i < 24; i++) {
    await _driver.pump(const Duration(milliseconds: 90));
    final next = frame();
    if (next == null) continue;
    final pixels = await _pixels(next);
    if (pixels.length != first.length || hd && next.width != 512) {
      // Upgrading the bundled image to a higher-resolution CDN copy is not motion.
      first = pixels;
    } else if (!listEquals(first, pixels)) {
      return sticker;
    }
  }
  throw StateError('$sticker did not animate; check device Reduce Motion');
}

Future<String> _capture() async {
  await WidgetsBinding.instance.endOfFrame;
  final view =
      _view.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  final image = await view.toImage(pixelRatio: 1.5);
  try {
    final png = await image.toByteData(format: ui.ImageByteFormat.png);
    return base64Encode(Uint8List.sublistView(png!));
  } finally {
    image.dispose();
  }
}

Future<void> _journey(Socket bridge) async {
  final lines = StreamIterator(
    bridge
        .cast<List<int>>()
        .transform(utf8.decoder)
        .transform(const LineSplitter()),
  );
  var capture = false;
  Future<_Data> step(
    String stage, {
    _Data data = const {},
    bool shot = false,
  }) async {
    final pixels = capture && shot ? await _capture() : null;
    if (_frameError case final error?) throw StateError(error);
    bridge.writeln(jsonEncode({'stage': stage, ...data, 'pixels': ?pixels}));
    _check(
      await lines.moveNext().timeout(const Duration(seconds: 30)),
      'Disconnected at $stage',
    );
    return jsonDecode(lines.current) as _Data;
  }

  final setup = await step('start');
  capture = setup['capture'] == true;
  final uid = setup['uid'] as String;
  final peer = setup['peer'] as String;
  final group = setup['group'] as String;
  final root = await getApplicationSupportDirectory();
  Hive.init('${root.path}/bunny');
  for (final box in HiveBox.values) {
    await Hive.openBox(box.boxName);
  }
  const project = 'demo-nova-nchat';
  final app = await Firebase.initializeApp(
    name: defaultFirebaseAppName,
    demoProjectId: project,
  );
  _check(app.options.projectId == project, 'Expected demo Firebase app');
  final auth = FirebaseAuth.instance;
  await auth.useAuthEmulator('127.0.0.1', 39199, automaticHostMapping: false);
  _check(auth.currentUser == null, 'Expected a fresh QA install');
  await auth.signInWithEmailAndPassword(
    email: setup['email'],
    password: setup['password'],
  );
  _check(auth.currentUser?.uid == uid, 'Wrong emulator identity');
  FirebaseBootstrap.initialized = true;
  await DeviceProtection.instance.bind(uid);
  await NChatSessionClient.instance.register(uid);
  await SocialService.instance.init();
  await NChatAccountService.instance.load();
  await ChatService.instance.loadPrefs();
  NChatUsage.instance.start();
  await NChatUsage.instance.refreshNetwork();
  final delivery = RoomDelivery.instance;
  await delivery.resume();
  _check(
    ChatService.instance.uid == uid && delivery.restored(uid),
    'Member or outbox not initialized',
  );
  final connected = NChatUsage.instance.network != NChatNetwork.unknown;
  // On mdpi and small virtual displays the bundled 256px image is already
  // native resolution. Only require the 512px original when it is requested.
  final view = WidgetsBinding.instance.platformDispatcher.views.single;
  final useHd = connected && view.physicalSize.width * .42 > 256 &&
      view.devicePixelRatio * 168 > 256;
  if (connected) {
    _check(
      await NChatSettings.instance.update({
        'autoMobile': true,
        'autoRoaming': true,
      }),
      'Cannot enable original downloads for test account',
    );
  }
  Widget roomPage(String room) => AndroidChatRoomPage(
    key: ValueKey(room),
    conversationId: room,
    peerInfo: {'uid': peer, 'nickname': setup['nickname']},
    kind: room == group ? NChatKind.group : NChatKind.direct,
  );
  Future<void> finish(String stage) async {
    _page.value = const Scaffold();
    await _driver.pump();
    NChatSettings.instance.detach();
    await auth.signOut();
    await NovaStore.instance.close();
    await Hive.close();
    await step(stage);
    await lines.cancel();
  }

  if (setup['restore'] case final String room) {
    _check(
      (await ChatService.instance.cachedMessages(room)).isEmpty,
      'Fresh install has local history',
    );
    _page.value = roomPage(room);
    final received = find.descendant(
      of: _bubble(peer, null),
      matching: find.byType(AnimatedSticker),
    );
    await _until(
      'fresh recipient history',
      () => received.evaluate().length == 1,
    );
    _check(
      await _animated(received, hd: useHd) == setup['sticker'],
      'New device received the wrong sticker',
    );
    return finish('restored');
  }
  final joined = await SpaceService.call(
    'join',
    id: group,
    data: {'token': setup['invite']},
  );
  _check(joined['status'] == 'joined', 'Group invitation failed');
  final direct = await ChatService.instance.openConversationWith(peer);

  for (final offline in [false, true]) {
    final room = offline ? direct.id : group;
    _page.value = roomPage(room);
    await _until('empty, loaded room', () => _greeting.evaluate().length == 1);
    final queue = delivery.box(uid, room);
    _check(queue.observed, 'Room does not own this outbox');
    final hd = useHd && !offline;
    final selected = await _animated(_greeting, hd: hd);
    final expectedName = offline ? setup['nickname'] : 'Bunny Club';
    _check(
      find
              .text('Say hi to $expectedName by tapping the sticker below.')
              .evaluate()
              .length ==
          1,
      'Wrong peer name in greeting',
    );
    _network.offline = offline;
    await step(
      'empty',
      data: {'room': room, 'sticker': selected, 'hd': hd},
      shot: true,
    );
    _check(
      _driver.widget<AnimatedSticker>(_greeting).sticker.stickerId == selected,
      'Greeting changed before tap',
    );
    final center = _driver.getCenter(_greeting);
    for (var tap = 0; tap < 3; tap++) {
      await _driver.tapAt(center);
    }
    await _until('dismissed greeting', () => _empty.evaluate().isEmpty);
    if (offline) {
      await _until(
        'offline outbox retry',
        () =>
            queue.length == 1 &&
            queue.snapshot.single.waiting &&
            _bubble(uid, NChatDelivery.sending).evaluate().length == 1,
      );
      final art = find.descendant(
        of: _bubble(uid, NChatDelivery.sending),
        matching: find.byType(AnimatedSticker),
      );
      _check(await _animated(art) == selected, 'Wrong queued animation');
      final pending = queue.snapshot.single.message;
      final persisted = Hive.box('nchat_outbox_v1').get(pending.id) as Map;
      _check(
        _network.blockedSends > 0 &&
            persisted['room'] == room &&
            persisted['body']['mediaUrl'] == selected,
        'Missing persisted offline send',
      );
      await step('queued', data: {'operation': pending.id}, shot: true);
      _network.offline = false;
      // Let RoomDelivery's own scheduled retry flush the persisted message.
    } else {
      await _until(
        'rejected posting',
        () =>
            queue.length == 1 &&
            queue.snapshot.single.failed &&
            _bubble(uid, NChatDelivery.failed).evaluate().length == 1,
      );
      final item = queue.snapshot.single;
      _check(item.error == 'slow_mode', 'Unexpected rejection: ${item.error}');
      await step('failed', data: {'operation': item.message.id});
      final retry = find.text(lookupAppLocalizations(const Locale('en')).retry);
      await _driver.tap(retry);
    }
    for (final status in [
      NChatDelivery.sent,
      NChatDelivery.delivered,
      NChatDelivery.read,
    ]) {
      final sent = _bubble(uid, status);
      await _until(
        status.name,
        () =>
            queue.length == 0 &&
            sent.evaluate().length == 1 &&
            _driver
                    .widget<NChatBubble>(sent)
                    .message
                    .extras['clientMessageId'] !=
                null,
      );
      final message = _driver.widget<NChatBubble>(sent).message;
      _check(
        message.mediaUrl == selected && message.text.isEmpty,
        'Unexpected outgoing sticker',
      );
      if (status == NChatDelivery.sent) {
        final art = find.descendant(
          of: sent,
          matching: find.byType(AnimatedSticker),
        );
        _check(await _animated(art) == selected, 'Wrong outgoing animation');
      }
      final result = await step(status.name, data: {'id': message.id});
      if (status != NChatDelivery.read) continue;
      final expected = (result['replies'] as List).cast<String>();
      for (final sticker in expected) {
        final reply = await step('reply', data: {'sticker': sticker});
        final incoming = _bubble(peer, null, id: reply['id']);
        final art = find.descendant(
          of: incoming,
          matching: find.byType(AnimatedSticker),
        );
        _check(await _animated(art) == sticker, 'Wrong incoming animation');
      }
    }
    await _driver.pump(const Duration(milliseconds: 350));
    _check(
      queue.length == 0 && Hive.box('nchat_outbox_v1').isEmpty,
      'Unacknowledged sends',
    );
    await step('received', shot: true);
    _page.value = const Scaffold();
    await _driver.pump(const Duration(milliseconds: 180));
    _page.value = roomPage(room);
    final restored = find.descendant(
      of: _bubble(peer, null),
      matching: find.byType(AnimatedSticker),
    );
    await _until(
      'restored sticker history',
      () => restored.evaluate().isNotEmpty,
    );
    _check(_empty.evaluate().isEmpty, 'Greeting over restored history');
    await _animated(restored.first, hd: hd);
  }
  await finish('done');
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (!kDebugMode ||
      !Platform.isAndroid ||
      novaApiBaseUrl != 'https://nova.invalid' ||
      (await PackageInfo.fromPlatform()).packageName !=
          'app.kumaanime.bunnyqa') {
    throw StateError('Isolated Android Bunny QA package required');
  }
  HttpOverrides.global = _network;
  currentUserSettings = SettingsModal(
    darkMode: true,
    locale: 'en',
    cardScale: 1,
  );
  userPreferences = UserPreferencesModal.defaults();
  FlutterError.onError = (details) {
    _frameError ??=
        '${details.exceptionAsString().split('\n').first} ${details.stack?.toString().split('\n').take(3).join(' ')}';
  };
  ui.PlatformDispatcher.instance.onError = (error, stack) {
    _frameError ??=
        '${error.runtimeType}: ${stack.toString().split('\n').take(3).join(' ')}';
    return true;
  };
  runApp(
    MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: AppTheme.build(appTheme),
      locale: const Locale('en'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        ...GlobalMaterialLocalizations.delegates,
      ],
      builder: (_, child) => NChatPerformanceScope(
        child: AppNotificationHost(child: NovaEventScope(child: child!)),
      ),
      home: ValueListenableBuilder<Widget>(
        valueListenable: _page,
        builder: (_, page, _) => RepaintBoundary(key: _view, child: page),
      ),
    ),
  );
  final bridge = await Socket.connect(
    InternetAddress.loopbackIPv4,
    38763,
    timeout: const Duration(seconds: 10),
  );
  try {
    await _journey(bridge);
  } catch (error, stack) {
    bridge.writeln(
      jsonEncode({
        'failed': switch (error) {
          StateError(:final message) => message,
          FirebaseException(:final code) ||
          NovaMemberException(:final code) => code,
          _ => error.runtimeType.toString(),
        },
        'at': stack.toString().split('\n').take(5).toList(),
      }),
    );
    await bridge.flush();
  } finally {
    bridge.destroy();
  }
}
