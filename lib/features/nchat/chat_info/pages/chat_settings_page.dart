import 'package:kumaanime/core/messages/chatService.dart';
import 'package:kumaanime/core/messages/messageModels.dart';
import 'package:kumaanime/core/monetization/verifiedClaimService.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/nchat/moderation/space_actions.dart';
import 'package:kumaanime/features/nchat/settings/nchat_settings.dart';
import 'package:kumaanime/features/nchat/settings/navigation/setting_anchor.dart';
import 'package:kumaanime/features/nchat/settings/security/security_page.dart';
import 'package:kumaanime/features/nchat/widgets/space_controls.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatRoutes.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatSettingsKit.dart';
import 'package:material_ui/material_ui.dart';

class NChatSettingsTile extends StatelessWidget {
  const NChatSettingsTile({
    super.key,
    required this.icon,
    required this.label,
    required this.page,
  });
  final Object icon;
  final String label;
  final Widget Function() page;

  @override
  Widget build(BuildContext context) => NChatSettingsRow(
    icon: icon,
    label: label,
    onTap: () => NChatRoutes.push<void>(context, page()),
  );
}

class ChatSettingsPanel extends StatefulWidget {
  const ChatSettingsPanel({super.key, required this.room, this.additional});
  final Conversation room;
  final Widget? additional;

  @override
  State<ChatSettingsPanel> createState() => _ChatSettingsPanelState();
}

class _ChatSettingsPanelState extends State<ChatSettingsPanel> {
  final _chat = ChatService.instance;
  Conversation get _room => widget.room;
  late final _me = _chat.uid;
  bool _busy = false;

  Future<void> _perform(
    String label,
    String body,
    Future<void> Function() action, {
    bool exit = false,
  }) async {
    if (_busy) return;
    final loc = AppLocalizations.of(context);
    final confirmed = await AppDialog.confirm(
      context,
      title: label,
      body: body,
      confirmLabel: label,
      danger: true,
    );
    if (!confirmed || !mounted || _me == null || _chat.uid != _me) return;
    setState(() => _busy = true);
    final dismiss = AppNotification.loading(label);
    try {
      await action();
      if (mounted && _chat.uid == _me) {
        AppNotification.success(loc.nciSaved);
        if (exit && ModalRoute.of(context)?.isCurrent == true)
          Navigator.pop(context);
      }
    } on Exception catch (error) {
      if (mounted && _chat.uid == _me)
        AppNotification.error(spaceFailure(context, error));
    } finally {
      dismiss();
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _disappear(Map<int, String> allowed) async {
    final room = _room;
    final loc = AppLocalizations.of(context);
    final selected = await AppBottomSheet.choose<int>(
      context,
      title: loc.nciDisappear,
      choices: allowed,
      selected: room.disappearSeconds,
    );
    if (!mounted || selected == null || selected == room.disappearSeconds)
      return;
    final confirmed = await AppDialog.confirm(
      context,
      title: loc.nciDisappear,
      body: selected == 0
          ? loc.nciDisableExpiry
          : loc.nciApplyExpiry(allowed[selected]!),
      confirmLabel: loc.ncSave,
    );
    if (!mounted || !confirmed || _me != _chat.uid) return;
    await applySpaceAction(
      context,
      room,
      'disappear',
      data: {'seconds': selected, 'previous': room.disappearSeconds},
    );
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final id = _room.id;
    final direct = _room.kind == 'direct';
    final me = _me ?? '';
    final peer = _room.otherParticipant(me);
    final person = direct && peer != me && peer != VerifiedClaimService.botUid;
    final blocked = person && _chat.blocked.contains(peer);
    final changeExpiry =
        !blocked &&
        !_room.isRestricted(me) &&
        (person || !direct && _room.isAdmin(me));
    final options = {
      0: loc.nciOff,
      86400: loc.nciDay,
      604800: loc.nciWeek,
      2592000: loc.nciMonth,
    };
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.lg,
        vertical: AppSpacing.md,
      ),
      child: AbsorbPointer(
        absorbing: _busy,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            NChatSettingsSection(
              children: [
                NChatSettingsTile(
                  icon: AppIcons.notification03,
                  label: loc.nchatAccountNotifications,
                  page: () => NChatNotificationSettings(room: id),
                ),
                NChatSettingsTile(
                  icon: AppIcons.paintBoard,
                  label: loc.settingsAppearance,
                  page: () => NChatAppearancePage(room: id),
                ),
                NChatSettingsTile(
                  icon: AppIcons.slidersHorizontal,
                  label: loc.nciBehavior,
                  page: () => NChatBehaviorPage(room: id),
                ),
                NChatSettingsTile(
                  icon: AppIcons.database,
                  label: loc.settingsStorage,
                  page: () => NChatStoragePage(room: id),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.md),
            NChatSettingsSection(
              children: [
                if (!_room.isClanChat &&
                    !_room.isDiscussion &&
                    (changeExpiry || _room.disappearSeconds != 0))
                  NChatSettingsRow(
                    icon: AppIcons.timer01,
                    label: loc.nciDisappear,
                    value: options[_room.disappearSeconds],
                    onTap: changeExpiry ? () => _disappear(options) : null,
                  ),
                NChatSettingsTile(
                  icon: AppIcons.shieldKey,
                  label: loc.nciPrivacy,
                  page: () => const NChatPrivacyPage(),
                ),
                NChatSettingsTile(
                  icon: AppIcons.fingerPrint,
                  label: loc.nciLock,
                  page: () => const SettingsTarget(
                    id: 'chatLock',
                    child: NChatSecurityPage(),
                  ),
                ),
              ],
            ),
            if (widget.additional != null) ...[
              const SizedBox(height: AppSpacing.md),
              widget.additional!,
            ],
            const SizedBox(height: AppSpacing.md),
            NChatSettingsSection(
              children: [
                NChatSettingsRow(
                  icon: AppIcons.eraser,
                  label: loc.ncClearHistory,
                  destructive: true,
                  onTap: () => _perform(
                    loc.ncClearHistory,
                    loc.ncClearHistoryConfirm,
                    () => _chat.clearHistory(id),
                  ),
                ),
                if (direct)
                  NChatSettingsRow(
                    icon: AppIcons.delete02,
                    label: loc.ncDeleteChat,
                    destructive: true,
                    onTap: () => _perform(
                      loc.ncDeleteChat,
                      loc.nciDeleteConfirm,
                      () => _chat.deleteConversationForMe(id),
                      exit: true,
                    ),
                  ),
                if (person)
                  NChatSettingsRow(
                    icon: AppIcons.userBlock01,
                    label: blocked ? loc.ncUnblock : loc.ncBlock,
                    destructive: !blocked,
                    onTap: () => _perform(
                      blocked ? loc.ncUnblock : loc.ncBlock,
                      blocked ? loc.nciUnblockBody : loc.nciBlockBody,
                      () => _chat.blockUser(peer, !blocked),
                    ),
                  ),
                if (!direct || person)
                  NChatSettingsRow(
                    icon: AppIcons.flag02,
                    label: person ? loc.msgReportUser : loc.msgReport,
                    onTap: () =>
                        reportSpace(context, _room, target: person ? peer : ''),
                  ),
              ],
            ),
            if (!direct && !_room.isClanChat) ...[
              const SizedBox(height: AppSpacing.md),
              SpaceExit(room: _room),
            ],
          ],
        ),
      ),
    );
  }
}
