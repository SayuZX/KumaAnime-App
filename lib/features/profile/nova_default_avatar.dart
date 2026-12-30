import 'package:flutter/widgets.dart';

/// A local photo, never a URL or an account field. Empty aliases remain empty
/// so a private photo, a cleared one and a new account share the same fallback.
class NovaDefaultAvatar extends StatelessWidget {
  const NovaDefaultAvatar({super.key, required this.size, this.clip = true});

  final double size;
  final bool clip;

  /// Sampled from the bunny's face; avoids decoding an image to tint every
  /// profile that uses the same bundled photo.
  static const vinyl = Color(0xfff473b6);

  static const _resolutions = [48, 96, 192, 384, 768];

  static AssetImage provider(double physicalPixels) {
    final resolution = _resolutions.firstWhere(
      (width) => width >= physicalPixels,
      orElse: () => _resolutions.last,
    );
    return AssetImage('assets/img/bunny/$resolution.webp');
  }

  @override
  Widget build(BuildContext context) {
    final image = Image(
      image: provider(size * MediaQuery.devicePixelRatioOf(context)),
      width: size,
      height: size,
      fit: BoxFit.cover,
      excludeFromSemantics: true,
    );
    return clip ? ClipOval(child: image) : image;
  }
}
