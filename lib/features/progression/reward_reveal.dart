import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter/services.dart';
import 'package:kumaanime/core/app/runtimeDatas.dart' show currentUserSettings;
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/nchat/settings/controllers/settings.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

import 'art/emblem.dart';
import 'progress_cards.dart';
import 'progress_state.dart';
import 'progress_text.dart';

class NovaRewardReveal extends StatefulWidget {
  const NovaRewardReveal({
    super.key,
    required this.item,
    this.celebrate = false,
    this.shareable = false,
  });
  final ProgressItem item;
  final bool celebrate, shareable;

  @override
  State<NovaRewardReveal> createState() => _NovaRewardRevealState();
}

class _NovaRewardRevealState extends State<NovaRewardReveal> {
  final _capture = GlobalKey();
  bool _sharing = false;

  @override
  void initState() {
    super.initState();
    if (widget.celebrate &&
        currentUserSettings?.hapticFeedback != false &&
        NChatSettings.instance.flag('haptics')) {
      HapticFeedback.mediumImpact();
    }
  }

  Future<void> _share() async {
    if (_sharing) return;
    final loc = AppLocalizations.of(context);
    setState(() => _sharing = true);
    try {
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted) return;
      final render =
          _capture.currentContext!.findRenderObject() as RenderRepaintBoundary;
      final origin = render.localToGlobal(Offset.zero) & render.size;
      final image = await render.toImage(
        pixelRatio: (1080 / render.size.width).clamp(1.0, 3.0),
      );
      late final ByteData? png;
      try {
        png = await image.toByteData(format: ui.ImageByteFormat.png);
      } finally {
        image.dispose();
      }
      if (!mounted) return;
      if (png == null) throw const FormatException('image_encoding_failed');
      await SharePlus.instance.share(
        ShareParams(
          files: [
            XFile.fromData(png.buffer.asUint8List(), mimeType: 'image/png'),
          ],
          fileNameOverrides: ['Nova-${widget.item.id}.png'],
          sharePositionOrigin: origin,
        ),
      );
    } on Exception {
      if (mounted) AppNotification.error(loc.ncShareFailed);
    } finally {
      if (mounted) setState(() => _sharing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final item = widget.item;
    final colors = context.appColors;
    final type = colors.typography;
    final tint = item.rank == null
        ? ProgressArt.rarityTint(item.rarity)
        : ProgressArt.rankTint(item.rank!);
    final animate =
        widget.celebrate && !_sharing && !AppAnimations.disabled(context);
    final art = AchievementArt(
      item: item,
      label: item.title(loc),
      size: ProgressArt.reveal,
    );
    final reward = loc.rewardLabel(item.reward);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        RepaintBoundary(
          key: _capture,
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: RadialGradient(
                center: Alignment.topCenter,
                radius: 1.1,
                colors: [
                  Color.alphaBlend(tint.withValues(alpha: .23), colors.sheet),
                  colors.sheet,
                ],
              ),
            ),
            child: Padding(
              padding: AppSpacing.cardInsets,
              child: Column(
                children: [
                  Text(
                    'NOVA   /   ${item.rank == null ? loc.novaRankAchievements : loc.rankLabel}',
                    style: type.overline,
                  ),
                  const SizedBox(height: AppSpacing.md),
                  if (animate)
                    TweenAnimationBuilder<double>(
                      duration: AppAnimations.slow * 3,
                      tween: Tween(begin: 0, end: 1),
                      child: art,
                      builder: (context, t, child) => CustomPaint(
                        foregroundPainter: _Sweep(t, tint),
                        child: Transform.scale(
                          scale:
                              .65 +
                              .35 *
                                  Curves.easeOutBack.transform(
                                    (t * 2).clamp(0.0, 1.0),
                                  ),
                          child: child,
                        ),
                      ),
                    )
                  else
                    art,
                  const SizedBox(height: AppSpacing.md),
                  Text(
                    item.title(loc),
                    style: type.title,
                    textAlign: TextAlign.center,
                  ),
                  Text(
                    '${loc.rarityName(item.rarity)}  ·  ${item.completed ? loc.unlockedLabel : loc.lockedLabel}',
                    style: type.bodySub,
                    textAlign: TextAlign.center,
                  ),
                  if (item.unlockedAt > 0)
                    Text(loc.dateAt(item.unlockedAt), style: type.caption),
                  if (item.description(loc).isNotEmpty) ...[
                    const SizedBox(height: AppSpacing.md),
                    Text(
                      item.description(loc),
                      style: type.body,
                      textAlign: TextAlign.center,
                    ),
                  ],
                  const SizedBox(height: AppSpacing.md),
                  if (!item.completed)
                    NovaProgressIndicator(
                      value: item.progress,
                      target: item.target,
                    ),
                  if (reward.isNotEmpty)
                    TweenAnimationBuilder<double>(
                      duration: animate
                          ? AppAnimations.slow * 2
                          : Duration.zero,
                      tween: Tween(begin: animate ? 0 : 1, end: 1),
                      curve: Curves.easeIn,
                      builder: (context, t, child) =>
                          Opacity(opacity: t, child: child),
                      child: Text(
                        reward,
                        style: type.subtitle,
                        textAlign: TextAlign.center,
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
        if (widget.shareable && item.completed)
          AppButton.text(
            icon: AppIcons.share01,
            label: loc.shareCard,
            loading: _sharing,
            onPressed: _share,
          ),
      ],
    );
  }
}

class _Sweep extends CustomPainter {
  const _Sweep(this.progress, this.color);
  final double progress;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    if (progress >= 1) return;
    final center = size.center(Offset.zero);
    final radius = size.shortestSide / 2;
    final particle = Paint()..color = color.withValues(alpha: 1 - progress);
    for (var i = 0; i < 18; i++) {
      final theta = i * math.pi / 9 + progress * .25;
      final r = radius * (.45 + progress * (.88 + (i % 3) * .13));
      canvas.drawCircle(
        center + Offset.fromDirection(theta, r),
        (1 - progress) * (i.isEven ? 4 : 2),
        particle,
      );
    }
    canvas.save();
    canvas.clipPath(
      Path()..addOval(Rect.fromCircle(center: center, radius: radius * .87)),
    );
    canvas.translate(center.dx, center.dy);
    canvas.rotate(.45);
    canvas.translate(radius * (progress * 3 - 1.5), 0);
    final band = Rect.fromCenter(
      center: Offset.zero,
      width: radius * .7,
      height: size.height,
    );
    final light = Paint()
      ..shader = LinearGradient(
        colors: [
          Colors.transparent,
          Colors.white.withValues(alpha: .58),
          Colors.transparent,
        ],
      ).createShader(band);
    canvas.drawRect(band, light);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_Sweep old) =>
      old.progress != progress || old.color != color;
}
