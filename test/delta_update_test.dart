import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' show sha256;
import 'package:cryptography/cryptography.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kumaanime/core/update/update.dart';

const _arch = 'arm64-v8a';
const _channel = 'stable';
const _app = 'app.kumaanime';
final _origin = Uri.https('nova.example', '/api');
final _date = DateTime.utc(2026, 12, 29);
final _ed = Ed25519();
late SimpleKeyPair _key;
late UpdateVerifier _verifier;
final _signer = 'c' * 64;

Map<String, dynamic> _file(String text, int size, {bool patch = false}) {
  final bytes = utf8.encode(text);
  final hash = sha256.convert(bytes).toString();
  return {
    'sha256': hash,
    'size': size,
    'url': '$_origin/updates/files/stable/$hash${patch ? '.patch' : ''}',
  };
}

Map<String, dynamic> _set(int seq, {int size = 10000, bool split = false}) => {
  'version': '5.0.261229.0$seq',
  'versionCode': 261229002 + 10 * seq,
  'parts': [
    for (final name in [
      'base',
      if (split) ...['config.arm64_v8a', 'config.en', 'config.xxhdpi', 'world'],
    ])
      {'name': name, ..._file('apk-$seq-$split-$name', size)},
  ],
};

Future<List<Map<String, dynamic>>> _edge(
  Map from,
  Map to,
  int size, {
  String? body,
}) async {
  final files = <Map<String, dynamic>>[];
  for (var i = 0; i < from['parts'].length; i++) {
    final before = from['parts'][i], after = to['parts'][i];
    final source = from['parts'][0]['sha256'],
        target = to['parts'][0]['sha256'];
    final id = '$source:$target:${before['name']}';
    final signature = await _ed.sign(
      sha256.convert(utf8.encode(body ?? id)).bytes,
      keyPair: _key,
    );
    files.add({
      ..._file(body ?? id, size, patch: true),
      'id': id,
      'sourceBase': source,
      'targetBase': target,
      'part': before['name'],
      'sourceSha256': before['sha256'],
      'targetSha256': after['sha256'],
      'sourceSize': before['size'],
      'targetSize': after['size'],
      'sourceVersion': from['version'],
      'targetVersion': to['version'],
      'sourceVersionCode': from['versionCode'],
      'targetVersionCode': to['versionCode'],
      'channel': _channel,
      'applicationId': _app,
      'signerSha256': _signer,
      'architecture': _arch,
      'algorithm': 'hdiff-sf20',
      'minUpdaterVersion': 1,
      'signature': base64Encode(signature.bytes),
      'releaseDate': _date.toIso8601String(),
      'notes': 'Release notes',
      'path': 'Nova-${from['version']}-to-${to['version']}-$i.patch',
    });
  }
  return files;
}

Future<ModuleRelease> _catalog(List<Map> builds, List<Map> edges) async {
  final target = builds.lastWhere((b) => b['parts'].length == 1);
  final body = utf8.encode(
    jsonEncode({
      'generation': _date.millisecondsSinceEpoch,
      'schema': 1,
      'channel': _channel,
      'publishedAt': _date.toIso8601String(),
      'modules': [
        {
          'id': 'core',
          'required': false,
          'version': target['version'],
          'buildNumber': '${target['versionCode']}',
          'minAppVersion': builds.first['version'],
          'minimumSupportedVersion': builds.first['version'],
          'dependencies': {},
          'platform': 'android',
          'architecture': _arch,
          'distribution': 'apk',
          'releaseDate': _date.toIso8601String(),
          'notes': 'Release notes',
          'files': [
            {'path': 'nova.apk', ...target['parts'][0] as Map},
          ],
          'delta': {
            'applicationId': _app,
            'signerSha256': _signer,
            'releases': builds,
            'patches': edges,
          },
        },
      ],
    }),
  );
  final signature = await _ed.sign(body, keyPair: _key);
  final wire = utf8.encode(
    jsonEncode({
      'payload': base64Encode(body),
      'signature': base64Encode(signature.bytes),
    }),
  );
  return (await _verifier.verify(wire, _channel)).applications.single;
}

InstalledPackage _installed(Map build, [Map changes = const {}]) =>
    InstalledPackage.fromPlatform({
      'applicationId': _app,
      'signerSha256': _signer,
      'architecture': _arch,
      ...build,
      ...changes,
    });

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final first = _set(1), middle = _set(2), last = _set(3);
  final builds = [first, middle, last];
  final installed = _installed(first);
  final rejected = throwsA(isA<UpdateFailure>());
  UpdatePath select(
    ModuleRelease app, {
    InstalledPackage? device,
    int free = 1000000,
    String channel = _channel,
    bool split = false,
    Set<String>? local,
  }) => UpdatePathResolver.resolve(
    app,
    device ?? installed,
    availableBytes: free,
    split: split,
    installedChannel: channel,
    local: local,
  );

  setUpAll(() async {
    _key = await _ed.newKeyPairFromSeed(
      Uint8List.fromList(List.generate(32, (i) => i + 1)),
    );
    _verifier = UpdateVerifier(
      origin: _origin,
      publicKey: base64Encode((await _key.extractPublicKey()).bytes),
    );
  });

  test('rebuild cost, free space, cumulative and sequential sizes change the recommended path', () async {
    Future<ModuleRelease> catalog(int direct) async => _catalog(builds, [
      ...await _edge(middle, last, 300),
      ...await _edge(first, last, direct),
      ...await _edge(first, middle, 500),
    ]);
    final app = await catalog(4900);
    final best = select(app);
    expect(best.downloadSize, 800);
    expect(best.steps.map((s) => s.target.version), [
      middle['version'],
      last['version'],
    ]);
    expect(select(await catalog(900)).steps, hasLength(1));
    expect(select(app, free: 20000).downloadSize, 4900);
    expect(select(app, device: _installed(middle)).downloadSize, 300);
    expect(select(app, free: 19999).incremental, isTrue);
    expect(
      select(
        app,
        local: {app.delta!.steps[1].patches.single.file.sha256},
      ).downloadSize,
      4900,
    );
    expect(() => select(app, local: {best.files.first.sha256}), rejected);
    expect(
      () => select(
        app,
        local: {best.files.first.sha256, best.files.last.sha256},
        free: 42,
      ),
      rejected,
    );
    for (final size in [9000, 10001]) {
      final path = select(
        await _catalog(builds, await _edge(first, last, size)),
      );
      expect(path.files.single.url.path, endsWith('.patch'));
      expect(path.downloadSize, size);
    }
  });

  test('only the exact package, source checksum, signer, channel, ABI and build may patch', () async {
    final edges = await _edge(first, last, 500);
    final app = await _catalog(builds, edges);
    for (final change in [
      {'applicationId': 'app.kumaanime.godot'},
      {'signerSha256': 'f' * 64},
      {'architecture': 'armeabi-v7a'},
      {'versionCode': 261229011},
      {'version': middle['version']},
      {'parts': middle['parts']},
      {
        'parts': [
          {...first['parts'][0] as Map, 'size': 99},
        ],
      },
    ]) {
      final device = _installed(first, change);
      expect(
        select(app, device: device).incremental,
        isFalse,
        reason: change.keys.toString(),
      );
      expect(
        () => select(app, device: device, local: {edges.single['sha256']}),
        rejected,
      );
    }
    expect(select(app, channel: 'beta').incremental, isFalse);
    for (final unsupported in [
      {'minUpdaterVersion': 2},
      {'algorithm': 'other'},
    ]) {
      expect(
        select(
          await _catalog(builds, [
            {...edges.single, ...unsupported},
          ]),
        ).incremental,
        isFalse,
      );
    }
  });

  test('split sets require all ABI, density, language and feature parts, never a lone base', () async {
    final a = _set(1, split: true), b = _set(3, split: true);
    final sets = [...builds, a, b];
    final patches = await _edge(a, b, 100);
    final app = await _catalog(sets, patches);
    final selected = select(app, split: true, device: _installed(a));
    expect(selected.files, hasLength(5));
    expect(selected.fullSize, 50000);
    expect(selected.downloadSize, 500);
    expect(selected.full.artifacts.map((f) => f.path), [
      'base',
      'config.arm64_v8a',
      'config.en',
      'config.xxhdpi',
      'world',
    ]);
    await expectLater(_catalog(sets, patches.sublist(1)), rejected);
    final changed = List<Map>.from(a['parts']);
    changed[1] = {...changed[1], 'sha256': '0' * 64};
    expect(
      select(
        app,
        split: true,
        device: _installed(a, {'parts': changed}),
      ).incremental,
      isFalse,
    );
    expect(
      () => select(
        app,
        split: true,
        device: _installed(a, {'parts': changed.sublist(0, 3)}),
      ),
      rejected,
    );
    expect(
      () => select(
        app,
        split: true,
        device: _installed(a),
        local: {patches.first['sha256']},
      ),
      rejected,
    );
  });

  test('detached patch signatures and complete bytes are required even inside an authentic envelope', () async {
    const body = 'HDIFFSF20&\x00signed bytes';
    final bytes = utf8.encode(body);
    final edge = (await _edge(first, last, bytes.length, body: body)).single;
    final dir = await Directory.systemTemp.createTemp('nova-local-delta-');
    addTearDown(() => dir.delete(recursive: true));
    final file = await File('${dir.path}/update.patch').writeAsBytes(bytes);
    final verifier = PatchVerifier(_verifier);
    final patch = select(await _catalog(builds, [edge])).patches.values.single;
    await verifier.verify(file, patch);
    const renamed = 'PK\x03\x04not a delta';
    final invalidFormat = select(
      await _catalog(
        builds,
        await _edge(first, last, renamed.length, body: renamed),
      ),
    );
    await file.writeAsString(renamed);
    await expectLater(
      verifier.verify(file, invalidFormat.patches.values.single),
      rejected,
    );
    await file.writeAsBytes([...bytes.take(bytes.length - 1), 0]);
    await expectLater(verifier.verify(file, patch), rejected);
    await file.writeAsBytes(bytes);
    final forged = select(
      await _catalog(builds, [
        {...edge, 'signature': base64Encode(Uint8List(64))},
      ]),
    );
    await expectLater(
      verifier.verify(file, forged.patches.values.single),
      rejected,
    );
    for (final invalid in [
      {'path': '../escape.patch'},
      {'path': 'full.apk'},
      {'applicationId': 'invalid'},
      {'sourceSize': 1},
      {'sourceVersion': middle['version']},
      {'targetVersionCode': 42},
      {'channel': 'beta'},
      {
        'url':
            'http://nova.example/api/updates/files/stable/${edge['sha256']}.patch',
      },
      {'signature': ''},
    ]) {
      await expectLater(
        _catalog(builds, [
          {...edge, ...invalid},
        ]),
        rejected,
      );
    }
  });

  test('the full package remains selectable when JNI or source bytes are unavailable', () async {
    final app = await _catalog(builds, await _edge(first, last, 300));
    final dir = await Directory.systemTemp.createTemp('nova-capability-');
    addTearDown(() => dir.delete(recursive: true));
    final store = UpdateStore(dir, _verifier);
    final platform = {
      'platform': 'android',
      'distribution': 'apk',
      'packageName': _app,
      'buildNumber': '${first['versionCode']}',
      'version': '${first['version']}',
      'architecture': _arch,
      'apkArchitecture': _arch,
      'signerSha256': _signer,
      'updaterVersion': '0',
    };
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    var reads = 0;
    messenger.setMockMethodCallHandler(DownloadManager.platformChannel, (
      call,
    ) async {
      expect(call.method, 'readInstalled');
      if (++reads == 1) throw PlatformException(code: 'verification');
      return {
        'applicationId': _app,
        'signerSha256': _signer,
        'architecture': _arch,
        ...first,
      };
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(
        DownloadManager.platformChannel,
        null,
      ),
    );
    final engine = NovaDeltaUpdateEngine(store, DownloadManager(), platform);
    expect((await engine.select(app))!.downloadSize, last['parts'][0]['size']);
    expect(reads, 0);
    platform['updaterVersion'] = '1';
    expect((await engine.select(app))!.incremental, isFalse);
    expect((await engine.select(app))!.downloadSize, 300);
    expect(reads, 2);
    platform['signerSha256'] = 'b' * 64;
    expect(await engine.select(app), isNull);
    platform['signerSha256'] = _signer;
    platform['buildNumber'] = '${last['versionCode']}';
    expect(await engine.select(app), isNull);
    platform['buildNumber'] = '${first['versionCode']}';
    platform['version'] = '${last['version']}';
    expect(await engine.select(app), isNull);
  });

  test('a split installation without a decoder requires the entire matching signed set', () async {
    final from = _set(1, split: true), to = _set(3, split: true);
    final app = await _catalog([
      ...builds,
      from,
      to,
    ], await _edge(from, to, 300));
    final platform = {
      'platform': 'android',
      'distribution': 'apk',
      'packageName': _app,
      'version': '${from['version']}',
      'buildNumber': '${from['versionCode']}',
      'architecture': _arch,
      'signerSha256': _signer,
      'updaterVersion': '0',
      'hasSplits': 'true',
      'splitNames': 'config.arm64_v8a:config.en:config.xxhdpi:world',
    };
    final engine = NovaDeltaUpdateEngine(
      UpdateStore(Directory.systemTemp, _verifier),
      DownloadManager(),
      platform,
    );
    final path = await engine.select(app);
    expect(path!.incremental, isFalse);
    expect(path.artifacts.map((f) => f.path), [
      'base',
      'config.arm64_v8a',
      'config.en',
      'config.xxhdpi',
      'world',
    ]);
    platform['splitNames'] = 'config.arm64_v8a:config.id:config.xxhdpi:world';
    expect(await engine.select(app), isNull);
  });

  test('declared legacy capability and non-advancing release codes never authorize patches', () async {
    final legacy = {...first, 'updaterVersion': 0};
    final edge = await _edge(first, last, 400);
    final app = await _catalog([legacy, last], edge);
    expect(select(app).incremental, isFalse);
    expect(() => select(app, local: {edge.single['sha256']}), rejected);
    expect(() => select(app, device: _installed(last)), rejected);
    await expectLater(
      _catalog([
        {...first, 'versionCode': last['versionCode']},
        last,
      ], []),
      rejected,
    );
    await expectLater(
      _catalog([
        {...first, 'updaterVersion': -1},
        last,
      ], []),
      rejected,
    );
    final split = _set(1, split: true);
    split['parts'][1] = {
      ...split['parts'][0] as Map<String, dynamic>,
      'name': 'config.arm64_v8a',
    };
    await expectLater(_catalog([split, last], []), rejected);
  });

  test('abandoned reconstruction and cache cleanup affect only updater APK staging', () async {
    final dir = await Directory.systemTemp.createTemp('nova-recover-');
    addTearDown(() => dir.delete(recursive: true));
    final store = UpdateStore(Directory('${dir.path}/nova-updates'), _verifier);
    await store.open();
    final path = select(await _catalog(builds, await _edge(first, last, 400)));
    final storage = UpdateStorageManager(store);
    final intermediate = await storage
        .staged('1' * 64)
        .writeAsString('partial APK');
    final pending = await File('${store.apk.parent.path}/.nova-patch-temp.tmp')
        .writeAsString('unfinished');
    final world = await store.object('d' * 64).writeAsString('verified-world');
    await store.apk.writeAsString('ready');
    await storage.clear(keep: path);
    expect(await intermediate.exists(), isFalse);
    expect(await pending.exists(), isFalse);
    expect(await store.apk.readAsString(), 'ready');
    await storage.clear();
    expect(await store.apk.exists(), isFalse);
    expect(await world.readAsString(), 'verified-world');
  });
}
