import 'package:flutter/widgets.dart';
import 'package:kumaanime/core/ui/icons/app_icon.dart';
import 'package:kumaanime/core/ui/icons/app_icons.dart';

/// The same crop and error recovery for the profile, editor and previews.
class NovaBannerArt extends StatelessWidget {
  const NovaBannerArt({
    super.key,
    required this.image,
    this.fallback,
    this.alignment = Alignment.center,
  });

  final ImageProvider? image;
  final Widget? fallback;
  final Alignment alignment;

  @override
  Widget build(BuildContext context) {
    final provider = image;
    if (provider == null) return fallback ?? const SizedBox.expand();
    return LayoutBuilder(
      builder: (context, constraints) => Image(
        image: ResizeImage.resizeIfNeeded(
          (constraints.maxWidth * MediaQuery.devicePixelRatioOf(context))
              .ceil()
              .clamp(1, 2048),
          null,
          provider,
        ),
        alignment: alignment,
        fit: BoxFit.cover,
        excludeFromSemantics: true,
        errorBuilder: (_, _, _) =>
            fallback ?? const Center(child: AppIcon(AppIcons.imageNotFound01)),
      ),
    );
  }
}
