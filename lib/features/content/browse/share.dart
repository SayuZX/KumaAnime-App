import 'package:kumaanime/core/messages/attachmentModels.dart';
import 'package:kumaanime/core/messages/chatService.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/nchat/settings/controllers/settings.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

import '../content.dart';
import 'presentation.dart';

Future<void> shareContent(BuildContext context, ContentItem item) async {
  final l = AppLocalizations.of(context);
  final chat = ChatService.instance;
  final owner = chat.uid;
  if (owner == null) {
    AppNotification.warning(l.cbChatLogin);
    return;
  }
  final room = await AppBottomSheet.show<String>(
    context,
    title: l.cbShare,
    scrollable: false,
    child: _RecipientPicker(owner: owner),
  );
  if (room == null || !context.mounted || chat.uid != owner) return;
  final end = AppNotification.loading(l.cbSending);
  try {
    final kind = switch (item.kind) {
      ContentKind.anime || ContentKind.donghua => NChatShareKind.anime,
      ContentKind.movie || ContentKind.series => NChatShareKind.film,
      _ => NChatShareKind.article,
    };
    await chat.sendShare(
      room,
      NChatShareData(
        kind: kind,
        refId: item.id,
        title: String.fromCharCodes(item.title.runes.take(500)),
        subtitle: l.label(item),
        poster: item.poster,
        source: 'novaContent',
        series: item.kind == ContentKind.series,
      ),
    );
  } on Exception {
    AppNotification.error(l.cbShareError);
    return;
  } finally {
    end();
  }
  if (!context.mounted || chat.uid != owner) return;
  AppNotification.success(l.cbSent);
}

typedef _Recipient = ({String id, String name, bool direct});

class _RecipientPicker extends StatefulWidget {
  const _RecipientPicker({required this.owner});
  final String owner;
  @override
  State<_RecipientPicker> createState() => _RecipientPickerState();
}

class _RecipientPickerState extends State<_RecipientPicker> {
  late final _rooms = _fetch();
  String _query = '';
  Future<List<_Recipient>> _fetch() async {
    final chat = ChatService.instance;
    final owner = widget.owner;
    final rooms = (await chat.fetchConversations()).where((room) {
      if (!room.canPost(owner) ||
          !const {
            'direct',
            'group',
            'community',
            'channel',
          }.contains(room.kind))
        return false;
      if (room.kind != 'direct') return true;
      final peer = room.otherParticipant(owner);
      return !chat.blocked.contains(peer) &&
          !chat.ignored.contains(peer) &&
          peer != owner;
    }).toList();
    if (chat.uid != owner) return const [];
    final cards = await chat.peerCards({
      for (final room in rooms)
        if (room.kind == 'direct') room.otherParticipant(owner),
    });
    if (chat.uid != owner) return const [];
    final targets = <_Recipient>[];
    for (final room in rooms) {
      final direct = room.kind == 'direct';
      final peer = direct ? room.otherParticipant(owner) : '';
      final name = [
        NChatSettings.instance.text('nickname', room: room.id),
        if (direct) ...[
          cards[peer]?['nickname'] ?? '',
          cards[peer]?['username'] ?? '',
        ],
        room.name,
        peer,
        room.id,
      ].firstWhere((s) => s.trim().isNotEmpty);
      targets.add((id: room.id, name: name, direct: direct));
    }
    return targets;
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        AppSearchField(
          hint: l.cbChatSearch,
          margin: EdgeInsets.zero,
          onChanged: (v) => setState(() => _query = v.trim().toLowerCase()),
        ),
        Flexible(
          child: FutureBuilder(
            future: _rooms,
            builder: (context, snapshot) {
              if (snapshot.hasError) return Text(l.cbShareError);
              if (!snapshot.hasData) return const LinearProgressIndicator();
              final rows = snapshot.requireData
                  .where((r) => r.name.toLowerCase().contains(_query))
                  .toList();
              if (rows.isEmpty)
                return Padding(
                  padding: AppSpacing.cardInsets,
                  child: Text(l.cbNoChats),
                );
              return ListView.builder(
                shrinkWrap: true,
                itemCount: rows.length,
                itemBuilder: (context, i) {
                  final room = rows[i];
                  return ListTile(
                    leading: AppIcon(
                      room.direct ? AppIcons.userCircle : AppIcons.userGroup,
                    ),
                    title: Text(room.name),
                    trailing: const AppIcon(AppIcons.sent),
                    onTap: () => Navigator.pop(context, room.id),
                  );
                },
              );
            },
          ),
        ),
      ],
    );
  }
}
