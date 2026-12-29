import 'package:kumaanime/core/database/nova_store.dart';
import 'package:kumaanime/core/monetization/novaFunctions.dart'
    show NovaMemberException;
import 'package:kumaanime/core/messages/chatService.dart';
import 'package:kumaanime/core/messages/messageModels.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/nchat/repositories/invitation_repository.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/messages/chatDiscussion.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatInbox.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatTokens.dart';
import 'package:kumaanime/ui/android/states/androidStateView.dart';
import 'package:material_ui/material_ui.dart';

String invitationTitle(AppLocalizations loc) =>
    loc.localeName == 'id' ? 'Undangan' : 'Invitations';

class InviteInboxButton extends StatefulWidget {
  const InviteInboxButton({
    super.key,
    required this.uid,
    required this.active,
    required this.onTap,
  });
  final String uid;
  final bool active;
  final VoidCallback onTap;

  @override
  State<InviteInboxButton> createState() => _InviteInboxButtonState();
}

class _InviteInboxButtonState extends State<InviteInboxButton> {
  late final _watch = InvitationRepository(widget.uid).watch(1);

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final label = invitationTitle(loc);
    return StreamBuilder(
      stream: widget.active ? _watch : null,
      builder: (_, snapshot) {
        final pending = snapshot.data?.isNotEmpty ?? false;
        return Stack(
          children: [
            AppIconButton(
              icon: AppIcons.inbox,
              tooltip: pending ? '$label · ${loc.msgFilterUnread}' : label,
              onPressed: widget.onTap,
            ),
            if (pending)
              PositionedDirectional(
                end: 8,
                top: 8,
                child: IgnorePointer(
                  child: Container(
                    width: 10,
                    height: 10,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: context.appColors.accent,
                      border: Border.all(
                        color: context.appColors.background,
                        width: 1.5,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

class InviteInbox extends StatefulWidget {
  const InviteInbox({super.key, required this.uid});
  final String uid;

  @override
  State<InviteInbox> createState() => _InviteInboxState();
}

class _InviteInboxState extends State<InviteInbox> with WidgetsBindingObserver {
  static const _page = 20;
  late final _repo = InvitationRepository(widget.uid);
  int _limit = _page;
  bool _foreground = true;
  late Stream<List<NovaRow>> _watch = _repo.watch(_limit);
  String? _busy;
  bool get _current => mounted && ChatService.instance.uid == widget.uid;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final live = state == AppLifecycleState.resumed;
    if (live != _foreground) setState(() => _foreground = live);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  Future<void> _changeLimit({bool more = false}) async {
    setState(() {
      if (more) _limit += _page;
      _watch = _repo.watch(_limit);
    });
  }

  Future<void> _respond(String id, {String? token}) async {
    if (!_current || _busy != null) return;
    final loc = AppLocalizations.of(context);
    setState(() => _busy = id);
    try {
      if (token == null) {
        await _repo.decline(id);
        return;
      }
      final room = await _repo.resolve('private/$token');
      if (!_current || ModalRoute.isCurrentOf(context) == false) return;
      if (room == null || room.id != id) {
        AppNotification.warning(loc.ncInviteInvalid);
        return;
      }
      await openChatInvite(context, room);
    } on Exception catch (error) {
      if (_current)
        AppNotification.error(
          novaErrorText(loc, error, fallback: loc.ncInviteInvalid),
        );
    } finally {
      if (mounted) setState(() => _busy = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final live =
        _foreground && TickerMode.valuesOf(context).enabled && _current;
    return Scaffold(
      backgroundColor: context.appColors.background,
      appBar: FluentAppBar(title: invitationTitle(loc)),
      body: SafeArea(
        top: false,
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 700),
            child: StreamBuilder(
              stream: live ? _watch : null,
              builder: (context, snapshot) {
                if (!_current) return const SizedBox.shrink();
                final entries = snapshot.data ?? const [];
                final waiting =
                    snapshot.connectionState == ConnectionState.waiting;
                return CustomScrollView(
                  slivers: [
                    SliverToBoxAdapter(
                      child: InviteLinkAction(uid: widget.uid),
                    ),
                    if (snapshot.hasError)
                      SliverToBoxAdapter(
                        child: AndroidStateView.error(
                          compact: true,
                          onAction: _changeLimit,
                        ),
                      )
                    else if (entries.isEmpty && !waiting)
                      SliverToBoxAdapter(
                        child: AndroidStateView(
                          kind: AndroidStateKind.empty,
                          compact: true,
                          title: loc.localeName == 'id'
                              ? 'Belum ada undangan'
                              : 'No invitations yet',
                        ),
                      ),
                    SliverList.builder(
                      itemCount: entries.length,
                      itemBuilder: (_, index) {
                        final doc = entries[index];
                        final data = doc.data();
                        final name = data['name'] as String? ?? '';
                        final kind = switch (data['kind']) {
                          'community' => loc.ncKindCommunity,
                          'channel' => loc.ncKindChannel,
                          _ => loc.ncKindGroup,
                        };
                        return FluentTile(
                          key: ValueKey(doc.id),
                          leading: FluentAvatar(
                            avatar: data['avatar'] as String? ?? '',
                            name: name,
                            size: 40,
                          ),
                          title: name,
                          description: kind,
                          onTap: _busy != null
                              ? null
                              : () => _respond(
                                  doc.id,
                                  token: data['token'] as String? ?? '',
                                ),
                          trailing: _busy == doc.id
                              ? const AppLoading(size: 18)
                              : AppIconButton(
                                  icon: AppIcons.cancel01,
                                  tooltip: loc.ncCallDecline,
                                  onPressed: _busy != null
                                      ? null
                                      : () => _respond(doc.id),
                                ),
                        );
                      },
                    ),
                    if (waiting)
                      const SliverToBoxAdapter(
                        child: NChatInboxSkeleton(rows: 2),
                      )
                    else if (entries.length == _limit)
                      SliverToBoxAdapter(
                        child: AppButton.subtle(
                          label: loc.loadMore,
                          onPressed: () => _changeLimit(more: true),
                        ),
                      ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

class InviteLinkAction extends StatefulWidget {
  const InviteLinkAction({super.key, required this.uid, this.value = ''});
  final String uid;
  final String value;

  @override
  State<InviteLinkAction> createState() => _InviteLinkActionState();
}

class _InviteLinkActionState extends State<InviteLinkAction> {
  bool _busy = false;

  Future<void> _open() async {
    if (_busy || ChatService.instance.uid != widget.uid) return;
    final owner = widget.uid;
    final loc = AppLocalizations.of(context);
    final value = widget.value;
    setState(() => _busy = true);
    try {
      final raw = value.isEmpty
          ? await AppBottomSheet.show<String>(
              context,
              title: loc.ncInviteLinkLabel,
              child: const _LinkInput(),
            )
          : value;
      if (raw == null || !mounted || owner != ChatService.instance.uid) return;
      final room = await InvitationRepository(owner).resolve(raw);
      if (!mounted ||
          owner != ChatService.instance.uid ||
          value != widget.value ||
          ModalRoute.isCurrentOf(context) == false)
        return;
      if (room == null) {
        AppNotification.warning(loc.ncInviteInvalid);
        return;
      }
      await openChatInvite(context, room);
    } on Exception catch (error) {
      if (mounted && owner == ChatService.instance.uid)
        AppNotification.error(
          novaErrorText(loc, error, fallback: loc.ncInviteInvalid),
        );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    return FluentTile(
      icon: AppIcons.link01,
      title: widget.value.isNotEmpty
          ? '${loc.ncOpen} · ${loc.ncInviteLinkLabel}'
          : loc.localeName == 'id'
          ? 'Tempel tautan atau kode undangan'
          : 'Paste an invite link or code',
      trailing: _busy ? const AppLoading(size: 18) : null,
      onTap: _busy ? null : _open,
    );
  }
}

class _LinkInput extends StatefulWidget {
  const _LinkInput();
  @override
  State<_LinkInput> createState() => _LinkInputState();
}

class _LinkInputState extends State<_LinkInput> {
  String _raw = '';
  void _submit() {
    if (_raw.isNotEmpty) Navigator.of(context).pop(_raw);
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        AppTextField(
          autofocus: true,
          keyboardType: TextInputType.url,
          maxLength: 512,
          hint: loc.localeName == 'id'
              ? 'Tautan atau kode undangan'
              : 'Invite link or code',
          onChanged: (value) => setState(() => _raw = value.trim()),
          onSubmitted: (_) => _submit(),
        ),
        const SizedBox(height: AppSpacing.md),
        AppButton.primary(
          expand: true,
          label: loc.ncOpen,
          onPressed: _raw.isEmpty ? null : _submit,
        ),
      ],
    );
  }
}

class InvitationPreview extends StatefulWidget {
  const InvitationPreview({super.key, required this.uid, required this.room});
  final String uid;
  final Conversation room;

  @override
  State<InvitationPreview> createState() => _InvitationPreviewState();
}

class _InvitationPreviewState extends State<InvitationPreview> {
  late final _repo = InvitationRepository(widget.uid);
  bool _agreed = false;
  bool _busy = false;
  bool _pending = false;
  bool _failed = false;
  bool get _approval =>
      widget.room.verification ||
      (widget.room.visibility == 'private' && !widget.room.targeted);

  @override
  void initState() {
    super.initState();
    if (_approval) _check();
  }

  Future<void> _check() async {
    setState(() {
      _busy = true;
      _failed = false;
    });
    try {
      _pending = await _repo.pending(widget.room);
    } on Exception {
      _failed = true;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _join() async {
    if (_busy || _pending || widget.uid != ChatService.instance.uid) return;
    final loc = AppLocalizations.of(context);
    setState(() => _busy = true);
    try {
      final joined = await _repo.join(widget.room);
      if (!mounted || ModalRoute.isCurrentOf(context) == false) return;
      Navigator.of(context).pop(joined);
      if (!joined && widget.uid == ChatService.instance.uid)
        AppNotification.success(loc.clanRequestSent);
    } on NovaMemberException catch (error) {
      if (!mounted ||
          widget.uid != ChatService.instance.uid ||
          ModalRoute.isCurrentOf(context) == false)
        return;
      if (error.code == 'failed-precondition') {
        Navigator.of(context).pop();
        AppNotification.warning(
          loc.localeName == 'id'
              ? 'Pengaturan berubah. Buka kembali undangan.'
              : 'Settings changed. Reopen the invitation.',
        );
      } else {
        AppNotification.error(
          error.code == 'permission-denied'
              ? loc.ncChatNotAllowed
              : novaErrorText(loc, error, fallback: loc.ncInviteInvalid),
        );
      }
    } on Exception catch (error) {
      if (mounted && widget.uid == ChatService.instance.uid)
        AppNotification.error(
          novaErrorText(loc, error, fallback: loc.ncInviteInvalid),
        );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final room = widget.room;
    final loc = AppLocalizations.of(context);
    final id = loc.localeName == 'id';
    final palette = context.appColors;
    final text = palette.typography;
    final tint = room.theme.length == 6
        ? int.tryParse(room.theme, radix: 16)
        : null;
    final showRules = room.rules.isNotEmpty;
    final count = room.subscriberCount > 0
        ? room.subscriberCount
        : room.participants.length;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (room.interests.isNotEmpty && room.banner.isEmpty) ...[
          Text(
            room.interests.join(' · '),
            style: text.bodySub,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
          const SizedBox(height: AppSpacing.sm),
        ],
        if (room.banner.isNotEmpty) ...[
          TickerMode(
            enabled: !NChatTokens.reduceMotion,
            child: FluentPoster(url: room.banner, height: 112),
          ),
          const SizedBox(height: AppSpacing.md),
        ],
        Row(
          children: [
            FluentAvatar(
              avatar: room.avatar,
              name: room.name,
              ring: tint == null ? null : Color(0xff000000 | tint),
            ),
            const SizedBox(width: AppSpacing.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(room.name, style: text.title),
                  if (count > 0)
                    Text(
                      room.kind == 'channel'
                          ? loc.ncSubscribers('$count')
                          : loc.ncMemberCount('$count'),
                      style: text.bodySub,
                    ),
                ],
              ),
            ),
          ],
        ),
        for (final line in [
          room.welcome,
          room.isDiscussion ? loc.ncDiscussionPrompt : room.description,
        ])
          if (line.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: AppSpacing.md),
              child: Text(line, style: text.body),
            ),
        if (showRules) ...[
          const SizedBox(height: AppSpacing.lg),
          Text(id ? 'Peraturan' : 'Rules', style: text.subtitle),
          const SizedBox(height: AppSpacing.xs),
          Text(room.rules, style: text.body),
          if (!_pending && !_failed)
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              value: _agreed,
              activeColor: palette.accent,
              checkColor: palette.onAccent,
              title: Text(
                id ? 'Saya menyetujui peraturan ini' : 'I agree to these rules',
                style: text.bodyStrong,
              ),
              onChanged: _busy
                  ? null
                  : (next) => setState(() => _agreed = next ?? false),
            ),
        ],
        if (_approval)
          Padding(
            padding: const EdgeInsets.only(top: AppSpacing.sm),
            child: Text(
              _failed
                  ? loc.stateOfflineGenericSub
                  : id
                  ? 'Permintaanmu perlu disetujui pengelola sebelum kamu bisa bergabung.'
                  : 'A moderator must approve your request before you can join.',
              style: text.bodySub,
            ),
          ),
        const SizedBox(height: AppSpacing.lg),
        AppButton.primary(
          expand: true,
          loading: _busy,
          label: _failed
              ? loc.retry
              : _pending
              ? loc.clanRequestPending
              : _approval
              ? loc.clanRequestJoin
              : loc.ncJoin,
          onPressed: _failed
              ? _check
              : _pending || (showRules && !_agreed)
              ? null
              : _join,
        ),
        AppButton.text(
          label: _pending
              ? MaterialLocalizations.of(context).closeButtonLabel
              : loc.ncCancel,
          onPressed: () => Navigator.of(context).pop(),
        ),
      ],
    );
  }
}
