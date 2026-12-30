import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' show ImageByteFormat;

import 'package:flutter/widgets.dart';
import 'package:kumaanime/core/ui/media/image_provider.dart';
import 'package:kumaanime/features/profile/nova_default_avatar.dart';

/// Reuse Nova's image/cache path; never pass a remote URL or an
/// animated original through a notification Intent. Only the first frame wins.
final class CallAvatarRequest {
  CallAvatarRequest(String source, this._onImage) {
    final provider =
        source.startsWith('https://') || source.startsWith('data:image/')
        ? fluentImageProvider(source)
        : null;
    if (provider == null) {
      _fallback();
    } else {
      _load(provider);
    }
  }

  void _load(ImageProvider provider) {
    _stream = ResizeImage(
      provider,
      width: 128,
      height: 128,
    ).resolve(ImageConfiguration.empty);
    _stream!.addListener(_listener);
  }

  bool _usingDefault = false;
  void _fallback() {
    cancel();
    if (_usingDefault) return;
    _usingDefault = true;
    _load(NovaDefaultAvatar.provider(128));
  }

  final void Function(Uint8List) _onImage;
  ImageStream? _stream;
  late final _listener = ImageStreamListener(
    (image, _) => unawaited(_encode(image)),
    onError: (Object error, StackTrace? stack) => _fallback(),
  );

  Future<void> _encode(ImageInfo info) async {
    cancel();
    try {
      final data = await info.image.toByteData(format: ImageByteFormat.png);
      if (data != null) {
        _onImage(
          data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
        );
      }
    } on StateError {
      // The image cache may be disposed during engine shutdown.
      return;
    } finally {
      info.dispose();
    }
  }

  void cancel() {
    _stream?.removeListener(_listener);
    _stream = null;
  }
}
