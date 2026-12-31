import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:kumaanime/core/monetization/novaFunctions.dart'
    show NovaMemberException;
import 'package:collection/collection.dart';
import 'package:file_picker/file_picker.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/services.dart';
import 'package:hive/hive.dart' show HiveError;
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart' show DateFormat, NumberFormat;
import 'package:kumaanime/core/app/logging.dart';
import 'package:kumaanime/core/messages/attachmentModels.dart';
import 'package:kumaanime/core/messages/callModels.dart';
import 'package:kumaanime/core/messages/callService.dart';
import 'package:kumaanime/core/messages/chatService.dart';
import 'package:kumaanime/core/messages/chatTimeline.dart';
import 'package:kumaanime/core/messages/mediaUploadService.dart';
import 'package:kumaanime/core/messages/messageModels.dart';
import 'package:kumaanime/core/messages/nchatModels.dart';
import 'package:kumaanime/core/messages/supportChatService.dart';
import 'package:kumaanime/features/nchat/chat_info/widgets/links/link_preview.dart'
    show openNChatLink;
import 'package:kumaanime/features/nchat/chat_info/widgets/media/media_index.dart'
    show shareUri;
import 'package:kumaanime/features/nchat/calls/rooms/call_rooms.dart';
import 'package:kumaanime/features/nchat/chat_info/chat_info.dart';
import 'package:kumaanime/features/nchat/chat_info/widgets/media/media_actions.dart';
import 'package:kumaanime/features/nchat/chat_room/animations/message_animation.dart';
import 'package:kumaanime/features/nchat/chat_room/controllers/reactions.dart';
import 'package:kumaanime/features/nchat/chat_room/services/room_delivery.dart';
import 'package:kumaanime/features/nchat/media/nchat_media.dart';
import 'package:kumaanime/features/nchat/permissions/permission_sheet.dart';
import 'package:kumaanime/features/nchat/chat_room/widgets/attachments/attachment_menu.dart';
import 'package:kumaanime/features/nchat/chat_room/widgets/composer/composer.dart';
import 'package:kumaanime/features/nchat/stickers/stickers.dart';
import 'package:kumaanime/features/nchat/settings/security/device_protection.dart';
import 'package:kumaanime/features/nchat/chat_room/widgets/message_list.dart';
import 'package:kumaanime/features/nchat/chat_room/widgets/voice_notes/voice_notes.dart'
    show NChatVoiceQueue;
import 'package:kumaanime/features/nchat/forward/forward.dart';
import 'package:kumaanime/features/nchat/forward/forward_models.dart' show canForwardMessage;
import 'package:kumaanime/features/nchat/home/nchat_home.dart'
    show SavedMessages;
import 'package:kumaanime/features/nchat/settings/appearance/appearance.dart';
import 'package:kumaanime/features/nchat/settings/nchat_settings.dart';
import 'package:kumaanime/features/nchat/settings/security/protection.dart';
import 'package:kumaanime/features/nchat/settings/storage/downloads.dart';
import 'package:path_provider/path_provider.dart';
import 'package:kumaanime/core/messages/voiceNoteRecorder.dart';
import 'package:kumaanime/core/monetization/verifiedClaimService.dart';
import 'package:kumaanime/core/news/kaoriNews.dart';
import 'package:kumaanime/core/social/clanModels.dart';
import 'package:kumaanime/core/social/socialService.dart';
import 'package:kumaanime/core/social/userFields.dart';
import 'package:kumaanime/core/social/userIdentity.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/chat/conversation.dart';
import 'package:kumaanime/features/nchat/communities/space_board.dart';
import 'package:kumaanime/features/nchat/members/space_roles.dart'
    show canModerateMember;
import 'package:kumaanime/features/nchat/moderation/policy.dart';
import 'package:kumaanime/features/nchat/moderation/repository.dart';
import 'package:kumaanime/features/nchat/moderation/room_reason.dart';
import 'package:kumaanime/features/nchat/moderation/tools.dart';
import 'package:kumaanime/features/nchat/moderation/space_actions.dart'
    show spaceMemberMenu;
import 'package:kumaanime/features/nchat/repositories/board_reads.dart';
import 'package:kumaanime/features/nchat/widgets/room_members.dart';
import 'package:kumaanime/features/nchat/widgets/room_outbox.dart';
import 'package:kumaanime/features/nchat/widgets/room_pins.dart';
import 'package:kumaanime/features/nchat/widgets/room_search.dart';
import 'package:kumaanime/features/nchat/widgets/space_controls.dart'
    show spaceFailure;
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/logic/filmRepository.dart';
import 'package:kumaanime/ui/android/pages/film/androidFilmDetailPage.dart';
import 'package:kumaanime/ui/android/pages/messages/androidAttachMenuSheet.dart';
import 'package:kumaanime/ui/android/pages/messages/androidAttachmentSheet.dart';
import 'package:kumaanime/features/nchat/profile/profile.dart'
    show openNovaProfileLink;
import 'package:kumaanime/ui/android/pages/messages/androidChecklistComposerPage.dart';
import 'package:kumaanime/ui/android/pages/messages/androidClanDetailPage.dart';
import 'package:kumaanime/ui/android/pages/messages/androidClanInvitePage.dart';
import 'package:kumaanime/ui/android/pages/messages/androidCommunitySettingsPage.dart';
import 'package:kumaanime/features/nchat/location/location.dart';
import 'package:kumaanime/ui/android/pages/messages/androidNChatAccountPage.dart';
import 'package:kumaanime/ui/android/pages/messages/androidPinnedMessagesPage.dart';
import 'package:kumaanime/ui/android/pages/messages/androidPollComposerPage.dart';
import 'package:kumaanime/ui/android/pages/messages/androidUserProfileSheet.dart';
import 'package:kumaanime/ui/android/pages/messages/chatDiscussion.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatBubbles.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatChrome.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatEmojiPickerSheet.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatRichText.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatRoutes.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatTokens.dart';
import 'package:kumaanime/ui/android/pages/news/androidNewsPage.dart';
import 'package:kumaanime/ui/android/shell/androidRoutes.dart';
import 'package:kumaanime/ui/android/states/androidStateView.dart';
import 'package:kumaanime/ui/models/widgets/skeletons/skeletons.dart';
import 'package:kumaanime/ui/pages/info.dart';
import 'package:kumaanime/ui/pages/messages/messageWidgets/chatCommon.dart';
import 'package:material_ui/material_ui.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:url_launcher/url_launcher.dart';

class AndroidChatRoomPage extends StatefulWidget {
  final String conversationId;
  final Map<String, String> peerInfo;
  final NChatKind kind;
  final bool embedded;
  final VoidCallback? onClose;
  final VoidCallback? onShowProfile;
  final String? initialMessageId;

  const AndroidChatRoomPage({
    super.key,
    required this.conversationId,
    required this.peerInfo,
    this.kind = NChatKind.direct,
    this.embedded = false,
    this.onClose,
    this.onShowProfile,
    this.initialMessageId,
  });

  @override
  State<AndroidChatRoomPage> createState() =>
      kind == NChatKind.support || conversationId.startsWith('support_')
      ? _AndroidSupportRoomState()
      : _AndroidChatRoomPageState();
}

class _AndroidSupportRoomState extends State<AndroidChatRoomPage>
    with WidgetsBindingObserver {
  final _support = SupportChatService.instance;
  final _input = TextEditingController();
  final _scroll = ScrollController();
  StreamSubscription<SupportChatState>? _subscription;
  StreamSubscription<User?>? _authSubscription;
  final Map<String, ChatMessage> _messages = {};
  Conversation? _conversation;
  String? _sessionUid;
  Object? _stateError;
  Object? _sendError;
  Object? _readError;
  Object? _olderError;
  ({String path, MessageType type, String id, String text})? _pendingAttachment;
  String? _pendingUpload;
  VoiceNoteTake? _pendingVoice;
  final _greeting = GreetingStickerController();
  final _delivery = RoomDelivery.instance;
  RoomOutbox? _outbox;
  bool _restoring = true;
  String _pendingText = '';
  String _pendingId = '';
  String _lastReadMessageId = '';
  bool _loaded = false;
  bool _sending = false;
  bool _reading = false;
  bool _loadingOlder = false;
  bool _hasMore = false;
  bool _sessionChanged = false;
  bool _foreground = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _sessionUid = _support.uid;
    _bindDelivery();
    DeviceProtection.instance.addListener(_guardChanged);
    _authSubscription = FirebaseAuth.instance.authStateChanges().listen((user) {
      if (!mounted || user?.uid == _sessionUid) return;
      if (_sessionUid == null &&
          user != null &&
          _conversation == null &&
          !_loaded) {
        _sessionUid = user.uid;
        _bindDelivery();
        return;
      }
      _subscription?.cancel();
      _subscription = null;
      _deactivate();
      _detachDelivery();
      setState(() {
        _sessionChanged = true;
        _messages.clear();
        _stateError = const SupportChatException(
          'unauthenticated',
          'session_changed',
        );
        _loaded = true;
      });
    });
    _scroll.addListener(_onScroll);
    _listen();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _subscription?.cancel();
    DeviceProtection.instance.removeListener(_guardChanged);
    _authSubscription?.cancel();
    _deactivate();
    _detachDelivery();
    if (!_sending) unawaited(_pendingVoice?.discard());
    _scroll.dispose();
    _input.dispose();
    super.dispose();
  }

  void _bindDelivery() {
    final owner = _sessionUid;
    if (owner == null || _outbox != null) return;
    _outbox = _delivery.box(owner, widget.conversationId)..addListener(_deliveryChanged);
    unawaited(_delivery.resume().then((_) {
      if (!mounted || _sessionChanged) return;
      _delivery.acknowledge(_outbox!, _messages.values.toList());
      setState(() => _restoring = false);
    }));
  }

  void _deliveryChanged() {
    setState(() {});
    if (_stateError != null && _outbox?.snapshot.firstOrNull?.serverId != null) _listen();
  }

  void _detachDelivery() {
    _outbox?.removeListener(_deliveryChanged);
    if (_outbox != null) _delivery.detach(_sessionUid!, widget.conversationId);
    _outbox = null;
  }

  Future<bool> _sendGreeting(StickerModel sticker) async {
    if (_sending || _sessionChanged || !_unlocked || !_foreground ||
        _sessionUid != _support.uid || _messages.isNotEmpty) return false;
    return StickerSendService.enqueue(widget.conversationId, _sessionUid!, sticker);
  }

  Future<void> _openSupportAttachment(
    ChatMessage message,
    List<ChatMessage> messages,
  ) async {
    final room = _conversation;
    if (room == null ||
        _sessionChanged ||
        _sessionUid != _support.uid ||
        !_unlocked ||
        message.isHiddenFor(_sessionUid ?? '') ||
        message.deleted ||
        message.mediaUrl.isEmpty)
      return;
    if (message.type == MessageType.file) {
      await openDownloaded(
        context,
        NChatDownloads.instance.task(room.id, message),
      );
      return;
    }
    await NChatMediaViewer.open(
      context,
      room: room,
      messages: messages,
      initial: message,
      tagFor: (item) => 'media:${room.id}:${item.id}',
    );
  }

  void _guardChanged() {
    if (_unlocked && _foreground) {
      _listen();
    } else {
      _deactivate();
    }
  }

  void _deactivate() {
    if (_support.activeConversationId == widget.conversationId) {
      _support.activeConversationId = null;
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    if (state == AppLifecycleState.resumed) {
      _listen();
    } else {
      _subscription?.cancel();
      _subscription = null;
      _deactivate();
    }
  }

  void _listen() {
    if (_sessionChanged) return;
    _subscription?.cancel();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted &&
          _foreground &&
          _unlocked &&
          ModalRoute.of(context)?.isCurrent == true) {
        _support.activeConversationId = widget.conversationId;
      }
    });
    _subscription = _support
        .watchState(widget.conversationId)
        .listen(
          _acceptState,
          onError: (Object error) {
            if (!mounted) return;
            setState(() {
              _stateError = error;
              _loaded = true;
            });
          },
        );
  }

  void _acceptState(SupportChatState state) {
    if (!mounted || _sessionChanged) return;
    final firstPage = _conversation == null;
    final previousLatest = _conversation?.lastMessageAt;
    final gap =
        state.messages.length == SupportChatService.pageSize &&
        previousLatest != null &&
        previousLatest.isBefore(state.messages.last.createdAt!);
    setState(() {
      _sessionUid ??= _support.uid;
      _bindDelivery();
      if (gap) _messages.clear();
      _conversation = state.conversation;
      for (final message in state.messages) {
        _messages[message.id] = message;
      }
      if (firstPage || gap) {
        _hasMore = state.messages.length == SupportChatService.pageSize;
      }
      _loaded = true;
      _stateError = null;
    });
    final latest = state.messages.firstOrNull?.id ?? '';
    if (_outbox case final box?) _delivery.acknowledge(box, state.messages);
    if (_pendingAttachment case final pending?
        when state.messages.any(
          (m) =>
              m.id == 'support-message-${pending.id}' &&
              m.senderId == _sessionUid,
        )) {
      _pendingAttachment = null;
      _pendingUpload = null;
      _sendError = null;
      unawaited(_pendingVoice?.discard());
      _pendingVoice = null;
    }
    final visible =
        _foreground && _unlocked && ModalRoute.of(context)?.isCurrent == true;
    if (visible) {
      _support.activeConversationId = widget.conversationId;
    } else {
      _deactivate();
    }
    if (visible &&
        !_reading &&
        (_readError != null ||
            latest != _lastReadMessageId ||
            (state.conversation.unread[_sessionUid] ?? 0) > 0)) {
      unawaited(_markRead(latest));
    }
  }

  Future<void> _markRead(String latest) async {
    _reading = true;
    try {
      await _support.markRead(widget.conversationId);
      if (!mounted || _sessionChanged) return;
      setState(() {
        _lastReadMessageId = latest;
        _readError = null;
      });
    } catch (error) {
      if (mounted) setState(() => _readError = error);
    } finally {
      _reading = false;
    }
  }

  Future<void> _refresh() async {
    if (_sessionChanged) return;
    _listen();
  }

  void _onScroll() {
    if (_scroll.hasClients &&
        _scroll.position.pixels > _scroll.position.maxScrollExtent - 160 &&
        _hasMore &&
        !_loadingOlder &&
        _olderError == null) {
      unawaited(_loadOlder());
    }
  }

  Future<void> _loadOlder() async {
    if (_loadingOlder || _sessionChanged || _messages.isEmpty) return;
    final ordered = _messages.values.toList()
      ..sort(SupportChatService.compareMessages);
    setState(() {
      _loadingOlder = true;
      _olderError = null;
    });
    try {
      final page = await _support.state(
        widget.conversationId,
        before: ordered.last.createdAt,
      );
      if (!mounted || _sessionChanged) return;
      setState(() {
        for (final message in page.messages) {
          _messages[message.id] = message;
        }
        _hasMore = page.messages.length == SupportChatService.pageSize;
      });
    } catch (error) {
      if (mounted) setState(() => _olderError = error);
    } finally {
      if (mounted) setState(() => _loadingOlder = false);
    }
  }

  Future<void> _send([String? submitted]) async {
    final attachment = _pendingAttachment;
    if (attachment != null) {
      await _sendSupportFile(
        attachment.path,
        attachment.type,
        text: attachment.text,
      );
      return;
    }
    final typed = submitted?.trim() ?? '';
    final text = typed.isNotEmpty ? typed : _pendingText;
    if (_sending || _sessionChanged || text.isEmpty) return;
    if (_pendingId.isEmpty || text != _pendingText) {
      _pendingText = text;
      _pendingId =
          'support-${DateTime.now().microsecondsSinceEpoch}-'
          '${math.Random.secure().nextInt(0x7fffffff)}';
    }
    setState(() {
      _sending = true;
      _sendError = null;
    });
    try {
      await _support.sendText(
        widget.conversationId,
        clientMessageId: _pendingId,
        text: _pendingText,
      );
      if (!mounted || _sessionChanged) return;
      _pendingId = '';
      _pendingText = '';
      _listen();
      if (_scroll.hasClients) _scroll.jumpTo(0);
    } catch (error) {
      if (mounted && _pendingId.isNotEmpty) setState(() => _sendError = error);
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  String _supportMime(String path, MessageType type) {
    final extension = path.contains('.')
        ? path.split('.').last.toLowerCase()
        : '';
    return switch (extension) {
      'jpg' || 'jpeg' => 'image/jpeg',
      'png' => 'image/png',
      'gif' => 'image/gif',
      'webp' => 'image/webp',
      'mp4' when type == MessageType.video => 'video/mp4',
      'mp4' when type == MessageType.audio => 'audio/mp4',
      'mov' => 'video/quicktime',
      'webm' => 'video/webm',
      'mkv' => 'video/x-matroska',
      'aac' => 'audio/aac',
      'ogg' || 'opus' => 'audio/ogg',
      'wav' => 'audio/wav',
      'm4a' => 'audio/mp4',
      'mp3' => 'audio/mpeg',
      'pdf' => 'application/pdf',
      'txt' || 'srt' || 'ass' => 'text/plain',
      'csv' => 'text/csv',
      'json' => 'application/json',
      'zip' => 'application/zip',
      'rar' => 'application/vnd.rar',
      '7z' => 'application/x-7z-compressed',
      'apk' => 'application/vnd.android.package-archive',
      'doc' => 'application/msword',
      'xls' => 'application/vnd.ms-excel',
      'ppt' => 'application/vnd.ms-powerpoint',
      'docx' => 'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
      'xlsx' =>
        'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
      'pptx' => 'application/vnd.openxmlformats-officedocument.presentationml.presentation',
      _ => 'application/octet-stream',
    };
  }

  MessageType _supportType(String path) {
    final extension = path.contains('.')
        ? path.split('.').last.toLowerCase()
        : '';
    if (const {'jpg', 'jpeg', 'png', 'gif', 'webp'}.contains(extension)) {
      return MessageType.image;
    }
    if (const {'mp4', 'mov', 'webm', 'mkv'}.contains(extension)) {
      return MessageType.video;
    }
    if (const {'aac', 'ogg', 'opus', 'wav', 'm4a', 'mp3'}.contains(extension)) {
      return MessageType.audio;
    }
    return MessageType.file;
  }

  Future<void> _sendSupportFile(
    String path,
    MessageType type, {
    String text = '',
  }) async {
    if (_sending || _sessionChanged || !_unlocked) return;
    final loc = AppLocalizations.of(context);
    final file = File(path);
    if (!await file.exists()) {
      if (!mounted) return;
      setState(() {
        _pendingAttachment = null;
        _pendingUpload = null;
        _sendError = null;
      });
      AppNotification.error(loc.msgUploadFailed);
      return;
    }
    if (!mounted || _sessionChanged) return;
    setState(() {
      _sending = true;
      _sendError = null;
    });
    try {
      final cap = switch (type) {
        MessageType.image => ChatMediaKind.image.maxBytes,
        MessageType.video => ChatMediaKind.video.maxBytes,
        MessageType.audio => ChatMediaKind.audio.maxBytes,
        _ => ChatMediaKind.document.maxBytes,
      };
      if (await file.length() > cap) {
        if (mounted) AppNotification.warning(loc.ncFileTooBig);
        return;
      }
      if (!mounted || _sessionChanged) return;
      final stamp = _pendingAttachment?.id ?? PendingText.newId();
      _pendingAttachment = (path: path, type: type, id: stamp, text: text);
      if (_pendingUpload == null) {
        final upload = await _support.upload(
          widget.conversationId,
          clientUploadId: 'support-upload-$stamp',
          type: type,
          name: path.split(RegExp(r'[\\/]')).last,
          mimeType: _supportMime(path, type),
          data: base64Encode(await file.readAsBytes()),
        );
        if (!mounted || _sessionChanged) return;
        _pendingUpload = upload.uploadId;
      }
      final note = _pendingVoice?.path == path ? _pendingVoice : null;
      await _support.sendText(
        widget.conversationId,
        clientMessageId: 'support-message-$stamp',
        text: text,
        type: type,
        uploadId: _pendingUpload,
        durationMs: note?.durationMs ?? 0,
        waveform: note?.waveform ?? const [],
      );
      if (!mounted || _sessionChanged) return;
      _pendingAttachment = null;
      _pendingUpload = null;
      if (_pendingVoice case final voice? when voice.path == path) {
        _pendingVoice = null;
        unawaited(voice.discard());
      }
      _listen();
      if (_scroll.hasClients) _scroll.jumpTo(0);
    } catch (error) {
      if (mounted) setState(() => _sendError = error);
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _supportCamera() async {
    final loc = AppLocalizations.of(context);
    try {
      if (!await NChatPermissionSheet.camera(context) || !mounted || _sessionChanged) return;
      final picked = await ImagePicker().pickImage(
        source: ImageSource.camera,
        requestFullMetadata: false,
        imageQuality: 90,
      );
      if (picked == null || !mounted) return;
      await _sendSupportFile(picked.path, MessageType.image);
    } catch (error) {
      Logs.messages.log('support camera failed: $error');
      AppNotification.error(loc.msgUploadFailed);
    }
  }

  Future<void> _supportAttach() async {
    final picked = await FilePicker.pickFile();
    final path = picked?.path;
    if (path == null || !mounted) return;
    await _sendSupportFile(path, _supportType(path));
  }

  Future<void> _supportVoice(VoiceNoteTake take) async {
    _pendingVoice = take;
    await _sendSupportFile(take.path, MessageType.audio);
    if (_pendingAttachment == null && _pendingVoice == take) {
      _pendingVoice = null;
      await take.discard();
    }
  }

  Widget _errorBanner(
    AppLocalizations loc,
    Object error,
    Future<void> Function() retry, {
    bool sending = false,
  }) {
    final diagnostic =
        error is SupportChatException && error.code == 'permission-denied'
        ? loc.roomUnavailable
        : loc.ncChatSyncFailed;
    return Semantics(
      liveRegion: true,
      child: AppSurface(
        color: AppTokens.warningSoft,
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              sending ? loc.msgSendFailed : loc.supportChatUnavailable,
              style: AppTypography.bodyStrong,
            ),
            const SizedBox(height: AppSpacing.xs),
            SelectableText(diagnostic, style: AppTypography.caption),
            if (!_sessionChanged)
              TextButton(
                onPressed: _sending ? null : retry,
                child: Text(
                  _pendingAttachment != null && sending
                      ? loc.roomRetryAttachment
                      : loc.retry,
                ),
              ),
            if (sending && _pendingAttachment != null && !_sending)
              TextButton(
                onPressed: () => setState(() {
                  _pendingAttachment = null;
                  _pendingUpload = null;
                  unawaited(_pendingVoice?.discard());
                  _pendingVoice = null;
                  _sendError = null;
                }),
                child: Text(loc.ncCancel),
              ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final staged = _outbox?.snapshot.firstOrNull;
    final messages = [
      ..._messages.values,
      if (staged != null && !staged.saving) staged.message,
    ]..sort(SupportChatService.compareMessages);
    final requesterId = widget.peerInfo['requesterId'] ?? '';
    final attachment = _pendingAttachment;
    final title = requesterId.isNotEmpty
        ? (widget.peerInfo['nickname'] ?? loc.supportChatTitle)
        : (_conversation?.name ??
              widget.peerInfo['nickname'] ??
              loc.supportChatTitle);
    final error = _sendError ?? _stateError ?? _readError;
    return NChatLockGate(
      child: Scaffold(
        backgroundColor: context.appColors.background,
        body: Column(
          children: [
            NChatFloatingHeader(
              title: title,
              subtitle:
                  _conversation?.description ??
                  widget.peerInfo['description'] ??
                  '',
              avatar: requesterId.isNotEmpty
                  ? (widget.peerInfo['avatar'] ?? '')
                  : (_conversation?.avatar ?? widget.peerInfo['avatar'] ?? ''),
              userId: requesterId.isEmpty ? null : requesterId,
              verified: requesterId.isEmpty && (_conversation?.verified ?? true),
              onBack: () => Navigator.of(context).maybePop(),
            ),
            Expanded(
              child: NChatConversationTransition(
                child: !_loaded || (_restoring && _stateError == null && messages.isEmpty)
                    ? const ChatMessagesSkeleton()
                    : messages.isEmpty
                    ? (_stateError != null && _conversation == null
                        ? const SizedBox.shrink()
                        : NChatEmptyConversation(
                            controller: _greeting,
                            room: widget.conversationId,
                            displayName: title,
                            haptics: NChatSettings.instance.flag('haptics', room: widget.conversationId),
                            onSend: _sessionChanged || _pendingAttachment != null ||
                                    _pendingText.isNotEmpty || _sending ? null : _sendGreeting,
                          ))
                    : NChatVoiceQueue(
                      conversationId: widget.conversationId,
                      messages: messages,
                      child: ListView.builder(
                        controller: _scroll,
                        reverse: true,
                        keyboardDismissBehavior:
                            ScrollViewKeyboardDismissBehavior.onDrag,
                        padding: const EdgeInsets.symmetric(
                          vertical: AppSpacing.sm,
                        ),
                        itemCount:
                            messages.length +
                            (_hasMore || _olderError != null ? 1 : 0),
                        itemBuilder: (context, index) {
                          if (index == messages.length) {
                            if (_olderError != null) {
                              return _errorBanner(
                                loc,
                                _olderError!,
                                _loadOlder,
                              );
                            }
                            return Center(
                              child: _loadingOlder
                                  ? const Padding(
                                      padding: EdgeInsets.all(AppSpacing.md),
                                      child: CircularProgressIndicator(),
                                    )
                                  : TextButton(
                                      onPressed: _loadOlder,
                                      child: Text(loc.roomMore),
                                    ),
                            );
                          }
                          final message = messages[index];
                          if (staged != null && message == staged.message) {
                            return NChatMessageAnimation(
                              key: ValueKey(message.id), mine: true, enter: !staged.failed && !staged.waiting,
                              removing: false,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.end,
                                children: [
                                  NChatBubble(message: message, conversationId: widget.conversationId,
                                    mine: true, delivery: _pendingStatus(staged)),
                                  if (staged.failed || staged.waiting)
                                    _PendingActions(room: widget.conversationId, item: staged, canRetry: !_sessionChanged),
                                ],
                              ),
                            );
                          }
                          final mine = message.senderId == _sessionUid;
                          final sender =
                              message.extras['senderName']?.toString() ?? '';
                          final previousDate = index + 1 < messages.length
                              ? messages[index + 1].createdAt
                              : null;
                          final showDate =
                              previousDate == null ||
                              !DateUtils.isSameDay(
                                message.createdAt,
                                previousDate,
                              );
                          return Column(
                            key: ValueKey(message.id),
                            children: [
                              if (showDate)
                                NChatDateChip(
                                  DateFormat.yMMMd(loc.localeName)
                                      .format(message.createdAt!.toLocal()),
                                ),
                              NChatBubble(
                                message: message,
                                mine: mine,
                                delivery: nchatReceipt(_conversation!, message.senderId, message.createdAt),
                                myUid: _sessionUid ?? '',
                                conversationId: widget.conversationId,
                                showSender: !mine,
                                senderName: sender.isEmpty ? title : sender,
                                senderRole:
                                    message.extras['senderRole']?.toString() ??
                                    '',
                                canPlayVoice:
                                    !_sessionChanged &&
                                    message.mediaUrl.isNotEmpty,
                                onTapImage: () =>
                                    _openSupportAttachment(message, messages),
                                onOpenAttachment: () =>
                                    _openSupportAttachment(message, messages),
                              ),
                            ],
                          );
                        },
                      ),
                    ),
              ),
            ),
            if (attachment != null && _sending)
              LinearProgressIndicator(semanticsLabel: loc.msgUploading),
            if (error != null)
              _errorBanner(
                loc,
                error,
                _sendError != null ? _send : _refresh,
                sending: _sendError != null,
              ),
            NChatMessageComposer(
              controller: _input,
              hint: loc.msgInputHint,
              onSend: (text) => _send(text),
              onCamera: _supportCamera,
              onAttach: _supportAttach,
              onVoiceNote: _supportVoice,
              onVoiceFailed: AppNotification.error,
              enabled:
                  !_sending && !_sessionChanged && _pendingAttachment == null,
              maxLength: SupportChatService.textLimit,
            ),
          ],
        ),
      ),
    );
  }
}

bool get _unlocked {
  final guard = DeviceProtection.instance;
  return guard.ready &&
      !guard.obscured &&
      !guard.locked(chat: true) &&
      !guard.locked(chat: false);
}

Future<void> _removeTemporary(String path) async {
  try {
    await File(path).delete();
  } on FileSystemException catch (error) {
    Logs.messages.log('Temporary file cleanup: ${error.runtimeType}');
  }
}

class _AndroidChatRoomPageState extends State<AndroidChatRoomPage>
    with WidgetsBindingObserver {
  static const List<String> _quickReactions = [
    '👍',
    '❤️',
    '😂',
    '😮',
    '😢',
    '🔥',
  ];

  final ChatService _chat = ChatService.instance;
  final ScrollController _scrollController = ScrollController();
  late final _composer = RoomComposer(
    input: NChatRichTextController(),
    isCurrent: () => _current,
    canType: () => _active && _canPost && _flag('typing'),
    canDraft: () => _flag('autoDraft'),
    saveDraft: _saveDraft,
    setTyping: (typing) => _chat.setTyping(widget.conversationId, typing),
    saveEdit: (id, text) => _chat.editMessage(widget.conversationId, id, text),
  );
  final GlobalKey _menuAnchorKey = GlobalKey();
  final Map<String, BuildContext> _bubbleAnchors = {};
  final _room = ValueNotifier<Conversation?>(null);
  final _messagesChanged = ValueNotifier(0);
  final _headerChanged = ValueNotifier(0);
  final _unread = ValueNotifier(0);
  final _delivery = RoomDelivery.instance;
  late final _outbox = _delivery.box(_myUid, widget.conversationId);
  final _greeting = GreetingStickerController();
  bool _restoring = true;
  bool _cachedEmpty = false;
  final _settings = NChatSettings.instance;
  late final _roomPreferences = Listenable.merge([
    for (final key in const [
      'swipeReply',
      'doubleTap',
      'typing',
      'sendOnEnter',
      'quickReaction',
      'haptics',
      'autoDraft',
      'showUnread',
      'autoGif',
      'linkPreview',
      'nickname',
      'appearance',
      'autoWifi',
      'autoMobile',
      'autoRoaming',
      'lowBandwidth',
      'dataSaver',
      'thumbnailQuality',
    ])
      _settings.changes(key),
  ]);
  bool _flag(String key) => _settings.flag(key, room: widget.conversationId);
  String _setting(String key) =>
      _settings.text(key, room: widget.conversationId);
  final _reactions = <String, ReactionController>{};
  final _removing = <String>{};
  Timer? _reconnect;
  Timer? _restriction;
  Timer? _recordingPulse;
  int _failures = 0;
  bool _recording = false;
  bool _pinExpanded = false;
  bool _pasting = false;
  int _styleVersion = 0;
  late final _members = RoomMembers(_chat.watchMemberCards);
  late final _pins = RoomPins(
    (ids) => _chat.watchPinnedMessages(widget.conversationId, ids),
  );
  late final _quotes = RoomPins(
    (ids) => _chat.watchPinnedMessages(widget.conversationId, ids),
  );
  List<String> _quoteIds = const [];
  final _pinnedCursor = ValueNotifier(0);
  late final _pinChanges = Listenable.merge([_pins, _pinnedCursor]);
  late final _headerChanges = Listenable.merge([
    _headerChanged,
    _members.online,
    _members.directory,
  ]);
  late final _timelineChanges = Listenable.merge([
    _messagesChanged,
    _members.directory,
    _outbox,
    _quotes,
  ]);
  late final _retryChanges = Listenable.merge([_composer.input, _composer]);
  bool _pinListOpen = false;
  bool _evicted = false;
  bool _closeScheduled = false;
  bool _tickers = false;
  bool get _group =>
      widget.kind == NChatKind.group || widget.kind == NChatKind.channel;
  bool get _muted => _group && _conversation.isRestricted(_myUid);
  bool get _canPost =>
      _current &&
      _timeline != null &&
      (_group
          ? _conversation.canPost(_myUid)
          : !_blockedByPeer && !_chat.blocked.contains(_peerUid));
  bool get _canPin => _current && _conversation.canPinInRoom(_myUid);

  ChatTimeline? _timeline;
  StreamSubscription<User?>? _auth;
  late final String _myUid;
  bool _foreground = true;
  bool _visible = false;
  bool _reading = false;
  bool _readScheduled = false;
  bool _revoked = false;
  String? _jumpTarget;
  Timer? _activityExpiry;
  bool get _current =>
      mounted && !_revoked && _myUid.isNotEmpty && _myUid == _chat.uid;
  bool get _active => _current && _visible && _foreground && _unlocked;
  bool get _atBottom =>
      !_scrollController.hasClients || _scrollController.position.pixels <= 32;
  StreamSubscription<Conversation?>? _convSub;
  StreamSubscription<Map<String, dynamic>?>? _presenceSub;
  StreamSubscription<bool>? _blockSub;
  Timer? _loadedFallback;
  Timer? _highlightTimer;

  Map<String, dynamic>? _peerPresence;
  Map<String, String>? _livePeer;
  RoomSender? _ownSender;
  Map<String, String> get _peer => _livePeer ?? widget.peerInfo;
  Conversation _conversation = const Conversation(id: '', participants: []);

  bool get _loadingOlder => _timeline?.loading == true && _timeline!.loaded;
  bool get _emptyHistory => _timeline?.confirmedEmpty == true ||
      _failed && _cachedEmpty && _timeline?.loaded == false &&
      (_conversation.clearedFor(_myUid) || _conversation.lastMessageId.isEmpty && _conversation.lastSenderId.isEmpty);
  bool _blockedByPeer = false;
  bool _attachmentsOpen = false;
  final FocusNode _inputFocus = FocusNode();
  bool _failed = false;
  final ValueNotifier<bool> _showJumpFab = ValueNotifier<bool>(false);
  bool _selecting = false;

  final Set<String> _selected = {};
  final Map<String, Map<String, String>> _mediaSenderProfiles = {};
  String _highlightId = '';
  int _initialUnread = -1;
  String _unreadAnchorId = '';
  bool _openingMedia = false;

  String get _peerUid =>
      widget.peerInfo['uid'] ?? _conversation.otherParticipant(_myUid);

  String get _peerName {
    final custom = _setting('nickname').trim();
    if (custom.isNotEmpty) return custom;
    for (final key in const ['nickname', 'displayName', 'username']) {
      final name = _peer[key]?.trim();
      if (name != null && name.isNotEmpty) return name;
    }
    return '?';
  }

  String get _roomTitle => _group && _setting('nickname').trim().isEmpty && _conversation.name.isNotEmpty
      ? _conversation.name : _peerName;

  bool get _peerVerified => _peerPresence == null
      ? _peer['verified'] == 'true'
      : UserIdentity.isVerified(_peerPresence!);

  bool get _peerIsBot => _peerUid == VerifiedClaimService.botUid;

  String get _peerClanTag {
    final data = _peerPresence;
    if (data == null) return _peer['clanTag'] ?? '';
    return UserRead.str(data, 'clanId').isEmpty
        ? ''
        : UserRead.str(data, 'clanTag');
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    _foreground = lifecycle == null || lifecycle == AppLifecycleState.resumed;
    _myUid = _chat.uid ?? '';
    _jumpTarget = (widget.initialMessageId ?? '').isNotEmpty
        ? widget.initialMessageId
        : null;
    _conversation = Conversation(
      id: widget.conversationId,
      kind: widget.kind.name,
      participants: _group ? const [] : [_myUid, widget.peerInfo['uid'] ?? ''],
    );
    _scrollController.addListener(_onScroll);
    _inputFocus.addListener(_onFocus);
    if (!_current) {
      _revoked = true;
      return;
    }
    _auth = FirebaseAuth.instance.userChanges().listen((user) {
      if (user == null || user.isAnonymous || user.uid != _myUid) _revoke();
    });
    _roomPreferences.addListener(_onSettings);
    if (!_group) SocialService.instance.profileNotifier.addListener(_ownChanged);
    DeviceProtection.instance.addListener(_syncVisibility);
    unawaited(_restoreDelivery());
    _restoreDraft();
    _subscribe();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _tickers = TickerMode.valuesOf(context).enabled;
    _visible = _tickers && (ModalRoute.isCurrentOf(context) ?? true);
    _syncVisibility();
    _closeEvictedRoom();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    if (!_foreground) _composer.flushDraft();
    _syncVisibility();
    if (_active) {
      _headerChanged.value++;
      if (_failed) _retry();
    }
  }

  void _ownChanged() {
    if (!_current) return;
    _ownSender = null;
    setState(() => _styleVersion++);
  }

  void _onSettings() {
    if (!_current) return;
    _unread.value = _flag('showUnread') ? _conversation.unread[_myUid] ?? 0 : 0;
    if (!_flag('typing')) {
      _composer.stopTyping();
      _setRecording(false);
    }
    _styleVersion++;
    setState(() {});
  }

  void _setRecording(bool value) {
    _recordingPulse?.cancel();
    final enabled = value && _active && _canPost && _flag('typing');
    if (enabled) {
      _recordingPulse = Timer.periodic(const Duration(seconds: 3), (_) {
        if (_active && _canPost) {
          unawaited(_chat.setRecording(widget.conversationId, true));
        } else {
          _setRecording(false);
        }
      });
    }
    if (_recording == enabled) return;
    _recording = enabled;
    if (_current) unawaited(_chat.setRecording(widget.conversationId, enabled));
  }

  void _scheduleReconnect() {
    if (!_active || _reconnect?.isActive == true) return;
    _failures = math.min(_failures + 1, 6);
    _reconnect = Timer(Duration(seconds: 1 << _failures), () {
      if (_active && _failed) _retry();
    });
  }

  void _syncVisibility() {
    _syncRoomStreams();
    if (_active) {
      _expireActivity();
      if (_failed) _scheduleReconnect();
      _chat.activeConversationId = widget.conversationId;
      _scheduleRead();
    } else {
      if (_chat.activeConversationId == widget.conversationId)
        _chat.activeConversationId = null;
      _activityExpiry?.cancel();
      _composer.stopTyping();
      _setRecording(false);
    }
  }

  void _syncRoomStreams() {
    final active =
        _current &&
        _unlocked &&
        _foreground &&
        (_tickers || _pinListOpen) &&
        _room.value != null;
    if (_group) _members.sync(_conversation.participants, active: active);
    _quotes.sync(_quoteIds, _conversation.clearedAt[_myUid], active: active);
    _pins.sync(
      _conversation.pinnedMessageIds,
      _conversation.clearedAt[_myUid],
      active: active,
    );
    if (_group || _peerUid.isEmpty) return;
    if (!active) {
      _presenceSub?.cancel();
      _presenceSub = null;
      _blockSub?.cancel();
      _blockSub = null;
      return;
    }
    _blockSub ??= _chat
        .watchBlockedBy(_peerUid)
        .listen(
          (blocked) {
            if (!_current || blocked == _blockedByPeer) return;
            if (blocked) {
              _composer.stopTyping();
              _inputFocus.unfocus();
              _attachmentsOpen = false;
            }
            setState(() => _blockedByPeer = blocked);
          },
          onError: (Object error) {
            if (!_current) return;
            if (error is FirebaseException &&
                error.code == 'permission-denied') {
              setState(() => _blockedByPeer = true);
            }
            Logs.messages.log('Block status unavailable: ${error.runtimeType}');
          },
        );
    _presenceSub ??= _chat
        .watchPresence(
          _peerUid,
          onCard: (card) {
            if (!_current || _peerUid != card['uid']) return;
            final previous = _peer;
            _livePeer = card;
            if (previous['nickname'] != card['nickname'] ||
                previous['username'] != card['username'] ||
                previous['verified'] != card['verified'] ||
                previous['clanTag'] != card['clanTag'] ||
                previous['avatar'] != card['avatar'] ||
                previous['frame'] != card['frame'] ||
                previous['decoration'] != card['decoration']) {
              _styleVersion++;
              setState(() {});
            }
          },
        )
        .listen(
          (data) {
            if (!_current) return;
            _peerPresence = data;
            _headerChanged.value++;
            _expireActivity();
          },
          onError: (Object error) {
            if (!_current) return;
            _peerPresence = null;
            _livePeer = {'uid': _peerUid, 'nickname': _peerName};
            setState(() => _styleVersion++);
            _headerChanged.value++;
          },
        );
  }

  void _evict() {
    if (!mounted || _evicted) return;
    _evicted = true;
    _revoke();
    _closeEvictedRoom();
  }

  // A leave response can race a permission-denied snapshot. Never pop the
  // settings route (or the next room) on behalf of the revoked chat.
  void _closeEvictedRoom() {
    if (!_evicted || _closeScheduled || !_visible) return;
    _closeScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _closeScheduled = false;
      if (mounted && _visible && (ModalRoute.of(context)?.isCurrent ?? true))
        _close();
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  void _onFocus() {
    if (!_inputFocus.hasFocus) {
      _composer.stopTyping();
      return;
    }
    if (_attachmentsOpen) setState(() => _attachmentsOpen = false);
    if (_atBottom && _jumpTarget == null) _jumpToBottom();
  }

  void _close() {
    if (!mounted) return;
    final close = widget.onClose;
    if (close != null) {
      close();
    } else {
      Navigator.of(context).maybePop();
    }
  }

  void _revoke() {
    if (!mounted || _revoked) return;
    _revoked = true;
    _room.value = null;
    _composer.revoke();
    _unsubscribe();
    _syncVisibility();
    setState(() {});
  }

  void _unsubscribe() {
    _loadedFallback?.cancel();
    _activityExpiry?.cancel();
    _convSub?.cancel();
    _presenceSub?.cancel();
    _presenceSub = null;
    _blockSub?.cancel();
    _blockSub = null;
    _timeline?.dispose();
    _timeline = null;
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _visible = false;
    _tickers = false;
    _pinListOpen = false;
    _syncVisibility();
    _auth?.cancel();
    _unsubscribe();
    _roomPreferences.removeListener(_onSettings);
    if (!_group) SocialService.instance.profileNotifier.removeListener(_ownChanged);
    DeviceProtection.instance.removeListener(_syncVisibility);
    _recordingPulse?.cancel();
    _restriction?.cancel();
    _reconnect?.cancel();
    for (final reaction in _reactions.values) {
      reaction.dispose();
    }
    _delivery.detach(_myUid, widget.conversationId);
    _highlightTimer?.cancel();
    _scrollController.removeListener(_onScroll);
    _scrollController.dispose();
    _showJumpFab.dispose();
    _members.dispose();
    _pins.dispose();
    _quotes.dispose();
    _room.dispose();
    _messagesChanged.dispose();
    _headerChanged.dispose();
    _unread.dispose();
    _pinnedCursor.dispose();
    _composer.dispose();
    _inputFocus.dispose();
    super.dispose();
  }

  Future<void> _restoreDelivery() async {
    await _delivery.resume();
    if (!_current) return;
    _delivery.acknowledge(_outbox, _allMessages());
    if (_restoring) {
      setState(() => _restoring = false);
    } else {
      _messagesChanged.value++;
    }
  }

  void _startTimeline(DateTime? cutoff) {
    _timeline?.dispose();
    _cachedEmpty = false;
    final timeline = _timeline = _chat.timeline(widget.conversationId, clearedAt: cutoff);
    timeline.addListener(_onTimeline);
    timeline.start(cached: _chat.cachedMessages(widget.conversationId, onEmpty: () {
      if (!_current || timeline != _timeline || timeline.loaded) return;
      _cachedEmpty = true;
      if (_failed) _messagesChanged.value++;
    }));
  }

  Future<void> _restoreDraft() async {
    try {
      await _composer.restore(
        _chat.loadPrefs().then(
          (_) => _current ? _chat.draftOf(widget.conversationId) : '',
        ),
      );
    } on HiveError catch (error) {
      _draftError(error, reading: true);
    } on IOException catch (error) {
      _draftError(error, reading: true);
    }
  }

  Future<void> _saveDraft(String value) async {
    if (!_current) return;
    try {
      await _chat.setDraft(widget.conversationId, value);
    } on HiveError catch (error) {
      _draftError(error);
    } on IOException catch (error) {
      _draftError(error);
    }
  }

  void _draftError(Object error, {bool reading = false}) {
    Logs.messages.log('Draft storage: ${error.runtimeType}');
    if (!_current) return;
    final loc = AppLocalizations.of(context);
    AppNotification.error(reading ? loc.roomDraftReadFailed : loc.roomDraftFailed);
  }

  void _subscribe() {
    _loadedFallback?.cancel();
    _convSub?.cancel();
    _loadedFallback = Timer(const Duration(seconds: 10), () {
      if (!_current ||
          _timeline?.loaded == true && _timeline?.fromCache == false)
        return;
      setState(() => _failed = true);
      _scheduleReconnect();
    });
    if (_room.value == null) unawaited(_restoreRoom());
    _convSub = _chat
        .watchConversation(widget.conversationId)
        .listen(
          (conv) {
            if (!_current) return;
            if (conv == null ||
                conv.isHiddenFor(_myUid) ||
                !conv.participants.contains(_myUid) ||
                conv.kind == 'support' ||
                (conv.kind == 'direct') == _group) {
              _evict();
              return;
            }
            final previous = _conversation;
            final firstLive = _room.value == null;
            final couldPost = _canPost;
            final wasMuted = _muted;
            final cutoff = conv.clearedAt[_myUid];
            final reset = _timeline == null || cutoff != _timeline!.clearedAt;
            if (reset) {
              _startTimeline(cutoff);
              _unreadAnchorId = '';
              _initialUnread = conv.unread[_myUid] ?? 0;
            }
            const strings = ListEquality<String>();
            const maps = MapEquality<String, DateTime>();
            final membersChanged = !strings.equals(
              previous.participants,
              conv.participants,
            );
            if (!strings.equals(
              previous.pinnedMessageIds,
              conv.pinnedMessageIds,
            ))
              _pinnedCursor.value = 0;
            _conversation = conv;
            _restriction?.cancel();
            final restriction = conv.restrictedUntil[_myUid];
            if (restriction != null && restriction.isAfter(DateTime.now())) {
              _restriction = Timer(restriction.difference(DateTime.now()), () {
                if (_current) setState(() {});
              });
            }
            _room.value = conv;
            final unread = conv.unread[_myUid] ?? 0;
            _unread.value = _flag('showUnread') ? unread : 0;
            if (_initialUnread > 0 && unread == 0) {
              _initialUnread = 0;
              _unreadAnchorId = '';
              _messagesChanged.value++;
            }
            _syncRoomStreams();
            if (firstLive ||
                reset ||
                couldPost != _canPost ||
                wasMuted != _muted) {
              if (!_canPost) {
                _composer.stopTyping();
                _attachmentsOpen = false;
                _inputFocus.unfocus();
              }
              setState(() {});
            } else {
              if (membersChanged ||
                  previous.name != conv.name ||
                  !maps.equals(previous.lastRead, conv.lastRead) ||
                  !maps.equals(previous.lastDelivered, conv.lastDelivered) ||
                  previous.ownerId != conv.ownerId ||
                  !strings.equals(previous.admins, conv.admins) ||
                  !strings.equals(previous.moderators, conv.moderators) ||
                  !const MapEquality<String, String>().equals(
                    previous.roleNames,
                    conv.roleNames,
                  ) ||
                  !const MapEquality<String, String>().equals(
                    previous.memberRoles,
                    conv.memberRoles,
                  ) ||
                  !const DeepCollectionEquality().equals(
                    previous.customRoles,
                    conv.customRoles,
                  )) {
                _messagesChanged.value++;
              }
              if (membersChanged ||
                  previous.name != conv.name ||
                  previous.avatar != conv.avatar ||
                  previous.description != conv.description ||
                  previous.verified != conv.verified ||
                  previous.lastBoardAt != conv.lastBoardAt ||
                  previous.subscriberCount != conv.subscriberCount ||
                  !maps.equals(previous.typing, conv.typing) ||
                  !maps.equals(previous.recording, conv.recording) ||
                  !strings.equals(previous.mutedMembers, conv.mutedMembers)) {
                _headerChanged.value++;
              }
            }
            _expireActivity();
            _scheduleRead();
          },
          onError: (Object error) {
            if (!_current) return;
            Logs.messages.log(
              'Conversation stream failed: ${error.runtimeType}',
            );
            if (error is FirebaseException &&
                const {
                  'permission-denied',
                  'unauthenticated',
                }.contains(error.code)) {
              _evict();
            } else {
              setState(() => _failed = true);
              _scheduleReconnect();
            }
          },
        );
  }

  Future<void> _restoreRoom() async {
    final rooms = await _chat.cachedConversations();
    if (!_current || _room.value != null || _timeline != null) return;
    final cached = rooms.firstWhereOrNull(
      (room) => room.id == widget.conversationId,
    );
    if (cached == null ||
        !cached.participants.contains(_myUid) ||
        cached.kind == 'support' ||
        (cached.kind == 'direct') == _group)
      return;
    _conversation = cached;
    _initialUnread = cached.unread[_myUid] ?? 0;
    _startTimeline(cached.clearedAt[_myUid]);
    setState(() {});
  }

  void _expireActivity() {
    _activityExpiry?.cancel();
    if (!_active) return;
    final now = DateTime.now();
    var next = nchatOnlineUntil(_peerPresence);
    if (next != null && !next.isAfter(now)) next = null;
    for (final entry in _conversation.typing.entries.followedBy(
      _conversation.recording.entries,
    )) {
      if (entry.key == _myUid ||
          !_conversation.participants.contains(entry.key) ||
          _conversation.mutedMembers.contains(entry.key))
        continue;
      final end = entry.value.add(const Duration(seconds: 6));
      if (end.isAfter(now) && (next == null || end.isBefore(next))) next = end;
    }
    if (next == null) return;
    _activityExpiry = Timer(next.difference(now), () {
      if (!_active) return;
      _headerChanged.value++;
      _expireActivity();
    });
  }

  ChatMessage? _quote(String id) {
    if (id.isEmpty) return null;
    final local = _timeline?.find(id);
    if (local != null || _hiddenReply(id)) return local;
    return _quotes.find(id);
  }

  void _onTimeline() {
    final timeline = _timeline!;
    if (!_current) return;
    if (timeline.loaded && !timeline.fromCache && timeline.failure == null) {
      _loadedFallback?.cancel();
      _reconnect?.cancel();
      _failures = 0;
    }
    _delivery.acknowledge(_outbox, timeline.messages);
    if (timeline.messages.isEmpty && timeline.hasMore && !timeline.loading &&
        !timeline.fromCache && timeline.failure == null) {
      scheduleMicrotask(() {
        if (_current && _timeline == timeline && timeline.messages.isEmpty) timeline.loadMore();
      });
    }
    _quoteIds = timeline.missingReplyIds;
    _quotes.sync(
      _quoteIds,
      timeline.clearedAt,
      active: _active && _room.value != null,
    );
    _reactions.removeWhere((id, controller) {
      final row = timeline.find(id);
      if (row == null || !controller.observed && !controller.pending) {
        controller.dispose();
        return true;
      }
      controller.sync(row.reactions);
      return false;
    });
    final reply = _composer.reply;
    if (reply != null &&
        (reply.isExpired ||
            timeline.hidden(reply.id) ||
            timeline.find(reply.id)?.deleted == true))
      _composer.cancelReply();
    if (_selecting &&
        timeline.loaded &&
        !timeline.fromCache &&
        _selected.any((id) => timeline.find(id) == null)) {
      setState(() {
        _selected.removeWhere((id) => timeline.find(id) == null);
        _selecting = _selected.isNotEmpty;
      });
    }
    final failure = timeline.failure;
    if (failure is FirebaseException &&
        const {'permission-denied', 'unauthenticated'}.contains(failure.code)) {
      scheduleMicrotask(() {
        if (_current && timeline == _timeline) _evict();
      });
      return;
    }
    final offline =
        failure != null ||
        timeline.loaded &&
            timeline.fromCache &&
            _loadedFallback?.isActive != true;
    if (offline) _scheduleReconnect();
    if (_failed != offline && (offline || !timeline.fromCache)) {
      setState(() => _failed = offline);
    }
    if (_unreadAnchorId.isEmpty && _initialUnread > 0) {
      _unreadAnchorId = timeline.firstUnread(_initialUnread);
    }
    _messagesChanged.value++;
    if (_failed) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_current || timeline != _timeline || !timeline.loaded) return;
      final target = _jumpTarget;
      if (target != null && timeline.hidden(target)) {
        _jumpTarget = null;
        AppNotification.info(AppLocalizations.of(context).ncNoResults);
        return;
      }
      if (target != null && target.isNotEmpty) {
        if (timeline.indexOf(target) != null) {
          _jumpTarget = null;
          _jumpToMessage(target);
          return;
        }
        if (timeline.hasMore) {
          timeline.loadMore();
          return;
        }
        _jumpTarget = null;
        AppNotification.info(AppLocalizations.of(context).ncNoResults);
      }
      if (timeline.messages.isEmpty ||
          (_scrollController.hasClients &&
              _scrollController.position.extentAfter < 200))
        timeline.loadMore();
      _scheduleRead();
    });
  }

  void _scheduleRead() {
    if (!_active ||
        _reading ||
        _readScheduled ||
        !_atBottom ||
        _jumpTarget != null)
      return;
    _readScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      _readScheduled = false;
      final timeline = _timeline;
      if (!_unlocked) return;
      if (!_active ||
          !_atBottom ||
          timeline == null ||
          !timeline.loaded ||
          timeline.fromCache ||
          _failed ||
          _jumpTarget != null ||
          _selecting)
        return;
      final last = _conversation.lastMessageAt;
      if (last == null) return;
      final unread = _conversation.unread[_myUid] ?? 0;
      if (unread == 0 && !_chat.unreadMarks.contains(widget.conversationId))
        return;
      if (unread > 0 &&
          !_conversation.lastMessageExpired &&
          _conversation.lastMessageType != 'deleted' &&
          (timeline.messages.isEmpty ||
              timeline.messages.first.createdAt != last ||
              _conversation.lastMessageId.isNotEmpty &&
                  timeline.messages.first.id != _conversation.lastMessageId)) {
        return;
      }
      _reading = true;
      final messageId = _conversation.lastMessageId;
      try {
        await _chat.markRead(
          widget.conversationId,
          through: last,
          messageId: messageId,
        );
      } on FirebaseException catch (error) {
        Logs.messages.log('Read acknowledgement failed: ${error.code}');
        if (_active) {
          setState(() => _failed = true);
          _scheduleReconnect();
        }
      } finally {
        _reading = false;
        if (_active &&
            (_conversation.lastMessageAt != last ||
                _conversation.lastMessageId != messageId))
          _scheduleRead();
      }
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  Future<void> _retry() async {
    if (!_current) return;
    _reconnect?.cancel();
    unawaited(_restoreDelivery());
    final timeline = _timeline;
    if (timeline != null && (timeline.failure != null || timeline.fromCache)) {
      timeline.start();
    } else if (_failed) {
      setState(() => _failed = false);
    }
    _subscribe();
  }

  void _onScroll() {
    if (!_scrollController.hasClients) return;
    final position = _scrollController.position;
    if (position.extentAfter < 200) _timeline?.loadMore();
    final show = !_atBottom;
    if (show != _showJumpFab.value && mounted) _showJumpFab.value = show;
    if (!show) _scheduleRead();
  }

  List<ChatMessage> _allMessages() => _timeline?.messages ?? const [];

  BuildContext? _liveBubbleContext(String id) {
    final anchor = _bubbleAnchors[id];
    if (anchor == null || !anchor.mounted) return null;
    final object = anchor.findRenderObject();
    if (object == null || !object.attached) return null;
    return anchor;
  }

  void _jumpToBottom() {
    _scrollRequest++;
    if (!_scrollController.hasClients) return;
    _jumpTarget = null;
    if (_scrollController.position.pixels == 0) return;
    if (NChatTokens.reduceMotion || MediaQuery.disableAnimationsOf(context)) {
      _scrollController.jumpTo(0);
      return;
    }
    _scrollController.animateTo(
      0,
      duration: NChatTokens.normal,
      curve: AppAnimations.curve,
    );
  }

  Future<void> _send(String text) async {
    if (!_unlocked || !_canPost || _composer.sending) return;
    _composer.stopTyping();
    if (!_composer.editing) {
      final replyTo = _composer.reply;
      final name = replyTo == null ? '' : _senderLabelFor(replyTo);
      if (_flag('haptics')) unawaited(HapticFeedback.lightImpact());
      final pending = PendingText(
        sender: _myUid,
        text: text,
        reply: replyTo,
        replyName: name == '?' ? '' : name,
        bot: !_group && _peerIsBot,
      );
      final submitted = _composer.input.text;
      final room = widget.conversationId;
      final persist = _flag('autoDraft');
      await _composer.submitText(() async {
        final saved = await _queue(pending);
        if (saved && !mounted && persist && _chat.uid == _myUid) {
          try {
            await _chat.setDraft(room, '', replacing: submitted);
          } on HiveError catch (error) {
            _draftError(error);
          } on IOException catch (error) {
            _draftError(error);
          }
        }
        if (!saved && _current && _composer.input.text.trim() == text) {
          await _delivery.discard(widget.conversationId, pending);
        }
        return saved;
      });
      return;
    }
    await _change(() => _composer.submitEdit(text));
  }

  Future<bool> _queue(PendingText pending) async {
    if (!_canPost || !_unlocked) return false;
    final result = _delivery.enqueue(widget.conversationId, pending);
    _jumpToBottom();
    final saved = await result;
    if (_current && !saved)
      AppNotification.error(AppLocalizations.of(context).roomStorageFailed);
    return saved;
  }

  Future<bool> _sendGreeting(StickerModel sticker) async {
    if (!_active || !_canPost || _composer.sending || _composer.editing ||
        !_emptyHistory || _allMessages().isNotEmpty) return false;
    return StickerSendService.enqueue(widget.conversationId, _myUid, sticker);
  }

  Future<void> _handleAttachment(MessageType type, String url, {Map<String, dynamic>? sticker}) async {
    if (!_canPost || _composer.editing || _composer.sending) return;
    setState(() => _attachmentsOpen = false);
    if (url.startsWith('/') || url.startsWith('file:')) {
      await _stageMedia(
        type,
        path: url.startsWith('/') ? url : File.fromUri(Uri.parse(url)).path,
        original: true,
      );
    } else {
      await _stageMedia(type, url: url, sticker: sticker);
    }
  }

  Future<bool> _stageMedia(
    MessageType type, {
    Map<String, dynamic>? sticker,
    String path = '',
    String url = '',
    String caption = '',
    String album = '',
    String? quality,
    Map<String, dynamic>? mediaEdits,
    bool viewOnce = false,
    bool original = false,
    int durationMs = 0,
    List<int> waveform = const [],
    String fileName = '',
    int fileSize = 0,
    bool includeReply = true,
  }) async {
    if (!_canPost || !_unlocked) return false;
    final reply = includeReply ? _composer.reply : null;
    final dimensions = path.isNotEmpty &&
            (type == MessageType.image || type == MessageType.video || type == MessageType.gif)
        ? await MediaPreparation.previewMetadata(File(path), type)
        : const <String, int>{};
    if (!_canPost || !_unlocked) return false;
    final replyName = reply == null ? '' : _senderLabelFor(reply);
    final pending = PendingText(
      sender: _myUid,
      text: caption,
      type: type,
      url: url,
      localPath: path,
      original: original,
      durationMs: durationMs,
      reply: reply,
      replyName: replyName,
      extras: {
        ...dimensions,
        if (type == MessageType.sticker) ...(sticker ?? StickerRegistry.metadata(url)),
        if (replyName.isNotEmpty)
          'replySenderName': String.fromCharCodes(replyName.runes.take(80)),
        if (quality != null) 'mediaQuality': quality,
        if (type == MessageType.audio && durationMs > 0) 'subtype': 'voice',
        if (waveform.isNotEmpty) 'waveform': waveform,
        if (durationMs > 0) 'duration': (durationMs / 1000).round(),
        if (album.isNotEmpty) 'albumId': album,
        if (fileName.isNotEmpty || path.isNotEmpty)
          'fileName': fileName.isNotEmpty
              ? fileName
              : File(path).uri.pathSegments.last,
        ...?mediaEdits,
        if (viewOnce) 'viewOnce': true,
        if (fileSize > 0) 'fileSize': fileSize,
      },
    );
    final saved = await _queue(pending);
    if (saved && _current && reply != null && identical(_composer.reply, reply)) {
      _composer.cancelReply();
    }
    return saved;
  }

  MessageType _messageTypeOf(ChatMediaKind kind) {
    switch (kind) {
      case ChatMediaKind.image:
        return MessageType.image;
      case ChatMediaKind.video:
        return MessageType.video;
      case ChatMediaKind.audio:
        return MessageType.audio;
      case ChatMediaKind.document:
        return MessageType.file;
    }
  }

  void _hidePanel() {
    _inputFocus.unfocus();
    if (_attachmentsOpen) setState(() => _attachmentsOpen = false);
  }

  void _openEmoji() {
    if (_attachmentsOpen) {
      _closeEmojiPanel();
      return;
    }
    _inputFocus.unfocus();
    setState(() => _attachmentsOpen = true);
  }

  void _closeEmojiPanel() {
    if (!_attachmentsOpen) return;
    setState(() => _attachmentsOpen = false);
    _inputFocus.requestFocus();
  }

  Future<void> _pasteImage(Uint8List? inserted) async {
    if (_pasting || !_canPost) return;
    _pasting = true;
    final loc = AppLocalizations.of(context);
    String? path;
    try {
      final data =
          inserted ??
          await const MethodChannel('kumaanime.app/utils')
              .invokeMethod<Uint8List>('readClipboardImage');
      if (!_current) return;
      if (data == null || data.isEmpty) {
        AppNotification.warning(loc.roomClipboardEmpty);
        return;
      }
      final directory = await getTemporaryDirectory();
      path = '${directory.path}/${PendingText.newId()}.png';
      await File(path).writeAsBytes(data, flush: true);
      if (_canPost && !await _reviewMedia([(path: path, kind: ChatMediaKind.image)])) {
        // A failed durable copy leaves a retryable row pointing at this file.
        path = null;
      }
    } on Exception {
      if (_current) AppNotification.error(loc.ncFilePickFailed);
    } finally {
      if (path != null) await _removeTemporary(path);
      _pasting = false;
    }
  }

  Future<void> _openCamera() async {
    if (!_canPost) return;
    _hidePanel();
    final loc = AppLocalizations.of(context);
    XFile? picked;
    try {
      if (!await NChatPermissionSheet.camera(context) || !_canPost) return;
      picked = await ImagePicker().pickImage(
        source: ImageSource.camera,
        requestFullMetadata: false,
      );
    } on PlatformException catch (error) {
      Logs.messages.log('Camera unavailable: ${error.code}');
      if (_current) AppNotification.error(loc.roomCameraUnavailable);
      return;
    }
    if (picked == null) return;
    if (await _reviewMedia([(path: picked.path, kind: ChatMediaKind.image)])) {
      await discardCameraShot(picked.path);
    }
  }

  Future<void> _openAttachMenu() async {
    FocusManager.instance.primaryFocus?.unfocus();
    if (_attachmentsOpen) setState(() => _attachmentsOpen = false);
    final pick = await AndroidAttachMenuSheet.show(context, haptics: _flag('haptics'));
    if (pick == null || !_canPost) return;
    if (pick.isAction) {
      await _runAttachAction(pick.action!);
      return;
    }
    await _reviewMedia(pick.assets, caption: pick.caption);
  }

  Future<void> _runAttachAction(NChatAttachAction action) async {
    switch (action) {
      case NChatAttachAction.camera:
        await _openCamera();
        break;
      case NChatAttachAction.gallery:
        await _pickFromSystemGallery();
        break;
      case NChatAttachAction.video:
        await _pickFromSystemGallery(video: true);
        break;
      case NChatAttachAction.file:
        await _pickDocument();
        break;
      case NChatAttachAction.audio:
        await _pickDocument(audio: true);
        break;
      case NChatAttachAction.contact:
        await _pickCatalogShare(kind: NChatShareKind.profile);
        break;
      case NChatAttachAction.location:
        await _pickLocation();
        break;
      case NChatAttachAction.catalog:
        await _pickCatalogShare();
        break;
      case NChatAttachAction.poll:
        await _composePoll();
        break;
      case NChatAttachAction.checklist:
        await _composeChecklist();
        break;
    }
  }

  // Camera and clipboard callers own temporary sources until the outbox has
  // copied them. A cancelled review has no pending row and can be released.
  Future<bool> _reviewMedia(
    List<MediaSelection> items, {
    String caption = '',
  }) async {
    if (!_canPost || items.isEmpty) return true;
    final review = await NChatRoutes.push<MediaReview>(
      context,
      NChatAppearanceScope(
        room: widget.conversationId,
        child: NChatAttachmentPreview(
          items: items,
          caption: caption,
          room: widget.conversationId,
        ),
      ),
    );
    if (review == null) return true;
    if (_canPost && _flag('haptics')) unawaited(HapticFeedback.lightImpact());
    var release = true;
    final id = review.items.length > 1 ? PendingText.newId() : '';
    for (final (index, item) in review.items.indexed) {
      if (!_canPost) {
        await discardEditedPhoto(item.path);
        continue;
      }
      final saved = await _stageMedia(
        _messageTypeOf(item.kind),
        path: item.path,
        original: review.original,
        quality: review.quality,
        mediaEdits: review.edits[item.path],
        viewOnce: review.viewOnce,
        caption: index == 0 ? review.caption : '',
        album: id,
        includeReply: index == 0,
      );
      if (saved || !_canPost || !_unlocked) {
        await discardEditedPhoto(item.path);
      } else if (items.first.path == item.path) {
        release = false;
      }
    }
    return release;
  }

  Future<void> _pickFromSystemGallery({bool video = false}) async {
    final loc = AppLocalizations.of(context);
    try {
      if (!await NChatPermissionSheet.choosePhotos(context) || !_canPost) return;
      final picker = ImagePicker();
      final picked = video
          ? [if (await picker.pickVideo(source: ImageSource.gallery) case final file?) file]
          : await picker.pickMultipleMedia(requestFullMetadata: false);
      if (picked.isEmpty || !mounted) return;
      await _reviewMedia([
        for (final file in picked)
          (path: file.path, kind: _kindOfPath(file.path)),
      ]);
    } on Exception catch (error) {
      Logs.messages.log('Gallery pick failed: ${error.runtimeType}');
      if (_current) AppNotification.error(loc.ncFilePickFailed);
    }
  }

  ChatMediaKind _kindOfPath(String path) {
    const videos = {'mp4', 'mov', 'mkv', 'webm', 'avi', '3gp', 'm4v'};
    final ext = path.contains('.') ? path.split('.').last.toLowerCase() : '';
    return videos.contains(ext) ? ChatMediaKind.video : ChatMediaKind.image;
  }

  Future<void> _pickDocument({bool audio = false}) async {
    final loc = AppLocalizations.of(context);
    try {
      final file = await FilePicker.pickFile(type: audio ? FileType.audio : FileType.any);
      final path = file?.path;
      if (file == null || path == null || !_canPost) return;
      final size = await File(path).length();
      if (!_canPost) return;
      if (size == 0) {
        AppNotification.warning(loc.ncFilePickFailed);
        return;
      }
      if (!mounted) return;
      final confirmed = await AppDialog.confirm(
        context,
        title: loc.roomReviewFile,
        body: file.name,
        confirmLabel: loc.roomSend,
        cancelLabel: loc.ncCancel,
      );
      if (!confirmed || !_canPost) return;
      final extension = file.name.split('.').last.toLowerCase();
      final type =
          audio || const {
            'm4a',
            'mp3',
            'wav',
            'flac',
            'aac',
            'ogg',
            'opus',
          }.contains(extension)
          ? MessageType.audio
          : MessageType.file;
      await _stageMedia(
        type,
        path: path,
        fileName: file.name,
        fileSize: size,
        original: true,
      );
      _jumpToBottom();
    } catch (err) {
      Logs.messages.log('file pick failed: $err');
      AppNotification.error(loc.ncFilePickFailed);
    }
  }

  Future<void> _sendRich(
    String kind,
    String text,
    Map<String, dynamic> data,
  ) async {
    final reply = _composer.reply;
    final name = reply == null ? '' : _senderLabelFor(reply);
    final pending = PendingText(
      sender: _myUid,
      text: text,
      reply: reply,
      replyName: name,
      extras: {
        'subtype': kind,
        kind: data,
        if (name.isNotEmpty)
          'replySenderName': String.fromCharCodes(name.runes.take(80)),
      },
    );
    if (await _queue(pending) && _current && identical(_composer.reply, reply)) {
      _composer.cancelReply();
    }
  }

  Future<void> _pickLocation() async {
    final loc = AppLocalizations.of(context);
    final recipients = _conversation.participants.where((uid) => uid.isNotEmpty && uid != _myUid).toList();
    final selected = await NChatLocationPicker.open(
      context,
      owner: _myUid,
      room: widget.conversationId,
      audience: _group ? loc.locationGroup(_conversation.name, recipients.length) : _peerName,
      recipients: _conversation.kind == 'channel' ? const [] : recipients,
    );
    if (selected == null || !_canPost) return;
    try {
      if (selected.pin case final picked?) {
        await _sendRich(
          NChatAttachSubtype.location,
          picked.name.trim().isEmpty ? loc.ncPreviewLocation : picked.name,
          picked.toMap(),
        );
      }
      if (_current) _jumpToBottom();
    } on Exception {
      AppNotification.error(loc.msgSendFailed);
    }
  }

  Future<void> _pickCatalogShare({NChatShareKind? kind}) async {
    final loc = AppLocalizations.of(context);
    try {
      final picked = await NChatAttachmentMenu.choose(context, kind: kind);
      if (picked == null || !_canPost) return;
      await _sendRich(NChatAttachSubtype.share, '', picked.toMap());
      _jumpToBottom();
    } catch (err) {
      Logs.messages.log('send share failed: $err');
      AppNotification.error(loc.msgSendFailed);
    }
  }

  Future<void> _composePoll() async {
    final loc = AppLocalizations.of(context);
    final poll = await AndroidPollComposerPage.open(context);
    if (poll == null || !_canPost) return;
    try {
      await _sendRich(NChatAttachSubtype.poll, poll.question, poll.toMap());
      _jumpToBottom();
    } catch (err) {
      Logs.messages.log('send poll failed: $err');
      AppNotification.error(loc.msgSendFailed);
    }
  }

  Future<void> _composeChecklist() async {
    final loc = AppLocalizations.of(context);
    final list = await AndroidChecklistComposerPage.open(context);
    if (list == null || !_canPost) return;
    try {
      await _sendRich(NChatAttachSubtype.checklist, list.title, list.toMap());
      _jumpToBottom();
    } catch (err) {
      Logs.messages.log('send checklist failed: $err');
      AppNotification.error(loc.msgSendFailed);
    }
  }

  FilmSource? _filmSourceOf(String source) {
    switch (source.trim().toLowerCase()) {
      case 'pencuri':
        return FilmSource.pencuri;
      case 'cyberfort':
        return FilmSource.cyberfort;
      case 'archive':
        return FilmSource.archive;
      case 'lk21':
        return FilmSource.lk21;
      default:
        return null;
    }
  }

  String _displayNameOf(String uid) {
    if (uid.isEmpty) return '';
    if (uid == _myUid) return SocialService.instance.nickname;
    if (_group)
      return _members[uid]?['nickname'] ??
          _mediaSenderProfiles[uid]?['nickname'] ??
          '';
    return _peerName;
  }

  Future<void> _openAttachmentTarget(ChatMessage message) async {
    final loc = AppLocalizations.of(context);
    if (message.type == MessageType.file) {
      final uri = Uri.tryParse(message.mediaUrl);
      if (uri?.host == 'n.chat' || uri?.host == 'www.n.chat') {
        await _openLink(message.mediaUrl);
        return;
      }
      if (uri == null ||
          uri.scheme != 'https' ||
          uri.host.isEmpty ||
          uri.userInfo.isNotEmpty) {
        AppNotification.error(loc.ncLinkInvalid);
        return;
      }
      await openDownloaded(
        context,
        NChatDownloads.instance.task(widget.conversationId, message),
      );
      return;
    }
    switch (nchatAttachSubtypeOf(message)) {
      case NChatAttachSubtype.share:
        final share = nchatShareOf(message);
        if (share == null || !mounted) return;
        if (share.source == 'novaContent' || share.source == 'novaParty') {
          final uri = shareUri(share);
          if (uri != null) await openNChatLink(context, uri, message);
          return;
        }
        if (share.kind == NChatShareKind.profile) {
          _openSenderProfile(share.refId);
          return;
        }
        if (share.kind == NChatShareKind.community) {
          await _openInvite(share.refId);
          return;
        }
        if (share.kind == NChatShareKind.song ||
            share.kind == NChatShareKind.playlist) {
          if (Uri.tryParse(share.refId)?.scheme == 'https')
            await _openLink(share.refId);
          return;
        }
        if (share.isArticle) {
          final article = Uri.tryParse(share.refId);
          if (article?.host == 'n.chat' || article?.host == 'www.n.chat') {
            await _openLink(share.refId);
            return;
          }
          if (article == null ||
              (article.scheme != 'https' && article.scheme != 'http')) {
            return;
          }
          if (share.source.trim().toLowerCase() == 'kaori') {
            AndroidRoutes.push(
              context,
              AndroidNewsDetailPage(url: share.refId, service: KaoriNews()),
            );
            return;
          }
          if (!await canLaunchUrl(article)) return;
          await launchUrl(article, mode: LaunchMode.externalApplication);
        } else if (share.isAnime || share.kind == NChatShareKind.episode) {
          if (share.animeId <= 0) return;
          AndroidRoutes.push(context, Info(id: share.animeId));
        } else {
          AndroidRoutes.push(
            context,
            AndroidFilmDetailPage(
              filmId: share.refId,
              fallbackTitle: share.title,
              sourceHint: _filmSourceOf(share.source),
            ),
          );
        }
        break;
    }
  }

  Future<void> _sendVoiceNote(VoiceNoteTake take) async {
    if (!_canPost) {
      await take.discard();
      return;
    }
    final saved = await _stageMedia(
      MessageType.audio,
      path: take.path,
      durationMs: take.durationMs,
      waveform: take.waveform,
    );
    if (saved || !_canPost || !_unlocked) await take.discard();
  }

  Future<void> _openHeaderTitle() async {
    if (!_current || _room.value == null) return;
    if (_group) {
      _openGroupInfo();
      return;
    }
    final target = await NChatRoutes.push<String>(
      context,
      NChatInfoPage(conversation: _conversation),
    );
    if (_current && target != null) _jumpToMessage(target);
  }

  void _openGroupInfo() {
    if (!_current || !_group || _room.value == null) return;
    _openRoomControls(
      AndroidGroupInfoPage(
        conversation: _conversation,
        initialOnline: _members.online.value,
      ),
    );
  }

  Future<void> _openRoomControls(Widget page) async {
    if (!_current || !_group || _room.value == null) return;
    final left = await NChatRoutes.push<Object?>(context, page);
    if (!mounted) return;
    if (left == true) {
      _evict();
    } else if (_current && left is String) {
      _jumpToMessage(left);
    } else if (_current) {
      _headerChanged.value++;
    }
  }

  Future<void> _openBoard() async {
    if (!_current || !_group || !_conversation.isSpace || _room.value == null)
      return;
    await NChatRoutes.push<void>(context, SpaceBoardPage(room: _conversation));
    if (_current) _headerChanged.value++;
  }

  bool get _canUseTogether =>
      _group &&
      _room.value != null &&
      !_conversation.isDiscussion &&
      const {'group', 'community'}.contains(_conversation.kind) &&
      _conversation.canPost(_myUid);

  void _startCall(CallType type) {
    final loc = AppLocalizations.of(context);
    if (widget.kind != NChatKind.direct) {
      CallRooms.open(context, conversationId: widget.conversationId);
      return;
    }
    if (_peerIsBot) {
      AppNotification.warning(loc.ncCallBotUnavailable);
      return;
    }
    unawaited(() async {
      final result = await CallService.instance.startCall(
        chatId: widget.conversationId,
        peerUid: _peerUid,
        peerInfo: widget.peerInfo,
        type: type,
      );
      switch (result) {
        case CallStartResult.started:
          break;
        case CallStartResult.permissionDenied:
          AppNotification.warning(
            type == CallType.video
                ? loc.ncCallCamPermission
                : loc.ncCallMicPermission,
            actionLabel: loc.ncCallOpenSettings,
            onAction: openAppSettings,
          );
          break;
        case CallStartResult.busy:
          AppNotification.warning(loc.ncCallBusy);
          break;
        case CallStartResult.offline:
        case CallStartResult.blocked:
        case CallStartResult.failed:
          AppNotification.error(loc.ncCallUnavailable);
          break;
      }
    }());
  }

  Future<void> _showChatMenu({
    required bool voice,
    required bool video,
    required bool search,
  }) async {
    if (!_current || !_unlocked) return;
    final loc = AppLocalizations.of(context);
    final anchor = NChatContextMenu.anchorBelow(context, _menuAnchorKey);
    final muted = _chat.muted.contains(widget.conversationId);
    final favorite = _settings
        .list('favorites')
        .contains(widget.conversationId);
    await NChatContextMenu.show(
      context,
      position: anchor,
      entries: [
        if (_canUseTogether)
          NChatMenuEntry(
            icon: AppIcons.playCircle,
            label: loc.ntEntryWatch,
            onTap: () => CallRooms.open(context, conversationId: widget.conversationId),
          ),
        if (voice)
          NChatMenuEntry(
            icon: AppIcons.call,
            label: _group ? loc.ntEntryTitle : loc.ncCall,
            onTap: () => _startCall(CallType.voice),
          ),
        if (video)
          NChatMenuEntry(
            icon: AppIcons.video01,
            label: loc.ncCallVideo,
            onTap: () => _startCall(CallType.video),
          ),
        if (!_group && widget.onShowProfile != null)
          NChatMenuEntry(
            icon: AppIcons.userCircle,
            label: loc.ncProfile,
            onTap: widget.onShowProfile!,
          ),
        NChatMenuEntry(
          icon: AppIcons.favourite,
          label: favorite ? loc.roomFavRemove : loc.roomFavAdd,
          onTap: () async {
            final ids = _settings.list('favorites').toSet();
            if (favorite) {
              ids.remove(widget.conversationId);
            } else {
              ids.add(widget.conversationId);
            }
            if (!await _settings.update({'favorites': ids.toList()}) && _current) {
              final error = _settings.syncError;
              AppNotification.error(error == null ? loc.nchatAccountSaveFailed : novaErrorText(loc, error, fallback: loc.nchatAccountSaveFailed));
            }
          },
        ),
        if (_conversation.pinnedMessageIds.isNotEmpty)
          NChatMenuEntry(
            icon: AppIcons.pin,
            label: loc.ncPinnedCount(_conversation.pinnedMessageIds.length),
            onTap: _showPinnedMessages,
          ),
        NChatMenuEntry(
          icon: muted ? AppIcons.notification03 : AppIcons.notificationOff01,
          label: muted ? loc.ncUnmute : loc.ncMute,
          chevron: !muted,
          onTap: () => showNChatMute(context, widget.conversationId),
        ),
        if (search)
          NChatMenuEntry(
            icon: AppIcons.search01,
            label: loc.ncChatSearch,
            onTap: _openMessageSearch,
          ),
        if (_group && _room.value != null)
          NChatMenuEntry(
            icon: AppIcons.userGroup,
            label: _conversation.isClanChat
                ? loc.ncMembers
                : switch (_conversation.kind) {
                    'community' => loc.ncCommunityInfo,
                    'channel' => loc.ncChannelInfo,
                    _ => loc.ncGroupInfo,
                  },
            onTap: _openGroupInfo,
          ),
        if (_group && _conversation.isClanChat)
          NChatMenuEntry(
            icon: AppIcons.shield01,
            label: loc.ncClanInfo,
            onTap: () =>
                AndroidClanDetailPage.open(context, _conversation.clanId),
          ),
        if (_group &&
            _conversation.isSpace &&
            !_conversation.isClanChat &&
            _conversation.isAdmin(_myUid))
          NChatMenuEntry(
            icon: AppIcons.settings01,
            label: loc.ncKindSettingsTitle(switch (_conversation.kind) {
              'channel' => loc.ncKindChannel,
              'community' => loc.ncKindCommunity,
              _ => loc.ncKindGroup,
            }),
            onTap: () => _openRoomControls(
              AndroidCommunitySettingsPage(conversation: _conversation),
            ),
          ),
        NChatMenuEntry(
          icon: AppIcons.paintBoard,
          label: loc.ncChangeWallpaper,
          onTap: () => NChatRoutes.push(
            context,
            NChatAppearancePage(
              room: widget.conversationId,
              initialTab: 'wallpaper',
            ),
          ),
        ),
        NChatMenuEntry(
          icon: AppIcons.settings01,
          label: loc.roomBehavior,
          onTap: () => NChatRoutes.push(
            context,
            NChatBehaviorPage(room: widget.conversationId),
          ),
        ),
        NChatMenuEntry(
          icon: AppIcons.notification03,
          label: loc.roomAlerts,
          onTap: () => NChatRoutes.push(
            context,
            NChatNotificationSettings(room: widget.conversationId),
          ),
        ),
        NChatMenuEntry(
          icon: AppIcons.image01,
          label: loc.roomStorage,
          onTap: () => NChatRoutes.push(
            context,
            NChatStoragePage(room: widget.conversationId),
          ),
        ),
        NChatMenuEntry(
          icon: AppIcons.eraser,
          label: loc.ncClearHistory,
          destructive: true,
          dividerAbove: true,
          onTap: _confirmClearHistory,
        ),
        if (widget.kind == NChatKind.direct)
          NChatMenuEntry(
            icon: AppIcons.delete02,
            label: loc.ncDeleteChat,
            destructive: true,
            onTap: _confirmDeleteChat,
          ),
      ],
    );
  }

  Future<void> _confirmClearHistory() async {
    final loc = AppLocalizations.of(context);
    final confirmed = await AppDialog.confirm(
      context,
      title: loc.ncClearHistory,
      body: loc.ncClearHistoryConfirm,
      confirmLabel: loc.ncClearHistory,
      cancelLabel: loc.ncCancel,
      danger: true,
    );
    if (!confirmed || !_current) return;
    await _change(() => _chat.clearHistory(widget.conversationId));
  }

  Future<void> _confirmDeleteChat() async {
    final loc = AppLocalizations.of(context);
    final confirmed = await AppDialog.confirm(
      context,
      title: loc.ncDeleteChat,
      body: loc.ncDeleteChatConfirm,
      confirmLabel: loc.ncDelete,
      cancelLabel: loc.ncCancel,
      danger: true,
    );
    if (!confirmed) return;
    if (await _change(
      () => _chat.deleteConversationForMe(widget.conversationId),
    ))
      _close();
  }

  Future<void> _openMessageSearch() async {
    if (!_current) return;
    _inputFocus.unfocus();
    final id = await AppBottomSheet.show<String>(
      context,
      scrollable: false,
      heightFactor: .85,
      child: ValueListenableBuilder<Conversation?>(
        valueListenable: _room,
        builder: (context, room, child) => room == null
            ? Text(AppLocalizations.of(context).roomUnavailable)
            : child!,
        child: RoomSearch(
          search: (query, cursor) => _chat.searchMessagePage(
            widget.conversationId,
            query,
            clearedAt: _conversation.clearedAt[_myUid],
            after: cursor,
          ),
        ),
      ),
    );
    if (_current && id != null) _jumpToMessage(id);
  }

  Future<void> _showPinnedMessages() async {
    if (!_current || _pinListOpen) return;
    _pinListOpen = true;
    try {
      final jumpTo = await NChatRoutes.push<String>(
        context,
        AndroidPinnedMessagesPage(
          pins: _pins,
          room: _room,
          members: _members,
          messagesChanged: _messagesChanged,
          hidden: _hiddenReply,
          myUid: _myUid,
          peerName: _peerName,
          wallpaperId: _chat.wallpaperOf(widget.conversationId),
          onLink: _openLink,
          onProfile: _openSenderProfile,
          onUnpin: (id) =>
              _chat.togglePin(widget.conversationId, id, pinned: false),
          onUnpinAll: () => _chat.unpinAll(widget.conversationId),
        ),
      );
      if (jumpTo != null && _current) _jumpToMessage(jumpTo);
    } finally {
      _pinListOpen = false;
      if (mounted) _syncRoomStreams();
    }
  }

  void _jumpToMessage(String id) {
    if (!_current) return;
    final index = _timeline?.indexOf(id);
    if (index != null && !_selecting) {
      final album = roomAlbum(_allMessages(), index, _unreadAnchorId, pending: _outbox.snapshot);
      if (album.isNotEmpty) id = album.first.id;
    }
    if (index == null) {
      if (_timeline?.hasMore == true) {
        _jumpTarget = id;
        _timeline!.loadMore();
      } else {
        AppNotification.info(AppLocalizations.of(context).ncNoResults);
      }
      return;
    }
    _jumpTarget = null;
    _findBubble(id, 0, double.infinity, ++_scrollRequest);
  }

  // Variable-height rows make index / itemCount an estimate only. Narrow the
  // scroll interval using the mounted rows until the requested anchor exists.
  int _scrollRequest = 0;
  void _findBubble(String id, double low, double high, int request) {
    if (!_current || request != _scrollRequest || !_scrollController.hasClients)
      return;
    final index = _timeline?.indexOf(id);
    if (index == null) return;
    final target = _liveBubbleContext(id);
    if (target != null) {
      _highlightTimer?.cancel();
      _highlightId = id;
      _messagesChanged.value++;
      _highlightTimer = Timer(const Duration(milliseconds: 1400), () {
        if (!_current) return;
        _highlightId = '';
        _messagesChanged.value++;
      });
      Scrollable.ensureVisible(
        target,
        alignment: .4,
        duration:
            NChatTokens.reduceMotion || MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : NChatTokens.normal,
        curve: AppAnimations.curve,
      );
      return;
    }
    final position = _scrollController.position;
    final max = position.maxScrollExtent;
    final first = high.isInfinite;
    if (first) {
      high = max;
    } else {
      final visible = _bubbleAnchors.keys
          .map((key) => _timeline?.indexOf(key))
          .whereType<int>();
      if (visible.isEmpty) return;
      if (visible.reduce((a, b) => math.min(a, b)) < index) {
        low = position.pixels;
        if (high < low + 1) high = max;
      } else {
        high = position.pixels;
      }
    }
    final next =
        (first
                ? max *
                      (index + _outbox.length) /
                      (_allMessages().length + _outbox.length)
                : (high + low) * .5)
            .clamp(0.0, max);
    if (!first && (position.pixels - next).abs() < .5) return;
    _scrollController.jumpTo(next);
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => _findBubble(id, low, high, request),
    );
  }

  void _startReply(ChatMessage message) {
    if (!_canPost) return;
    _inputFocus.requestFocus();
    _composer.startReply(message);
  }

  void _startEdit(ChatMessage message) {
    if (!_canPost) return;
    _inputFocus.requestFocus();
    _composer.startEdit(message);
  }

  void _toggleSelection(ChatMessage message) {
    if (_flag('haptics')) HapticFeedback.selectionClick();
    setState(() {
      if (_selected.contains(message.id)) {
        _selected.remove(message.id);
      } else {
        _selected.add(message.id);
      }
      if (_selected.isEmpty) _selecting = false;
    });
  }

  void _exitSelection() {
    setState(() {
      _selecting = false;
      _selected.clear();
    });
  }

  bool _canClosePoll(ChatMessage message) =>
      _current &&
      !_muted &&
      (message.senderId == _myUid ||
          (_conversation.isSpace && _conversation.permits(_myUid, 'moderate')));

  Future<void> _confirmStopPoll(ChatMessage message) async {
    final loc = AppLocalizations.of(context);
    final ok = await AppDialog.confirm(
      context,
      title: loc.ncPollStop,
      body: loc.ncPollStopConfirm,
      confirmLabel: loc.ncPollStop,
      danger: true,
    );
    if (!ok || !_canClosePoll(message)) return;
    await _change(() => _chat.closePoll(widget.conversationId, message.id));
  }

  Future<void> _showMessageActions(ChatMessage message) async {
    final loc = AppLocalizations.of(context);
    final index = _timeline?.indexOf(message.id);
    final album = index == null
        ? const <ChatMessage>[]
        : roomAlbum(_allMessages(), index, _unreadAnchorId, pending: _outbox.snapshot);
    final object = _liveBubbleContext(album.firstOrNull?.id ?? message.id)
        ?.findRenderObject();
    if (object is! RenderBox || !object.hasSize) {
      _startReply(message);
      return;
    }
    final origin = object.localToGlobal(Offset.zero);
    final mine = message.senderId == _myUid;
    final pinned = _conversation.pinnedMessageIds.contains(message.id);
    final canPin = _canPin;
    final canPost = _canPost;
    final muted = _muted;
    final canModerate =
        _conversation.isSpace &&
        canModerateMember(_conversation, _myUid, message.senderId);
    bool permitted() {
      if (!_current || mine || SocialService.instance.memberUid != _myUid ||
          !canModerateNova(SocialService.instance.profile) ||
          !const {'group', 'channel', 'community'}.contains(_conversation.kind) ||
          !canModerateMember(_conversation, _myUid, message.senderId)) {
        return false;
      }
      final current = _timeline?.find(message.id);
      return current != null && !current.deleted && current.text == message.text;
    }
    final showTools = !message.deleted && permitted();
    final attach = nchatAttachSubtypeOf(message);
    final plainText = message.type == MessageType.text && attach.isEmpty;
    final canCopy = plainText && !message.deleted;
    final canForward = canForwardMessage(message, _myUid);
    final saved = SavedMessages.contains(widget.conversationId, message.id);
    final persistent = !message.deleted && message.expiresAt == null &&
        message.extras['viewOnce'] != true;
    final poll = nchatPollOf(message);
    final myReactions = <String>{};
    (_reactions[message.id]?.visible(message.reactions) ?? message.reactions)
        .forEach((emoji, users) {
          if (users.contains(_myUid)) myReactions.add(emoji);
        });

    final entries = <FluentMenuEntry>[
      if (_canPost && !message.deleted)
        FluentMenuEntry(
          icon: AppIcons.arrowTurnBackward,
          label: loc.ncReply,
          onTap: () => _startReply(message),
        ),
      if (_group && !mine && message.senderId.isNotEmpty)
        FluentMenuEntry(
          icon: AppIcons.userCircle,
          label: loc.ncProfile,
          onTap: () => _openSenderProfile(message.senderId),
        ),
      if (showTools)
        FluentMenuEntry(
          icon: AppIcons.shieldUser,
          label: loc.modLabel('tools'),
          onTap: () {
            if (permitted()) {
              showModerationTools(
                context,
                ModerationRepository.member(_myUid),
                targetUid: message.senderId,
                roomId: widget.conversationId,
                messageId: message.id,
                preview: messagePreview(loc, message),
                permitted: permitted,
              );
            }
          },
        ),
      if (canModerate)
        FluentMenuEntry(
          icon: AppIcons.shield01,
          label: loc.roomManage,
          onTap: () => spaceMemberMenu(context, _conversation, {
            ...?_members[message.senderId],
            'uid': message.senderId,
            'nickname': _senderLabelFor(message),
          }),
        ),
      if (canForward)
        FluentMenuEntry(
          icon: AppIcons.share01,
          label: loc.ncForward,
          onTap: () => _forwardMessages([message]),
        ),
      if (persistent)
        FluentMenuEntry(
          icon: saved ? AppIcons.bookmarkCheck01 : AppIcons.bookmarkAdd01,
          label: saved ? loc.homeUnsaveMessage : loc.homeSaveMessage,
          onTap: () =>
              SavedMessages.toggle(context, widget.conversationId, message.id),
        ),
      if (persistent &&
          canSaveNChatMedia &&
          (message.type == MessageType.image ||
              message.type == MessageType.video ||
              message.type == MessageType.gif))
        FluentMenuEntry(
          icon: AppIcons.download01,
          label: loc.roomSaveGallery,
          onTap: () async {
            if (!await NChatPermissionSheet.savePhotos(context) || !_current) return;
            final success = await saveNChatMedia(
              widget.conversationId,
              message,
            );
            if (!_current) return;
            if (success) {
              AppNotification.success(loc.roomSaved);
            } else {
              AppNotification.error(loc.ncmSaveFailed(0, 1));
            }
          },
        ),
      if (message.reactions.isNotEmpty)
        FluentMenuEntry(
          icon: AppIcons.favourite,
          label: loc.roomReactions,
          onTap: () => _showReactors(message),
        ),
      if (canCopy)
        FluentMenuEntry(
          icon: AppIcons.copy01,
          label: loc.ncCopy,
          onTap: () {
            Clipboard.setData(ClipboardData(text: message.text));
            AppNotification.success(loc.msgCopied);
          },
        ),
      FluentMenuEntry(
        dividerAbove: true,
        icon: AppIcons.checkmarkCircle02,
        label: loc.ncSelect,
        onTap: () {
          if (_flag('haptics')) HapticFeedback.mediumImpact();
          setState(() {
            _selecting = true;
            _selected.add(message.id);
          });
        },
      ),
      FluentMenuEntry(
        icon: AppIcons.informationCircle,
        label: loc.ncInfo,
        onTap: () => _showMessageInfo(message),
      ),
      if (_canPost &&
          mine &&
          plainText &&
          !message.deleted &&
          !message.isForwarded)
        FluentMenuEntry(
          icon: AppIcons.edit02,
          label: loc.msgEdit,
          onTap: () => _startEdit(message),
        ),
      if (poll != null && !poll.closed && _canClosePoll(message))
        FluentMenuEntry(
          icon: AppIcons.chartBarLine,
          label: loc.ncPollStop,
          onTap: () => _confirmStopPoll(message),
        ),
      if (_canPin && !message.deleted)
        FluentMenuEntry(
          icon: pinned ? AppIcons.pinOff : AppIcons.pin,
          label: pinned ? loc.ncUnpin : loc.ncPin,
          onTap: () {
            if (_canPin)
              _change(
                () => _chat.togglePin(
                  widget.conversationId,
                  message.id,
                  pinned: !pinned,
                ),
              );
          },
        ),
      if (!message.deleted)
        FluentMenuEntry(
          dividerAbove: true,
          icon: AppIcons.delete02,
          label: loc.ncDeleteMessage,
          destructive: true,
          onTap: () => _confirmDeleteMessages([message.id]),
        ),
      if (!mine && !message.deleted)
        FluentMenuEntry(
          icon: AppIcons.flag02,
          label: loc.msgReport,
          destructive: true,
          onTap: () => _reportMessage(message),
        ),
    ];

    if (_flag('haptics')) HapticFeedback.selectionClick();
    await Navigator.of(context, rootNavigator: true).push<void>(
      ChatMessageMenu(
        anchor: origin & object.size,
        mine: mine,
        actions: entries,
        changes: Listenable.merge([
          _room, _messagesChanged, SocialService.instance.profileNotifier,
        ]),
        stillAllowed: () =>
            _current &&
            showTools == (!message.deleted && permitted()) &&
            _canPin == canPin &&
            _canPost == canPost &&
            _muted == muted &&
            _timeline?.find(message.id)?.deleted == message.deleted &&
            canModerate ==
                (_conversation.isSpace &&
                    canModerateMember(
                      _conversation,
                      _myUid,
                      message.senderId,
                    )) &&
            _conversation.pinnedMessageIds.contains(message.id) == pinned,
        onSelected: (action) {
          if (_current) action.onTap();
        },
        reduced:
            NChatTokens.reduceMotion || MediaQuery.disableAnimationsOf(context),
        barrierLabel: MaterialLocalizations.of(context)
            .modalBarrierDismissLabel,
        bubble: _buildBubble(
          loc,
          message,
          ConversationLayout(_allMessages(), _unreadAnchorId),
          interactive: false,
        ),
        reactions: message.deleted || _muted
            ? null
            : (overlayContext) => NChatReactionPicker(
                emojis: {
                  _setting('quickReaction'),
                  ..._quickReactions,
                }.where((e) => e.isNotEmpty).toList(),
                active: myReactions,
                onPick: (emoji) {
                  Navigator.of(overlayContext).pop();
                  if (!mounted) return;
                  _react(message.id, emoji);
                },
                onMore: () {
                  Navigator.of(overlayContext).pop();
                  if (!mounted) return;
                  _showMoreReactions(message);
                },
              ),
      ),
    );
  }

  Future<void> _showMoreReactions(ChatMessage message) async {
    final emoji = await NChatEmojiPickerSheet.show(context);
    if (_current && emoji != null) _react(message.id, emoji);
  }

  void _showMessageInfo(ChatMessage message) {
    final loc = AppLocalizations.of(context);
    final format = DateFormat.yMMMd(loc.localeName).add_Hm();
    final time = message.createdAt;
    final sentLabel = time == null ? loc.ncSent : format.format(time.toLocal());
    final media = mediaIdOf(message.mediaUrl);
    final receipt =
        media == null ||
            message.deleted ||
            message.senderId != _myUid ||
            !_current
        ? null
        : MediaGateway(_myUid).call('status', {'id': media});
    AppBottomSheet.show<void>(
      context,
      title: loc.ncMessageInfo,
      child: ListenableBuilder(
        listenable: Listenable.merge([_room, _members.directory]),
        builder: (context, _) {
          final room = _room.value;
          if (room == null) return Text(loc.msgStartChatFailed);
          final delivery = nchatReceipt(room, message.senderId, time);
          final groupInfo =
              _group && message.senderId == _myUid && time != null;
          final readers = <String>[];
          var recipients = 0;
          var delivered = 0;
          if (time != null && groupInfo) {
            for (final uid in room.participants) {
              if (uid == message.senderId) continue;
              recipients++;
              if (room.lastRead[uid]?.isBefore(time) == false) {
                readers.add(uid);
                delivered++;
              } else if (room.lastDelivered[uid]?.isBefore(time) == false) {
                delivered++;
              }
            }
          }
          final readLabel = groupInfo
              ? '${readers.length} / $recipients'
              : delivery == NChatDelivery.read
              ? loc.ncRead
              : '—';
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _InfoRow(
                icon: delivery == NChatDelivery.sending
                    ? AppIcons.clock01
                    : AppIcons.tick02,
                label: loc.ncSent,
                value: sentLabel,
              ),
              const SizedBox(height: AppSpacing.sm),
              _InfoRow(
                icon: AppIcons.tickDouble01,
                label: loc.ncDelivered,
                value: groupInfo
                    ? '$delivered / $recipients'
                    : delivery == NChatDelivery.delivered ||
                          delivery == NChatDelivery.read
                    ? loc.ncDelivered
                    : '—',
              ),
              const SizedBox(height: AppSpacing.sm),
              _InfoRow(
                icon: AppIcons.tickDouble01,
                label: loc.ncRead,
                value: readLabel,
                accent: delivery == NChatDelivery.read,
              ),
              if (receipt != null) ...[
                const SizedBox(height: AppSpacing.sm),
                FutureBuilder<Map<String, dynamic>>(
                  future: receipt,
                  builder: (context, snapshot) {
                    final row = snapshot.data;
                    final expired = row?['state'] == 'expired';
                    return _InfoRow(
                      icon: AppIcons.download04,
                      label: loc.nxDelivered,
                      value: expired
                          ? loc.ncmExpired
                          : row == null
                          ? '—'
                          : '${row['delivered']} / ${row['total']}',
                    );
                  },
                ),
              ],
              if (readers.isNotEmpty)
                ConstrainedBox(
                  constraints: BoxConstraints(
                    maxHeight: MediaQuery.sizeOf(context).height * .35,
                  ),
                  child: ListView.builder(
                    shrinkWrap: true,
                    primary: false,
                    itemCount: readers.length,
                    itemBuilder: (context, index) {
                      final uid = readers[index];
                      final name = _displayNameOf(uid);
                      return ListTile(
                        contentPadding: EdgeInsets.zero,
                        dense: true,
                        title: Text(
                          name.isEmpty ? uid : name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        subtitle: Text(
                          format.format(room.lastRead[uid]!.toLocal()),
                        ),
                        onTap: () {
                          Navigator.of(context).pop();
                          _openSenderProfile(uid);
                        },
                      );
                    },
                  ),
                ),
              const SizedBox(height: AppSpacing.lg),
            ],
          );
        },
      ),
    );
  }

  bool _canDeleteForEveryone(List<String> ids) {
    if (_conversation.isSpace && _conversation.permits(_myUid, 'moderate'))
      return true;
    return ids.every((id) => _timeline?.find(id)?.senderId == _myUid);
  }

  Future<void> _confirmDeleteMessages(List<String> ids) async {
    if (ids.isEmpty) return;
    final loc = AppLocalizations.of(context);
    final canEveryone = _canDeleteForEveryone(ids);
    final everyoneLabel = widget.kind == NChatKind.direct
        ? loc.ncDeleteAlsoFor(_peerName)
        : loc.ncDeleteAlsoForEveryone;

    final res = await AppDialog.confirmWithOption(
      context,
      title: loc.ncDeleteMessage,
      body: loc.ncDeleteMessagePrompt,
      confirmLabel: loc.ncDelete,
      cancelLabel: loc.ncCancel,
      optionLabel: canEveryone ? everyoneLabel : null,
      danger: true,
    );
    if (!res.confirmed || !_current) return;
    if (res.option && canEveryone && !_canDeleteForEveryone(ids)) {
      AppNotification.error(loc.novaAccessDenied);
      return;
    }

    final targetsPeer = canEveryone && res.option &&
        ids.any((id) => _timeline?.find(id)?.senderId != _myUid);
    final reason = targetsPeer ? await roomModerationReason(context) : '';
    if (reason == null || !_current || !mounted) return;
    final delay = roomMotion(context);
    if (delay != Duration.zero) {
      _removing.addAll(ids);
      _messagesChanged.value++;
      await Future<void>.delayed(delay);
      if (!_current) return;
    }
    final changed = await _change(
      () => canEveryone && res.option
          ? _chat.deleteMessagesForEveryone(widget.conversationId, ids, reason: reason)
          : _chat.hideMessagesForMe(widget.conversationId, ids),
    );
    if (!_current) return;
    _removing.removeAll(ids);
    _messagesChanged.value++;
    if (changed) _exitSelection();
  }

  Future<bool> _change(Future<void> Function() action) async {
    if (!_current) return false;
    try {
      await action();
      return true;
    } catch (error) {
      Logs.messages.log('Chat change failed: $error');
      if (_current) {
        AppNotification.error(
          error is NovaMemberException && error.message == 'pin_limit'
              ? AppLocalizations.of(context).roomLimit
              : spaceFailure(context, error),
        );
      }
      return false;
    }
  }

  ReactionController _reaction(String id) => _reactions.putIfAbsent(
    id,
    () => ReactionController(
      _myUid,
      (emoji) =>
          _change(() => _chat.toggleReaction(widget.conversationId, id, emoji)),
    )..sync(_timeline?.find(id)?.reactions ?? const {}),
  );

  void _react(String id, String emoji) {
    if (!_current || _muted || _timeline?.find(id)?.deleted != false) return;
    unawaited(_reaction(id).toggle(emoji));
  }

  Future<void> _showReactors(ChatMessage message) async {
    final reaction = _reaction(message.id);
    final loc = AppLocalizations.of(context);
    final uid = await AppBottomSheet.show<String>(
      context,
      title: loc.roomReactions,
      heightFactor: .55,
      scrollable: false,
      child: ListenableBuilder(
        listenable: Listenable.merge([
          reaction,
          _messagesChanged,
          _members.directory,
        ]),
        builder: (context, _) {
          final current = _timeline?.find(message.id);
          if (!_current || current == null || current.deleted)
            return Text(loc.msgPreviewDeleted);
          final rows = [
            for (final entry in reaction.visible(current.reactions).entries)
              for (final user in entry.value) (entry.key, user),
          ];
          if (rows.isEmpty) return Text(loc.ncNoResults);
          return ListView.builder(
            itemCount: rows.length,
            itemBuilder: (context, index) {
              final (emoji, user) = rows[index];
              final name = _displayNameOf(user);
              return ListTile(
                title: Text(name.isEmpty ? loc.ncProfile : name),
                leading: Text(emoji),
                onTap: () => Navigator.pop(context, user),
              );
            },
          );
        },
      ),
    );
    if (uid != null && _current) _openSenderProfile(uid);
  }

  Future<void> _reportMessage(ChatMessage message) async {
    final loc = AppLocalizations.of(context);
    final reason = await AppDialog.input(
      context,
      title: loc.msgReport,
      hint: loc.msgReportReasonHint,
      confirmLabel: loc.msgReport,
      maxLines: 3,
    );
    if (reason == null || !_current) return;
    if (await _change(
      () => _chat.reportMessage(widget.conversationId, message.id, reason),
    )) {
      AppNotification.success(loc.msgReportSent);
    }
  }

  Future<void> _forwardMessages(List<ChatMessage> messages) async {
    if (!_current || messages.isEmpty) return;
    final ordered = messages.sorted(
      (a, b) => (_timeline?.indexOf(b.id) ?? 0).compareTo(
        _timeline?.indexOf(a.id) ?? 0,
      ),
    );
    final sent = await showNChatForward(
      context,
      conversationId: widget.conversationId,
      messages: ordered,
    );
    if (sent && _current && _selecting) _exitSelection();
  }

  void _copySelection() {
    final loc = AppLocalizations.of(context);
    final all = _allMessages();
    final picked = all.where((m) => _selected.contains(m.id)).toList()
      ..sort(
        (a, b) =>
            (a.createdAt ?? DateTime(0)).compareTo(b.createdAt ?? DateTime(0)),
      );
    final text = picked
        .map((m) => m.text)
        .where((t) => t.isNotEmpty)
        .join('\n');
    if (text.isEmpty) return;
    Clipboard.setData(ClipboardData(text: text));
    AppNotification.success(loc.msgCopied);
    _exitSelection();
  }

  bool _isCallEvent(NChatEventKind kind) =>
      kind == NChatEventKind.callIncoming ||
      kind == NChatEventKind.callOutgoing ||
      kind == NChatEventKind.callMissed;

  String _callDurationLabel(int seconds) {
    final safe = math.max(0, seconds);
    final locale = AppLocalizations.of(context).localeName;
    final pair = NumberFormat('00', locale);
    final digits = NumberFormat('0', locale);
    return [
      if (safe >= 3600) digits.format(safe ~/ 3600),
      (safe >= 3600 ? pair : digits).format((safe ~/ 60) % 60),
      pair.format(safe % 60),
    ].join(':');
  }

  Widget _buildEventChip(
    AppLocalizations loc,
    ChatMessage message,
    NChatEventKind event,
  ) {
    final time = message.createdAt == null
        ? ''
        : DateFormat.Hm(loc.localeName).format(message.createdAt!.toLocal());
    final callStatus = message.extras['callStatus']?.toString() ?? '';
    if (_isCallEvent(event) && callStatus.isNotEmpty) {
      final video = message.extras['callType']?.toString() == 'video';
      final outgoing = message.senderId == _myUid;
      String label;
      switch (callStatus) {
        case 'answered':
          final base = outgoing ? loc.ncCallOutgoing : loc.ncCallIncoming;
          label = '$base · ${_callDurationLabel(nchatDurationOf(message))}';
          break;
        case 'declined':
          label = loc.ncCallDeclined;
          break;
        case 'busy':
          label = loc.ncCallBusy;
          break;
        default:
          label = outgoing ? loc.ncCallNoAnswer : loc.ncCallMissed;
          break;
      }
      return NChatEventChip(
        icon: video ? AppIcons.video01 : _eventIcon(event),
        label: label,
        time: time,
        danger:
            !outgoing && callStatus != 'answered' && callStatus != 'declined',
      );
    }
    return NChatEventChip(
      icon: _eventIcon(event),
      label: _eventLabel(loc, event),
      time: time,
      danger: event == NChatEventKind.callMissed,
    );
  }

  HugeIconData _eventIcon(NChatEventKind kind) {
    switch (kind) {
      case NChatEventKind.callIncoming:
        return AppIcons.call;
      case NChatEventKind.callOutgoing:
        return AppIcons.call02;
      case NChatEventKind.callMissed:
        return AppIcons.call;
      case NChatEventKind.joined:
        return AppIcons.userAdd01;
      case NChatEventKind.left:
        return AppIcons.logout02;
      case NChatEventKind.pinned:
        return AppIcons.pin;
    }
  }

  String _eventLabel(AppLocalizations loc, NChatEventKind kind) {
    switch (kind) {
      case NChatEventKind.callIncoming:
        return loc.ncCallIncoming;
      case NChatEventKind.callOutgoing:
        return loc.ncCallOutgoing;
      case NChatEventKind.callMissed:
        return loc.ncCallMissed;
      case NChatEventKind.joined:
        return loc.ncJoined;
      case NChatEventKind.left:
        return loc.ncLogOut;
      case NChatEventKind.pinned:
        return loc.ncPin;
    }
  }

  bool _hiddenReply(String id) =>
      id.isNotEmpty && _timeline?.hidden(id) == true;

  Widget _buildBubble(
    AppLocalizations loc,
    ChatMessage message,
    ConversationLayout layout, {
    bool interactive = true,
    List<ChatMessage> album = const [],
    bool grouped = true,
  }) {
    final index = _timeline?.indexOf(message.id) ?? -1;
    final mine = message.senderId == _myUid;
    final replied = _quote(message.replyToId);
    final hasReply =
        !_hiddenReply(message.replyToId) &&
        (message.replyToId.isNotEmpty || message.replyPreview.isNotEmpty);
    final replyName = !hasReply
        ? ''
        : replied != null
        ? _senderLabelFor(replied)
        : message.replyToId.isEmpty
        ? _replySenderLabel(message)
        : '';
    final replyText = !hasReply
        ? ''
        : replied != null
        ? messagePreview(loc, replied)
        : message.replyToId.isNotEmpty || message.replyPreview.isEmpty
        ? loc.roomMissingReply
        : message.replyPreview;
    final selected = _highlightId == message.id;
    final sender = _roomSender(message, loc);
    final enabled = interactive && !_selecting;
    final canInteract = enabled && !_muted;
    final mixed = album.length > index + 1;
    final delivery = mixed
        ? NChatDelivery.sending
        : nchatReceipt(
            _conversation,
            message.senderId,
            album.isEmpty ? message.createdAt : album.last.createdAt,
          );
    final showTail =
        !grouped || !layout.joinedBelow(index - math.max(0, album.length - 1));
    final joinedAbove = grouped && layout.joinedBelow(index + 1);
    final forwardedFrom = _forwardedSenderLabel(message);
    final senderName = _senderLabelFor(message);

    final reaction = _reaction(message.id);
    NChatBubble buildBubble() => NChatBubble(
      album: album,
      pending: mixed ? _outbox.snapshot : const [],
      canRetry: _canPost,
      openAlbumItem: enabled ? _openMedia : null,
      albumActions: enabled ? _showMessageActions : null,
      onAlbumDoubleTap: canInteract && album.isNotEmpty && _flag('doubleTap')
          ? (item) => _react(item.id, _setting('quickReaction'))
          : null,
      canPlayVoice: enabled && message.mediaUrl.isNotEmpty,
      message: message,
      mine: mine,
      delivery: delivery,
      showTail: showTail,
      joinedAbove: joinedAbove,
      replyName: replyName,
      replyText: replyText,
      forwardedFrom: forwardedFrom,
      selected: selected,
      reactions: reaction.visible(message.reactions),
      onViewReactions: enabled ? () => _showReactors(message) : null,
      myUid: _myUid,
      senderName: senderName,
      roomSender: sender,
      conversationId: widget.conversationId,
      showSender: !layout.continuesSender(index),
      mentions: _members.directory.value.byHandle,
      onProfile: enabled ? _openSenderProfile : null,
      onLinkTap: enabled ? _openLink : null,
      nameOf: _displayNameOf,
      onVotePoll: canInteract
          ? (index) => _change(
              () => _chat.votePoll(widget.conversationId, message.id, index),
            )
          : null,
      onToggleTask: canInteract
          ? (taskId) => _change(
              () => _chat.toggleChecklistTask(
                widget.conversationId,
                message.id,
                taskId,
              ),
            )
          : null,
      onOpenAttachment: enabled ? () => _openAttachmentTarget(message) : null,
      onReactionTap: canInteract ? (emoji) => _react(message.id, emoji) : null,
      onTapReply:
          enabled &&
              hasReply &&
              replied?.deleted != true &&
              message.replyToId.isNotEmpty
          ? () => _jumpToMessage(message.replyToId)
          : null,
      onTap: !interactive
          ? null
          : _selecting
          ? () => _toggleSelection(message)
          : null,
      onTapImage: !interactive
          ? null
          : _selecting
          ? () => _toggleSelection(message)
          : () => unawaited(_openMedia(message)),
      onDoubleTap: canInteract && !message.deleted && _flag('doubleTap')
          ? () => _react(message.id, _setting('quickReaction'))
          : null,
      onLongPress: interactive
          ? () {
              if (_selecting) {
                _toggleSelection(message);
              } else {
                _showMessageActions(message);
              }
            }
          : null,
    );

    return NChatSwipeToReply(
      enabled: enabled && _canPost && !message.deleted && _flag('swipeReply'),
      haptics: _flag('haptics'),
      onReply: () => _startReply(message),
      child: ListenableBuilder(
        listenable: reaction,
        builder: (_, _) => buildBubble(),
      ),
    );
  }

  RoomSender _roomSender(ChatMessage message, AppLocalizations loc) {
    final uid = message.senderId;
    if (_group) {
      return RoomSender.resolve(_conversation, uid, _members[uid] ?? const {}, loc);
    }
    if (uid != _myUid) return RoomSender.direct(uid == _peerUid ? _peer : const {});
    if (_ownSender case final sender?) return sender;
    final document = SocialService.instance.accountDocument;
    return _ownSender = RoomSender.direct({
      'verified': UserIdentity.isVerified(document).toString(),
      if (UserRead.str(document, 'clanId').isNotEmpty)
        'clanTag': UserRead.str(document, 'clanTag'),
    });
  }

  String _senderLabelFor(ChatMessage message) {
    final live = _members[message.senderId]?['nickname']?.trim() ?? '';
    if (live.isNotEmpty) return live;
    if (message.senderId == _myUid) return SocialService.instance.nickname;
    if (!_group && message.senderId == _peerUid) return _peerName;
    final stored = message.extras['senderName']?.toString().trim() ?? '';
    if (stored.isNotEmpty) return stored;
    final resolved =
        _mediaSenderProfiles[message.senderId]?['nickname']?.trim() ?? '';
    if (resolved.isNotEmpty) return resolved;
    return '?';
  }

  String _replySenderLabel(ChatMessage message) {
    final stored = (message.extras['replySenderName'] ?? '').toString().trim();
    if (stored.isNotEmpty) return stored;
    final senderId = (message.extras['replySenderId'] ?? '').toString().trim();
    if (senderId.isEmpty) return '';
    if (senderId == _myUid) return SocialService.instance.nickname;
    if (!_group && senderId == _peerUid) return _peerName;
    return _members[senderId]?['nickname'] ??
        _mediaSenderProfiles[senderId]?['nickname']?.trim() ??
        '';
  }

  String _forwardedSenderLabel(ChatMessage message) {
    if (message.hidesForwardedSender) return '';
    if (message.forwardedSenderName.isNotEmpty) {
      return message.forwardedSenderName;
    }
    final senderId = message.forwardedSenderId;
    if (senderId.isEmpty) return '';
    if (senderId == _myUid) return SocialService.instance.nickname;
    if (senderId == _peerUid && widget.kind == NChatKind.direct) {
      return _peerName;
    }
    final resolved =
        _members[senderId]?['nickname'] ??
        _mediaSenderProfiles[senderId]?['nickname']?.trim() ??
        '';
    if (resolved.isNotEmpty) return resolved;
    return '';
  }

  Future<void> _resolveMediaSenderProfiles(
    Iterable<ChatMessage> messages,
  ) async {
    if (widget.kind == NChatKind.direct) return;
    final senderIds = messages
        .map((message) => message.senderId.trim())
        .where(
          (id) =>
              id.isNotEmpty &&
              id != _myUid &&
              _members[id] == null &&
              !_mediaSenderProfiles.containsKey(id),
        )
        .toSet()
        .toList();
    if (senderIds.isEmpty) return;
    try {
      final profiles = await _chat
          .memberInfos(senderIds)
          .timeout(const Duration(seconds: 3));
      for (final profile in profiles) {
        final uid = profile['uid']?.trim() ?? '';
        if (uid.isNotEmpty) {
          _mediaSenderProfiles[uid] = Map<String, String>.unmodifiable(profile);
        }
      }
    } catch (err) {
      Logs.messages.log('media sender resolution failed: $err');
    }
  }

  Future<void> _openMedia(ChatMessage message) async {
    if (_openingMedia ||
        !_current ||
        message.mediaUrl.isEmpty ||
        message.deleted)
      return;
    _openingMedia = true;
    try {
      final media = _allMessages()
          .where(
            (item) =>
                !item.deleted &&
                item.mediaUrl.isNotEmpty &&
                (item.type == MessageType.image ||
                    item.type == MessageType.video ||
                    item.type == MessageType.gif),
          )
          .toList();
      if (_timeline?.find(message.id) == null) return;
      unawaited(_resolveMediaSenderProfiles(media));
      await NChatMediaViewer.open(
        context,
        messages: media,
        initial: message,
        room: _conversation,
        profiles: {
          ..._mediaSenderProfiles,
          if (!_group) _peerUid: {...widget.peerInfo, 'nickname': _peerName},
          _myUid: {
            'nickname': SocialService.instance.nickname,
            'avatar': SocialService.instance.avatar,
          },
          for (final m in media)
            if (_members[m.senderId] case final card?) m.senderId: card,
        },
        tagFor: (item) => 'media:${widget.conversationId}:${item.id}',
        onJump: _jumpToMessage,
        onReply: _canPost ? _startReply : null,
        onSenderInfo: _openSenderProfile,
        onForward: (item) => _forwardMessages([item]),
        onDelete: (item) => _confirmDeleteMessages([item.id]),
      );
    } finally {
      _openingMedia = false;
    }
  }

  void _openSenderProfile(String uid) {
    final target = uid.trim();
    if (!_current || !SocialService.validProfileUid(target)) return;
    if (target == _myUid) {
      NChatRoutes.push(context, const AndroidNChatAccountPage());
      return;
    }
    AndroidUserProfileSheet.show(
      context,
      peerUid: target,
      peerInfo: widget.kind == NChatKind.direct && target == _peerUid
          ? widget.peerInfo
          : _members[target] ?? _mediaSenderProfiles[target] ?? const {},
    );
  }

  Future<void> _openInvite(String raw) async {
    final loc = AppLocalizations.of(context);
    try {
      final conv = await _chat.resolveInvite(raw);
      if (!_current) return;
      if (conv == null || conv.kind == 'direct' || conv.kind == 'support') {
        AppNotification.warning(loc.ncInviteInvalid);
        return;
      }
      await openChatInvite(context, conv);
    } catch (error) {
      Logs.messages.log('Invite unavailable: ${error.runtimeType}');
      if (_current) AppNotification.error(novaErrorText(loc, error, fallback: loc.ncInviteInvalid));
    }
  }

  Future<void> _openLink(String url) async {
    if (!_current) return;
    final loc = AppLocalizations.of(context);
    final trimmed = url.trim();
    if (trimmed.isEmpty) return;
    final uri = Uri.tryParse(
      trimmed.toLowerCase().startsWith('n.chat/')
          ? 'https://$trimmed'
          : trimmed,
    );
    if (uri == null) return;
    if (uri.host == 'n.chat' && uri.pathSegments.firstOrNull == 'profile') {
      await openNovaProfileLink(context, uri);
      return;
    }
    if (CallRooms.isLink(uri)) {
      await CallRooms.openLink(context, uri);
      return;
    }
    if ((uri.scheme == 'https' || uri.scheme == 'http') &&
        (uri.host == 'n.chat' || uri.host == 'www.n.chat')) {
      await _openInvite(uri.replace(host: 'n.chat').toString());
      return;
    }

    if (uri.scheme.toLowerCase() == 'kumaanime') {
      final host = uri.host.isNotEmpty
          ? uri.host.toLowerCase()
          : (uri.pathSegments.isNotEmpty
                ? uri.pathSegments.first.toLowerCase()
                : '');
      if (host == 'clan') {
        final token = ClanInvite.parseToken(
          uri.queryParameters['invite'] ?? '',
        );
        if (token == null) {
          AppNotification.warning(loc.ncInviteInvalid);
          return;
        }
        await AndroidClanInvitePage.open(context, token);
        return;
      }
      if (host == 'chat' || host == 'join') {
        final token =
            uri.queryParameters['token'] ?? uri.queryParameters['invite'];
        final invite = token != null && token.isNotEmpty
            ? 'n.chat/private/$token'
            : uri.host.isNotEmpty
            ? uri.toString()
            : uri.queryParameters['id'] ??
                  uri.queryParameters['slug'] ??
                  uri.pathSegments.skip(1).join('/');
        await _openInvite(invite);
        return;
      }
      AppNotification.warning(loc.ncInviteInvalid);
      return;
    }

    if (!const {
      'https',
      'http',
      'auth.kumaanime',
      'mailto',
      'tel',
    }.contains(uri.scheme)) {
      AppNotification.warning(loc.ncInviteInvalid);
      return;
    }
    try {
      if (!await launchUrl(uri, mode: LaunchMode.externalApplication) &&
          _current) {
        AppNotification.error(loc.cbLinkError);
      }
    } catch (err) {
      Logs.messages.log('[NCHAT] message link failed: ${err.runtimeType}');
      if (!mounted) return;
      AppNotification.error(novaErrorText(loc, err, fallback: loc.cbLinkError));
    }
  }

  @override
  Widget build(BuildContext context) {
    return NChatLockGate(
      child: NChatAppearanceScope(
        room: widget.conversationId,
        child: Builder(builder: _roomBody),
      ),
    );
  }

  Widget _roomBody(BuildContext context) {
    final loc = AppLocalizations.of(context);
    if (_revoked) {
      return Scaffold(
        appBar: AppBar(leading: BackButton(onPressed: _close)),
        body: Center(child: Text(loc.msgStartChatFailed)),
      );
    }
    final iBlockedPeer =
        widget.kind == NChatKind.direct && _chat.blocked.contains(_peerUid);
    final blockedNotice = _muted
        ? loc.roomMuted
        : _group && _room.value != null && !_canPost
        ? loc.roomReadOnly
        : iBlockedPeer
        ? loc.msgBlockedBanner
        : _blockedByPeer
        ? loc.msgBlockedByPeer
        : '';

    final room = PopScope(
      canPop: !_attachmentsOpen && !_selecting,
      onPopInvokedWithResult: (popped, _) {
        if (popped || !mounted) return;
        if (_selecting) {
          _exitSelection();
        } else if (_attachmentsOpen) {
          setState(() => _attachmentsOpen = false);
        }
      },
      child: Scaffold(
        backgroundColor: NChatLook.of(context).background,
        resizeToAvoidBottomInset: false,
        body: NChatBackdrop(
          child: SafeArea(
            top: false,
            bottom: false,
            child: ChatViewport(
              timeline: _RoomTimeline(
                header: _selecting
                    ? _buildSelectionHeader(loc)
                    : ListenableBuilder(
                        listenable: _headerChanges,
                        builder: (_, _) => LayoutBuilder(
                          builder: (context, box) =>
                              _buildHeader(loc, box.maxWidth),
                        ),
                      ),
                pinned: ListenableBuilder(
                  listenable: _pinChanges,
                  builder: (_, _) => _pinBanner(loc),
                ),
                showJump: _showJumpFab,
                jumpToBottom: _jumpToBottom,
                unread: _unread,
                child: ListenableBuilder(
                  listenable: _timelineChanges,
                  builder: (context, _) => NChatConversationTransition(
                    child: _buildMessageArea(context, loc, _allMessages()),
                  ),
                ),
              ),
              footer: NChatComposer(
                controller: _composer,
                offline:
                    _failed &&
                    (_allMessages().isNotEmpty || _outbox.length > 0),
                retry: _retry,
                builder: (context) => _buildFooter(context, loc, blockedNotice),
              ),
              panel: _attachmentsOpen && !_selecting && _canPost
                  ? ListenableBuilder(
                      listenable: _composer,
                      builder: (context, _) => AndroidAttachmentSheet(
                        onResult: _composer.editing || _composer.sending
                            ? null
                            : _handleAttachment,
                        onCatalogSticker: (item) => _handleAttachment(
                          MessageType.sticker, item.url, sticker: item.metadata,
                        ),
                        onEmojiPicked: (emoji) {
                          if (!_canPost) return;
                          if (!_composer.applyPickerInput(emoji, maxLength: kChatTextLimit)) {
                            AppNotification.warning(loc.epTextTooLong);
                          }
                        },
                      ),
                    )
                  : null,
            ),
          ),
        ),
      ),
    );
    return CallbackShortcuts(
      bindings: {
        if (!_selecting) ...{
          const SingleActivator(
            LogicalKeyboardKey.keyF,
            control: true,
            includeRepeats: false,
          ): _openMessageSearch,
          const SingleActivator(
            LogicalKeyboardKey.keyF,
            meta: true,
            includeRepeats: false,
          ): _openMessageSearch,
        },
        const SingleActivator(LogicalKeyboardKey.escape): () {
          if (_selecting) {
            _exitSelection();
          } else if (_attachmentsOpen) {
            _closeEmojiPanel();
          } else {
            _close();
          }
        },
      },
      child: Focus(autofocus: true, skipTraversal: true, child: room),
    );
  }

  Widget _buildFooter(
    BuildContext context,
    AppLocalizations loc,
    String blockedNotice,
  ) {
    final draftReply = _composer.reply;
    final reply = draftReply == null
        ? null
        : _timeline?.find(draftReply.id) ?? draftReply;
    final replyPeer = _group && reply != null
        ? _members[reply.senderId]
        : _peer;
    if (_selecting) return _selectionActionBar(loc);
    return NChatMessageComposer(
      controller: _composer.input,
      focusNode: _inputFocus,
      myUid: _myUid,
      mentions: _group ? _members.directory : null,
      hint: loc.msgInputHint,
      onSend: _send,
      clearOnSend: false,
      sendOnEnter: _flag('sendOnEnter'),
      onPasteImage: Platform.isAndroid || Platform.isIOS ? _pasteImage : null,
      onTapReply: reply == null ? null : () => _jumpToMessage(reply.id),
      onRecording: _setRecording,
      onVoiceStart: _hidePanel,
      haptics: _flag('haptics'),
      sending: _composer.sending,
      onCamera: _openCamera,
      onAttach: _openAttachMenu,
      onSticker: _openEmoji,
      pickerOpen: _attachmentsOpen,
      onVoiceNote: _sendVoiceNote,
      onVoiceFailed: AppNotification.error,
      onChanged: _composer.changed,
      replyName: reply == null ? '' : _senderLabelFor(reply),
      replyHandle: reply == null
          ? ''
          : reply.senderId == _myUid
          ? SocialService.instance.username
          : (replyPeer?['username'] ?? ''),
      replyText: reply == null ? _composer.originalText : messagePreview(loc, reply),
      onCancelReply: _composer.cancelReply,
      editing: _composer.editing,
      onCancelEdit: _composer.cancelEdit,
      enabled: _canPost,
      blockedNotice: blockedNotice,
    );
  }

  Widget _pinBanner(AppLocalizations loc) {
    final pins = _pins.messages;
    if (pins.isEmpty) return const SizedBox.shrink();
    final cursor = _pinnedCursor.value % pins.length;
    final pin = pins[pins.length - 1 - cursor];
    return _PinnedBanner(
      title: cursor == 0
          ? loc.ncPinnedMessage
          : loc.ncPinnedMessageNumbered(cursor + 1),
      label: messagePreview(loc, pin),
      thumbnail:
          (pin.type == MessageType.image || pin.type == MessageType.video) &&
              pin.mediaUrl.isNotEmpty
          ? NChatMediaThumbnail(room: widget.conversationId, message: pin)
          : null,
      count: pins.length,
      active: cursor,
      onTap: () {
        _jumpToMessage(pin.id);
        if (pins.length > 1) _pinnedCursor.value = (cursor + 1) % pins.length;
      },
      onList: _showPinnedMessages,
      expanded: _pinExpanded,
      toggle: () {
        _pinExpanded = !_pinExpanded;
        _pinnedCursor.value += pins.length;
      },
    );
  }

  Widget _buildHeader(AppLocalizations loc, double width) {
    final isDirect = !_group;
    final typing = _conversation.typing.keys.where(
      (uid) =>
          uid != _myUid &&
          _conversation.participants.contains(uid) &&
          !_conversation.mutedMembers.contains(uid) &&
          _conversation.isTypingFresh(uid),
    );
    final names = _group
        ? typing
              .map(_displayNameOf)
              .where((s) => s.isNotEmpty)
              .take(2)
              .join(', ')
        : '';
    final online = _members.online.value;
    final subs = _conversation.subscriberCount > 0
        ? _conversation.subscriberCount
        : int.tryParse(widget.peerInfo['subscriberCount'] ?? '') ?? 0;
    final participants = _conversation.participants.isNotEmpty
        ? _conversation.participants.length
        : int.tryParse(widget.peerInfo['participantCount'] ?? '') ?? 0;
    final count = NumberFormat.decimalPattern(loc.localeName);
    final countSubtitle = widget.kind == NChatKind.support
        ? null
        : isDirect
        ? null
        : widget.kind == NChatKind.channel
        ? (subs > 0
              ? loc.ncSubscribers(
                  NumberFormat.compact(locale: loc.localeName).format(subs),
                )
              : null)
        : (participants > 0
              ? loc.ncMemberCount(count.format(participants))
              : null);
    final now = DateTime.now();
    final recording = _conversation.recording.entries
        .where(
          (e) =>
              e.key != _myUid &&
              _conversation.canPost(e.key) &&
              now.difference(e.value).inSeconds >= 0 &&
              now.difference(e.value).inSeconds < 6,
        )
        .firstOrNull;
    final subtitle = recording != null
        ? loc.roomRecording(_displayNameOf(recording.key)).trim()
        : names.isNotEmpty
        ? loc.roomTyping(names)
        : countSubtitle != null
        ? online > 0
              ? '$countSubtitle · ${loc.ncOnlineCount(count.format(online))}'
              : countSubtitle
        : widget.peerInfo['description']?.isNotEmpty == true
        ? widget.peerInfo['description']!
        : !isDirect && _conversation.description.isNotEmpty
        ? _conversation.description
        : presenceLine(loc, _peerPresence, typing: typing.isNotEmpty);
    final showPeer = isDirect && !_blockedByPeer && !_chat.blocked.contains(_peerUid);
    final user = showPeer && !_peerIsBot;
    final directAllowed = user && _peerUid != _myUid;
    final title = _roomTitle;
    final showBoard = _group && _room.value != null && _conversation.isSpace;
    // Budget against the chat pane, not the full display in split view.
    final inset = width >= 600 ? AppSpacing.lg : AppSpacing.xs;
    final leading = widget.embedded ? AppSpacing.md : AppSpacing.touchTarget;
    final nameWidth =
        MediaQuery.textScalerOf(context).scale(16).clamp(16.0, 24.0) * 6;
    var space =
        width -
        2 * inset -
        leading -
        nameWidth -
        44 -
        AppSpacing.sm -
        AppSpacing.touchTarget * (showBoard ? 2 : 1);
    final canCall = _canUseTogether || directAllowed;
    final voice = canCall && space >= AppSpacing.touchTarget;
    if (voice) space -= AppSpacing.touchTarget;
    final video = directAllowed && space >= AppSpacing.touchTarget;
    if (video) space -= AppSpacing.touchTarget;
    final search = space >= AppSpacing.touchTarget;
    final unreadBoard =
        showBoard &&
        !_chat.muted.contains(_conversation.id) &&
        BoardReads.unseen(_myUid, _conversation.id, _conversation.lastBoardAt);
    return NChatFloatingHeader(
      title: title,
      subtitle: subtitle,
      avatarHeroTag: 'nchat-room:${widget.conversationId}',
      animatedActivity: recording != null || typing.isNotEmpty,
      avatar: isDirect
          ? (showPeer ? _peer['avatar'] ?? '' : '')
          : (_conversation.avatar.isNotEmpty
                ? _conversation.avatar
                : (widget.peerInfo['avatar'] ?? '')),
      userId: user ? _peerUid : null,
      decorationId: user ? (_peer['decoration'] ?? '') : '',
      frameId: user ? (_peer['frame'] ?? '') : '',
      verified: isDirect ? _peerVerified : _conversation.verified,
      clanTag: isDirect ? _peerClanTag : '',
      onTapTitle: _openHeaderTitle,
      online: showPeer && nchatOnline(_peerPresence),
      typing: recording == null && names.isEmpty && typing.isNotEmpty,
      showBack: !widget.embedded,
      onBack: _close,
      actions: [
        if (showBoard)
          Badge(
            isLabelVisible: unreadBoard,
            alignment: AlignmentDirectional.topEnd,
            offset: const Offset(-7, 7),
            backgroundColor: context.appColors.accent,
            child: _HeaderAction(
              icon: AppIcons.dashboardSquare01,
              label: unreadBoard
                  ? '${loc.ncBoard} · ${loc.msgFilterUnread}'
                  : loc.ncBoard,
              onTap: _openBoard,
            ),
          ),
        if (video)
          _HeaderAction(
            icon: AppIcons.video01,
            label: loc.ncCallVideo,
            onTap: () => _startCall(CallType.video),
          ),
        if (voice)
          _HeaderAction(
            icon: _group ? AppIcons.headphones : AppIcons.call,
            label: _group ? loc.ntEntryTitle : loc.ncCall,
            onTap: () => _startCall(CallType.voice),
          ),
        if (search)
          _HeaderAction(
            icon: AppIcons.search01,
            label: loc.ncChatSearch,
            onTap: _openMessageSearch,
          ),
        _HeaderAction(
          key: _menuAnchorKey,
          icon: AppIcons.moreHorizontal,
          label: MaterialLocalizations.of(context).showMenuTooltip,
          onTap: () => _showChatMenu(
            voice: canCall && !voice,
            video: directAllowed && !video,
            search: !search,
          ),
        ),
      ],
    );
  }

  Widget _buildSelectionHeader(AppLocalizations loc) {
    final picked = [
      for (final id in _selected)
        if (_timeline?.find(id) case final row?) row,
    ];
    return NChatFloatingHeader(
      title: loc.ncSelected(_selected.length),
      subtitle: loc.ncSelectMessages,
      showAvatar: false,
      onBack: _exitSelection,
      actions: [
        if (picked.isNotEmpty && picked.every((message) => canForwardMessage(message, _myUid)))
          _HeaderAction(
            icon: AppIcons.share01,
            label: loc.ncForward,
            onTap: () => _forwardMessages(picked),
          ),
        _HeaderAction(
          icon: AppIcons.copy01,
          label: loc.ncCopy,
          onTap: _copySelection,
        ),
        _HeaderAction(
          icon: AppIcons.delete02,
          label: loc.ncDelete,
          danger: true,
          onTap: () => _confirmDeleteMessages(_selected.toList()),
        ),
      ],
    );
  }

  Widget _pendingBubble(
    AppLocalizations loc,
    PendingText item,
    List<ChatMessage> album,
    bool continuesSender,
  ) {
    final id = item.message.replyToId;
    final reply = _hiddenReply(id) || item.reply?.isExpired == true
        ? null
        : _quote(id) ??
              (_timeline?.fromCache == false && _timeline?.hasMore == false
                  ? null
                  : item.reply);
    return Column(
      key: ValueKey(item.message.id),
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        NChatBubble(
          message: item.message,
          conversationId: widget.conversationId,
          pending: album.isNotEmpty
              ? _outbox.snapshot
              : item.localPath.isNotEmpty ? [item] : const [],
          canRetry: _canPost,
          album: album,
          canPlayVoice: false,
          mine: true,
          showSender: !continuesSender,
          roomSender: _roomSender(item.message, loc),
          senderName: _senderLabelFor(item.message),
          delivery: album.length > 1 ? NChatDelivery.sending : _pendingStatus(item),
          replyName: reply == null ? '' : item.replyName,
          replyText: reply != null
              ? messagePreview(loc, reply)
              : id.isEmpty
              ? ''
              : loc.roomMissingReply,
          mentions: _members.directory.value.byHandle,
          onProfile: _openSenderProfile,
          onLinkTap: _openLink,
        ),
        if (item.localPath.isEmpty && (item.failed || item.waiting))
          _PendingActions(
            room: widget.conversationId,
            item: item,
            canRetry: _canPost,
            edit: item.failed && item.message.type == MessageType.text && item.message.extras.isEmpty
                ? ListenableBuilder(
                    listenable: _retryChanges,
                    builder: (_, _) {
                      final edit =
                          _canPost &&
                          _composer.input.text.isEmpty &&
                          !_composer.editing &&
                          _composer.reply == null;
                      return AppIconButton(
                        icon: edit ? AppIcons.edit02 : AppIcons.copy01,
                        tooltip: edit ? loc.msgEdit : loc.ncCopy,
                        onPressed: () {
                          if (!item.failed || !_outbox.contains(item)) return;
                          if (!edit) {
                            Clipboard.setData(
                              ClipboardData(text: item.message.text),
                            );
                            AppNotification.success(loc.msgCopied);
                            return;
                          }
                          unawaited(
                            _delivery.discard(widget.conversationId, item),
                          );
                          _composer.replaceText(item.message.text);
                          if (reply != null) _startReply(reply);
                          _inputFocus.requestFocus();
                          _composer.changed(item.message.text);
                          _messagesChanged.value++;
                        },
                      );
                    },
                  ) : null,
          ),
      ],
    );
  }

  Widget _buildMessageArea(
    BuildContext context,
    AppLocalizations loc,
    List<ChatMessage> all,
  ) {
    final staged = _outbox.snapshot;
    final grouped = NChatLook.of(context).groupMessages;
    final savingGreeting = staged.length == 1 && staged.first.saving &&
        staged.first.message.type == MessageType.sticker &&
        StickerRegistry.lookup(staged.first.message.mediaUrl) != null;
    if (all.isEmpty && (staged.isEmpty || savingGreeting)) {
      if (_restoring) return const ChatMessagesSkeleton();
      if (!_emptyHistory && !_failed) return const ChatMessagesSkeleton();
      if (!_emptyHistory || !_delivery.restored(_myUid)) {
        return AndroidStateView.error(
          onAction: _retry,
          compact: true,
          scrollable: true,
        );
      }
      if (!_chat.available) {
        return AndroidStateView.offline(
          onAction: _retry,
          compact: true,
          scrollable: true,
        );
      }
      return NChatEmptyConversation(
        controller: _greeting,
        room: widget.conversationId,
        displayName: _roomTitle,
        onSend: _canPost ? _sendGreeting : null,
        haptics: _flag('haptics'),
      );
    }

    final unread = _flag('showUnread') ? _unreadAnchorId : '';
    final layout = ConversationLayout(all, unread);
    final dates = DateFormat.yMMMd(loc.localeName);
    return NChatMessageList(
      controller: _scrollController,
      owner: _myUid,
      room: widget.conversationId,
      messages: all,
      pending: staged,
      loading: _loadingOlder,
      anchors: _bubbleAnchors,
      selecting: _selecting,
      removing: _removing,
      unread: unread,
      indexOf: (id) => _timeline?.indexOf(id),
      onViewport: _timeline?.watchViewport,
      pendingBuilder: (item, album, continuesSender) =>
          _pendingBubble(loc, item, album, continuesSender),
      signature: (index, last) {
        final m = all[index];
        final card = _members[m.senderId];
        return (
          loc,
          _styleVersion,
          grouped,
          _muted,
          _canPost,
          _selecting,
          _selected.contains(m.id),
          _highlightId == m.id,
          _members.directory.value,
          card,
          _conversation.memberRoles[m.senderId],
          _conversation.customRoles[_conversation.memberRoles[m.senderId]],
          _conversation.roleNames[m.senderId],
          _conversation.admins.contains(m.senderId),
          _conversation.ownerId == m.senderId,
          _conversation.moderators.contains(m.senderId),
          _quote(m.replyToId),
          _hiddenReply(m.replyToId),
          layout.showsDate(index),
          layout.continuesSender(index),
          layout.joinedBelow(index),
          layout.joinedBelow(index + 1),
          m.id == unread,
          m.senderId == _myUid
              ? nchatReceipt(
                  _conversation,
                  m.senderId,
                  last.createdAt,
                )
              : null,
        );
      },
      builder: (index, album) {
        final message = all[index];
        final event = nchatEventOf(message);
        final showUnread = unread.isNotEmpty && message.id == unread;

        return Column(
          key: ValueKey(message.id),
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (layout.showsDate(index))
              NChatDateChip(dates.format(message.createdAt!.toLocal())),
            if (showUnread)
              NChatUnreadDivider(loc.ncUnreadCount(_initialUnread)),
            _BubbleAnchor(
              id: message.id,
              registry: _bubbleAnchors,
              child: event != null
                  ? _buildEventChip(loc, message, event)
                  : _selecting
                  ? _selectableRow(loc, message, layout)
                  : _buildBubble(
                      loc,
                      message,
                      layout,
                      album: album,
                      grouped: grouped,
                    ),
            ),
          ],
        );
      },
    );
  }

  Widget _selectionActionBar(AppLocalizations loc) {
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.lg,
          vertical: AppSpacing.sm,
        ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(
            maxWidth: NChatTokens.maxComposerWidth,
          ),
          child: AppButton.primary(
            expand: true,
            icon: AppIcons.share01,
            label: loc.ncForward,
            onPressed: _selected.isEmpty || _selected.any((id) {
              final message = _timeline?.find(id);
              return message == null || !canForwardMessage(message, _myUid);
            })
                ? null
                : () => _forwardMessages(
                    _allMessages()
                        .where((m) => _selected.contains(m.id))
                        .toList(),
                  ),
          ),
        ),
      ),
    );
  }

  Widget _selectableRow(
    AppLocalizations loc,
    ChatMessage message,
    ConversationLayout layout,
  ) {
    final checked = _selected.contains(message.id);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => _toggleSelection(message),
      child: ColoredBox(
        color: checked
            ? NChatTokens.accent.withValues(alpha: 0.12)
            : Colors.transparent,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Padding(
              padding: const EdgeInsetsDirectional.only(start: AppSpacing.sm),
              child: _SelectionCheck(checked: checked),
            ),
            Expanded(child: _buildBubble(loc, message, layout)),
          ],
        ),
      ),
    );
  }
}

NChatDelivery _pendingStatus(PendingText item) => item.failed
    ? NChatDelivery.failed
    : item.serverId == null ? NChatDelivery.sending : NChatDelivery.sent;

class _PendingActions extends StatelessWidget {
  const _PendingActions({required this.room, required this.item, required this.canRetry, this.edit});
  final Widget? edit;
  final String room;
  final PendingText item;
  final bool canRetry;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final delivery = RoomDelivery.instance;
    return Padding(
            padding: const EdgeInsetsDirectional.only(end: AppSpacing.md),
            child: Wrap(
              alignment: WrapAlignment.end,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(item.waiting ? loc.roomOfflineQueued : switch (item.error) {
                  'slow_mode' || 'message_rate' => loc.roomSlowMode,
                  'spam_filtered' => loc.roomSpam,
                  'too-large' => loc.ncFileTooBig,
                  'storage' => loc.roomStorageFailed,
                  _ => loc.msgSendFailed,
                }, style: context.appColors.typography.caption.copyWith(
                  color: item.waiting ? context.appColors.textSub : context.appColors.danger,
                )),
                AppButton.text(label: loc.retry, onPressed: canRetry ? () {
                  if (item.failed || item.waiting) unawaited(delivery.retry(room, item));
                } : null),
                if (edit != null) edit!,
                AppIconButton(icon: AppIcons.delete02, tooltip: loc.ncDelete,
                  onPressed: () => delivery.discard(room, item)),
              ],
            ),
          );
  }
}

class _SelectionCheck extends StatelessWidget {
  const _SelectionCheck({required this.checked});

  final bool checked;

  @override
  Widget build(BuildContext context) {
    final palette = context.appColors;
    return AnimatedContainer(
      duration: NChatTokens.fast,
      width: 24,
      height: 24,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: checked ? NChatTokens.accent : Colors.transparent,
        border: Border.all(
          color: checked ? NChatTokens.accent : palette.textSub,
          width: 2,
        ),
      ),
      child: checked
          ? AppIcon(
              AppIcons.tick02,
              size: AppIconSize.xs,
              color: palette.onAccent,
            )
          : null,
    );
  }
}

class _BubbleAnchor extends StatefulWidget {
  const _BubbleAnchor({
    required this.id,
    required this.registry,
    required this.child,
  });

  final String id;
  final Map<String, BuildContext> registry;
  final Widget child;

  @override
  State<_BubbleAnchor> createState() => _BubbleAnchorState();
}

class _BubbleAnchorState extends State<_BubbleAnchor> {
  @override
  void initState() {
    super.initState();
    widget.registry[widget.id] = context;
  }

  @override
  void didUpdateWidget(_BubbleAnchor old) {
    super.didUpdateWidget(old);
    if (old.id == widget.id) return;
    if (old.registry[old.id] == context) old.registry.remove(old.id);
    widget.registry[widget.id] = context;
  }

  @override
  void dispose() {
    if (widget.registry[widget.id] == context) {
      widget.registry.remove(widget.id);
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

class _HeaderAction extends StatelessWidget {
  const _HeaderAction({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
    this.danger = false,
  });

  final Object icon;
  final String label;
  final VoidCallback onTap;
  final bool danger;

  @override
  Widget build(BuildContext context) {
    final palette = context.appColors;
    return AppIconButton(
      onPressed: onTap,
      tooltip: label,
      icon: icon,
      iconSize: AppIconSize.md,
      size: kMinInteractiveDimension,
      color: danger ? palette.danger : palette.accent,
    );
  }
}

class _RoomTimeline extends StatelessWidget {
  const _RoomTimeline({
    required this.header,
    required this.pinned,
    required this.showJump,
    required this.jumpToBottom,
    required this.unread,
    required this.child,
  });

  final Widget header;
  final Widget? pinned;
  final ValueNotifier<bool> showJump;
  final VoidCallback jumpToBottom;
  final ValueNotifier<int> unread;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final inset = MediaQuery.paddingOf(context).top;
    return LayoutBuilder(
      builder: (context, bounds) {
        final available = bounds.maxHeight - inset;
        final large = MediaQuery.textScalerOf(context).scale(14) > 20;
        return Column(
          children: [
            if (available >= 64) header,
            Expanded(
              key: const ValueKey('timeline'),
              child: ConstrainedBox(
                constraints: const BoxConstraints(
                  maxWidth: NChatTokens.maxComposerWidth + AppSpacing.xxxl,
                ),
                child: Column(
                  children: [
                    if (pinned != null && available >= (large ? 240 : 180))
                      pinned!,
                    Expanded(
                      key: const ValueKey('messages'),
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          GestureDetector(
                            excludeFromSemantics: true,
                            behavior: HitTestBehavior.translucent,
                            onTap: () => FocusScope.of(context).unfocus(),
                            child: child,
                          ),
                          PositionedDirectional(
                            end: AppSpacing.lg,
                            bottom: AppSpacing.md,
                            child: ValueListenableBuilder<bool>(
                              valueListenable: showJump,
                              builder: (context, visible, fab) {
                                return AppSwap(
                                  child: visible
                                      ? fab!
                                      : const SizedBox.shrink(
                                          key: ValueKey(false),
                                        ),
                                );
                              },
                              child: ValueListenableBuilder<int>(
                                key: const ValueKey(true),
                                valueListenable: unread,
                                builder: (_, count, _) =>
                                    NChatScrollToBottomFab(
                                      onTap: jumpToBottom,
                                      badge: count,
                                    ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

class _PinnedRail extends StatelessWidget {
  const _PinnedRail({required this.count, required this.active});

  final int count;
  final int active;

  static const double _height = 29;
  static const double _width = 3;

  @override
  Widget build(BuildContext context) {
    if (count <= 1) {
      return Container(
        width: _width,
        height: _height,
        decoration: BoxDecoration(
          color: NChatTokens.accent,
          borderRadius: BorderRadius.circular(_width / 2),
        ),
      );
    }
    final capped = count > 6 ? 6 : count;
    final index = active.clamp(0, capped - 1);
    const gap = 2.0;
    final segment = (_height - gap * (capped - 1)) / capped;
    return SizedBox(
      width: _width,
      height: _height,
      child: Column(
        children: [
          for (int i = 0; i < capped; i++) ...[
            if (i > 0) const SizedBox(height: gap),
            Container(
              width: _width,
              height: segment,
              decoration: BoxDecoration(
                color: i == index
                    ? NChatTokens.accent
                    : NChatTokens.accent.withValues(alpha: 0.28),
                borderRadius: BorderRadius.circular(_width / 2),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _PinnedBanner extends StatelessWidget {
  const _PinnedBanner({
    required this.title,
    required this.label,
    required this.onTap,
    required this.onList,
    required this.expanded,
    required this.toggle,
    this.thumbnail,
    this.count = 1,
    this.active = 0,
  });

  final String title;
  final String label;
  final VoidCallback onTap;
  final VoidCallback onList;
  final bool expanded;
  final VoidCallback toggle;
  final Widget? thumbnail;
  final int count;
  final int active;

  @override
  Widget build(BuildContext context) {
    final palette = context.appColors;
    return AppPressable(
      color: palette.layer,
      borderRadius: BorderRadius.zero,
      onTap: onTap,
      padding: const EdgeInsetsDirectional.fromSTEB(16, 0, 4, 0),
      child: Row(
        children: [
          _PinnedRail(count: count, active: active),
          const SizedBox(width: AppSpacing.md),
          if (thumbnail != null) ...[
            ClipRRect(
              borderRadius: BorderRadius.circular(AppRadius.sm),
              child: SizedBox.square(dimension: 36, child: thumbnail),
            ),
            const SizedBox(width: AppSpacing.sm),
          ],
          Expanded(
            child: AppSwap(
              child: Column(
                key: ValueKey(active),
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: palette.typography.caption.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  Text(
                    label,
                    maxLines: expanded ? 3 : 1,
                    overflow: TextOverflow.ellipsis,
                    style: palette.typography.body.copyWith(fontSize: 14),
                  ),
                ],
              ),
            ),
          ),
          AppIconButton(
            icon: expanded ? AppIcons.arrowUp01 : AppIcons.arrowDown01,
            tooltip: expanded
                ? AppLocalizations.of(context).roomCollapse
                : AppLocalizations.of(context).roomExpand,
            onPressed: toggle,
          ),
          AppIconButton(
            onPressed: onList,
            tooltip: AppLocalizations.of(context).ncPinnedCount(count),
            icon: AppIcons.listView,
            iconSize: AppIconSize.md,
            size: kMinInteractiveDimension,
          ),
        ],
      ),
    );
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({
    required this.icon,
    required this.label,
    required this.value,
    this.accent = false,
  });

  final Object icon;
  final String label;
  final String value;
  final bool accent;

  @override
  Widget build(BuildContext context) {
    final palette = context.appColors;
    final tone = accent ? NChatTokens.accent : palette.textSub;
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.md,
        vertical: AppSpacing.md,
      ),
      decoration: BoxDecoration(
        color: palette.layer,
        borderRadius: BorderRadius.circular(AppRadius.md),
        border: Border.all(color: palette.stroke),
      ),
      child: Row(
        children: [
          AppIcon(icon, size: AppIconSize.inline, color: tone),
          const SizedBox(width: AppSpacing.md),
          Expanded(child: Text(label, style: palette.typography.body)),
          Flexible(
            child: Text(
              value,
              textAlign: TextAlign.end,
              style: palette.typography.caption.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
