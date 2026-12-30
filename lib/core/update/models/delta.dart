part of 'manifest.dart';

/// A Flutter --split-per-abi APK is still a single part. Android configuration
/// and feature splits instead form one ordered, indivisible installation set.
final class ApkRelease {
  ApkRelease._(this.version, this.versionCode, this.updaterVersion, this.parts);
  final String version;
  final int versionCode;
  final int? updaterVersion;
  final Map<String, UpdateFile> parts;
  String get base => parts['base']!.sha256;
  bool get split => parts.length > 1;
  late final size = parts.values.fold<int>(0, (sum, f) => sum + f.size);

  bool sameConfiguration(Iterable<String> names) =>
      parts.length == names.length && names.every(parts.containsKey);
}

final class DeltaPatch {
  DeltaPatch._(Map row, this.file, this.source, this.target)
    : id = row['id'],
      part = row['part'],
      signature = row['signature'],
      algorithm = row['algorithm'],
      minUpdaterVersion = row['minUpdaterVersion'];
  final String id, part, signature, algorithm;
  final int minUpdaterVersion;
  final UpdateFile file, source, target;
}

final class PatchStep {
  PatchStep._(this.source, this.target, this.patches);
  final ApkRelease source, target;
  final List<DeltaPatch> patches;
  late final size = patches.fold<int>(0, (sum, p) => sum + p.file.size);
}

final class DeltaCatalog {
  DeltaCatalog._(Map data, ModuleRelease module, this.channel, Uri origin)
    : applicationId = data['applicationId'],
      signerSha256 = data['signerSha256'],
      architecture = module.architecture! {
    final builds = data['releases'] as List;
    final patches = data['patches'] as List;
    _require(
      applicationId == 'app.kumaanime' &&
          _hash.hasMatch(signerSha256) &&
          builds.isNotEmpty &&
          builds.length <= 256 &&
          patches.length <= 4096 &&
          module.files.length == 1,
    );
    final sets = <String, ApkRelease>{};
    UpdateFile file(Map row, String path, {bool patch = false}) {
      final String hash = row['sha256'];
      final int size = row['size'];
      final url = requireHttps(row['url']);
      final suffix = '/updates/files/$channel/$hash${patch ? '.patch' : ''}';
      _require(
        _hash.hasMatch(hash) &&
            size > 0 &&
            size <= 0x1fffffffffffff &&
            !url.hasQuery &&
            url.path.endsWith(suffix) &&
            (channel != 'internal' || url.toString() == '$origin$suffix'),
      );
      return UpdateFile(path, size, hash, url);
    }

    final configs = <String>{};
    for (final build in builds.cast<Map>()) {
      final String version = build['version'];
      final int code = build['versionCode'];
      final int? updaterVersion = build['updaterVersion'];
      final rows = build['parts'] as List;
      final order = VersionComparator.compare(version, module.version);
      _require(
        code > 0 &&
            code <= 2100000000 &&
            (updaterVersion == null || updaterVersion >= 0) &&
            rows.isNotEmpty &&
            rows.length <= 256 &&
            order <= 0 &&
            (rows.length > 1 ||
                order == 0 ||
                code < int.parse(module.buildNumber!)),
      );
      final parts = <String, UpdateFile>{};
      final digests = <String>{};
      for (final row in rows.cast<Map>()) {
        final String name = row['name'];
        _require(
          (parts.isEmpty ? name == 'base' : name != 'base') &&
              name.length <= 240 &&
              _segment.hasMatch(name) &&
              !parts.containsKey(name) &&
              digests.add(row['sha256'] as String) &&
              (parts.length < 2 || name.compareTo(parts.keys.last) > 0),
        );
        parts[name] = file(row, name);
      }
      final set = ApkRelease._(
        version,
        code,
        updaterVersion,
        Map.unmodifiable(parts),
      );
      _require(
        !sets.containsKey(set.base) &&
            configs.add('$version:${(parts.keys.toList()..sort()).join(':')}'),
      );
      sets[set.base] = set;
    }
    final full = module.files.single;
    final current = sets[full.sha256];
    _require(
      current != null &&
          !current.split &&
          current.version == module.version &&
          current.versionCode.toString() == module.buildNumber &&
          current.size == full.size &&
          current.parts['base']!.url == full.url,
    );
    releases = Map.unmodifiable(sets);
    final grouped = <(ApkRelease, ApkRelease), Map<String, DeltaPatch>>{};
    final paths = <String>{};
    for (final row in patches.cast<Map>()) {
      final source = sets[row['sourceBase']], target = sets[row['targetBase']];
      final String part = row['part'], path = row['path'];
      final int minimum = row['minUpdaterVersion'];
      _require(
        source != null &&
            target != null &&
            source.parts.containsKey(part) &&
            source.sameConfiguration(target.parts.keys) &&
            target.versionCode > source.versionCode &&
            VersionComparator.compare(target.version, source.version) > 0 &&
            row['id'] == '${source.base}:${target.base}:$part' &&
            row['applicationId'] == applicationId &&
            row['signerSha256'] == signerSha256 &&
            row['architecture'] == architecture &&
            row['channel'] == channel &&
            minimum > 0 &&
            (row['algorithm'] as String).isNotEmpty &&
            path.length <= 255 &&
            _segment.hasMatch(path) &&
            path.endsWith('.patch') &&
            paths.add(path.toLowerCase()) &&
            base64Decode(row['signature']).length == 64 &&
            DateTime.tryParse(row['releaseDate']) != null &&
            (row['notes'] as String).length <= 16384,
      );
      final before = source!.parts[part]!, after = target!.parts[part]!;
      final members = grouped.putIfAbsent((source, target), () => {});
      _require(
        !members.containsKey(part) &&
            row['sourceVersion'] == source.version &&
            row['sourceVersionCode'] == source.versionCode &&
            row['targetVersion'] == target.version &&
            row['targetVersionCode'] == target.versionCode &&
            row['sourceSize'] == before.size &&
            row['sourceSha256'] == before.sha256 &&
            row['targetSize'] == after.size &&
            row['targetSha256'] == after.sha256,
      );
      members[part] = DeltaPatch._(
        row,
        file(row, path, patch: true),
        before,
        after,
      );
    }
    steps = List.unmodifiable(
      grouped.entries.map((entry) {
        final (source, target) = entry.key;
        final first = entry.value.values.first;
        _require(
          source.sameConfiguration(entry.value.keys) &&
              entry.value.values.every(
                (patch) =>
                    patch.algorithm == first.algorithm &&
                    patch.minUpdaterVersion == first.minUpdaterVersion,
              ),
        );
        return PatchStep._(
          source,
          target,
          List.unmodifiable(entry.value.values),
        );
      }),
    );
  }

  final String applicationId, signerSha256, channel, architecture;
  late final Map<String, ApkRelease> releases;
  late final List<PatchStep> steps;
  late final identity = [
    signerSha256,
    for (final r in releases.values)
      [
        r.versionCode,
        r.updaterVersion,
        for (final f in r.parts.values) f.sha256,
      ],
    for (final s in steps)
      for (final p in s.patches)
        [p.id, p.file.sha256, p.signature, p.algorithm, p.minUpdaterVersion],
  ];
}
