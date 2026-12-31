import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:awesome_notifications/awesome_notifications.dart';
import 'package:crypto/crypto.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter/services.dart' show KeyboardInsertedContent, PlatformException, rootBundle;
import 'package:flutter_test/flutter_test.dart'
    show LiveWidgetController, Finder, find;
import 'package:hive/hive.dart';
import 'package:image_picker/image_picker.dart';
import 'package:kumaanime/core/app/emojiFontService.dart';
import 'package:kumaanime/core/app/firebaseBootstrap.dart';
import 'package:kumaanime/features/app_icons/app_icons.dart';
import 'package:kumaanime/core/app/runtimeDatas.dart';
import 'package:kumaanime/core/auth/providers/auth_provider.dart' as nova;
import 'package:kumaanime/core/auth/repositories/auth_repository_impl.dart';
import 'package:kumaanime/core/auth/repositories/user_repository.dart';
import 'package:kumaanime/core/commons/enums/hiveEnums.dart';
import 'package:kumaanime/core/commons/systemBars.dart' as bars;
import 'package:kumaanime/core/data/types.dart';
import 'package:kumaanime/core/database/nova_store.dart';
import 'package:kumaanime/core/design_system/design_system.dart'
    show NovaEventScope;
import 'package:kumaanime/core/messages/chatService.dart';
import 'package:kumaanime/core/messages/deviceMediaService.dart';
import 'package:kumaanime/core/messages/messageModels.dart';
import 'package:kumaanime/core/messages/nchatModels.dart';
import 'package:kumaanime/core/messages/supportChatService.dart';
import 'package:kumaanime/core/monetization/novaFunctions.dart';
import 'package:kumaanime/core/notifications/pushNotificationService.dart';
import 'package:kumaanime/core/social/socialService.dart';
import 'package:kumaanime/core/social/userProfile.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/chat/screens/group_info_screen.dart';
import 'package:kumaanime/features/cosmetics/widgets/nova_avatar_decoration.dart';
import 'package:kumaanime/features/nchat/backup/backup.dart';
import 'package:kumaanime/features/nchat/chat_info/pages/chat_info_page.dart';
import 'package:kumaanime/features/nchat/chat_room/services/room_delivery.dart';
import 'package:kumaanime/features/nchat/chat_room/widgets/voice_notes/recording_strip.dart';
import 'package:kumaanime/features/nchat/home/pages/message_requests_page.dart';
import 'package:kumaanime/features/nchat/leaderboard/leaderboard.dart';
import 'package:kumaanime/features/nchat/media/coordinator.dart';
import 'package:kumaanime/features/nchat/media/gateway.dart';
import 'package:kumaanime/features/nchat/media/local_media.dart';
import 'package:kumaanime/features/nchat/media/preparation.dart';
import 'package:kumaanime/features/nchat/media/reference.dart';
import 'package:kumaanime/features/nchat/media/sync.dart';
import 'package:kumaanime/features/nchat/profile/profile.dart';
import 'package:kumaanime/features/nchat/settings/appearance/appearance_store.dart';
import 'package:kumaanime/features/nchat/settings/controllers/settings.dart';
import 'package:kumaanime/features/nchat/settings/navigation/about.dart';
import 'package:kumaanime/features/nchat/settings/navigation/router.dart';
import 'package:kumaanime/features/nchat/settings/security/device_protection.dart';
import 'package:kumaanime/features/nchat/settings/security/devices_page.dart';
import 'package:kumaanime/features/nchat/settings/security/session_client.dart';
import 'package:kumaanime/features/nchat/settings/security/session_registry.dart';
import 'package:kumaanime/features/nchat/settings/storage/admin_usage.dart';
import 'package:kumaanime/features/nchat/settings/storage/downloads.dart';
import 'package:kumaanime/features/nchat/settings/storage/storage_page.dart';
import 'package:kumaanime/features/nchat/settings/storage/usage.dart';
import 'package:kumaanime/features/nchat/widgets/room_outbox.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/account/androidAccountPage.dart';
import 'package:kumaanime/ui/android/pages/account/androidFriendsPage.dart';
import 'package:kumaanime/ui/android/pages/messages/androidChatRoomPage.dart';
import 'package:kumaanime/ui/android/pages/messages/androidClanDetailPage.dart';
import 'package:kumaanime/ui/android/pages/messages/androidClanInvitePage.dart';
import 'package:kumaanime/ui/android/pages/messages/androidUserProfilePage.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatBubbles.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatRemoteSticker.dart';
import 'package:kumaanime/ui/models/notification.dart' show NotificationService;
import 'package:kumaanime/ui/pages/settingPages/editProfile.dart';
import 'package:kumaanime/ui/pages/settingPages/profileImage.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:provider/provider.dart';
import 'package:video_player/video_player.dart';
import 'package:kumaanime/core/audio/audio_session_manager.dart';
import 'package:kumaanime/core/messages/nchatAccountService.dart';
import 'package:kumaanime/features/nchat/chat_info/pages/media_viewer_page.dart';
import 'package:kumaanime/features/nchat/media/viewers/video_viewer_page.dart';
import 'package:kumaanime/features/nchat/media/widgets/video_controls.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatGallery.dart';
import 'package:package_info_plus/package_info_plus.dart';

part 'nchat_profile_coverage.dart';
part 'nchat_platform_coverage.dart';
part 'nchat_playback_coverage.dart';

// ADB reverse only. Faults interrupt real IO; no HTTP responses are synthesized.
class _Transport extends HttpOverrides {
  bool offline = false;
  int? stopAt;
  int? stopDownload;
  bool stopAck = false;
  @override
  HttpClient createHttpClient(SecurityContext? context) =>
      _Loopback(super.createHttpClient(context), this);
}

class _Loopback implements HttpClient {
  _Loopback(this.client, this.policy);
  final HttpClient client;
  final _Transport policy;
  @override
  set connectionTimeout(Duration? value) => client.connectionTimeout = value;
  @override
  set idleTimeout(Duration value) => client.idleTimeout = value;
  @override
  set userAgent(String? value) => client.userAgent = value;
  @override
  set findProxy(String Function(Uri)? value) => client.findProxy = value;
  @override
  Future<HttpClientRequest> getUrl(Uri url) => openUrl('GET', url);
  @override
  Future<HttpClientRequest> openUrl(String method, Uri url) async {
    if (method == 'GET' && url.host == 'firebasestorage.googleapis.com' &&
        url.path.startsWith('/v0/b/${FirebaseStorage.instance.bucket}/o/') &&
        !_network.offline) {
      return client.openUrl(method, url.replace(scheme: 'http', host: '127.0.0.1', port: 9199));
    }
    if (url.host != 'nova.invalid' ||
        url.scheme != 'https' ||
        !url.path.startsWith('/nchat/v2/'))
      throw const SocketException('non-local');
    if (method == 'PUT' &&
        policy.stopAt != null &&
        int.tryParse(url.pathSegments.last) == policy.stopAt)
      policy.offline = true;
    if (method == 'GET' &&
        policy.stopDownload != null &&
        int.tryParse(url.pathSegments.last) == policy.stopDownload)
      policy.offline = true;
    if (policy.stopAck && url.path.endsWith('/media/ack')) {
      policy.offline = true;
    }
    if (policy.offline) throw const SocketException('offline');
    return client.openUrl(
      method,
      Uri.http('127.0.0.1:38766', url.path.substring('/nchat'.length)),
    );
  }

  @override
  void close({bool force = false}) => client.close(force: force);
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnsupportedError('${invocation.memberName}');
}

typedef _Data = Map<String, dynamic>;
final _network = _Transport();
final _view = GlobalKey();
final _surface = ValueNotifier<Widget>(
  const Scaffold(body: Center(child: CircularProgressIndicator())),
);
final _delivery = RoomDelivery.instance;
final _settings = NChatSettings.instance;
late String _uid;
late Directory _root;
late LocalMedia _vault;
int _errors = 0;

Future<void> main() async {
  if (!kDebugMode ||
      !Platform.isAndroid ||
      novaApiBaseUrl != 'https://nova.invalid')
    throw StateError('QA origin required');
  WidgetsFlutterBinding.ensureInitialized();
  HttpOverrides.global = _network;
  appTheme = AppColors.dark;
  currentUserSettings = SettingsModal(
    darkMode: true,
    locale: 'id',
    cardScale: 1,
  );
  userPreferences = UserPreferencesModal.defaults();
  FlutterError.onError = (details) {
    _errors++;
    debugPrint(
      'NCHAT_QA_FRAME ${details.exception.runtimeType} ${details.stack?.toString().split('\n').take(2).join(' ')}',
    );
  };
  runApp(
    MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: AppTheme.build(appTheme),
      locale: const Locale('id'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        ...GlobalMaterialLocalizations.delegates,
      ],
      builder: (_, child) =>
          AppNotificationHost(child: NovaEventScope(child: child!)),
      home: ValueListenableBuilder<Widget>(
        valueListenable: _surface,
        builder: (_, page, _) => RepaintBoundary(key: _view, child: page),
      ),
    ),
  );
  final bridge = await Socket.connect(
    InternetAddress.loopbackIPv4,
    38763,
    timeout: const Duration(seconds: 10),
  );
  _root = await getApplicationSupportDirectory();
  Hive.init('${_root.path}/qa');
  for (final box in HiveBox.values) {
    await Hive.openBox(box.boxName);
  }
  final demo = (await PackageInfo.fromPlatform()).packageName == 'app.kumaanime.mediaqa';
  if (demo) {
    final app = await Firebase.initializeApp(
      name: defaultFirebaseAppName, demoProjectId: 'demo-nova-nchat',
    );
    if (app.options.projectId != 'demo-nova-nchat') throw StateError('Wrong project');
  } else {
    await Firebase.initializeApp();
  }
  await FirebaseAuth.instance.useAuthEmulator(
    '127.0.0.1',
    9099,
    automaticHostMapping: false,
  );
  if (!demo) {
    await FirebaseStorage.instance.useStorageEmulator(
      '127.0.0.1', 9199, automaticHostMapping: false,
    );
  }
  FirebaseBootstrap.initialized = true;
  bridge.writeln(jsonEncode({'ready': true}));
  await for (final line
      in bridge
          .cast<List<int>>()
          .transform(utf8.decoder)
          .transform(const LineSplitter())) {
    final command = jsonDecode(line) as _Data;
    try {
      final result = await _run(command);
      bridge.writeln(jsonEncode({...result, 'errors': _errors}));
    } catch (e, trace) {
      bridge.writeln(
        jsonEncode({
          'failed': e.runtimeType.toString(),
          if (command.containsKey('step')) 'step': command['step'],
          'code': switch (e) {
            NovaMemberException(:final code) || FirebaseException(:final code) => code,
            _ => null,
          },
          'reason': switch (e) {
            NovaMemberException(:final message) => message,
            StateError(:final message) when message.startsWith('Missing UI:') || message.startsWith('Playback:') => message,
            _ => null,
          },
          'errors': _errors,
          'at': trace.toString().split('\n').take(7).toList(),
        }),
      );
    }
  }
}

Future<void> _draw(Widget page) async {
  _surface.value = page;
  await WidgetsBinding.instance.endOfFrame;
}

final _driver = LiveWidgetController(WidgetsBinding.instance);
final _sessions = NChatSessionClient.instance;

Future<void> _visible(Finder finder) async {
  final until = DateTime.now().add(const Duration(seconds: 15));
  while (finder.evaluate().length != 1) {
    if (DateTime.now().isAfter(until))
      throw StateError('Missing UI: $finder');
    await _driver.pump(const Duration(milliseconds: 100));
  }
  await _driver.pump(const Duration(milliseconds: 300));
}

Future<void> _tap(Finder finder) async {
  await _visible(finder);
  await _driver.tap(finder);
  await _driver.pump(const Duration(milliseconds: 350));
}

_Data _sessionResult(NChatSessionRegistry view) => {
  'handle': view.current.handle,
  'others': [for (final row in view.others) row.handle],
  'events': [for (final item in view.activity) item.event],
};

Future<_Data> _run(_Data command) async {
  final room = command['room'] as String? ?? '';
  final id = command['id'] as String? ?? '';
  switch (command['action']) {
    case 'login':
      final auth = FirebaseAuth.instance;
      if (command['restart'] != true && auth.currentUser != null) {
        if (auth.currentUser!.email?.endsWith('@example.test') != true)
          throw StateError('profile not isolated');
        await auth.signOut();
      }
      if (auth.currentUser == null) {
        if (command['restart'] == true) throw StateError('missing session');
        await auth.signInWithEmailAndPassword(
          email: command['email'],
          password: command['password'],
        );
      }
      _uid = auth.currentUser!.uid;
      if (_uid != command['uid']) throw StateError('unexpected profile');
      if (command['playback'] == true) {
        await DeviceProtection.instance.bind(_uid);
        await _sessions.register(_uid);
      }
      await SocialService.instance.init();
      if (command['playback'] == true) await NChatAccountService.instance.load();
      await ChatService.instance.loadPrefs();
      NChatUsage.instance.start();
      NChatDownloads.instance.start();
      await NChatUsage.instance.refreshNetwork();
      _vault = await LocalMedia.open(_uid);
      final registered = await MediaGateway(_uid).call('register');
      await _delivery.resume();
      return {
        'network': NChatUsage.instance.network.name,
        'device': registered['device'],
        'member': _uid == ChatService.instance.uid,
        'drive': ChatBackup.instance.account != null,
      };
    case 'playback':
      return _playbackCoverage(command);
    case 'coverage':
      return _coverage(command);
    case 'platform':
      return _platform(command);
    case 'sessions':
      final view = await _sessions.register(_uid);
      await _draw(const NChatDevicesPage());
      await _visible(find.byKey(ValueKey(view.current.handle)));
      return _sessionResult(view);
    case 'sessionAction':
      await _sessions.reauthenticate(
        _uid,
        command['password'],
        (_) => throw StateError('Unexpected second factor'),
      );
      final value = await _sessions.request(_uid, command['operation'], {
        'handle': id,
        if (command.containsKey('name')) 'name': command['name'],
      });
      return _sessionResult(NChatSessionRegistry.parse(value));
    case 'revoked':
      await FirebaseAuth.instance.currentUser!.getIdToken(true);
      try {
        await NovaStore.instance.doc('users/$_uid').get(serverOnly: true);
        return {'rejected': false};
      } on FirebaseException catch (error) {
        await _sessions.refresh();
        return {
          'rejected':
              error.code == 'unauthenticated' &&
              error.message == 'session_revoked',
          'signedOut': FirebaseAuth.instance.currentUser == null,
        };
      }
    case 'profile':
      await _draw(AndroidUserProfilePage(peerUid: id, peerInfo: const {}));
      return {};
    case 'projection':
      final headers = find.byType(NChatProfileHeader).evaluate();
      if (headers.isEmpty) return {'loaded': false};
      final header = headers.single.widget as NChatProfileHeader;
      final view = header.profile ?? UserProfile.fromMap(header.document);
      return {
        'loaded': true,
        'avatar': view.avatarUrl,
        'banner': view.bannerUrl,
      };
    case 'edit':
      final social = SocialService.instance;
      final next = social.profile.copy();
      if (command['banner'] case String banner) next.bannerUrl = banner;
      if (command['avatar'] case String avatar) next.avatarUrl = avatar;
      return {'saved': await social.saveUserProfile(next)};
    case 'privacy':
      return {
        'saved': await _settings.update({
          'avatarPrivacy': command['mode'],
          'bannerPrivacy': command['mode'],
        }),
      };
    case 'publish':
      final repo = ProfileRepository(_uid);
      final post = await repo.call('savePost', {
        'body': 'Festival film',
        'pinned': false,
        'privacy': 'public',
        'media': null,
        'shared': null,
      });
      final wish = await repo.call('saveWish', {
        'privacy': 'private',
        'favorite': true,
        'collection': '',
        'progress': 1,
        'total': 12,
        'shared': {
          'type': 'anime',
          'ref': '11',
          'title': 'River',
          'poster': '',
          'source': 'anilist',
          'url': '',
        },
      });
      return {'post': post['id'], 'wish': wish['id']};
    case 'readback':
      final repo = ProfileRepository(_uid);
      final board = await repo.call('board');
      final wishes = await repo.call('wishlist');
      final look = AppearanceStore.read(null);
      return {
        'post': board['items'].single['id'],
        'body': board['items'].single['body'],
        'wish': wishes['items'].single['id'],
        'wallpaper': look['wallpaper'],
        'radius': look['bubbleRadius'],
        'style': look['style'],
        'swipe': _settings.flag('swipeReply'),
        'pending': _settings.syncing,
      };
    case 'theme':
      return {
        'saved': await AppearanceStore.apply(null, {
          'wallpaper': 'gradient',
          'style': 'rounded',
          'bubbleRadius': 24,
        }),
      };
    case 'offlineSettings':
      _network.offline = true;
      final changed = await _settings.update({'swipeReply': false});
      return {
        'changed': changed,
        'pending': _settings.syncing,
        'swipe': _settings.flag('swipeReply'),
      };
    case 'room':
      await _draw(
        AndroidChatRoomPage(conversationId: room, peerInfo: {'uid': id}),
      );
      await _visible(find.byType(NChatVoiceRecorder));
      return {};
    case 'composeImage':
      final data = await rootBundle.load(
        'assets/img/profile_decorations/kuma_wraith_frame_v1.webp',
      );
      final editor = _driver.state<EditableTextState>(
        find.byType(EditableText),
      );
      editor.insertContent(
        KeyboardInsertedContent(
          mimeType: 'image/webp',
          uri: 'content://nova/cover',
          data: data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
        ),
      );
      final loc = AppLocalizations.of(_view.currentContext!);
      await _tap(find.byTooltip(loc.ncAttachSendCount('1')));
      return {};
    case 'record':
      final loc = AppLocalizations.of(_view.currentContext!);
      final mic = find.byType(NChatVoiceRecorder);
      await _tap(mic);
      await _visible(find.byTooltip(loc.ncvPreview));
      final recording = _driver.widget<NChatVoiceRecorder>(mic).controller;
      final deadline = DateTime.now().add(const Duration(seconds: 15));
      while (recording.busy || (recording.recorder?.elapsedMs ?? 0) < 1500) {
        if (!recording.active || DateTime.now().isAfter(deadline)) {
          throw StateError('Native recording not ready');
        }
        await _driver.pump(const Duration(milliseconds: 100));
      }
      if (command['cancel'] == true) {
        await _tap(find.byTooltip(loc.ncvDelete));
      } else {
        await _tap(find.byTooltip(loc.ncvPreview));
        await _tap(find.byTooltip(loc.ncvSend));
      }
      await _visible(find.byType(NChatVoiceRecorder));
      final recorder = _driver.widget<NChatVoiceRecorder>(mic).controller;
      return {'active': recorder.active};
    case 'auto':
      final enabled = command['enabled'] == true;
      if (!await _settings.update({
        'autoWifi': enabled,
        'autoMobile': enabled,
        'autoRoaming': enabled,
        'dataSaver': false,
        'lowBandwidth': false,
      }))
        throw StateError('preferences');
      MediaSync.instance.bind(_uid);
      return {
        'enabled': _settings.flag('autoWifi'),
        'network': NChatUsage.instance.network.name,
      };
    case 'network':
      _network.offline = command['offline'] == true;
      _network.stopAt = command['stopAt'] as int?;
      _network.stopDownload = command['stopDownload'] as int?;
      _network.stopAck = command['stopAck'] == true;
      if (_network.offline) {
        MediaSync.instance.bind(null);
      } else {
        await _delivery.resume();
      }
      await NChatUsage.instance.refreshNetwork();
      return {'network': NChatUsage.instance.network.name};
    case 'send':
      final fileName = command['name'] as String;
      if (!RegExp(r'^[a-zA-Z0-9_-]+\.[a-z0-9]+$').hasMatch(fileName))
        throw StateError('fixture');
      final file = File('${_root.path}/$fileName');
      if (!await file.exists()) {
        final http = HttpClient();
        try {
          final response = await (await http.getUrl(
            Uri.https('nova.invalid', '/nchat/v2/fixtures/$fileName'),
          )).close();
          if (response.statusCode != 200) throw StateError('fixture missing');
          await response.pipe(file.openWrite());
        } finally {
          http.close();
        }
      }
      final type = MessageType.fromName(command['type']);
      final dimensions = await MediaPreparation.previewMetadata(file, type);
      final pending = PendingText(
        sender: _uid,
        text: command['caption'] ?? '',
        reply: null,
        replyName: '',
        type: type,
        localPath: file.path,
        original: command['hd'] != true && command['trim'] != true,
        extras: {
          ...dimensions,
          'fileName': fileName,
          if (command['hd'] == true) 'mediaQuality': 'hd',
          if (command['trim'] == true) ...{
            'mediaQuality': 'standard', 'videoStart': 1, 'videoEnd': 4, 'videoMuted': true,
          },
          if (command['once'] == true) 'viewOnce': true,
          if (command['voice'] == true) ...{
            'duration': 3,
            'subtype': 'voice',
            'waveform': [for (var i = 0; i < 40; i++) (i * 47) % 240],
          },
        },
      );
      if (!await _delivery.enqueue(room, pending)) throw StateError('enqueue');
      await _draw(
        Scaffold(
          body: SafeArea(
            child: Center(
              child: NChatBubble(
                message: pending.message,
                pending: [pending],
                conversationId: room,
                mine: true,
                delivery: NChatDelivery.sending,
                canPlayVoice: false,
                canRetry: true,
              ),
            ),
          ),
        ),
      );
      return {
        'operation': pending.message.id,
        'id': attachmentId(_uid, room, pending.message.id),
      };
    case 'state':
      final pending = _delivery
          .box(_uid, room)
          .snapshot
          .where((e) => e.message.id == command['operation'])
          .firstOrNull;
      final entry = await _vault.entry(id);
      return {
        'offline': _network.offline,
        'pending': pending != null,
        'failure': pending?.error,
        'phase': pending?.phase.value.name,
        'message': entry?.messageId,
        'checksum': entry?.checksum,
        'bytes': entry?.size,
        'quality': entry?.metadata['mediaQuality'],
        'type': entry?.metadata['type'],
        'width': entry?.metadata['width'],
        'duration': entry?.metadata['duration'],
        'sent': entry?.sent,
      };
    case 'receive':
      final ref = NovaStore.instance
          .collection('chats')
          .doc(room)
          .collection('messages')
          .doc(command['message']);
      final snap = await ref.get(serverOnly: true);
      final message = ChatMessage.fromMap(snap.data()!, ref.id);
      final task = NChatDownloads.instance.task(room, message);
      final local = await task.start();
      await _draw(
        Scaffold(
          body: SafeArea(
            child: Center(
              child: NChatBubble(
                message: message,
                mine: false,
                conversationId: room,
                delivery: NChatDelivery.sent,
              ),
            ),
          ),
        ),
      );
      if (task.expired && command['resend'] == true) await task.requestResend();
      return {
        'bytes': await local?.length(),
        'failed': task.failed,
        'expired': task.expired,
        'quality': message.extras['mediaQuality'],
        'mime': message.extras['mime'],
      };
    case 'offline-open':
      if (!_network.offline) throw StateError('network is enabled');
      final entry = (await _vault.entry(id))!;
      final message = ChatMessage.fromMap(entry.metadata, entry.messageId);
      final file = await MediaCoordinator.instance.local(_uid, room, message);
      if (file == null) throw StateError('local missing');
      final before = await sha256.bind(file.openRead()).first;
      final manager = NChatDownloads.instance;
      final thumb = manager.task(room, message, thumbnail: true);
      final preview = await thumb.start();
      final cache = await manager.cacheFor(_uid);
      final freed = await manager.remove(_uid, await cache.scan());
      final after = await sha256.bind(file.openRead()).first;
      return {
        'identical': before == after && before.toString() == entry.checksum,
        'preview': preview != null,
        'freed': freed,
        'bytes': await file.length(),
      };
    case 'screen':
      await _draw(switch (command['page']) {
        'backup' => const ChatBackupPage(),
        'monitor' => MediaUsagePage(owner: _uid),
        _ => const NChatStoragePage(),
      });
      return {};
    case 'capture':
      await WidgetsBinding.instance.endOfFrame;
      final boundary =
          _view.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final frame = await boundary.toImage(pixelRatio: 1.5);
      try {
        final png = await frame.toByteData(format: ui.ImageByteFormat.png);
        return {'pixels': base64Encode(png!.buffer.asUint8List())};
      } finally {
        frame.dispose();
      }
    case 'preference':
      await NChatUsage.instance.refreshNetwork();
      return {'network': NChatUsage.instance.network.name};
    case 'reconcile':
      await MediaCoordinator.instance.reconcile(_uid);
      return {};
    case 'report':
      final rights = await MediaGateway(_uid).call('monitor');
      return {
        'active': rights['active'],
        'stored': rights['storedBytes'],
        'pending': rights['pending'],
        'uploaded': rights['uploadedBytes'],
        'downloaded': rights['downloadedBytes'],
      };
    case 'logout':
      await _draw(const Scaffold());
      _authProvider?.dispose();
      _authProvider = null;
      _panels.clear();
      MediaSync.instance.bind(null);
      await _sessions.leave(_uid);
      _settings.detach();
      await _sessions.signOut(_uid);
      return {};
    default:
      throw ArgumentError('unknown command');
  }
}
