import 'dart:math' as math;

import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

import '../models/app_icon_model.dart';
import 'app_icon_card.dart';

class HomescreenPreview extends StatelessWidget {
  const HomescreenPreview({super.key, required this.icon});

  final AppIconModel icon;

  static Widget _transition(Widget child, Animation<double> progress) =>
      FadeTransition(
        opacity: progress,
        child: ScaleTransition(
          scale: progress.drive(
            Tween(
              begin: .82,
              end: 1.0,
            ).chain(CurveTween(curve: NovaMotion.spring)),
          ),
          child: child,
        ),
      );

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final l = AppLocalizations.of(context);
    final duration = NovaMotion.duration(context, NovaMotion.navigation);
    return Semantics(
      container: true,
      image: true,
      liveRegion: true,
      excludeSemantics: true,
      label:
          '${l.appIconPreview}: ${icon.isDefault ? l.appIconDefault : icon.name}, ${icon.theme}',
      child: ClipRRect(
        borderRadius: BorderRadius.circular(AppRadius.xl),
        child: Stack(
          alignment: Alignment.center,
          children: [
            const Positioned.fill(child: RepaintBoundary(child: _Wallpaper())),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 400),
              child: LayoutBuilder(
                builder: (context, box) {
                  final size = math.min(76.0, box.maxWidth * .2);
                  final artwork = AppIconArtwork(
                    key: ValueKey(icon.id),
                    icon: icon,
                    size: size,
                  );
                  Widget app(String name, Widget image) => Expanded(
                    child: Column(
                      spacing: AppSpacing.itemTight,
                      children: [
                        DecoratedBox(
                          decoration: BoxDecoration(
                            borderRadius: AppIconArtwork.corners(size),
                            boxShadow: AppTokens.shadow(2),
                          ),
                          child: image,
                        ),
                        Text(
                          name,
                          textAlign: TextAlign.center,
                          style: colors.typography.caption.copyWith(
                            color: colors.text,
                          ),
                        ),
                      ],
                    ),
                  );
                  Widget neighbor(String name, Object glyph) => app(
                    name,
                    Container(
                      height: size,
                      width: size,
                      decoration: BoxDecoration(
                        color: colors.layer.withValues(alpha: .76),
                        borderRadius: AppIconArtwork.corners(size),
                      ),
                      alignment: Alignment.center,
                      child: AppIcon(
                        glyph,
                        size: size * .52,
                        color: colors.muted,
                      ),
                    ),
                  );
                  return Padding(
                    padding: const EdgeInsets.fromLTRB(
                      AppSpacing.lg,
                      AppSpacing.xxxl,
                      AppSpacing.lg,
                      AppSpacing.lg,
                    ),
                    child: Column(
                      spacing: AppSpacing.lg,
                      children: [
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            neighbor(l.ncmPhotos, AppIcons.image02),
                            app(
                              l.naPreviewName,
                              duration == Duration.zero
                                  ? artwork
                                  : AnimatedSwitcher(
                                      duration: duration,
                                      reverseDuration: duration * .6,
                                      transitionBuilder: _transition,
                                      child: artwork,
                                    ),
                            ),
                            neighbor(l.ncCamera, AppIcons.camera01),
                          ],
                        ),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          spacing: AppSpacing.itemTight,
                          children: [
                            for (final tone in [
                              colors.disabled,
                              colors.text,
                              colors.disabled,
                            ])
                              Container(
                                width: AppSpacing.itemTight,
                                height: AppSpacing.itemTight,
                                decoration: BoxDecoration(
                                  color: tone,
                                  shape: BoxShape.circle,
                                ),
                              ),
                          ],
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Wallpaper extends StatelessWidget {
  const _Wallpaper();

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            colors.tint(colors.sky),
            colors.accentSoft,
            colors.tint(colors.iris),
          ],
        ),
      ),
      child: CustomPaint(painter: _RibbonPainter(colors)),
    );
  }
}

class _RibbonPainter extends CustomPainter {
  const _RibbonPainter(this.colors);

  final AppColors colors;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width, size.height);
    final paint = Paint()..color = colors.accent.withValues(alpha: .12);
    canvas.drawPath(
      Path()
        ..moveTo(0, .4)
        ..cubicTo(.24, .03, .48, 1.08, 1, .14)
        ..lineTo(1, 1)
        ..lineTo(0, 1)
        ..close(),
      paint,
    );
    paint.color = colors.layer.withValues(alpha: .42);
    canvas.drawPath(
      Path()
        ..moveTo(0, .89)
        ..cubicTo(.3, .93, .53, .14, 1, .63)
        ..lineTo(1, 1)
        ..lineTo(0, 1)
        ..close(),
      paint,
    );
  }

  @override
  bool shouldRepaint(_RibbonPainter oldDelegate) =>
      colors != oldDelegate.colors;
}
