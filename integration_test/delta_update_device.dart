// Run two consecutively versioned QA APKs on a disposable Android emulator
// with a dedicated signer, Auth emulator and loopback TLS updates gateway.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:http/io_client.dart';
import 'package:kumaanime/core/app/firebaseBootstrap.dart';
import 'package:kumaanime/core/app/runtimeDatas.dart';
import 'package:kumaanime/core/app/version.dart';
import 'package:kumaanime/core/auth/services/nova_session_key.dart';
import 'package:kumaanime/core/data/hive.dart';
import 'package:kumaanime/core/data/settings.dart';
import 'package:kumaanime/core/data/types.dart';
import 'package:kumaanime/core/messages/messageModels.dart';
import 'package:kumaanime/core/monetization/novaFunctions.dart'
    show novaApiBaseUrl;
import 'package:kumaanime/core/music/repositories/music_library_store.dart';
import 'package:kumaanime/core/social/profile_effect.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/core/update/update.dart';
import 'package:kumaanime/features/avatar_decoration/services/decoration_cache.dart';
import 'package:kumaanime/features/nchat/backup/restored_history.dart';
import 'package:kumaanime/features/nchat/settings/storage/cache.dart';
import 'package:kumaanime/features/nchat/settings/storage/media_policy.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';

void require(bool ok, String message) {
  if (!ok) throw StateError(message);
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  const tls = String.fromEnvironment('NOVA_QA_CA');
  const pin = String.fromEnvironment('NOVA_UPDATE_PUBLIC_KEY');
  final origin = UpdateManifestService.origin;
  require(
    Platform.isAndroid &&
        novaApiBaseUrl == 'https://nova.invalid' &&
        origin.host == '127.0.0.1' &&
        tls.isNotEmpty &&
        pin.isNotEmpty,
    'Isolated QA inputs required',
  );
  final trust = SecurityContext()
    ..setTrustedCertificatesBytes(base64Decode(tls));
  HttpClient client() => HttpClient(context: trust);
  await AppVersion.init();
  await Hive.initFlutter();
  final box = await appBox();
  final support = await getApplicationSupportDirectory();
  final store = UpdateStore(
    Directory('${support.path}/nova-updates'),
    UpdateVerifier(origin: origin),
  );
  await store.open();
  final first = !box.containsKey('delta.owner');
  await Firebase.initializeApp();
  final auth = FirebaseAuth.instance;
  await auth.useAuthEmulator('127.0.0.1', 9099, automaticHostMapping: false);
  FirebaseBootstrap.initialized = true;
  if (first) {
    require(
      auth.currentUser == null && (await store.load('history')).isEmpty,
      'Fresh emulator required',
    );
    final random = Random.secure();
    await auth.createUserWithEmailAndPassword(
      email: 'delta-${DateTime.now().microsecondsSinceEpoch}@example.test',
      password: base64Url.encode(List.generate(24, (_) => random.nextInt(256))),
    );
  }
  final user = auth.currentUser!;
  final proof = sha256
      .convert(utf8.encode((await NovaSessionKey.headers(user)).values.single))
      .toString();
  final media = await ChatCache.open(user.uid);
  final record = CacheRecord(
    room: 'delta-qa',
    id: cacheDigest('image'),
    extension: 'png',
    name: 'frame.png',
    category: CacheCategory.images,
  );
  final marker = File('${support.path}/delta-qa-ready');
  final decorations = await DecorationCache.instance.load();
  final updater = UpdateController(
    downloads: DownloadManager(clientFactory: client),
    service: UpdateManifestService(store, client: IOClient(client())),
  );
  if (first) {
    await Settings().writeSettings(
      SettingsModal(locale: 'id', darkMode: true, skipDuration: 33),
    );
    await media.prepare();
    await media.register(record, null);
    await media.file(record).writeAsBytes([9, 4, 12], flush: true);
    await RestoredHistory.insert(user.uid, 'delta-qa', [
      ChatMessage(
        id: 'one',
        senderId: user.uid,
        text: 'offline message',
        createdAt: DateTime.utc(2026, 1, 1),
      ),
    ]);
    await box.putAll({
      'music.youtube.playlists': {
        'Weekend': [
          {'id': 'saved1', 'title': 'Saved', 'artist': 'QA', 'seconds': 120},
        ],
      },
      'delta.decoration': decorations.keys.first,
      'delta.effect': const ProfileEffectSettings(
        seconds: 2,
        intensity: 0.5,
      ).toMap(),
      'delta.login': proof,
      'delta.version': AppVersion.instance.version,
      'delta.owner': user.uid,
    });
    await box.flush();
    await store.save(
      'preferences',
      const UpdatePreferences(
        background: false,
        wifiOnly: false,
        autoCheck: false,
      ).toJson(),
    );
  }
  await updater.initialize();
  require(updater.error == null, 'Update initialization: ${updater.error}');
  final settings = currentUserSettings = await Settings().getSettings();
  require(
    user.uid == box.get('delta.owner') &&
        proof == box.get('delta.login') &&
        (await user.getIdToken(true))?.isNotEmpty == true,
    'Session changed',
  );
  require(
    settings.locale == 'id' &&
        settings.skipDuration == 33 &&
        settings.darkMode == true,
    'Settings changed',
  );
  require(
    (await RestoredHistory.older(user.uid, 'delta-qa')).single.text ==
        'offline message',
    'Chat lost',
  );
  require(
    media.get(record.id) != null &&
        (await media.file(record).readAsBytes()).join(',') == '9,4,12',
    'Media lost',
  );
  require(
    MusicLibraryStore(box).readPlaylists()['Weekend']?.single.id == 'saved1',
    'Playlist migration failed',
  );
  require(
    decorations.containsKey(box.get('delta.decoration')) &&
        ProfileEffectSettings.fromMap(box.get('delta.effect')).intensity == 0.5,
    'Cosmetics lost',
  );
  final advanced = box.get('delta.version') != updater.currentVersion;
  if (advanced) {
    require(
      updater.history.any(
            (r) =>
                r.id == 'core' &&
                r.version == updater.currentVersion &&
                r.status == UpdateStatus.success,
          ) &&
          !await store.apk.exists(),
      'Unconfirmed install or stale APK',
    );
    require(
      updater.worldReady &&
          await marker.readAsString() ==
              (updater.resources.hashes.toList()..sort()).join(','),
      'World resources changed',
    );
    debugPrint(
      'NOVA_DELTA PASS ${updater.currentVersion} session hive settings chat media playlist decoration effects world=${updater.resources.hashes.length}',
    );
  } else {
    await updater.check();
    require(
      updater.error == null && updater.core.patchCount > 0,
      'No compatible delta: ${updater.error}',
    );
    if (!updater.worldReady) {
      await updater.installWorld();
      await Future.doWhile(() async {
        await Future<void>.delayed(const Duration(milliseconds: 250));
        require(
          updater.error == null &&
              !updater.modules.any(
                (item) => item.status == UpdateStatus.failed,
              ),
          'World download failed',
        );
        return !updater.worldReady;
      }).timeout(const Duration(seconds: 90));
      await marker.writeAsString(
        (updater.resources.hashes.toList()..sort()).join(','),
        flush: true,
      );
    }
    debugPrint(
      'NOVA_DELTA READY ${updater.currentVersion} patch=${updater.core.downloadSize} world=${updater.resources.hashes.length}',
    );
  }
  String? prior;
  updater.addListener(() {
    final state = updater.core;
    final status = '${state.status.name}/${state.patchStage}/${state.error}';
    if (status != prior) debugPrint('NOVA_DELTA $status');
    prior = status;
  });
  runApp(
    MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: AppTheme.build(AppColors.dark),
      locale: const Locale('en'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        ...GlobalMaterialLocalizations.delegates,
      ],
      home: UpdateCenterPage(controller: updater),
    ),
  );
}
