import 'dart:io';

import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/core/update/update.dart';
import 'package:kumaanime/features/app_icons/app_icons.dart';
import 'package:kumaanime/features/audio/audio_text.dart';
import 'package:kumaanime/features/policies/policies.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart' show Color;

enum SettingsAccess { unavailable, restoring, guest, member, local }

enum SettingsTarget {
  login,
  account,
  edit,
  avatarDecoration,
  ranking,
  request,
  subscription,
  appearance,
  appIcon,
  personalization,
  language,
  accessibility,
  music,
  video,
  subtitles,
  audio,
  chat,
  messages,
  notifications,
  storage,
  privacy,
  updates,
  help,
  about;

  bool get opensPage => switch (this) {
    login ||
    edit ||
    avatarDecoration ||
    appIcon ||
    ranking ||
    request ||
    subscription ||
    music ||
    updates ||
    subtitles ||
    chat ||
    messages => true,
    _ => false,
  };
}

class SettingsEntry {
  const SettingsEntry(
    this.target,
    this.icon,
    this.tone,
    this.title, {
    this.description,
    this.terms = const [],
    this.searchOnly = false,
  });

  final SettingsTarget target;
  final Object icon;
  final Color Function(AppColors) tone;
  final String title;
  final String? description;
  final List<String> terms;
  final bool searchOnly;
}

class SettingsGroup {
  const SettingsGroup(this.title, this.entries);
  final String title;
  final List<SettingsEntry> entries;
}

Color _blue(AppColors c) => c.sky;
Color _green(AppColors c) => c.success;
Color _purple(AppColors c) => c.iris;
Color _coral(AppColors c) => c.peach;
Color _red(AppColors c) => c.danger;
Color _gold(AppColors c) => c.warning;
Color _accent(AppColors c) => c.accent;

List<SettingsGroup> buildSettingsGroups(
  AppLocalizations l, {
  required SettingsAccess access,
  required bool android,
  required bool subscription,
}) {
  final member = access == SettingsAccess.member;
  final profile = member || access == SettingsAccess.local;
  final gestures = android || Platform.isIOS;
  final audio = AudioText(l.localeName.startsWith('id'));
  return [
    if (access != SettingsAccess.restoring)
      SettingsGroup(l.novaSettingsAccount, [
        if (profile) ...[
          SettingsEntry(
            SettingsTarget.account,
            AppIcons.user,
            _accent,
            l.accountManage,
            terms: [
              l.accountCommunityProfile,
              l.accountBadge,
              l.accountRankTitle,
              l.profileConnections,
              l.profileFriends,
              l.profileWishlist,
            ],
          ),
          SettingsEntry(
            SettingsTarget.edit,
            AppIcons.userEdit01,
            _blue,
            l.accountEditProfile,
            terms: [
              l.settingsProfiles,
              l.epDisplayName,
              l.epUsername,
              l.epAboutMe,
              l.epPronouns,
              l.epProfileEffects,
              l.epProfileFrame,
              l.epNameplate,
              l.epProfileTheme,
              l.epAvatarStyle,
              l.epStatus,
              l.epBio,
              l.aiSectionSocial,
              l.nchatAccountPrivacy,
              'avatar',
            ],
          ),
          if (member && android)
            SettingsEntry(
              SettingsTarget.ranking,
              AppIcons.ranking,
              _gold,
              l.rankingTitle,
              terms: [
                l.rankingViewLeaderboard,
                l.rankingActivity,
                l.rankingSeniority,
              ],
            ),
          SettingsEntry(
            SettingsTarget.request,
            AppIcons.fileAdd,
            _purple,
            l.settingsContentRequest,
            terms: [
              l.settingsContentRequestDesc,
              l.settingsAnimeRequest,
              'vote',
            ],
          ),
          if (member && subscription)
            SettingsEntry(
              SettingsTarget.subscription,
              AppIcons.crown,
              _gold,
              l.novaSettingsSubscription,
              description: l.novaSettingsSubscriptionDetail,
              terms: [
                l.subHistory,
                l.subCurrent,
                l.subEntrySub,
                l.subInvoice,
                l.subTiers,
              ],
            ),
        ] else if (access == SettingsAccess.guest)
          SettingsEntry(
            SettingsTarget.login,
            AppIcons.login03,
            _accent,
            l.loginSubmit,
            description: l.accountGuestHint,
            terms: [
              l.loginForgotPassword,
              l.loginPasswordLabel,
              l.registerSubmit,
              l.registerTitle,
              'login',
            ],
          ),
        SettingsEntry(
          SettingsTarget.avatarDecoration,
          AppIcons.sparkles,
          _purple,
          l.epAvatarDecoration,
          terms: [
            l.epDecorations,
            l.epChangeAvatarDecoration,
            l.epProfileEffects,
            'Nameplates',
            'Wraith',
          ],
          searchOnly: profile,
        ),
      ]),
    SettingsGroup(l.novaSettingsPreferences, [
      SettingsEntry(
        SettingsTarget.appearance,
        AppIcons.paintBoard,
        _purple,
        l.novaSettingsAppearance,
        description: l.novaSettingsAppearanceDetail,
        terms: [
          l.uiThemeMode,
          l.uiLightMode,
          l.uiDarkMode,
          l.uiSystemMode,
          l.apAmoledBlack,
          l.uiMaterialTheme,
          l.uiThemes,
          l.apAccentColor,
          l.apFont,
          l.apResetAppearance,
          ...AppTypography.families,
          for (final theme in ThemePreset.values) theme.label,
        ],
      ),
      if (LauncherIconService.supported)
        SettingsEntry(
          SettingsTarget.appIcon,
          AppIcons.image01,
          _accent,
          l.appIconTitle,
          description: l.appIconDescription,
          terms: [l.settingsAppearance, l.ahPremium, 'launcher'],
          searchOnly: true,
        ),
      SettingsEntry(
        SettingsTarget.personalization,
        AppIcons.slidersHorizontal,
        _coral,
        l.novaSettingsPersonalization,
        description: l.novaSettingsPersonalizationDetail,
        terms: [
          l.uiPreferNativeTitles,
          l.apAnimeListLayout,
          l.apCardSize,
          l.layoutGrid,
          l.layoutList,
          l.layoutCompact,
          if (android) l.filmTitle,
          l.uiNavbarTransparency,
          if (!android) l.apLiquidNavbar,
          l.apBlurHero,
          l.ctShowAdultContent,
          l.ctRequiresAgeVerification,
          l.ctBlockedGenres,
          l.ctResetContent,
        ],
      ),
      SettingsEntry(
        SettingsTarget.language,
        AppIcons.languageCircle,
        _blue,
        l.ctLanguage,
        terms: [l.ctSelectLanguage, 'English', 'Bahasa Indonesia'],
      ),
      SettingsEntry(
        SettingsTarget.accessibility,
        AppIcons.touch01,
        _green,
        l.ncAccessibility,
        description: l.novaSettingsAccessibilityDetail,
        terms: [
          l.apTextSize,
          l.apReduceMotion,
          l.apAnimationIntensity,
          l.apAutoReduceLowBattery,
          l.novaSettingsHaptics,
        ],
      ),
    ]),
    SettingsGroup(l.novaSettingsMedia, [
      SettingsEntry(
        SettingsTarget.music,
        NovaIcons.music,
        _red,
        l.novaSettingsMusic,
        description: l.novaSettingsMusicDetail,
        terms: [
          l.musicLyrics,
          l.musicQueue,
          l.musicSleepTimer,
          l.musicAutoplay,
          l.bcPlaybackSpeed,
          l.novaSettingsHaptics,
          l.pbControlsGestures,
          'YouTube',
          'mini player',
          'pemutar mini',
          'data saver',
          'penghemat data',
          'listening history',
          'riwayat dengar',
          'metadata cache',
          'artwork',
          'sampul',
        ],
      ),
      SettingsEntry(
        SettingsTarget.video,
        AppIcons.playCircle,
        _blue,
        l.novaSettingsVideo,
        description: l.settingsPlaybackDesc,
        terms: [
          l.pbPlayback,
          l.pbHardwareAcceleration,
          l.pbResumePlayback,
          l.pbAutoPlayNext,
          l.pbAutoPlayCountdown,
          l.pbBufferSize,
          l.pbScreenOrientation,
          if (android) l.pbPreferredQuality,
          l.plrSeekbarStyle,
          l.plrAutoOpEdSkip,
          l.plrShowSkipButton,
          l.plrSkipDuration,
          l.plrMegaSkipDuration,
          l.pbControlsGestures,
          l.plrHoldToSpeedUp,
          if (gestures) ...[l.plrPlayerGestures, l.plrDoubleTapToSeek],
          l.plrEnableSuperSpeeds,
          l.plrAutoPip,
          l.pbResetPlayback,
          'PiP',
        ],
      ),
      SettingsEntry(
        SettingsTarget.subtitles,
        AppIcons.subtitle,
        _blue,
        l.plrSubtitleSettings,
        description: l.novaSettingsVideo,
        searchOnly: true,
        terms: [
          l.settingsSubtitles,
          l.subSettingsDefaultLang,
          l.subSettingsTextColor,
          l.subSettingsStrokeColor,
          l.subSettingsBgColor,
          l.subFontFamily,
          l.subBold,
          l.subShadows,
          if (android) l.subEmbeddedStyles,
          l.subFontSize,
          l.subSettingsTextOpacity,
          l.subStrokeWidth,
          l.subBackgroundOpacity,
          l.subSettingsOffset,
          l.subBottomMargin,
          l.subPreviewMode,
        ],
      ),
      SettingsEntry(
        SettingsTarget.audio,
        AppIcons.headphones,
        _purple,
        audio.title,
        description: audio.summary,
        terms: [
          l.settingsAudio,
          'Spatial Audio',
          'Audio Spasial',
          audio.spatialDetail,
          audio.output,
          audio.effects,
          audio.playback,
          audio.advanced,
          l.audioFxTitle,
          l.audioFxEnable,
          l.audioFxEqualizer,
          l.audioFxProfiles,
          l.audioFxPreamp,
          l.audioFxDialogue,
          l.audioFxVirtualizer,
          l.audioFxAutoProfile,
          l.audioFxDeviceMemory,
          l.audioFxSavedDevices,
          l.audioFxSaveAsPreset,
          l.audioFxResetAll,
          if (!android) ...[
            l.audioSettingsTitle,
            l.audioDevice,
            l.audioVolume,
            l.audioSync,
            l.audioMute,
          ],
        ],
      ),
    ]),
    if (profile)
      SettingsGroup(l.novaSettingsChat, [
        if (android)
          SettingsEntry(
            SettingsTarget.chat,
            AppIcons.bubbleChat,
            _green,
            l.novaSettingsChatPreferences,
            description: l.novaSettingsChatDetail,
            terms: [
              'NChat',
              l.ncArchived,
              l.ncFolders,
              l.ncEmojiFont,
              l.ncClan,
              l.ncRoleColors,
              l.ncDisplayNameStyles,
              l.ncOfficialMessages,
            ],
          ),
        SettingsEntry(
          SettingsTarget.messages,
          AppIcons.message01,
          _green,
          l.settingsMessages,
          terms: [l.settingsMessagesDesc, 'NChat', l.ncTabChats],
        ),
      ]),
    SettingsGroup(l.novaSettingsDevice, [
      SettingsEntry(
        SettingsTarget.notifications,
        AppIcons.notification03,
        _red,
        l.settingsNotifications,
        description: l.settingsNotificationsDesc,
        terms: [
          if (member) ...[l.ntfNewEpisodeAlerts, l.nvReleaseAlerts],
          if (android) l.ntfAnimeNews,
          l.ntfDownloadComplete,
          l.updateAutoCheck,
          l.ntfResetNotifications,
        ],
      ),
      SettingsEntry(
        SettingsTarget.storage,
        AppIcons.download04,
        _blue,
        l.novaSettingsStorage,
        description: l.novaSettingsStorageDetail,
        terms: [
          l.downloadPath,
          l.fasterDownloading,
          l.queuedDownloads,
          l.defaultProvider,
          l.manageProviders,
          l.settingsStorage,
          l.stgInMemoryImageCache,
          l.stgClearImageCache,
          l.stgMaxCacheSize,
          l.stgAutoClearCacheOnExit,
          l.stgClearAllLocalData,
          l.stgResetStorage,
        ],
      ),
      SettingsEntry(
        SettingsTarget.privacy,
        AppIcons.shieldKey,
        _green,
        PolicyText(l.localeName == 'id').center,
        description: member ? l.novaSettingsSecurityDetail : null,
        terms: [
          l.novaSettingsPrivacy,
          l.ncCommunityGuidelines,
          l.aiPrivacy,
          l.aiTerms,
          l.aiDmca,
          l.aiCopyrightInfo,
          l.aiDisclaimer,
          if (member) ...[
            l.ncPassword,
            l.nchatAccountStatus,
            l.nchatAccountReadReceipts,
            l.nchatAccountOnlineVisible,
            l.nchatAccountLastSeen,
            l.nchatAccountMessagePreview,
            l.ncStanding,
            l.ncSecurity,
            l.ncLogOut,
          ],
        ],
      ),
      SettingsEntry(
        SettingsTarget.updates,
        AppIcons.refresh,
        _blue,
        l.updateCenter,
        description: l.updateCenterDetail,
        terms: [
          l.updCheckTooltip,
          l.receiveBetaUpdates,
          l.updateChannel,
          l.updateResources,
          l.updateHistory,
          l.updatePreferences,
          l.nstoreTransfers,
          'Nova World',
          'Nightly',
        ],
      ),
      SettingsEntry(
        SettingsTarget.help,
        AppIcons.customerSupport,
        _coral,
        l.ncSupport,
        description: l.novaSettingsHelpDetail,
        terms: [
          l.aiReportIssue,
          l.supportChatTitle,
          l.supportChatOpen,
          l.settingsGeneral,
          l.genSystemDiagnostics,
          l.showErrors,
          l.enableLogging,
          l.settingsLogs,
        ],
      ),
      SettingsEntry(
        SettingsTarget.about,
        AppIcons.informationCircle,
        _accent,
        l.novaSettingsAbout,
        terms: [
          l.settingsAppInfo,
          l.aiVersionInfo,
          l.aiRowBuild,
          l.aiSectionDeveloper,
          l.aiLicenses,
          l.aiThirdParty,
          l.aiCredits,
          l.aiChangelog,
          l.aiSectionSocial,
          'GitHub',
          'Discord',
          'Telegram',
        ],
      ),
    ]),
  ];
}
