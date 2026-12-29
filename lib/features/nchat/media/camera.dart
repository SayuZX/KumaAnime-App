import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Only call for an ImageSource.camera result, never a document or gallery pick.
Future<void> discardCameraShot(String path) async {
  try {
    final cache = await (await getTemporaryDirectory()).resolveSymbolicLinks();
    final shot = File(path);
    if (await FileSystemEntity.isLink(path)) return;
    if (p.isWithin(cache, await shot.resolveSymbolicLinks()))
      await shot.delete();
  } on FileSystemException {
    // ImagePicker and the OS may already have reclaimed the capture.
  } on PlatformException {
    // Never infer a cache path if the platform cannot supply it.
  }
}
