import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:hive/hive.dart';
import 'package:kumaanime/core/app/firebaseBootstrap.dart';
import 'package:kumaanime/core/app/runtimeDatas.dart';
import 'package:kumaanime/core/commons/enums/hiveEnums.dart';
import 'package:kumaanime/core/data/types.dart';
import 'package:kumaanime/core/design_system/design_system.dart'
    show NovaEventScope;
import 'package:kumaanime/core/messages/chatService.dart';
import 'package:kumaanime/core/messages/nchatAccountService.dart';
import 'package:kumaanime/core/monetization/novaFunctions.dart';
import 'package:kumaanime/core/social/socialService.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/core/ui/ui.dart' show AppTheme;
import 'package:kumaanime/features/nchat/calls/rooms/room_call.dart';
import 'package:kumaanime/features/nchat/calls/rooms/room_page.dart';
import 'package:kumaanime/features/nchat/calls/rooms/room_repository.dart';
import 'package:kumaanime/features/nchat/calls/widgets/call_session_host.dart';
import 'package:kumaanime/features/nchat/settings/security/device_protection.dart';
import 'package:kumaanime/features/nchat/settings/security/session_client.dart';
import 'package:kumaanime/features/nchat/settings/storage/usage.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/models/notification.dart';
import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider/path_provider.dart';

class _Local extends HttpOverrides {
  @override
  HttpClient createHttpClient(SecurityContext? context) =>
      _Client(super.createHttpClient(context)..findProxy = null);
}

class _Client implements HttpClient {
  _Client(this.client);
  final HttpClient client;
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
    if (url.scheme != 'https' ||
        url.host != 'nova.invalid' ||
        url.userInfo.isNotEmpty) {
      throw const SocketException('QA origin only');
    }
    final target = url.path.startsWith('/nchat/v2/')
        ? Uri.http('127.0.0.1:38766', url.path.substring(6))
        : Uri.http('127.0.0.1:38767', url.path);
    return (await client.openUrl(method, target))..followRedirects = false;
  }

  @override
  void close({bool force = false}) => client.close(force: force);
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnsupportedError('${invocation.memberName}');
}

final _nav = GlobalKey<NavigatorState>();
final _roomKey = GlobalKey();
late RoomRepository _repo;
late RoomCall _call;
String? _frameFailure;

Future<void> _until(bool Function() done, String label) async {
  final wait = Stopwatch()..start();
  while (!done()) {
    if (_call.error != null) throw _call.error!;
    if (_frameFailure != null || wait.elapsed.inSeconds > 38) {
      throw StateError(
        _frameFailure ??
            '$label: ${_call.phase.name} ${_call.together.failure}',
      );
    }
    await Future<void>.delayed(const Duration(milliseconds: 120));
  }
}

Future<void> _login(Map<String, dynamic> data) async {
  final uid = data['uid'] as String;
  Hive.init('${(await getApplicationSupportDirectory()).path}/together');
  for (final box in HiveBox.values) {
    await Hive.openBox(box.boxName);
  }
  final app = await Firebase.initializeApp(
    name: defaultFirebaseAppName,
    demoProjectId: 'demo-nova-nchat',
  );
  if (app.options.projectId != 'demo-nova-nchat')
    throw StateError('Wrong project');
  final auth = FirebaseAuth.instance;
  await auth.useAuthEmulator('127.0.0.1', 39199, automaticHostMapping: false);
  await auth.signInWithEmailAndPassword(
    email: data['email'],
    password: data['password'],
  );
  if (auth.currentUser?.uid != uid) throw StateError('Wrong identity');
  FirebaseBootstrap.initialized = true;
  await DeviceProtection.instance.bind(uid);
  await NChatSessionClient.instance.register(uid);
  await SocialService.instance.init();
  await NChatAccountService.instance.load();
  await ChatService.instance.loadPrefs();
  await NotificationService().init(requestPermission: false);
  NChatUsage.instance.start();
  _repo = RoomRepository(uid);
}

Future<Map<String, dynamic>> _exercise(Map<String, dynamic> data) async {
  final action = data['action'];
  switch (action) {
    case 'login':
      await _login(data);
      return {'premium': await _repo.shareLimit() != null};
    case 'create':
      final room = await _repo.create(
        data['group'],
        'Nova Together',
        video: data['video'],
        channel: data['channel'],
        limit: 2,
        wallpaper: 'ocean',
        private: true,
        invitees: [data['peer']],
      );
      return {'id': room.id};
    case 'join':
      final room = (await _repo.list(data['group'])).rooms
          .singleWhere((r) => r.id == data['id']);
      _call = RoomCall(_repo, room, mic: true, camera: room.video);
      Widget page(BuildContext context) => RoomPage(_call, key: _roomKey);
      if (!_call.reserve(page)) throw StateError('Busy');
      unawaited(
        _nav.currentState!.push(MaterialPageRoute<void>(builder: page)),
      );
      await _until(() => _call.ready, 'connect');
    case 'remote':
      await _until(
        () => _call.members.length == 1 && _call.members.first.mic,
        'mic',
      );
      final feed = _call.members.single.feed;
      if (data['video'] == true) {
        await _until(
          () => (_call.remote(feed)?.videoWidth ?? 0) > 0,
          'decoded video',
        );
      }
      if (data['share'] == true) {
        await _until(
          () =>
              _call.members.single.sharing &&
              (_call.remote(feed)?.videoHeight ?? 0) > 0,
          'shared screen',
        );
      }
      return {
        'width': _call.remote(feed)?.videoWidth,
        'height': _call.remote(feed)?.videoHeight,
        'host': _call.host,
        'sharing': _call.members.single.sharing,
        'ready': _call.ready,
      };
    case 'talk':
      _call.toggleMic();
      if (_call.mic) throw StateError('Unmuted');
      _call.pushToTalk(true);
      if (!_call.mic) throw StateError('PTT');
      _call.pushToTalk(false);
      _call.toggleMic();
      _call.toggleDeafen();
      if (!_call.deafened || _call.mic) throw StateError('Deafen');
      _call.toggleDeafen();
      final feed = _call.members.single.feed;
      await _call.setVolume(feed, .5);
      if (_call.volume(feed) != .5) throw StateError('Volume');
    case 'camera':
      if (!await _call.toggleCamera()) throw StateError('Camera');
    case 'transfer':
      if (!await _call.control(
        RoomCommand.transfer,
        enable: true,
        target: _call.members.single.feed,
      )) {
        throw StateError('Host transfer');
      }
    case 'host':
      await _until(() => _call.host, 'host');
    case 'project':
      final success = await _call.share(
        quality: 0,
        internalAudio: data['audio'] == true,
      );
      return {'success': success, 'sharing': _call.sharing};
    case 'pauseShare':
      if (!await _call.pauseShare()) throw StateError('Pause share');
    case 'watch':
      final session = _call.together;
      final opened = session.open(
        _roomKey.currentContext!,
        _call,
        seed: (
          contentId: data['contentId'] as String,
          unitId: data['unitId'] as String,
        ),
      );
      await WidgetsBinding.instance.endOfFrame;
      _nav.currentState!.pop();
      await opened;
      if (_call.host) {
        if (!await session.choose((
          contentId: data['contentId'],
          unitId: data['unitId'],
        ))) {
          throw StateError('Selection refused');
        }
      } else {
        await _until(() => session.available, 'late join');
        session.join();
      }
      await _until(() => session.prepared, 'player admission');
    case 'play':
      if (!await _call.together.play(countdown: 2)) throw StateError('Play');
    case 'progress':
      final session = _call.together;
      await _until(
        () =>
            (session.player?.controls.snapshot.position.inMilliseconds ?? 0) >
            600,
        'media progress',
      );
      return {
        'ms': session.player!.controls.snapshot.position.inMilliseconds,
        'viewers': session.state?.ready.length,
      };
    case 'leave':
      await _call.lease.leave();
      return {'ended': !_call.lease.current};
    default:
      throw ArgumentError('Unknown action');
  }
  return {
    'ready': _call.ready,
    'mic': _call.mic,
    'camera': _call.camera,
    'paused': _call.sharePaused,
  };
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (!kDebugMode ||
      !Platform.isAndroid ||
      novaApiBaseUrl != 'https://nova.invalid' ||
      (await PackageInfo.fromPlatform()).packageName !=
          'app.kumaanime.togetherqa') {
    throw StateError('Isolated QA package required');
  }
  HttpOverrides.global = _Local();
  currentUserSettings = SettingsModal(
    darkMode: true,
    locale: 'id',
    cardScale: 1,
  );
  userPreferences = UserPreferencesModal.defaults();
  FlutterError.onError = (details) {
    _frameFailure ??= details.exceptionAsString().split('\n').first;
    FlutterError.presentError(details);
  };
  runApp(
    MaterialApp(
      navigatorKey: _nav,
      debugShowCheckedModeBanner: false,
      theme: AppTheme.build(appTheme),
      locale: const Locale('id'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        ...GlobalMaterialLocalizations.delegates,
      ],
      builder: (_, child) => AppNotificationHost(
        child: NovaEventScope(
          child: CallSessionHost(navigatorKey: _nav, child: child!),
        ),
      ),
      home: const Scaffold(),
    ),
  );
  await WidgetsBinding.instance.endOfFrame;
  final socket = await Socket.connect(
    InternetAddress.loopbackIPv4,
    38763,
    timeout: const Duration(seconds: 10),
  );
  try {
    await for (final line
        in socket
            .cast<List<int>>()
            .transform(utf8.decoder)
            .transform(const LineSplitter())) {
      final data = jsonDecode(line) as Map<String, dynamic>;
      final result = await _exercise(data);
      if (_frameFailure != null) throw StateError(_frameFailure!);
      socket.writeln(jsonEncode(result));
    }
  } catch (error, stack) {
    socket.writeln(
      jsonEncode({
        'failed': switch (error) {
          StateError(:final message) => message,
          NovaMemberException(:final message) => message,
          FirebaseException(:final code) => code,
          _ => error.runtimeType.toString(),
        },
        'at': stack.toString().split('\n').take(4).toList(),
      }),
    );
    await socket.flush();
  } finally {
    socket.destroy();
  }
}
