import 'package:kumaanime/core/database/nova_store.dart';
import 'package:intl/intl.dart';
import 'package:kumaanime/core/messages/chatService.dart';
import 'package:kumaanime/core/messages/messageModels.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/nchat/groups/posting_settings.dart';
import 'package:kumaanime/features/nchat/members/space_members.dart';
import 'package:kumaanime/features/nchat/widgets/space_controls.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/messages/androidUserProfileSheet.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatRoutes.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatSettingsKit.dart';
import 'package:material_ui/material_ui.dart';

enum _Collection { activity, requests, bans }

String _title(BuildContext context, _Collection type) {
  final loc = AppLocalizations.of(context);
  return switch (type) {
    _Collection.requests => loc.nciRequests,
    _Collection.bans => loc.nciBans,
    _Collection.activity => loc.nciHistory,
  };
}

class SpaceModerationRows extends StatelessWidget {
  const SpaceModerationRows({super.key, required this.room});
  final Conversation room;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      if (room.permits(ChatService.instance.uid ?? '', 'moderate') &&
          !room.isRestricted(ChatService.instance.uid ?? ''))
        for (final type in [_Collection.requests, _Collection.bans])
          NChatSettingsRow(
            label: _title(context, type),
            icon: type == _Collection.requests
                ? AppIcons.userCheck01
                : AppIcons.userBlock01,
            trailing: type == _Collection.requests
                ? _PendingRequests(roomId: room.id)
                : null,
            onTap: () => NChatRoutes.push<void>(
              context,
              LiveSpace(
                initial: room,
                builder: (_, current) =>
                    _Activity(roomId: room.id, type: type, room: current),
              ),
            ),
          ),
      NChatSettingsRow(
        icon: AppIcons.workHistory,
        label: _title(context, _Collection.activity),
        onTap: () =>
            NChatRoutes.push<void>(context, SpaceActivityPage(roomId: room.id)),
      ),
    ],
  );
}

class _PendingRequests extends StatefulWidget {
  const _PendingRequests({required this.roomId});
  final String roomId;

  @override
  State<_PendingRequests> createState() => _PendingRequestsState();
}

class _PendingRequestsState extends State<_PendingRequests> {
  late final _pending = NovaStore.instance
      .collection('chats')
      .doc(widget.roomId)
      .collection('requests')
      .limit(10)
      .snapshots()
      .map((snapshot) => snapshot.size)
      .distinct();

  @override
  Widget build(BuildContext context) => StreamBuilder<int>(
    stream: _pending,
    builder: (context, snapshot) {
      final count = snapshot.data ?? 0;
      if (count == 0)
        return AppIcon(
          NovaIcons.chevronRight,
          size: AppIconSize.sm,
          color: context.appColors.textSub,
        );
      return Semantics(
        liveRegion: true,
        child: FluentBadge(label: count < 10 ? '$count' : '9+'),
      );
    },
  );
}

class SpaceActivityPage extends StatelessWidget {
  const SpaceActivityPage({super.key, required this.roomId});
  final String roomId;

  @override
  Widget build(BuildContext context) =>
      _Activity(roomId: roomId, type: _Collection.activity);
}

class _Activity extends StatefulWidget {
  const _Activity({required this.roomId, required this.type, this.room});
  final String roomId;
  final _Collection type;
  final Conversation? room;

  @override
  State<_Activity> createState() => _ActivityState();
}

class _ActivityState extends State<_Activity> {
  static const _size = 30;
  int _limit = _size;
  bool _moderation = false;
  final _busy = <String>{};
  final _cards = <String, Map<String, String>>{};
  final _me = ChatService.instance.uid;
  late Stream<NovaPage> _stream = _watch();
  bool get _log => widget.type == _Collection.activity;

  Stream<NovaPage> _watch() {
    final query = NovaStore.instance
        .collection('chats')
        .doc(widget.roomId)
        .collection(widget.type.name)
        .orderBy('createdAt', descending: true)
        .limit(_limit);
    return query.snapshots().asyncMap((snapshot) async {
      final ids = <String>{};
      for (final doc in snapshot.docs) {
        final data = doc.data();
        if (!_log) {
          ids.add(doc.id);
        } else {
          ids.add(data['actor'] as String? ?? '');
          if (!(data['action'] as String? ?? '').startsWith('board.'))
            ids.add(data['target'] as String? ?? '');
        }
      }
      ids.remove('');
      ids.removeAll(_cards.keys);
      if (ids.isNotEmpty) {
        final members = await ChatService.instance.memberInfos(ids.toList());
        if (mounted && _me == ChatService.instance.uid) {
          for (final member in members) {
            _cards[member['uid']!] = member;
          }
        }
      }
      return snapshot;
    });
  }

  Future<void> _review(String uid, {bool? accept}) async {
    if (!_busy.add(uid)) return;
    setState(() {});
    try {
      if (accept == null) {
        final yes = await AppDialog.confirm(
          context,
          title: context.spaceText('Unban member?', 'Buka blokir anggota?'),
          body: _cards[uid]?['nickname'] ?? uid,
          confirmLabel: context.spaceText('Unban', 'Buka blokir'),
        );
        if (!mounted || !yes) return;
      }
      await applySpaceAction(
        context,
        widget.room!,
        accept == null ? 'unban' : 'review',
        data: {'target': uid, if (accept != null) 'accept': accept},
      );
    } finally {
      if (mounted) setState(() => _busy.remove(uid));
    }
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final access =
        _me != null &&
        _me == ChatService.instance.uid &&
        (_log ||
            widget.room!.permits(_me, 'moderate') &&
                !widget.room!.isRestricted(_me));
    return Scaffold(
      backgroundColor: context.appColors.background,
      appBar: NChatSettingsBar(
        title: _title(context, widget.type),
        showSave: false,
      ),
      body: SpaceBody(
        child: !access
            ? Center(child: Text(loc.ncActionFailed))
            : Column(
                children: [
                  if (_log)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: FluentSegmented<bool>(
                        values: const [false, true],
                        selected: _moderation,
                        pill: true,
                        labelOf: (moderation) =>
                            moderation ? loc.nciModeration : loc.msgFilterAll,
                        onChanged: (value) =>
                            setState(() => _moderation = value),
                      ),
                    ),
                  Expanded(
                    child: StreamBuilder<NovaPage>(
                      stream: _stream,
                      builder: (context, snapshot) {
                        if (snapshot.hasError)
                          return Center(
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(loc.ncActionFailed),
                                AppButton.text(
                                  label: loc.retry,
                                  onPressed: () =>
                                      setState(() => _stream = _watch()),
                                ),
                              ],
                            ),
                          );
                        final docs = snapshot.data?.docs;
                        if (docs == null)
                          return const Center(child: AppLoading());
                        final more = docs.length == _limit;
                        final rows = _moderation
                            ? docs
                                  .where(
                                    (doc) => _moderationActions.contains(
                                      doc.data()['action'],
                                    ),
                                  )
                                  .toList()
                            : docs;
                        final format = DateFormat.yMMMd(loc.localeName)
                            .add_Hm();
                        return ListView.builder(
                          padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                          itemCount: rows.length + 1,
                          itemBuilder: (context, index) {
                            if (index == rows.length)
                              return Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  if (rows.isEmpty)
                                    Padding(
                                      padding: const EdgeInsets.symmetric(
                                        vertical: 24,
                                      ),
                                      child: Text(
                                        more
                                            ? context.spaceText(
                                                'No matches on this page.',
                                                'Tidak ada hasil di halaman ini.',
                                              )
                                            : switch (widget.type) {
                                                _Collection.activity =>
                                                  context.spaceText(
                                                    'No activity yet',
                                                    'Belum ada aktivitas',
                                                  ),
                                                _Collection.requests =>
                                                  context.spaceText(
                                                    'No pending requests',
                                                    'Tidak ada permintaan tertunda',
                                                  ),
                                                _Collection.bans =>
                                                  context.spaceText(
                                                    'No banned members',
                                                    'Tidak ada anggota diblokir',
                                                  ),
                                              },
                                        style: NChatText.helper,
                                        textAlign: TextAlign.center,
                                      ),
                                    ),
                                  if (snapshot.connectionState ==
                                      ConnectionState.waiting)
                                    const AppLoading()
                                  else if (more)
                                    AppButton.text(
                                      label: loc.loadMore,
                                      onPressed: () => setState(() {
                                        _limit += _size;
                                        _stream = _watch();
                                      }),
                                    ),
                                ],
                              );
                            final doc = rows[index];
                            final data = doc.data();
                            final date = (data['createdAt'] as Timestamp?)
                                ?.toDate();
                            final stamp = date == null
                                ? ''
                                : format.format(date);
                            final id = _log
                                ? data['actor'] as String? ?? ''
                                : doc.id;
                            final card = _cards[id] ?? {'uid': id};
                            void profile() => AndroidUserProfileSheet.show(
                              context,
                              peerUid: id,
                              peerInfo: card,
                            );
                            if (_log) {
                              final action = data['action'] as String? ?? '';
                              final target = data['target'] as String? ?? '';
                              final detail = data['detail'] as String? ?? '';
                              final description = [
                                _label(context, action),
                                if (target.isNotEmpty &&
                                    id != target &&
                                    !action.startsWith('board.'))
                                  _cards[target]?['nickname'] ?? target,
                                if (detail.isNotEmpty)
                                  if (action == 'mute' || action == 'disappear')
                                    spaceDuration(
                                      loc,
                                      int.tryParse(detail) ?? 0,
                                    )
                                  else
                                    detail,
                              ].join(' · ');
                              return NChatMemberTile(
                                member: card,
                                details: '$description\n$stamp',
                                onTap: profile,
                              );
                            }
                            final request = widget.type == _Collection.requests;
                            final outdated =
                                request &&
                                ((data['rules'] ?? '') != widget.room!.rules ||
                                    (data['visibility'] ?? 'private') !=
                                        widget.room!.visibility);
                            return Padding(
                              padding: const EdgeInsets.only(bottom: 12),
                              child: NChatSettingsGroup(
                                children: [
                                  NChatMemberTile(
                                    member: card,
                                    details: [
                                      if (card['nickname'] != null) id,
                                      stamp,
                                      if (outdated)
                                        context.spaceText(
                                          'Rules or access changed. A new request is required.',
                                          'Aturan atau akses berubah. Perlu permintaan baru.',
                                        ),
                                    ].join('\n'),
                                    onTap: profile,
                                  ),
                                  Padding(
                                    padding: const EdgeInsets.all(8),
                                    child: _busy.contains(id)
                                        ? const Center(child: AppLoading())
                                        : Wrap(
                                            alignment: WrapAlignment.end,
                                            spacing: 8,
                                            runSpacing: 8,
                                            children: [
                                              if (request) ...[
                                                AppButton.subtleDanger(
                                                  label: loc.clanReject,
                                                  onPressed: () => _review(
                                                    id,
                                                    accept: false,
                                                  ),
                                                ),
                                                if (!outdated)
                                                  AppButton.primary(
                                                    label: loc.clanAccept,
                                                    onPressed: () => _review(
                                                      id,
                                                      accept: true,
                                                    ),
                                                  ),
                                              ] else
                                                AppButton.secondary(
                                                  label: context.spaceText(
                                                    'Unban',
                                                    'Buka blokir',
                                                  ),
                                                  onPressed: () => _review(id),
                                                ),
                                            ],
                                          ),
                                  ),
                                ],
                              ),
                            );
                          },
                        );
                      },
                    ),
                  ),
                ],
              ),
      ),
    );
  }
}

const _moderationActions = {
  'add',
  'posting',
  'disappear',
  'approve',
  'reject',
  'role',
  'customRole',
  'assign',
  'transfer',
  'tag',
  'kick',
  'mute',
  'unmute',
  'ban',
  'unban',
  'rotate',
  'removeMessage',
  'pin',
  'unpin',
  'unpinAll',
  'clan.kick',
  'clan.role',
  'clan.transfer',
  'board.filter',
  'board.remove',
  'board.lock',
  'board.unlock',
  'board.pin',
  'board.unpin',
  'board.close',
};

String _label(BuildContext context, String action) {
  final tr = context.spaceText;
  return switch (action) {
    'add' => AppLocalizations.of(context).nciAdded,
    'posting' => AppLocalizations.of(context).nciPermissionsChanged,
    'disappear' => AppLocalizations.of(context).nciDisappear,
    'create' => tr('Created the room', 'Membuat ruang'),
    'update' ||
    'clan.update' => tr('Updated settings', 'Memperbarui pengaturan'),
    'join' || 'clan.join' => tr('Joined', 'Bergabung'),
    'leave' || 'clan.leave' => tr('Left', 'Keluar'),
    'invite' => tr('Invited', 'Mengundang'),
    'approve' => tr('Approved', 'Menyetujui'),
    'reject' => tr('Declined', 'Menolak'),
    'role' || 'clan.role' => tr('Changed role', 'Mengubah peran'),
    'customRole' => tr('Updated custom roles', 'Mengubah peran khusus'),
    'assign' => tr('Changed custom role', 'Mengganti peran khusus'),
    'tag' => tr('Changed tag', 'Mengubah tag'),
    'transfer' ||
    'clan.transfer' => tr('Transferred ownership', 'Mengalihkan kepemilikan'),
    'rotate' => tr('Replaced invite link', 'Mengganti tautan undangan'),
    'kick' || 'clan.kick' => tr('Removed member', 'Mengeluarkan anggota'),
    'mute' => tr('Muted member', 'Membisukan anggota'),
    'unmute' => tr('Allowed posting', 'Mengizinkan mengirim pesan'),
    'ban' => tr('Banned member', 'Memblokir anggota'),
    'unban' => tr('Unbanned member', 'Membuka blokir anggota'),
    'removeMessage' => tr('Removed a message', 'Menghapus pesan'),
    'pin' => tr('Pinned a message', 'Menyematkan pesan'),
    'unpin' => tr('Unpinned a message', 'Melepas sematan pesan'),
    'unpinAll' => tr('Cleared all pins', 'Melepas semua sematan'),
    'guild.donate' => tr('Donated supplies', 'Menyumbang bahan'),
    'guild.build' => tr('Upgraded clan hall', 'Meningkatkan balai klan'),
    'board.filter' => tr('Automatic filter', 'Filter otomatis'),
    'board.category.create' => tr('Created category', 'Membuat kategori'),
    'board.category.edit' => tr('Edited category', 'Mengedit kategori'),
    'board.category.delete' => tr('Deleted category', 'Menghapus kategori'),
    'board.channel.create' => tr('Created channel', 'Membuat kanal'),
    'board.channel.edit' => tr('Edited channel', 'Mengedit kanal'),
    'board.channel.delete' => tr('Deleted channel', 'Menghapus kanal'),
    'board.announcement' => tr('Posted announcement', 'Menerbitkan pengumuman'),
    'board.event' => tr('Scheduled event', 'Menjadwalkan acara'),
    'board.watch' => tr('Scheduled watch party', 'Menjadwalkan nonton bersama'),
    'board.listen' => tr(
      'Scheduled listening party',
      'Menjadwalkan dengar bersama',
    ),
    'board.remove' => tr('Removed content', 'Menghapus konten'),
    'board.lock' => tr('Locked discussion', 'Mengunci diskusi'),
    'board.unlock' => tr('Unlocked discussion', 'Membuka kunci diskusi'),
    'board.pin' => tr('Pinned post', 'Menyematkan postingan'),
    'board.unpin' => tr('Unpinned post', 'Melepas sematan'),
    'board.close' => tr('Closed discussion', 'Menutup diskusi'),
    _ => action,
  };
}
