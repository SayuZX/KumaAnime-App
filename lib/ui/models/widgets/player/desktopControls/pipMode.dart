import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/ui/models/providers/playerDataProvider.dart';
import 'package:kumaanime/ui/models/providers/playerProvider.dart';
import 'package:material_ui/material_ui.dart';
import 'package:window_manager/window_manager.dart';

class PipUi extends StatelessWidget {
  final PlayerProvider playerProvider;
  final PlayerDataProvider dataProvider;
  const PipUi({super.key, required this.playerProvider, required this.dataProvider});

  @override
  Widget build(BuildContext context) {
    final palette = context.appColors;
    final isPlaying = playerProvider.controller.isPlaying ?? false;
    final loc = AppLocalizations.of(context);
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onPanStart: (details) {
        windowManager.startDragging();
      },
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                IconButton(
                    tooltip: '${loc.bcClose} · ${loc.pcPip}',
                    color: Colors.white,
                    onPressed: () {
                      playerProvider.setPip(false);
                    },
                    icon: const Icon(Icons.open_in_new_rounded))
              ],
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                IconButton.filled(
                    style: IconButton.styleFrom(backgroundColor: palette.accent,
                        foregroundColor: palette.onAccent, minimumSize: const Size.square(48)),
                    iconSize: 28,
                    tooltip: isPlaying ? loc.dlPause : loc.pcPlayNow,
                    onPressed: playerProvider.togglePlayback,
                    icon: Icon(isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded))
              ],
            ),
          ],
        ),
      ),
    );
  }
}
