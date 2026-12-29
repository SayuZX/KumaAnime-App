import 'package:kumaanime/core/messages/chatService.dart';
import 'package:kumaanime/core/messages/messageModels.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/nchat/widgets/space_controls.dart';
import 'package:kumaanime/features/nchat/widgets/space_identity.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatRoutes.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatSettingsKit.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatTiles.dart';
import 'package:material_ui/material_ui.dart';

String spaceBaseRole(Conversation room, String uid) {
  if (uid.isNotEmpty && room.ownerId == uid) return 'owner';
  if (room.isAdmin(uid)) return 'admin';
  if (room.moderators.contains(uid)) return 'moderator';
  return 'member';
}

bool canModerateMember(Conversation room, String actor, String target) {
  if (room.isClanChat ||
      room.isDiscussion ||
      actor == target ||
      !room.participants.contains(actor) ||
      !room.participants.contains(target) ||
      room.isRestricted(actor) ||
      !room.permits(actor, 'moderate'))
    return false;
  int rank(String uid) => uid == room.ownerId
      ? 3
      : room.isAdmin(uid)
      ? 2
      : room.permits(uid, 'moderate')
      ? 1
      : 0;
  return rank(actor) > rank(target);
}

String spaceRoleLabel(AppLocalizations loc, String role) => switch (role) {
  'owner' => loc.ncOwnerRowLabel,
  'admin' => loc.ncAdminTag,
  'moderator' => loc.nciModerator,
  _ => loc.clanRoleMember,
};

String customRoleLabel(Map<String, dynamic> role) => [
  role['badge'],
  role['name'],
].whereType<String>().where((label) => label.isNotEmpty).join(' · ');

Map<String, String> _grants(BuildContext context) => {
  'pin': context.spaceText('Pin messages', 'Sematkan pesan'),
  'invite': context.spaceText('Invite members', 'Undang anggota'),
  'announce': context.spaceText(
    'Publish announcements',
    'Terbitkan pengumuman',
  ),
  'moderate': context.spaceText(
    'Review requests and moderate members',
    'Tinjau permintaan dan moderasi anggota',
  ),
  'channels': context.spaceText(
    'Manage categories and channels',
    'Kelola kategori dan kanal',
  ),
};

class SpaceRolesPage extends StatelessWidget {
  const SpaceRolesPage({super.key, required this.room});
  final Conversation room;

  @override
  Widget build(BuildContext context) => LiveSpace(
    initial: room,
    builder: (context, current) {
      final loc = AppLocalizations.of(context);
      final owner = current.ownerId == ChatService.instance.uid;
      final grants = _grants(context);
      void edit(String id) =>
          NChatRoutes.push<void>(context, _EditRole(room: current, id: id));
      return Scaffold(
        backgroundColor: context.appColors.background,
        appBar: NChatSettingsBar(title: loc.ncRoles, showSave: false),
        body: SpaceBody(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
            children: [
              NChatSettingsSection(
                label: context.spaceText('Base roles', 'Peran dasar'),
                children: [
                  for (final (role, description) in [
                    (
                      'owner',
                      context.spaceText(
                        'Manages roles, ownership and deletion.',
                        'Mengatur peran, kepemilikan, dan penghapusan.',
                      ),
                    ),
                    (
                      'admin',
                      context.spaceText(
                        'Edits settings and manages lower ranks.',
                        'Mengedit pengaturan dan mengelola peran di bawahnya.',
                      ),
                    ),
                    (
                      'moderator',
                      context.spaceText(
                        'Moderates members, pins messages and posts announcements.',
                        'Memoderasi anggota, menyematkan pesan, dan membuat pengumuman.',
                      ),
                    ),
                    (
                      'member',
                      context.spaceText(
                        'Participates in conversations.',
                        'Berpartisipasi dalam percakapan.',
                      ),
                    ),
                  ])
                    FluentTile(
                      title: spaceRoleLabel(loc, role),
                      description: description,
                    ),
                ],
              ),
              const SizedBox(height: 16),
              NChatSettingsSection(
                label: context.spaceText('Custom roles', 'Peran khusus'),
                footer: context.spaceText(
                  'Custom permissions add to a member’s base role. Assign roles from the member list.',
                  'Izin khusus melengkapi peran dasar. Tetapkan peran dari daftar anggota.',
                ),
                children: [
                  for (final entry in current.customRoles.entries)
                    FluentTile(
                      leading: AppIcon(
                        AppIcons.award01,
                        color: spaceColor(
                          entry.value['color'] as String? ?? '',
                          context.appColors.accent,
                        ),
                      ),
                      title: customRoleLabel(entry.value),
                      description: grants.entries
                          .where(
                            (g) =>
                                (entry.value['permissions'] as List?)?.contains(
                                  g.key,
                                ) ??
                                false,
                          )
                          .map((g) => g.value)
                          .join(' · '),
                      trailing: owner
                          ? AppIcon(
                              AppIcons.edit02,
                              size: 18,
                              color: context.appColors.textSub,
                            )
                          : null,
                      onTap: owner ? () => edit(entry.key) : null,
                    ),
                  if (owner)
                    NChatSettingsAction(
                      icon: AppIcons.add01,
                      label: context.spaceText('Create role', 'Buat peran'),
                      onTap: () => edit(''),
                    ),
                ],
              ),
            ],
          ),
        ),
      );
    },
  );
}

class _EditRole extends StatefulWidget {
  const _EditRole({required this.room, required this.id});
  final Conversation room;
  final String id;

  @override
  State<_EditRole> createState() => _EditRoleState();
}

class _EditRoleState extends State<_EditRole> {
  late final _role = widget.room.customRoles[widget.id];
  late final _name = TextEditingController(text: _role?['name'] as String?);
  late final _badge = TextEditingController(text: _role?['badge'] as String?);
  late final Set<String> _granted =
      (_role?['permissions'] as List?)?.whereType<String>().toSet() ?? {};
  late String _color =
      _role?['color'] as String? ??
      spaceHex(nchatAccentThemes.values.first.dark);
  bool _busy = false;

  @override
  void dispose() {
    _name.dispose();
    _badge.dispose();
    super.dispose();
  }

  Future<void> _save({bool remove = false}) async {
    if (_busy) return;
    final loc = AppLocalizations.of(context);
    if (remove) {
      final yes = await AppDialog.confirm(
        context,
        title: context.spaceText('Delete role?', 'Hapus peran?'),
        body: context.spaceText(
          'Members with this role will lose its badge and extra permissions.',
          'Anggota dengan peran ini akan kehilangan lencana dan izin tambahannya.',
        ),
        confirmLabel: loc.ncDelete,
        danger: true,
      );
      if (!mounted || !yes) return;
    }
    setState(() => _busy = true);
    final saved = await applySpaceAction(
      context,
      widget.room,
      'customRole',
      data: {
        'roleId': widget.id,
        'name': _name.text.trim(),
        'badge': _badge.text.trim(),
        'color': _color,
        'permissions': _granted.toList(),
        if (remove) 'remove': true,
      },
    );
    if (!mounted) return;
    if (saved) {
      Navigator.of(context).pop();
    } else {
      setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final name = _name.text.trim();
    final badge = _badge.text.trim();
    final label = context.spaceText('Role name', 'Nama peran');
    return Scaffold(
      backgroundColor: context.appColors.background,
      appBar: NChatSettingsBar(
        title: widget.id.isEmpty
            ? context.spaceText('Create role', 'Buat peran')
            : context.spaceText('Edit role', 'Edit peran'),
        busy: _busy,
        onSave: name.isEmpty || _busy ? null : _save,
      ),
      body: SpaceBody(
        child: AbsorbPointer(
          absorbing: _busy,
          child: ListView(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
            children: [
              if (name.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(bottom: 16),
                  child: Center(
                    child: NChatRoleChip(
                      label: customRoleLabel({'name': name, 'badge': badge}),
                      color: spaceColor(_color, context.appColors.accent),
                    ),
                  ),
                ),
              AppTextField(
                label: label,
                hint: label,
                controller: _name,
                maxLength: 24,
                onChanged: (_) => setState(() {}),
              ),
              const SizedBox(height: 12),
              AppTextField(
                label: context.spaceText('Badge', 'Lencana'),
                hint: context.spaceText(
                  'Optional short label',
                  'Label singkat opsional',
                ),
                controller: _badge,
                maxLength: 12,
                onChanged: (_) => setState(() {}),
              ),
              const SizedBox(height: 16),
              NChatSettingsSection(
                label: loc.ncRoleColors,
                children: [
                  SpaceColors(
                    selected: _color,
                    onChanged: (hex) => setState(() => _color = hex),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              NChatSettingsSection(
                label: context.spaceText(
                  'Additional permissions',
                  'Izin tambahan',
                ),
                children: [
                  for (final entry in _grants(context).entries)
                    NChatSettingsToggle(
                      label: entry.value,
                      value: _granted.contains(entry.key),
                      onChanged: (value) => setState(
                        () => value
                            ? _granted.add(entry.key)
                            : _granted.remove(entry.key),
                      ),
                    ),
                ],
              ),
              if (widget.id.isNotEmpty)
                NChatSettingsAction(
                  icon: AppIcons.delete02,
                  label: context.spaceText('Delete role', 'Hapus peran'),
                  destructive: true,
                  onTap: () => _save(remove: true),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
