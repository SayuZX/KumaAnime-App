import 'dart:async';

import 'package:kumaanime/core/messages/messageModels.dart';
import 'package:kumaanime/core/messages/nchatModels.dart';
import 'package:kumaanime/core/messages/voiceNotePlayer.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/features/nchat/settings/storage/media_policy.dart'
    show mediaCategory, CacheCategory;
import 'package:kumaanime/features/nchat/settings/controllers/settings.dart';
import 'package:kumaanime/features/nchat/settings/storage/downloads.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

bool _playable(ChatMessage message, {bool voiceOnly = false}) {
  if (message.deleted || message.isExpired || message.mediaUrl.isEmpty)
    return false;
  final category = mediaCategory(message);
  return category == CacheCategory.voice ||
      !voiceOnly && category == CacheCategory.audio;
}

ChatMessage? nextVoiceNote(
  List<ChatMessage> messages,
  String currentId, {
  required bool newestFirst,
  required String uid,
}) {
  final index = messages.indexWhere((item) => item.id == currentId);
  if (index < 0 ||
      !_playable(messages[index], voiceOnly: true) ||
      messages[index].isHiddenFor(uid))
    return null;
  final step = newestFirst ? -1 : 1;
  for (var i = index + step; i >= 0 && i < messages.length; i += step) {
    final candidate = messages[i];
    if (candidate.id == currentId ||
        candidate.isHiddenFor(uid) ||
        !_playable(candidate, voiceOnly: true))
      continue;
    return candidate;
  }
  return null;
}

void voiceIssue(BuildContext context, VoiceIssue issue) {
  final loc = AppLocalizations.of(context);
  AppNotification.warning(switch (issue) {
    VoiceIssue.busy => loc.ncvBusy,
    VoiceIssue.playback => loc.ncvPlayError,
    VoiceIssue.output => loc.ncvOutputError,
  });
}

VoiceSource messageSource({
  required Object owner,
  required ChatMessage message,
  required String room,
  required bool Function() valid,
  required ValueChanged<VoiceIssue> onIssue,
  VoiceSource? Function()? next,
}) {
  NChatDownload? transfer;
  final uid = downloadOwner(room);
  return VoiceSource(
    owner: owner,
    id: message.id,
    mediaUrl: message.mediaUrl,
    duration: Duration(seconds: nchatDurationOf(message)),
    valid: () =>
        valid() &&
        uid != null &&
        uid == downloadOwner(room) &&
        _playable(message) &&
        !message.isHiddenFor(uid),
    resolve: (automatic) async {
      final task = NChatDownloads.instance.task(room, message);
      if (!task.running) transfer = task;
      return (await task.start(automatic: automatic, playback: true))?.path;
    },
    cancelDownload: () => transfer?.pause(),
    onIssue: onIssue,
    next: next,
  );
}

/// The queue belongs to the list, not its lazily recycled visible rows.
class NChatVoiceQueue extends StatefulWidget {
  const NChatVoiceQueue({
    super.key,
    required this.conversationId,
    required this.messages,
    required this.child,
    this.newestFirst = true,
  });

  final String conversationId;
  final List<ChatMessage> messages;
  final bool newestFirst;
  final Widget child;

  static VoiceQueueState? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_QueueScope>()?.queue;

  @override
  VoiceQueueState createState() => VoiceQueueState();
}

class VoiceQueueState extends State<NChatVoiceQueue> {
  final _player = VoiceNotePlayer.instance;

  VoiceSource source(ChatMessage message) {
    final room = widget.conversationId;
    return messageSource(
      owner: this,
      message: message,
      room: room,
      valid: () => mounted && widget.conversationId == room,
      onIssue: (issue) {
        if (mounted) voiceIssue(context, issue);
      },
      next: () {
        if (!mounted ||
            widget.conversationId != room ||
            ModalRoute.of(context)?.isCurrent == false ||
            !NChatSettings.instance.flag('autoVoice', room: room))
          return null;
        final next = nextVoiceNote(
          widget.messages,
          message.id,
          newestFirst: widget.newestFirst,
          uid: downloadOwner(room) ?? '',
        );
        return next == null ? null : source(next);
      },
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (TickerMode.valuesOf(context).enabled || !_player.owns(this)) return;
    final note = _player.source;
    if (!_player.playing && !_player.loading) return;
    scheduleMicrotask(() {
      if (mounted &&
          identical(_player.source, note) &&
          (_player.playing || _player.loading)) {
        unawaited(_player.stop());
      }
    });
  }

  @override
  void didUpdateWidget(NChatVoiceQueue oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_player.owns(this)) return;
    final note = _player.source!;
    if (oldWidget.conversationId == widget.conversationId &&
        note.valid() &&
        identical(oldWidget.messages, widget.messages))
      return;
    final uid = downloadOwner(widget.conversationId);
    if (uid != null &&
        note.valid() &&
        oldWidget.conversationId == widget.conversationId &&
        widget.messages.any(
          (message) =>
              message.id == note.id &&
              message.mediaUrl == note.mediaUrl &&
              _playable(message) &&
              !message.isHiddenFor(uid),
        ))
      return;
    scheduleMicrotask(() {
      if (identical(_player.source, note)) unawaited(_player.stop());
    });
  }

  @override
  void dispose() {
    if (_player.owns(this)) unawaited(_player.stop());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      _QueueScope(queue: this, child: widget.child);
}

class _QueueScope extends InheritedWidget {
  const _QueueScope({required this.queue, required super.child});
  final VoiceQueueState queue;
  @override
  bool updateShouldNotify(_QueueScope oldWidget) => oldWidget.queue != queue;
}
