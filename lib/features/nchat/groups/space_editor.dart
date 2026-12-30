import 'dart:async';

import 'package:collection/collection.dart';
import 'package:image_picker/image_picker.dart';
import 'package:kumaanime/core/messages/chatService.dart';
import 'package:kumaanime/core/messages/mediaUploadService.dart';
import 'package:kumaanime/core/messages/messageModels.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/nchat/groups/posting_settings.dart';
import 'package:kumaanime/features/nchat/members/add_members.dart';
import 'package:kumaanime/features/nchat/invitations/space_invites.dart';
import 'package:kumaanime/features/nchat/members/space_roles.dart';
import 'package:kumaanime/features/nchat/moderation/space_activity.dart';
import 'package:kumaanime/features/nchat/widgets/space_controls.dart';
import 'package:kumaanime/features/nchat/widgets/space_identity.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatRoutes.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatSettingsKit.dart';
import 'package:material_ui/material_ui.dart';

List<String> spaceInterests(String raw) {
  final seen = <String>{};
  return [
    for (final item in raw.split(',').map((value) => value.trim()))
      if (item.isNotEmpty && seen.add(item.toLowerCase())) item,
  ];
}

class SpaceEditor extends StatefulWidget {
  const SpaceEditor.create({
    super.key,
    required this.initialKind,
    required this.kinds,
  }) : room = null;
  const SpaceEditor.edit({super.key, required Conversation this.room})
    : kinds = const {},
      initialKind = '';

  final Conversation? room;
  final String initialKind;
  final Map<String, ({String label, String description})> kinds;

  @override
  State<SpaceEditor> createState() => _SpaceEditorState();
}

class _SpaceEditorState extends State<SpaceEditor> {
  late final Conversation? _initial;
  late final TextEditingController _name,
      _description,
      _slug,
      _interests,
      _welcome,
      _rules;
  late String _avatar, _banner, _theme, _visibility, _kind;
  late bool _verification;
  bool _saving = false;
  String? _upload;
  Timer? _check;
  bool _checking = false;
  bool _available = false;
  String _slugNote = '';
  String? _interestError;
  final _chat = ChatService.instance;
  late final String? _owner;

  bool get _canEdit {
    final room = widget.room;
    return _chat.uid == _owner &&
        (room == null ||
            room.isAdmin(_owner ?? '') &&
                !room.isRestricted(_owner ?? '') &&
                !room.isClanChat &&
                !room.isDiscussion);
  }

  @override
  void initState() {
    super.initState();
    _owner = _chat.uid;
    final room = _initial = widget.room;
    _kind = room?.kind ?? widget.initialKind;
    _name = TextEditingController(text: room?.name);
    _description = TextEditingController(text: room?.description);
    _slug = TextEditingController(text: room?.publicSlug);
    _interests = TextEditingController(text: room?.interests.join(', '));
    _welcome = TextEditingController(text: room?.welcome);
    _rules = TextEditingController(text: room?.rules);
    _avatar = room?.avatar ?? '';
    _banner = room?.banner ?? '';
    _theme = room?.theme ?? '';
    _visibility = room?.visibility ?? 'private';
    _verification = room?.verification ?? false;
    _available = _slug.text.isNotEmpty;
  }

  @override
  void dispose() {
    _check?.cancel();
    for (final field in [
      _name,
      _description,
      _slug,
      _interests,
      _welcome,
      _rules,
    ]) {
      field.dispose();
    }
    super.dispose();
  }

  void _checkSlug() {
    final loc = AppLocalizations.of(context);
    _check?.cancel();
    final raw = _slug.text.trim().toLowerCase();
    final clean = _chat.normalizeCommunitySlug(raw);
    setState(() {
      _available = false;
      _slugNote = '';
      _checking = false;
      if (_visibility != 'public' || raw.isEmpty) return;
      if (raw == _initial?.publicSlug) {
        _available = true;
      } else if (raw != clean || !_chat.isValidCommunitySlug(clean)) {
        _slugNote = loc.ncLinkInvalid;
      } else {
        _checking = true;
        _check = Timer(const Duration(milliseconds: 450), () async {
          final free = await _chat.isCommunitySlugAvailable(clean);
          if (!mounted ||
              _visibility != 'public' ||
              _slug.text.trim().toLowerCase() != clean)
            return;
          setState(() {
            _available = free;
            _checking = false;
            _slugNote = free ? loc.ncLinkAvailable(clean) : loc.ncLinkTaken;
          });
        });
      }
    });
  }

  Future<void> _photo(bool banner) async {
    if (_upload != null || !_canEdit) return;
    final loc = AppLocalizations.of(context);
    final current = banner ? _banner : _avatar;
    final label = banner ? loc.clanChangeBanner : loc.ncSetNewPhoto;
    if (current.isNotEmpty) {
      final remove = await AppBottomSheet.show<bool>(
        context,
        title: label,
        child: Builder(
          builder: (sheet) => Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              NChatSettingsAction(
                icon: AppIcons.image01,
                label: label,
                onTap: () => Navigator.pop(sheet, false),
              ),
              NChatSettingsAction(
                icon: AppIcons.delete02,
                label: loc.ncDelete,
                destructive: true,
                onTap: () => Navigator.pop(sheet, true),
              ),
            ],
          ),
        ),
      );
      if (!mounted || !_canEdit || remove == null) return;
      if (remove) {
        setState(() => banner ? _banner = '' : _avatar = '');
        return;
      }
    }
    setState(() => _upload = banner ? 'banner' : 'avatar');
    try {
      final picked = await ImagePicker().pickImage(
        source: ImageSource.gallery,
        requestFullMetadata: false,
        imageQuality: 88,
        maxWidth: banner ? 1600 : 720,
      );
      if (!mounted || !_canEdit || picked == null) return;
      final result = await MediaUploadService.uploadAvatar(picked.path);
      if (!mounted || !_canEdit) return;
      if (result.ok) {
        if (banner) {
          _banner = result.url!;
        } else {
          _avatar = result.url!;
        }
      } else {
        AppNotification.error(
          result.code == 'too-large' ? loc.ncFileTooBig : loc.accountPhotoUploadFailed,
        );
      }
    } on Exception {
      if (mounted) AppNotification.error(loc.ncFilePickFailed);
    } finally {
      if (mounted) setState(() => _upload = null);
    }
  }

  bool get _canSave =>
      !_saving &&
      _upload == null &&
      _name.text.trim().isNotEmpty &&
      _interestError == null &&
      (_visibility != 'public' || _available);

  Future<void> _save() async {
    if (!_canSave || !_canEdit) return;
    final initial = _initial;
    final loc = AppLocalizations.of(context);
    FocusScope.of(context).unfocus();
    final name = _name.text.trim();
    final description = _description.text.trim();
    final slug = _visibility == 'public'
        ? _chat.normalizeCommunitySlug(_slug.text)
        : '';
    final interests = spaceInterests(_interests.text);
    final rules = _rules.text.trim();
    final welcome = _welcome.text.trim();
    setState(() => _saving = true);
    try {
      if (initial == null) {
        final room = await _chat.createCommunity(
          name: name,
          kind: _kind,
          avatar: _avatar,
          banner: _banner,
          description: description,
          visibility: _visibility,
          publicSlug: slug,
          theme: _theme,
          interests: interests,
          rules: rules,
          welcome: welcome,
          verification: _verification,
        );
        if (!mounted) return;
        if (_owner != _chat.uid) {
          setState(() => _saving = false);
          return;
        }
        Navigator.of(context).pop(room);
      } else {
        final accessChanged =
            _visibility != initial.visibility || slug != initial.publicSlug;
        await _chat.updateCommunity(
          initial.id,
          name: initial.name == name ? null : name,
          description: initial.description == description ? null : description,
          avatar: initial.avatar == _avatar ? null : _avatar,
          banner: initial.banner == _banner ? null : _banner,
          theme: initial.theme == _theme ? null : _theme,
          visibility: accessChanged ? _visibility : null,
          publicSlug: accessChanged ? slug : null,
          interests:
              const ListEquality<String>().equals(initial.interests, interests)
              ? null
              : interests,
          welcome: initial.welcome == welcome ? null : welcome,
          rules: initial.rules == rules ? null : rules,
          verification: initial.verification == _verification
              ? null
              : _verification,
        );
        if (!mounted) return;
        if (_owner != _chat.uid) {
          setState(() => _saving = false);
          return;
        }
        AppNotification.success(loc.ncKindUpdated(context.kindLabel(initial)));
        Navigator.of(context).pop();
      }
    } on ArgumentError {
      if (mounted) {
        setState(() => _saving = false);
        AppNotification.error(loc.ncLinkInvalid);
      }
    } on Exception catch (error) {
      if (mounted) {
        setState(() => _saving = false);
        AppNotification.error(spaceFailure(context, error));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final room = widget.room;
    final loc = AppLocalizations.of(context);
    final me = _chat.uid ?? '';
    final canEdit = _canEdit;
    final label = room == null
        ? widget.kinds[_kind]!.label
        : context.kindLabel(room);
    final colors = context.appColors;
    return PopScope(
      canPop: !_saving,
      child: Scaffold(
        backgroundColor: colors.background,
        appBar: NChatSettingsBar(
          title: room == null
              ? loc.ncNewKindTitle(label)
              : loc.ncKindSettingsTitle(label),
          busy: _saving,
          showSave: canEdit,
          onSave: _canSave && canEdit ? _save : null,
        ),
        body: SpaceBody(
          child: AbsorbPointer(
            absorbing: _saving,
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              children: [
                if (room == null) ...[
                  FluentSegmented<String>(
                    values: widget.kinds.keys.toList(),
                    selected: _kind,
                    margin: EdgeInsets.zero,
                    labelOf: (value) => widget.kinds[value]!.label,
                    onChanged: (value) => setState(() => _kind = value),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(8, 8, 8, 16),
                    child: Text(
                      widget.kinds[_kind]!.description,
                      style: NChatText.helper,
                    ),
                  ),
                ],
                SpaceIdentity(
                  name: _name.text.trim().isEmpty ? label : _name.text,
                  avatar: _avatar,
                  banner: _banner,
                  theme: _theme,
                ),
                const SizedBox(height: 12),
                if (canEdit) ...[
                  NChatSettingsSection(
                    children: [
                      NChatSettingsAction(
                        icon: AppIcons.camera01,
                        label: _upload == 'avatar'
                            ? loc.ncUploadingEllipsis
                            : loc.ncSetNewPhoto,
                        busy: _upload == 'avatar',
                        onTap: _upload == null ? () => _photo(false) : null,
                      ),
                      NChatSettingsAction(
                        icon: AppIcons.image01,
                        label: _upload == 'banner'
                            ? loc.ncUploadingEllipsis
                            : loc.clanChangeBanner,
                        busy: _upload == 'banner',
                        onTap: _upload == null ? () => _photo(true) : null,
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  AppTextField(
                    label: loc.ncKindNamePhrase(label),
                    hint: loc.ncNameHint,
                    controller: _name,
                    maxLength: 80,
                    onChanged: (_) => setState(() {}),
                  ),
                  const SizedBox(height: 12),
                  AppTextField(
                    label: loc.ncDescriptionHint,
                    hint: loc.ncDescriptionOptionalHint,
                    controller: _description,
                    maxLength: 500,
                    maxLines: 2,
                  ),
                  const SizedBox(height: 12),
                  AppTextField(
                    label: context.spaceText('Interests', 'Minat'),
                    hint: context.spaceText(
                      'Up to 10, separated by commas',
                      'Maksimal 10, pisahkan dengan koma',
                    ),
                    controller: _interests,
                    maxLines: 2,
                    errorText: _interestError,
                    onChanged: (value) {
                      final tags = spaceInterests(value);
                      final error =
                          tags.length > 10 ||
                              tags.any((item) => item.runes.length > 32)
                          ? context.spaceText(
                              'Use up to 10 interests of 32 characters each.',
                              'Maksimal 10 minat, masing-masing 32 karakter.',
                            )
                          : null;
                      if (error != _interestError)
                        setState(() => _interestError = error);
                    },
                  ),
                  const SizedBox(height: 16),
                  NChatSettingsSection(
                    label: loc.ncThemeColor,
                    children: [
                      SpaceColors(
                        selected: _theme,
                        allowDefault: true,
                        onChanged: (hex) => setState(() => _theme = hex),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  NChatSettingsSection(
                    label: loc.ncKindTypeLabel(label),
                    dividerInset: false,
                    footer: room != null && _visibility != room.visibility
                        ? context.spaceText(
                            'Changing visibility replaces the private link.',
                            'Perubahan visibilitas akan mengganti tautan privat.',
                          )
                        : null,
                    children: [
                      for (final value in const ['public', 'private', 'invite'])
                        NChatSettingsChoice(
                          label: context.visibilityLabel(value),
                          selected: _visibility == value,
                          description: switch (value) {
                            'public' =>
                              _verification
                                  ? context.spaceText(
                                      'Visible in search. Anyone can request access.',
                                      'Tampil di pencarian. Semua orang dapat meminta akses.',
                                    )
                                  : context.spaceText(
                                      'Visible in search. Anyone can join.',
                                      'Tampil di pencarian. Semua orang dapat bergabung.',
                                    ),
                            'private' =>
                              _verification
                                  ? context.spaceText(
                                      'Hidden. Direct invites and links both require approval.',
                                      'Tersembunyi. Undangan langsung dan tautan perlu persetujuan.',
                                    )
                                  : context.spaceText(
                                      'Hidden. Link requests need approval; direct invites do not.',
                                      'Tersembunyi. Akses lewat tautan perlu persetujuan, undangan langsung tidak.',
                                    ),
                            _ => context.spaceText(
                              'Hidden. Only a valid link or direct invite allows entry.',
                              'Tersembunyi. Hanya bisa masuk dengan tautan atau undangan langsung yang valid.',
                            ),
                          },
                          onTap: () {
                            _visibility = value;
                            _checkSlug();
                          },
                        ),
                      FluentSwitchTile(
                        title: context.spaceText(
                          'Verify all new members',
                          'Verifikasi semua anggota baru',
                        ),
                        description: context.spaceText(
                          'Moderators must approve everyone, including invited users.',
                          'Moderator perlu menyetujui semua orang, termasuk penerima undangan.',
                        ),
                        value: _verification,
                        onChanged: (value) =>
                            setState(() => _verification = value),
                      ),
                    ],
                  ),
                  if (_visibility == 'public') ...[
                    const SizedBox(height: 16),
                    NChatSettingsSection(
                      label: loc.ncPublicLinkLabel,
                      children: [
                        NChatSettingsField(
                          controller: _slug,
                          prefix: 'n.chat/',
                          hint: loc.ncLinkHint,
                          onChanged: (_) => _checkSlug(),
                        ),
                      ],
                    ),
                    if (_checking || _slugNote.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Semantics(
                          liveRegion: true,
                          child: Text(
                            _checking ? loc.ncCheckingEllipsis : _slugNote,
                            style: NChatText.helper.copyWith(
                              color: _checking
                                  ? colors.textSub
                                  : _available
                                  ? colors.success
                                  : colors.danger,
                            ),
                          ),
                        ),
                      ),
                  ],
                  const SizedBox(height: 16),
                  AppTextField(
                    controller: _welcome,
                    label: context.spaceText(
                      'Welcome message',
                      'Pesan sambutan',
                    ),
                    hint: context.spaceText(
                      'Introduce this space to new members',
                      'Kenalkan ruang ini kepada anggota baru',
                    ),
                    maxLength: 500,
                    maxLines: 3,
                  ),
                  const SizedBox(height: 12),
                  AppTextField(
                    controller: _rules,
                    label: context.spaceText(
                      'Membership rules',
                      'Aturan keanggotaan',
                    ),
                    hint: context.spaceText(
                      'Members must agree before joining',
                      'Anggota harus menyetujui sebelum bergabung',
                    ),
                    maxLength: 2000,
                    maxLines: 4,
                  ),
                ] else
                  Text(
                    room?.name ?? loc.roomUnavailable,
                    textAlign: TextAlign.center,
                    style: colors.typography.title,
                  ),
                if (room != null && !room.isClanChat && !room.isDiscussion) ...[
                  const SizedBox(height: 16),
                  NChatSettingsSection(
                    children: [
                      NChatSettingsRow(
                        icon: AppIcons.userGroup,
                        label: room.kind == 'channel'
                            ? loc.ncSubscribersRowLabel
                            : loc.ncMembers,
                        value:
                            '${room.kind == 'channel' && room.subscriberCount > 0 ? room.subscriberCount : room.participants.length}',
                      ),
                      NChatSettingsRow(
                        icon: AppIcons.userStar01,
                        label: loc.ncOwnerRowLabel,
                        value: room.ownerId,
                      ),
                      if (canEdit) PostingSettings(room: room),
                      if (canAddFriend(room, me)) AddMembersTile(room: room),
                      if (!room.isRestricted(me)) SpaceInviteRow(room: room),
                      if (room.ownerId == me)
                        NChatSettingsRow(
                          icon: AppIcons.award01,
                          label: loc.ncRoles,
                          onTap: () => NChatRoutes.push<void>(
                            context,
                            SpaceRolesPage(room: room),
                          ),
                        ),
                      SpaceModerationRows(room: room),
                    ],
                  ),
                  const SizedBox(height: 16),
                  SpaceExit(room: room),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
