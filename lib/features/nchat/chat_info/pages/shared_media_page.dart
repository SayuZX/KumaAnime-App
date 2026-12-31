import 'package:kumaanime/features/nchat/widgets/space_controls.dart'
    show LiveSpace;
import 'package:kumaanime/core/messages/messageModels.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/nchat/chat_info/widgets/files/file_tile.dart';
import 'package:kumaanime/features/nchat/groups/space_media.dart';
import 'package:kumaanime/features/nchat/performance/performance.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

class NChatSharedMediaPage extends StatelessWidget {
  const NChatSharedMediaPage({
    super.key,
    required this.room,
    this.onJump,
    this.initialTab = SpaceMediaTab.visuals,
  });
  final Conversation room;
  final ValueChanged<String>? onJump;
  final SpaceMediaTab initialTab;

  @override
  Widget build(BuildContext context) => LiveSpace(
    key: ValueKey(room.id),
    initial: room,
    builder: (context, room) {
      final l = AppLocalizations.of(context);
      return Scaffold(
        backgroundColor: context.appColors.background,
        appBar: FluentAppBar(
          title: l.ncmTitle,
          subtitle: room.name,
          actions: [
            AppIconButton(
              icon: AppIcons.download04,
              tooltip: l.ncmDownloads,
              onPressed: () => showNChatDownloads(context, room),
            ),
          ],
        ),
        body: SafeArea(
          top: false,
          child: CustomScrollView(
            key: PageStorageKey(('nchat-media', room.id)),
            scrollCacheExtent: ScrollCacheExtent.pixels(
              switch (NChatPerformance.watch(context)) {
                NChatTier.lite => 64,
                NChatTier.balanced => 144,
                NChatTier.high => 250,
              },
            ),
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            slivers: [
              SpaceMedia(
                room: room,
                onJump: onJump,
                expanded: true,
                initialTab: initialTab,
              ),
            ],
          ),
        ),
      );
    },
  );
}
