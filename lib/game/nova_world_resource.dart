import 'dart:convert';
import 'dart:typed_data';

/// The engine consumes only these files, never a path supplied by the WebView.
const worldPackPaths = <String, List<String>>{
  'world': ['atlas.json'],
  'world.maps': ['routes.json', 'heights.gz', 'roads.gz'],
  'world.characters': ['actors.glb.gz'],
  'world.assets': ['companions.glb.gz'],
  'world.environment': ['landscape.glb.gz'],
  'world.buildings': ['buildings.glb.gz'],
  'world.regions': ['regions.glb.gz'],
  'world.monsters': ['boss.glb.gz'],
  'world.equipment': ['equipment.glb.gz'],
  'world.audio': ['footsteps.json'],
  'world.animations': ['idle.json'],
  'world.textures': ['brush.astc', 'terrain.astc'],
  'world.hd': ['detail.astc'],
};

/// Each file is a verified snapshot. Limit bridge traffic to one in-flight
/// chunk; even the largest mip must fit through platform IPC on older devices.
Stream<Map<String, Object>> worldResourceMessages({
  required Future<Uint8List?> Function(String, String) read,
  required String? Function(String) installedVersion,
  required bool highQuality,
}) async* {
  const chunkSize = 96 * 1024;
  final versions = {
    for (final id in worldPackPaths.keys)
      if (id != 'world.hd' || highQuality) id: installedVersion(id),
  };
  for (final id in versions.keys) {
    for (final path in worldPackPaths[id]!) {
      final bytes = await read(id, path);
      if (bytes == null && id == 'world.hd') continue;
      if (bytes == null || bytes.isEmpty || bytes.length > 4 << 20) {
        throw const FormatException('Invalid Nova World resource');
      }
      for (var start = 0; start < bytes.length; start += chunkSize) {
        final end = start + chunkSize;
        yield {
          'type': 'resource',
          'path': '$id/$path',
          'size': bytes.length,
          'offset': start,
          'data': base64Encode(
            Uint8List.sublistView(bytes, start, end < bytes.length ? end : null),
          ),
        };
      }
    }
  }
  // A background update may have activated while reading related files.
  // Never let a mix of generations enter the simulation or touch its save.
  if (versions.entries.any((e) => installedVersion(e.key) != e.value)) {
    throw const FormatException('Nova World resources changed during launch');
  }
}
