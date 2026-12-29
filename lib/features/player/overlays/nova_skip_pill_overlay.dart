import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/features/player/animations/nova_player_animations.dart';
import 'package:kumaanime/features/player/controllers/nova_player_controller.dart';
import 'package:kumaanime/features/player/models/player_models.dart';
import 'package:kumaanime/features/player/widgets/nova_glass_button.dart';

/// Floating frosted-glass pill for Skip Intro / Skip Outro / Mega Skip.
class NovaSkipPillOverlay extends StatelessWidget {
  const NovaSkipPillOverlay({
    super.key,
    required this.controller,
  });

  final NovaPlayerController controller;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<NovaSkipPrompt?>(
      valueListenable: controller.skipPrompt,
      builder: (context, prompt, _) {
        if (prompt == null) return const SizedBox.shrink();
        return ListenableBuilder(
          listenable: Listenable.merge([controller.controlsVisible, controller.controlsLocked, controller.nextEpisode]),
          builder: (context, _) {
            if (controller.controlsLocked.value || controller.nextEpisode.value.visible) return const SizedBox.shrink();
            final controlsUp = controller.controlsVisible.value;
            return LayoutBuilder(builder: (context, box) {
            if (controlsUp && (box.maxHeight < 280 || box.maxWidth < 480)) return const SizedBox.shrink();
            return Align(
              alignment: Alignment.bottomRight,
              child: SafeArea(
                child: AnimatedPadding(
                  duration: NovaPlayerMotion.overlayFade(context),
                  curve: NovaPlayerMotion.easeOut,
                  padding: EdgeInsets.only(
                    right: 18,
                    bottom: controlsUp ? 116 : 22,
                  ),
                  child: NovaAnimatedOverlay(
                    visible: true,
                    slideOffset: const Offset(0, 0.2),
                    child: NovaGlassPill(
                            icon: Icons.skip_next_rounded,
                            label: prompt.label,
                            accentFill: true,
                            onTap: controller.executeSkipPrompt,
                          ),
                  ),
                ),
              ),
            );
            });
          },
        );
      },
    );
  }
}
