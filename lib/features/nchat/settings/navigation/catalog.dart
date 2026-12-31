import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/nchat/moderation/policy.dart';
import 'package:kumaanime/features/policies/policies.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';

extension ChatDecorationStrings on AppLocalizations {
  String get chatNameplates => localeName == 'id'
      ? 'Tampilkan papan nama di chat'
      : 'Show nameplates in chat';

  String get chatAvatarDecorations => localeName == 'id'
      ? 'Tampilkan dekorasi avatar di chat'
      : 'Show avatar decorations in chat';
}

/// One localized index powers the grouped menus, search results and safe links.
class HubEntry {
  HubEntry(
    this.id,
    this.icon,
    this.title, {
    this.detail,
    this.attention,
    this.terms = const [],
  });
  final String id, title;
  final String? detail, attention;
  final Object icon;
  final List<String> terms;
  String get page => id.split('/').first;
  String? get anchor => id.contains('/') ? id.split('/').last : null;
  late final String _search = [
    title,
    ?detail,
    ?attention,
    ...terms,
  ].join(' ').toLowerCase();

  bool matches(List<String> words) => words.every(_search.contains);
  String? description(String query) {
    if (query.isEmpty) return detail;
    final word = query.toLowerCase();
    for (final term in terms) {
      if (term.toLowerCase().contains(word)) return term;
    }
    return detail;
  }
}

class HubCatalog {
  HubCatalog(this.entries);
  final Map<String, HubEntry> entries;
  static final _words = RegExp(r'\s+');
  List<HubEntry> search(String input) {
    final query = input.trim().toLowerCase();
    if (query.isEmpty) return const [];
    final words = query.split(_words);
    final direct = <HubEntry>[], related = <HubEntry>[];
    for (final item in entries.values) {
      if (!item.matches(words)) continue;
      (item.title.toLowerCase().contains(query) ? direct : related).add(item);
    }
    return direct..addAll(related);
  }

  HubEntry? resolve(Uri uri) {
    if (uri.scheme != 'https' ||
        uri.host != 'n.chat' ||
        uri.hasPort ||
        uri.userInfo.isNotEmpty ||
        uri.hasQuery ||
        uri.hasFragment ||
        uri.pathSegments.firstOrNull != 'settings')
      return null;
    final path = uri.pathSegments.skip(1);
    if (path.length > 2 ||
        path.any((part) => part.isEmpty || part.contains('/')))
      return null;
    return entries[path.join('/')];
  }
}

Map<String, String> accessibilityLabels(AppLocalizations l) => {
  'reduceMotion': l.apReduceMotion,
  'disableAnimations': l.ahDisableAnimations,
  'motionPercent': l.ahSpeed,
  'haptics': l.novaSettingsHaptics,
  'largeText': l.ahLarge,
  'boldText': l.ahBold,
  'highContrast': l.ahContrast,
  'reduceTransparency': l.ahOpaque,
  'disableBlur': l.ahBlur,
  'disableAvatarAnimation': l.ahAvatar,
  'disableProfileEffects': l.ahEffects,
  'disableSeasonal': l.ahSeasonal,
  'simplifiedChat': l.ahSimple,
  'contrast': l.ncContrast,
  'themeColor': l.ncThemeColor,
  'roleColors': l.ncRoleColors,
  'official': l.ncOfficialMessages,
  'styles': l.ncDisplayNameStyles,
};

HubCatalog buildHubCatalog(
  AppLocalizations l, {
  required bool member,
  bool moderator = false,
  required bool subscription,
  required bool mobile,
  required bool emailVerified,
  bool authenticatorEnrollment = false,
  bool passwordAccount = true,
  bool googleAccount = false,
  required bool developer,
  required String language,
  required String version,
  required String emoji,
  required String? displayName,
  required String? handle,
  required bool Function(String) flag,
  required int Function(String) number,
  required bool locked,
  required bool syncing,
}) {
  final entries = <String, HubEntry>{};
  String on(bool enabled) => enabled ? l.audioFxOn : l.audioFxOff;
  void add(
    String id,
    Object icon,
    String title, [
    String? detail,
    List<String> terms = const [],
    String? attention,
  ]) {
    entries[id] = HubEntry(
      id,
      icon,
      title,
      detail: detail,
      terms: terms,
      attention: attention,
    );
  }

  void children(String page, Map<String, String> labels) {
    final parent = entries[page]!;
    for (final label in labels.entries) {
      add('$page/${label.key}', parent.icon, label.value, parent.title);
    }
  }

  if (member) {
    add(
      'account',
      AppIcons.userCircle,
      l.ncAccountInfo,
      handle ?? displayName,
      [
        l.nchatAccountId,
        l.ahUid,
        l.ncLinkedHeading,
        l.ncProfileLinks,
        l.ncUsername,
        l.ncEmail,
        l.ncDisplayName,
        l.ncPhone,
        l.nchatAccountStatus,
      ],
      syncing ? l.ahSyncing : null,
    );
    add('edit', AppIcons.userEdit01, l.accountEditProfile, displayName, [
      l.epAvatarStyle,
      l.epNameplate,
      l.epPronouns,
      l.epProfileEffects,
      l.epBio,
    ]);
    add('profile', AppIcons.user, l.ncProfile, handle);
    add('standing', AppIcons.award01, l.ncStanding, l.ncCommunityGuidelines, [
      l.ncTermsOfService,
    ]);
    if (moderator) {
      add('moderation', AppIcons.shield01, l.modLabel('center'), l.modLabel('tools'), [
        l.modLabel('reports'),
        l.modLabel('violations'),
      ]);
    }
    add('privacy', AppIcons.shieldUser, l.nchatAccountPrivacy, l.ahPrivacy, [
      l.nchatAccountLastSeen,
      l.nchatAccountReadReceipts,
      l.nchatAccountOnlineVisible,
    ]);
    add('blocked', AppIcons.userBlock01, l.friendsBlocked);
    add(
      'security',
      AppIcons.shieldKey,
      l.ncSecurity,
      locked ? l.ahProtected : l.ahSecurityDetail,
      [if (passwordAccount) l.ncPassword, l.ahBio],
      passwordAccount && !emailVerified ? l.ahVerifyEmail : null,
    );
    add('devices', AppIcons.smartPhone01, l.ahDevices, l.ahSessions, [
      l.ahTrust,
      l.ahOthers,
      l.ahRevoke,
    ]);
    add('devices/activity', AppIcons.workHistory, l.ahActivity, l.ahAlerts);
    if (subscription)
      add(
        'premium',
        AppIcons.crown,
        l.novaSettingsSubscription,
        l.novaSettingsSubscriptionDetail,
        [l.subHistory, l.subTiers, l.ahPremium],
      );
    add('center', AppIcons.inbox, l.ahCenter);
    add('folders', AppIcons.folder01, l.ncFolders);
    add('archive', AppIcons.archive, l.ncArchived);
    if (mobile) {
      add('backup', AppIcons.cloudSavingDone01, l.nbTitle, l.nstoreBackupHint, [
        l.nbRestore,
        l.nbAutomatic,
        l.nbEncryption,
        l.nbManage,
      ]);
    }
    add('clan', AppIcons.userGroup, l.ncClan);
    add('support', AppIcons.customerSupport, l.ncSupport, l.ahChatSupport);
  } else {
    add('login', AppIcons.login03, l.loginSubmit, l.accountGuestHint, [
      l.registerSubmit,
      l.loginForgotPassword,
    ]);
  }
  add('appearance', AppIcons.paintBoard, l.settingsAppearance, l.ahAppearance, [
    l.epAvatarStyle,
    l.epNameplate,
    l.settingsAppearanceDesc,
    l.uiThemeMode,
  ]);
  add(
    'appearance/wallpaper',
    AppIcons.image02,
    l.ahWallpaper,
    l.ahWallpaperHelp,
  );
  add('appearance/bubbles', AppIcons.bubbleChat, l.ahBubbles, l.ahBubblesHelp);
  add('appearance/library', AppIcons.layers01, l.ahLibrary, l.ahLibraryHelp);
  add(
    'behavior',
    AppIcons.message02,
    l.novaSettingsChatPreferences,
    '${l.nsSendOnEnter}: ${on(flag('sendOnEnter'))}',
  );
  add(
    'notifications',
    AppIcons.notification03,
    l.nchatAccountNotifications,
    !flag('notifications')
        ? l.audioFxOff
        : flag('quietHours')
        ? l.nsQuietHours
        : l.audioFxOn,
    [l.nsSound, l.nsVibration, l.nsHidePreview],
  );
  add('voice', AppIcons.call02, l.ahVoice, l.ahVoiceHelp);
  final limit = number('cacheLimitMB');
  add(
    'storage',
    AppIcons.database02,
    l.settingsStorage,
    limit == 0 ? l.nstoreNoLimit : l.ahLimit(limit),
    [l.ncCacheActions, l.ahCacheHelp],
  );
  add(
    'data',
    AppIcons.chartBarLine,
    l.ahData,
    '${l.ahDataSaver}: ${on(flag('dataSaver'))}',
    [l.ahNetwork],
  );
  add(
    'accessibility',
    AppIcons.eye,
    l.ahPerformanceAccessibility,
    l.ahPerformanceSummary,
  );
  add('language', AppIcons.languageCircle, l.ahLanguage, language, [
    l.ctLanguage,
  ]);
  add(
    'emoji',
    AppIcons.smile,
    l.ncEmojiFont,
    emoji.isEmpty ? l.ncEmojiFontSystem : emoji,
    [l.ncEmojiFontImport],
  );
  if (mobile) add('icon', AppIcons.image01, l.appIconTitle, l.appIconDescription);
  add('advanced', AppIcons.settings02, l.ncAdvanced, l.settingsGeneral);
  add('policies', AppIcons.shield01, PolicyText(l.localeName == 'id').center,
      l.aiSectionPolicies, [l.aiPrivacy, l.ncTermsOfService, l.ncCommunityGuidelines, l.aiDmca]);
  add('issues', AppIcons.bug01, l.ahIssues);
  add('logs', AppIcons.file01, l.ncLogs, l.ahLogs);
  add('about', AppIcons.informationCircle, l.ahAbout, version, [
    l.ncAcknowledgements,
    l.ncWhatsNew,
    l.ncAppVersion,
    if (developer) l.ncDeveloperSettings,
  ]);
  if (member) {
    children('security', {
      if (passwordAccount || googleAccount) ...{
        'password': passwordAccount ? l.ahPassword : l.nrAddPassword,
        'google': googleAccount ? l.nrGoogleUnlink : l.nrGoogleLink,
        if (mobile && authenticatorEnrollment) 'authenticator': l.nsTwoFactor,
        'email': l.ahRecoveryEmail,
        if (passwordAccount) 'recovery': l.ahRecovery,
        'delete': l.ncDeleteAccount,
        'export': l.ahExport,
      },
      if (mobile) ...{
        'appLock': l.ahAppLock,
        'chatLock': l.ahChatLock,
        'recents': l.ahHideRecents,
      },
    });
    children('privacy', {
      'avatarPrivacy': l.nsAvatarPrivacy,
      'bannerPrivacy': l.nsBannerPrivacy,
      'bioPrivacy': l.nsBioPrivacy,
      'friendsPrivacy': l.nsFriendsPrivacy,
      'lastSeenPrivacy': l.nsLastSeenPrivacy,
      'onlinePrivacy': l.nsOnlinePrivacy,
      'watchingPrivacy': l.nsWatchingPrivacy,
      'listeningPrivacy': l.nsListeningPrivacy,
      'worldPrivacy': l.nsWorldPrivacy,
      'sendReadReceipts': l.nsSendReadReceipts,
      'communityInvitePrivacy': l.nsCommunityInvitePrivacy,
      'clanInvitePrivacy': l.nsClanInvitePrivacy,
      'connectionsPrivacy': l.nsConnectionsPrivacy,
      'activityPrivacy': l.nsActivityPrivacy,
      'boardPrivacy': l.nsBoardPrivacy,
      'wishlistPrivacy': l.nsWishlistPrivacy,
      'achievementPrivacy': l.nsAchievementPrivacy,
      'messagePrivacy': l.nsMessagePrivacy,
      'callPrivacy': l.nsCallPrivacy,
      'videoCallPrivacy': l.nsVideoCallPrivacy,
      'friendPrivacy': l.nsFriendPrivacy,
      'invitePrivacy': l.nsInvitePrivacy,
      'forwardPrivacy': l.nsForwardPrivacy,
      'mentionPrivacy': l.nsMentionPrivacy,
    });
  }
  children('storage', {
    'cacheLimitMB': l.nstoreLimit,
    'autoCleanup': l.nstoreAutoCleanup,
    'retentionDays': l.nstoreRetention,
    'clearCache': l.nstoreClearAll,
    'storageOriginals': l.nstoreOriginals,
    'storageMissing': l.nstoreMissing,
    'storageRooms': l.nstoreRooms,
    'storageLargest': l.nstoreLargest,
    'storageRecent': l.nstoreRecent,
    'storageDuplicates': l.nstoreDuplicates,
    'storageTransfers': l.nstoreTransfers,
    'storageHistory': l.nstoreHistory,
  });
  children('data', {
    'dataSaver': l.nstoreSaver,
    'lowBandwidth': l.nstoreLowBandwidth,
    'reduceCallData': l.nstoreReduceCalls,
    'disableBackgroundDownloads': l.nstoreStopDownloads,
    'backgroundSync': l.nstoreBackgroundSync,
    'automaticDownloads': l.nstoreAuto,
    'uploadQuality': l.nstoreUploadQuality,
    'autoWifi': l.nstoreWifi,
    'autoMobile': l.nstoreMobile,
    'autoRoaming': l.nstoreRoaming,
    'maxDownloadMB': l.nstoreFileLimit,
    'compressImages': l.nstoreImageQuality,
    'videoUploadQuality': l.nstoreVideoQuality,
    'stripMetadata': l.nstoreMetadata,
    if (mobile) 'saveToGallery': l.nstoreGallery,
    'thumbnailQuality': l.nstoreThumbQuality,
    'disableDecorations': l.nstoreDisableDecorations,
    'resetStats': l.nstoreReset,
  });
  add(
    'accessibility/performanceMode',
    AppIcons.chartBarLine,
    l.ahPerformanceMode,
    l.ahPerformanceAccessibility,
    [l.nsAuto, l.ahLite, l.ahBalanced, l.nstoreHigh],
  );
  children('accessibility', accessibilityLabels(l));
  children('behavior', {
    'sendOnEnter': l.nsSendOnEnter,
    'autoDraft': l.nsAutoDraft,
    'typing': l.nsTyping,
    'swipeReply': l.nsSwipeReply,
    'keepArchived': l.nsKeepArchived,
    'doubleTap': l.nsDoubleTap,
    'autoVoice': l.nsAutoVoice,
    'autoGif': l.nsAutoGif,
    'animateStickers': l.nsAnimateStickers,
    'linkPreview': l.nsLinkPreview,
    'showUnread': l.nsShowUnread,
    'showNameplatesInChat': l.chatNameplates,
    'quickReaction': l.nsQuickReaction,
    'swipeRight': l.nsSwipeRight,
    'swipeRightFull': l.nsSwipeRightFull,
    'swipeLeft': l.nsSwipeLeft,
    'swipeLeftFull': l.nsSwipeLeftFull,
  });
  children('notifications', {
    'notifications': l.nsNotifications,
    'directNotifications': l.nsDirectNotifications,
    'groupNotifications': l.nsGroupNotifications,
    'communityNotifications': l.nsCommunityNotifications,
    'clanNotifications': l.nsClanNotifications,
    'requestNotifications': l.nsRequestNotifications,
    'friendNotifications': l.nsFriendNotifications,
    'contentReleaseNotifications': l.nvReleaseAlerts,
    'notifyMentions': l.nsNotifyMentions,
    'notifyReplies': l.nsNotifyReplies,
    'notifyReactions': l.nsNotifyReactions,
    'mentionsOnly': l.nsMentionsOnly,
    'callNotifications': l.nsCallNotifications,
    'voiceCallNotifications': l.nsVoiceCallNotifications,
    'videoCallNotifications': l.nsVideoCallNotifications,
    'badge': l.nsBadge,
    'inAppSounds': l.nsInAppSounds,
    'notificationTone': l.nsNotificationTone,
    'vibrationPattern': l.nsVibrationPattern,
    'doNotDisturb': l.nsDoNotDisturb,
    'vibration': l.nsVibration,
    'sound': l.nsSound,
    'chatPreview': l.nsPreviewDefault,
    'messagePreview': l.nsPreviewLimit,
    'quietHours': l.nsQuietHours,
    'hidePreview': l.nsHidePreview,
  });
  children('voice', {
    'cameraQuality': l.nsCameraQuality,
    'noiseSuppression': l.nsNoiseSuppression,
    'cameraFacing': l.nsCameraFacing,
    'echoCancellation': l.nsEchoCancellation,
    'autoGain': l.nsAutoGain,
    'audioOutput': l.nsAudioOutput,
  });
  return HubCatalog(entries);
}
