import 'package:firebase_auth/firebase_auth.dart';
import 'package:kumaanime/core/app/firebaseBootstrap.dart';
import 'package:kumaanime/core/auth/services/session_tokens.dart';
import 'package:kumaanime/core/audio/audio_session_manager.dart';
import 'package:kumaanime/core/services/nova_world_cloud.dart';
import 'package:kumaanime/core/services/nova_world_store.dart';

String novaWorldServer(String value) {
  if (!value.startsWith('wss://') || value.contains(RegExp(r'[\s\\]'))) {
    return '';
  }
  final uri = Uri.tryParse(value);
  if (uri == null ||
      uri.host.isEmpty ||
      uri.userInfo.isNotEmpty ||
      uri.hasFragment ||
      uri.port > 65535 ||
      (uri.hasPort && uri.port == 0)) {
    return '';
  }
  return value;
}

/// The native close command only requests shutdown. Its open future is the
/// activity result, so a call must also wait for that result before using audio.
Future<bool?> openNovaWorldWithAudio({
  required Future<bool> Function() open,
  required Future<void> Function() close,
}) async {
  Future<bool>? activity;
  final sessions = AudioSessionManager.instance;
  final lease = await sessions.acquire(
    AudioUse.world,
    resumeMedia: false,
    onInterrupt: () async {
      await close();
      await activity;
    },
  );
  if (lease == null) return null;
  try {
    if (!lease.isActive || sessions.inCall) return null;
    activity = open();
    return await activity;
  } finally {
    await lease.release();
  }
}

final class NovaWorldLaunch {
  NovaWorldLaunch({
    required this.uid,
    required this.guest,
    required this.reduced,
    required this.saver,
    String server = const String.fromEnvironment('NOVA_WORLD_SERVER'),
  }) : owner = worldOwner(uid, guest: guest),
       server = novaWorldServer(server);

  final String? uid;
  final bool guest;
  final bool reduced;
  final bool saver;
  final String owner;
  final String server;

  bool get current {
    if (!FirebaseBootstrap.initialized) return guest && uid == null;
    final user = FirebaseAuth.instance.currentUser;
    return user?.uid == uid && (user?.isAnonymous ?? true) == guest;
  }

  Future<String> token({bool refresh = false}) async {
    if (server.isEmpty || guest || !current) return '';
    final user = FirebaseAuth.instance.currentUser!;
    try {
      final value = await SessionTokens.read(user, refresh: refresh)
          .timeout(const Duration(seconds: 10));
      return current ? value ?? '' : '';
    } on Exception {
      return '';
    }
  }

  Future<Map<String, Object?>> prepare() async {
    final store = await NovaWorldStore.open(owner);
    final WorldSave local;
    try {
      local = await store.read();
    } finally {
      await store.close();
    }
    WorldSync? metadata;
    if (!guest && server.isEmpty && current) {
      try {
        // Send the base revision only. Uploading a dirty v1 branch or choosing
        // either side of a conflict belongs exclusively to the legacy game.
        metadata = await NovaWorldCloud(uid!)
            .sync(WorldSave(revision: local.revision));
      } on Exception {
        // The local journey is playable without Firebase season metadata.
      }
    }
    return boot(local, metadata: metadata, idToken: await token());
  }

  Map<String, Object?> boot(
    WorldSave local, {
    WorldSync? metadata,
    required String idToken,
  }) {
    final save = local.payload == null
        ? metadata?.remote.decode()
        : local.decode();
    return {
      'type': 'boot',
      'uid': owner,
      'guest': guest,
      'save': save,
      'online': {
        'name': guest ? 'Tamu' : 'Penjelajah',
        'connected': false,
        'calendar': null,
        'board': const [],
        'peers': const [],
        'guild': '',
        ...?metadata?.online,
      },
      'reduced': reduced,
      'saver': saver,
      'server': server,
      'token': server.isEmpty || guest ? '' : idToken,
    };
  }
}
