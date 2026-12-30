import 'dart:math' as math;

import 'package:flutter_webrtc/flutter_webrtc.dart'
    show RTCVideoRenderer, RTCVideoView, RTCVideoViewObjectFit;
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/cosmetics/widgets/nova_nameplate.dart';
import 'package:kumaanime/features/nchat/calls/rooms/room_downlink.dart';
import 'package:kumaanime/features/nchat/calls/rooms/room_participants.dart';
import 'package:kumaanime/features/nchat/calls/rooms/room_repository.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatTokens.dart';
import 'package:material_ui/material_ui.dart';

class TogetherTile extends StatelessWidget {
  const TogetherTile({
    super.key,
    required this.member,
    this.avatar = '',
    this.renderer,
    this.mirror = false,
    this.full = false,
    this.pip = false,
    this.pinned = false,
    this.paused = false,
    this.premium = true,
    this.onTap,
    this.onDoubleTap,
  });

  final RoomMember member;
  final String avatar;
  final RTCVideoRenderer? renderer;
  final bool mirror, full, pip, pinned, paused, premium;
  final VoidCallback? onTap, onDoubleTap;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.dark;
    final loc = AppLocalizations.of(context);
    final video = renderer;
    final sharing = member.sharing;
    final hidden = sharing && (paused || member.sharePaused);
    final visible =
        video?.textureId != null && !hidden && (sharing || member.camera);
    final speaking = member.speaking && member.mic;
    final presence = member.presence;
    final radius = BorderRadius.circular(pip ? 0 : AppRadius.lg);
    final duration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : NChatTokens.fast;
    final tone = switch (presence.role) {
      RoomRole.host => colors.iris,
      RoomRole.coHost => colors.sky,
      RoomRole.member => colors.accent,
    };
    final reaction = presence.reaction;
    return RepaintBoundary(
      child: Semantics(
        label: [
          member.name,
          if (premium) loc.ahPremium,
          if (presence.role == RoomRole.host) loc.grHost,
          if (presence.role == RoomRole.coHost) loc.grCoHost,
          if (sharing) hidden ? loc.ntRoomPaused : loc.grSharing,
          if (member.deafened) loc.ntRoomDeafened,
          if (!member.mic) loc.grMuted,
          if (speaking) loc.grSpeaking,
          if (presence.hand) loc.grHandRaised,
          if (reaction != null) roomReaction(reaction, loc).$2,
        ].join(', '),
        hint: onTap == null
            ? null
            : pinned
            ? loc.ntRoomUnpin
            : loc.ntRoomPin,
        button: onTap != null,
        onTap: onTap,
        onLongPress: onDoubleTap,
        excludeSemantics: true,
        child: Material(
          color: visible ? Colors.black : colors.layerAlt,
          borderRadius: radius,
          clipBehavior: Clip.antiAlias,
          child: LayoutBuilder(
            builder: (context, box) {
              final small = box.maxHeight < 120 || box.maxWidth < 132;
              final badge = !pip && box.maxWidth >= 84 && box.maxHeight >= 68;
              final textHeight =
                  MediaQuery.textScalerOf(context).scale(small ? 12 : 14) *
                  1.35;
              final showPlate =
                  badge && (visible || box.maxHeight >= textHeight + 68);
              final plateHeight = showPlate
                  ? textHeight + AppSpacing.xxxl
                  : 0.0;
              final size = math.min(
                112.0,
                math.min(
                  box.biggest.shortestSide * (small ? .40 : .48),
                  box.maxHeight - plateHeight - AppSpacing.xxxl,
                ),
              );
              return Stack(
                fit: StackFit.expand,
                children: [
                  if (visible && video != null)
                    TweenAnimationBuilder<double>(
                      key: ValueKey((video.textureId, sharing)),
                      tween: Tween(begin: 0, end: 1),
                      duration: duration,
                      builder: (_, opacity, child) =>
                          Opacity(opacity: opacity, child: child),
                      child: RTCVideoView(
                        video,
                        mirror: mirror && !sharing,
                        objectFit: sharing || full
                            ? RTCVideoViewObjectFit.RTCVideoViewObjectFitContain
                            : RTCVideoViewObjectFit.RTCVideoViewObjectFitCover,
                      ),
                    )
                  else
                    AnimatedContainer(
                      duration: duration,
                      decoration: BoxDecoration(
                        gradient: RadialGradient(
                          radius: .92,
                          colors: [
                            Color.alphaBlend(
                              (speaking ? colors.success : tone).withValues(
                                alpha: .19,
                              ),
                              colors.layer,
                            ),
                            colors.layerAlt,
                          ],
                        ),
                      ),
                      padding: EdgeInsets.only(bottom: plateHeight),
                      alignment: Alignment.center,
                      child: hidden
                          ? Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (size > 0)
                                  AppIcon(
                                    AppIcons.pause,
                                    size: math.min(size, 32),
                                    color: colors.warning,
                                  ),
                                if (!small &&
                                    box.maxHeight - plateHeight >=
                                        textHeight + 32)
                                  Text(
                                    loc.ntRoomPaused,
                                    style: colors.typography.bodyStrong,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                              ],
                            )
                          : size < 20
                          ? const SizedBox.shrink()
                          : AnimatedContainer(
                              duration: duration,
                              padding: const EdgeInsets.all(AppSpacing.xs),
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                border: Border.all(
                                  width: 2,
                                  color: speaking
                                      ? colors.success
                                      : Colors.transparent,
                                ),
                              ),
                              child: FluentAvatar(
                                avatar: avatar,
                                name: member.name,
                                userId: member.uid,
                                inChat: true,
                                size: size,
                              ),
                            ),
                    ),
                  if (badge) ...[
                    if (pinned || sharing || presence.hand || reaction != null)
                      Align(
                        alignment: AlignmentDirectional.topStart,
                        child: Padding(
                          padding: const EdgeInsets.all(AppSpacing.sm),
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              color: Colors.black.withValues(alpha: .75),
                              borderRadius: BorderRadius.circular(AppRadius.sm),
                            ),
                            child: Padding(
                              padding: const EdgeInsets.all(AppSpacing.xs),
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    if (pinned)
                                      AppIcon(
                                        AppIcons.pin,
                                        size: AppIconSize.sm,
                                        color: colors.text,
                                      ),
                                    if (sharing)
                                      AppIcon(
                                        hidden ? AppIcons.pause : AppIcons.tv01,
                                        size: AppIconSize.sm,
                                        color: colors.sky,
                                      ),
                                    if (presence.hand)
                                      AppIcon(
                                        AppIcons.arrowUp01,
                                        size: AppIconSize.sm,
                                        color: colors.warning,
                                      ),
                                    if (reaction != null)
                                      TweenAnimationBuilder<double>(
                                        key: ValueKey(reaction),
                                        duration: duration,
                                        tween: Tween(begin: .5, end: 1),
                                        builder: (_, scale, child) =>
                                            Transform.scale(
                                              scale: scale,
                                              child: child,
                                            ),
                                        child: AppIcon(
                                          roomReaction(reaction, loc).$1,
                                          size: AppIconSize.md,
                                          color: colors.peach,
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    if (showPlate)
                      Align(
                        alignment: AlignmentDirectional.bottomStart,
                        child: Padding(
                          padding: const EdgeInsets.all(AppSpacing.sm),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(AppRadius.sm),
                            child: NovaNameplate(
                              uid: member.uid,
                              inChat: true,
                              child: ColoredBox(
                                color: Colors.black.withValues(alpha: .68),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: AppSpacing.sm,
                                    vertical: AppSpacing.xs,
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      AppIcon(
                                        member.deafened
                                            ? AppIcons.volumeOff
                                            : !member.mic
                                            ? AppIcons.micOff01
                                            : speaking
                                            ? AppIcons.audioWave01
                                            : AppIcons.mic01,
                                        color: speaking
                                            ? colors.success
                                            : colors.text,
                                        size: AppIconSize.sm,
                                      ),
                                      const SizedBox(width: AppSpacing.xs),
                                      Flexible(
                                        child: Text(
                                          member.name,
                                          style: small
                                              ? colors.typography.caption
                                                    .copyWith(
                                                      color: colors.text,
                                                    )
                                              : colors.typography.bodyStrong,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                      if (premium && !small) ...[
                                        const SizedBox(width: AppSpacing.xs),
                                        AppIcon(
                                          AppIcons.crown,
                                          size: AppIconSize.sm,
                                          color: colors.warning,
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                  if (!pip)
                    AnimatedContainer(
                      duration: duration,
                      decoration: BoxDecoration(
                        borderRadius: radius,
                        border: Border.all(
                          width: 2,
                          color: speaking
                              ? colors.success
                              : pinned
                              ? colors.accent
                              : colors.hairline,
                        ),
                      ),
                      child: Material(
                        color: Colors.transparent,
                        child: InkWell(
                          onTap: onTap,
                          onDoubleTap: onDoubleTap,
                          onLongPress: onDoubleTap,
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}
