import 'dart:async';

import 'package:hive/hive.dart' show HiveError;
import 'package:kumaanime/core/messages/chatService.dart';
import 'package:kumaanime/core/messages/messageModels.dart';
import 'package:kumaanime/core/messages/nchatService.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

import '../backup/backup.dart';
import '../backup/restore_offer.dart';
import '../chat_room/services/room_delivery.dart';
import '../settings/security/device_protection.dart';
import '../settings/security/protection.dart';
import '../settings/storage/downloads.dart';
import '../widgets/room_outbox.dart';
import 'local_media.dart';
import 'sync.dart';

final class MediaSession {
  MediaSession._();
  static final instance = MediaSession._();
  GlobalKey<NavigatorState>? _navigation;
  String? _owner;
  int _epoch = 0;
  bool _showing = false;
  RestoreOffer _offer = RestoreOffer();
  bool _current(String owner) =>
      owner == _owner &&
      owner == storageOwner &&
      owner == ChatService.instance.uid;

  void detach() {
    _epoch++;
    _owner = null;
    _navigation = null;
    _offer = RestoreOffer();
    MediaSync.instance.bind(null);
  }

  void start(GlobalKey<NavigatorState> navigation, Future<void> revealed) {
    final owner = storageOwner;
    if (owner == null || owner != ChatService.instance.uid) {
      detach();
      return;
    }
    if (_current(owner)) return;
    if (_owner != null) _offer = RestoreOffer();
    _owner = owner;
    _navigation = navigation;
    final epoch = ++_epoch;
    ChatBackup.instance.start();
    MediaSync.instance
      ..onReconnect = (() => unawaited(RoomDelivery.instance.resume()))
      ..onResend = _resend
      ..bind(owner);
    unawaited(_restore(owner, epoch, revealed));
  }

  Future<void> _restore(String owner, int epoch, Future<void> revealed) async {
    await revealed;
    if (epoch != _epoch || !_current(owner)) return;
    try {
      if (await NChatService.instance.requiresSetup(owner)) return;
    } on Exception {
      // Never put a restore route over an unresolved registration checkpoint.
      return;
    } on HiveError {
      return;
    }
    final nav = _navigation?.currentState;
    if (epoch == _epoch && _current(owner) && nav != null && nav.mounted) {
      await _offerRestore(
        owner,
        nav,
        () => epoch == _epoch && _current(owner) && !_showing,
      );
    }
  }

  Future<void> registrationRestore(BuildContext context, String owner) {
    final nav = Navigator.of(context);
    return _offerRestore(
      owner,
      nav,
      () =>
          context.mounted &&
          owner == storageOwner &&
          owner == ChatService.instance.uid &&
          ModalRoute.of(context)?.isCurrent != false,
    );
  }

  Future<void> _offerRestore(
    String owner,
    NavigatorState nav,
    bool Function() valid,
  ) {
    final offer = _offer;
    return offer.offer(
      current: () => identical(_offer, offer) && valid() && nav.mounted,
      available: () => ChatBackup.instance.shouldOfferRestore(owner),
      present: () async {
        _showing = true;
        try {
          await nav.push<void>(
            MaterialPageRoute(
              builder: (_) => NChatLockGate(
                child: ChatBackupPage(restore: true, owner: owner),
              ),
            ),
          );
        } finally {
          _showing = false;
        }
      },
    );
  }

  Future<bool> _resend(String owner, String room, MediaEntry item) async {
    final nav = _navigation?.currentState;
    final guard = DeviceProtection.instance;
    bool allowed() =>
        _current(owner) &&
        guard.ready &&
        !guard.obscured &&
        !guard.locked(chat: true);
    if (!allowed() || _showing || nav == null || !nav.mounted) return false;
    final epoch = _epoch;
    final message = ChatMessage.fromMap(item.metadata, item.messageId);
    if (message.senderId != owner ||
        message.isHiddenFor(owner) ||
        message.deleted ||
        message.expiresAt != null)
      return false;
    _showing = true;
    try {
      final rooms = await ChatService.instance.cachedConversations();
      final chat = rooms
          .where((e) => e.id == room && e.participants.contains(owner))
          .firstOrNull;
      if (chat == null || !allowed() || !nav.mounted || epoch != _epoch)
        return false;
      final loc = AppLocalizations.of(nav.context);
      final label = [
        chat.name,
        message.extras['fileName'],
      ].whereType<String>().where((s) => s.isNotEmpty).join(' · ');
      final confirmed = await AppDialog.confirm(
        nav.context,
        title: loc.nxResendNow,
        body: '$label\n\n${loc.nxResendBody}',
        confirmLabel: loc.nxResendNow,
        cancelLabel: loc.ncCancel,
      );
      if (!allowed() || epoch != _epoch) return false;
      if (!confirmed) return true;
      return await RoomDelivery.instance.enqueue(
        room,
        PendingText(
          sender: owner,
          text: '',
          type: message.type,
          reply: null,
          replyName: '',
          localPath: item.file.path,
          original: true,
          extras: {
            for (final field in ['fileName', 'duration', 'waveform', 'subtype'])
              if (message.extras[field] != null) field: message.extras[field],
          },
        ),
      );
    } finally {
      _showing = false;
    }
  }
}
