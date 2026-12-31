import 'package:kumaanime/core/messages/chatService.dart';
import 'package:kumaanime/core/messages/messageModels.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/nchat/groups/posting_settings.dart';
import 'package:kumaanime/features/nchat/members/space_roles.dart';
import 'package:kumaanime/features/nchat/widgets/space_controls.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/messages/androidUserProfileSheet.dart';
import 'package:material_ui/material_ui.dart';

import 'room_reason.dart';

Future<void> reportSpace(
  BuildContext context,
  Conversation room, {
  String target = '',
}) async {
  final loc = AppLocalizations.of(context);
  final actor = ChatService.instance.uid;
  final reason = await AppBottomSheet.show<String>(
    context,
    title: target.isEmpty ? loc.msgReport : loc.msgReportUser,
    child: const _ReportReason(),
  );
  if (!context.mounted ||
      reason == null ||
      actor == null ||
      actor != ChatService.instance.uid)
    return;
  await applySpaceAction(
    context,
    room,
    'report',
    data: {
      'target': target,
      'reason': reason,
      if (room.kind == 'direct' && target.isNotEmpty) 'msgId': 'user_$target',
    },
    success: loc.msgReportSent,
  );
}

class _ReportReason extends StatefulWidget {
  const _ReportReason();

  @override
  State<_ReportReason> createState() => _ReportReasonState();
}

class _ReportReasonState extends State<_ReportReason> {
  String _reason = '';

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        AppTextField(
          hint: loc.msgReportReasonHint,
          autofocus: true,
          maxLength: 500,
          maxLines: 4,
          onChanged: (text) => setState(() => _reason = text.trim()),
        ),
        const SizedBox(height: 12),
        AppButton.primary(
          label: loc.ncSend,
          expand: true,
          onPressed: _reason.isEmpty
              ? null
              : () => Navigator.of(context).pop(_reason),
        ),
      ],
    );
  }
}

Future<void> spaceMemberMenu(
  BuildContext context,
  Conversation room,
  Map<String, String> member,
) async {
  final target = member['uid']!;
  final name = member['nickname'] ?? target;
  final me = ChatService.instance.uid ?? '';
  void profile() =>
      AndroidUserProfileSheet.show(context, peerUid: target, peerInfo: member);
  if (target == me || room.isClanChat || room.isDiscussion) {
    profile();
    return;
  }
  final loc = AppLocalizations.of(context);
  final owner = room.ownerId == me;
  final moderate = canModerateMember(room, me, target);
  final muted = room.isRestricted(target);
  final transfer = loc.nciTransfer;
  final ban = loc.nciBan;
  final role = loc.nciRole;
  final custom = loc.nciCustomRole;
  final selected = spaceBaseRole(room, target);
  final customId = room.memberRoles[target] ?? '';
  final action = await AppBottomSheet.show<String>(
    context,
    title: name,
    child: Builder(
      builder: (sheet) {
        Widget item(
          String key,
          Object icon,
          String title, {
          bool danger = false,
          String? description,
        }) => FluentTile(
          icon: icon,
          title: title,
          description: description,
          iconColor: danger ? context.appColors.danger : null,
          onTap: () => Navigator.of(sheet).pop(key),
        );
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            item(
              'profile',
              AppIcons.userCircle02,
              loc.ncViewProfile,
              description: target,
            ),
            if (owner) ...[
              item(
                'role',
                AppIcons.shield01,
                role,
                description: spaceRoleLabel(loc, selected),
              ),
              if (room.customRoles.isNotEmpty || customId.isNotEmpty)
                item(
                  'assign',
                  AppIcons.award01,
                  custom,
                  description: room.customRoles[customId]?['name'] as String?,
                ),
            ],
            if (moderate && room.isAdmin(me))
              item(
                'tag',
                AppIcons.tag01,
                loc.ncSetTag,
                description: room.roleNames[target],
              ),
            if (moderate) ...[
              item(
                muted ? 'unmute' : 'mute',
                muted ? AppIcons.bubbleChat : AppIcons.micOff01,
                muted ? loc.nciAllowPosting : loc.nciRestrict,
              ),
              item(
                'kick',
                AppIcons.userRemove02,
                loc.ncRemoveMember,
                danger: true,
              ),
              item('ban', AppIcons.userBlock01, ban, danger: true),
            ],
            if (owner)
              item('transfer', AppIcons.userSwitch, transfer, danger: true),
            item('report', AppIcons.flag02, loc.msgReportUser),
          ],
        );
      },
    ),
  );
  if (action == null || !context.mounted || me != ChatService.instance.uid)
    return;
  final data = <String, dynamic>{'target': target};
  switch (action) {
    case 'profile':
      profile();
      return;
    case 'report':
      await reportSpace(context, room, target: target);
      return;
    case 'mute':
      final seconds = await AppBottomSheet.choose<int>(
        context,
        title: loc.nciRestrict,
        choices: {
          for (final duration in [600, 3600, 86400, 604800])
            duration: spaceDuration(loc, duration),
          0: loc.nciForever,
        },
        selected: -1,
      );
      if (seconds == null) return;
      data['seconds'] = seconds;
    case 'role':
      final value = await AppBottomSheet.choose<String>(
        context,
        title: role,
        choices: {
          for (final key in ['member', 'moderator', 'admin'])
            key: spaceRoleLabel(loc, key),
        },
        selected: selected,
      );
      if (value == null || value == selected) return;
      data['role'] = value;
    case 'assign':
      final value = await AppBottomSheet.choose<String>(
        context,
        title: custom,
        choices: {
          '': loc.nciNoRole,
          for (final entry in room.customRoles.entries)
            entry.key: customRoleLabel(entry.value),
        },
        selected: customId,
      );
      if (value == null || value == customId) return;
      data['roleId'] = value;
    case 'tag':
      final tag = await AppDialog.input(
        context,
        title: loc.ncSetTag,
        hint: loc.ncSetTagHint,
        initial: room.roleNames[target],
        confirmLabel: loc.ncSave,
      );
      if (tag == null || !context.mounted) return;
      if (tag.runes.length > 24) {
        AppNotification.warning(loc.nciTagLimit);
        return;
      }
      data['tag'] = tag;
    case 'kick' || 'ban' || 'transfer':
      final (label, body) = switch (action) {
        'transfer' => (transfer, loc.nciTransferBody(name, target)),
        'ban' => (ban, loc.nciBanBody(name)),
        _ => (loc.ncRemoveMember, loc.ncRemoveMemberConfirm(name)),
      };
      if (!await AppDialog.confirm(
        context,
        title: label,
        body: body,
        confirmLabel: label,
        danger: true,
      ))
        return;
  }
  if (context.mounted && const {'mute', 'unmute', 'ban', 'kick'}.contains(action)) {
    final reason = await roomModerationReason(context);
    if (reason == null) return;
    if (reason.isNotEmpty) data['reason'] = reason;
  }
  if (context.mounted && me == ChatService.instance.uid)
    await applySpaceAction(context, room, action, data: data);
}
