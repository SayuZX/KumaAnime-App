import 'package:kumaanime/core/messages/chatService.dart';
import 'package:kumaanime/core/messages/nchatAccountService.dart';
import 'package:kumaanime/core/messages/supportChatService.dart';
import 'package:kumaanime/features/nchat/settings/controllers/settings.dart';
import 'package:kumaanime/features/nchat/settings/security/device_protection.dart';

bool quietAt(int minute, int start, int end) => start < end
    ? minute >= start && minute < end
    : minute >= start || minute < end;

bool _quiet(String? room) {
  final settings = NChatSettings.instance;
  final now = DateTime.now();
  return (room != null && settings.isMuted(room)) ||
      settings.flag('doNotDisturb', room: room) ||
      (settings.flag('quietHours', room: room) &&
          quietAt(
            now.hour * 60 + now.minute,
            settings.number('quietStart', room: room),
            settings.number('quietEnd', room: room),
          ));
}

bool allowIncomingCall(String room, bool video) {
  final settings = NChatSettings.instance;
  return !_quiet(room) &&
      settings.flag('notifications', room: room) &&
      settings.flag('callNotifications', room: room) &&
      settings.flag(
        video ? 'videoCallNotifications' : 'voiceCallNotifications',
        room: room,
      );
}

bool allowActivity(Map<String, String> data) {
  final settings = NChatSettings.instance;
  final id = data['conversationId'] ?? '';
  final room = id.isEmpty ? null : id;
  final chat = ChatService.instance;
  if (_quiet(room) || chat.blocked.contains(data['senderId']) ||
      settings.list('neverAllow').contains(data['senderId'])) return false;
  if (!settings.flag('notifications', room: room)) return false;
  if (data['kind'] == 'friend') return settings.flag('friendNotifications');
  if (data['kind'] == 'contentRelease')
    return settings.flag('contentReleaseNotifications');
  if (const {'request', 'contentDownload', 'news', 'quest', 'standing'}.contains(data['kind']))
    return true;
  if (const {
    'roomReminder',
    'callReminder',
    'missedCall',
  }.contains(data['kind']))
    return allowIncomingCall(room ?? '', data['callType'] == 'video');
  if (data['kind'] == 'message' &&
      (room == null ||
          chat.activeConversationId == room ||
          SupportChatService.instance.activeConversationId == room ||
          chat.ignored.contains(data['senderId'])))
    return false;
  final event = data['event'];
  if (event != 'mention' &&
      data['kind'] != 'spaceInvite' &&
      settings.flag('mentionsOnly', room: room))
    return false;
  final preference = switch (event) {
    'mention' => 'notifyMentions',
    'reply' => 'notifyReplies',
    'reaction' => 'notifyReactions',
    'request' => 'requestNotifications',
    _ => null,
  };
  if (preference != null && !settings.flag(preference, room: room))
    return false;
  final category = switch (data['conversationKind']) {
    'direct' => 'directNotifications',
    'clan' => 'clanNotifications',
    'community' || 'channel' => 'communityNotifications',
    'group' => 'groupNotifications',
    _ => null,
  };
  return category == null ||
      (room != null && settings.overridden('notifications', room: room)) ||
      settings.flag(category, room: room);
}

bool previewAllowed(String uid, String room) {
  final account = NChatAccountService.instance;
  final settings = NChatSettings.instance;
  return DeviceProtection.instance.ready &&
      !DeviceProtection.instance.protected &&
      account.isLoadedFor(uid) &&
      settings.loaded &&
      settings.owner == uid &&
      account.prefs.messagePreview &&
      settings.flag('messagePreview') &&
      !settings.flag('hidePreview') &&
      settings.flag('chatPreview', room: room) &&
      !settings.flag('hidePreview', room: room);
}

/// The background isolate has no UI settings store: it consumes the server's
/// already redacted presentation. A live app may further restrict that policy.
Map<String, String> foregroundPolicy(Map<String, String> data, String uid) {
  final room = data['conversationId'] ?? data['chatId'] ?? '';
  final settings = NChatSettings.instance;
  final show = (data['preview'] == 'true' ||
          data['kind'] == 'call' && !data.containsKey('preview')) &&
      data['protected'] != 'true' && previewAllowed(uid, room);
  final nickname = show && data['conversationKind'] == 'direct'
      ? settings.text('nickname', room: room).trim()
      : '';
  return {
    ...data,
    if (nickname.isNotEmpty) 'senderName': nickname,
    'preview': '$show',
    'protected':
        '${!DeviceProtection.instance.ready || DeviceProtection.instance.protected || data['protected'] == 'true'}',
    'badgeEnabled': '${data['badgeEnabled'] != 'false' && settings.flag('badge')}',
    'sound': '${data['sound'] != 'false' && settings.flag('sound', room: room) && settings.flag('inAppSounds')}',
    'vibration': '${data['vibration'] != 'false' && settings.flag('vibration', room: room)}',
    'vibrationPattern': settings.text('vibrationPattern', room: room),
    'notificationTone': settings.text('notificationTone', room: room),
    if (!show ||
        settings.flag('dataSaver') ||
        settings.flag('disableBackgroundDownloads')) ...{
      'senderAvatar': '',
      'callerAvatar': '',
    },
    if (!show) ...{
      'body': '',
      'senderName': '',
      'chatName': '',
      'callerName': '',
      'title': '',
    },
  };
}
