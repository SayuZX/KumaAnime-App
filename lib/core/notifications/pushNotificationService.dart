import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' show PlatformDispatcher;

import 'package:kumaanime/core/database/nova_store.dart';
import 'package:awesome_notifications/awesome_notifications.dart';
import 'package:kumaanime/core/app/runtimeDatas.dart' show currentUserSettings;
import 'package:kumaanime/core/notifications/native_notifications.dart';
import 'package:kumaanime/core/notifications/notification_actions.dart';
import 'package:kumaanime/core/notifications/notification_delivery.dart';
import 'package:kumaanime/core/notifications/notification_policy.dart';
import 'package:kumaanime/features/nchat/settings/security/device_protection.dart';
import 'package:kumaanime/features/nchat/settings/security/session_client.dart';
import 'package:crypto/crypto.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/widgets.dart';
import 'package:kumaanime/core/app/firebaseBootstrap.dart';
import 'package:kumaanime/core/app/logging.dart';
import 'package:kumaanime/core/messages/callService.dart';
import 'package:kumaanime/core/messages/chatService.dart';
import 'package:kumaanime/core/monetization/novaFunctions.dart';
import 'package:kumaanime/features/nchat/settings/controllers/settings.dart';
import 'package:kumaanime/features/nchat/media/sync.dart';
import 'package:kumaanime/core/messages/supportChatService.dart';
import 'package:kumaanime/core/notifications/newsNotificationService.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/ui/models/notification.dart';

typedef PushOpenHandler = Future<bool> Function(Map<String, String> payload);

Future<void> presentForegroundActivity(
  Map<String, String> data, {
  required String? Function() activeRecipient,
  required NotificationDelivery delivery,
  required Future<void> Function(Map<String, String>) open,
}) async {
  final uid = data['recipientUid'];
  final security = data['kind'] == 'security';
  bool allowed() => activeRecipient() == uid &&
      data['senderId'] != uid && (security || allowActivity(data));
  if (uid == null || uid.isEmpty || !allowed()) return;
  await delivery.activity(uid, data, () async {
    if (!allowed()) return;
    final loc = noticeStrings(data['locale']);
    final body = switch (data['kind']) {
      'standing' => '$moderationNoticeTitle · ${loc.moderationPreview}',
      'contentRelease' when data['protected'] == 'true' ||
          data['preview'] == 'false' || !previewAllowed(uid, '') =>
        loc.nvReleaseAlerts,
      _ => data['body'] ?? data['title'] ?? loc.ncNoticeCenter,
    };
    final show = security ? AppNotification.warning : AppNotification.info;
    show(
      body,
      actionLabel: loc.ncNoticeOpen,
      onAction: () {
        if (activeRecipient() == uid) unawaited(open(actionPayload(data)));
      },
    );
  });
}

@pragma('vm:entry-point')
Future<void> kumaBackgroundMessageHandler(RemoteMessage message) async {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    if (Firebase.apps.isEmpty) await Firebase.initializeApp();
    if (Platform.isAndroid)
      await NotificationService().init(requestPermission: false);
    await PushNotificationService.handleBackgroundMessage(message);
  } catch (err) {
    Logs.messages.log('Background push failed: ${err.runtimeType}');
  }
}

class PushNotificationService {
  PushNotificationService._();

  static final PushNotificationService instance = PushNotificationService._();

  StreamSubscription<RemoteMessage>? _foregroundSub;
  StreamSubscription<RemoteMessage>? _openedSub;
  StreamSubscription<User?>? _authSub;
  StreamSubscription<String>? _tokenSub;
  PushOpenHandler? _openHandler;
  Map<String, String>? _pendingOpen;
  Timer? _openRetry;
  String? _registeredUid;
  String? _registeredDeviceId;
  String? _suspendedUid;
  String? _lastOpenKey;
  final _opening = <String>{};
  DateTime? _lastOpenAt;
  DateTime? _lastPermissionSync;
  bool? _registeredPermission;
  int _authGeneration = 0;
  int _openRetryCount = 0;
  bool _started = false;
  bool _notificationsAllowed = false;
  int _permissionRevision = 0;
  Future<void> _registration = Future.value();
  String? _activeUid;

  bool get isStarted => _started;
  String? get registeredDeviceId =>
      available && _registeredUid != _suspendedUid &&
          _registeredUid == FirebaseAuth.instance.currentUser?.uid
      ? _registeredDeviceId
      : null;

  bool get available =>
      FirebaseBootstrap.initialized &&
      FirebaseBootstrap.supportsMobile &&
      (Platform.isAndroid || Platform.isIOS);

  Future<void> start({required PushOpenHandler onOpen}) async {
    _openHandler = onOpen;
    if (_started || !available) return;
    _started = true;

    if (Platform.isIOS) {
      await FirebaseMessaging.instance
          .setForegroundNotificationPresentationOptions(
            alert: false,
            badge: false,
            sound: false,
          );
    }
    _foregroundSub = FirebaseMessaging.onMessage.listen(_onForegroundMessage);
    await _readPermission();
    _openedSub = FirebaseMessaging.onMessageOpenedApp.listen(
      _onRemoteOpen,
      onError: (Object err) {
        Logs.messages.log('push open stream failed: $err');
      },
    );
    _tokenSub = FirebaseMessaging.instance.onTokenRefresh.listen(
      _onTokenRefresh,
      onError: (Object err) {
        Logs.messages.log('push token refresh failed: $err');
      },
    );
    if (Platform.isAndroid) {
      for (final key in _newsKeys) {
        NChatSettings.instance.changes(key).addListener(_syncNews);
      }
      _syncNews();
    }
    // userChanges emits the restored account immediately, including null.
    _activeUid = FirebaseAuth.instance.currentUser?.uid;
    _authSub = FirebaseAuth.instance.userChanges().listen(
      _onAuthChanged,
      onError: (Object err) {
        Logs.messages.log('push auth stream failed: $err');
      },
    );
    await NotificationController.setOpenHandler(_dispatchOpen);

    try {
      final initialMessage = await FirebaseMessaging.instance
          .getInitialMessage();
      if (initialMessage != null) {
        await _onRemoteOpen(initialMessage);
      }
    } catch (err) {
      Logs.messages.log('initial push lookup failed: $err');
    }
    await NotificationController.consumeInitialAction();
    await flushPendingOpen();
    Logs.messages.log('push notifications started');
  }

  Future<void> stop() async {
    _started = false;
    _authGeneration++;
    _permissionRevision++;
    _activeUid = null;
    if (Platform.isAndroid) {
      for (final key in _newsKeys) {
        NChatSettings.instance.changes(key).removeListener(_syncNews);
      }
    }
    await _foregroundSub?.cancel();
    await _openedSub?.cancel();
    await _authSub?.cancel();
    await _tokenSub?.cancel();
    _foregroundSub = null;
    _openedSub = null;
    _authSub = null;
    _tokenSub = null;
    _openHandler = null;
    _resetOpen();
    NotificationController.clearOpenHandler();
  }

  static const _newsKeys = ['notifications', 'doNotDisturb', 'quietHours', 'quietStart', 'quietEnd'];

  void _syncNews() {
    if (_started && Platform.isAndroid && currentUserSettings?.notifyNews == true) {
      unawaited(NewsNotificationService.instance.syncPolicy(allowed: _notificationsAllowed));
    }
  }

  void _resetOpen() {
    _pendingOpen = null;
    _lastOpenKey = null;
    _openRetry?.cancel();
    _openRetry = null;
    _openRetryCount = 0;
  }

  Future<void> flushPendingOpen() async {
    final pending = _pendingOpen;
    if (pending == null || _openHandler == null) return;
    _pendingOpen = null;
    await _dispatchOpen(pending);
  }

  Future<void> refreshRegistration() async {
    if (!_started || !available) return;
    await _readPermission();
    if (!_started || !available) return;
    if (_registeredPermission != _notificationsAllowed) {
      _syncNews();
      if (FirebaseAuth.instance.currentUser == null) {
        unawaited(NewsNotificationService.instance.syncSubscription(allowed: _notificationsAllowed));
      }
    }
    final last = _lastPermissionSync;
    if (_registeredUid == FirebaseAuth.instance.currentUser?.uid &&
        _registeredPermission == _notificationsAllowed &&
        last != null &&
        DateTime.now().difference(last) < const Duration(seconds: 30))
      return;
    await _queueRegistration(FirebaseAuth.instance.currentUser);
  }

  void _onAuthChanged(User? user) {
    if (!_started) return;
    final previous = _activeUid;
    _activeUid = user?.uid;
    if (previous != null && previous != _activeUid) {
      _resetOpen();
      if (_suspendedUid != previous) unawaited(_clearNotifications());
    }
    if (user?.uid != _suspendedUid) _suspendedUid = null;
    unawaited(_queueRegistration(user));
  }

  // Serialize platform token deletion and remote writes. Generation checks
  // alone cannot stop an older, slower request from winning on the server.
  Future<void> _queueRegistration(User? user, {String? token}) {
    final generation = ++_authGeneration;
    return _registration = _registration.then((_) async {
      if (!_started || !available || generation != _authGeneration ||
          FirebaseAuth.instance.currentUser?.uid != user?.uid) return;
      if (user == null || user.uid == _suspendedUid) {
        await _removeRegisteredDevice();
        return;
      }
      await _syncUser(user, generation, token);
    });
  }

  Future<void> _syncUser(User user, int generation, String? refreshedToken) async {
    try {
      if (_registeredUid != null && _registeredUid != user.uid) {
        await _removeRegisteredDevice();
        if (generation != _authGeneration) return;
        refreshedToken = null;
      }
      final token = refreshedToken ?? await FirebaseMessaging.instance.getToken();
      if (token == null || token.isEmpty || generation != _authGeneration) {
        return;
      }
      await _upsertToken(user.uid, token, generation);
    } catch (err) {
      Logs.messages.log('Push token lookup failed: ${err.runtimeType}');
    }
  }

  Future<void> _onTokenRefresh(String token) async {
    final user = FirebaseAuth.instance.currentUser;
    if (!_started || user == null || user.uid == _suspendedUid || token.isEmpty) return;
    await _queueRegistration(user, token: token);
  }

  Future<void> _upsertToken(String uid, String token, int generation) async {
    if (token.isEmpty ||
        generation != _authGeneration ||
        FirebaseAuth.instance.currentUser?.uid != uid)
      return;
    try {
      final deviceId = _deviceId(token);
      if (_registeredUid != null &&
          (_registeredUid != uid || _registeredDeviceId != deviceId)) {
        await _removeRegisteredDevice();
      }
      if (generation != _authGeneration) return;
      if (FirebaseAuth.instance.currentUser?.uid != uid) return;
      final allowed = _notificationsAllowed;
      await SupportChatService.instance.registerDevice(
        deviceId: deviceId,
        token: token,
        platform: Platform.operatingSystem,
        locale:
            currentUserSettings?.locale ??
            PlatformDispatcher.instance.locale.toLanguageTag(),
        notificationsAllowed: allowed,
      );
      _registeredUid = uid;
      _registeredDeviceId = deviceId;
      _registeredPermission = allowed;
      _lastPermissionSync = DateTime.now();
      if (FirebaseAuth.instance.currentUser?.uid != uid || _suspendedUid == uid) {
        await _removeRegisteredDevice();
        return;
      }
      if (generation != _authGeneration) return;
      unawaited(NChatSessionClient.instance.refresh());
      unawaited(NewsNotificationService.instance.syncSubscription(allowed: allowed));
      Logs.messages.log('push token registered');
    } catch (err) {
      Logs.messages.log('Push token registration failed: ${err.runtimeType}');
    }
  }

  String _deviceId(String token) => 'fcm_${sha256.convert(utf8.encode(token))}';

  Future<void> _clearNotifications() async {
    try {
      await Future.wait([
        AwesomeNotifications().dismissAllNotifications(),
        AwesomeNotifications().setGlobalBadgeCounter(0),
      ]);
    } on Exception catch (error) {
      Logs.messages.log('Notification cleanup: ${error.runtimeType}');
    }
  }

  Future<void> unregisterCurrentUser({bool deleteToken = true}) async {
    final user = FirebaseAuth.instance.currentUser;
    if (user != null) _suspendedUid = user.uid;
    _resetOpen();
    _authGeneration++;
    if (!available) return;
    final cleanup = _clearNotifications();
    _registration = _registration.then((_) async {
      if (FirebaseAuth.instance.currentUser?.uid != user?.uid) return;
      await _unregister(user, deleteToken);
    });
    await Future.wait([cleanup, _registration]);
  }

  Future<void> _unregister(User? user, bool deleteToken) async {
    if (user != null &&
        (_registeredUid != user.uid || _registeredDeviceId == null)) {
      await _removeRegisteredDevice();
      try {
        final token = await FirebaseMessaging.instance.getToken();
        if (token != null && token.isNotEmpty) {
          _registeredUid = user.uid;
          _registeredDeviceId = _deviceId(token);
        }
      } catch (err) {
        Logs.messages.log('Push token lookup during logout failed: ${err.runtimeType}');
      }
    }
    await _removeRegisteredDevice();
    if (deleteToken && FirebaseAuth.instance.currentUser?.uid == user?.uid) {
      try {
        await FirebaseMessaging.instance.deleteToken();
      } catch (err) {
        Logs.messages.log('Push token deletion failed: ${err.runtimeType}');
      }
    }
  }

  Future<void> _removeRegisteredDevice() async {
    final uid = _registeredUid;
    final deviceId = _registeredDeviceId;
    _registeredUid = null;
    _registeredDeviceId = null;
    _registeredPermission = null;
    if (uid == null || deviceId == null) return;
    try {
      if (FirebaseAuth.instance.currentUser?.uid == uid) {
        await SupportChatService.instance.unregisterDevice(deviceId);
      } else {
        await FirebaseMessaging.instance.deleteToken();
      }
      Logs.messages.log('push token unregistered');
    } catch (err) {
      try {
        await FirebaseMessaging.instance.deleteToken();
      } catch (tokenError) {
        Logs.messages.log('Push token invalidation failed: ${tokenError.runtimeType}');
      }
      Logs.messages.log('Push token unregister failed: ${err.runtimeType}');
    }
  }

  Future<bool> _readPermission() async {
    if (!available) return false;
    final revision = ++_permissionRevision;
    try {
      final settings = await FirebaseMessaging.instance
          .getNotificationSettings();
      if (revision == _permissionRevision) _applyPermission(settings);
    } on Exception catch (error) {
      if (revision == _permissionRevision) _notificationsAllowed = false;
      Logs.messages.log('Push status unavailable: ${error.runtimeType}');
    }
    return _notificationsAllowed;
  }

  void _applyPermission(NotificationSettings settings) {
    _notificationsAllowed =
        settings.authorizationStatus == AuthorizationStatus.authorized ||
        settings.authorizationStatus == AuthorizationStatus.provisional;
  }

  Future<bool> notificationsAllowed() => _readPermission();

  /// Only invoke after the user explicitly chooses to allow alerts. Android
  /// reports denied for both an unanswered prompt and an actual denial.
  Future<bool> enableNotifications() async {
    if (!available) return false;
    try {
      if (!await _readPermission()) {
        final settings = await FirebaseMessaging.instance.requestPermission(
          alert: true,
          badge: true,
          sound: true,
        );
        _permissionRevision++;
        _applyPermission(settings);
      }
      if (_started) {
        unawaited(_queueRegistration(FirebaseAuth.instance.currentUser));
      }
      return _notificationsAllowed;
    } on Exception catch (error) {
      Logs.messages.log('Push opt-in failed: ${error.runtimeType}');
      return false;
    }
  }

  Future<bool> _mutedRequest(Map<String, String> data, String uid) async {
    final settings = NChatSettings.instance;
    final room = data['conversationId'];
    if (data['conversationKind'] != 'direct' ||
        room == null ||
        data['event'] == 'reaction' ||
        settings.flag('requestNotifications') ||
        settings.list('acceptedRequests').contains(room) ||
        ChatService.instance.archived.contains(room))
      return false;
    final result = await novaMemberCall(
      'nchatSearch',
      const Duration(seconds: 6),
      {
        'action': 'requests',
        'owner': uid,
        'rooms': [room],
      },
    );
    return (result['rooms'] as List).contains(room);
  }

  Future<void> _onForegroundMessage(RemoteMessage message) async {
    if (message.from?.startsWith('/topics/') == true) {
      try {
        await NewsNotificationService.instance.consumeForeground(
          message,
          allowed: _notificationsAllowed,
        );
      } on Exception catch (error) {
        Logs.messages.log('Foreground news failed: ${error.runtimeType}');
      }
      return;
    }
    final data = _stringData(message.data);
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null || uid == _suspendedUid || data['recipientUid'] != uid)
      return;
    final kind = data['kind'];
    if (kind == 'message' || kind == 'nchat') MediaSync.instance.wake();
    // QuestCompletionListener and RequestNotifier consume these durable streams.
    if (kind == 'quest' || kind == 'request') return;
    try {
      if (kind == 'call_cancel' || kind == 'call') {
        if (kind == 'call_cancel' ||
            allowIncomingCall(
              data['chatId'] ?? '',
              data['callType'] == 'video',
            )) {
          await CallService.instance.handleRemoteMessage(data);
        }
        return;
      }
      if (kind == 'message_read') {
        await _present(data, uid, foreground: true);
        return;
      }
      if (!_notificationsAllowed || data['senderId'] == uid) return;
      if (kind == 'message') {
        if (!allowActivity(data) || await _mutedRequest(data, uid) ||
            FirebaseAuth.instance.currentUser?.uid != uid)
          return;
        await _present(data, uid, foreground: true);
      } else if (kind == 'security' ||
          kind == 'standing' ||
          kind == 'spaceInvite' ||
          kind == 'spaceBoard' ||
          kind == 'friend' ||
          kind == 'contentRelease' ||
          kind == 'roomReminder' ||
          kind == 'callReminder' ||
          kind == 'missedCall') {
        await presentForegroundActivity(
          data,
          activeRecipient: () => _notificationsAllowed && uid != _suspendedUid
              ? FirebaseAuth.instance.currentUser?.uid
              : null,
          delivery: await NotificationDelivery.open(),
          open: _dispatchOpen,
        );
      }
    } on Exception catch (error) {
      Logs.messages.log('Foreground notification failed: ${error.runtimeType}');
    }
  }

  Future<void> _onRemoteOpen(RemoteMessage message) async {
    // Firebase also emits an "open" event for iOS text-input and decline
    // actions. Only the iOS response delegate knows the exact action + text.
    if (Platform.isIOS && message.data.containsKey('recipientUid')) return;
    await _dispatchOpen(actionPayload(_stringData(message.data)));
  }

  Future<void> _dispatchOpen(Map<String, String> data) async {
    if (data.isEmpty) return;
    final recipientUid = data['recipientUid'] ?? '';
    final currentUid = FirebaseAuth.instance.currentUser?.uid ?? '';
    if (recipientUid.isEmpty || recipientUid != currentUid ||
        recipientUid == _suspendedUid) return;
    final openKey = [
      currentUid,
      data['kind'] ?? '',
      data['action'] ?? '',
      data['conversationId'] ??
          data['chatId'] ??
          data['convId'] ??
          data['requestId'] ??
          data['contentId'] ??
          data['roomId'] ??
          '',
      data['messageId'] ?? data['callId'] ?? data['updateId'] ?? '',
    ].join(':');
    final lastOpenAt = _lastOpenAt;
    if (openKey == _lastOpenKey &&
        lastOpenAt != null &&
        DateTime.now().difference(lastOpenAt) < const Duration(seconds: 8)) {
      return;
    }
    if (!_opening.add(openKey)) return;
    try {
      final handler = _openHandler;
      if (handler == null || !await handler(data)) {
        if (currentUid != FirebaseAuth.instance.currentUser?.uid ||
            currentUid == _suspendedUid) return;
        _pendingOpen = data;
        _scheduleOpenRetry();
        return;
      }
      _pendingOpen = null;
      _openRetry?.cancel();
      _openRetry = null;
      _openRetryCount = 0;
      _lastOpenKey = openKey;
      _lastOpenAt = DateTime.now();
    } finally {
      _opening.remove(openKey);
    }
  }

  void _scheduleOpenRetry() {
    if (_openRetry?.isActive == true || _openRetryCount >= 8) return;
    final scaled = 300 * (1 << _openRetryCount);
    final milliseconds = scaled > 5000 ? 5000 : scaled;
    _openRetry = Timer(Duration(milliseconds: milliseconds), () {
      _openRetry = null;
      _openRetryCount += 1;
      unawaited(flushPendingOpen());
    });
  }

  static Map<String, String> _stringData(Map<String, dynamic> data) {
    return data.map((key, value) => MapEntry(key, value.toString()));
  }

  static Future<void> handleBackgroundMessage(RemoteMessage message) async {
    if (message.from?.startsWith('/topics/') == true) {
      await NewsNotificationService.instance.consumeBackground(message);
      return;
    }
    final data = _stringData(message.data);
    final recipientUid = data['recipientUid'] ?? '';
    final currentUid = FirebaseAuth.instance.currentUser?.uid ?? '';
    final kind = data['kind'];
    if (currentUid.isEmpty || currentUid == instance._suspendedUid ||
        recipientUid != currentUid || data['senderId'] == currentUid)
      return;
    // A visible APNs notification has already been rendered by iOS.
    if (message.notification != null &&
        kind != 'message_read' &&
        kind != 'call_cancel')
      return;
    final clear = kind == 'message_read' || kind == 'call_cancel';
    if (!clear && !await AwesomeNotifications().isNotificationAllowed()) return;
    if (!clear && const {
      'message', 'call', 'contentRelease', 'roomReminder', 'request', 'quest',
    }.contains(kind) && await DeviceProtection.isProtected(currentUid)) {
      data['preview'] = 'false';
      data['protected'] = 'true';
    }
    if (currentUid != FirebaseAuth.instance.currentUser?.uid ||
        currentUid == instance._suspendedUid) return;
    if (kind == 'call' || kind == 'call_cancel') {
      await _handleBackgroundCall(data);
    } else if (kind == 'message' || kind == 'message_read') {
      await _present(data, currentUid);
    } else if (const {
      'security',
      'standing',
      'spaceInvite',
      'spaceBoard',
      'friend',
      'roomReminder',
      'callReminder',
      'missedCall',
      'contentRelease',
      'request',
      'quest',
    }.contains(kind)) {
      final delivery = await NotificationDelivery.open();
      await delivery.activity(currentUid, data, () async {
        if (currentUid == FirebaseAuth.instance.currentUser?.uid &&
            currentUid != instance._suspendedUid) {
          await NotificationService().pushActivity(data);
        }
      });
    }
  }

  static Future<void> _present(
    Map<String, String> data,
    String uid, {
    bool foreground = false,
  }) async {
    final room = data['conversationId'];
    final clear = data['kind'] == 'message_read';
    final event = data['updateId'] ?? data['messageId'];
    if (room == null ||
        !validNotificationId(room) ||
        (!clear && !validNotificationId(event)))
      return;
    final sentAt =
        int.tryParse(data[clear ? 'through' : 'createdAt'] ?? '') ?? 0;
    final delivery = await NotificationDelivery.open();
    final notifications = NotificationService();
    await delivery.receive(uid, room, event ?? '', sentAt, () async {
      bool active() => FirebaseAuth.instance.currentUser?.uid == uid &&
          uid != instance._suspendedUid;
      if (!active()) return;
      if (clear) {
        await notifications.cancelMessages(room, uid: uid, through: sentAt);
      } else {
        if (foreground && (!instance._notificationsAllowed || !allowActivity(data))) return;
        final payload = foreground ? foregroundPolicy(data, uid) : data;
        await notifications.pushMessageNotification(
          conversationId: room,
          title: payload['senderName'] ?? payload['title'] ?? 'NChat',
          content: payload['body'] ?? noticeStrings(payload['locale']).ncNoticeNew,
          avatar: payload['senderAvatar'] ?? '',
          payload: payload,
        );
      }
      final count = int.tryParse(data['badge'] ?? '');
      if (count != null && count >= 0 && active()) {
        final settings = NChatSettings.instance;
        final enabled = data['badgeEnabled'] != 'false' &&
            (settings.owner != uid || settings.flag('badge')) &&
            (!foreground || instance._notificationsAllowed);
        try {
          await AwesomeNotifications().setGlobalBadgeCounter(enabled ? count : 0);
        } on Exception catch (error) {
          // A badge error must not duplicate an already posted alert on retry.
          Logs.messages.log('Badge unavailable: ${error.runtimeType}');
        }
      }
    }, clear: clear);
  }

  static Future<void> _handleBackgroundCall(Map<String, String> data) async {
    final callId = data['callId'] ?? '';
    if (!validNotificationId(callId)) return;
    final uid = data['recipientUid']!;
    final clear = data['kind'] == 'call_cancel';
    final expiration = int.tryParse(data['expiresAt'] ?? '');
    if (!clear &&
        (expiration == null ||
            expiration <= DateTime.now().millisecondsSinceEpoch))
      return;
    final delivery = await NotificationDelivery.open();
    await delivery.receive(
      uid,
      'call:$callId',
      callId,
      clear ? 1 : 0,
      () async {
        if (clear) {
          await NotificationService().cancelIncomingCall(callId);
          return;
        }
        final ref = NovaStore.instance.collection('calls').doc(callId);
        final row =
            (await ref
                    .get(serverOnly: true)
                    .timeout(const Duration(seconds: 6)))
                .data();
        if (row == null ||
            row['status'] != 'ringing' ||
            row['calleeId'] != uid ||
            FirebaseAuth.instance.currentUser?.uid != uid)
          return;
        await NotificationService().pushIncomingCall(
          callId: callId,
          callerName: data['callerName'] ?? '',
          callerAvatar: data['callerAvatar'] ?? '',
          video: data['callType'] == 'video',
          payload: data,
        );
        if (row['calleeSeen'] == null && FirebaseAuth.instance.currentUser?.uid == uid) {
          await CallService.acknowledgeRing(ref);
        }
      },
      clear: clear,
    );
  }
}
