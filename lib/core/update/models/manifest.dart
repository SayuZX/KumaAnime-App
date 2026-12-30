import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' as crypto;
import 'package:path/path.dart' as p;

import 'version.dart';

part 'delta.dart';

const updateChannels = {'stable', 'beta', 'nightly', 'internal'};
const moduleIds = {
  'core',
  'world',
  'world.maps',
  'world.assets',
  'world.characters',
  'world.environment',
  'world.textures',
  'world.audio',
  'world.animations',
  'world.monsters',
  'world.buildings',
  'world.equipment',
  'world.regions',
  'world.hd',
  'avatar',
  'effects',
  'nameplates',
  'stickers',
  'themes',
  'music',
  'nchat',
  'localization',
  'content',
};
const _extensions = {
  '.json',
  '.bin',
  '.glb',
  '.astc',
  '.webp',
  '.png',
  '.jpg',
  '.jpeg',
  '.avif',
  '.mp3',
  '.ogg',
  '.wav',
  '.m4a',
  '.mp4',
  '.webm',
  '.gz',
  '.ktx2',
  '.atlas',
  '.ttf',
  '.woff2',
};
const _stores = {
  'play': 'play.google.com',
  'appstore': 'apps.apple.com',
  'testflight': 'testflight.apple.com',
};
final _segment = RegExp(r'^[a-zA-Z0-9_-][a-zA-Z0-9._-]*$');
final _hash = RegExp(r'^[0-9a-f]{64}$');

void _require(bool test) {
  if (!test) throw const FormatException('Invalid Nova update manifest');
}

Uri requireHttps(String value) {
  final uri = Uri.parse(value);
  _require(
    uri.scheme == 'https' &&
        uri.host.isNotEmpty &&
        uri.userInfo.isEmpty &&
        !uri.hasFragment &&
        uri.port > 0 &&
        uri.port <= 65535 &&
        !value.contains(RegExp(r'[\s\\]')),
  );
  return uri;
}

class UpdateFile {
  const UpdateFile(this.path, this.size, this.sha256, this.url);
  final String path, sha256;
  final int size;
  final Uri url;

  factory UpdateFile._parse(Map row, String channel, Uri origin, bool core) {
    final String path = row['path'], hash = row['sha256'];
    final int size = row['size'];
    final url = requireHttps(row['url']);
    final suffix = '/updates/files/$channel/$hash';
    _require(
      path.length <= 240 &&
          path.split('/').every(_segment.hasMatch) &&
          (core
              ? path == 'nova.apk'
              : _extensions.contains(p.posix.extension(path).toLowerCase())) &&
          size > 0 &&
          size <= 0x1fffffffffffff &&
          _hash.hasMatch(hash) &&
          !url.hasQuery &&
          url.path.endsWith(suffix) &&
          (channel != 'internal' || url.toString() == '$origin$suffix'),
    );
    return UpdateFile(path, size, hash, url);
  }
}

class ModuleRelease {
  ModuleRelease._(Map data, String channel, Uri origin)
    : id = data['id'],
      version = data['version'],
      minAppVersion = data['minAppVersion'],
      maxAppVersion = data['maxAppVersion'],
      required = data['required'],
      releaseDate = DateTime.parse(data['releaseDate']).toUtc(),
      notes = data['notes'],
      dependencies = Map<String, String>.unmodifiable(
        data['dependencies'] as Map,
      ),
      distribution = data['distribution'],
      architecture = data['architecture'],
      platform = data['platform'],
      buildNumber = data['buildNumber'],
      minimumSupportedVersion = data['minimumSupportedVersion'],
      mandatoryReason = data['mandatoryReason'],
      critical = data['critical'] ?? false,
      storeUrl = data['storeUrl'] == null
          ? null
          : requireHttps(data['storeUrl']) {
    _require(
      moduleIds.contains(id) &&
          (!required || id.startsWith('world')) &&
          notes.length <= 16384,
    );
    VersionComparator.order(version);
    VersionComparator.order(minAppVersion);
    if (maxAppVersion != null)
      _require(VersionComparator.compare(maxAppVersion!, minAppVersion) >= 0);
    final source = data['files'] as List;
    _require(source.length <= 4096);
    final paths = <String>{};
    files = List.unmodifiable(
      source.map((row) {
        final file = UpdateFile._parse(
          row as Map,
          channel,
          origin,
          id == 'core',
        );
        _require(paths.add(file.path.toLowerCase()));
        return file;
      }),
    );
    size = files.isEmpty
        ? (data['size'] ?? 0) as int
        : files.fold<int>(0, (total, f) => total + f.size);
    _require(size >= 0);
    final deltaData = data['delta'];
    _require(deltaData == null || (id == 'core' && distribution == 'apk'));
    delta = deltaData == null
        ? null
        : DeltaCatalog._(deltaData as Map, this, channel, origin);
    if (id != 'core') {
      _require(
        !critical &&
            mandatoryReason == null &&
            distribution == null &&
            storeUrl == null &&
            (files.isNotEmpty || dependencies.isNotEmpty),
      );
      return;
    }
    _require(
      dependencies.isEmpty &&
          VersionComparator.compare(version, minimumSupportedVersion!) >= 0 &&
          (!critical || (mandatoryReason?.trim().isNotEmpty ?? false)) &&
          {
            'universal',
            'arm64-v8a',
            'armeabi-v7a',
            'x86_64',
          }.contains(architecture),
    );
    if (platform == 'android') {
      final code = int.parse(buildNumber!);
      _require(
        (distribution == 'play' || distribution == 'apk') &&
            code.toString() == buildNumber &&
            code > 0 &&
            code <= 2100000000,
      );
    } else {
      _require(
        platform == 'ios' &&
            (distribution == 'testflight' || distribution == 'appstore') &&
            RegExp(r'^\d{1,4}\.\d{1,2}\.\d{1,2}$').hasMatch(buildNumber!),
      );
    }
    if (distribution == 'apk') {
      _require(files.length == 1 && storeUrl == null);
    } else {
      _require(
        files.isEmpty &&
            architecture == 'universal' &&
            storeUrl!.origin == 'https://${_stores[distribution]}' &&
            (distribution != 'play' ||
                (storeUrl!.path == '/store/apps/details' &&
                    storeUrl!.queryParametersAll['id']?.length == 1 &&
                    storeUrl!.queryParameters['id'] == 'app.kumaanime')),
      );
    }
  }

  final String id, version, minAppVersion, notes;
  final String? maxAppVersion,
      distribution,
      architecture,
      platform,
      buildNumber,
      mandatoryReason,
      minimumSupportedVersion;
  final Uri? storeUrl;
  final bool required, critical;
  final DateTime releaseDate;
  final Map<String, String> dependencies;
  late final List<UpdateFile> files;
  late final int size;
  late final DeltaCatalog? delta;
  late final checksums = Map<String, String>.unmodifiable({
    for (final file in files) file.path: file.sha256,
  });
  late final fingerprint = crypto.sha256
      .convert(
        utf8.encode(
          jsonEncode([
            version,
            checksums,
            dependencies,
            minAppVersion,
            maxAppVersion,
            if (delta != null) delta!.identity,
          ]),
        ),
      )
      .toString();

  bool supports(String current) =>
      id == 'core' ||
      (VersionComparator.compare(current, minAppVersion) >= 0 &&
          (maxAppVersion == null ||
              VersionComparator.compare(current, maxAppVersion!) <= 0));
  bool mandatoryFor(String current) =>
      id == 'core' &&
      VersionComparator.compare(version, current) > 0 &&
      (mandatoryReason?.trim().isNotEmpty ?? false) &&
      (critical ||
          VersionComparator.compare(current, minimumSupportedVersion!) < 0);
}

class UpdateManifest {
  UpdateManifest._(
    this.channel,
    this.generation,
    this.publishedAt,
    this.resources,
    this.applications,
    this.envelope,
    this.digest,
  );
  final String channel, digest;
  final int generation;
  final DateTime publishedAt;
  final Map<String, ModuleRelease> resources;
  final List<ModuleRelease> applications;
  final Uint8List envelope;

  factory UpdateManifest.parseVerified(
    Map payload,
    String channel,
    Uri origin,
    Uint8List envelope,
    String digest,
  ) {
    final published = DateTime.parse(payload['publishedAt']).toUtc();
    final int generation = payload['generation'];
    final modules = payload['modules'] as List;
    _require(
      payload['schema'] == 1 &&
          updateChannels.contains(channel) &&
          payload['channel'] == channel &&
          generation > 0 &&
          generation == published.millisecondsSinceEpoch &&
          modules.isNotEmpty,
    );
    final packs = <String, ModuleRelease>{};
    final apps = <String, ModuleRelease>{};
    final identities = <String, (int, bool)>{};
    void register(UpdateFile file, {bool patch = false}) {
      final identity = (file.size, patch);
      _require(identities.putIfAbsent(file.sha256, () => identity) == identity);
    }

    for (final row in modules) {
      final entry = ModuleRelease._(row as Map, channel, origin);
      for (final file in entry.files) {
        register(file);
      }
      if (entry.delta case final catalog?) {
        for (final release in catalog.releases.values) {
          for (final file in release.parts.values) {
            register(file);
          }
        }
        for (final step in catalog.steps) {
          for (final patch in step.patches) {
            register(patch.file, patch: true);
          }
        }
      }
      final key = entry.id == 'core'
          ? '${entry.platform}:${entry.distribution}:${entry.architecture}'
          : entry.id;
      final map = entry.id == 'core' ? apps : packs;
      _require(!map.containsKey(key));
      map[key] = entry;
    }
    final resolved = <String>{}, visiting = <String>{};
    void resolve(ModuleRelease module) {
      if (resolved.contains(module.id)) return;
      _require(visiting.add(module.id));
      for (final dep in module.dependencies.entries) {
        final target = packs[dep.key];
        _require(
          target != null &&
              VersionComparator.compare(target.version, dep.value) >= 0,
        );
        resolve(target!);
      }
      visiting.remove(module.id);
      resolved.add(module.id);
    }

    packs.values.forEach(resolve);
    return UpdateManifest._(
      channel,
      generation,
      published,
      Map.unmodifiable(packs),
      List.unmodifiable(apps.values),
      envelope,
      digest,
    );
  }
}
