import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/ui/android/pages/watch/androidPlayerControls.dart';
import 'package:kumaanime/ui/models/bottomSheets/customControlsSheet.dart';
import 'package:kumaanime/ui/models/providers/playerDataProvider.dart';
import 'package:kumaanime/ui/models/providers/playerProvider.dart';
import 'package:kumaanime/ui/models/widgets/player/desktopControls/desktopControls.dart';
import 'package:kumaanime/ui/models/widgets/player/mobileControls/mobileControls.dart';
import 'package:provider/provider.dart';

class Controls extends StatelessWidget {
  const Controls({super.key});

  @override
  Widget build(BuildContext context) {
    if (context.select<PlayerProvider, bool>(
      (player) => player.playbackFailed,
    )) {
      final player = context.read<PlayerProvider>();
      final data = context.read<PlayerDataProvider>();
      final loc = AppLocalizations.of(context);
      return Material(
        color: Colors.black87,
        child: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(12),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    loc.langStreamFailed,
                    style: context.appColors.typography.bodyStrong.copyWith(color: Colors.white),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    alignment: WrapAlignment.center,
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      FilledButton.icon(
                        onPressed: player.retryPlayback,
                        icon: const Icon(Icons.refresh_rounded),
                        label: Text(loc.retry),
                      ),
                      if (!player.isOffline && data.state.streams.length > 1)
                        FilledButton.tonal(
                          onPressed: () => showModalBottomSheet<void>(
                            context: context,
                            isScrollControlled: true,
                            builder: (_) => CustomControlsBottomSheet(
                              dataProvider: data,
                              playerProvider: player,
                            ),
                          ),
                          child: Text(loc.pcServers),
                        ),
                      IconButton(
                        tooltip: loc.sheetClose,
                        icon: const Icon(
                          Icons.close_rounded,
                          color: Colors.white,
                        ),
                        onPressed: () => Navigator.maybePop(context),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }
    if (Platform.isAndroid) return const AndroidPlayerControls();
    return Platform.isIOS ? const MobileControls() : const DesktopControls();
  }
}
