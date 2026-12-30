import 'dart:ui' as ui;

import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter/services.dart';
import 'package:kumaanime/core/app/runtimeDatas.dart' show currentUserSettings;
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/badges/animations/badge_reveal.dart';
import 'package:kumaanime/features/badges/presentation/badge_labels.dart';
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
        ? badgeRarityColor(context, item.rarity.name)
        : ProgressArt.rankTint(item.rank!);
    final animate =
        widget.celebrate && !_sharing && !AppAnimations.disabled(context);
    final art = AchievementArt(
      item: item,
      label: item.title(loc),
      size: ProgressArt.hero,
      motion: _sharing
          ? BadgeMotion.still
          : !animate
          ? BadgeMotion.preview
          : item.rank == null
          ? BadgeMotion.unlock
          : BadgeMotion.promotion,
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

