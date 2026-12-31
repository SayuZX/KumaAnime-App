import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show kDebugMode, listEquals;
import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter_test/flutter_test.dart' show Finder, LiveWidgetController, find;
import 'package:hive/hive.dart';
import 'package:http/http.dart' as http;
import 'package:http/io_client.dart' show IOClient;
import 'package:kumaanime/core/app/nova_gateway.dart';
import 'package:kumaanime/core/app/runtimeDatas.dart';
import 'package:kumaanime/core/commons/enums/hiveEnums.dart';
import 'package:kumaanime/core/data/types.dart';
import 'package:kumaanime/core/messages/messageModels.dart';
import 'package:kumaanime/core/messages/nchatModels.dart';
import 'package:kumaanime/core/messages/stickerCacheService.dart';
import 'package:kumaanime/core/messages/stickerCatalogService.dart';
import 'package:kumaanime/core/messages/telegramStickerService.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/nchat/performance/performance.dart';
import 'package:kumaanime/features/nchat/settings/controllers/settings.dart';
import 'package:kumaanime/features/nchat/widgets/room_outbox.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/messages/androidAttachmentSheet.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatBubbles.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatRemoteSticker.dart';
import 'package:lottie/lottie.dart';
import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider/path_provider.dart';

typedef _Data = Map<String, dynamic>;
const _origin = '127.0.0.1:38786';
final _view = GlobalKey();
final _page = ValueNotifier<Widget>(const SizedBox.shrink());
late final LiveWidgetController _driver;
String? _error;

// Inside the isolated QA package, only Nova's signed file path may reach the
// loopback gateway. No Telegram credentials or production traffic on the phone.
class _FileClient extends http.BaseClient {
  final _client = IOClient();
  static bool offline = false;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) {
    final url = request.url;
    if (offline || request.method != 'GET' || url.host != 'nova.invalid' ||
        !url.path.startsWith('/nchat/v2/stickers/file/')) {
      throw const SocketException('QA file transport unavailable');
    }
    return _client.send(http.Request('GET', Uri.http(_origin, url.path.substring(6)))
      ..followRedirects = false);
  }

  @override
  void close() => _client.close();
}

class _Account implements StickerPackRepository {
  _Account(this.currentUid, this._ticket);
  @override
  final String currentUid;
  final String _ticket;
  final _client = IOClient();
  Map<String,String> get headers => {'Authorization': 'Bearer $_ticket', 'Content-Type': 'application/json'};

  Future<http.Response> post(String route, _Data data) => _client.post(
    Uri.http(_origin, '/v2/$route'), headers: headers, body: jsonEncode(data),
  ).timeout(const Duration(seconds: 15));

  Future<_Data> call(String route, _Data data) async {
    final response = await post(route, data);
    if (response.statusCode != 200) throw StateError('$route status ${response.statusCode}');
    return jsonDecode(utf8.decode(response.bodyBytes))['result'] as _Data;
  }

  @override
  Future<Map<String, _Data>> read(String uid) async {
    final page = await call('data', {'path': 'users/$uid/stickerPacks'});
    return {for (final row in page['docs']) (row['path'] as String).split('/').last: row['data'] as _Data};
  }

  @override
  Future<void> save(String uid, TelegramStickerPack pack) async {
    await call('data', {'writes': [{'op': 'set', 'path': 'users/$uid/stickerPacks/${pack.name}',
      'data': {...pack.toMap(), 'source': 'telegram', 'updatedAt': {r'$op': 'now'}}}]});
  }

  @override
  Future<void> remove(String uid, String name) async {
    await call('data', {'writes': [{'op': 'delete', 'path': 'users/$uid/stickerPacks/$name'}]});
  }

  TelegramStickerService service() => TelegramStickerService.withRepository(
    memberUid: () => currentUid, repository: this, post: post,
  );
}

void _require(bool valid, String reason) {
  if (_error != null) throw StateError(_error!);
  if (!valid) throw StateError(reason);
}

Future<void> _until(String name, bool Function() ready) async {
  final clock = Stopwatch()..start();
  while (!ready()) {
    _require(clock.elapsed.inSeconds < 24, 'Timed out: $name');
    await _driver.pump(const Duration(milliseconds: 55));
  }
}

Future<Uint8List> _pixels({bool png = false}) async {
  await WidgetsBinding.instance.endOfFrame;
  final boundary = _view.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  final image = await boundary.toImage(pixelRatio: 1);
  try {
    final data = await image.toByteData(format: png ? ui.ImageByteFormat.png : ui.ImageByteFormat.rawRgba);
    return Uint8List.sublistView(data!);
  } finally {
    image.dispose();
  }
}

Future<void> _show(Widget widget) async {
  _page.value = widget;
  await _driver.pump(const Duration(milliseconds: 120));
}

bool _decoded(Finder finder) {
  final images = find.descendant(of: finder, matching: find.byType(RawImage));
  return images.evaluate().any((e) => (e.widget as RawImage).image != null);
}

Future<void> _journey(Socket bridge) async {
  final lines = StreamIterator(bridge.cast<List<int>>().transform(utf8.decoder).transform(const LineSplitter()));
  Future<_Data> stage(String name, {_Data? data, bool capture = false}) async {
    _require(true, name);
    bridge.writeln(jsonEncode({'stage': name, ...?data, if (capture) 'png': base64Encode(await _pixels(png: true))}));
    _require(await lines.moveNext().timeout(const Duration(seconds: 30)), 'bridge disconnected');
    return jsonDecode(lines.current) as _Data;
  }

  final session = await stage('start');
  final account = _Account(session['uid'], session['ticket']);
  final owner = account.currentUid;
  final role = session['role'] as String;
  final path = 'chats/${session['room']}/messages';
  final ids = (session['ids'] as List).cast<String>();
  final settings = NChatSettings.instance;
  Hive.init((await getApplicationSupportDirectory()).path);
  final box = await Hive.openBox(HiveBox.kumaanime.boxName);
  settings.attach(box, null);
  await settings.update({'performanceMode': role == 'sender' ? 'lite' : 'high'});
  var service = account.service();
  final catalog = StickerCatalogService(memberUid: () => owner);
  final strings = lookupAppLocalizations(const Locale('en'));
  final picked = <CatalogSticker>[];
  Finder tile(String uid) => find.byWidgetPredicate((w) => w is NChatRemoteSticker && w.size > 30 && w.stickerId == uid);
  Future<void> tray() async {
    _page.value = Align(alignment: Alignment.bottomCenter, child: SizedBox(
      height: 400,
      child: AndroidAttachmentSheet(telegram: service, catalog: catalog,
        onResult: (_, url) => throw StateError('Missing manifest for $url'),
        onCatalogSticker: picked.add, onEmojiPicked: (_) => throw StateError('Unexpected emoji')),
    ));
    final tab = find.text(strings.msgTabStickers);
    await _until('sticker tab', () => tab.evaluate().isNotEmpty);
    await _driver.tap(tab);
    await _driver.pump();
  }
  Future<void> verifyTray() async {
    for (final id in ids) {
      await _until('picker $id', () => _decoded(tile(id)));
    }
    await _until('thumbnails complete', () => find.byType(CircularProgressIndicator).evaluate().isEmpty);
  }
  if (role == 'sender') {
    await tray();
    final open = find.text(strings.msgStickerPackImport);
    await _until('import pack', () => open.evaluate().isNotEmpty);
    await _driver.tap(open);
    final input = find.byType(TextField);
    await _until('pack link', () => input.evaluate().length == 1);
    await _driver.pump(const Duration(milliseconds: 400));
    final field = _driver.widget<TextField>(input);
    field.controller!.text = session['link'];
    field.onSubmitted!(field.controller!.text);
    await _until('import committed', () => !service.busy && service.packs.isNotEmpty && input.evaluate().isEmpty);
    await verifyTray();
    await stage('picker', capture: true);
    for (final id in ids) {
      await _driver.tap(tile(id).first);
      await _driver.pump();
      final item = picked.removeLast();
      _require(item.stickerId == id && item.packId == service.packs.single.name, 'Wrong selection');
      final pending = PendingText(sender: owner, type: MessageType.sticker, url: item.url,
        text: '', reply: null, replyName: '', extras: item.metadata);
      await box.put('queued', pending.toMap(session['room']));
      final persisted = PendingText.fromMap(box.get('queued'));
      final request = {'action': 'send', 'id': session['room'], 'owner': owner,
        'clientMessageId': persisted.message.id, 'message': {'type':'sticker', 'text':'',
          'mediaUrl': persisted.message.mediaUrl, ...persisted.message.extras}};
      final sent = await account.call('nchatMessage', request);
      final retry = await account.call('nchatMessage', request);
      _require(sent['id'] == retry['id'], 'Duplicate send after lost ACK');
      await box.delete('queued');
    }
    await _show(const SizedBox.shrink());
    service.dispose();
    service = account.service();
    await service.load();
    _require(service.packs.single.stickers.length == ids.length, 'Restart lost pack');
    await catalog.clearRecents();
    _FileClient.offline = true;
    StickerCacheService.instance.clearMemory();
    PaintingBinding.instance.imageCache.clear();
    final cacheClock = Stopwatch()..start();
    await tray();
    await verifyTray();
    final offlineMs = cacheClock.elapsedMilliseconds;
    await stage('offline', data: {'cachedTrayMs': offlineMs}, capture: true);
  } else {
    _require(await service.restoreFromCloud() && service.packs.isEmpty, 'Private pack leaked to recipient');
    final data = await account.call('data', {'path':path,'order':[['createdAt','asc'],['__name__','asc']], 'limit':30});
    final docs = data['docs'] as List;
    _require(docs.length == ids.length, 'Incorrect delivery count');
    for (final (index, doc) in docs.indexed) {
      final message = ChatMessage.fromMap(doc['data'], (doc['path'] as String).split('/').last);
      final id = ids[index];
      _require(message.extras['stickerId'] == id && message.senderId == session['peer'] &&
          message.mediaUrl != message.extras['thumbnail'], 'Wrong identity or thumbnail sent');
      await _show(Center(child: NChatBubble(message: message, mine: false, telegram: service,
          delivery: NChatDelivery.sent, conversationId: session['room'])));
      await _until('recipient $id', () => _decoded(tile(id)) || find.byType(LottieBuilder).evaluate().isNotEmpty);
      await _driver.pump(const Duration(milliseconds: 280));
      if (message.extras['animated'] == true) {
        final first = await _pixels();
        var moved = false;
        for (var i = 0; i < 12 && !moved; i++) {
          await _driver.pump(const Duration(milliseconds: 85));
          moved = !listEquals(first, await _pixels());
        }
        _require(moved, 'Frozen $id');
      }
      await stage('render', data: {'id': id, 'format': message.extras['format']}, capture: true);
    }
    await account.call('data', {'writes': [{'op': 'update', 'path': 'chats/${session['room']}', 'data': {
      'unread.$owner': 0, 'lastDelivered.$owner': docs.last['data']['createdAt'], 'lastRead.$owner': docs.last['data']['createdAt'],
    }}]});
    await settings.update({'performanceMode': 'balanced'});
    _require((await account.read(owner)).isEmpty, 'Playback imported the peer pack');
    _FileClient.offline = true;
    final memory = <int>[];
    final times = <int>[];
    for (var round = 0; round < 24; round++) {
      await _show(const SizedBox.shrink());
      if (round == 12) WidgetsBinding.instance.handleMemoryPressure();
      final doc = docs[round % docs.length];
      final message = ChatMessage.fromMap(doc['data'], (doc['path'] as String).split('/').last);
      final watch = Stopwatch()..start();
      _page.value = Center(child: NChatBubble(message: message, mine: false, telegram: service,
          delivery: NChatDelivery.read, conversationId: session['room']));
      final item = tile(message.extras['stickerId']);
      await _until('offline replay', () => _decoded(item) || find.byType(LottieBuilder).evaluate().isNotEmpty);
      times.add(watch.elapsedMilliseconds);
      if (round % 6 == 5) memory.add(ProcessInfo.currentRss);
    }
    times.sort();
    await stage('replays', data:{'rssBytes':memory, 'cachedStickerP95Ms':times[22]});
  }
  await _show(const SizedBox.shrink());
  account._client.close();
  settings.detach();
  service.dispose();
  await Hive.close();
  await stage('done');
  await lines.cancel();
}

Future<void> main() => http.runWithClient(() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (!kDebugMode || !Platform.isAndroid || NovaGateway.base.host != 'nova.invalid' ||
      (await PackageInfo.fromPlatform()).packageName != 'app.kumaanime.importqa') {
    throw StateError('Expected isolated import QA package');
  }
  _driver = LiveWidgetController(WidgetsBinding.instance);
  currentUserSettings = SettingsModal(darkMode: true, cardScale: 1);
  userPreferences = UserPreferencesModal.defaults();
  appTheme = AppColors.dark;
  FlutterError.onError = (e) => _error ??= '${e.exceptionAsString().split('\n').first} ${e.stack?.toString().split('\n').take(9).join(' ')}';
  ui.PlatformDispatcher.instance.onError = (error, _) {
    _error ??= error.runtimeType.toString();
    return true;
  };
  runApp(MaterialApp(
    debugShowCheckedModeBanner: false,
    builder: (_, child) => MaterialUiCompatibilityBridge(child: child!),
    theme: AppTheme.build(appTheme), locale: const Locale('en'),
    supportedLocales: AppLocalizations.supportedLocales,
    localizationsDelegates: const [AppLocalizations.delegate, ...GlobalMaterialLocalizations.delegates],
    home: NChatPerformanceScope(child: NChatPerformanceActivity(child: Scaffold(
      body: RepaintBoundary(key: _view, child: ValueListenableBuilder<Widget>(
        valueListenable: _page, builder: (_, page, _) => SizedBox.expand(child: page),
      )),
    ))),
  ));
  final bridge = await Socket.connect(InternetAddress.loopbackIPv4, 38785, timeout: const Duration(seconds: 8));
  try {
    await _journey(bridge);
  } catch (e, stack) {
    bridge.writeln(jsonEncode({'failure': e is StateError ? e.message : e.runtimeType.toString(),
        'at': stack.toString().split('\n').take(6).toList()}));
    await bridge.flush();
  } finally {
    bridge.destroy();
  }
}, _FileClient.new);
