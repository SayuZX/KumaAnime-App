import 'dart:async';

import 'package:kumaanime/core/database/nova_store.dart';
import 'package:flutter/services.dart';
import 'package:kumaanime/core/messages/chatService.dart';
import 'package:kumaanime/core/messages/messageModels.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/cosmetics/widgets/nova_nameplate.dart';
import 'package:kumaanime/features/nchat/services/space_service.dart';
import 'package:kumaanime/features/nchat/widgets/space_controls.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatRoutes.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatSettingsKit.dart';
import 'package:kumaanime/ui/android/pages/messages/nchatBadge.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:share_plus/share_plus.dart';

typedef SpaceInviteLinks = ({String link, String qr, String code});

SpaceInviteLinks? spaceLink(Conversation room, String uid, {String? rotated}) {
  if (room.isClanChat || room.isDiscussion || !room.participants.contains(uid))
    return null;
  final public = room.visibility == 'public';
  if (!public && !room.permits(uid, 'invite')) return null;
  final code = public ? room.publicSlug : rotated ?? room.privateToken;
  if (code.isEmpty) return null;
  final path = public ? code : 'private/$code';
  final bare = public ? code.length != 32 : code.length == 32;
  final copyCode = bare
      ? code
      : public
      ? 'n.chat/$code'
      : path;
  return (
    link: 'https://n.chat/$path',
    qr: 'kumaanime://join/$path',
    code: copyCode,
  );
}

class SpaceInviteRow extends StatelessWidget {
  const SpaceInviteRow({super.key, required this.room});
  final Conversation room;

  @override
  Widget build(BuildContext context) {
    final me = ChatService.instance.uid ?? '';
    final invite = room.permits(me, 'invite');
    if (!invite && spaceLink(room, me) == null) return const SizedBox.shrink();
    return FluentNavTile(
      icon: invite ? AppIcons.userAdd01 : AppIcons.link01,
      title: invite
          ? AppLocalizations.of(context).ncInviteFriends
          : AppLocalizations.of(context).ncInviteLinkLabel,
      description: invite
          ? context.spaceText(
              'Username, UID, link or QR code',
              'Username, UID, tautan atau kode QR',
            )
          : context.spaceText('Link and QR code', 'Tautan dan kode QR'),
      onTap: () =>
          NChatRoutes.push<void>(context, SpaceInvitesPage(room: room)),
    );
  }
}

class SpaceInvitesPage extends StatelessWidget {
  const SpaceInvitesPage({super.key, required this.room});
  final Conversation room;

  @override
  Widget build(BuildContext context) => LiveSpace(
    initial: room,
    builder: (context, current) {
      final uid = ChatService.instance.uid ?? '';
      if (!current.permits(uid, 'invite') || current.visibility == 'public')
        return _Invites(room: current);
      return StreamBuilder<NovaSnapshot>(
        stream: NovaStore.instance
            .collection('chats')
            .doc(current.id)
            .collection('access')
            .doc('link')
            .snapshots(),
        builder: (context, snapshot) => _Invites(
          room: current,
          token: snapshot.data?.data()?['token'] as String?,
          loading:
              snapshot.connectionState == ConnectionState.waiting &&
              current.privateToken.isEmpty,
        ),
      );
    },
  );
}

class _Invites extends StatefulWidget {
  const _Invites({required this.room, this.token, this.loading = false});
  final Conversation room;
  final String? token;
  final bool loading;

  @override
  State<_Invites> createState() => _InvitesState();
}

class _InvitesState extends State<_Invites> {
  final _target = TextEditingController();
  Timer? _timer;
  bool _sending = false;
  bool _rotating = false;
  List<Map<String, String>> _matches = const [];
  bool _byUid = false;
  String? _rotated;

  @override
  void didUpdateWidget(_Invites oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.token != widget.token ||
        oldWidget.room.privateToken != widget.room.privateToken ||
        oldWidget.room.visibility != widget.room.visibility)
      _rotated = null;
  }

  @override
  void dispose() {
    _timer?.cancel();
    _target.dispose();
    super.dispose();
  }

  void _lookup(String value) {
    _timer?.cancel();
    setState(() => _matches = const []);
    final query = value.trim().replaceFirst(RegExp('^@'), '');
    if (_byUid || query.length < 2) return;
    _timer = Timer(const Duration(milliseconds: 400), () async {
      final matches = await ChatService.instance.searchUsers(query);
      if (!mounted || _target.text != value || _byUid) return;
      setState(() => _matches = matches);
    });
  }

  Future<void> _send(String target) async {
    if (_sending) return;
    final room = widget.room;
    if (room.participants.contains(target)) {
      AppNotification.warning(
        context.spaceText('Already a member', 'Sudah menjadi anggota'),
      );
      return;
    }
    setState(() => _sending = true);
    final ok = await applySpaceAction(
      context,
      room,
      'invite',
      data: {'target': target},
      success: context.spaceText('Invitation sent', 'Undangan terkirim'),
    );
    if (!mounted) return;
    setState(() {
      _sending = false;
      if (ok) {
        _target.clear();
        _matches = const [];
      }
    });
  }

  Future<void> _rotate() async {
    final room = widget.room;
    final label = context.spaceText('Replace link', 'Ganti tautan');
    final confirmed = await AppDialog.confirm(
      context,
      title: label,
      body: context.spaceText(
        'The current link and QR code will stop working.',
        'Tautan dan kode QR saat ini tidak akan berfungsi lagi.',
      ),
      confirmLabel: label,
      danger: true,
    );
    if (!mounted || !confirmed || room.privateToken != widget.room.privateToken)
      return;
    setState(() => _rotating = true);
    try {
      final result = await SpaceService.call('rotate', id: room.id);
      if (!mounted) return;
      if (room.privateToken == widget.room.privateToken &&
          widget.token != result['token'])
        _rotated = result['token'] as String;
      AppNotification.success(AppLocalizations.of(context).ncInviteLinkCreated);
    } on Exception catch (error) {
      if (mounted) AppNotification.error(spaceFailure(context, error));
    } finally {
      if (mounted) setState(() => _rotating = false);
    }
  }

  Future<void> _copy(String text, String message) async {
    try {
      await Clipboard.setData(ClipboardData(text: text));
      if (mounted) AppNotification.success(message);
    } on PlatformException {
      if (mounted)
        AppNotification.error(AppLocalizations.of(context).novaClipboardFailed);
    }
  }

  Future<void> _share(String link) async {
    final box = context.findRenderObject() as RenderBox;
    try {
      await SharePlus.instance.share(
        ShareParams(
          text: link,
          sharePositionOrigin: box.localToGlobal(Offset.zero) & box.size,
        ),
      );
    } on Exception {
      if (mounted)
        AppNotification.error(AppLocalizations.of(context).ncShareFailed);
    }
  }

  @override
  Widget build(BuildContext context) {
    final room = widget.room;
    final me = ChatService.instance.uid ?? '';
    final loc = AppLocalizations.of(context);
    final invite = room.permits(me, 'invite');
    final link = spaceLink(room, me, rotated: _rotated ?? widget.token);
    final text = _target.text.trim();
    final valid = _byUid
        ? RegExp(r'^[\w.:-]{1,128}$').hasMatch(text)
        : RegExp(r'^@?[A-Za-z0-9_.]{3,20}$').hasMatch(text);
    return Scaffold(
      backgroundColor: context.appColors.background,
      appBar: NChatSettingsBar(
        title: invite ? loc.ncInviteFriends : loc.ncInviteLinkLabel,
        showSave: false,
      ),
      body: SpaceBody(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          children: [
            if (invite) ...[
              FluentSegmented<bool>(
                margin: EdgeInsets.zero,
                values: const [false, true],
                selected: _byUid,
                labelOf: (value) => value ? 'UID' : 'Username',
                onChanged: (value) {
                  if (_sending || value == _byUid) return;
                  _byUid = value;
                  _target.clear();
                  _lookup('');
                },
              ),
              const SizedBox(height: 12),
              AppTextField(
                controller: _target,
                hint: _byUid ? 'UID' : '@username',
                onChanged: _lookup,
                enabled: !_sending,
                maxLength: 128,
              ),
              const SizedBox(height: 8),
              AppButton.primary(
                label: context.spaceText('Send invitation', 'Kirim undangan'),
                loading: _sending,
                onPressed: !valid || _sending
                    ? null
                    : () => _send(
                        _byUid || text.startsWith('@') ? text : '@$text',
                      ),
              ),
              const SizedBox(height: 8),
              Text(
                context.spaceText(
                  'They choose whether to join.',
                  'Penerima dapat memilih untuk bergabung atau menolak.',
                ),
                style: NChatText.helper,
              ),
              for (final match
                  in _matches
                      .where((user) => !room.participants.contains(user['uid']))
                      .take(5))
                NovaNameplate(
                  uid: match['uid'],
                  inChat: false,
                  child: FluentTile(
                    leading: NChatSettingsPhoto(
                      url: match['avatar'] ?? '',
                      name: match['nickname'] ?? '',
                      userId: match['uid'],
                      size: 36,
                    ),
                    title: match['nickname'] ?? '',
                    titleBuilder: (title) => NovaIdentityName(
                      uid: match['uid'],
                      verified: match['verified'] == 'true',
                      clanTag: match['clanTag'] ?? '',
                      child: title,
                    ),
                    description: '@${match['username']}',
                    trailing: AppIcon(
                      AppIcons.userAdd01,
                      size: 18,
                      color: context.appColors.accent,
                    ),
                    enabled: !_sending,
                    onTap: () => _send(match['uid']!),
                  ),
                ),
              const SizedBox(height: 16),
            ],
            if (link != null)
              NChatSettingsSection(
                label: loc.ncInviteLinkLabel,
                children: [
                  Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      children: [
                        Center(
                          child: RepaintBoundary(
                            child: QrImageView(
                              data: link.qr,
                              size: 188,
                              padding: const EdgeInsets.all(16),
                              backgroundColor: Colors.white,
                              semanticsLabel: context.spaceText(
                                'Invitation QR code',
                                'Kode QR undangan',
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 12),
                        SelectableText(
                          link.link,
                          style: NChatText.row,
                          textAlign: TextAlign.center,
                        ),
                      ],
                    ),
                  ),
                  NChatSettingsAction(
                    icon: AppIcons.copy01,
                    label: loc.ncCopyLinkAction,
                    onTap: () => _copy(link.link, loc.ncLinkCopied),
                  ),
                  NChatSettingsAction(
                    icon: AppIcons.ticket01,
                    label: context.spaceText('Copy code', 'Salin kode'),
                    onTap: () => _copy(
                      link.code,
                      context.spaceText('Code copied', 'Kode disalin'),
                    ),
                  ),
                  NChatSettingsAction(
                    icon: AppIcons.share01,
                    label: loc.ncShareLinkAction,
                    onTap: () => _share(link.qr),
                  ),
                ],
              )
            else if (!invite)
              Text(loc.ncInviteInvalid, style: NChatText.helper),
            if (widget.loading)
              const Center(child: AppLoading())
            else if (room.isAdmin(me) && room.visibility != 'public')
              NChatSettingsAction(
                icon: AppIcons.refresh,
                label: link == null
                    ? loc.ncCreateInviteLink
                    : context.spaceText('Replace link', 'Ganti tautan'),
                onTap: _rotate,
                busy: _rotating,
              ),
          ],
        ),
      ),
    );
  }
}
