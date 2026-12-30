import 'dart:math' as math;

import 'package:flutter_webrtc/flutter_webrtc.dart' show RTCVideoRenderer;
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/nchat/calls/rooms/room_downlink.dart';
import 'package:kumaanime/features/nova_together/widgets/stream_preview.dart';
import 'package:kumaanime/features/nova_together/widgets/together_tile.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatTokens.dart';
import 'package:material_ui/material_ui.dart';

import 'room_layout.dart';

class RoomStage extends StatelessWidget {
  const RoomStage({
    super.key,
    required this.members,
    required this.layout,
    required this.avatars,
    required this.renderer,
    required this.mirror,
    required this.premium,
    required this.pip,
    required this.changed,
    required this.visible,
  });

  final List<RoomMember> members;
  final RoomLayout layout;
  final Map<String, String> avatars;
  final RTCVideoRenderer? Function(int feed) renderer;
  final bool mirror, premium, pip;
  final VoidCallback changed;
  final ValueChanged<List<int>> visible;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final motion = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : NChatTokens.normal;
    final primary = layout.primary;
    final me = members.last;
    final focus = primary == null
        ? null
        : members.where((m) => m.feed == primary).firstOrNull;
    final share = members.where((m) => m.feed != 0 && m.sharing).firstOrNull;
    final preview = me.sharing
        ? me
        : share != null && share != focus
        ? share
        : me.camera && focus != null && focus != me
        ? me
        : null;
    void togglePreview() {
      layout.preview = !layout.preview;
      changed();
    }

    Widget tile(RoomMember member, {bool full = false, bool floating = false}) {
      final self = member.feed == 0;
      return TogetherTile(
        member: member,
        avatar: avatars[member.uid] ?? '',
        renderer: self && member.sharing && !floating
            ? null
            : renderer(member.feed),
        premium: premium,
        mirror: self && mirror,
        pinned: layout.pin == member.feed,
        pip: pip,
        full: full,
        onTap: pip || floating && self && member.sharing
            ? null
            : () {
                layout.togglePin(member.feed);
                changed();
              },
        onDoubleTap: pip || floating && self && member.sharing
            ? null
            : () {
                layout.expand(member.feed);
                changed();
              },
      );
    }

    if (pip) {
      final remoteVideo = members.where(
        (m) => m.feed != 0 && (m.camera || m.sharing && !m.sharePaused),
      );
      final member =
          focus != null && (focus.camera || focus.sharing && !focus.sharePaused)
          ? focus
          : remoteVideo.where((m) => m.sharing || m.speaking).firstOrNull ??
                remoteVideo.firstOrNull ??
                me;
      visible([if (member.feed != 0) member.feed]);
      return tile(member, full: true);
    }
    return LayoutBuilder(
      builder: (context, box) {
        final bounds = box.biggest;
        final grid = RoomGridGeometry(bounds, members.length, layout.page);
        final current = focus == null
            ? members.sublist(grid.start, grid.start + grid.length)
            : [focus];
        final canFloat =
            preview != null &&
            bounds.width >= 176 &&
            bounds.height >= 136 &&
            (preview == me && me.sharing || !current.contains(preview));
        final floating = canFloat && layout.preview;
        visible([
          for (final member in current)
            if (member.feed != 0) member.feed,
          if (floating && preview.feed != 0) preview.feed,
        ]);
        final paging = focus == null && grid.pages > 1;
        final navigation = focus != null && members.length > 1;
        final material = MaterialLocalizations.of(context);
        void step(int delta) {
          if (focus != null) {
            layout.step(members, delta);
          } else {
            layout.page = (grid.current + delta).clamp(0, grid.pages - 1);
          }
          changed();
        }

        Widget action(Object icon, String label, VoidCallback? onPressed) =>
            AppIconButton(
              icon: icon,
              tooltip: label,
              color: Colors.white,
              backgroundColor: Colors.black54,
              onPressed: onPressed,
            );
        final fullButton = action(
          layout.fullscreen ? AppIcons.minimize01 : AppIcons.maximize01,
          layout.fullscreen ? loc.ntRoomExitFullscreen : loc.ntRoomFullscreen,
          () {
            layout.expand(focus?.feed ?? current.first.feed);
            changed();
          },
        );
        final enoughHeight = bounds.height >= AppSpacing.touchTarget;
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onHorizontalDragEnd: members.length < 2
              ? null
              : (event) {
                  final velocity = event.primaryVelocity ?? 0;
                  if (velocity.abs() < 120) return;
                  final delta = velocity < 0 ? 1 : -1;
                  if (!paging && focus == null) {
                    layout.pin = current.first.feed;
                    layout.step(members, delta);
                    changed();
                  } else {
                    step(delta);
                  }
                },
          child: Stack(
            clipBehavior: Clip.hardEdge,
            children: [
              for (var i = 0; i < current.length; i++)
                AnimatedPositioned.fromRect(
                  key: ValueKey(current[i].feed),
                  rect: focus == null ? grid.cells[i] : Offset.zero & bounds,
                  curve: Curves.easeOutCubic,
                  duration: motion,
                  child: tile(current[i], full: focus != null),
                ),
              if (enoughHeight &&
                  bounds.width >= 96 &&
                  (focus != null || members.length == 1))
                PositionedDirectional(
                  top: 0,
                  end: 0,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (focus != null && bounds.width >= 176)
                        action(AppIcons.grid, loc.grShowAll, () {
                          layout.grid();
                          changed();
                        }),
                      fullButton,
                    ],
                  ),
                ),
              if (enoughHeight && bounds.width >= 176 && (paging || navigation))
                Align(
                  alignment: paging ? Alignment.bottomCenter : Alignment.center,
                  child: Row(
                    mainAxisAlignment: paging
                        ? MainAxisAlignment.center
                        : MainAxisAlignment.spaceBetween,
                    children: [
                      action(
                        AppIcons.arrowLeft01,
                        paging
                            ? material.previousPageTooltip
                            : loc.ntRoomPrevious,
                        !paging || grid.current > 0 ? () => step(-1) : null,
                      ),
                      if (paging)
                        Flexible(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: AppSpacing.sm,
                            ),
                            child: Text(
                              '${grid.current + 1} / ${grid.pages}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ),
                      action(
                        AppIcons.arrowRight01,
                        paging ? material.nextPageTooltip : loc.ntRoomNext,
                        !paging || grid.current + 1 < grid.pages
                            ? () => step(1)
                            : null,
                      ),
                    ],
                  ),
                ),
              if (floating)
                Positioned.fill(
                  top: focus == null || bounds.height < 200
                      ? 0
                      : AppSpacing.touchTarget,
                  bottom: paging
                      ? math.min(bounds.height - 136, AppSpacing.touchTarget)
                      : 0,
                  child: StreamPreview(
                    child: tile(preview, floating: true),
                    hide: togglePreview,
                  ),
                )
              else if (canFloat)
                PositionedDirectional(
                  bottom: paging ? AppSpacing.touchTarget : 0,
                  end: 0,
                  child: action(
                    AppIcons.view,
                    loc.ntRoomShowPreview,
                    togglePreview,
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}
