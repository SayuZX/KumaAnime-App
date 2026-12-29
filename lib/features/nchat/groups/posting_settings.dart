import 'package:kumaanime/core/messages/chatService.dart';
import 'package:kumaanime/core/messages/messageModels.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/nchat/widgets/space_controls.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

String spaceDuration(AppLocalizations loc, int seconds) => switch (seconds) {
  0 => loc.nciOff,
  3600 => loc.nciHour,
  86400 => loc.nciDay,
  604800 => loc.nciWeek,
  2592000 => loc.nciMonth,
  _ => seconds >= 60 ? loc.nciMinutes(seconds ~/ 60) : loc.nciSeconds(seconds),
};

class NChatPermissionTile<T extends Object> extends StatelessWidget {
  const NChatPermissionTile({
    super.key,
    required this.room,
    required this.title,
    required this.field,
    required this.icon,
    required this.options,
    required this.selected,
  });
  final Conversation room;
  final String title, field;
  final Object icon;
  final Map<T, String> options;
  final T selected;

  Future<void> _choose(BuildContext context) async {
    final uid = ChatService.instance.uid;
    final value = await AppBottomSheet.choose<T>(
      context,
      title: title,
      choices: options,
      selected: selected,
    );
    if (!context.mounted ||
        value == null ||
        value == selected ||
        uid != ChatService.instance.uid)
      return;
    await applySpaceAction(context, room, 'posting', data: {field: value});
  }

  @override
  Widget build(BuildContext context) => FluentNavTile(
    icon: icon,
    title: title,
    description: options[selected],
    onTap: () => _choose(context),
  );
}

class PostingSettings extends StatelessWidget {
  const PostingSettings({super.key, required this.room});
  final Conversation room;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final me = ChatService.instance.uid ?? '';
    if (room.isDiscussion ||
        room.isClanChat ||
        !room.isAdmin(me) ||
        room.isRestricted(me)) {
      return const SizedBox.shrink();
    }
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        NChatPermissionTile<String>(
          room: room,
          title: loc.nciWhoPosts,
          field: 'postingPolicy',
          icon: AppIcons.shieldUser,
          selected: room.postingPolicy,
          options: {
            'members': room.kind == 'channel'
                ? loc.nciPublishers
                : loc.nciEveryone,
            'moderators': loc.nciModsUp,
            'admins': loc.nciAdminsUp,
          },
        ),
        if (room.postingPolicy == 'members')
          NChatPermissionTile<int>(
            room: room,
            title: loc.nciSlow,
            field: 'slowModeSeconds',
            icon: AppIcons.clock01,
            selected: room.slowModeSeconds,
            options: {
              for (final interval in [0, 5, 10, 30, 60, 300, 900, 3600])
                interval: spaceDuration(loc, interval),
            },
          ),
      ],
    );
  }
}
