import 'package:kumaanime/core/messages/chatService.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/nchat/calls/pages/call_display.dart';
import 'package:kumaanime/features/nchat/calls/rooms/room_repository.dart';
import 'package:kumaanime/features/nchat/settings/security/protection.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatRoutes.dart';
import 'package:material_ui/material_ui.dart';

Future<List<String>?> pickRoomInvitees(
  BuildContext context, {
  required RoomRepository repository,
  required String conversationId,
  required int capacity,
  List<String> selected = const [],
  List<String> existing = const [],
  String? creatorId,
}) => NChatRoutes.push<List<String>>(
  context,
  NChatLockGate(
    child: _InvitePicker(repository, conversationId, capacity, selected, existing, creatorId ?? repository.owner),
  ),
);

class _InvitePicker extends StatefulWidget {
  const _InvitePicker(this.repository, this.conversationId, this.capacity, this.selected, this.existing, this.creatorId);
  final String creatorId;
  final RoomRepository repository;
  final String conversationId;
  final int capacity;
  final List<String> selected, existing;

  @override
  State<_InvitePicker> createState() => _InvitePickerState();
}

class _InvitePickerState extends State<_InvitePicker> {
  late final _selected = widget.selected.toSet();
  late final _existing = widget.existing.toSet();
  late Future<List<Map<String, String>>> _loading = _fetch();
  bool _ready = false;
  String _query = '';

  Future<List<Map<String, String>>> _fetch() async {
    final service = ChatService.instance;
    final owner = widget.repository.owner;
    final chat = await service.getConversation(widget.conversationId, throwOnError: true);
    if (chat == null || !widget.repository.active || !chat.canPost(owner)) {
      throw const FormatException('not_member');
    }
    final members = await service.memberInfos([
      for (final uid in chat.participants)
        if (uid != owner && uid != widget.creatorId && !service.blocked.contains(uid) && chat.canPost(uid)) uid,
    ], throwOnError: true);
    if (!mounted) return const [];
    setState(() {
      _selected.retainAll(members.map((member) => member['uid']!));
      _ready = true;
    });
    return members;
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final used = _selected.length + _existing.length;
    final capacity = widget.capacity;
    return Scaffold(
      backgroundColor: context.appColors.background,
      appBar: FluentAppBar(
        title: loc.grInvite,
        subtitle: '${loc.ntEntryAccess} · $used/$capacity',
      ),
      body: CallsBody(
        child: FutureBuilder(
          future: _loading,
          builder: (context, snapshot) {
            if (snapshot.hasError || !widget.repository.active) {
              return ListView(
                padding: AppSpacing.cardInsetsRoomy,
                children: [
                  Text(snapshot.error is FormatException || !widget.repository.active
                      ? loc.grNoAccess : loc.grOffline),
                  if (widget.repository.active)
                    AppButton.secondary(
                      label: loc.retry,
                      onPressed: () => setState(() => _loading = _fetch()),
                    ),
                ],
              );
            }
            final members = snapshot.data;
            if (members == null) return const Center(child: AppLoading());
            final results = _query.isEmpty ? members : members.where((member) =>
                '${member['nickname']} ${member['username']}'.toLowerCase().contains(_query)).toList();
            return CustomScrollView(
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              slivers: [
                SliverToBoxAdapter(
                  child: AppSearchField(
                    hint: loc.ncSearchMembers,
                    onChanged: (value) => setState(() => _query = value.trim().toLowerCase()),
                  ),
                ),
                if (used >= capacity || results.isEmpty)
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: AppSpacing.cardInsets,
                      child: Text(used > capacity ? loc.ntEntryOver :
                          results.isEmpty ? loc.ncNoResults : loc.ntEntryFull),
                    ),
                  ),
                SliverList.builder(
                  itemCount: results.length,
                  itemBuilder: (context, index) {
                    final item = results[index];
                    final uid = item['uid']!;
                    final name = item['nickname']!;
                    final handle = item['username'] ?? '';
                    final fixed = _existing.contains(uid);
                    final selected = _selected.contains(uid);
                    return CheckboxListTile(
                      key: ValueKey(uid),
                      title: Text(name),
                      subtitle: handle.isEmpty ? null : Text('@$handle'),
                      secondary: FluentAvatar(
                        avatar: item['avatar'] ?? '',
                        name: name,
                        userId: uid,
                        inChat: true,
                        size: 40,
                      ),
                      value: fixed || selected,
                      onChanged: fixed || (!selected && used >= capacity)
                          ? null
                          : (value) => setState(() {
                              if (value == true) {
                                _selected.add(uid);
                              } else {
                                _selected.remove(uid);
                              }
                            }),
                    );
                  },
                ),
              ],
            );
          },
        ),
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: AppSpacing.cardInsets,
          child: AppButton.primary(
            label: loc.ncSave,
            expand: true,
            onPressed: !_ready || used > capacity || !widget.repository.active ? null :
                () => Navigator.pop(context, _selected.toList()),
          ),
        ),
      ),
    );
  }
}
