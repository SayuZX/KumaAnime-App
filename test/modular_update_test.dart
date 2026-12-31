import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart' show sha256;
import 'package:cryptography/cryptography.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' show AppLifecycleState;
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:kumaanime/core/update/update.dart';

const app = '5.0.261229.01';
const next = '5.0.261229.02';
const pack = '1.2.261229.01';
const changed = '1.2.261229.02';
final origin = Uri.parse('https://updates.example/nova-api');
final _date = DateTime.utc(2026, 12, 29);
final _signer = Ed25519();
late SimpleKeyPair _identity;
late String _pin;

Future<Uint8List> signed(
  List<Map<String, Object?>> modules, {
  int generation = 1,
  String channel = 'stable',
}) async {
  final date = _date.add(Duration(milliseconds: generation));
  final bytes = utf8.encode(
    jsonEncode({
      'schema': 1,
      'publishedAt': date.toIso8601String(),
      'generation': date.millisecondsSinceEpoch,
      'channel': channel,
      'modules': modules,
    }),
  );
  final signature = await _signer.sign(bytes, keyPair: _identity);
  return utf8.encode(
    jsonEncode({
      'payload': base64Encode(bytes),
      'signature': base64Encode(signature.bytes),
    }),
  );
}

Map<String, Object?> module(
  String id,
  Map<String, String> files, {
  String version = pack,
  String min = app,
  Map<String, String> dependencies = const {},
  String channel = 'stable',
}) => {
  'id': id,
  'minAppVersion': min,
  'version': version,
  'releaseDate': _date.toIso8601String(),
  'notes': 'Notes for $id',
  'required': false,
  'dependencies': dependencies,
  'files': files.entries.map((entry) {
    final bytes = utf8.encode(entry.value);
    final hash = sha256.convert(bytes).toString();
    return {
      'path': entry.key,
      'size': bytes.length,
      'sha256': hash,
      'url': '$origin/updates/files/$channel/$hash',
    };
  }).toList(),
};

Map<String, Object?> core({
  String distribution = 'apk',
  String arch = 'arm64-v8a',
  String floor = app,
  bool critical = false,
}) {
  final ios = distribution == 'appstore' || distribution == 'testflight';
  return {
    ...module(
      'core',
      distribution == 'apk' ? {'nova.apk': 'package bytes'} : {},
      version: next,
    ),
    'platform': ios ? 'ios' : 'android',
    'distribution': distribution,
    'architecture': distribution == 'apk' ? arch : 'universal',
    'buildNumber': ios ? '2612.29.2' : '261229022',
    'minimumSupportedVersion': floor,
    'critical': critical,
    if (floor != app || critical) 'mandatoryReason': 'Unsupported API',
    if (distribution != 'apk')
      'storeUrl': switch (distribution) {
        'play' => 'https://play.google.com/store/apps/details?id=app.kumaanime',
        'appstore' => 'https://apps.apple.com/app/id1234',
        _ => 'https://testflight.apple.com/join/1234',
      },
  };
}

class _Device extends DownloadManager {
  final conditions = StreamController<void>.broadcast();
  final requests = <String>[];
  final data = <String, List<int>>{};
  String? corrupt;
  String? launched;
  int installs = 0;
  String? rejection;
  bool online = true, wifi = true, onPower = true;
  bool hasSplits = false;
  final metadata = <String, String>{};
  int free = 1 << 30;
  void provide(String body) {
    final bytes = utf8.encode(body);
    data[sha256.convert(bytes).toString()] = bytes;
  }

  @override
  Stream<void> get changes => conditions.stream;
  @override
  Future<bool> charging() async => onPower;
  @override
  Future<Set<String>> networks() async => {
    if (!online) 'none' else if (wifi) 'wifi' else 'mobile',
  };
  @override
  Future<int?> availableStorage() async => free;
  @override
  Future<Map<String, String>> platformInfo() async => {
    'platform': 'android',
    'distribution': 'apk',
    'architecture': 'arm64-v8a',
    'buildNumber': '261229012',
    'packageName': 'app.kumaanime',
    'hasSplits': hasSplits.toString(),
    ...metadata,
  };
  @override
  Future<void> download({
    required String id,
    required Uri url,
    required File target,
    required int size,
    required Map<String, String> headers,
    required void Function(int, double) onProgress,
  }) async {
    requests.add(id);
    final bytes = data[id]!;
    await target.writeAsBytes(
      id == corrupt ? List.filled(size, 0) : bytes,
      flush: true,
    );
    onProgress(bytes.length, 1024);
  }

  @override
  Future<void> installApk(
    File file,
    String expectedBuild, {
    required String version,
    required List<Map<String, Object>> parts,
  }) async {
    installs++;
    if (rejection case final reason?) throw PlatformException(code: reason);
    launched = '$expectedBuild:${await file.readAsString()}';
  }
}

Future<void> settle(UpdateController controller, bool Function() done) async {
  if (done()) return;
  final ready = Completer<void>();
  void listen() {
    if (done() && !ready.isCompleted) ready.complete();
  }

  controller.addListener(listen);
  try {
    await ready.future.timeout(
      const Duration(seconds: 8),
      onTimeout: () => fail(
        'State ${controller.error}: ${controller.modules.map((e) => '${e.id}: ${e.status}, ${e.error}')}',
      ),
    );
  } finally {
    controller.removeListener(listen);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory root;
  late UpdateStore store;
  late UpdateVerifier verifier;
  late _Device device;
  late UpdateController controller;
  late Uint8List wire;
  var checks = 0;
  UpdateController open({String version = app}) {
    store = UpdateStore(Directory('${root.path}/nova-updates'), verifier);
    final service = UpdateManifestService(
      store,
      client: MockClient((request) async {
        checks++;
        return http.Response.bytes(wire, 200);
      }),
      authorize: () async => null,
    );
    return UpdateController(
      service: service,
      downloads: device,
      version: VersionManager.fromPackage(
        version,
        '261229012',
        display: version,
      ),
    );
  }

  ModuleState state(String id) =>
      controller.modules.singleWhere((m) => m.id == id);
  setUpAll(() async {
    _identity = await _signer.newKeyPairFromSeed(
      List<int>.generate(32, (i) => i),
    );
    _pin = base64Encode((await _identity.extractPublicKey()).bytes);
  });
  setUp(() async {
    TestWidgetsFlutterBinding.instance.handleAppLifecycleStateChanged(
      AppLifecycleState.resumed,
    );
    root = await Directory.systemTemp.createTemp('nova-update-');
    verifier = UpdateVerifier(origin: origin, publicKey: _pin);
    device = _Device()
      ..provide('old')
      ..provide('new')
      ..provide('other')
      ..provide('package bytes');
    checks = 0;
    controller = open();
  });
  tearDown(() async {
    controller.dispose();
    await device.conditions.close();
    await root.delete(recursive: true);
  });

  test('platform metadata and comparison use valid dates, sequence and numeric release order', () {
    final android = VersionManager.fromPackage(app, '261229012', display: '');
    final ios = VersionManager.fromPackage(
      '5.0.26122901',
      '2612.29.1',
      display: '',
    );
    expect(android.displayVersion, app);
    expect(ios.displayVersion, app);
    expect(ios.semanticVersion, '5.0.26122901');
    expect(ios.build, '2026122901');
    expect(android.platformBuild, '261229012');
    for (final (a, b) in [
      (app, next),
      (next, '5.0.261230.01'),
      ('5.0.261230.01', '5.0.270101.01'),
      ('5.9.270101.01', '5.10.270101.01'),
    ]) {
      expect(VersionComparator.compare(a, b), isNegative);
    }
    for (final value in [
      '5.0.261229.00',
      '5.0.270229.01',
      '5.0.261229.1',
      '5.0.261300.03',
      '5.0.261229.100',
    ]) {
      expect(() => VersionComparator.order(value), throwsFormatException);
    }
  });

  test('rejects tampering, wrong channel, executable paths, cycles and untrusted internal hosts', () async {
    final good = module('themes', {'events.json': '[]'});
    final envelope = jsonDecode(utf8.decode(await signed([good])));
    envelope['payload'] = base64Encode(utf8.encode('{}'));
    final reject = throwsA(isA<UpdateFailure>());
    await expectLater(
      verifier.verify(utf8.encode(jsonEncode(envelope)), 'stable'),
      reject,
    );
    await expectLater(verifier.verify(await signed([good]), 'beta'), reject);
    for (final path in [
      '../index.json',
      '/app.bin',
      'engine.js',
      'meta/evil.apk',
      'net.html',
      'x.dart',
      'x.so',
      'x.wasm',
    ]) {
      await expectLater(
        verifier.verify(
          await signed([
            module('world', {path: 'bytes'}),
          ]),
          'stable',
        ),
        reject,
      );
    }
    final private = module('themes', {'file.json': '{}'}, channel: 'internal');
    final item = (private['files'] as List).single as Map;
    item['url'] = (item['url'] as String).replaceFirst(
      origin.host,
      'other.example',
    );
    await expectLater(
      verifier.verify(await signed([private], channel: 'internal'), 'internal'),
      reject,
    );
    await expectLater(
      verifier.verify(
        await signed([
          module('music', {}, dependencies: {'themes': pack}),
          module('themes', {}, dependencies: {'music': pack}),
        ]),
        'stable',
      ),
      reject,
    );
    await expectLater(
      verifier.verify(
        await signed([
          module('music', {}, dependencies: {'themes': pack}),
        ]),
        'stable',
      ),
      reject,
    );
    await expectLater(
      verifier.verify(
        await signed([
          {...good, 'critical': true},
        ]),
        'stable',
      ),
      reject,
    );
    await expectLater(
      verifier.verify(
        await signed([
          {
            ...core(distribution: 'play'),
            'storeUrl': 'https://other.example/download',
          },
        ]),
        'stable',
      ),
      reject,
    );
  });

  test('choose exact Android ABI, Play, App Store or TestFlight without switching distribution', () async {
    final manifest = await verifier.verify(
      await signed([
        core(arch: 'universal'),
        core(),
        core(distribution: 'play'),
        core(distribution: 'appstore'),
        core(distribution: 'testflight'),
      ]),
      'stable',
    );
    for (final mode in ['apk', 'play', 'appstore', 'testflight']) {
      final ios = mode == 'appstore' || mode == 'testflight';
      final apps = AppUpdateService(
        device,
        store,
        VersionManager.fromPackage(
          app,
          ios ? '2612.29.1' : '261229012',
          display: app,
        ),
        {
          'platform': ios ? 'ios' : 'android',
          'distribution': mode,
          'architecture': 'arm64-v8a',
        },
      );
      final release = apps.select(manifest)!;
      expect(release.distribution, mode);
      expect(release.architecture, mode == 'apk' ? 'arm64-v8a' : 'universal');
      expect(apps.newer(release), isTrue);
      expect(release.mandatoryFor(app), isFalse);
    }
    for (final entry in [core(critical: true), core(floor: next)]) {
      final result = (await verifier.verify(
        await signed([entry]),
        'stable',
      )).applications.single;
      expect(result.mandatoryFor(app), isTrue);
      expect(result.mandatoryFor(next), isFalse);
    }
  });

  test(
    'an incompatible build cannot mask an installable ABI or universal variant',
    () async {
      final manifest = await verifier.verify(
        await signed([
          {...core(), 'version': '5.0.261229.03', 'buildNumber': '261229011'},
          core(arch: 'universal'),
        ]),
        'stable',
      );
      final apps = AppUpdateService(
        device,
        store,
        VersionManager.fromPackage(app, '261229012'),
        await device.platformInfo(),
      );
      expect(apps.select(manifest)!.architecture, 'universal');
    },
  );

  test('Android package identity wins over stale build defines', () async {
    device.metadata.addAll({
      'version': next,
      'buildNumber': '261229022',
      'apkArchitecture': 'universal',
    });
    wire = await signed([core()]);
    await controller.check();
    expect(controller.currentVersion, next);
    expect(controller.core.status, UpdateStatus.current);
    expect(controller.core.apkArchitecture, 'universal');
    expect(controller.core.androidVersionCode, '261229022');
    expect(controller.canImportPatch, isFalse);
  });

  test('offline app notes match the installed release, never a different update', () async {
    const installed = '5.0.270101.01';
    await controller.initialize();
    controller.dispose();
    controller = open(version: installed);
    await controller.initialize();
    final notes = controller.core.notes;
    expect(notes, contains('Nova Together'));
    expect(controller.whatsNew?.notes, notes);
    expect(controller.history.first.version, installed);
    wire = await signed([core()]);
    await controller.check();
    expect(controller.core.notes, notes);
    expect(controller.core.latestVersion, isNull);
    wire = await signed([
      {...core(), 'version': installed, 'buildNumber': '270101012', 'notes': 'Updated release notes'},
    ], generation: 2);
    await controller.check();
    expect(controller.core.notes, 'Updated release notes');
    wire = await signed([
      {...core(), 'version': '5.0.270102.01', 'buildNumber': '270102012', 'notes': 'Next update'},
    ], generation: 3);
    await controller.check();
    expect(controller.core.notes, 'Next update');
    expect(controller.history.first.notes, notes);
  });

  for (final (version, topic) in const [
    ('5.0.270101.06', 'Startup and recovery'),
    ('5.0.270101.07', 'National day badges'),
  ]) {
    test('offline notes prefer $version over the release day fallback', () async {
      await controller.initialize();
      controller.dispose();
      controller = open(version: version);
      await controller.initialize();
      expect(controller.core.notes, contains(topic));
      expect(controller.core.notes, isNot(contains('Initial Rollout')));
      expect(controller.whatsNew?.notes, controller.core.notes);
    });
  }

  test('failed post-install identity verification cannot publish success or release notes', () async {
    await store.open();
    await UpdateHistoryRepository(store).open(app, '');
    final history = UpdateHistoryRepository(store);
    await history.open(next, 'Different build', installError: 'installInvalid');
    expect(history.unread, isNull);
    expect(history.records.single.status, UpdateStatus.failed);
    final reopened = UpdateHistoryRepository(store);
    await reopened.open(next, 'Different build');
    expect(reopened.unread, isNull);
    expect(reopened.records.single.status, UpdateStatus.failed);
  });

  test('no unrequested packs; changed files only; corrupt update and rollback preserve previous files and user state', () async {
    final save = File('${root.path}/world-save');
    const progress = '{"clan":"Nova","inventory":[1],"quest":10,"level":52}';
    await save.writeAsString(progress);
    Map<String, Object?> entry(String version, String body) => module(
      'content',
      {'a.bin': body, 'fixed.bin': 'other'},
      version: version,
    );
    wire = await signed([
      entry(pack, 'old'),
      module('music', {'player.webp': 'other'}),
    ]);
    await controller.check();
    expect(controller.error, isNull);
    await controller.updateAll();
    expect(device.requests, isEmpty);
    await controller.update('content');
    await settle(
      controller,
      () => state('content').status == UpdateStatus.success,
    );
    expect(
      await controller.resources.read('content', 'a.bin'),
      utf8.encode('old'),
    );
    expect(device.requests, hasLength(2));
    final first = wire;
    wire = await signed([
      entry(changed, 'new'),
      module('music', {'player.webp': 'other'}),
    ], generation: 2);
    await controller.check();
    expect(state('content').downloadSize, 3);
    device.corrupt = sha256.convert(utf8.encode('new')).toString();
    await controller.updateAll();
    await settle(
      controller,
      () => state('content').status == UpdateStatus.failed,
    );
    expect(device.requests.skip(2), [device.corrupt, device.corrupt]);
    expect(
      await controller.resources.read('content', 'a.bin'),
      utf8.encode('old'),
    );
    device.corrupt = null;
    await controller.update('content');
    await settle(
      controller,
      () => state('content').status == UpdateStatus.success,
    );
    expect(state('content').canRollback, isTrue);
    expect(device.requests, hasLength(5));
    await controller.clearCache();
    expect(
      await controller.resources.read('content', 'a.bin'),
      utf8.encode('new'),
    );
    controller.dispose();
    controller = open();
    await controller.initialize();
    expect(state('content').installedVersion, changed);
    wire = first;
    await controller.check();
    expect(controller.error, 'verification');
    await controller.rollback('content');
    expect(
      await controller.resources.read('content', 'a.bin'),
      utf8.encode('old'),
    );
    expect(state('content').canRollback, isFalse);
    await controller.remove('content');
    expect(controller.resources.installedVersion('content'), isNull);
    expect(await save.readAsString(), progress);
  });

  test('restores paused queue on restart and enforces storage, network and charging policy', () async {
    wire = await signed([
      module('content', {'a.bin': 'old'}),
      module('themes', {'a.bin': 'new'}, min: next),
    ]);
    await controller.check();
    expect(state('themes').status, UpdateStatus.incompatible);
    device.free = 1;
    await controller.update('content');
    expect(controller.error, 'storage');
    device.free = 1024;
    device.wifi = false;
    await controller.update('content');
    expect(state('content').error, 'wifi');
    await controller.pause('content');
    controller.dispose();
    controller = open();
    await controller.initialize();
    expect(state('content').status, UpdateStatus.paused);
    device.onPower = false;
    await controller.savePreferences(
      controller.preferences.copyWith(mobileData: true, chargingOnly: true),
    );
    await controller.resume('content');
    expect(state('content').error, 'charging');
    device.online = false;
    await controller.resume('content');
    expect(state('content').error, 'offline');
    expect(device.requests, isEmpty);
    device.onPower = true;
    device.online = true;
    device.conditions.add(null);
    await settle(
      controller,
      () => state('content').status == UpdateStatus.success,
    );
    expect(device.requests, hasLength(1));
    await controller.savePreferences(
      controller.preferences.copyWith(channel: 'internal'),
    );
    expect(controller.preferences.channel, 'stable');
    expect(controller.error, 'unauthorized');
  });

  test('signed dependency closure activates atomically and accepts no unsigned override after restart', () async {
    wire = await signed([
      module('themes', {'a.bin': 'other'}),
      module('music', {'cover.webp': 'old'}, dependencies: {'themes': pack}),
    ]);
    await controller.check();
    device.corrupt = sha256.convert(utf8.encode('old')).toString();
    await controller.update('music');
    await settle(
      controller,
      () => state('music').status == UpdateStatus.failed,
    );
    expect(controller.resources.installed, isEmpty);
    await controller.cancel('music');
    device.corrupt = null;
    await controller.update('music');
    await settle(
      controller,
      () => state('music').status == UpdateStatus.success,
    );
    expect(
      controller.resources.installed,
      unorderedEquals(['music', 'themes']),
    );
    final file = controller.resources.file('themes', 'a.bin')!;
    controller.dispose();
    await file.writeAsString('other'.toUpperCase());
    controller = open();
    await controller.initialize();
    expect(controller.resources.installed, isEmpty);
    expect(state('music').status, UpdateStatus.available);
  });

  for (final failure in [
    'cancelled',
    'install',
    'installPermission',
    'installBlocked',
    'installConflict',
    'installIncompatible',
    'installInvalid',
    'storage',
  ]) {
    test(
      'installer $failure keeps verified bytes, not a false success, across a reboot',
      () async {
        wire = await signed([core()]);
        await controller.check();
        await controller.downloadFullApk();
        await settle(
          controller,
          () => controller.core.status == UpdateStatus.restartRequired,
        );
        device.rejection = failure;
        await controller.update('core');
        expect(controller.core.error, failure);
        expect(controller.core.status, UpdateStatus.failed);
        expect(
          controller.canUseWebsiteInstaller,
          const {
            'install',
            'installPermission',
            'installInvalid',
          }.contains(failure),
        );
        expect(
          controller.history.where((r) => r.status == UpdateStatus.success),
          isEmpty,
        );
        controller.dispose();
        controller = open();
        await controller.initialize();
        expect(controller.canUseWebsiteInstaller, isFalse);
        expect(controller.core.status, UpdateStatus.restartRequired);
        expect(await store.apk.readAsString(), 'package bytes');
        device.rejection = null;
        await controller.update('core');
        expect(device.requests, hasLength(1));
        expect(device.launched, '261229022:package bytes');
        expect(controller.whatsNew, isNull);
      },
    );
  }

  Future<({String patch, String target, String result})> offerPatch({
    bool decoderAvailable = true,
  }) async {
    final signer = 'c' * 64;
    device.metadata.addAll({
      'version': app,
      'updaterVersion': '1',
      'signerSha256': signer,
      'apkArchitecture': 'arm64-v8a',
    });
    final before = List.filled(64, 65), after = [66, ...before.skip(1)];
    final difference = [
      ...ascii.encode('HDIFFSF20&\x00'),
      64,
      64,
      1,
      4,
      7,
      0,
      3,
      1,
      1,
      1,
      63,
      63,
      66,
    ];
    Map<String, Object> artifact(List<int> bytes, {bool patch = false}) {
      final hash = sha256.convert(bytes).toString();
      device.data[hash] = bytes;
      return {
        'sha256': hash,
        'size': bytes.length,
        'url': '$origin/updates/files/stable/$hash${patch ? '.patch' : ''}',
      };
    }

    final source = artifact(before),
        target = artifact(after),
        patch = artifact(difference, patch: true);
    final sourceSet = {
      'version': app,
      'versionCode': 261229012,
      'parts': [
        {'name': 'base', ...source},
      ],
    };
    final targetSet = {
      'version': next,
      'versionCode': 261229022,
      'parts': [
        {'name': 'base', ...target},
      ],
    };
    final signature = await _signer.sign(
      sha256.convert(difference).bytes,
      keyPair: _identity,
    );
    final identity = {'applicationId': 'app.kumaanime', 'signerSha256': signer};
    final entry = core();
    entry['files'] = [
      {'path': 'nova.apk', ...target},
    ];
    entry['delta'] = {
      ...identity,
      'releases': [sourceSet, targetSet],
      'patches': [
        {
          ...identity,
          ...patch,
          'part': 'base',
          'path': 'nova.patch',
          'id': '${source['sha256']}:${target['sha256']}:base',
          'sourceBase': source['sha256'],
          'targetBase': target['sha256'],
          'sourceSha256': source['sha256'],
          'targetSha256': target['sha256'],
          'sourceSize': before.length,
          'targetSize': after.length,
          'sourceVersion': app,
          'targetVersion': next,
          'sourceVersionCode': 261229012,
          'targetVersionCode': 261229022,
          'architecture': 'arm64-v8a',
          'channel': 'stable',
          'algorithm': 'hdiff-sf20',
          'minUpdaterVersion': 1,
          'signature': base64Encode(signature.bytes),
          'notes': '',
          'releaseDate': _date.toIso8601String(),
        },
      ],
    };
    wire = await signed([entry]);
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(DownloadManager.platformChannel, (
      call,
    ) async {
      if (call.method == 'readInstalled')
        return {...identity, ...sourceSet, 'architecture': 'arm64-v8a'};
      expect(call.method, 'applyPatch');
      if (!decoderAvailable) throw PlatformException(code: 'incompatible');
      final args = call.arguments as Map;
      expect(args['patchSha256'], patch['sha256']);
      expect(args['sourceSha256'], source['sha256']);
      expect(args['targetSha256'], target['sha256']);
      await UpdateStorageManager(store)
          .staged(args['targetSha256'])
          .writeAsBytes(after);
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(
        DownloadManager.platformChannel,
        null,
      ),
    );
    await controller.check();
    expect(controller.core.patchCount, 1);
    return (
      patch: patch['sha256'] as String,
      target: target['sha256'] as String,
      result: ascii.decode(after),
    );
  }

  test('one update requests only .patch and immediately installs the verified reconstruction', () async {
    final files = await offerPatch();
    await controller.update('core');
    await settle(controller, () => device.launched != null);
    expect(device.requests, [files.patch]);
    expect(device.launched, '261229022:${files.result}');
    expect(await store.partial(files.patch).exists(), isFalse);
    expect(controller.whatsNew, isNull);
  });

  test(
    'the same patch tapped twice starts one download and one install',
    () async {
      final files = await offerPatch();
      await Future.wait([controller.update('core'), controller.update('core')]);
      await settle(controller, () => device.launched != null);
      expect(device.requests, [files.patch]);
      expect(device.installs, 1);
      expect(controller.error, isNull);
    },
  );

  test('insufficient space does not replace a patch with an APK', () async {
    device.free = 1;
    await offerPatch();
    await controller.update('core');
    expect(controller.core.error, 'storage');
    expect(device.requests, isEmpty);
    expect(device.launched, isNull);
  });

  test('restoring a transfer cannot silently install a verified app', () async {
    final files = await offerPatch();
    device.wifi = false;
    await controller.update('core');
    controller.dispose();
    device.wifi = true;
    controller = open();
    await controller.initialize();
    await settle(controller, () => controller.hasPreparedApk);
    expect(device.requests, [files.patch]);
    expect(device.installs, 0);
    await controller.update('core');
    expect(device.installs, 1);
  });

  test(
    'a background patch commits only when the user returns to Nova',
    () async {
      final files = await offerPatch();
      final binding = TestWidgetsFlutterBinding.instance;
      binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await controller.update('core');
      await settle(controller, () => controller.hasPreparedApk);
      expect(device.installs, 0);
      binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      device.conditions.add(null);
      await settle(controller, () => device.launched != null);
      expect(device.requests, [files.patch]);
      expect(device.installs, 1);
    },
  );

  test(
    'explicit resume after waiting for Wi-Fi still installs the patch',
    () async {
      final files = await offerPatch();
      device.wifi = false;
      await controller.updateAll();
      expect(controller.core.status, UpdateStatus.paused);
      expect(device.requests, isEmpty);
      device.wifi = true;
      await controller.resume('core');
      await settle(controller, () => device.launched != null);
      expect(device.requests, [files.patch]);
    },
  );

  test('cancelling a paused update never commits an installation', () async {
    await offerPatch();
    device.wifi = false;
    await controller.update('core');
    await controller.cancel('core');
    device.wifi = true;
    await controller.resume('core');
    expect(controller.core.status, UpdateStatus.available);
    expect(device.requests, isEmpty);
    expect(device.launched, isNull);
  });

  test(
    'permission denial leaves the reconstructed patch ready for one retry',
    () async {
      final files = await offerPatch();
      device.rejection = 'installPermission';
      await controller.update('core');
      await settle(
        controller,
        () => controller.core.error == 'installPermission',
      );
      expect(device.launched, isNull);
      expect(controller.hasPreparedApk, isTrue);
      device.rejection = null;
      await controller.update('core');
      expect(device.requests, [files.patch]);
      expect(device.launched, '261229022:${files.result}');
    },
  );

  test('corrupt patches cannot hand off to the installer or trigger a full download', () async {
    final files = await offerPatch();
    device.corrupt = files.patch;
    await controller.update('core');
    await settle(controller, () => controller.core.error == 'verification');
    expect(device.requests, [files.patch]);
    expect(device.launched, isNull);
    expect(controller.hasPreparedApk, isFalse);
  });

  test(
    'missing decoder never turns retry or update all into a full download',
    () async {
      final files = await offerPatch(decoderAvailable: false);
      await controller.update('core');
      await settle(
        controller,
        () => controller.core.status == UpdateStatus.failed,
      );
      expect(device.requests, [files.patch]);
      expect(controller.core.error, 'patch');
      expect(controller.core.patchCount, 1);
      expect(await store.partial(files.patch).exists(), isFalse);
      expect(device.launched, isNull);
      controller.dispose();
      controller = open();
      await controller.initialize();
      expect(controller.core.error, 'patch');
      await controller.updateAll();
      await settle(
        controller,
        () => controller.core.status == UpdateStatus.failed,
      );
      expect(device.requests, [files.patch, files.patch]);
      await controller.downloadFullApk();
      await settle(controller, () => controller.hasPreparedApk);
      expect(device.requests.last, files.target);
      expect(await store.apk.readAsString(), files.result);
      expect(device.launched, isNull);
      await controller.update('core');
      expect(device.launched, '261229022:${files.result}');
    },
  );

  test(
    'legacy full fallback cannot restart without an explicit choice',
    () async {
      wire = await signed([core()]);
      await controller.check();
      final digest = controller.core.checksums.values.single;
      controller.dispose();
      await store.save('queue', {
        'channel': 'stable',
        'jobs': {
          'core': {
            'group': 'core',
            'version': next,
            'files': [digest],
          },
        },
      });
      controller = open();
      await controller.initialize();
      expect(controller.core.status, UpdateStatus.available);
      expect(device.requests, isEmpty);
    },
  );

  test(
    'without a patch only a separate full download can retrieve the APK',
    () async {
      wire = await signed([core()]);
      await controller.check();
      expect(controller.pendingBytes, 0);
      await controller.updateAll();
      await controller.update('core');
      expect(device.requests, isEmpty);
      expect(controller.core.error, 'patch');
      await controller.downloadFullApk();
      await settle(controller, () => controller.hasPreparedApk);
      expect(device.requests, hasLength(1));
      await controller.updateAll();
      expect(device.launched, isNull);
    },
  );

  test(
    'corrupt staging is not advertised as ready after process restart',
    () async {
      wire = await signed([core()]);
      await controller.check();
      await controller.downloadFullApk();
      await settle(controller, () => controller.hasPreparedApk);
      controller.dispose();
      await store.apk.writeAsString('package bytex');
      controller = open();
      await controller.initialize();
      expect(controller.hasPreparedApk, isFalse);
      expect(controller.core.status, UpdateStatus.available);
      expect(await store.apk.exists(), isFalse);
      expect(device.requests, hasLength(1));
      expect(device.launched, isNull);
    },
  );

  test('permission retry reuses the verified APK and never starts a second download', () async {
    wire = await signed([core()]);
    await controller.check();
    await controller.downloadFullApk();
    await settle(
      controller,
      () => controller.core.status == UpdateStatus.restartRequired,
    );
    device.rejection = 'installPermission';
    await controller.update('core');
    expect(controller.core.error, 'installPermission');
    expect(device.launched, isNull);
    expect(controller.canImportPatch, isFalse);
    expect(controller.hasPreparedApk, isTrue);
    device.rejection = null;
    await controller.update('core');
    expect(controller.core.error, isNull);
    expect(controller.canUseWebsiteInstaller, isFalse);
    expect(device.launched, '261229022:package bytes');
    expect(device.requests, hasLength(1));
    expect(checks, 1);
  });

  test(
    'unsupported Android split installs never receive a lone replacement base',
    () async {
      device.hasSplits = true;
      wire = await signed([core()]);
      await controller.check();
      expect(controller.externalUpdate, 'website');
      expect(controller.canImportPatch, isFalse);
      expect(controller.core.downloadSize, 0);
      expect(device.requests, isEmpty);
    },
  );

  test(
    'a stale interrupted patch is not silently converted to a full download',
    () async {
      wire = await signed([core()]);
      await controller.check();
      controller.dispose();
      await store.save('queue', {
        'channel': 'stable',
        'jobs': {
          'core': {
            'group': 'core',
            'version': next,
            'files': ['0' * 64],
          },
        },
      });
      await File('${store.apk.parent.path}/aborted.tmp')
          .writeAsString('not an APK');
      controller = open();
      await controller.initialize();
      expect(controller.core.status, UpdateStatus.available);
      expect(device.requests, isEmpty);
      expect(await store.apk.parent.list().toList(), isEmpty);
    },
  );

  test('notification cooldown, APK recheck, successful platform transition and unread history', () async {
    wire = await signed([core()]);
    await controller.check(automatic: true);
    expect(controller.shouldNotify, isTrue);
    await controller.remindLater();
    await controller.check(automatic: true);
    expect(controller.shouldNotify, isFalse);
    expect(checks, 1);
    await controller.downloadFullApk();
    await settle(
      controller,
      () => controller.core.status == UpdateStatus.restartRequired,
    );
    expect(device.launched, isNull);
    await store.apk.writeAsString('forged');
    await controller.update('core');
    expect(controller.error, 'verification');
    expect(device.launched, isNull);
    await controller.downloadFullApk();
    await settle(
      controller,
      () => controller.core.status == UpdateStatus.restartRequired,
    );
    await controller.update('core');
    expect(device.launched, '261229022:package bytes');
    controller.dispose();
    controller = open(version: next);
    await controller.initialize();
    expect(controller.whatsNew?.version, next);
    expect(controller.whatsNew?.notes, 'Notes for core');
    expect(await store.apk.exists(), isFalse);
    await controller.markWhatsNewRead();
    expect(controller.whatsNew, isNull);
  });
}
