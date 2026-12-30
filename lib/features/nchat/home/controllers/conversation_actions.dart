import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/app/logging.dart';
import 'package:kumaanime/core/messages/chatService.dart';
import 'package:kumaanime/core/messages/messageModels.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/chat/controllers/inbox_controller.dart';
import 'package:kumaanime/features/nchat/settings/nchat_settings.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';

import '../models/folders.dart';

class ConversationActions {
  ConversationActions(this.inbox);
  final InboxController inbox;
  final _chat = ChatService.instance;
  final _settings = NChatSettings.instance;
  final _working = <String>{};
  final _pendingUndo = <String, Map<String, Future<void> Function()>>{};

  Future<void> _run(
    String key,
    AppLocalizations loc,
    Future<void> Function() action,
  ) async {
    if (!inbox.current || !_working.add(key)) return;
    try {
      await action();
    } catch (error) {
      Logs.messages.log('Conversation change failed: ${error.runtimeType}');
      if (inbox.current)
        AppNotification.error(
          novaErrorText(loc, error, fallback: loc.ncActionFailed),
        );
    } finally {
      _working.remove(key);
    }
  }

  void _undo(
    String key,
    AppLocalizations loc,
    String text,
    Future<void> Function() undo,
  ) {
    if (!inbox.current) return;
    final syncing = _settings.syncing;
    final message = syncing ? '$text · ${loc.nsOfflinePending}' : text;
    final pending = _pendingUndo.putIfAbsent(message, () => {});
    pending[key] = undo;
    final notify = syncing ? AppNotification.info : AppNotification.success;
    notify(
      message,
      actionLabel: loc.homeUndo,
      onAction: () async {
        if (identical(_pendingUndo[message], pending)) _pendingUndo.remove(message);
        for (final entry in pending.entries) {
          await _run(entry.key, loc, entry.value);
        }
      },
    );
    Future<void>.delayed(const Duration(seconds: 6), () {
      if (identical(_pendingUndo[message], pending)) _pendingUndo.remove(message);
    });
  }

  Future<void> archive(
    AppLocalizations loc,
    Iterable<String> ids,
    bool value,
  ) async {
    final moved = <String>[];
    for (final id in ids) {
      if (!inbox.current || _chat.archived.contains(id) == value) continue;
      await _run('archive:$id', loc, () async {
        await _chat.setArchived(id, value);
        moved.add(id);
      });
    }
    if (moved.isEmpty) return;
    final label = value
        ? loc.homeArchiveCount(moved.length)
        : loc.homeUnarchiveCount(moved.length);
    _undo('archive:${moved.join('/')}', loc, label, () async {
      for (final id in moved) {
        if (inbox.current && _chat.archived.contains(id) == value)
          await _chat.setArchived(id, !value);
      }
    });
  }

  void pin(AppLocalizations loc, String id) {
    final before = _chat.pinned.toList();
    final target = !before.contains(id);
    _run('pin:$id', loc, () async {
      await _chat.setPinnedConversation(id, target);
      _undo(
        'pin:$id',
        loc,
        target ? loc.homePinDone : loc.homeUnpinDone,
        () async {
          if (_chat.pinned.contains(id) != target) return;
          await _chat.setPinnedConversation(id, !target);
          if (target || !inbox.current) return;
          final ids = _chat.pinned.toList()..remove(id);
          ids.insert(before.indexOf(id).clamp(0, ids.length), id);
          await _chat.reorderPinned(ids);
        },
      );
    });
  }

  void reorder(AppLocalizations loc, List<String> pins, int from, int to) {
    final order = _chat.pinned;
    if (!order.containsAll(pins) || from == to) return;
    _run('order', loc, () async {
      await _chat.reorderPinned(reorderVisible(order, pins, from, to));
    });
  }

  void read(AppLocalizations loc, Conversation c) {
    final id = c.id;
    final unread = inbox.unreadOf(c) > 0;
    _run('read:$id', loc, () async {
      if (unread) {
        await _chat.markRead(
          id,
          through: c.lastMessageAt,
          messageId: c.lastMessageId,
        );
      } else {
        await _chat.setUnreadMark(id, true);
      }
      _undo(
        'read:$id',
        loc,
        unread ? loc.homeReadDone : loc.homeUnreadDone,
        () async {
          if (_chat.unreadMarks.contains(id) != unread)
            await _chat.setUnreadMark(id, unread);
        },
      );
    });
  }

  void mute(BuildContext context, String id) {
    final loc = AppLocalizations.of(context);
    final before = _settings.number('muteUntil', room: id);
    _run('mute:$id', loc, () async {
      await showNChatMute(context, id, notify: false);
      if (!inbox.current) return;
      final after = _settings.number('muteUntil', room: id);
      if (before == after) return;
      _undo(
        'mute:$id',
        loc,
        after == 0 ? loc.homeUnmuteDone : loc.homeMuteDone,
        () async {
          if (_settings.number('muteUntil', room: id) != after) return;
          if (!await _settings.update({
            'muteUntil': before == 0 ? null : before,
          }, room: id))
            throw StateError('mute_not_saved');
        },
      );
    });
  }

  void report(BuildContext context, Conversation room) {
    final loc = AppLocalizations.of(context);
    _run('report:${room.id}', loc, () async {
      final reason = await AppDialog.input(
        context,
        title: loc.msgReport,
        hint: loc.reqReason,
        confirmLabel: loc.msgReport,
      );
      if (reason == null || reason.trim().isEmpty || !inbox.current) return;
      final target = room.kind == 'direct'
          ? 'user_${room.otherParticipant(inbox.uid)}'
          : '';
      await _chat.reportMessage(room.id, target, reason.trim());
      if (inbox.current) AppNotification.success(loc.msgReportSent);
    });
  }
}
