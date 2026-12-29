import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/features/player/controllers/nova_player_controller.dart';
import 'package:kumaanime/features/player/widgets/nova_glass_button.dart';

/// Minimalist cinematic top chrome for the Nova Player.
class NovaTopBar extends StatelessWidget {
  const NovaTopBar({
    super.key,
    required this.controller,
    required this.onOpenServers,
    this.compact = false,
    this.extraActions = const [],
  });

  final NovaPlayerController controller;
  final VoidCallback onOpenServers;
  final bool compact;
  final List<Widget> extraActions;

  @override
  Widget build(BuildContext context) {
    final source = controller.source;
    final hasServer = controller.servers.isNotEmpty || source.serverLabel.isNotEmpty;

    return Row(
        children: [
          ValueListenableBuilder<bool>(
            valueListenable: controller.fullscreen,
            builder: (context, fullscreen, _) => NovaGlassButton(
              icon: Icons.keyboard_arrow_down_rounded,
              tooltip: 'Minimize',
              size: 48,
              iconSize: 24,
              onPressed: () {
                if (fullscreen) {
                  controller.setFullscreen(false);
                } else if (controller.onExitRequested != null) {
                  controller.onExitRequested!();
                } else {
                  Navigator.of(context).maybePop();
                }
              },
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: ClipRect(child: Align(
              alignment: Alignment.centerLeft,
              child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                if (source.title.isNotEmpty)
                  Flexible(child: Text(
                    source.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: compact ? 14 : 16,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.2,
                      shadows: const [
                        Shadow(color: Colors.black54, blurRadius: 8),
                      ],
                    ),
                  )),
                if (!compact && MediaQuery.textScalerOf(context).scale(14) <= 17 &&
                    (source.subtitle.isNotEmpty || source.episodeNumber != null))
                  Padding(
                    padding: const EdgeInsets.only(top: 1),
                    child: Text(
                      source.subtitle.isNotEmpty
                          ? source.subtitle
                          : 'Episode ${source.episodeNumber}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.78),
                        fontSize: compact ? 11.5 : 12.5,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
              ],
            ))),
          ),
          if (hasServer && !compact) ...[
            ConstrainedBox(constraints: const BoxConstraints(maxWidth: 160), child: NovaGlassPill(
              icon: Icons.dns_rounded,
              label: source.serverLabel.isEmpty ? 'Server' : source.serverLabel,
              onTap: onOpenServers,
            )),
            const SizedBox(width: 8),
          ],
          if (controller.supportsPip) ...[
            NovaGlassButton(
              icon: Icons.picture_in_picture_alt_rounded,
              tooltip: 'Picture-in-Picture',
              size: 48,
              iconSize: 19,
              onPressed: controller.togglePip,
            ),
            const SizedBox(width: 8),
          ],
          NovaGlassButton(
            icon: Icons.lock_outline_rounded,
            tooltip: 'Lock controls',
            size: 48,
            iconSize: 19,
            onPressed: controller.toggleLock,
          ),
          if (extraActions.isNotEmpty)
            Flexible(child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(children: extraActions),
            )),
        ],
    );
  }
}
