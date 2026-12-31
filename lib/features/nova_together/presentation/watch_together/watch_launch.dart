import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/nchat/calls/rooms/call_rooms.dart';
import 'package:kumaanime/features/nchat/calls/rooms/room_repository.dart'
    show WatchSeed;
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

import 'together_catalog.dart';

/// A legacy provider's stream URL is not a catalog grant. Offer a search
/// instead of guessing an episode or sending the URL to another account.
class WatchLaunch extends StatelessWidget {
  const WatchLaunch({
    super.key,
    required this.title,
    this.seed,
    this.pause,
    this.backgroundColor,
    this.color,
  });
  final String title;
  final WatchSeed? seed;
  final Future<void> Function()? pause;
  final Color? backgroundColor, color;

  Future<void> _launch(BuildContext context) async {
    await pause?.call();
    if (!context.mounted) return;
    var selection = seed;
    if (selection == null) {
      final choice = await pickTogetherTitle(context, query: title);
      if (choice == null || !context.mounted) return;
      selection = (contentId: choice.contentId, unitId: choice.unitId);
    }
    await CallRooms.open(context, watchSeed: selection);
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    return AppIconButton(
      icon: AppIcons.userGroup,
      color: color ?? AppTokens.overlayIcon,
      backgroundColor: backgroundColor,
      tooltip: '${l.ntWatchTitle} · ${l.ahPremium}',
      onPressed: () => _launch(context),
    );
  }
}
