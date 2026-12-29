import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:hive/hive.dart';
import 'package:kumaanime/core/app/logging.dart';
import 'package:kumaanime/core/commons/enums/hiveEnums.dart';
import 'package:kumaanime/features/nchat/settings/storage/cache.dart' show cacheDigest;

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

/// An incoming recording is played only after native playback starts, not
/// when downloaded, queued for auto-play or marked read in the conversation.
abstract final class VoiceListens {
  static String _key(String uid, String room, String id) =>
      'nchat_voice_played:${cacheDigest(jsonEncode([uid, room, id]))}';

  static Box<dynamic>? get _box {
    final name = HiveBox.kumaanime.boxName;
    return Hive.isBoxOpen(name) ? Hive.box(name) : null;
  }

  static bool unplayed(String uid, String room, String id) =>
      _box?.containsKey(_key(uid, room, id)) == false;

  static void track(VoiceSource source, String uid, String room) {
    final player = VoiceNotePlayer.instance;
    if (!identical(source, player.source) || !unplayed(uid, room, source.id)) return;
    void changed() {
      if (identical(player.source, source) && player.loading) return;
      player.removeListener(changed);
      if (identical(player.source, source) && player.playing && source.valid()) {
        unawaited(_mark(uid, room, source.id));
      }
    }
    player.addListener(changed);
  }

  static Future<void> _mark(String uid, String room, String id) async {
    try {
      await _box?.put(_key(uid, room, id), true);
    } on HiveError catch (error) {
      Logs.messages.log('Voice history unavailable: ${error.runtimeType}');
    } on FileSystemException catch (error) {
      Logs.messages.log('Voice history unavailable: ${error.osError?.errorCode}');
    }
  }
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
  late final VoiceSource source;
  source = VoiceSource(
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
      final file = await task.start(automatic: automatic, playback: true);
      if (file != null && uid != null && uid != message.senderId &&
          mediaCategory(message) == CacheCategory.voice && source.valid()) {
        VoiceListens.track(source, uid, room);
      }
      return file?.path;
    },
    cancelDownload: () => transfer?.pause(),
    onIssue: (issue) {
      if (issue != VoiceIssue.playback || transfer?.expired != true && transfer?.paused != true) {
        onIssue(issue);
      }
    },
    next: next,
  );
  return source;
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
