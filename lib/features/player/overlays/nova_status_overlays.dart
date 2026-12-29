import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/ui/theme/app_tokens.dart';
import 'package:kumaanime/features/player/controllers/nova_player_controller.dart';
import 'package:kumaanime/features/player/models/player_models.dart';
import 'package:kumaanime/features/player/models/player_state.dart';
import 'package:kumaanime/features/player/widgets/nova_glass_button.dart';

/// Loading, buffering, auto-recovery, and error/fallback overlays for the
/// Nova Video Player.
class NovaStatusOverlays extends StatelessWidget {
  const NovaStatusOverlays({
    super.key,
    required this.controller,
    this.onSwitchServer,
  });

  final NovaPlayerController controller;
  final VoidCallback? onSwitchServer;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<NovaRecoveryState>(
      valueListenable: controller.recovery.state,
      builder: (context, recovery, _) {
        if (recovery.hasFatalError) {
          return _ErrorOverlay(
            message: recovery.message,
            canFallbackServer:
                recovery.canFallbackServer && onSwitchServer != null,
            onRetry: controller.retryPlayback,
            onSwitchServer: onSwitchServer,
          );
        }

        if (recovery.isRecovering) {
          return _StatusPill(
            label: recovery.message,
            showSpinner: true,
          );
        }

        return ListenableBuilder(
          listenable: Listenable.merge([controller, controller.controlsVisible, controller.controlsLocked]),
          builder: (context, _) {
            final snap = controller.snapshot;
            if (snap.status == NovaPlaybackStatus.loading &&
                !snap.isInitialized) {
              return const _StatusPill(
                label: 'Loading stream…',
                showSpinner: true,
              );
            }
            if (snap.status == NovaPlaybackStatus.buffering &&
                (!controller.controlsVisible.value || controller.controlsLocked.value)) {
              return const _StatusPill(
                label: 'Buffering…',
                showSpinner: true,
              );
            }
            return const SizedBox.shrink();
          },
        );
      },
    );
  }
}

class _StatusPill extends StatelessWidget {
  const _StatusPill({
    required this.label,
    required this.showSpinner,
  });

  final String label;
  final bool showSpinner;

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: Center(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          decoration: BoxDecoration(
            color: const Color(0xD910141C),
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: Colors.white.withValues(alpha: 0.14)),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (showSpinner) ...[
                SizedBox.square(
                  dimension: 16,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: AppTokens.accent,
                  ),
                ),
                const SizedBox(width: 10),
              ],
              Flexible(child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              )),
            ],
          ),
        ),
      ),
    );
  }
}

class _ErrorOverlay extends StatelessWidget {
  const _ErrorOverlay({
    required this.message,
    required this.canFallbackServer,
    required this.onRetry,
    this.onSwitchServer,
  });

  final String message;
  final bool canFallbackServer;
  final VoidCallback onRetry;
  final VoidCallback? onSwitchServer;

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: Colors.black.withValues(alpha: 0.78),
      child: Center(
        child: SafeArea(child: SingleChildScrollView(child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 340),
          child: Container(
            margin: const EdgeInsets.all(20),
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: const Color(0xF0141923),
              borderRadius: BorderRadius.circular(AppRadius.xl),
              border: Border.all(color: Colors.white.withValues(alpha: 0.14)),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.error_outline_rounded,
                  size: 36,
                  color: AppTokens.danger,
                ),
                const SizedBox(height: 10),
                const Text(
                  'Playback interrupted',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  message,
                  textAlign: TextAlign.center,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.75),
                    fontSize: 13,
                  ),
                ),
                const SizedBox(height: 16),
                Wrap(
                  spacing: 10,
                  runSpacing: 8,
                  alignment: WrapAlignment.center,
                  children: [
                    NovaGlassPill(
                      icon: Icons.refresh_rounded,
                      label: 'Retry',
                      accentFill: true,
                      onTap: onRetry,
                    ),
                    if (canFallbackServer && onSwitchServer != null)
                      NovaGlassPill(
                        icon: Icons.dns_rounded,
                        label: 'Switch server',
                        onTap: onSwitchServer,
                      ),
                  ],
                ),
              ],
            ),
          ),
        ))),
      ),
    );
  }
}
