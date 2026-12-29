import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import 'resource_manager.dart';

/// Optional art can replace only image lookups under its own namespace.
/// Framework manifests, fonts, HTML and the bundled World engine never route here.
class ResourceAssets extends CachingAssetBundle {
  ResourceAssets(this.resources, this.fallback);
  final ResourceManager resources;
  final AssetBundle fallback;

  @override
  Future<ByteData> load(String key) async {
    final path = key.split('/');
    if (path.length >= 3 &&
        path.first == 'assets' &&
        RegExp(r'\.(webp|jpg|png|avif)$').hasMatch(key)) {
      final module = switch (path[1]) {
        'decorations' => 'avatar',
        'profile_effects' => 'effects',
        'nameplates' ||
        'content' ||
        'nchat' ||
        'themes' ||
        'music' ||
        'stickers' => path[1],
        _ => null,
      };
      if (module != null) {
        final data = await resources.tryRead(module, path.skip(2).join('/'));
        if (data != null) return ByteData.sublistView(data);
      }
    }
    return fallback.load(key);
  }
}

/// One revision per activation, including rollback. Download progress is not
/// propagated through the inherited widget tree.
class ResourceScope extends StatelessWidget {
  const ResourceScope({super.key, required this.child});
  final Widget child;
  static final current = ValueNotifier<ResourceManager?>(null);
  static File? file(String id, String relative) =>
      current.value?.file(id, relative);

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: current,
    child: child,
    builder: (context, manager, child) {
      final bundle = DefaultAssetBundle.of(context);
      return ListenableBuilder(
        listenable: manager ?? current,
        child: child,
        builder: (context, child) => DefaultAssetBundle(
          bundle: manager == null ? bundle : ResourceAssets(manager, bundle),
          child: child!,
        ),
      );
    },
  );
}
