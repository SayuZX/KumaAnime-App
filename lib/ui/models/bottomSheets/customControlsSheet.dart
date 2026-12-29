import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/ui/models/providers/playerDataProvider.dart';
import 'package:kumaanime/ui/models/providers/playerProvider.dart';

class CustomControlsBottomSheet extends StatelessWidget {
  const CustomControlsBottomSheet({
    super.key,
    required this.dataProvider,
    required this.playerProvider,
  });
  final PlayerDataProvider dataProvider;
  final PlayerProvider playerProvider;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final state = dataProvider.state;
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * .8,
        ),
        child: ListView.builder(
          padding: const EdgeInsets.all(16),
          shrinkWrap: true,
          itemCount: state.streams.length + 1,
          itemBuilder: (context, index) {
            if (index == 0)
              return Row(
                children: [
                  Expanded(
                    child: Text(loc.ccSelectServer, style: context.appColors.typography.title),
                  ),
                  const CloseButton(),
                ],
              );
            final stream = state.streams[index - 1];
            return AppSheetOption(
              label: stream.server,
              selected:
                  state.currentStream.url == stream.url &&
                  state.currentStream.server == stream.server,
              description: stream.quality,
              trailing: stream.backup ? FluentPill(label: loc.ccBackup) : null,
              onTap: () {
                Navigator.pop(context);
                playerProvider.changeServer(stream);
              },
            );
          },
        ),
      ),
    );
  }
}
