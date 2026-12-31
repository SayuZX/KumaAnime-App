import 'dart:async';

import 'package:kumaanime/core/design_system/design_system.dart';
import 'package:kumaanime/core/messages/chatService.dart';
import 'package:kumaanime/core/messages/messageModels.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/nchat/calls/pages/call_display.dart';
import 'package:kumaanime/features/nchat/calls/session/call_session_manager.dart';
import 'package:kumaanime/features/nchat/settings/controllers/settings.dart';
import 'package:kumaanime/features/nchat/settings/security/protection.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatRoutes.dart';
import 'package:material_ui/material_ui.dart';

import 'room_directory.dart';
import 'room_repository.dart';

abstract final class CallRooms {
  static bool isLink(Uri uri) => RoomLink.parse(uri) != null;

  static Future<void> openLink(BuildContext context, Uri uri) async {
    final id = RoomLink.parse(uri);
    if (id == null) {
      AppNotification.warning(AppLocalizations.of(context).ncInviteInvalid);
      return;
    }
    await open(context, roomId: id);
  }

  static Future<void> open(
    BuildContext context, {
    String? conversationId,
    String? roomId,
    WatchSeed? watchSeed,
  }) async {
    final uid = ChatService.instance.uid;
    if (uid == null) {
      AppNotification.warning(AppLocalizations.of(context).grNoAccess);
      return;
    }
    final active = CallSessionManager.instance.current;
    if (watchSeed != null &&
        conversationId == null &&
        roomId == null &&
        active != null &&
        active.minimized &&
        active.watchPage != null) {
      active.restore(Navigator.of(context), watchSeed: watchSeed);
      return;
    }
    final repository = RoomRepository(uid, watchSeed: watchSeed);
    await NChatRoutes.push<void>(
      context,
      NChatLockGate(
        child: conversationId == null && roomId == null
            ? _ChooseSpace(repository)
            : RoomDirectoryPage(
                repository: repository,
                conversationId: conversationId,
                roomId: roomId,
              ),
      ),
    );
  }
}

class _ChooseSpace extends StatefulWidget {
  const _ChooseSpace(this.repository);
  final RoomRepository repository;

  @override
  State<_ChooseSpace> createState() => _ChooseSpaceState();
}

class _ChooseSpaceState extends State<_ChooseSpace> {
  final _settings = NChatSettings.instance;
  late Stream<List<Conversation>> _rooms = ChatService.instance
      .watchConversations();
  String _query = '';

  Future<void> _link() async {
    final loc = AppLocalizations.of(context);
    final raw = await AppDialog.input(
      context,
      title: loc.grJoinLink,
      hint: loc.grLink,
      confirmLabel: loc.ncOpen,
    );
    if (raw == null || !mounted || !widget.repository.active) return;
    final uri = Uri.tryParse(raw.trim());
    final id = uri == null ? null : RoomLink.parse(uri);
    if (id == null) {
      AppNotification.warning(loc.ncInviteInvalid);
      return;
    }
    await CallRooms.open(
      context,
      roomId: id,
      watchSeed: widget.repository.watchSeed,
    );
  }

  String _title(Conversation chat) {
    final alias = _settings.text('nickname', room: chat.id).trim();
    return alias.isNotEmpty ? alias : chat.name;
  }

  Widget _results(
    BuildContext context,
    AsyncSnapshot<List<Conversation>> snapshot,
  ) {
    final loc = AppLocalizations.of(context);
    final colors = context.appColors;
    if (snapshot.hasError) {
      return SliverToBoxAdapter(
        child: AppButton.secondary(
          icon: AppIcons.refresh,
          label: loc.retry,
          onPressed: () => setState(
            () => _rooms = ChatService.instance.watchConversations(),
          ),
        ),
      );
    }
    if (!snapshot.hasData)
      return const SliverToBoxAdapter(child: Center(child: AppLoading()));
    if (!widget.repository.active)
      return SliverToBoxAdapter(child: Center(child: Text(loc.grNoAccess)));
    final favorite = _settings.list('favorites').toSet();
    final pinned = <Conversation>[], rest = <Conversation>[];
    for (final chat in snapshot.data!) {
      if (chat.isDiscussion ||
          !const {'community', 'group'}.contains(chat.kind) ||
          !chat.canPost(widget.repository.owner))
        continue;
      if (_query.isNotEmpty &&
          !chat.name.toLowerCase().contains(_query) &&
          !_title(chat).toLowerCase().contains(_query)) {
        continue;
      }
      (favorite.contains(chat.id) ? pinned : rest).add(chat);
    }
    final rooms = pinned..addAll(rest);
    if (rooms.isEmpty) {
      return SliverToBoxAdapter(
        child: Padding(
          padding: AppSpacing.cardInsetsRoomy,
          child: Text(
            _query.isEmpty ? loc.grNoSpaces : loc.ncNoResults,
            style: colors.typography.bodySub,
          ),
        ),
      );
    }
    return SliverList.builder(
      itemCount: rooms.length,
      itemBuilder: (context, index) {
        final room = rooms[index];
        final name = _title(room);
        return ListTile(
          leading: FluentAvatar(avatar: room.avatar, name: name, size: 42),
          title: Text(
            name,
            style: colors.typography.bodyStrong,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
          subtitle: Text(
            room.isClanChat
                ? loc.ncClan
                : room.kind == 'community'
                ? loc.ncKindCommunity
                : loc.ncKindGroup,
          ),
          trailing: const AppIcon(AppIcons.headphones),
          onTap: () => CallRooms.open(
            context,
            conversationId: room.id,
            watchSeed: widget.repository.watchSeed,
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final colors = context.appColors;
    return Scaffold(
      appBar: FluentAppBar(
        title: widget.repository.watchSeed == null ? loc.ntEntryTitle : loc.ntEntryWatch,
      ),
      backgroundColor: colors.background,
      body: CallsBody(
        child: CustomScrollView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          slivers: [
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
                child: NovaChatCard(
                  padding: EdgeInsets.zero,
                  child: ListTile(
                    leading: AppIcon(AppIcons.link01, color: colors.accent),
                    title: Text(
                      loc.grJoinLink,
                      style: colors.typography.bodyStrong,
                    ),
                    onTap: _link,
                  ),
                ),
              ),
            ),
            SliverToBoxAdapter(child: CallSection(loc.grChoose)),
            SliverToBoxAdapter(
              child: AppSearchField(
                hint: loc.grSearch,
                compact: true,
                margin: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.lg,
                  vertical: AppSpacing.sm,
                ),
                onChanged: (value) =>
                    setState(() => _query = value.trim().toLowerCase()),
              ),
            ),
            StreamBuilder<List<Conversation>>(
              stream: _rooms,
              builder: _results,
            ),
          ],
        ),
      ),
    );
  }
}
