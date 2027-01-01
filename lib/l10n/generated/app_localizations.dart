import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:material_ui/material_ui.dart' show GlobalMaterialLocalizations;
import 'package:intl/intl.dart' as intl;

import 'app_localizations_en.dart';
import 'app_localizations_id.dart';

// ignore_for_file: type=lint

/// Callers can lookup localized strings with an instance of AppLocalizations
/// returned by `AppLocalizations.of(context)`.
///
/// Applications need to include `AppLocalizations.delegate()` in their app's
/// `localizationDelegates` list, and the locales they support in the app's
/// `supportedLocales` list. For example:
///
/// ```dart
/// import 'generated/app_localizations.dart';
///
/// return MaterialApp(
///   localizationsDelegates: AppLocalizations.localizationsDelegates,
///   supportedLocales: AppLocalizations.supportedLocales,
///   home: MyApplicationHome(),
/// );
/// ```
///
/// ## Update pubspec.yaml
///
/// Please make sure to update your pubspec.yaml to include the following
/// packages:
///
/// ```yaml
/// dependencies:
///   # Internationalization support.
///   flutter_localizations:
///     sdk: flutter
///   intl: any # Use the pinned version from flutter_localizations
///
///   # Rest of dependencies
/// ```
///
/// ## iOS Applications
///
/// iOS applications define key application metadata, including supported
/// locales, in an Info.plist file that is built into the application bundle.
/// To configure the locales supported by your app, you’ll need to edit this
/// file.
///
/// First, open your project’s ios/Runner.xcworkspace Xcode workspace file.
/// Then, in the Project Navigator, open the Info.plist file under the Runner
/// project’s Runner folder.
///
/// Next, select the Information Property List item, select Add Item from the
/// Editor menu, then select Localizations from the pop-up menu.
///
/// Select and expand the newly-created Localizations item then, for each
/// locale your application supports, add a new item and select the locale
/// you wish to add from the pop-up menu in the Value field. This list should
/// be consistent with the languages listed in the AppLocalizations.supportedLocales
/// property.
abstract class AppLocalizations {
  AppLocalizations(String locale)
    : localeName = intl.Intl.canonicalizedLocale(locale.toString());

  final String localeName;

  static AppLocalizations of(BuildContext context) {
    return Localizations.of<AppLocalizations>(context, AppLocalizations)!;
  }

  static const LocalizationsDelegate<AppLocalizations> delegate =
      _AppLocalizationsDelegate();

  /// A list of this localizations delegate along with the default localizations
  /// delegates.
  ///
  /// Returns a list of localizations delegates containing this delegate along with
  /// GlobalMaterialLocalizations.delegates.
  ///
  /// Additional delegates can be added by appending to this list in
  /// MaterialApp. This list does not have to be used at all if a custom list
  /// of delegates is preferred or required.
  static const List<LocalizationsDelegate<dynamic>> localizationsDelegates =
      <LocalizationsDelegate<dynamic>>[
        delegate,
        ...GlobalMaterialLocalizations.delegates,
      ];

  /// A list of this localizations delegate's supported locales.
  static const List<Locale> supportedLocales = <Locale>[
    Locale('en'),
    Locale('id'),
  ];

  /// No description provided for @ntNativeCaptureBlocked.
  ///
  /// In en, this message translates to:
  /// **'Stop screen sharing or recording to view this screen.'**
  String get ntNativeCaptureBlocked;

  /// No description provided for @ntRoomAudioWarning.
  ///
  /// In en, this message translates to:
  /// **'Audio from other apps may be shared too. Muting your microphone or incoming audio also mutes shared audio.'**
  String get ntRoomAudioWarning;

  /// No description provided for @ntRoomAppleCapture.
  ///
  /// In en, this message translates to:
  /// **'Only the Nova app is shared. Protected video stays hidden.'**
  String get ntRoomAppleCapture;

  /// No description provided for @ntRoomAndroidCapture.
  ///
  /// In en, this message translates to:
  /// **'Choose your entire screen or a single app in the system prompt, where supported.'**
  String get ntRoomAndroidCapture;

  /// No description provided for @ntRoomFullHd.
  ///
  /// In en, this message translates to:
  /// **'Full HD'**
  String get ntRoomFullHd;

  /// No description provided for @ntRoomUltra.
  ///
  /// In en, this message translates to:
  /// **'Ultra'**
  String get ntRoomUltra;

  /// No description provided for @ntRoomEffects.
  ///
  /// In en, this message translates to:
  /// **'Use your device’s video and microphone effects to change this setting.'**
  String get ntRoomEffects;

  /// No description provided for @ntEntryTitle.
  ///
  /// In en, this message translates to:
  /// **'Nova Together'**
  String get ntEntryTitle;

  /// No description provided for @ntEntryWatch.
  ///
  /// In en, this message translates to:
  /// **'Watch Together'**
  String get ntEntryWatch;

  /// No description provided for @ntEntryParty.
  ///
  /// In en, this message translates to:
  /// **'Schedule a watch party'**
  String get ntEntryParty;

  /// No description provided for @ntEntryMovie.
  ///
  /// In en, this message translates to:
  /// **'Choose a title'**
  String get ntEntryMovie;

  /// No description provided for @ntEntryPicked.
  ///
  /// In en, this message translates to:
  /// **'Title selected · tap to change'**
  String get ntEntryPicked;

  /// No description provided for @ntEntryLock.
  ///
  /// In en, this message translates to:
  /// **'Nova Premium required'**
  String get ntEntryLock;

  /// No description provided for @ntEntryPolicy.
  ///
  /// In en, this message translates to:
  /// **'Everyone who creates or joins a room needs active Nova Premium. Personal voice and video calls stay free.'**
  String get ntEntryPolicy;

  /// No description provided for @ntEntryManage.
  ///
  /// In en, this message translates to:
  /// **'View plans and manage Premium'**
  String get ntEntryManage;

  /// No description provided for @ntEntryRefresh.
  ///
  /// In en, this message translates to:
  /// **'Check access again'**
  String get ntEntryRefresh;

  /// No description provided for @ntEntryBenefit.
  ///
  /// In en, this message translates to:
  /// **'Voice rooms, group video, screen sharing and Watch Together'**
  String get ntEntryBenefit;

  /// No description provided for @ntEntryWatchPreview.
  ///
  /// In en, this message translates to:
  /// **'Pick an episode and watch in sync. Vote on what to play next.'**
  String get ntEntryWatchPreview;

  /// No description provided for @ntEntryCallsPreview.
  ///
  /// In en, this message translates to:
  /// **'Talk in a clan channel or switch on video in a private room.'**
  String get ntEntryCallsPreview;

  /// No description provided for @ntEntrySharePreview.
  ///
  /// In en, this message translates to:
  /// **'Present your screen and choose a quality that suits your connection.'**
  String get ntEntrySharePreview;

  /// No description provided for @ntEntryRoom.
  ///
  /// In en, this message translates to:
  /// **'Create a room'**
  String get ntEntryRoom;

  /// No description provided for @ntEntryPrivate.
  ///
  /// In en, this message translates to:
  /// **'Private room'**
  String get ntEntryPrivate;

  /// No description provided for @ntEntryPrivateHint.
  ///
  /// In en, this message translates to:
  /// **'Only invited chat members can join, even with the link.'**
  String get ntEntryPrivateHint;

  /// No description provided for @ntEntryMembers.
  ///
  /// In en, this message translates to:
  /// **'All Premium members of this chat can join.'**
  String get ntEntryMembers;

  /// No description provided for @ntEntryLimit.
  ///
  /// In en, this message translates to:
  /// **'Participant limit, including you'**
  String get ntEntryLimit;

  /// No description provided for @ntEntryOver.
  ///
  /// In en, this message translates to:
  /// **'Remove invitees or raise the participant limit.'**
  String get ntEntryOver;

  /// No description provided for @ntEntryAdded.
  ///
  /// In en, this message translates to:
  /// **'Access granted. Share the room link with your invitees.'**
  String get ntEntryAdded;

  /// No description provided for @ntEntryFull.
  ///
  /// In en, this message translates to:
  /// **'All invitation slots are taken.'**
  String get ntEntryFull;

  /// No description provided for @ntEntryWallpaper.
  ///
  /// In en, this message translates to:
  /// **'Room wallpaper'**
  String get ntEntryWallpaper;

  /// No description provided for @ntEntryDefault.
  ///
  /// In en, this message translates to:
  /// **'Default'**
  String get ntEntryDefault;

  /// No description provided for @ntEntryAurora.
  ///
  /// In en, this message translates to:
  /// **'Aurora'**
  String get ntEntryAurora;

  /// No description provided for @ntEntrySunset.
  ///
  /// In en, this message translates to:
  /// **'Sunset'**
  String get ntEntrySunset;

  /// No description provided for @ntEntryOcean.
  ///
  /// In en, this message translates to:
  /// **'Ocean'**
  String get ntEntryOcean;

  /// No description provided for @ntEntryLive.
  ///
  /// In en, this message translates to:
  /// **'Live'**
  String get ntEntryLive;

  /// No description provided for @ntEntryOpen.
  ///
  /// In en, this message translates to:
  /// **'Open'**
  String get ntEntryOpen;

  /// No description provided for @ntEntryReturn.
  ///
  /// In en, this message translates to:
  /// **'Return to room'**
  String get ntEntryReturn;

  /// No description provided for @ntEntryFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn’t send the room link. Try again.'**
  String get ntEntryFailed;

  /// No description provided for @ntEntryPartyHint.
  ///
  /// In en, this message translates to:
  /// **'Choose a title now or start Watch Together after joining.'**
  String get ntEntryPartyHint;

  /// No description provided for @ntEntryAccess.
  ///
  /// In en, this message translates to:
  /// **'Invitees'**
  String get ntEntryAccess;

  /// No description provided for @ntNativeRoom.
  ///
  /// In en, this message translates to:
  /// **'Room call'**
  String get ntNativeRoom;

  /// No description provided for @ntNativeMicOn.
  ///
  /// In en, this message translates to:
  /// **'Microphone on'**
  String get ntNativeMicOn;

  /// No description provided for @ntRtcSharePremium.
  ///
  /// In en, this message translates to:
  /// **'Screen sharing requires Nova Premium.'**
  String get ntRtcSharePremium;

  /// No description provided for @ntRoomGrid.
  ///
  /// In en, this message translates to:
  /// **'Grid view'**
  String get ntRoomGrid;

  /// No description provided for @ntRoomSpeaker.
  ///
  /// In en, this message translates to:
  /// **'Active speaker'**
  String get ntRoomSpeaker;

  /// No description provided for @ntRoomFullscreen.
  ///
  /// In en, this message translates to:
  /// **'Full screen'**
  String get ntRoomFullscreen;

  /// No description provided for @ntRoomExitFullscreen.
  ///
  /// In en, this message translates to:
  /// **'Exit full screen'**
  String get ntRoomExitFullscreen;

  /// No description provided for @ntRoomPin.
  ///
  /// In en, this message translates to:
  /// **'Pin for me'**
  String get ntRoomPin;

  /// No description provided for @ntRoomUnpin.
  ///
  /// In en, this message translates to:
  /// **'Unpin'**
  String get ntRoomUnpin;

  /// No description provided for @ntRoomNext.
  ///
  /// In en, this message translates to:
  /// **'Next participant'**
  String get ntRoomNext;

  /// No description provided for @ntRoomPrevious.
  ///
  /// In en, this message translates to:
  /// **'Previous participant'**
  String get ntRoomPrevious;

  /// No description provided for @ntRoomDeafen.
  ///
  /// In en, this message translates to:
  /// **'Mute incoming audio'**
  String get ntRoomDeafen;

  /// No description provided for @ntRoomListen.
  ///
  /// In en, this message translates to:
  /// **'Restore incoming audio'**
  String get ntRoomListen;

  /// No description provided for @ntRoomDeafened.
  ///
  /// In en, this message translates to:
  /// **'Incoming audio muted'**
  String get ntRoomDeafened;

  /// No description provided for @ntRoomSensitivity.
  ///
  /// In en, this message translates to:
  /// **'Microphone sensitivity'**
  String get ntRoomSensitivity;

  /// No description provided for @ntRoomIsolation.
  ///
  /// In en, this message translates to:
  /// **'Voice isolation'**
  String get ntRoomIsolation;

  /// No description provided for @ntRoomVolume.
  ///
  /// In en, this message translates to:
  /// **'Participant volume'**
  String get ntRoomVolume;

  /// No description provided for @ntRoomSettings.
  ///
  /// In en, this message translates to:
  /// **'Room controls'**
  String get ntRoomSettings;

  /// No description provided for @ntRoomBlur.
  ///
  /// In en, this message translates to:
  /// **'Blur background'**
  String get ntRoomBlur;

  /// No description provided for @ntRoomTransfer.
  ///
  /// In en, this message translates to:
  /// **'Make host'**
  String get ntRoomTransfer;

  /// No description provided for @ntRoomTransferConfirm.
  ///
  /// In en, this message translates to:
  /// **'Give this person host controls? You’ll no longer be the host.'**
  String get ntRoomTransferConfirm;

  /// No description provided for @ntRoomKick.
  ///
  /// In en, this message translates to:
  /// **'Remove from room'**
  String get ntRoomKick;

  /// No description provided for @ntRoomKickConfirm.
  ///
  /// In en, this message translates to:
  /// **'Remove this person from the live room?'**
  String get ntRoomKickConfirm;

  /// No description provided for @ntRoomQuality.
  ///
  /// In en, this message translates to:
  /// **'Screen share quality'**
  String get ntRoomQuality;

  /// No description provided for @ntRoomAudio.
  ///
  /// In en, this message translates to:
  /// **'Include device audio'**
  String get ntRoomAudio;

  /// No description provided for @ntRoomAudioHint.
  ///
  /// In en, this message translates to:
  /// **'Only apps that allow audio capture will be heard.'**
  String get ntRoomAudioHint;

  /// No description provided for @ntRoomPrivacy.
  ///
  /// In en, this message translates to:
  /// **'People in this room can see what you share, including notifications. Hide private content first.'**
  String get ntRoomPrivacy;

  /// No description provided for @ntRoomPause.
  ///
  /// In en, this message translates to:
  /// **'Pause sharing'**
  String get ntRoomPause;

  /// No description provided for @ntRoomResume.
  ///
  /// In en, this message translates to:
  /// **'Resume sharing'**
  String get ntRoomResume;

  /// No description provided for @ntRoomPaused.
  ///
  /// In en, this message translates to:
  /// **'Screen sharing paused'**
  String get ntRoomPaused;

  /// No description provided for @ntRoomUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Screen sharing isn’t available on this device or while privacy protection is active.'**
  String get ntRoomUnavailable;

  /// No description provided for @ntRoomWatch.
  ///
  /// In en, this message translates to:
  /// **'Watch Together'**
  String get ntRoomWatch;

  /// No description provided for @ntRoomWatchLive.
  ///
  /// In en, this message translates to:
  /// **'Join Watch Together'**
  String get ntRoomWatchLive;

  /// No description provided for @ntRoomWallpaper.
  ///
  /// In en, this message translates to:
  /// **'My background'**
  String get ntRoomWallpaper;

  /// No description provided for @ntRoomDefault.
  ///
  /// In en, this message translates to:
  /// **'Room default'**
  String get ntRoomDefault;

  /// No description provided for @ntRoomSunset.
  ///
  /// In en, this message translates to:
  /// **'Sunset'**
  String get ntRoomSunset;

  /// No description provided for @ntRoomAurora.
  ///
  /// In en, this message translates to:
  /// **'Aurora'**
  String get ntRoomAurora;

  /// No description provided for @ntRoomOcean.
  ///
  /// In en, this message translates to:
  /// **'Ocean'**
  String get ntRoomOcean;

  /// No description provided for @ntRoomPrivate.
  ///
  /// In en, this message translates to:
  /// **'Private room'**
  String get ntRoomPrivate;

  /// No description provided for @ntRoomShareFailed.
  ///
  /// In en, this message translates to:
  /// **'Screen sharing didn’t start. Allow screen capture and try again.'**
  String get ntRoomShareFailed;

  /// No description provided for @ntRoomPreview.
  ///
  /// In en, this message translates to:
  /// **'Floating preview'**
  String get ntRoomPreview;

  /// No description provided for @ntRoomHold.
  ///
  /// In en, this message translates to:
  /// **'Hold to talk'**
  String get ntRoomHold;

  /// No description provided for @ntRoomTalking.
  ///
  /// In en, this message translates to:
  /// **'Release to mute'**
  String get ntRoomTalking;

  /// No description provided for @ntRoomHint.
  ///
  /// In en, this message translates to:
  /// **'Tap to pin. Double-tap for full screen.'**
  String get ntRoomHint;

  /// No description provided for @ntRoomChat.
  ///
  /// In en, this message translates to:
  /// **'Room chat'**
  String get ntRoomChat;

  /// No description provided for @ntRoomHidePreview.
  ///
  /// In en, this message translates to:
  /// **'Hide preview'**
  String get ntRoomHidePreview;

  /// No description provided for @ntRoomShowPreview.
  ///
  /// In en, this message translates to:
  /// **'Show preview'**
  String get ntRoomShowPreview;

  /// No description provided for @ntWatchTitle.
  ///
  /// In en, this message translates to:
  /// **'Watch Together'**
  String get ntWatchTitle;

  /// No description provided for @ntWatchCatalog.
  ///
  /// In en, this message translates to:
  /// **'Catalog'**
  String get ntWatchCatalog;

  /// No description provided for @ntWatchQueue.
  ///
  /// In en, this message translates to:
  /// **'Queue'**
  String get ntWatchQueue;

  /// No description provided for @ntWatchHistory.
  ///
  /// In en, this message translates to:
  /// **'History'**
  String get ntWatchHistory;

  /// No description provided for @ntWatchRoom.
  ///
  /// In en, this message translates to:
  /// **'Now watching'**
  String get ntWatchRoom;

  /// No description provided for @ntWatchStart.
  ///
  /// In en, this message translates to:
  /// **'Watch now'**
  String get ntWatchStart;

  /// No description provided for @ntWatchJoin.
  ///
  /// In en, this message translates to:
  /// **'Join playback'**
  String get ntWatchJoin;

  /// No description provided for @ntWatchReturn.
  ///
  /// In en, this message translates to:
  /// **'Back to the call'**
  String get ntWatchReturn;

  /// No description provided for @ntWatchReady.
  ///
  /// In en, this message translates to:
  /// **'Ready'**
  String get ntWatchReady;

  /// No description provided for @ntWatchWaiting.
  ///
  /// In en, this message translates to:
  /// **'Waiting for the host'**
  String get ntWatchWaiting;

  /// No description provided for @ntWatchWaitingMember.
  ///
  /// In en, this message translates to:
  /// **'Not ready'**
  String get ntWatchWaitingMember;

  /// No description provided for @ntWatchBuffering.
  ///
  /// In en, this message translates to:
  /// **'Buffering'**
  String get ntWatchBuffering;

  /// No description provided for @ntWatchCountdown.
  ///
  /// In en, this message translates to:
  /// **'Start in 3 seconds'**
  String get ntWatchCountdown;

  /// No description provided for @ntWatchEnqueue.
  ///
  /// In en, this message translates to:
  /// **'Add to queue'**
  String get ntWatchEnqueue;

  /// No description provided for @ntWatchVote.
  ///
  /// In en, this message translates to:
  /// **'Vote'**
  String get ntWatchVote;

  /// No description provided for @ntWatchUnvote.
  ///
  /// In en, this message translates to:
  /// **'Remove vote'**
  String get ntWatchUnvote;

  /// No description provided for @ntWatchEmptyQueue.
  ///
  /// In en, this message translates to:
  /// **'Add a title from the catalog. The most votes play first.'**
  String get ntWatchEmptyQueue;

  /// No description provided for @ntWatchEmptyHistory.
  ///
  /// In en, this message translates to:
  /// **'Titles watched in this room will appear here.'**
  String get ntWatchEmptyHistory;

  /// No description provided for @ntWatchNoSelection.
  ///
  /// In en, this message translates to:
  /// **'Choose a title to watch with this room.'**
  String get ntWatchNoSelection;

  /// No description provided for @ntWatchNoHostChoice.
  ///
  /// In en, this message translates to:
  /// **'Suggest a title from the catalog or vote in the queue.'**
  String get ntWatchNoHostChoice;

  /// No description provided for @ntWatchError.
  ///
  /// In en, this message translates to:
  /// **'Couldn’t update playback. Check your connection and try again.'**
  String get ntWatchError;

  /// No description provided for @ntWatchChanged.
  ///
  /// In en, this message translates to:
  /// **'Playback changed. Try again from the latest position.'**
  String get ntWatchChanged;

  /// No description provided for @ntWatchNoUnits.
  ///
  /// In en, this message translates to:
  /// **'No playable episodes are available for this title.'**
  String get ntWatchNoUnits;

  /// No description provided for @ntWatchEnd.
  ///
  /// In en, this message translates to:
  /// **'End for everyone'**
  String get ntWatchEnd;

  /// No description provided for @ntWatchAdvance.
  ///
  /// In en, this message translates to:
  /// **'Play next in queue'**
  String get ntWatchAdvance;

  /// No description provided for @ntWatchSearch.
  ///
  /// In en, this message translates to:
  /// **'Search movies, dramas and anime'**
  String get ntWatchSearch;

  /// No description provided for @ntWatchDrama.
  ///
  /// In en, this message translates to:
  /// **'Drama'**
  String get ntWatchDrama;

  /// No description provided for @ntWatchDucking.
  ///
  /// In en, this message translates to:
  /// **'Lower media volume during speech'**
  String get ntWatchDucking;

  /// No description provided for @ntWatchVolume.
  ///
  /// In en, this message translates to:
  /// **'Media volume'**
  String get ntWatchVolume;

  /// No description provided for @ntWatchCinema.
  ///
  /// In en, this message translates to:
  /// **'Cinema mode'**
  String get ntWatchCinema;

  /// No description provided for @ntWatchExitCinema.
  ///
  /// In en, this message translates to:
  /// **'Show room controls'**
  String get ntWatchExitCinema;

  /// No description provided for @ntWatchBubbles.
  ///
  /// In en, this message translates to:
  /// **'Show participants'**
  String get ntWatchBubbles;

  /// No description provided for @ntWatchEnlarge.
  ///
  /// In en, this message translates to:
  /// **'Enlarge participants'**
  String get ntWatchEnlarge;

  /// No description provided for @ntWatchShrink.
  ///
  /// In en, this message translates to:
  /// **'Shrink participants'**
  String get ntWatchShrink;

  /// No description provided for @ntWatchHide.
  ///
  /// In en, this message translates to:
  /// **'Hide participants'**
  String get ntWatchHide;

  /// No description provided for @ntWatchSync.
  ///
  /// In en, this message translates to:
  /// **'Sync to room'**
  String get ntWatchSync;

  /// No description provided for @ntWatchAuto.
  ///
  /// In en, this message translates to:
  /// **'Automatically play next'**
  String get ntWatchAuto;

  /// No description provided for @ntWatchOptions.
  ///
  /// In en, this message translates to:
  /// **'Playback settings'**
  String get ntWatchOptions;

  /// No description provided for @ntWatchRewind.
  ///
  /// In en, this message translates to:
  /// **'Back 10 seconds'**
  String get ntWatchRewind;

  /// No description provided for @ntWatchForward.
  ///
  /// In en, this message translates to:
  /// **'Forward 10 seconds'**
  String get ntWatchForward;

  /// No description provided for @ntWatchRestricted.
  ///
  /// In en, this message translates to:
  /// **'The host and co-hosts control playback.'**
  String get ntWatchRestricted;

  /// No description provided for @ntWatchSelections.
  ///
  /// In en, this message translates to:
  /// **'Selected title'**
  String get ntWatchSelections;

  /// No description provided for @ntWatchLocal.
  ///
  /// In en, this message translates to:
  /// **'Only on your device'**
  String get ntWatchLocal;

  /// No description provided for @ntWatchChat.
  ///
  /// In en, this message translates to:
  /// **'Room chat'**
  String get ntWatchChat;

  /// No description provided for @ntWatchOpenChat.
  ///
  /// In en, this message translates to:
  /// **'Open conversation'**
  String get ntWatchOpenChat;

  /// No description provided for @ntWatchLoading.
  ///
  /// In en, this message translates to:
  /// **'Syncing playback…'**
  String get ntWatchLoading;

  /// No description provided for @ntWatchPlay.
  ///
  /// In en, this message translates to:
  /// **'Play'**
  String get ntWatchPlay;

  /// No description provided for @ntWatchPause.
  ///
  /// In en, this message translates to:
  /// **'Pause'**
  String get ntWatchPause;

  /// No description provided for @ntWatchPrevious.
  ///
  /// In en, this message translates to:
  /// **'Previous episode'**
  String get ntWatchPrevious;

  /// No description provided for @ntWatchNext.
  ///
  /// In en, this message translates to:
  /// **'Next episode'**
  String get ntWatchNext;

  /// No description provided for @ntWatchFullscreen.
  ///
  /// In en, this message translates to:
  /// **'Fullscreen'**
  String get ntWatchFullscreen;

  /// No description provided for @ntWatchExitFullscreen.
  ///
  /// In en, this message translates to:
  /// **'Exit fullscreen'**
  String get ntWatchExitFullscreen;

  /// No description provided for @ntWatchMore.
  ///
  /// In en, this message translates to:
  /// **'Load more'**
  String get ntWatchMore;

  /// No description provided for @ntWatchClose.
  ///
  /// In en, this message translates to:
  /// **'Close'**
  String get ntWatchClose;

  /// No description provided for @ntWatchControls.
  ///
  /// In en, this message translates to:
  /// **'Playback controls'**
  String get ntWatchControls;

  /// No description provided for @musicCatalogConnect.
  ///
  /// In en, this message translates to:
  /// **'Reconnect your YouTube account and allow Nova to view your playlists.'**
  String get musicCatalogConnect;

  /// No description provided for @musicCatalogRegion.
  ///
  /// In en, this message translates to:
  /// **'This video isn’t available in your region.'**
  String get musicCatalogRegion;

  /// No description provided for @musicCatalogTemporary.
  ///
  /// In en, this message translates to:
  /// **'YouTube is temporarily unavailable. Try again in a moment.'**
  String get musicCatalogTemporary;

  /// No description provided for @musicCatalogRequest.
  ///
  /// In en, this message translates to:
  /// **'YouTube couldn’t open this request. Check the link or try a different search.'**
  String get musicCatalogRequest;

  /// No description provided for @musicCatalogResponse.
  ///
  /// In en, this message translates to:
  /// **'YouTube returned incomplete results. Refresh to try again.'**
  String get musicCatalogResponse;

  /// No description provided for @discoveryIndonesia.
  ///
  /// In en, this message translates to:
  /// **'Trending in Indonesia'**
  String get discoveryIndonesia;

  /// No description provided for @discoveryPicks.
  ///
  /// In en, this message translates to:
  /// **'Nova picks · YouTube'**
  String get discoveryPicks;

  /// No description provided for @discoveryPreferences.
  ///
  /// In en, this message translates to:
  /// **'Tune recommendations'**
  String get discoveryPreferences;

  /// No description provided for @discoveryUseLibrary.
  ///
  /// In en, this message translates to:
  /// **'Use my library'**
  String get discoveryUseLibrary;

  /// No description provided for @discoveryUseLibraryHint.
  ///
  /// In en, this message translates to:
  /// **'Tailor Nova picks to favorites, playlists and listening history on this device.'**
  String get discoveryUseLibraryHint;

  /// No description provided for @discoveryGenres.
  ///
  /// In en, this message translates to:
  /// **'Favorite genres'**
  String get discoveryGenres;

  /// No description provided for @discoveryHidden.
  ///
  /// In en, this message translates to:
  /// **'Hide from recommendations'**
  String get discoveryHidden;

  /// No description provided for @discoveryHiddenHint.
  ///
  /// In en, this message translates to:
  /// **'You can still search for hidden genres.'**
  String get discoveryHiddenHint;

  /// No description provided for @discoveryClearFeedback.
  ///
  /// In en, this message translates to:
  /// **'Show songs I’ve hidden again'**
  String get discoveryClearFeedback;

  /// No description provided for @discoveryReset.
  ///
  /// In en, this message translates to:
  /// **'Reset recommendations'**
  String get discoveryReset;

  /// No description provided for @discoveryResetHint.
  ///
  /// In en, this message translates to:
  /// **'Clear genre choices and feedback, then stop using your library for recommendations. Playlists, favorites and history will stay intact.'**
  String get discoveryResetHint;

  /// No description provided for @discoveryResetDone.
  ///
  /// In en, this message translates to:
  /// **'Recommendations reset.'**
  String get discoveryResetDone;

  /// No description provided for @discoverySmart.
  ///
  /// In en, this message translates to:
  /// **'Smart playlists'**
  String get discoverySmart;

  /// No description provided for @discoveryLiked.
  ///
  /// In en, this message translates to:
  /// **'Liked songs'**
  String get discoveryLiked;

  /// No description provided for @discoveryMostPlayed.
  ///
  /// In en, this message translates to:
  /// **'Most played'**
  String get discoveryMostPlayed;

  /// No description provided for @discoveryWeekly.
  ///
  /// In en, this message translates to:
  /// **'Discover weekly'**
  String get discoveryWeekly;

  /// No description provided for @discoveryArtistMix.
  ///
  /// In en, this message translates to:
  /// **'Favorite artists mix'**
  String get discoveryArtistMix;

  /// No description provided for @discoveryRecentlyAdded.
  ///
  /// In en, this message translates to:
  /// **'Recently added'**
  String get discoveryRecentlyAdded;

  /// No description provided for @discoveryTopSongs.
  ///
  /// In en, this message translates to:
  /// **'Your top songs'**
  String get discoveryTopSongs;

  /// No description provided for @discoveryNewReleases.
  ///
  /// In en, this message translates to:
  /// **'New releases'**
  String get discoveryNewReleases;

  /// No description provided for @discoveryNewWeek.
  ///
  /// In en, this message translates to:
  /// **'New this week'**
  String get discoveryNewWeek;

  /// No description provided for @discoveryFresh.
  ///
  /// In en, this message translates to:
  /// **'Discover something new'**
  String get discoveryFresh;

  /// No description provided for @discoveryIndonesianPop.
  ///
  /// In en, this message translates to:
  /// **'Indonesian pop'**
  String get discoveryIndonesianPop;

  /// No description provided for @discoveryInternationalPop.
  ///
  /// In en, this message translates to:
  /// **'International pop'**
  String get discoveryInternationalPop;

  /// No description provided for @discoveryIndie.
  ///
  /// In en, this message translates to:
  /// **'Indonesian indie'**
  String get discoveryIndie;

  /// No description provided for @discoveryAlternative.
  ///
  /// In en, this message translates to:
  /// **'Alternative'**
  String get discoveryAlternative;

  /// No description provided for @discoveryElectronic.
  ///
  /// In en, this message translates to:
  /// **'Electronic'**
  String get discoveryElectronic;

  /// No description provided for @discoveryChill.
  ///
  /// In en, this message translates to:
  /// **'Chill & relax'**
  String get discoveryChill;

  /// No description provided for @discoverySoundtrack.
  ///
  /// In en, this message translates to:
  /// **'Soundtracks'**
  String get discoverySoundtrack;

  /// No description provided for @discoveryAnime.
  ///
  /// In en, this message translates to:
  /// **'Anime soundtracks'**
  String get discoveryAnime;

  /// No description provided for @discoveryFiltered.
  ///
  /// In en, this message translates to:
  /// **'No songs match your choices yet. Try changing your genres or searching for a song.'**
  String get discoveryFiltered;

  /// No description provided for @discoveryShowAll.
  ///
  /// In en, this message translates to:
  /// **'View all trending songs'**
  String get discoveryShowAll;

  /// No description provided for @nrEnterEmail.
  ///
  /// In en, this message translates to:
  /// **'What’s your email?'**
  String get nrEnterEmail;

  /// No description provided for @nrEmailHint.
  ///
  /// In en, this message translates to:
  /// **'We’ll send a code to check it’s yours. If you already use Nova, you can sign in instead.'**
  String get nrEmailHint;

  /// No description provided for @nrExisting.
  ///
  /// In en, this message translates to:
  /// **'I already have a Nova account'**
  String get nrExisting;

  /// No description provided for @nrVerify.
  ///
  /// In en, this message translates to:
  /// **'Check your inbox'**
  String get nrVerify;

  /// No description provided for @nrCodeHint.
  ///
  /// In en, this message translates to:
  /// **'Open the link or enter the six-digit code sent to {email}.'**
  String nrCodeHint(String email);

  /// No description provided for @nrCompleteProfile.
  ///
  /// In en, this message translates to:
  /// **'Complete your profile'**
  String get nrCompleteProfile;

  /// No description provided for @nrOpenMail.
  ///
  /// In en, this message translates to:
  /// **'Open email app'**
  String get nrOpenMail;

  /// No description provided for @nrMailUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Open your inbox manually. Nova couldn’t open an email app.'**
  String get nrMailUnavailable;

  /// No description provided for @nrResetInstructions.
  ///
  /// In en, this message translates to:
  /// **'Open the link in the latest email from Nova. If you don’t see it, check your spam folder.'**
  String get nrResetInstructions;

  /// No description provided for @nrGoogleRecovery.
  ///
  /// In en, this message translates to:
  /// **'Sign in with Google? Recover your password through Google.'**
  String get nrGoogleRecovery;

  /// No description provided for @nrResetExpired.
  ///
  /// In en, this message translates to:
  /// **'This link is invalid or has expired. Request a new link from the login screen.'**
  String get nrResetExpired;

  /// No description provided for @nrPasswordUpdated.
  ///
  /// In en, this message translates to:
  /// **'Password updated'**
  String get nrPasswordUpdated;

  /// No description provided for @nrResetSignIn.
  ///
  /// In en, this message translates to:
  /// **'We’ve signed you out on all devices. Log in again with your new password.'**
  String get nrResetSignIn;

  /// No description provided for @nrGoogleContinue.
  ///
  /// In en, this message translates to:
  /// **'Continue with Google'**
  String get nrGoogleContinue;

  /// No description provided for @nrGoogleSwitch.
  ///
  /// In en, this message translates to:
  /// **'Use another Google account'**
  String get nrGoogleSwitch;

  /// No description provided for @nrGoogleLink.
  ///
  /// In en, this message translates to:
  /// **'Link Google account'**
  String get nrGoogleLink;

  /// No description provided for @nrGoogleUnlink.
  ///
  /// In en, this message translates to:
  /// **'Disconnect Google account'**
  String get nrGoogleUnlink;

  /// No description provided for @nrGoogleLinked.
  ///
  /// In en, this message translates to:
  /// **'Google account connected'**
  String get nrGoogleLinked;

  /// No description provided for @nrGoogleUnlinked.
  ///
  /// In en, this message translates to:
  /// **'Google account disconnected'**
  String get nrGoogleUnlinked;

  /// No description provided for @nrGoogleConflict.
  ///
  /// In en, this message translates to:
  /// **'This email already belongs to a Nova account. Sign in with your Nova password, then confirm the connection in Security.'**
  String get nrGoogleConflict;

  /// No description provided for @nrGoogleMismatch.
  ///
  /// In en, this message translates to:
  /// **'Choose the Google account that matches your verified Nova email.'**
  String get nrGoogleMismatch;

  /// No description provided for @nrGoogleUnlinkHint.
  ///
  /// In en, this message translates to:
  /// **'You’ll be signed out on all devices. Use your Nova password to log back in. Google Drive backup permissions won’t change.'**
  String get nrGoogleUnlinkHint;

  /// No description provided for @nrGoogleOnly.
  ///
  /// In en, this message translates to:
  /// **'Add a Nova password before disconnecting Google. This won’t change your Google password.'**
  String get nrGoogleOnly;

  /// No description provided for @nrGoogleVerify.
  ///
  /// In en, this message translates to:
  /// **'Choose the Google account linked to Nova to confirm your identity.'**
  String get nrGoogleVerify;

  /// No description provided for @nrGoogleUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Google sign-in isn’t available right now. Try again or use your Nova password.'**
  String get nrGoogleUnavailable;

  /// No description provided for @nrAddPassword.
  ///
  /// In en, this message translates to:
  /// **'Add a Nova password'**
  String get nrAddPassword;

  /// No description provided for @nrVerifyLink.
  ///
  /// In en, this message translates to:
  /// **'Only verify this email if you requested it in Nova.'**
  String get nrVerifyLink;

  /// No description provided for @nrVerifySuccess.
  ///
  /// In en, this message translates to:
  /// **'Return to the device where you started to continue.'**
  String get nrVerifySuccess;

  /// No description provided for @nrVerifyExpired.
  ///
  /// In en, this message translates to:
  /// **'This link has expired or was already used. Request a new email to try again.'**
  String get nrVerifyExpired;

  /// No description provided for @nrContinueSetup.
  ///
  /// In en, this message translates to:
  /// **'Continue setup'**
  String get nrContinueSetup;

  /// No description provided for @nrCode.
  ///
  /// In en, this message translates to:
  /// **'Verification code'**
  String get nrCode;

  /// No description provided for @nrChangeEmail.
  ///
  /// In en, this message translates to:
  /// **'Change email'**
  String get nrChangeEmail;

  /// No description provided for @nrSendCode.
  ///
  /// In en, this message translates to:
  /// **'Send code'**
  String get nrSendCode;

  /// No description provided for @nrResend.
  ///
  /// In en, this message translates to:
  /// **'Send another code'**
  String get nrResend;

  /// No description provided for @nrCountdown.
  ///
  /// In en, this message translates to:
  /// **'Send again in {seconds}s'**
  String nrCountdown(int seconds);

  /// No description provided for @nrInvalidCode.
  ///
  /// In en, this message translates to:
  /// **'That code didn’t match. Check the latest email and try again.'**
  String get nrInvalidCode;

  /// No description provided for @nrExpired.
  ///
  /// In en, this message translates to:
  /// **'That code has expired. Request a new one to continue.'**
  String get nrExpired;

  /// No description provided for @nrAlreadyLinked.
  ///
  /// In en, this message translates to:
  /// **'You have a Nova account. Sign in to use it for NChat.'**
  String get nrAlreadyLinked;

  /// No description provided for @nrVerifyLater.
  ///
  /// In en, this message translates to:
  /// **'Your Nova account is linked. Finish verifying this email to continue in NChat.'**
  String get nrVerifyLater;

  /// No description provided for @nrAccountChanged.
  ///
  /// In en, this message translates to:
  /// **'The active account changed. Reopen setup to continue.'**
  String get nrAccountChanged;

  /// No description provided for @nrUnavailable.
  ///
  /// In en, this message translates to:
  /// **'We couldn’t verify your email. Please try again.'**
  String get nrUnavailable;

  /// No description provided for @nrVerified.
  ///
  /// In en, this message translates to:
  /// **'Email verified'**
  String get nrVerified;

  /// No description provided for @nrIdentity.
  ///
  /// In en, this message translates to:
  /// **'What should friends call you?'**
  String get nrIdentity;

  /// No description provided for @nrIdentityHint.
  ///
  /// In en, this message translates to:
  /// **'Your display name and unique username are shared across Nova and NChat.'**
  String get nrIdentityHint;

  /// No description provided for @nrPassword.
  ///
  /// In en, this message translates to:
  /// **'Set a password'**
  String get nrPassword;

  /// No description provided for @nrPasswordHint.
  ///
  /// In en, this message translates to:
  /// **'Use this password to sign in to Nova and NChat on other devices.'**
  String get nrPasswordHint;

  /// No description provided for @nrWelcomeBack.
  ///
  /// In en, this message translates to:
  /// **'Continue as {name}'**
  String nrWelcomeBack(String name);

  /// No description provided for @nrReuse.
  ///
  /// In en, this message translates to:
  /// **'Use your Nova profile to chat with friends. No new account or password needed.'**
  String get nrReuse;

  /// No description provided for @nrPrivacyNotice.
  ///
  /// In en, this message translates to:
  /// **'Nova uses your email to verify and recover your account. Your name, username and any photo or bio you choose are part of your Nova profile. You can choose who can contact you and see your information before entering NChat.'**
  String get nrPrivacyNotice;

  /// No description provided for @nrSuggestion.
  ///
  /// In en, this message translates to:
  /// **'Try @{handle}'**
  String nrSuggestion(String handle);

  /// No description provided for @nrPersonalize.
  ///
  /// In en, this message translates to:
  /// **'Make it yours'**
  String get nrPersonalize;

  /// No description provided for @nrProfileHint.
  ///
  /// In en, this message translates to:
  /// **'Add a photo or a short bio if you like. You can change them later in your Nova profile.'**
  String get nrProfileHint;

  /// No description provided for @nrBioHint.
  ///
  /// In en, this message translates to:
  /// **'A little about you (optional)'**
  String get nrBioHint;

  /// No description provided for @nrReady.
  ///
  /// In en, this message translates to:
  /// **'Welcome, {name}!'**
  String nrReady(String name);

  /// No description provided for @nrReadyHint.
  ///
  /// In en, this message translates to:
  /// **'Your NChat profile is ready. You can change privacy and notification preferences in Settings.'**
  String get nrReadyHint;

  /// No description provided for @nrGoToChats.
  ///
  /// In en, this message translates to:
  /// **'Open NChat'**
  String get nrGoToChats;

  /// No description provided for @nrSyncFailed.
  ///
  /// In en, this message translates to:
  /// **'We couldn’t finish syncing this device. Your setup is saved. Try again when you’re connected.'**
  String get nrSyncFailed;

  /// No description provided for @nrResume.
  ///
  /// In en, this message translates to:
  /// **'Continue setup'**
  String get nrResume;

  /// No description provided for @nrSaveFailed.
  ///
  /// In en, this message translates to:
  /// **'We couldn’t save this step. Check your connection and try again.'**
  String get nrSaveFailed;

  /// No description provided for @nrPhotoFailed.
  ///
  /// In en, this message translates to:
  /// **'The photo couldn’t be uploaded. Try again or remove it to continue.'**
  String get nrPhotoFailed;

  /// No description provided for @nrFinishVerification.
  ///
  /// In en, this message translates to:
  /// **'Finish verification'**
  String get nrFinishVerification;

  /// No description provided for @nrBackToNova.
  ///
  /// In en, this message translates to:
  /// **'Back to Nova'**
  String get nrBackToNova;

  /// No description provided for @plImportUrl.
  ///
  /// In en, this message translates to:
  /// **'Import link'**
  String get plImportUrl;

  /// No description provided for @plImportTitle.
  ///
  /// In en, this message translates to:
  /// **'Import a YouTube playlist'**
  String get plImportTitle;

  /// No description provided for @plUrlLabel.
  ///
  /// In en, this message translates to:
  /// **'YouTube playlist link'**
  String get plUrlLabel;

  /// No description provided for @plUrlError.
  ///
  /// In en, this message translates to:
  /// **'Paste a YouTube link that includes a playlist.'**
  String get plUrlError;

  /// No description provided for @plPreview.
  ///
  /// In en, this message translates to:
  /// **'Preview'**
  String get plPreview;

  /// No description provided for @plYouTubeAccount.
  ///
  /// In en, this message translates to:
  /// **'My YouTube playlists'**
  String get plYouTubeAccount;

  /// No description provided for @plConnect.
  ///
  /// In en, this message translates to:
  /// **'Connect YouTube'**
  String get plConnect;

  /// No description provided for @plConnectInfo.
  ///
  /// In en, this message translates to:
  /// **'Choose a Google account to view its playlists, including private ones. Nova requests read-only YouTube access. It won’t change your playlists or sign you into Nova.'**
  String get plConnectInfo;

  /// No description provided for @plSessionInfo.
  ///
  /// In en, this message translates to:
  /// **'This connection ends when you leave this page. Only public songs you choose to play or save can appear in your Nova library and listening activity.'**
  String get plSessionInfo;

  /// No description provided for @plAccessNeeded.
  ///
  /// In en, this message translates to:
  /// **'Allow read-only YouTube access to see your playlists.'**
  String get plAccessNeeded;

  /// No description provided for @plUnlink.
  ///
  /// In en, this message translates to:
  /// **'Disconnect YouTube'**
  String get plUnlink;

  /// No description provided for @plManage.
  ///
  /// In en, this message translates to:
  /// **'Manage Google access'**
  String get plManage;

  /// No description provided for @plRevokeInfo.
  ///
  /// In en, this message translates to:
  /// **'This closes your YouTube session. You can revoke Nova’s permissions in your Google Account. Removing all access there can also stop Google Drive backups.'**
  String get plRevokeInfo;

  /// No description provided for @plOpenGoogle.
  ///
  /// In en, this message translates to:
  /// **'Open Google Account'**
  String get plOpenGoogle;

  /// No description provided for @plOpenFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn’t open Google Account settings.'**
  String get plOpenFailed;

  /// No description provided for @plRefresh.
  ///
  /// In en, this message translates to:
  /// **'Refresh'**
  String get plRefresh;

  /// No description provided for @plNoPlaylists.
  ///
  /// In en, this message translates to:
  /// **'No playlists found for this YouTube account.'**
  String get plNoPlaylists;

  /// No description provided for @plPlayableOnly.
  ///
  /// In en, this message translates to:
  /// **'Only public songs available for playback in Nova are shown.'**
  String get plPlayableOnly;

  /// No description provided for @plSaveLocal.
  ///
  /// In en, this message translates to:
  /// **'Save a copy to Nova'**
  String get plSaveLocal;

  /// No description provided for @plCopy.
  ///
  /// In en, this message translates to:
  /// **'Duplicate playlist'**
  String get plCopy;

  /// No description provided for @plShare.
  ///
  /// In en, this message translates to:
  /// **'Share playlist'**
  String get plShare;

  /// No description provided for @plShareFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn’t share this playlist.'**
  String get plShareFailed;

  /// No description provided for @plOptions.
  ///
  /// In en, this message translates to:
  /// **'Playlist options'**
  String get plOptions;

  /// No description provided for @plCover.
  ///
  /// In en, this message translates to:
  /// **'Choose cover photo'**
  String get plCover;

  /// No description provided for @plClearCover.
  ///
  /// In en, this message translates to:
  /// **'Remove cover photo'**
  String get plClearCover;

  /// No description provided for @plCoverError.
  ///
  /// In en, this message translates to:
  /// **'Couldn’t save that photo. Choose another image.'**
  String get plCoverError;

  /// No description provided for @plSort.
  ///
  /// In en, this message translates to:
  /// **'Sort songs'**
  String get plSort;

  /// No description provided for @plOrder.
  ///
  /// In en, this message translates to:
  /// **'Playlist order'**
  String get plOrder;

  /// No description provided for @plTitle.
  ///
  /// In en, this message translates to:
  /// **'Title'**
  String get plTitle;

  /// No description provided for @plArtist.
  ///
  /// In en, this message translates to:
  /// **'Artist'**
  String get plArtist;

  /// No description provided for @plLatest.
  ///
  /// In en, this message translates to:
  /// **'Recently added'**
  String get plLatest;

  /// No description provided for @plOldest.
  ///
  /// In en, this message translates to:
  /// **'Date added · oldest first'**
  String get plOldest;

  /// No description provided for @plSearch.
  ///
  /// In en, this message translates to:
  /// **'Search within playlist'**
  String get plSearch;

  /// No description provided for @plNoMatches.
  ///
  /// In en, this message translates to:
  /// **'No matching songs in this playlist.'**
  String get plNoMatches;

  /// No description provided for @plUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Unavailable'**
  String get plUnavailable;

  /// No description provided for @plReplace.
  ///
  /// In en, this message translates to:
  /// **'Choose a replacement'**
  String get plReplace;

  /// No description provided for @plReplaceQuestion.
  ///
  /// In en, this message translates to:
  /// **'Replace this song in your library?'**
  String get plReplaceQuestion;

  /// No description provided for @plReplaceHint.
  ///
  /// In en, this message translates to:
  /// **'This updates the song in your playlists, favorites and listening history.'**
  String get plReplaceHint;

  /// No description provided for @plReplaceAction.
  ///
  /// In en, this message translates to:
  /// **'Replace song'**
  String get plReplaceAction;

  /// No description provided for @plNotInterested.
  ///
  /// In en, this message translates to:
  /// **'Not interested'**
  String get plNotInterested;

  /// No description provided for @plNotInterestedSaved.
  ///
  /// In en, this message translates to:
  /// **'This song won’t appear in recommendations.'**
  String get plNotInterestedSaved;

  /// No description provided for @plAddAll.
  ///
  /// In en, this message translates to:
  /// **'Add all to queue'**
  String get plAddAll;

  /// No description provided for @plSelectAll.
  ///
  /// In en, this message translates to:
  /// **'Select all'**
  String get plSelectAll;

  /// No description provided for @plClearSelection.
  ///
  /// In en, this message translates to:
  /// **'Clear selection'**
  String get plClearSelection;

  /// No description provided for @musicPlayerSeek.
  ///
  /// In en, this message translates to:
  /// **'Seek'**
  String get musicPlayerSeek;

  /// No description provided for @musicPlayerSpeed.
  ///
  /// In en, this message translates to:
  /// **'Playback speed'**
  String get musicPlayerSpeed;

  /// No description provided for @musicPlayerShowDuration.
  ///
  /// In en, this message translates to:
  /// **'Show total duration'**
  String get musicPlayerShowDuration;

  /// No description provided for @musicPlayerShowRemaining.
  ///
  /// In en, this message translates to:
  /// **'Show time remaining'**
  String get musicPlayerShowRemaining;

  /// No description provided for @setupPrivacyTitle.
  ///
  /// In en, this message translates to:
  /// **'Your privacy'**
  String get setupPrivacyTitle;

  /// No description provided for @setupPrivacyBody.
  ///
  /// In en, this message translates to:
  /// **'Choose who can reach you and see your details. You can change these choices in NChat settings.'**
  String get setupPrivacyBody;

  /// No description provided for @setupPrivacyMessages.
  ///
  /// In en, this message translates to:
  /// **'Who can message me'**
  String get setupPrivacyMessages;

  /// No description provided for @setupPrivacyProfile.
  ///
  /// In en, this message translates to:
  /// **'Who can see my profile details'**
  String get setupPrivacyProfile;

  /// No description provided for @setupPrivacyRequests.
  ///
  /// In en, this message translates to:
  /// **'Who can send friend requests'**
  String get setupPrivacyRequests;

  /// No description provided for @setupPrivacyMixed.
  ///
  /// In en, this message translates to:
  /// **'Custom'**
  String get setupPrivacyMixed;

  /// No description provided for @setupPrivacyHint.
  ///
  /// In en, this message translates to:
  /// **'Your name and username stay visible. Your existing exceptions still apply.'**
  String get setupPrivacyHint;

  /// No description provided for @setupPrivacyLoadError.
  ///
  /// In en, this message translates to:
  /// **'We couldn’t load your current privacy settings. Check your connection and try again.'**
  String get setupPrivacyLoadError;

  /// No description provided for @setupPrivacySaveError.
  ///
  /// In en, this message translates to:
  /// **'We couldn’t confirm your privacy changes. Check your connection and try again.'**
  String get setupPrivacySaveError;

  /// No description provided for @setupPermissionTitle.
  ///
  /// In en, this message translates to:
  /// **'Stay in the conversation'**
  String get setupPermissionTitle;

  /// No description provided for @setupPermissionBody.
  ///
  /// In en, this message translates to:
  /// **'Allow notifications on this device to know when a message or call arrives, even when NChat isn’t open.'**
  String get setupPermissionBody;

  /// No description provided for @setupPermissionDenied.
  ///
  /// In en, this message translates to:
  /// **'Notifications are off. You can turn them on later in device settings.'**
  String get setupPermissionDenied;

  /// No description provided for @setupPermissionEnabled.
  ///
  /// In en, this message translates to:
  /// **'Notifications are already allowed on this device. You can choose which alerts to receive in NChat settings.'**
  String get setupPermissionEnabled;

  /// No description provided for @setupPermissionOther.
  ///
  /// In en, this message translates to:
  /// **'NChat asks for the camera or microphone only when you use them. You can choose individual photos without sharing your entire library.'**
  String get setupPermissionOther;

  /// No description provided for @setupContacts.
  ///
  /// In en, this message translates to:
  /// **'NChat finds people by username. It doesn’t read your phone contacts.'**
  String get setupContacts;

  /// No description provided for @setupSkip.
  ///
  /// In en, this message translates to:
  /// **'Not now'**
  String get setupSkip;

  /// No description provided for @setupMic.
  ///
  /// In en, this message translates to:
  /// **'Microphone'**
  String get setupMic;

  /// No description provided for @setupMicBody.
  ///
  /// In en, this message translates to:
  /// **'Allow microphone access so the other people on this call can hear you. You can mute at any time.'**
  String get setupMicBody;

  /// No description provided for @setupVoiceBody.
  ///
  /// In en, this message translates to:
  /// **'NChat needs the microphone to record a voice message. You can listen to it or delete it before sending.'**
  String get setupVoiceBody;

  /// No description provided for @setupCameraBody.
  ///
  /// In en, this message translates to:
  /// **'Allow camera access to take a photo. You can review it before sending.'**
  String get setupCameraBody;

  /// No description provided for @setupVideoBody.
  ///
  /// In en, this message translates to:
  /// **'Use the camera to share video on this call. You can turn it off at any time.'**
  String get setupVideoBody;

  /// No description provided for @setupPreviewBody.
  ///
  /// In en, this message translates to:
  /// **'Check your camera and microphone on this device. This test doesn’t make a call or save a recording.'**
  String get setupPreviewBody;

  /// No description provided for @setupPhotoTitle.
  ///
  /// In en, this message translates to:
  /// **'Choose photos and videos'**
  String get setupPhotoTitle;

  /// No description provided for @setupPhotoBody.
  ///
  /// In en, this message translates to:
  /// **'Use your device’s picker to share only the items you choose. Your other photos stay private.'**
  String get setupPhotoBody;

  /// No description provided for @setupGallerySave.
  ///
  /// In en, this message translates to:
  /// **'Allow Nova to save the photos and videos you choose to your device’s gallery.'**
  String get setupGallerySave;

  /// No description provided for @setupPermissionSettings.
  ///
  /// In en, this message translates to:
  /// **'This permission is off. You can change it in device settings.'**
  String get setupPermissionSettings;

  /// No description provided for @setupRestoreLater.
  ///
  /// In en, this message translates to:
  /// **'To restore later, open Chat backup in NChat settings.'**
  String get setupRestoreLater;

  /// No description provided for @ncmExpired.
  ///
  /// In en, this message translates to:
  /// **'Media expired'**
  String get ncmExpired;

  /// No description provided for @ncmViewOnce.
  ///
  /// In en, this message translates to:
  /// **'View once'**
  String get ncmViewOnce;

  /// No description provided for @ncmViewed.
  ///
  /// In en, this message translates to:
  /// **'Opened'**
  String get ncmViewed;

  /// No description provided for @ncmPrivateCaption.
  ///
  /// In en, this message translates to:
  /// **'Captions aren’t available for view-once media.'**
  String get ncmPrivateCaption;

  /// No description provided for @ncmUnmute.
  ///
  /// In en, this message translates to:
  /// **'Unmute'**
  String get ncmUnmute;

  /// No description provided for @ncmTrim.
  ///
  /// In en, this message translates to:
  /// **'Trim video'**
  String get ncmTrim;

  /// No description provided for @ncmPreview.
  ///
  /// In en, this message translates to:
  /// **'Preview output'**
  String get ncmPreview;

  /// No description provided for @ncmStickers.
  ///
  /// In en, this message translates to:
  /// **'Stickers'**
  String get ncmStickers;

  /// No description provided for @ncmReorder.
  ///
  /// In en, this message translates to:
  /// **'Hold and drag to reorder'**
  String get ncmReorder;

  /// No description provided for @ncmPreviewFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn’t prepare a preview.'**
  String get ncmPreviewFailed;

  /// No description provided for @ncmEstimated.
  ///
  /// In en, this message translates to:
  /// **'Estimated size'**
  String get ncmEstimated;

  /// No description provided for @ncmOriginalFile.
  ///
  /// In en, this message translates to:
  /// **'Original file'**
  String get ncmOriginalFile;

  /// No description provided for @ncmResetEdits.
  ///
  /// In en, this message translates to:
  /// **'Sending original files removes your edits.'**
  String get ncmResetEdits;

  /// No description provided for @ncmFlip.
  ///
  /// In en, this message translates to:
  /// **'Flip horizontally'**
  String get ncmFlip;

  /// No description provided for @ncmRotate.
  ///
  /// In en, this message translates to:
  /// **'Rotate left'**
  String get ncmRotate;

  /// No description provided for @ncmFit.
  ///
  /// In en, this message translates to:
  /// **'Fit to screen'**
  String get ncmFit;

  /// No description provided for @ncmFill.
  ///
  /// In en, this message translates to:
  /// **'Fill screen'**
  String get ncmFill;

  /// No description provided for @ncmOriginalSize.
  ///
  /// In en, this message translates to:
  /// **'Original size'**
  String get ncmOriginalSize;

  /// No description provided for @ncmRequestResend.
  ///
  /// In en, this message translates to:
  /// **'Ask to resend'**
  String get ncmRequestResend;

  /// No description provided for @ncmResendRequested.
  ///
  /// In en, this message translates to:
  /// **'Resend request sent'**
  String get ncmResendRequested;

  /// No description provided for @ncmUnsafeFile.
  ///
  /// In en, this message translates to:
  /// **'For your safety, NChat can’t open this file type.'**
  String get ncmUnsafeFile;

  /// No description provided for @ncvUnplayed.
  ///
  /// In en, this message translates to:
  /// **'Not yet played'**
  String get ncvUnplayed;

  /// No description provided for @ncmOriginalPrivacy.
  ///
  /// In en, this message translates to:
  /// **'Original files keep their metadata, including any location details.'**
  String get ncmOriginalPrivacy;

  /// No description provided for @nbTitle.
  ///
  /// In en, this message translates to:
  /// **'Chat backup'**
  String get nbTitle;

  /// No description provided for @nbRestoreTitle.
  ///
  /// In en, this message translates to:
  /// **'Restore chat history'**
  String get nbRestoreTitle;

  /// No description provided for @nbAccount.
  ///
  /// In en, this message translates to:
  /// **'Google account'**
  String get nbAccount;

  /// No description provided for @nbConnect.
  ///
  /// In en, this message translates to:
  /// **'Connect Google account'**
  String get nbConnect;

  /// No description provided for @nbSwitch.
  ///
  /// In en, this message translates to:
  /// **'Switch account'**
  String get nbSwitch;

  /// No description provided for @nbDisconnect.
  ///
  /// In en, this message translates to:
  /// **'Disconnect'**
  String get nbDisconnect;

  /// No description provided for @nbDisconnectHint.
  ///
  /// In en, this message translates to:
  /// **'Stop backups and disconnect this device from Google Drive? This won’t sign you out of Nova or delete backups. Keep your recovery key.'**
  String get nbDisconnectHint;

  /// No description provided for @nbIntro.
  ///
  /// In en, this message translates to:
  /// **'Backups are optional. NChat can only access its own hidden folder in your Google Drive. Signing in here won’t change your Nova account.'**
  String get nbIntro;

  /// No description provided for @nbRestoreHint.
  ///
  /// In en, this message translates to:
  /// **'Use the same Google account and recovery key. Chats are restored first. You can keep using NChat while media downloads in the background. Newer data stays on this device.'**
  String get nbRestoreHint;

  /// No description provided for @nbNow.
  ///
  /// In en, this message translates to:
  /// **'Back up now'**
  String get nbNow;

  /// No description provided for @nbLast.
  ///
  /// In en, this message translates to:
  /// **'Last successful backup'**
  String get nbLast;

  /// No description provided for @nbEstimate.
  ///
  /// In en, this message translates to:
  /// **'Estimated backup size'**
  String get nbEstimate;

  /// No description provided for @nbAvailable.
  ///
  /// In en, this message translates to:
  /// **'Available in Google Drive'**
  String get nbAvailable;

  /// No description provided for @nbUnlimited.
  ///
  /// In en, this message translates to:
  /// **'No storage limit reported'**
  String get nbUnlimited;

  /// No description provided for @nbAutomatic.
  ///
  /// In en, this message translates to:
  /// **'Automatic backup'**
  String get nbAutomatic;

  /// No description provided for @nbFrequency.
  ///
  /// In en, this message translates to:
  /// **'Backup frequency'**
  String get nbFrequency;

  /// No description provided for @nbNever.
  ///
  /// In en, this message translates to:
  /// **'Never'**
  String get nbNever;

  /// No description provided for @nbManual.
  ///
  /// In en, this message translates to:
  /// **'Manual'**
  String get nbManual;

  /// No description provided for @nbDaily.
  ///
  /// In en, this message translates to:
  /// **'Daily'**
  String get nbDaily;

  /// No description provided for @nbWeekly.
  ///
  /// In en, this message translates to:
  /// **'Weekly'**
  String get nbWeekly;

  /// No description provided for @nbMonthly.
  ///
  /// In en, this message translates to:
  /// **'Monthly'**
  String get nbMonthly;

  /// No description provided for @nbSchedule.
  ///
  /// In en, this message translates to:
  /// **'When a backup is due, NChat starts it the next time the app is running and these conditions are met.'**
  String get nbSchedule;

  /// No description provided for @nbNetwork.
  ///
  /// In en, this message translates to:
  /// **'Backup network'**
  String get nbNetwork;

  /// No description provided for @nbMobile.
  ///
  /// In en, this message translates to:
  /// **'Wi-Fi and mobile data'**
  String get nbMobile;

  /// No description provided for @nbCharging.
  ///
  /// In en, this message translates to:
  /// **'Only while charging'**
  String get nbCharging;

  /// No description provided for @nbContent.
  ///
  /// In en, this message translates to:
  /// **'Backup contents'**
  String get nbContent;

  /// No description provided for @nbInclude.
  ///
  /// In en, this message translates to:
  /// **'Include media'**
  String get nbInclude;

  /// No description provided for @nbChats.
  ///
  /// In en, this message translates to:
  /// **'Chat history'**
  String get nbChats;

  /// No description provided for @nbPreferences.
  ///
  /// In en, this message translates to:
  /// **'Chat preferences'**
  String get nbPreferences;

  /// No description provided for @nbScope.
  ///
  /// In en, this message translates to:
  /// **'Only accessible chats and media saved on this device can be backed up. Each backup uploads only new or changed data. Files missing from every copy can’t be recovered.'**
  String get nbScope;

  /// No description provided for @nbEncryption.
  ///
  /// In en, this message translates to:
  /// **'Encrypted backup'**
  String get nbEncryption;

  /// No description provided for @nbProtected.
  ///
  /// In en, this message translates to:
  /// **'Chats, files and the backup index are encrypted before upload. Access requires your Nova account, Google account and recovery key.'**
  String get nbProtected;

  /// No description provided for @nbKey.
  ///
  /// In en, this message translates to:
  /// **'Recovery key'**
  String get nbKey;

  /// No description provided for @nbShow.
  ///
  /// In en, this message translates to:
  /// **'Show recovery key'**
  String get nbShow;

  /// No description provided for @nbKeyHint.
  ///
  /// In en, this message translates to:
  /// **'Save this key in a password manager. Don’t share it. NChat can’t replace it if you lose your device.'**
  String get nbKeyHint;

  /// No description provided for @nbSaved.
  ///
  /// In en, this message translates to:
  /// **'I saved the key'**
  String get nbSaved;

  /// No description provided for @nbUnlock.
  ///
  /// In en, this message translates to:
  /// **'Unlock backup'**
  String get nbUnlock;

  /// No description provided for @nbEnter.
  ///
  /// In en, this message translates to:
  /// **'Enter the recovery key saved when you first backed up to this Google account.'**
  String get nbEnter;

  /// No description provided for @nbInvalid.
  ///
  /// In en, this message translates to:
  /// **'This key couldn’t unlock the backup. Check the key and Google account.'**
  String get nbInvalid;

  /// No description provided for @nbManage.
  ///
  /// In en, this message translates to:
  /// **'Manage backups'**
  String get nbManage;

  /// No description provided for @nbHistory.
  ///
  /// In en, this message translates to:
  /// **'Backup history'**
  String get nbHistory;

  /// No description provided for @nbEmpty.
  ///
  /// In en, this message translates to:
  /// **'No backup found for this account.'**
  String get nbEmpty;

  /// No description provided for @nbRestore.
  ///
  /// In en, this message translates to:
  /// **'Restore backup'**
  String get nbRestore;

  /// No description provided for @nbSkip.
  ///
  /// In en, this message translates to:
  /// **'Skip restore'**
  String get nbSkip;

  /// No description provided for @nbLater.
  ///
  /// In en, this message translates to:
  /// **'Restore later'**
  String get nbLater;

  /// No description provided for @nbDate.
  ///
  /// In en, this message translates to:
  /// **'Backup date'**
  String get nbDate;

  /// No description provided for @nbSize.
  ///
  /// In en, this message translates to:
  /// **'Backup size'**
  String get nbSize;

  /// No description provided for @nbCount.
  ///
  /// In en, this message translates to:
  /// **'Conversations'**
  String get nbCount;

  /// No description provided for @nbMedia.
  ///
  /// In en, this message translates to:
  /// **'Media items'**
  String get nbMedia;

  /// No description provided for @nbRestoreSize.
  ///
  /// In en, this message translates to:
  /// **'Estimated download'**
  String get nbRestoreSize;

  /// No description provided for @nbDelete.
  ///
  /// In en, this message translates to:
  /// **'Delete backup'**
  String get nbDelete;

  /// No description provided for @nbDeleteHint.
  ///
  /// In en, this message translates to:
  /// **'Permanently delete this version from Google Drive? Files shared with other versions and data on this device will stay.'**
  String get nbDeleteHint;

  /// No description provided for @nbDeleteAll.
  ///
  /// In en, this message translates to:
  /// **'Delete all backups'**
  String get nbDeleteAll;

  /// No description provided for @nbDeleteAllHint.
  ///
  /// In en, this message translates to:
  /// **'Permanently delete all backups for this Nova account from this Google Drive? This can’t be undone. Local chats and media won’t be removed.'**
  String get nbDeleteAllHint;

  /// No description provided for @nbChecking.
  ///
  /// In en, this message translates to:
  /// **'Checking backups…'**
  String get nbChecking;

  /// No description provided for @nbSaving.
  ///
  /// In en, this message translates to:
  /// **'Encrypting and backing up…'**
  String get nbSaving;

  /// No description provided for @nbCheckingFiles.
  ///
  /// In en, this message translates to:
  /// **'Verifying backup…'**
  String get nbCheckingFiles;

  /// No description provided for @nbChatsRestoring.
  ///
  /// In en, this message translates to:
  /// **'Restoring chats…'**
  String get nbChatsRestoring;

  /// No description provided for @nbMediaRestoring.
  ///
  /// In en, this message translates to:
  /// **'Chats restored. Downloading media…'**
  String get nbMediaRestoring;

  /// No description provided for @nbRestored.
  ///
  /// In en, this message translates to:
  /// **'Restore complete'**
  String get nbRestored;

  /// No description provided for @nbDone.
  ///
  /// In en, this message translates to:
  /// **'Backup verified and saved'**
  String get nbDone;

  /// No description provided for @nbLimited.
  ///
  /// In en, this message translates to:
  /// **'Waiting for the selected network or charging conditions.'**
  String get nbLimited;

  /// No description provided for @nbQuota.
  ///
  /// In en, this message translates to:
  /// **'Not enough space in Google Drive. Free up storage or include fewer files.'**
  String get nbQuota;

  /// No description provided for @nbDeviceSpace.
  ///
  /// In en, this message translates to:
  /// **'Not enough free space on this device.'**
  String get nbDeviceSpace;

  /// No description provided for @nbAuth.
  ///
  /// In en, this message translates to:
  /// **'Google Drive access is unavailable. Reconnect your backup account to continue.'**
  String get nbAuth;

  /// No description provided for @nbNetworkError.
  ///
  /// In en, this message translates to:
  /// **'Couldn’t reach the service. Check your connection and try again.'**
  String get nbNetworkError;

  /// No description provided for @nbCorrupt.
  ///
  /// In en, this message translates to:
  /// **'Some backup data is missing, damaged or incompatible. Try another version.'**
  String get nbCorrupt;

  /// No description provided for @nbUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Google Drive backup isn’t supported on this device.'**
  String get nbUnavailable;

  /// No description provided for @nbMissing.
  ///
  /// In en, this message translates to:
  /// **'Some items are no longer available to this account and were skipped.'**
  String get nbMissing;

  /// No description provided for @nstoreBackupHint.
  ///
  /// In en, this message translates to:
  /// **'Optional · Google Drive'**
  String get nstoreBackupHint;

  /// No description provided for @nstoreOriginals.
  ///
  /// In en, this message translates to:
  /// **'Local media'**
  String get nstoreOriginals;

  /// No description provided for @nstoreOriginalsHint.
  ///
  /// In en, this message translates to:
  /// **'These originals are private to NChat. Clearing the cache won’t delete them. Shared files are counted once.'**
  String get nstoreOriginalsHint;

  /// No description provided for @nstoreFiles.
  ///
  /// In en, this message translates to:
  /// **'Other files'**
  String get nstoreFiles;

  /// No description provided for @nstoreMissing.
  ///
  /// In en, this message translates to:
  /// **'Not on this device'**
  String get nstoreMissing;

  /// No description provided for @nstoreBackupOk.
  ///
  /// In en, this message translates to:
  /// **'Backed up'**
  String get nstoreBackupOk;

  /// No description provided for @nstoreNoBackup.
  ///
  /// In en, this message translates to:
  /// **'Not backed up'**
  String get nstoreNoBackup;

  /// No description provided for @nstoreDeleteOriginals.
  ///
  /// In en, this message translates to:
  /// **'Delete local media'**
  String get nstoreDeleteOriginals;

  /// No description provided for @nstoreDeleteSelected.
  ///
  /// In en, this message translates to:
  /// **'Delete selected files'**
  String get nstoreDeleteSelected;

  /// No description provided for @nstoreDeleteNote.
  ///
  /// In en, this message translates to:
  /// **'This removes the selected originals from NChat on this device. Messages stay in the chat. Shared files take up space until their last copy is removed.'**
  String get nstoreDeleteNote;

  /// No description provided for @nstoreLoss.
  ///
  /// In en, this message translates to:
  /// **'Some files have no backup and can’t be downloaded from the server on this device. Deleting them may be permanent.'**
  String get nstoreLoss;

  /// No description provided for @nstoreUnknownCopy.
  ///
  /// In en, this message translates to:
  /// **'Some files have no backup. We couldn’t confirm a copy on the server. Deleting them may be permanent.'**
  String get nstoreUnknownCopy;

  /// No description provided for @nstoreTemporaryCopy.
  ///
  /// In en, this message translates to:
  /// **'Some files have no backup. The server keeps them only temporarily and downloads can expire.'**
  String get nstoreTemporaryCopy;

  /// No description provided for @nstoreRemoved.
  ///
  /// In en, this message translates to:
  /// **'Local media deleted'**
  String get nstoreRemoved;

  /// No description provided for @nstorePartial.
  ///
  /// In en, this message translates to:
  /// **'Some files changed or are still in use. Those files were kept.'**
  String get nstorePartial;

  /// No description provided for @nstoreDownloadAgain.
  ///
  /// In en, this message translates to:
  /// **'Download again'**
  String get nstoreDownloadAgain;

  /// No description provided for @nstoreRestoreMedia.
  ///
  /// In en, this message translates to:
  /// **'Restore from backup'**
  String get nstoreRestoreMedia;

  /// No description provided for @nstoreRecovered.
  ///
  /// In en, this message translates to:
  /// **'Media available on this device'**
  String get nstoreRecovered;

  /// No description provided for @nstoreRecoverFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn’t recover this file. Check your connection or try another recovery option.'**
  String get nstoreRecoverFailed;

  /// No description provided for @nsUsageResetFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn’t reset data usage. Your previous totals are still shown.'**
  String get nsUsageResetFailed;

  /// No description provided for @nsStorageLoadFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn’t check storage on this device.'**
  String get nsStorageLoadFailed;

  /// No description provided for @nsMediaChangeFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn’t update all files. Check the list and try again.'**
  String get nsMediaChangeFailed;

  /// No description provided for @nstoreNoOriginals.
  ///
  /// In en, this message translates to:
  /// **'No local media here yet.'**
  String get nstoreNoOriginals;

  /// No description provided for @nstoreNoMatches.
  ///
  /// In en, this message translates to:
  /// **'No files match this filter.'**
  String get nstoreNoMatches;

  /// No description provided for @nstoreSharedFile.
  ///
  /// In en, this message translates to:
  /// **'Shared file'**
  String get nstoreSharedFile;

  /// No description provided for @nstoreOriginalDuplicates.
  ///
  /// In en, this message translates to:
  /// **'Identical attachments may share one local file. Removing one message’s copy won’t erase the others.'**
  String get nstoreOriginalDuplicates;

  /// No description provided for @nstoreUploadQuality.
  ///
  /// In en, this message translates to:
  /// **'Media upload quality'**
  String get nstoreUploadQuality;

  /// No description provided for @nstoreImageQuality.
  ///
  /// In en, this message translates to:
  /// **'Photo upload quality'**
  String get nstoreImageQuality;

  /// No description provided for @nstoreMetadata.
  ///
  /// In en, this message translates to:
  /// **'Remove photo metadata'**
  String get nstoreMetadata;

  /// No description provided for @nstoreGalleryNote.
  ///
  /// In en, this message translates to:
  /// **'New photos and videos you receive will also appear outside NChat in your gallery.'**
  String get nstoreGalleryNote;

  /// No description provided for @nstoreGallery.
  ///
  /// In en, this message translates to:
  /// **'Save received media to gallery'**
  String get nstoreGallery;

  /// No description provided for @nxPreparing.
  ///
  /// In en, this message translates to:
  /// **'Preparing'**
  String get nxPreparing;

  /// No description provided for @nxCompressing.
  ///
  /// In en, this message translates to:
  /// **'Compressing'**
  String get nxCompressing;

  /// No description provided for @nxEncrypting.
  ///
  /// In en, this message translates to:
  /// **'Encrypting'**
  String get nxEncrypting;

  /// No description provided for @nxServer.
  ///
  /// In en, this message translates to:
  /// **'Temporary storage · Server'**
  String get nxServer;

  /// No description provided for @nxCapacity.
  ///
  /// In en, this message translates to:
  /// **'Disk capacity'**
  String get nxCapacity;

  /// No description provided for @nxSpace.
  ///
  /// In en, this message translates to:
  /// **'Free space'**
  String get nxSpace;

  /// No description provided for @nxReserved.
  ///
  /// In en, this message translates to:
  /// **'Reserved for transfers'**
  String get nxReserved;

  /// No description provided for @nxQuota.
  ///
  /// In en, this message translates to:
  /// **'Media quota'**
  String get nxQuota;

  /// No description provided for @nxActive.
  ///
  /// In en, this message translates to:
  /// **'Active transfers'**
  String get nxActive;

  /// No description provided for @nxWaiting.
  ///
  /// In en, this message translates to:
  /// **'Awaiting device confirmation'**
  String get nxWaiting;

  /// No description provided for @nxUp.
  ///
  /// In en, this message translates to:
  /// **'Uploaded since restart'**
  String get nxUp;

  /// No description provided for @nxDown.
  ///
  /// In en, this message translates to:
  /// **'Downloaded since restart'**
  String get nxDown;

  /// No description provided for @nxSweep.
  ///
  /// In en, this message translates to:
  /// **'Cleanup errors'**
  String get nxSweep;

  /// No description provided for @nxStored.
  ///
  /// In en, this message translates to:
  /// **'Stored ciphertext'**
  String get nxStored;

  /// No description provided for @nxQueued.
  ///
  /// In en, this message translates to:
  /// **'Queued'**
  String get nxQueued;

  /// No description provided for @nxUploading.
  ///
  /// In en, this message translates to:
  /// **'Sending'**
  String get nxUploading;

  /// No description provided for @nxSent.
  ///
  /// In en, this message translates to:
  /// **'Sent'**
  String get nxSent;

  /// No description provided for @nxDownloading.
  ///
  /// In en, this message translates to:
  /// **'Downloading'**
  String get nxDownloading;

  /// No description provided for @nxDelivered.
  ///
  /// In en, this message translates to:
  /// **'Received on device'**
  String get nxDelivered;

  /// No description provided for @nxRead.
  ///
  /// In en, this message translates to:
  /// **'Read'**
  String get nxRead;

  /// No description provided for @nxPaused.
  ///
  /// In en, this message translates to:
  /// **'Paused'**
  String get nxPaused;

  /// No description provided for @nxFailed.
  ///
  /// In en, this message translates to:
  /// **'Transfer failed'**
  String get nxFailed;

  /// No description provided for @nxCancelled.
  ///
  /// In en, this message translates to:
  /// **'Cancelled'**
  String get nxCancelled;

  /// No description provided for @nxWaitingKeys.
  ///
  /// In en, this message translates to:
  /// **'Waiting for recipients to set up encrypted media'**
  String get nxWaitingKeys;

  /// No description provided for @nxDiskBusy.
  ///
  /// In en, this message translates to:
  /// **'Storage is full. Try again later.'**
  String get nxDiskBusy;

  /// No description provided for @nxCorrupt.
  ///
  /// In en, this message translates to:
  /// **'File could not be verified.'**
  String get nxCorrupt;

  /// No description provided for @nxPending.
  ///
  /// In en, this message translates to:
  /// **'Added to the send queue'**
  String get nxPending;

  /// No description provided for @nxResend.
  ///
  /// In en, this message translates to:
  /// **'Resend requested'**
  String get nxResend;

  /// No description provided for @nxResendBody.
  ///
  /// In en, this message translates to:
  /// **'A participant asked for this attachment again. Resending sends a new message to the current conversation.'**
  String get nxResendBody;

  /// No description provided for @nxResendNow.
  ///
  /// In en, this message translates to:
  /// **'Resend attachment'**
  String get nxResendNow;

  /// No description provided for @nxAttention.
  ///
  /// In en, this message translates to:
  /// **'Media needs attention'**
  String get nxAttention;

  /// No description provided for @nxRetry.
  ///
  /// In en, this message translates to:
  /// **'Try sending again'**
  String get nxRetry;

  /// No description provided for @musicLocalLibrary.
  ///
  /// In en, this message translates to:
  /// **'Your library'**
  String get musicLocalLibrary;

  /// No description provided for @musicAudioLibrary.
  ///
  /// In en, this message translates to:
  /// **'Audio library'**
  String get musicAudioLibrary;

  /// No description provided for @musicAudioSearch.
  ///
  /// In en, this message translates to:
  /// **'Search your audio'**
  String get musicAudioSearch;

  /// No description provided for @musicAudioEmpty.
  ///
  /// In en, this message translates to:
  /// **'Add audio from this device or a direct link. Tap a song to play it in Nova, even with the screen off.'**
  String get musicAudioEmpty;

  /// No description provided for @musicAudioNoMatches.
  ///
  /// In en, this message translates to:
  /// **'No songs match your search. Try another title or artist.'**
  String get musicAudioNoMatches;

  /// No description provided for @musicDeviceAudio.
  ///
  /// In en, this message translates to:
  /// **'On this device'**
  String get musicDeviceAudio;

  /// No description provided for @musicDirectAudio.
  ///
  /// In en, this message translates to:
  /// **'Audio stream'**
  String get musicDirectAudio;

  /// No description provided for @musicPickAudio.
  ///
  /// In en, this message translates to:
  /// **'Add files'**
  String get musicPickAudio;

  /// No description provided for @musicAddStream.
  ///
  /// In en, this message translates to:
  /// **'Add audio link'**
  String get musicAddStream;

  /// No description provided for @musicStreamUrl.
  ///
  /// In en, this message translates to:
  /// **'Direct HTTPS audio link'**
  String get musicStreamUrl;

  /// No description provided for @musicStreamHint.
  ///
  /// In en, this message translates to:
  /// **'Use a direct link to audio you have permission to play, such as an MP3 or FLAC file. Web pages and signed links aren’t supported.'**
  String get musicStreamHint;

  /// No description provided for @musicStreamInvalid.
  ///
  /// In en, this message translates to:
  /// **'Enter a direct HTTPS audio file link without sign-in details, query parameters or a fragment.'**
  String get musicStreamInvalid;

  /// No description provided for @musicPickFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn’t open those files. Choose audio you can access on this device.'**
  String get musicPickFailed;

  /// No description provided for @musicForgetAudio.
  ///
  /// In en, this message translates to:
  /// **'Remove from library'**
  String get musicForgetAudio;

  /// No description provided for @musicForgetHint.
  ///
  /// In en, this message translates to:
  /// **'The original file, favorites, playlists and queue won’t change.'**
  String get musicForgetHint;

  /// No description provided for @musicAudioNetwork.
  ///
  /// In en, this message translates to:
  /// **'No connection to the audio source. Check your network and retry.'**
  String get musicAudioNetwork;

  /// No description provided for @musicAudioExpired.
  ///
  /// In en, this message translates to:
  /// **'This link has expired. Add a new link in your audio library.'**
  String get musicAudioExpired;

  /// No description provided for @musicAudioPermission.
  ///
  /// In en, this message translates to:
  /// **'Nova can’t access this file. Choose it again in your audio library.'**
  String get musicAudioPermission;

  /// No description provided for @musicAudioUnsupported.
  ///
  /// In en, this message translates to:
  /// **'Nova can’t play this format. Try a different audio file.'**
  String get musicAudioUnsupported;

  /// No description provided for @musicAudioUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Couldn’t open this audio. Check the file or link and retry.'**
  String get musicAudioUnavailable;

  /// No description provided for @musicFindLyrics.
  ///
  /// In en, this message translates to:
  /// **'Find lyrics'**
  String get musicFindLyrics;

  /// No description provided for @musicLyricsPrivacy.
  ///
  /// In en, this message translates to:
  /// **'Searching sends song details, including the title and artist, to LRCLIB. The audio stays private.'**
  String get musicLyricsPrivacy;

  /// No description provided for @musicNativeSources.
  ///
  /// In en, this message translates to:
  /// **'Nova plays your files and direct audio links in the background. Equalizer and Spatial Audio apply to supported audio in Nova, not to other apps.'**
  String get musicNativeSources;

  /// No description provided for @musicAddLocalTracks.
  ///
  /// In en, this message translates to:
  /// **'Add songs from your library.'**
  String get musicAddLocalTracks;

  /// No description provided for @musicPopularArtists.
  ///
  /// In en, this message translates to:
  /// **'Favorite artists'**
  String get musicPopularArtists;

  /// No description provided for @musicRecentPlays.
  ///
  /// In en, this message translates to:
  /// **'Recently played'**
  String get musicRecentPlays;

  /// No description provided for @musicMoveSong.
  ///
  /// In en, this message translates to:
  /// **'Move song'**
  String get musicMoveSong;

  /// No description provided for @musicMoveUp.
  ///
  /// In en, this message translates to:
  /// **'Move up'**
  String get musicMoveUp;

  /// No description provided for @musicMoveDown.
  ///
  /// In en, this message translates to:
  /// **'Move down'**
  String get musicMoveDown;

  /// No description provided for @musicFindForPlaylist.
  ///
  /// In en, this message translates to:
  /// **'Search for songs to add to your playlist.'**
  String get musicFindForPlaylist;

  /// No description provided for @spPostsHeader.
  ///
  /// In en, this message translates to:
  /// **'Posts'**
  String get spPostsHeader;

  /// No description provided for @spFirstPostHint.
  ///
  /// In en, this message translates to:
  /// **'Share a thought, photo or favorite title. You choose who can see each post.'**
  String get spFirstPostHint;

  /// No description provided for @spPublishPost.
  ///
  /// In en, this message translates to:
  /// **'Post'**
  String get spPublishPost;

  /// No description provided for @spLoadFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn’t load this section. Try again.'**
  String get spLoadFailed;

  /// No description provided for @spRelationshipFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn’t check friendship status.'**
  String get spRelationshipFailed;

  /// No description provided for @spActionsUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Profile actions unavailable'**
  String get spActionsUnavailable;

  /// No description provided for @ncCopyIdFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn’t copy the ID.'**
  String get ncCopyIdFailed;

  /// No description provided for @ncDevicesSessions.
  ///
  /// In en, this message translates to:
  /// **'Devices & sessions'**
  String get ncDevicesSessions;

  /// No description provided for @ncProfileLinks.
  ///
  /// In en, this message translates to:
  /// **'Profile links'**
  String get ncProfileLinks;

  /// No description provided for @ncStandingFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn’t check your account standing.'**
  String get ncStandingFailed;

  /// No description provided for @nstoreUsedLabel.
  ///
  /// In en, this message translates to:
  /// **'used'**
  String get nstoreUsedLabel;

  /// No description provided for @nstoreRemovableLabel.
  ///
  /// In en, this message translates to:
  /// **'Can be cleared'**
  String get nstoreRemovableLabel;

  /// No description provided for @nstoreAvailableLabel.
  ///
  /// In en, this message translates to:
  /// **'Free on device'**
  String get nstoreAvailableLabel;

  /// No description provided for @reqFeedLoading.
  ///
  /// In en, this message translates to:
  /// **'Loading requests'**
  String get reqFeedLoading;

  /// No description provided for @reqFeedDenied.
  ///
  /// In en, this message translates to:
  /// **'This account can’t view requests.'**
  String get reqFeedDenied;

  /// No description provided for @reqFeedTimeout.
  ///
  /// In en, this message translates to:
  /// **'Requests took too long to load.'**
  String get reqFeedTimeout;

  /// No description provided for @reqPageFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn’t load more requests.'**
  String get reqPageFailed;

  /// No description provided for @reqFeedFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn’t load requests. Check your connection.'**
  String get reqFeedFailed;

  /// No description provided for @reqPageEmpty.
  ///
  /// In en, this message translates to:
  /// **'No matches on this page.'**
  String get reqPageEmpty;

  /// No description provided for @reqClearAllFilters.
  ///
  /// In en, this message translates to:
  /// **'Clear filters'**
  String get reqClearAllFilters;

  /// No description provided for @reqNoReviews.
  ///
  /// In en, this message translates to:
  /// **'No requests to review.'**
  String get reqNoReviews;

  /// No description provided for @musicAddTracks.
  ///
  /// In en, this message translates to:
  /// **'Add songs'**
  String get musicAddTracks;

  /// No description provided for @musicEmptyPlaylist.
  ///
  /// In en, this message translates to:
  /// **'No songs in this playlist yet.'**
  String get musicEmptyPlaylist;

  /// No description provided for @musicSlowDown.
  ///
  /// In en, this message translates to:
  /// **'Too many requests. Wait a moment and try again.'**
  String get musicSlowDown;

  /// No description provided for @musicLoadTimedOut.
  ///
  /// In en, this message translates to:
  /// **'Music took too long to load. Try again.'**
  String get musicLoadTimedOut;

  /// No description provided for @musicNoProviderKey.
  ///
  /// In en, this message translates to:
  /// **'YouTube is not available in this version of Nova.'**
  String get musicNoProviderKey;

  /// No description provided for @musicProviderDisabled.
  ///
  /// In en, this message translates to:
  /// **'YouTube access is currently turned off for Nova.'**
  String get musicProviderDisabled;

  /// No description provided for @musicUnverifiedInstall.
  ///
  /// In en, this message translates to:
  /// **'Nova couldn’t verify this installation. Reopen the app and try again.'**
  String get musicUnverifiedInstall;

  /// No description provided for @musicCheckForUpdate.
  ///
  /// In en, this message translates to:
  /// **'YouTube couldn’t verify Nova. Check for an app update.'**
  String get musicCheckForUpdate;

  /// No description provided for @musicAccessDenied.
  ///
  /// In en, this message translates to:
  /// **'YouTube hasn’t allowed access to this content.'**
  String get musicAccessDenied;

  /// No description provided for @musicTryLater.
  ///
  /// In en, this message translates to:
  /// **'YouTube is busy. Wait a moment and try again.'**
  String get musicTryLater;

  /// No description provided for @musicContentUnavailable.
  ///
  /// In en, this message translates to:
  /// **'YouTube content couldn’t load. Try again later.'**
  String get musicContentUnavailable;

  /// No description provided for @musicLateNight.
  ///
  /// In en, this message translates to:
  /// **'Late night'**
  String get musicLateNight;

  /// No description provided for @musicFindContent.
  ///
  /// In en, this message translates to:
  /// **'Songs, artists or playlists'**
  String get musicFindContent;

  /// No description provided for @musicPreferencesTitle.
  ///
  /// In en, this message translates to:
  /// **'Music settings'**
  String get musicPreferencesTitle;

  /// No description provided for @musicMadeForYou.
  ///
  /// In en, this message translates to:
  /// **'Made for you'**
  String get musicMadeForYou;

  /// No description provided for @musicFeaturedCollections.
  ///
  /// In en, this message translates to:
  /// **'Featured playlists'**
  String get musicFeaturedCollections;

  /// No description provided for @musicSpeedDial.
  ///
  /// In en, this message translates to:
  /// **'Speed dial'**
  String get musicSpeedDial;

  /// No description provided for @musicRecommendedTracks.
  ///
  /// In en, this message translates to:
  /// **'Recommended tracks'**
  String get musicRecommendedTracks;

  /// No description provided for @musicRemoveHistoryHint.
  ///
  /// In en, this message translates to:
  /// **'This clears history and play counts, not favorites or playlists.'**
  String get musicRemoveHistoryHint;

  /// No description provided for @musicHistoryRemoved.
  ///
  /// In en, this message translates to:
  /// **'Listening history cleared.'**
  String get musicHistoryRemoved;

  /// No description provided for @musicYoutubeVideo.
  ///
  /// In en, this message translates to:
  /// **'YouTube video'**
  String get musicYoutubeVideo;

  /// No description provided for @ncLinkedHeading.
  ///
  /// In en, this message translates to:
  /// **'Linked accounts'**
  String get ncLinkedHeading;

  /// No description provided for @musicSongCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 song} other{{count} songs}}'**
  String musicSongCount(int count);

  /// No description provided for @musicHoursShort.
  ///
  /// In en, this message translates to:
  /// **'{count}h'**
  String musicHoursShort(int count);

  /// No description provided for @musicMinutesShort.
  ///
  /// In en, this message translates to:
  /// **'{count}m'**
  String musicMinutesShort(int count);

  /// No description provided for @roomDraftReadFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn’t open the saved draft. Reopen this chat to try again.'**
  String get roomDraftReadFailed;

  /// No description provided for @roomCameraUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Couldn’t open the camera. Check camera access or choose a photo from your gallery.'**
  String get roomCameraUnavailable;

  /// No description provided for @roomDraftFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn’t save your draft. Check available storage.'**
  String get roomDraftFailed;

  /// No description provided for @ncChannelFollow.
  ///
  /// In en, this message translates to:
  /// **'Follow on this device'**
  String get ncChannelFollow;

  /// No description provided for @ncChannelFollowing.
  ///
  /// In en, this message translates to:
  /// **'Following on this device'**
  String get ncChannelFollowing;

  /// No description provided for @ncChannelUnfollowed.
  ///
  /// In en, this message translates to:
  /// **'No longer following on this device'**
  String get ncChannelUnfollowed;

  /// No description provided for @directRemind.
  ///
  /// In en, this message translates to:
  /// **'Remind me in 15 minutes'**
  String get directRemind;

  /// No description provided for @directReminderSaved.
  ///
  /// In en, this message translates to:
  /// **'Callback reminder saved'**
  String get directReminderSaved;

  /// No description provided for @musicOpenYouTubeMusic.
  ///
  /// In en, this message translates to:
  /// **'Open YouTube Music'**
  String get musicOpenYouTubeMusic;

  /// No description provided for @novaQuestEarnedOne.
  ///
  /// In en, this message translates to:
  /// **'You earned 1 Orb'**
  String get novaQuestEarnedOne;

  /// No description provided for @navLibraryCompact.
  ///
  /// In en, this message translates to:
  /// **'Library'**
  String get navLibraryCompact;

  /// No description provided for @novaQuestOneOrb.
  ///
  /// In en, this message translates to:
  /// **'1 Orb'**
  String get novaQuestOneOrb;

  /// No description provided for @directPreparing.
  ///
  /// In en, this message translates to:
  /// **'Preparing call…'**
  String get directPreparing;

  /// No description provided for @directSwitchVideo.
  ///
  /// In en, this message translates to:
  /// **'End this call and start a video call?'**
  String get directSwitchVideo;

  /// No description provided for @directSwitchRoom.
  ///
  /// In en, this message translates to:
  /// **'End this call and choose a group to invite?'**
  String get directSwitchRoom;

  /// No description provided for @grAllowMic.
  ///
  /// In en, this message translates to:
  /// **'Allow microphone'**
  String get grAllowMic;

  /// No description provided for @grMicRestricted.
  ///
  /// In en, this message translates to:
  /// **'Muted by host'**
  String get grMicRestricted;

  /// No description provided for @grStage.
  ///
  /// In en, this message translates to:
  /// **'Stage mode'**
  String get grStage;

  /// No description provided for @grStageHint.
  ///
  /// In en, this message translates to:
  /// **'Only hosts and approved speakers can turn on microphones.'**
  String get grStageHint;

  /// No description provided for @grApplause.
  ///
  /// In en, this message translates to:
  /// **'Applause'**
  String get grApplause;

  /// No description provided for @chHistoryRemove.
  ///
  /// In en, this message translates to:
  /// **'Remove from this device?'**
  String get chHistoryRemove;

  /// No description provided for @chHistoryRemoveBody.
  ///
  /// In en, this message translates to:
  /// **'These calls will no longer appear in call history on this device. Chat messages and other devices are not affected.'**
  String get chHistoryRemoveBody;

  /// No description provided for @nvpMinimize.
  ///
  /// In en, this message translates to:
  /// **'Minimize'**
  String get nvpMinimize;

  /// No description provided for @nvpPreviousEpisode.
  ///
  /// In en, this message translates to:
  /// **'Previous episode'**
  String get nvpPreviousEpisode;

  /// No description provided for @nvpNextEpisode.
  ///
  /// In en, this message translates to:
  /// **'Next episode'**
  String get nvpNextEpisode;

  /// No description provided for @nvpRewind.
  ///
  /// In en, this message translates to:
  /// **'Rewind {seconds}s'**
  String nvpRewind(int seconds);

  /// No description provided for @nvpForward.
  ///
  /// In en, this message translates to:
  /// **'Forward {seconds}s'**
  String nvpForward(int seconds);

  /// No description provided for @clanInviteRestricted.
  ///
  /// In en, this message translates to:
  /// **'This person isn’t accepting clan invitations from you.'**
  String get clanInviteRestricted;

  /// No description provided for @novaRankScoring.
  ///
  /// In en, this message translates to:
  /// **'How scores work'**
  String get novaRankScoring;

  /// No description provided for @novaRankTies.
  ///
  /// In en, this message translates to:
  /// **'Ties are ordered by ID. Periods reset at midnight UTC.'**
  String get novaRankTies;

  /// No description provided for @novaRankUpdated.
  ///
  /// In en, this message translates to:
  /// **'Updated {time}'**
  String novaRankUpdated(String time);

  /// No description provided for @novaQuestPartial.
  ///
  /// In en, this message translates to:
  /// **'Missions not claimed: {count}. Check your history before trying again.'**
  String novaQuestPartial(String count);

  /// No description provided for @roomTyping.
  ///
  /// In en, this message translates to:
  /// **'{names} typing…'**
  String roomTyping(String names);

  /// No description provided for @musicAudioSources.
  ///
  /// In en, this message translates to:
  /// **'The official YouTube Music app controls playback. In-app and background playback depend on what YouTube Music allows for your account. Nova doesn’t extract audio.'**
  String get musicAudioSources;

  /// No description provided for @directAnswerAudio.
  ///
  /// In en, this message translates to:
  /// **'Answer without camera'**
  String get directAnswerAudio;

  /// No description provided for @directSilence.
  ///
  /// In en, this message translates to:
  /// **'Silence ringtone'**
  String get directSilence;

  /// No description provided for @directSilenced.
  ///
  /// In en, this message translates to:
  /// **'Ringtone silenced'**
  String get directSilenced;

  /// No description provided for @directMirror.
  ///
  /// In en, this message translates to:
  /// **'Mirror preview'**
  String get directMirror;

  /// No description provided for @grRaiseHand.
  ///
  /// In en, this message translates to:
  /// **'Raise hand'**
  String get grRaiseHand;

  /// No description provided for @grLowerHand.
  ///
  /// In en, this message translates to:
  /// **'Lower hand'**
  String get grLowerHand;

  /// No description provided for @grHandRaised.
  ///
  /// In en, this message translates to:
  /// **'Hand raised'**
  String get grHandRaised;

  /// No description provided for @grHoldToTalk.
  ///
  /// In en, this message translates to:
  /// **'Hold to talk'**
  String get grHoldToTalk;

  /// No description provided for @grHost.
  ///
  /// In en, this message translates to:
  /// **'Host'**
  String get grHost;

  /// No description provided for @grCoHost.
  ///
  /// In en, this message translates to:
  /// **'Co-host'**
  String get grCoHost;

  /// No description provided for @grMakeCoHost.
  ///
  /// In en, this message translates to:
  /// **'Make co-host'**
  String get grMakeCoHost;

  /// No description provided for @grRemoveCoHost.
  ///
  /// In en, this message translates to:
  /// **'Remove co-host role'**
  String get grRemoveCoHost;

  /// No description provided for @grSpotlight.
  ///
  /// In en, this message translates to:
  /// **'Spotlight for everyone'**
  String get grSpotlight;

  /// No description provided for @grStopSpotlight.
  ///
  /// In en, this message translates to:
  /// **'Stop spotlight'**
  String get grStopSpotlight;

  /// No description provided for @grParticipants.
  ///
  /// In en, this message translates to:
  /// **'Participants'**
  String get grParticipants;

  /// No description provided for @nsPreviewLimit.
  ///
  /// In en, this message translates to:
  /// **'Allow previews across chats'**
  String get nsPreviewLimit;

  /// No description provided for @nsPreviewDefault.
  ///
  /// In en, this message translates to:
  /// **'Preview by default in new chats'**
  String get nsPreviewDefault;

  /// No description provided for @nsPreviewExplanation.
  ///
  /// In en, this message translates to:
  /// **'Turning off previews across chats overrides individual chat settings.'**
  String get nsPreviewExplanation;

  /// No description provided for @nsTwoFactor.
  ///
  /// In en, this message translates to:
  /// **'Two-step verification'**
  String get nsTwoFactor;

  /// No description provided for @nsAuthenticator.
  ///
  /// In en, this message translates to:
  /// **'Authenticator app'**
  String get nsAuthenticator;

  /// No description provided for @nsAuthenticatorCode.
  ///
  /// In en, this message translates to:
  /// **'Authenticator code'**
  String get nsAuthenticatorCode;

  /// No description provided for @nsAuthenticatorScan.
  ///
  /// In en, this message translates to:
  /// **'Scan this QR code with your authenticator, then enter the code it shows. Keep your setup key private.'**
  String get nsAuthenticatorScan;

  /// No description provided for @nsAuthenticatorKey.
  ///
  /// In en, this message translates to:
  /// **'Show setup key'**
  String get nsAuthenticatorKey;

  /// No description provided for @nsAuthenticatorQr.
  ///
  /// In en, this message translates to:
  /// **'Show QR code'**
  String get nsAuthenticatorQr;

  /// No description provided for @nsAuthenticatorInvalid.
  ///
  /// In en, this message translates to:
  /// **'Invalid or expired code. Enter the current code.'**
  String get nsAuthenticatorInvalid;

  /// No description provided for @nsAuthenticatorUnavailable.
  ///
  /// In en, this message translates to:
  /// **'This verification method is unavailable. Use a supported device or contact support.'**
  String get nsAuthenticatorUnavailable;

  /// No description provided for @nsAuthenticatorAdd.
  ///
  /// In en, this message translates to:
  /// **'Add an authenticator app'**
  String get nsAuthenticatorAdd;

  /// No description provided for @nsAuthenticatorConfirm.
  ///
  /// In en, this message translates to:
  /// **'You will need your password and an authenticator code to sign in on another device. Keep access to the authenticator when you change phones.'**
  String get nsAuthenticatorConfirm;

  /// No description provided for @nsAuthenticatorRemove.
  ///
  /// In en, this message translates to:
  /// **'Remove this authenticator? It will no longer protect new sign-ins.'**
  String get nsAuthenticatorRemove;

  /// No description provided for @nsAuthenticatorEnabled.
  ///
  /// In en, this message translates to:
  /// **'Authenticator added'**
  String get nsAuthenticatorEnabled;

  /// No description provided for @nsAuthenticatorRemoved.
  ///
  /// In en, this message translates to:
  /// **'Authenticator removed'**
  String get nsAuthenticatorRemoved;

  /// No description provided for @nsAuthenticatorCancelled.
  ///
  /// In en, this message translates to:
  /// **'Verification cancelled'**
  String get nsAuthenticatorCancelled;

  /// No description provided for @nvReleaseAlerts.
  ///
  /// In en, this message translates to:
  /// **'New episodes and chapters'**
  String get nvReleaseAlerts;

  /// No description provided for @nvRelease.
  ///
  /// In en, this message translates to:
  /// **'New release'**
  String get nvRelease;

  /// No description provided for @nvSearch.
  ///
  /// In en, this message translates to:
  /// **'Find movies, anime and comics'**
  String get nvSearch;

  /// No description provided for @nvSeries.
  ///
  /// In en, this message translates to:
  /// **'Series'**
  String get nvSeries;

  /// No description provided for @nvComics.
  ///
  /// In en, this message translates to:
  /// **'Manga'**
  String get nvComics;

  /// No description provided for @nvWebcomics.
  ///
  /// In en, this message translates to:
  /// **'Comics'**
  String get nvWebcomics;

  /// No description provided for @nvAiring.
  ///
  /// In en, this message translates to:
  /// **'Schedule'**
  String get nvAiring;

  /// No description provided for @nvAdmin.
  ///
  /// In en, this message translates to:
  /// **'Catalog admin'**
  String get nvAdmin;

  /// No description provided for @cbDiscover.
  ///
  /// In en, this message translates to:
  /// **'Explore'**
  String get cbDiscover;

  /// No description provided for @cbMovies.
  ///
  /// In en, this message translates to:
  /// **'Movies'**
  String get cbMovies;

  /// No description provided for @cbSeries.
  ///
  /// In en, this message translates to:
  /// **'Series'**
  String get cbSeries;

  /// No description provided for @cbAnime.
  ///
  /// In en, this message translates to:
  /// **'Anime'**
  String get cbAnime;

  /// No description provided for @cbDonghua.
  ///
  /// In en, this message translates to:
  /// **'Donghua'**
  String get cbDonghua;

  /// No description provided for @cbManga.
  ///
  /// In en, this message translates to:
  /// **'Manga'**
  String get cbManga;

  /// No description provided for @cbManhwa.
  ///
  /// In en, this message translates to:
  /// **'Manhwa'**
  String get cbManhwa;

  /// No description provided for @cbManhua.
  ///
  /// In en, this message translates to:
  /// **'Manhua'**
  String get cbManhua;

  /// No description provided for @cbComics.
  ///
  /// In en, this message translates to:
  /// **'Comics'**
  String get cbComics;

  /// No description provided for @cbNovels.
  ///
  /// In en, this message translates to:
  /// **'Novels'**
  String get cbNovels;

  /// No description provided for @cbActors.
  ///
  /// In en, this message translates to:
  /// **'Actors'**
  String get cbActors;

  /// No description provided for @cbCharacters.
  ///
  /// In en, this message translates to:
  /// **'Characters'**
  String get cbCharacters;

  /// No description provided for @cbStudios.
  ///
  /// In en, this message translates to:
  /// **'Studios'**
  String get cbStudios;

  /// No description provided for @cbAuthors.
  ///
  /// In en, this message translates to:
  /// **'Authors'**
  String get cbAuthors;

  /// No description provided for @cbArtists.
  ///
  /// In en, this message translates to:
  /// **'Artists'**
  String get cbArtists;

  /// No description provided for @cbCountry.
  ///
  /// In en, this message translates to:
  /// **'Country'**
  String get cbCountry;

  /// No description provided for @cbGenres.
  ///
  /// In en, this message translates to:
  /// **'Genres'**
  String get cbGenres;

  /// No description provided for @cbLanguage.
  ///
  /// In en, this message translates to:
  /// **'Language'**
  String get cbLanguage;

  /// No description provided for @cbFormat.
  ///
  /// In en, this message translates to:
  /// **'Format'**
  String get cbFormat;

  /// No description provided for @cbSeason.
  ///
  /// In en, this message translates to:
  /// **'Season'**
  String get cbSeason;

  /// No description provided for @cbYear.
  ///
  /// In en, this message translates to:
  /// **'Release year'**
  String get cbYear;

  /// No description provided for @cbStatus.
  ///
  /// In en, this message translates to:
  /// **'Status'**
  String get cbStatus;

  /// No description provided for @cbSub.
  ///
  /// In en, this message translates to:
  /// **'Indonesian subtitles'**
  String get cbSub;

  /// No description provided for @cbAll.
  ///
  /// In en, this message translates to:
  /// **'All'**
  String get cbAll;

  /// No description provided for @cbToday.
  ///
  /// In en, this message translates to:
  /// **'Trending today'**
  String get cbToday;

  /// No description provided for @cbWeekly.
  ///
  /// In en, this message translates to:
  /// **'Trending this week'**
  String get cbWeekly;

  /// No description provided for @cbLatestChapters.
  ///
  /// In en, this message translates to:
  /// **'Latest chapters'**
  String get cbLatestChapters;

  /// No description provided for @cbLatest.
  ///
  /// In en, this message translates to:
  /// **'New releases'**
  String get cbLatest;

  /// No description provided for @cbAdded.
  ///
  /// In en, this message translates to:
  /// **'Recently added'**
  String get cbAdded;

  /// No description provided for @cbTop.
  ///
  /// In en, this message translates to:
  /// **'Top rated'**
  String get cbTop;

  /// No description provided for @cbUpcoming.
  ///
  /// In en, this message translates to:
  /// **'Upcoming'**
  String get cbUpcoming;

  /// No description provided for @cbPlaying.
  ///
  /// In en, this message translates to:
  /// **'Now playing'**
  String get cbPlaying;

  /// No description provided for @cbOngoing.
  ///
  /// In en, this message translates to:
  /// **'Ongoing'**
  String get cbOngoing;

  /// No description provided for @cbCompleted.
  ///
  /// In en, this message translates to:
  /// **'Completed'**
  String get cbCompleted;

  /// No description provided for @cbSeasonal.
  ///
  /// In en, this message translates to:
  /// **'This season'**
  String get cbSeasonal;

  /// No description provided for @cbSchedule.
  ///
  /// In en, this message translates to:
  /// **'Weekly calendar'**
  String get cbSchedule;

  /// No description provided for @cbRecommended.
  ///
  /// In en, this message translates to:
  /// **'For you'**
  String get cbRecommended;

  /// No description provided for @cbAlphabetical.
  ///
  /// In en, this message translates to:
  /// **'Title A–Z'**
  String get cbAlphabetical;

  /// No description provided for @cbPopular.
  ///
  /// In en, this message translates to:
  /// **'Popular'**
  String get cbPopular;

  /// No description provided for @cbChapter.
  ///
  /// In en, this message translates to:
  /// **'Chapter {number}'**
  String cbChapter(int number);

  /// No description provided for @cbEpisode.
  ///
  /// In en, this message translates to:
  /// **'Episode {number}'**
  String cbEpisode(int number);

  /// No description provided for @cbChapters.
  ///
  /// In en, this message translates to:
  /// **'Chapters'**
  String get cbChapters;

  /// No description provided for @cbEpisodes.
  ///
  /// In en, this message translates to:
  /// **'Episodes'**
  String get cbEpisodes;

  /// No description provided for @cbLinkError.
  ///
  /// In en, this message translates to:
  /// **'Could not open this source.'**
  String get cbLinkError;

  /// No description provided for @cbMinutes.
  ///
  /// In en, this message translates to:
  /// **'{number} min'**
  String cbMinutes(int number);

  /// No description provided for @cbEpisodeCount.
  ///
  /// In en, this message translates to:
  /// **'{number, plural, one{1 episode} other{{number} episodes}}'**
  String cbEpisodeCount(int number);

  /// No description provided for @cbChapterCount.
  ///
  /// In en, this message translates to:
  /// **'{number, plural, one{1 chapter} other{{number} chapters}}'**
  String cbChapterCount(int number);

  /// No description provided for @cbRating.
  ///
  /// In en, this message translates to:
  /// **'Rating: {value}'**
  String cbRating(String value);

  /// No description provided for @cbRetry.
  ///
  /// In en, this message translates to:
  /// **'Retry'**
  String get cbRetry;

  /// No description provided for @cbCountdown.
  ///
  /// In en, this message translates to:
  /// **'In {hours}h {minutes}m'**
  String cbCountdown(int hours, int minutes);

  /// No description provided for @cbSeconds.
  ///
  /// In en, this message translates to:
  /// **'In {number, plural, one{1 second} other{{number} seconds}}'**
  String cbSeconds(int number);

  /// No description provided for @cbColor.
  ///
  /// In en, this message translates to:
  /// **'Full color'**
  String get cbColor;

  /// No description provided for @cbWebtoon.
  ///
  /// In en, this message translates to:
  /// **'Webtoon'**
  String get cbWebtoon;

  /// No description provided for @cbOneShot.
  ///
  /// In en, this message translates to:
  /// **'One-shot'**
  String get cbOneShot;

  /// No description provided for @cbOva.
  ///
  /// In en, this message translates to:
  /// **'OVA'**
  String get cbOva;

  /// No description provided for @cbOna.
  ///
  /// In en, this message translates to:
  /// **'ONA'**
  String get cbOna;

  /// No description provided for @cbSpecial.
  ///
  /// In en, this message translates to:
  /// **'Special'**
  String get cbSpecial;

  /// No description provided for @cbCountryHint.
  ///
  /// In en, this message translates to:
  /// **'Country code, e.g. JP'**
  String get cbCountryHint;

  /// No description provided for @cbLanguageHint.
  ///
  /// In en, this message translates to:
  /// **'Language code, e.g. ja'**
  String get cbLanguageHint;

  /// No description provided for @cbInvalidYear.
  ///
  /// In en, this message translates to:
  /// **'Enter a year between 1800 and 2199.'**
  String get cbInvalidYear;

  /// No description provided for @cbShorten.
  ///
  /// In en, this message translates to:
  /// **'Use up to 96 characters.'**
  String get cbShorten;

  /// No description provided for @cbGenreHint.
  ///
  /// In en, this message translates to:
  /// **'Separate genres with commas to match all.'**
  String get cbGenreHint;

  /// No description provided for @cbInvalidGenres.
  ///
  /// In en, this message translates to:
  /// **'Use up to 8 genres, 64 characters each.'**
  String get cbInvalidGenres;

  /// No description provided for @cbReset.
  ///
  /// In en, this message translates to:
  /// **'Reset'**
  String get cbReset;

  /// No description provided for @cbApply.
  ///
  /// In en, this message translates to:
  /// **'Show results'**
  String get cbApply;

  /// No description provided for @cbPage.
  ///
  /// In en, this message translates to:
  /// **'Page {number}'**
  String cbPage(int number);

  /// No description provided for @cbContinueReading.
  ///
  /// In en, this message translates to:
  /// **'Continue reading'**
  String get cbContinueReading;

  /// No description provided for @cbBecauseRead.
  ///
  /// In en, this message translates to:
  /// **'Because you read {title}'**
  String cbBecauseRead(String title);

  /// No description provided for @cbBecauseWatched.
  ///
  /// In en, this message translates to:
  /// **'Because you watched {title}'**
  String cbBecauseWatched(String title);

  /// No description provided for @cbZone.
  ///
  /// In en, this message translates to:
  /// **'Local time · {zone}'**
  String cbZone(String zone);

  /// No description provided for @cbNoSchedule.
  ///
  /// In en, this message translates to:
  /// **'No releases listed for this day.'**
  String get cbNoSchedule;

  /// No description provided for @cbFilters.
  ///
  /// In en, this message translates to:
  /// **'Filters'**
  String get cbFilters;

  /// No description provided for @cbLibrary.
  ///
  /// In en, this message translates to:
  /// **'My library'**
  String get cbLibrary;

  /// No description provided for @cbOffline.
  ///
  /// In en, this message translates to:
  /// **'Downloads'**
  String get cbOffline;

  /// No description provided for @cbSearch.
  ///
  /// In en, this message translates to:
  /// **'Search titles or years'**
  String get cbSearch;

  /// No description provided for @cbRefresh.
  ///
  /// In en, this message translates to:
  /// **'Refresh'**
  String get cbRefresh;

  /// No description provided for @cbStale.
  ///
  /// In en, this message translates to:
  /// **'Showing saved results while sources recover.'**
  String get cbStale;

  /// No description provided for @cbUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Unavailable sources: {names}'**
  String cbUnavailable(String names);

  /// No description provided for @cbBusy.
  ///
  /// In en, this message translates to:
  /// **'Too many searches. Try again shortly.'**
  String get cbBusy;

  /// No description provided for @cbLoadError.
  ///
  /// In en, this message translates to:
  /// **'Could not reach the catalog. Check your connection.'**
  String get cbLoadError;

  /// No description provided for @cbMore.
  ///
  /// In en, this message translates to:
  /// **'Show more'**
  String get cbMore;

  /// No description provided for @cbEmpty.
  ///
  /// In en, this message translates to:
  /// **'No matching titles.'**
  String get cbEmpty;

  /// No description provided for @cbRequest.
  ///
  /// In en, this message translates to:
  /// **'Request this title'**
  String get cbRequest;

  /// No description provided for @cbHistory.
  ///
  /// In en, this message translates to:
  /// **'Recent searches'**
  String get cbHistory;

  /// No description provided for @cbClear.
  ///
  /// In en, this message translates to:
  /// **'Clear'**
  String get cbClear;

  /// No description provided for @cbKeywords.
  ///
  /// In en, this message translates to:
  /// **'Trending searches'**
  String get cbKeywords;

  /// No description provided for @cbSuggestions.
  ///
  /// In en, this message translates to:
  /// **'Suggestions'**
  String get cbSuggestions;

  /// No description provided for @cbFirst.
  ///
  /// In en, this message translates to:
  /// **'Oldest first'**
  String get cbFirst;

  /// No description provided for @cbLast.
  ///
  /// In en, this message translates to:
  /// **'Newest first'**
  String get cbLast;

  /// No description provided for @cbSeasonNumber.
  ///
  /// In en, this message translates to:
  /// **'Season {number}'**
  String cbSeasonNumber(int number);

  /// No description provided for @cbFindChapter.
  ///
  /// In en, this message translates to:
  /// **'Find a chapter by title or number'**
  String get cbFindChapter;

  /// No description provided for @cbFindEpisode.
  ///
  /// In en, this message translates to:
  /// **'Find an episode by title or number'**
  String get cbFindEpisode;

  /// No description provided for @cbNoUnits.
  ///
  /// In en, this message translates to:
  /// **'No matching entries.'**
  String get cbNoUnits;

  /// No description provided for @cbNotLoaded.
  ///
  /// In en, this message translates to:
  /// **'No matches on the pages loaded so far.'**
  String get cbNotLoaded;

  /// No description provided for @cbFiller.
  ///
  /// In en, this message translates to:
  /// **'Filler'**
  String get cbFiller;

  /// No description provided for @cbReadDone.
  ///
  /// In en, this message translates to:
  /// **'Read'**
  String get cbReadDone;

  /// No description provided for @cbWatched.
  ///
  /// In en, this message translates to:
  /// **'Watched'**
  String get cbWatched;

  /// No description provided for @cbUnread.
  ///
  /// In en, this message translates to:
  /// **'Unread'**
  String get cbUnread;

  /// No description provided for @cbSource.
  ///
  /// In en, this message translates to:
  /// **'Open source page'**
  String get cbSource;

  /// No description provided for @cbRead.
  ///
  /// In en, this message translates to:
  /// **'Read'**
  String get cbRead;

  /// No description provided for @cbPlay.
  ///
  /// In en, this message translates to:
  /// **'Play'**
  String get cbPlay;

  /// No description provided for @cbReport.
  ///
  /// In en, this message translates to:
  /// **'Report a problem'**
  String get cbReport;

  /// No description provided for @cbProvider.
  ///
  /// In en, this message translates to:
  /// **'Source: {name}'**
  String cbProvider(String name);

  /// No description provided for @cbLicense.
  ///
  /// In en, this message translates to:
  /// **'License: {value}'**
  String cbLicense(String value);

  /// No description provided for @cbTerms.
  ///
  /// In en, this message translates to:
  /// **'View license'**
  String get cbTerms;

  /// No description provided for @cbOtherProviders.
  ///
  /// In en, this message translates to:
  /// **'Other sources'**
  String get cbOtherProviders;

  /// No description provided for @cbLess.
  ///
  /// In en, this message translates to:
  /// **'Show less'**
  String get cbLess;

  /// No description provided for @cbAliases.
  ///
  /// In en, this message translates to:
  /// **'Alternative titles'**
  String get cbAliases;

  /// No description provided for @cbSubtitles.
  ///
  /// In en, this message translates to:
  /// **'Subtitles'**
  String get cbSubtitles;

  /// No description provided for @cbCrew.
  ///
  /// In en, this message translates to:
  /// **'Crew'**
  String get cbCrew;

  /// No description provided for @cbDirectors.
  ///
  /// In en, this message translates to:
  /// **'Directors'**
  String get cbDirectors;

  /// No description provided for @cbVoices.
  ///
  /// In en, this message translates to:
  /// **'Voice actors'**
  String get cbVoices;

  /// No description provided for @cbThemes.
  ///
  /// In en, this message translates to:
  /// **'Themes'**
  String get cbThemes;

  /// No description provided for @cbOpenings.
  ///
  /// In en, this message translates to:
  /// **'Opening themes'**
  String get cbOpenings;

  /// No description provided for @cbEndings.
  ///
  /// In en, this message translates to:
  /// **'Ending themes'**
  String get cbEndings;

  /// No description provided for @cbReviews.
  ///
  /// In en, this message translates to:
  /// **'Reviews'**
  String get cbReviews;

  /// No description provided for @cbChatLogin.
  ///
  /// In en, this message translates to:
  /// **'Sign in to NChat to share.'**
  String get cbChatLogin;

  /// No description provided for @cbShare.
  ///
  /// In en, this message translates to:
  /// **'Share to NChat'**
  String get cbShare;

  /// No description provided for @cbParty.
  ///
  /// In en, this message translates to:
  /// **'Watch party'**
  String get cbParty;

  /// No description provided for @cbSending.
  ///
  /// In en, this message translates to:
  /// **'Sending to NChat…'**
  String get cbSending;

  /// No description provided for @cbShareError.
  ///
  /// In en, this message translates to:
  /// **'Could not share to NChat. Check the chat permissions.'**
  String get cbShareError;

  /// No description provided for @cbSent.
  ///
  /// In en, this message translates to:
  /// **'Shared to NChat.'**
  String get cbSent;

  /// No description provided for @cbChatSearch.
  ///
  /// In en, this message translates to:
  /// **'Find a conversation'**
  String get cbChatSearch;

  /// No description provided for @cbNoChats.
  ///
  /// In en, this message translates to:
  /// **'No available conversations.'**
  String get cbNoChats;

  /// No description provided for @cbEnded.
  ///
  /// In en, this message translates to:
  /// **'This watch party has ended or the connection was lost.'**
  String get cbEnded;

  /// No description provided for @cbPartyError.
  ///
  /// In en, this message translates to:
  /// **'Could not join this watch party. Check your access and connection.'**
  String get cbPartyError;

  /// No description provided for @cbRemoved.
  ///
  /// In en, this message translates to:
  /// **'This title is no longer available.'**
  String get cbRemoved;

  /// No description provided for @cbTrailer.
  ///
  /// In en, this message translates to:
  /// **'Watch trailer'**
  String get cbTrailer;

  /// No description provided for @cbUnitsError.
  ///
  /// In en, this message translates to:
  /// **'Could not load more entries.'**
  String get cbUnitsError;

  /// No description provided for @cbNoPages.
  ///
  /// In en, this message translates to:
  /// **'This provider lists the title but offers no pages to read here.'**
  String get cbNoPages;

  /// No description provided for @cbNoPlayback.
  ///
  /// In en, this message translates to:
  /// **'This provider lists the title but offers no video to play here.'**
  String get cbNoPlayback;

  /// No description provided for @cbOrder.
  ///
  /// In en, this message translates to:
  /// **'Release order'**
  String get cbOrder;

  /// No description provided for @cbRelated.
  ///
  /// In en, this message translates to:
  /// **'Related titles'**
  String get cbRelated;

  /// No description provided for @cbSimilar.
  ///
  /// In en, this message translates to:
  /// **'Similar titles'**
  String get cbSimilar;

  /// No description provided for @cbPrequel.
  ///
  /// In en, this message translates to:
  /// **'Prequel'**
  String get cbPrequel;

  /// No description provided for @cbSequel.
  ///
  /// In en, this message translates to:
  /// **'Sequel'**
  String get cbSequel;

  /// No description provided for @cbExtraChapter.
  ///
  /// In en, this message translates to:
  /// **'Chapter {value}'**
  String cbExtraChapter(String value);

  /// No description provided for @cbRatingSource.
  ///
  /// In en, this message translates to:
  /// **'Rating source'**
  String get cbRatingSource;

  /// No description provided for @cbPublications.
  ///
  /// In en, this message translates to:
  /// **'Publications'**
  String get cbPublications;

  /// No description provided for @cbCollections.
  ///
  /// In en, this message translates to:
  /// **'Collections'**
  String get cbCollections;

  /// No description provided for @cbNetworks.
  ///
  /// In en, this message translates to:
  /// **'Networks'**
  String get cbNetworks;

  /// No description provided for @cbUpdated.
  ///
  /// In en, this message translates to:
  /// **'Recently updated'**
  String get cbUpdated;

  /// No description provided for @cbLatestRelease.
  ///
  /// In en, this message translates to:
  /// **'New releases'**
  String get cbLatestRelease;

  /// No description provided for @cbHiatus.
  ///
  /// In en, this message translates to:
  /// **'On hiatus'**
  String get cbHiatus;

  /// No description provided for @cbTooLong.
  ///
  /// In en, this message translates to:
  /// **'Shorten your search to 120 characters.'**
  String get cbTooLong;

  /// No description provided for @cbFallback.
  ///
  /// In en, this message translates to:
  /// **'The first source is unavailable. Showing {name}.'**
  String cbFallback(String name);

  /// No description provided for @cbLatestReport.
  ///
  /// In en, this message translates to:
  /// **'Latest chapter reported: {value}'**
  String cbLatestReport(String value);

  /// No description provided for @cbStorageError.
  ///
  /// In en, this message translates to:
  /// **'Search history could not be saved.'**
  String get cbStorageError;

  /// No description provided for @cbMoreResults.
  ///
  /// In en, this message translates to:
  /// **'More results'**
  String get cbMoreResults;

  /// No description provided for @cbCategories.
  ///
  /// In en, this message translates to:
  /// **'Browse by category'**
  String get cbCategories;

  /// No description provided for @cbWatch.
  ///
  /// In en, this message translates to:
  /// **'Watch'**
  String get cbWatch;

  /// No description provided for @cbPeople.
  ///
  /// In en, this message translates to:
  /// **'People and studios'**
  String get cbPeople;

  /// No description provided for @cbHistoryReading.
  ///
  /// In en, this message translates to:
  /// **'Reading history'**
  String get cbHistoryReading;

  /// No description provided for @cbFilterNoResults.
  ///
  /// In en, this message translates to:
  /// **'No matches on this page. Try the next page or change the filters.'**
  String get cbFilterNoResults;

  /// No description provided for @cbReportInfo.
  ///
  /// In en, this message translates to:
  /// **'Community chapter reports are not publication dates.'**
  String get cbReportInfo;

  /// No description provided for @caAuthor.
  ///
  /// In en, this message translates to:
  /// **'Author'**
  String get caAuthor;

  /// No description provided for @caChapters.
  ///
  /// In en, this message translates to:
  /// **'Chapters'**
  String get caChapters;

  /// No description provided for @caChapterError.
  ///
  /// In en, this message translates to:
  /// **'Enter a chapter count from 0 to 10,000.'**
  String get caChapterError;

  /// No description provided for @caDonghua.
  ///
  /// In en, this message translates to:
  /// **'Donghua'**
  String get caDonghua;

  /// No description provided for @caManga.
  ///
  /// In en, this message translates to:
  /// **'Manga'**
  String get caManga;

  /// No description provided for @caManhwa.
  ///
  /// In en, this message translates to:
  /// **'Manhwa'**
  String get caManhwa;

  /// No description provided for @caManhua.
  ///
  /// In en, this message translates to:
  /// **'Manhua'**
  String get caManhua;

  /// No description provided for @caComic.
  ///
  /// In en, this message translates to:
  /// **'Comics'**
  String get caComic;

  /// No description provided for @caNovel.
  ///
  /// In en, this message translates to:
  /// **'Novels'**
  String get caNovel;

  /// No description provided for @caChapterCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{1 chapter} other{{count} chapters}}'**
  String caChapterCount(int count);

  /// No description provided for @caPublishing.
  ///
  /// In en, this message translates to:
  /// **'Publishing'**
  String get caPublishing;

  /// No description provided for @caOpenError.
  ///
  /// In en, this message translates to:
  /// **'Could not open this content.'**
  String get caOpenError;

  /// No description provided for @caChecking.
  ///
  /// In en, this message translates to:
  /// **'Checking Nova…'**
  String get caChecking;

  /// No description provided for @caCatalogError.
  ///
  /// In en, this message translates to:
  /// **'Could not check the catalog.'**
  String get caCatalogError;

  /// No description provided for @caMetadataOnly.
  ///
  /// In en, this message translates to:
  /// **'Listed in Nova. Access to the content is not confirmed.'**
  String get caMetadataOnly;

  /// No description provided for @caAvailable.
  ///
  /// In en, this message translates to:
  /// **'Already available in Nova'**
  String get caAvailable;

  /// No description provided for @caNoMatch.
  ///
  /// In en, this message translates to:
  /// **'No exact match found in Nova.'**
  String get caNoMatch;

  /// No description provided for @caOpenLink.
  ///
  /// In en, this message translates to:
  /// **'Open link · {host}'**
  String caOpenLink(String host);

  /// No description provided for @caViewDetails.
  ///
  /// In en, this message translates to:
  /// **'View catalog entry'**
  String get caViewDetails;

  /// No description provided for @caOpen.
  ///
  /// In en, this message translates to:
  /// **'Open in Nova'**
  String get caOpen;

  /// No description provided for @caConflict.
  ///
  /// In en, this message translates to:
  /// **'The record changed. Refresh and try again.'**
  String get caConflict;

  /// No description provided for @caInvalid.
  ///
  /// In en, this message translates to:
  /// **'Check your entries and try again.'**
  String get caInvalid;

  /// No description provided for @caFailed.
  ///
  /// In en, this message translates to:
  /// **'The operation failed. Check your connection and try again.'**
  String get caFailed;

  /// No description provided for @caTimeout.
  ///
  /// In en, this message translates to:
  /// **'The provider took too long to respond.'**
  String get caTimeout;

  /// No description provided for @caBadResponse.
  ///
  /// In en, this message translates to:
  /// **'The provider returned an invalid response.'**
  String get caBadResponse;

  /// No description provided for @caOutage.
  ///
  /// In en, this message translates to:
  /// **'The provider is temporarily unavailable.'**
  String get caOutage;

  /// No description provided for @caRefresh.
  ///
  /// In en, this message translates to:
  /// **'Refresh dashboard'**
  String get caRefresh;

  /// No description provided for @caPermission.
  ///
  /// In en, this message translates to:
  /// **'Content management requires administrator access.'**
  String get caPermission;

  /// No description provided for @caReportLogin.
  ///
  /// In en, this message translates to:
  /// **'Sign in to report a problem.'**
  String get caReportLogin;

  /// No description provided for @caOpenRequest.
  ///
  /// In en, this message translates to:
  /// **'Open existing request'**
  String get caOpenRequest;

  /// No description provided for @caKinds.
  ///
  /// In en, this message translates to:
  /// **'Catalogs: {names}'**
  String caKinds(String names);

  /// No description provided for @caDashboard.
  ///
  /// In en, this message translates to:
  /// **'Content management'**
  String get caDashboard;

  /// No description provided for @caContentId.
  ///
  /// In en, this message translates to:
  /// **'Nova content ID'**
  String get caContentId;

  /// No description provided for @caIdHint.
  ///
  /// In en, this message translates to:
  /// **'Enter the full provider ID and title ID, separated by a colon.'**
  String get caIdHint;

  /// No description provided for @caInspect.
  ///
  /// In en, this message translates to:
  /// **'Edit by content ID'**
  String get caInspect;

  /// No description provided for @caNever.
  ///
  /// In en, this message translates to:
  /// **'Not recorded'**
  String get caNever;

  /// No description provided for @caClear.
  ///
  /// In en, this message translates to:
  /// **'Clear cache'**
  String get caClear;

  /// No description provided for @caClearConfirm.
  ///
  /// In en, this message translates to:
  /// **'Clear the server cache for {name}? This does not remove downloads.'**
  String caClearConfirm(String name);

  /// No description provided for @caCleared.
  ///
  /// In en, this message translates to:
  /// **'Server cache cleared.'**
  String get caCleared;

  /// No description provided for @caSyncSent.
  ///
  /// In en, this message translates to:
  /// **'Synchronization complete.'**
  String get caSyncSent;

  /// No description provided for @caProviders.
  ///
  /// In en, this message translates to:
  /// **'Providers'**
  String get caProviders;

  /// No description provided for @caLogs.
  ///
  /// In en, this message translates to:
  /// **'Sync log'**
  String get caLogs;

  /// No description provided for @caRepairs.
  ///
  /// In en, this message translates to:
  /// **'Repair queue'**
  String get caRepairs;

  /// No description provided for @caRules.
  ///
  /// In en, this message translates to:
  /// **'Moderation'**
  String get caRules;

  /// No description provided for @caQueueStatus.
  ///
  /// In en, this message translates to:
  /// **'Report status'**
  String get caQueueStatus;

  /// No description provided for @caNoProviders.
  ///
  /// In en, this message translates to:
  /// **'No providers are registered.'**
  String get caNoProviders;

  /// No description provided for @caNoLogs.
  ///
  /// In en, this message translates to:
  /// **'No sync jobs have run yet.'**
  String get caNoLogs;

  /// No description provided for @caNoReports.
  ///
  /// In en, this message translates to:
  /// **'No reports with this status.'**
  String get caNoReports;

  /// No description provided for @caNoRules.
  ///
  /// In en, this message translates to:
  /// **'No active catalog edits.'**
  String get caNoRules;

  /// No description provided for @caOnline.
  ///
  /// In en, this message translates to:
  /// **'Online'**
  String get caOnline;

  /// No description provided for @caDegraded.
  ///
  /// In en, this message translates to:
  /// **'Degraded'**
  String get caDegraded;

  /// No description provided for @caOffline.
  ///
  /// In en, this message translates to:
  /// **'Offline'**
  String get caOffline;

  /// No description provided for @caMaintenance.
  ///
  /// In en, this message translates to:
  /// **'Maintenance'**
  String get caMaintenance;

  /// No description provided for @caLimited.
  ///
  /// In en, this message translates to:
  /// **'Rate limited'**
  String get caLimited;

  /// No description provided for @caDisabled.
  ///
  /// In en, this message translates to:
  /// **'Disabled'**
  String get caDisabled;

  /// No description provided for @caUnknown.
  ///
  /// In en, this message translates to:
  /// **'Unknown'**
  String get caUnknown;

  /// No description provided for @caLatency.
  ///
  /// In en, this message translates to:
  /// **'{ms} ms'**
  String caLatency(int ms);

  /// No description provided for @caConfigure.
  ///
  /// In en, this message translates to:
  /// **'Configure {name}'**
  String caConfigure(String name);

  /// No description provided for @caRates.
  ///
  /// In en, this message translates to:
  /// **'Success {success} · Failure {failure}'**
  String caRates(String success, String failure);

  /// No description provided for @caTotals.
  ///
  /// In en, this message translates to:
  /// **'{ok} successful · {failed} failed'**
  String caTotals(int ok, int failed);

  /// No description provided for @caNoSamples.
  ///
  /// In en, this message translates to:
  /// **'No requests measured yet.'**
  String get caNoSamples;

  /// No description provided for @caLastSync.
  ///
  /// In en, this message translates to:
  /// **'Last sync: {time}'**
  String caLastSync(String time);

  /// No description provided for @caOrder.
  ///
  /// In en, this message translates to:
  /// **'Priority {priority}'**
  String caOrder(int priority);

  /// No description provided for @caVersion.
  ///
  /// In en, this message translates to:
  /// **'Version {version}'**
  String caVersion(int version);

  /// No description provided for @caSchedule.
  ///
  /// In en, this message translates to:
  /// **'Every {minutes} min'**
  String caSchedule(int minutes);

  /// No description provided for @caUnscheduled.
  ///
  /// In en, this message translates to:
  /// **'No scheduled updates'**
  String get caUnscheduled;

  /// No description provided for @caExpiry.
  ///
  /// In en, this message translates to:
  /// **'Cache: {minutes} min'**
  String caExpiry(int minutes);

  /// No description provided for @caNextSync.
  ///
  /// In en, this message translates to:
  /// **'Next sync: {time}'**
  String caNextSync(String time);

  /// No description provided for @caSync.
  ///
  /// In en, this message translates to:
  /// **'Sync now'**
  String get caSync;

  /// No description provided for @caRecords.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{1 item} other{{count} items}}'**
  String caRecords(int count);

  /// No description provided for @caWorking.
  ///
  /// In en, this message translates to:
  /// **'In progress'**
  String get caWorking;

  /// No description provided for @caResolved.
  ///
  /// In en, this message translates to:
  /// **'Resolved'**
  String get caResolved;

  /// No description provided for @caDismissed.
  ///
  /// In en, this message translates to:
  /// **'Dismissed'**
  String get caDismissed;

  /// No description provided for @caPending.
  ///
  /// In en, this message translates to:
  /// **'Open'**
  String get caPending;

  /// No description provided for @caBrokenEpisode.
  ///
  /// In en, this message translates to:
  /// **'Broken playback'**
  String get caBrokenEpisode;

  /// No description provided for @caMissingEpisode.
  ///
  /// In en, this message translates to:
  /// **'Missing episode'**
  String get caMissingEpisode;

  /// No description provided for @caMissingChapter.
  ///
  /// In en, this message translates to:
  /// **'Missing chapter'**
  String get caMissingChapter;

  /// No description provided for @caMissingSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Missing subtitles'**
  String get caMissingSubtitle;

  /// No description provided for @caMetadata.
  ///
  /// In en, this message translates to:
  /// **'Incorrect metadata'**
  String get caMetadata;

  /// No description provided for @caDuplicate.
  ///
  /// In en, this message translates to:
  /// **'Duplicate content'**
  String get caDuplicate;

  /// No description provided for @caOther.
  ///
  /// In en, this message translates to:
  /// **'Other problem'**
  String get caOther;

  /// No description provided for @caDetected.
  ///
  /// In en, this message translates to:
  /// **'Auto-detected'**
  String get caDetected;

  /// No description provided for @caDuplicateOf.
  ///
  /// In en, this message translates to:
  /// **'Possible match: {id}'**
  String caDuplicateOf(String id);

  /// No description provided for @caResolution.
  ///
  /// In en, this message translates to:
  /// **'Repair notes'**
  String get caResolution;

  /// No description provided for @caReview.
  ///
  /// In en, this message translates to:
  /// **'Review report'**
  String get caReview;

  /// No description provided for @caModerate.
  ///
  /// In en, this message translates to:
  /// **'Edit catalog'**
  String get caModerate;

  /// No description provided for @caCompare.
  ///
  /// In en, this message translates to:
  /// **'Open match'**
  String get caCompare;

  /// No description provided for @caHidden.
  ///
  /// In en, this message translates to:
  /// **'Hidden'**
  String get caHidden;

  /// No description provided for @caCorrected.
  ///
  /// In en, this message translates to:
  /// **'Metadata edited'**
  String get caCorrected;

  /// No description provided for @caReport.
  ///
  /// In en, this message translates to:
  /// **'Report a problem'**
  String get caReport;

  /// No description provided for @caReset.
  ///
  /// In en, this message translates to:
  /// **'Remove edits'**
  String get caReset;

  /// No description provided for @caResetHint.
  ///
  /// In en, this message translates to:
  /// **'Restore the original provider metadata and visibility?'**
  String get caResetHint;

  /// No description provided for @caAlreadyReported.
  ///
  /// In en, this message translates to:
  /// **'You already have an open report for this issue.'**
  String get caAlreadyReported;

  /// No description provided for @caReported.
  ///
  /// In en, this message translates to:
  /// **'Report sent for review.'**
  String get caReported;

  /// No description provided for @caSaved.
  ///
  /// In en, this message translates to:
  /// **'Changes saved.'**
  String get caSaved;

  /// No description provided for @caRequired.
  ///
  /// In en, this message translates to:
  /// **'This field is required.'**
  String get caRequired;

  /// No description provided for @caRange.
  ///
  /// In en, this message translates to:
  /// **'Enter a number from {minimum} to {maximum}.'**
  String caRange(int minimum, int maximum);

  /// No description provided for @caEnabled.
  ///
  /// In en, this message translates to:
  /// **'Provider enabled'**
  String get caEnabled;

  /// No description provided for @caPriority.
  ///
  /// In en, this message translates to:
  /// **'Priority · lower numbers first'**
  String get caPriority;

  /// No description provided for @caInterval.
  ///
  /// In en, this message translates to:
  /// **'Sync interval (minutes)'**
  String get caInterval;

  /// No description provided for @caTtl.
  ///
  /// In en, this message translates to:
  /// **'Cache lifetime (minutes)'**
  String get caTtl;

  /// No description provided for @caIssue.
  ///
  /// In en, this message translates to:
  /// **'Problem'**
  String get caIssue;

  /// No description provided for @caChapter.
  ///
  /// In en, this message translates to:
  /// **'Chapter number or name'**
  String get caChapter;

  /// No description provided for @caEpisode.
  ///
  /// In en, this message translates to:
  /// **'Season, episode or timestamp'**
  String get caEpisode;

  /// No description provided for @caNotes.
  ///
  /// In en, this message translates to:
  /// **'Describe what went wrong'**
  String get caNotes;

  /// No description provided for @caOverrideHint.
  ///
  /// In en, this message translates to:
  /// **'Empty fields keep the original metadata. Hiding a title or marking it as a duplicate removes it from browsing and playback without deleting history.'**
  String get caOverrideHint;

  /// No description provided for @caHide.
  ///
  /// In en, this message translates to:
  /// **'Hide from the catalog'**
  String get caHide;

  /// No description provided for @caCanonical.
  ///
  /// In en, this message translates to:
  /// **'Duplicate of (retained content ID)'**
  String get caCanonical;

  /// No description provided for @caSend.
  ///
  /// In en, this message translates to:
  /// **'Send report'**
  String get caSend;

  /// No description provided for @caSave.
  ///
  /// In en, this message translates to:
  /// **'Save changes'**
  String get caSave;

  /// No description provided for @trackingCatalog.
  ///
  /// In en, this message translates to:
  /// **'Nova catalog'**
  String get trackingCatalog;

  /// No description provided for @trackingReading.
  ///
  /// In en, this message translates to:
  /// **'Reading'**
  String get trackingReading;

  /// No description provided for @trackingCompleted.
  ///
  /// In en, this message translates to:
  /// **'Completed'**
  String get trackingCompleted;

  /// No description provided for @trackingPlanWatch.
  ///
  /// In en, this message translates to:
  /// **'Plan to watch'**
  String get trackingPlanWatch;

  /// No description provided for @trackingPlanRead.
  ///
  /// In en, this message translates to:
  /// **'Plan to read'**
  String get trackingPlanRead;

  /// No description provided for @trackingPaused.
  ///
  /// In en, this message translates to:
  /// **'Paused'**
  String get trackingPaused;

  /// No description provided for @trackingDropped.
  ///
  /// In en, this message translates to:
  /// **'Dropped'**
  String get trackingDropped;

  /// No description provided for @trackingRewatching.
  ///
  /// In en, this message translates to:
  /// **'Rewatching'**
  String get trackingRewatching;

  /// No description provided for @trackingRereading.
  ///
  /// In en, this message translates to:
  /// **'Rereading'**
  String get trackingRereading;

  /// No description provided for @trackingStatus.
  ///
  /// In en, this message translates to:
  /// **'Collection status'**
  String get trackingStatus;

  /// No description provided for @trackingReadList.
  ///
  /// In en, this message translates to:
  /// **'Reading list'**
  String get trackingReadList;

  /// No description provided for @trackingWatchlist.
  ///
  /// In en, this message translates to:
  /// **'Watchlist'**
  String get trackingWatchlist;

  /// No description provided for @trackingFollow.
  ///
  /// In en, this message translates to:
  /// **'Notify me of releases'**
  String get trackingFollow;

  /// No description provided for @trackingFollowing.
  ///
  /// In en, this message translates to:
  /// **'Following'**
  String get trackingFollowing;

  /// No description provided for @trackingRate.
  ///
  /// In en, this message translates to:
  /// **'Rate'**
  String get trackingRate;

  /// No description provided for @trackingPrivateRating.
  ///
  /// In en, this message translates to:
  /// **'Your private rating and review'**
  String get trackingPrivateRating;

  /// No description provided for @trackingReview.
  ///
  /// In en, this message translates to:
  /// **'Private review (optional)'**
  String get trackingReview;

  /// No description provided for @trackingPost.
  ///
  /// In en, this message translates to:
  /// **'Share to my board'**
  String get trackingPost;

  /// No description provided for @trackingPosted.
  ///
  /// In en, this message translates to:
  /// **'Shared to your board'**
  String get trackingPosted;

  /// No description provided for @trackingSuggest.
  ///
  /// In en, this message translates to:
  /// **'Recommend this again'**
  String get trackingSuggest;

  /// No description provided for @trackingReject.
  ///
  /// In en, this message translates to:
  /// **'Not interested'**
  String get trackingReject;

  /// No description provided for @trackingShow.
  ///
  /// In en, this message translates to:
  /// **'Show in catalog'**
  String get trackingShow;

  /// No description provided for @trackingHide.
  ///
  /// In en, this message translates to:
  /// **'Hide in catalog'**
  String get trackingHide;

  /// No description provided for @trackingPreferences.
  ///
  /// In en, this message translates to:
  /// **'Activity and privacy'**
  String get trackingPreferences;

  /// No description provided for @trackingLibrary.
  ///
  /// In en, this message translates to:
  /// **'My collection'**
  String get trackingLibrary;

  /// No description provided for @trackingEnable.
  ///
  /// In en, this message translates to:
  /// **'Set up history and resume'**
  String get trackingEnable;

  /// No description provided for @trackingHistory.
  ///
  /// In en, this message translates to:
  /// **'Save activity'**
  String get trackingHistory;

  /// No description provided for @trackingSyncHint.
  ///
  /// In en, this message translates to:
  /// **'Remember searches here and sync recently viewed titles, playback and reading positions to your account. List and favorite choices sync separately to your profile wishlist, private by default.'**
  String get trackingSyncHint;

  /// No description provided for @trackingLocalHint.
  ///
  /// In en, this message translates to:
  /// **'Keep searches, recently viewed titles and progress on this device. Sign in to sync and follow releases.'**
  String get trackingLocalHint;

  /// No description provided for @trackingPersonalize.
  ///
  /// In en, this message translates to:
  /// **'Personalize recommendations'**
  String get trackingPersonalize;

  /// No description provided for @trackingRecommendationHint.
  ///
  /// In en, this message translates to:
  /// **'Use your lists, genres, ratings and permitted history to rank titles on this device.'**
  String get trackingRecommendationHint;

  /// No description provided for @trackingPresenceHint.
  ///
  /// In en, this message translates to:
  /// **'Show what you’re watching or reading while the app is open. Your profile’s activity and viewing privacy settings apply.'**
  String get trackingPresenceHint;

  /// No description provided for @trackingPresenceOff.
  ///
  /// In en, this message translates to:
  /// **'To share, allow activity and viewing in profile privacy and appear online.'**
  String get trackingPresenceOff;

  /// No description provided for @trackingGenres.
  ///
  /// In en, this message translates to:
  /// **'Favorite genres'**
  String get trackingGenres;

  /// No description provided for @trackingReset.
  ///
  /// In en, this message translates to:
  /// **'Reset recommendations'**
  String get trackingReset;

  /// No description provided for @trackingResetHint.
  ///
  /// In en, this message translates to:
  /// **'Ignore past activity, clear favorite genres and recommend dismissed titles again. Your collection, history and hidden titles stay intact.'**
  String get trackingResetHint;

  /// No description provided for @trackingDiskError.
  ///
  /// In en, this message translates to:
  /// **'Couldn’t save or load this collection on your device. Retry before making more changes.'**
  String get trackingDiskError;

  /// No description provided for @trackingOffline.
  ///
  /// In en, this message translates to:
  /// **'Couldn’t sync. Local changes are saved. Release alerts use the last synced preferences.'**
  String get trackingOffline;

  /// No description provided for @trackingWatched.
  ///
  /// In en, this message translates to:
  /// **'Watch history'**
  String get trackingWatched;

  /// No description provided for @trackingRead.
  ///
  /// In en, this message translates to:
  /// **'Reading history'**
  String get trackingRead;

  /// No description provided for @trackingRecent.
  ///
  /// In en, this message translates to:
  /// **'Recently viewed'**
  String get trackingRecent;

  /// No description provided for @trackingEmpty.
  ///
  /// In en, this message translates to:
  /// **'No titles here yet. Open a title to save it or change its status.'**
  String get trackingEmpty;

  /// No description provided for @trackingDonghua.
  ///
  /// In en, this message translates to:
  /// **'Donghua'**
  String get trackingDonghua;

  /// No description provided for @trackingManga.
  ///
  /// In en, this message translates to:
  /// **'Manga'**
  String get trackingManga;

  /// No description provided for @trackingManhwa.
  ///
  /// In en, this message translates to:
  /// **'Manhwa'**
  String get trackingManhwa;

  /// No description provided for @trackingManhua.
  ///
  /// In en, this message translates to:
  /// **'Manhua'**
  String get trackingManhua;

  /// No description provided for @trackingComic.
  ///
  /// In en, this message translates to:
  /// **'Comic'**
  String get trackingComic;

  /// No description provided for @trackingNovel.
  ///
  /// In en, this message translates to:
  /// **'Novel'**
  String get trackingNovel;

  /// No description provided for @nvpCaptionFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn’t load this subtitle track. Try another language.'**
  String get nvpCaptionFailed;

  /// No description provided for @nvpSaveFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn’t save your subtitle preferences on this device.'**
  String get nvpSaveFailed;

  /// No description provided for @nvpOffline.
  ///
  /// In en, this message translates to:
  /// **'Downloaded copy'**
  String get nvpOffline;

  /// No description provided for @nvpNoCopy.
  ///
  /// In en, this message translates to:
  /// **'This download is missing or has expired. Download it again from the title page.'**
  String get nvpNoCopy;

  /// No description provided for @nvpIntro.
  ///
  /// In en, this message translates to:
  /// **'Skip intro'**
  String get nvpIntro;

  /// No description provided for @nvpOutro.
  ///
  /// In en, this message translates to:
  /// **'Skip credits'**
  String get nvpOutro;

  /// No description provided for @nvpEarly.
  ///
  /// In en, this message translates to:
  /// **'This title requires an active Early Access plan.'**
  String get nvpEarly;

  /// No description provided for @nvpRights.
  ///
  /// In en, this message translates to:
  /// **'The provider hasn’t made this video available for playback.'**
  String get nvpRights;

  /// No description provided for @nvpRegion.
  ///
  /// In en, this message translates to:
  /// **'The provider doesn’t offer this video in your region.'**
  String get nvpRegion;

  /// No description provided for @nvpMaintenance.
  ///
  /// In en, this message translates to:
  /// **'The provider is temporarily unavailable. Try again later.'**
  String get nvpMaintenance;

  /// No description provided for @nvpExpired.
  ///
  /// In en, this message translates to:
  /// **'The playback link has expired. Retry to request a new link.'**
  String get nvpExpired;

  /// No description provided for @nvpFormat.
  ///
  /// In en, this message translates to:
  /// **'This video format can’t be played on this device.'**
  String get nvpFormat;

  /// No description provided for @nvpTimeout.
  ///
  /// In en, this message translates to:
  /// **'The video took too long to load. Check your connection or choose another source.'**
  String get nvpTimeout;

  /// No description provided for @nvpInvalid.
  ///
  /// In en, this message translates to:
  /// **'The provider returned an invalid playback link.'**
  String get nvpInvalid;

  /// No description provided for @nvpUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Couldn’t play the video. Retry or choose another source.'**
  String get nvpUnavailable;

  /// No description provided for @nvpInterrupted.
  ///
  /// In en, this message translates to:
  /// **'Your account changed. Reopen this title to continue.'**
  String get nvpInterrupted;

  /// No description provided for @nvpBuffering.
  ///
  /// In en, this message translates to:
  /// **'Buffering…'**
  String get nvpBuffering;

  /// No description provided for @nvpOptions.
  ///
  /// In en, this message translates to:
  /// **'Playback options'**
  String get nvpOptions;

  /// No description provided for @nvpBackground.
  ///
  /// In en, this message translates to:
  /// **'Keep playing in the background'**
  String get nvpBackground;

  /// No description provided for @nvpScreen.
  ///
  /// In en, this message translates to:
  /// **'Full screen'**
  String get nvpScreen;

  /// No description provided for @nvpExitScreen.
  ///
  /// In en, this message translates to:
  /// **'Exit full screen'**
  String get nvpExitScreen;

  /// No description provided for @nvpLock.
  ///
  /// In en, this message translates to:
  /// **'Lock controls'**
  String get nvpLock;

  /// No description provided for @nvpPipFailed.
  ///
  /// In en, this message translates to:
  /// **'Picture in picture is unavailable right now.'**
  String get nvpPipFailed;

  /// No description provided for @nvpOverride.
  ///
  /// In en, this message translates to:
  /// **'Only for this title'**
  String get nvpOverride;

  /// No description provided for @nvpOverrideOn.
  ///
  /// In en, this message translates to:
  /// **'Turn off to restore your global subtitle settings.'**
  String get nvpOverrideOn;

  /// No description provided for @nvpOverrideOff.
  ///
  /// In en, this message translates to:
  /// **'Changes apply to all titles without an override.'**
  String get nvpOverrideOff;

  /// No description provided for @nvpSource.
  ///
  /// In en, this message translates to:
  /// **'Playback source'**
  String get nvpSource;

  /// No description provided for @nvpAudioEmpty.
  ///
  /// In en, this message translates to:
  /// **'No audio track in this video.'**
  String get nvpAudioEmpty;

  /// No description provided for @nvpFollowing.
  ///
  /// In en, this message translates to:
  /// **'Synced to host'**
  String get nvpFollowing;

  /// No description provided for @nvpQualityFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn’t switch video quality. Choose another option.'**
  String get nvpQualityFailed;

  /// No description provided for @nvpSync.
  ///
  /// In en, this message translates to:
  /// **'Subtitle timing'**
  String get nvpSync;

  /// No description provided for @nvpSyncHelp.
  ///
  /// In en, this message translates to:
  /// **'Positive values show subtitles earlier.'**
  String get nvpSyncHelp;

  /// No description provided for @nvpBrightness.
  ///
  /// In en, this message translates to:
  /// **'Brightness'**
  String get nvpBrightness;

  /// No description provided for @readerPage.
  ///
  /// In en, this message translates to:
  /// **'Page {page}'**
  String readerPage(int page);

  /// No description provided for @readerRetryPage.
  ///
  /// In en, this message translates to:
  /// **'Retry page {page}'**
  String readerRetryPage(int page);

  /// No description provided for @readerProgress.
  ///
  /// In en, this message translates to:
  /// **'{page} of {total}'**
  String readerProgress(int page, int total);

  /// No description provided for @readerMinutes.
  ///
  /// In en, this message translates to:
  /// **'{minutes, plural, =1{1 minute} other{{minutes} minutes}}'**
  String readerMinutes(int minutes);

  /// No description provided for @readerControls.
  ///
  /// In en, this message translates to:
  /// **'Show or hide reading controls'**
  String get readerControls;

  /// No description provided for @readerLayout.
  ///
  /// In en, this message translates to:
  /// **'Reading mode'**
  String get readerLayout;

  /// No description provided for @readerHorizontal.
  ///
  /// In en, this message translates to:
  /// **'Horizontal pages'**
  String get readerHorizontal;

  /// No description provided for @readerVertical.
  ///
  /// In en, this message translates to:
  /// **'Vertical pages'**
  String get readerVertical;

  /// No description provided for @readerContinuous.
  ///
  /// In en, this message translates to:
  /// **'Continuous scroll'**
  String get readerContinuous;

  /// No description provided for @readerWebtoon.
  ///
  /// In en, this message translates to:
  /// **'Webtoon · no gaps'**
  String get readerWebtoon;

  /// No description provided for @readerSpread.
  ///
  /// In en, this message translates to:
  /// **'Two-page spread'**
  String get readerSpread;

  /// No description provided for @readerDirection.
  ///
  /// In en, this message translates to:
  /// **'Reading direction'**
  String get readerDirection;

  /// No description provided for @readerLtr.
  ///
  /// In en, this message translates to:
  /// **'Left to right'**
  String get readerLtr;

  /// No description provided for @readerRtl.
  ///
  /// In en, this message translates to:
  /// **'Right to left'**
  String get readerRtl;

  /// No description provided for @readerAuto.
  ///
  /// In en, this message translates to:
  /// **'Open the next chapter when scrolling past the end'**
  String get readerAuto;

  /// No description provided for @readerVolume.
  ///
  /// In en, this message translates to:
  /// **'Turn pages with volume buttons'**
  String get readerVolume;

  /// No description provided for @readerOrientation.
  ///
  /// In en, this message translates to:
  /// **'Orientation'**
  String get readerOrientation;

  /// No description provided for @readerSystem.
  ///
  /// In en, this message translates to:
  /// **'Follow system'**
  String get readerSystem;

  /// No description provided for @readerPortrait.
  ///
  /// In en, this message translates to:
  /// **'Portrait'**
  String get readerPortrait;

  /// No description provided for @readerLandscape.
  ///
  /// In en, this message translates to:
  /// **'Landscape'**
  String get readerLandscape;

  /// No description provided for @readerAwake.
  ///
  /// In en, this message translates to:
  /// **'Keep screen awake'**
  String get readerAwake;

  /// No description provided for @readerTimer.
  ///
  /// In en, this message translates to:
  /// **'Break reminder'**
  String get readerTimer;

  /// No description provided for @readerOff.
  ///
  /// In en, this message translates to:
  /// **'Off'**
  String get readerOff;

  /// No description provided for @readerBreak.
  ///
  /// In en, this message translates to:
  /// **'Time for a reading break.'**
  String get readerBreak;

  /// No description provided for @readerBrightness.
  ///
  /// In en, this message translates to:
  /// **'Screen brightness'**
  String get readerBrightness;

  /// No description provided for @readerNight.
  ///
  /// In en, this message translates to:
  /// **'Dim artwork for night reading'**
  String get readerNight;

  /// No description provided for @readerPaper.
  ///
  /// In en, this message translates to:
  /// **'Background'**
  String get readerPaper;

  /// No description provided for @readerWhite.
  ///
  /// In en, this message translates to:
  /// **'White'**
  String get readerWhite;

  /// No description provided for @readerBlack.
  ///
  /// In en, this message translates to:
  /// **'Black'**
  String get readerBlack;

  /// No description provided for @readerWarm.
  ///
  /// In en, this message translates to:
  /// **'Warm paper'**
  String get readerWarm;

  /// No description provided for @readerSpacing.
  ///
  /// In en, this message translates to:
  /// **'Page spacing'**
  String get readerSpacing;

  /// No description provided for @readerCrop.
  ///
  /// In en, this message translates to:
  /// **'Trim white margins'**
  String get readerCrop;

  /// No description provided for @readerResolution.
  ///
  /// In en, this message translates to:
  /// **'Image resolution'**
  String get readerResolution;

  /// No description provided for @readerEconomical.
  ///
  /// In en, this message translates to:
  /// **'Save memory'**
  String get readerEconomical;

  /// No description provided for @readerAutomatic.
  ///
  /// In en, this message translates to:
  /// **'Automatic'**
  String get readerAutomatic;

  /// No description provided for @readerHigh.
  ///
  /// In en, this message translates to:
  /// **'High detail'**
  String get readerHigh;

  /// No description provided for @readerGestures.
  ///
  /// In en, this message translates to:
  /// **'Pinch or double-tap to zoom. Tap the center to hide controls. Tap the sides to turn pages, or the top and bottom in vertical modes.'**
  String get readerGestures;

  /// No description provided for @readerOptions.
  ///
  /// In en, this message translates to:
  /// **'Reader settings'**
  String get readerOptions;

  /// No description provided for @readerPrevious.
  ///
  /// In en, this message translates to:
  /// **'Previous chapter'**
  String get readerPrevious;

  /// No description provided for @readerNext.
  ///
  /// In en, this message translates to:
  /// **'Next chapter'**
  String get readerNext;

  /// No description provided for @readerBack.
  ///
  /// In en, this message translates to:
  /// **'Previous page'**
  String get readerBack;

  /// No description provided for @readerForward.
  ///
  /// In en, this message translates to:
  /// **'Next page'**
  String get readerForward;

  /// No description provided for @readerBookmark.
  ///
  /// In en, this message translates to:
  /// **'Bookmark this page'**
  String get readerBookmark;

  /// No description provided for @readerRemoveMark.
  ///
  /// In en, this message translates to:
  /// **'Remove page bookmark'**
  String get readerRemoveMark;

  /// No description provided for @readerMarks.
  ///
  /// In en, this message translates to:
  /// **'Bookmarked pages'**
  String get readerMarks;

  /// No description provided for @readerChapters.
  ///
  /// In en, this message translates to:
  /// **'Chapter list'**
  String get readerChapters;

  /// No description provided for @readerLoadMore.
  ///
  /// In en, this message translates to:
  /// **'Load more chapters'**
  String get readerLoadMore;

  /// No description provided for @readerInfo.
  ///
  /// In en, this message translates to:
  /// **'Source and credits'**
  String get readerInfo;

  /// No description provided for @readerLocal.
  ///
  /// In en, this message translates to:
  /// **'Downloaded chapter'**
  String get readerLocal;

  /// No description provided for @readerFull.
  ///
  /// In en, this message translates to:
  /// **'Read fullscreen'**
  String get readerFull;

  /// No description provided for @readerRestore.
  ///
  /// In en, this message translates to:
  /// **'Show controls'**
  String get readerRestore;

  /// No description provided for @readerRetry.
  ///
  /// In en, this message translates to:
  /// **'Try again'**
  String get readerRetry;

  /// No description provided for @readerError.
  ///
  /// In en, this message translates to:
  /// **'Couldn’t open this chapter. Check your connection or try again later.'**
  String get readerError;

  /// No description provided for @readerRights.
  ///
  /// In en, this message translates to:
  /// **'This chapter is not available to read in Nova.'**
  String get readerRights;

  /// No description provided for @readerMissing.
  ///
  /// In en, this message translates to:
  /// **'This download is missing or expired. Download the chapter again to read offline.'**
  String get readerMissing;

  /// No description provided for @readerExpired.
  ///
  /// In en, this message translates to:
  /// **'Access to this chapter has expired. Refresh to check availability.'**
  String get readerExpired;

  /// No description provided for @readerAccount.
  ///
  /// In en, this message translates to:
  /// **'The active profile changed. Reopen the reader to continue.'**
  String get readerAccount;

  /// No description provided for @readerSaveFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn’t save your reading data.'**
  String get readerSaveFailed;

  /// No description provided for @readerDeviceFailed.
  ///
  /// In en, this message translates to:
  /// **'Your device couldn’t apply this setting.'**
  String get readerDeviceFailed;

  /// No description provided for @readerPageError.
  ///
  /// In en, this message translates to:
  /// **'Some pages couldn’t be loaded. Tap the failed page to retry.'**
  String get readerPageError;

  /// No description provided for @readerEnd.
  ///
  /// In en, this message translates to:
  /// **'End of chapter'**
  String get readerEnd;

  /// No description provided for @readerResetZoom.
  ///
  /// In en, this message translates to:
  /// **'Reset zoom'**
  String get readerResetZoom;

  /// No description provided for @offlineLibrary.
  ///
  /// In en, this message translates to:
  /// **'Offline library'**
  String get offlineLibrary;

  /// No description provided for @offlineSave.
  ///
  /// In en, this message translates to:
  /// **'Save offline'**
  String get offlineSave;

  /// No description provided for @offlineQueue.
  ///
  /// In en, this message translates to:
  /// **'Queue'**
  String get offlineQueue;

  /// No description provided for @offlineSelected.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{Download 1 item} other{Download {count} items}}'**
  String offlineSelected(int count);

  /// No description provided for @offlineAdded.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{1 download queued} other{{count} downloads queued}}'**
  String offlineAdded(int count);

  /// No description provided for @offlineSaved.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{1 item ready offline} other{{count} items ready offline}}'**
  String offlineSaved(int count);

  /// No description provided for @offlineFailed.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{1 download failed} other{{count} downloads failed}}'**
  String offlineFailed(int count);

  /// No description provided for @offlineSelectAll.
  ///
  /// In en, this message translates to:
  /// **'Select all available'**
  String get offlineSelectAll;

  /// No description provided for @offlineEmpty.
  ///
  /// In en, this message translates to:
  /// **'Choose Save offline on a film, episode or chapter that allows downloads.'**
  String get offlineEmpty;

  /// No description provided for @offlineQueued.
  ///
  /// In en, this message translates to:
  /// **'Queued'**
  String get offlineQueued;

  /// No description provided for @offlineRunning.
  ///
  /// In en, this message translates to:
  /// **'Downloading'**
  String get offlineRunning;

  /// No description provided for @offlinePaused.
  ///
  /// In en, this message translates to:
  /// **'Paused'**
  String get offlinePaused;

  /// No description provided for @offlineRemoving.
  ///
  /// In en, this message translates to:
  /// **'Removing…'**
  String get offlineRemoving;

  /// No description provided for @offlineRemoved.
  ///
  /// In en, this message translates to:
  /// **'The offline copy is missing or expired.'**
  String get offlineRemoved;

  /// No description provided for @offlineQuality.
  ///
  /// In en, this message translates to:
  /// **'Video quality'**
  String get offlineQuality;

  /// No description provided for @offlineProviderQuality.
  ///
  /// In en, this message translates to:
  /// **'Provider quality'**
  String get offlineProviderQuality;

  /// No description provided for @offlineQualityNote.
  ///
  /// In en, this message translates to:
  /// **'Quality and size are for the first selected episode. Other episodes must offer the same resolution.'**
  String get offlineQualityNote;

  /// No description provided for @offlineQualityUnavailable.
  ///
  /// In en, this message translates to:
  /// **'This quality is unavailable. Choose another quality from the title page.'**
  String get offlineQualityUnavailable;

  /// No description provided for @offlineRights.
  ///
  /// In en, this message translates to:
  /// **'This provider does not allow an offline copy.'**
  String get offlineRights;

  /// No description provided for @offlineExpires.
  ///
  /// In en, this message translates to:
  /// **'Available until {date}'**
  String offlineExpires(String date);

  /// No description provided for @offlineInvalid.
  ///
  /// In en, this message translates to:
  /// **'Incomplete or unsupported file. Retry to get a fresh copy.'**
  String get offlineInvalid;

  /// No description provided for @offlineUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Could not reach the source. Check your connection and retry.'**
  String get offlineUnavailable;

  /// No description provided for @offlineSpace.
  ///
  /// In en, this message translates to:
  /// **'Not enough space. Remove a download and retry.'**
  String get offlineSpace;

  /// No description provided for @offlineStorage.
  ///
  /// In en, this message translates to:
  /// **'Cannot access downloads on this device.'**
  String get offlineStorage;

  /// No description provided for @offlineSettings.
  ///
  /// In en, this message translates to:
  /// **'Download settings'**
  String get offlineSettings;

  /// No description provided for @offlineLimit.
  ///
  /// In en, this message translates to:
  /// **'Simultaneous downloads'**
  String get offlineLimit;

  /// No description provided for @offlineWifi.
  ///
  /// In en, this message translates to:
  /// **'Wi-Fi only'**
  String get offlineWifi;

  /// No description provided for @offlineWaitWifi.
  ///
  /// In en, this message translates to:
  /// **'Waiting for Wi-Fi'**
  String get offlineWaitWifi;

  /// No description provided for @offlineWaitForeground.
  ///
  /// In en, this message translates to:
  /// **'Paused in the background'**
  String get offlineWaitForeground;

  /// No description provided for @offlinePolicy.
  ///
  /// In en, this message translates to:
  /// **'Data saver, low bandwidth mode and background download preferences apply. Expired copies are removed automatically.'**
  String get offlinePolicy;

  /// No description provided for @offlineUsed.
  ///
  /// In en, this message translates to:
  /// **'{size} on this device'**
  String offlineUsed(String size);

  /// No description provided for @offlinePending.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{1 in the queue} other{{count} in the queue}}'**
  String offlinePending(int count);

  /// No description provided for @offlineDelete.
  ///
  /// In en, this message translates to:
  /// **'Remove this copy?'**
  String get offlineDelete;

  /// No description provided for @offlineCancel.
  ///
  /// In en, this message translates to:
  /// **'Cancel this download?'**
  String get offlineCancel;

  /// No description provided for @offlineDeleteSize.
  ///
  /// In en, this message translates to:
  /// **'This frees {size}. Your history and progress are kept.'**
  String offlineDeleteSize(String size);

  /// No description provided for @offlineClear.
  ///
  /// In en, this message translates to:
  /// **'Remove all saved copies'**
  String get offlineClear;

  /// No description provided for @offlineCredits.
  ///
  /// In en, this message translates to:
  /// **'Source and license'**
  String get offlineCredits;

  /// No description provided for @offlineMissingCaption.
  ///
  /// In en, this message translates to:
  /// **'Some subtitle tracks were unavailable.'**
  String get offlineMissingCaption;

  /// No description provided for @offlineMinutes.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{1 min left} other{{count} min left}}'**
  String offlineMinutes(int count);

  /// No description provided for @offlineHold.
  ///
  /// In en, this message translates to:
  /// **'Keep download'**
  String get offlineHold;

  /// No description provided for @offlineRate.
  ///
  /// In en, this message translates to:
  /// **'{size}/s'**
  String offlineRate(String size);

  /// No description provided for @nsSeasonal.
  ///
  /// In en, this message translates to:
  /// **'National day badges'**
  String get nsSeasonal;

  /// No description provided for @nsDataLimit.
  ///
  /// In en, this message translates to:
  /// **'Disabled by data saving settings'**
  String get nsDataLimit;

  /// No description provided for @nsNova2027.
  ///
  /// In en, this message translates to:
  /// **'Nova 2027'**
  String get nsNova2027;

  /// No description provided for @nsChat.
  ///
  /// In en, this message translates to:
  /// **'Chat settings'**
  String get nsChat;

  /// No description provided for @nsVoiceVideo.
  ///
  /// In en, this message translates to:
  /// **'Voice and video'**
  String get nsVoiceVideo;

  /// No description provided for @nsSendOnEnter.
  ///
  /// In en, this message translates to:
  /// **'Send with Enter'**
  String get nsSendOnEnter;

  /// No description provided for @nsAutoDraft.
  ///
  /// In en, this message translates to:
  /// **'Save drafts'**
  String get nsAutoDraft;

  /// No description provided for @nsTyping.
  ///
  /// In en, this message translates to:
  /// **'Show my typing indicator'**
  String get nsTyping;

  /// No description provided for @nsSwipeReply.
  ///
  /// In en, this message translates to:
  /// **'Swipe to reply'**
  String get nsSwipeReply;

  /// No description provided for @nsKeepArchived.
  ///
  /// In en, this message translates to:
  /// **'Keep chats archived'**
  String get nsKeepArchived;

  /// No description provided for @nsDoubleTap.
  ///
  /// In en, this message translates to:
  /// **'Double-tap to react'**
  String get nsDoubleTap;

  /// No description provided for @nsAutoVoice.
  ///
  /// In en, this message translates to:
  /// **'Play the next voice message'**
  String get nsAutoVoice;

  /// No description provided for @nsAutoGif.
  ///
  /// In en, this message translates to:
  /// **'Play GIFs automatically'**
  String get nsAutoGif;

  /// No description provided for @nsAnimateStickers.
  ///
  /// In en, this message translates to:
  /// **'Play animated stickers'**
  String get nsAnimateStickers;

  /// No description provided for @nsLinkPreview.
  ///
  /// In en, this message translates to:
  /// **'Show link previews'**
  String get nsLinkPreview;

  /// No description provided for @nsShowUnread.
  ///
  /// In en, this message translates to:
  /// **'Show unread counts'**
  String get nsShowUnread;

  /// No description provided for @nsQuickReaction.
  ///
  /// In en, this message translates to:
  /// **'Quick reaction'**
  String get nsQuickReaction;

  /// No description provided for @nsOneEmoji.
  ///
  /// In en, this message translates to:
  /// **'Choose one emoji.'**
  String get nsOneEmoji;

  /// No description provided for @nsSwipeRight.
  ///
  /// In en, this message translates to:
  /// **'Short swipe to end'**
  String get nsSwipeRight;

  /// No description provided for @nsSwipeRightFull.
  ///
  /// In en, this message translates to:
  /// **'Full swipe to end'**
  String get nsSwipeRightFull;

  /// No description provided for @nsSwipeLeft.
  ///
  /// In en, this message translates to:
  /// **'Short swipe to start'**
  String get nsSwipeLeft;

  /// No description provided for @nsSwipeLeftFull.
  ///
  /// In en, this message translates to:
  /// **'Full swipe to start'**
  String get nsSwipeLeftFull;

  /// No description provided for @nsSwipeGroup.
  ///
  /// In en, this message translates to:
  /// **'Conversation gestures'**
  String get nsSwipeGroup;

  /// No description provided for @nsReadToggle.
  ///
  /// In en, this message translates to:
  /// **'Mark read or unread'**
  String get nsReadToggle;

  /// No description provided for @nsMedia.
  ///
  /// In en, this message translates to:
  /// **'Media and links'**
  String get nsMedia;

  /// No description provided for @nsCompose.
  ///
  /// In en, this message translates to:
  /// **'Writing messages'**
  String get nsCompose;

  /// No description provided for @nsResetBody.
  ///
  /// In en, this message translates to:
  /// **'Restore the defaults for this section? Other preferences will stay as they are.'**
  String get nsResetBody;

  /// No description provided for @nsOverride.
  ///
  /// In en, this message translates to:
  /// **'Only this conversation'**
  String get nsOverride;

  /// No description provided for @nsOverrideHint.
  ///
  /// In en, this message translates to:
  /// **'Changes here apply only to this chat. Reset to inherit your account preferences.'**
  String get nsOverrideHint;

  /// No description provided for @nsInherit.
  ///
  /// In en, this message translates to:
  /// **'Use account settings'**
  String get nsInherit;

  /// No description provided for @nsUseDefault.
  ///
  /// In en, this message translates to:
  /// **'Use default'**
  String get nsUseDefault;

  /// No description provided for @nsNotifications.
  ///
  /// In en, this message translates to:
  /// **'Allow notifications'**
  String get nsNotifications;

  /// No description provided for @nsDirectNotifications.
  ///
  /// In en, this message translates to:
  /// **'Private messages'**
  String get nsDirectNotifications;

  /// No description provided for @nsGroupNotifications.
  ///
  /// In en, this message translates to:
  /// **'Groups'**
  String get nsGroupNotifications;

  /// No description provided for @nsCommunityNotifications.
  ///
  /// In en, this message translates to:
  /// **'Communities'**
  String get nsCommunityNotifications;

  /// No description provided for @nsClanNotifications.
  ///
  /// In en, this message translates to:
  /// **'Clans'**
  String get nsClanNotifications;

  /// No description provided for @nsCallNotifications.
  ///
  /// In en, this message translates to:
  /// **'Incoming calls'**
  String get nsCallNotifications;

  /// No description provided for @nsVoiceCallNotifications.
  ///
  /// In en, this message translates to:
  /// **'Voice calls'**
  String get nsVoiceCallNotifications;

  /// No description provided for @nsVideoCallNotifications.
  ///
  /// In en, this message translates to:
  /// **'Video calls'**
  String get nsVideoCallNotifications;

  /// No description provided for @nsNotifyMentions.
  ///
  /// In en, this message translates to:
  /// **'Mentions'**
  String get nsNotifyMentions;

  /// No description provided for @nsNotifyReplies.
  ///
  /// In en, this message translates to:
  /// **'Replies'**
  String get nsNotifyReplies;

  /// No description provided for @nsNotifyReactions.
  ///
  /// In en, this message translates to:
  /// **'Reactions'**
  String get nsNotifyReactions;

  /// No description provided for @nsMentionsOnly.
  ///
  /// In en, this message translates to:
  /// **'Only notify for mentions'**
  String get nsMentionsOnly;

  /// No description provided for @nsRequestNotifications.
  ///
  /// In en, this message translates to:
  /// **'Message requests'**
  String get nsRequestNotifications;

  /// No description provided for @nsFriendNotifications.
  ///
  /// In en, this message translates to:
  /// **'Friend requests'**
  String get nsFriendNotifications;

  /// No description provided for @nsSound.
  ///
  /// In en, this message translates to:
  /// **'Sound'**
  String get nsSound;

  /// No description provided for @nsNotificationTone.
  ///
  /// In en, this message translates to:
  /// **'Notification sound'**
  String get nsNotificationTone;

  /// No description provided for @nsRingtone.
  ///
  /// In en, this message translates to:
  /// **'Ringtone'**
  String get nsRingtone;

  /// No description provided for @nsAlarm.
  ///
  /// In en, this message translates to:
  /// **'Alarm'**
  String get nsAlarm;

  /// No description provided for @nsVibration.
  ///
  /// In en, this message translates to:
  /// **'Vibration'**
  String get nsVibration;

  /// No description provided for @nsVibrationPattern.
  ///
  /// In en, this message translates to:
  /// **'Vibration pattern'**
  String get nsVibrationPattern;

  /// No description provided for @nsShort.
  ///
  /// In en, this message translates to:
  /// **'Short'**
  String get nsShort;

  /// No description provided for @nsDouble.
  ///
  /// In en, this message translates to:
  /// **'Double'**
  String get nsDouble;

  /// No description provided for @nsChatPreview.
  ///
  /// In en, this message translates to:
  /// **'Preview messages'**
  String get nsChatPreview;

  /// No description provided for @nsHidePreview.
  ///
  /// In en, this message translates to:
  /// **'Hide content on lock screen'**
  String get nsHidePreview;

  /// No description provided for @nsBadge.
  ///
  /// In en, this message translates to:
  /// **'App icon badge'**
  String get nsBadge;

  /// No description provided for @nsInAppSounds.
  ///
  /// In en, this message translates to:
  /// **'In-app sounds'**
  String get nsInAppSounds;

  /// No description provided for @nsDoNotDisturb.
  ///
  /// In en, this message translates to:
  /// **'Do not disturb'**
  String get nsDoNotDisturb;

  /// No description provided for @nsQuietHours.
  ///
  /// In en, this message translates to:
  /// **'Scheduled quiet hours'**
  String get nsQuietHours;

  /// No description provided for @nsQuietStart.
  ///
  /// In en, this message translates to:
  /// **'Starts at'**
  String get nsQuietStart;

  /// No description provided for @nsQuietEnd.
  ///
  /// In en, this message translates to:
  /// **'Ends at'**
  String get nsQuietEnd;

  /// No description provided for @nsDeviceNotifications.
  ///
  /// In en, this message translates to:
  /// **'Device notification settings'**
  String get nsDeviceNotifications;

  /// No description provided for @nsCustomDuration.
  ///
  /// In en, this message translates to:
  /// **'Custom duration'**
  String get nsCustomDuration;

  /// No description provided for @nsMuteMinutes.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one {1 minute} other {{count} minutes}}'**
  String nsMuteMinutes(int count);

  /// No description provided for @nsMuteHour.
  ///
  /// In en, this message translates to:
  /// **'1 hour'**
  String get nsMuteHour;

  /// No description provided for @nsMuteUntil.
  ///
  /// In en, this message translates to:
  /// **'Muted until {date}, {time}'**
  String nsMuteUntil(DateTime date, DateTime time);

  /// No description provided for @nsMinuteInput.
  ///
  /// In en, this message translates to:
  /// **'Minutes (1–525,600)'**
  String get nsMinuteInput;

  /// No description provided for @nsInvalidDuration.
  ///
  /// In en, this message translates to:
  /// **'Enter a time from 1 minute to 365 days.'**
  String get nsInvalidDuration;

  /// No description provided for @nsExceptions.
  ///
  /// In en, this message translates to:
  /// **'Exceptions'**
  String get nsExceptions;

  /// No description provided for @nsExceptionHint.
  ///
  /// In en, this message translates to:
  /// **'Never allow takes priority. Blocked users stay blocked.'**
  String get nsExceptionHint;

  /// No description provided for @nsAlwaysAllow.
  ///
  /// In en, this message translates to:
  /// **'Always allow'**
  String get nsAlwaysAllow;

  /// No description provided for @nsNeverAllow.
  ///
  /// In en, this message translates to:
  /// **'Never allow'**
  String get nsNeverAllow;

  /// No description provided for @nsEveryone.
  ///
  /// In en, this message translates to:
  /// **'Everyone'**
  String get nsEveryone;

  /// No description provided for @nsFriendsOnly.
  ///
  /// In en, this message translates to:
  /// **'Friends only'**
  String get nsFriendsOnly;

  /// No description provided for @nsMutual.
  ///
  /// In en, this message translates to:
  /// **'People with mutual friends'**
  String get nsMutual;

  /// No description provided for @nsSelected.
  ///
  /// In en, this message translates to:
  /// **'Selected contacts'**
  String get nsSelected;

  /// No description provided for @nsNobody.
  ///
  /// In en, this message translates to:
  /// **'Nobody'**
  String get nsNobody;

  /// No description provided for @nsContactCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =0 {No contacts} one {1 contact} other {{count} contacts}}'**
  String nsContactCount(int count);

  /// No description provided for @nsContactSearch.
  ///
  /// In en, this message translates to:
  /// **'Name, username or UID'**
  String get nsContactSearch;

  /// No description provided for @nsSelectHint.
  ///
  /// In en, this message translates to:
  /// **'Choose trusted contacts. To remove someone, deselect their name.'**
  String get nsSelectHint;

  /// No description provided for @nsNoContacts.
  ///
  /// In en, this message translates to:
  /// **'No contacts found'**
  String get nsNoContacts;

  /// No description provided for @nsContactsFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn’t load contacts.'**
  String get nsContactsFailed;

  /// No description provided for @nsRecentFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn’t update recent settings on this device.'**
  String get nsRecentFailed;

  /// No description provided for @nsAvatarPrivacy.
  ///
  /// In en, this message translates to:
  /// **'Profile photo'**
  String get nsAvatarPrivacy;

  /// No description provided for @nsBannerPrivacy.
  ///
  /// In en, this message translates to:
  /// **'Profile banner'**
  String get nsBannerPrivacy;

  /// No description provided for @nsBioPrivacy.
  ///
  /// In en, this message translates to:
  /// **'Bio'**
  String get nsBioPrivacy;

  /// No description provided for @nsActivityPrivacy.
  ///
  /// In en, this message translates to:
  /// **'Activity and status'**
  String get nsActivityPrivacy;

  /// No description provided for @nsLastSeenPrivacy.
  ///
  /// In en, this message translates to:
  /// **'Last seen'**
  String get nsLastSeenPrivacy;

  /// No description provided for @nsOnlinePrivacy.
  ///
  /// In en, this message translates to:
  /// **'Online status'**
  String get nsOnlinePrivacy;

  /// No description provided for @nsWatchingPrivacy.
  ///
  /// In en, this message translates to:
  /// **'Currently watching'**
  String get nsWatchingPrivacy;

  /// No description provided for @nsListeningPrivacy.
  ///
  /// In en, this message translates to:
  /// **'Currently listening'**
  String get nsListeningPrivacy;

  /// No description provided for @nsWorldPrivacy.
  ///
  /// In en, this message translates to:
  /// **'Nova World activity'**
  String get nsWorldPrivacy;

  /// No description provided for @nsFriendsPrivacy.
  ///
  /// In en, this message translates to:
  /// **'Friends list'**
  String get nsFriendsPrivacy;

  /// No description provided for @nsBoardPrivacy.
  ///
  /// In en, this message translates to:
  /// **'Profile board'**
  String get nsBoardPrivacy;

  /// No description provided for @nsWishlistPrivacy.
  ///
  /// In en, this message translates to:
  /// **'Wishlist'**
  String get nsWishlistPrivacy;

  /// No description provided for @nsAchievementPrivacy.
  ///
  /// In en, this message translates to:
  /// **'Achievements'**
  String get nsAchievementPrivacy;

  /// No description provided for @nsConnectionsPrivacy.
  ///
  /// In en, this message translates to:
  /// **'Connected accounts'**
  String get nsConnectionsPrivacy;

  /// No description provided for @nsProfileInfo.
  ///
  /// In en, this message translates to:
  /// **'Profile visibility'**
  String get nsProfileInfo;

  /// No description provided for @nsCommunication.
  ///
  /// In en, this message translates to:
  /// **'Who can interact with me'**
  String get nsCommunication;

  /// No description provided for @nsMessagePrivacy.
  ///
  /// In en, this message translates to:
  /// **'Send messages'**
  String get nsMessagePrivacy;

  /// No description provided for @nsCallPrivacy.
  ///
  /// In en, this message translates to:
  /// **'Make voice calls'**
  String get nsCallPrivacy;

  /// No description provided for @nsVideoCallPrivacy.
  ///
  /// In en, this message translates to:
  /// **'Make video calls'**
  String get nsVideoCallPrivacy;

  /// No description provided for @nsFriendPrivacy.
  ///
  /// In en, this message translates to:
  /// **'Send friend requests'**
  String get nsFriendPrivacy;

  /// No description provided for @nsInvitePrivacy.
  ///
  /// In en, this message translates to:
  /// **'Add me to groups'**
  String get nsInvitePrivacy;

  /// No description provided for @nsCommunityInvitePrivacy.
  ///
  /// In en, this message translates to:
  /// **'Invite me to communities'**
  String get nsCommunityInvitePrivacy;

  /// No description provided for @nsClanInvitePrivacy.
  ///
  /// In en, this message translates to:
  /// **'Invite me to clans'**
  String get nsClanInvitePrivacy;

  /// No description provided for @nsForwardPrivacy.
  ///
  /// In en, this message translates to:
  /// **'Forward my messages'**
  String get nsForwardPrivacy;

  /// No description provided for @nsMentionPrivacy.
  ///
  /// In en, this message translates to:
  /// **'Mention me'**
  String get nsMentionPrivacy;

  /// No description provided for @nsSendReadReceipts.
  ///
  /// In en, this message translates to:
  /// **'Send read receipts'**
  String get nsSendReadReceipts;

  /// No description provided for @nsAudioOutput.
  ///
  /// In en, this message translates to:
  /// **'Default audio output'**
  String get nsAudioOutput;

  /// No description provided for @nsEarpiece.
  ///
  /// In en, this message translates to:
  /// **'Earpiece'**
  String get nsEarpiece;

  /// No description provided for @nsBluetooth.
  ///
  /// In en, this message translates to:
  /// **'Bluetooth'**
  String get nsBluetooth;

  /// No description provided for @nsCameraQuality.
  ///
  /// In en, this message translates to:
  /// **'Video quality'**
  String get nsCameraQuality;

  /// No description provided for @nsAuto.
  ///
  /// In en, this message translates to:
  /// **'Automatic'**
  String get nsAuto;

  /// No description provided for @nsResolution.
  ///
  /// In en, this message translates to:
  /// **'{height}p'**
  String nsResolution(int height);

  /// No description provided for @nsCameraFacing.
  ///
  /// In en, this message translates to:
  /// **'Default camera'**
  String get nsCameraFacing;

  /// No description provided for @nsFront.
  ///
  /// In en, this message translates to:
  /// **'Front'**
  String get nsFront;

  /// No description provided for @nsBack.
  ///
  /// In en, this message translates to:
  /// **'Rear'**
  String get nsBack;

  /// No description provided for @nsNoiseSuppression.
  ///
  /// In en, this message translates to:
  /// **'Noise suppression'**
  String get nsNoiseSuppression;

  /// No description provided for @nsEchoCancellation.
  ///
  /// In en, this message translates to:
  /// **'Echo cancellation'**
  String get nsEchoCancellation;

  /// No description provided for @nsAutoGain.
  ///
  /// In en, this message translates to:
  /// **'Automatic gain control'**
  String get nsAutoGain;

  /// No description provided for @nsReduceCallData.
  ///
  /// In en, this message translates to:
  /// **'Use less data for calls'**
  String get nsReduceCallData;

  /// No description provided for @nsMediaTest.
  ///
  /// In en, this message translates to:
  /// **'Test microphone and camera'**
  String get nsMediaTest;

  /// No description provided for @nsTestHint.
  ///
  /// In en, this message translates to:
  /// **'Only visible on this device. No recordings are saved or uploaded.'**
  String get nsTestHint;

  /// No description provided for @nsMicrophone.
  ///
  /// In en, this message translates to:
  /// **'Microphone level'**
  String get nsMicrophone;

  /// No description provided for @nsStartTest.
  ///
  /// In en, this message translates to:
  /// **'Start test'**
  String get nsStartTest;

  /// No description provided for @nsStopTest.
  ///
  /// In en, this message translates to:
  /// **'Stop test'**
  String get nsStopTest;

  /// No description provided for @nsTestError.
  ///
  /// In en, this message translates to:
  /// **'Cannot start the test. Check your camera and microphone permissions.'**
  String get nsTestError;

  /// No description provided for @nsChannelHint.
  ///
  /// In en, this message translates to:
  /// **'The device may override sounds and vibration for each notification channel.'**
  String get nsChannelHint;

  /// No description provided for @nsOfflinePending.
  ///
  /// In en, this message translates to:
  /// **'Changes saved on this device. Waiting to sync.'**
  String get nsOfflinePending;

  /// No description provided for @nsSettingsSyncFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn’t refresh settings. Showing the last saved values.'**
  String get nsSettingsSyncFailed;

  /// No description provided for @nsOfflineFailed.
  ///
  /// In en, this message translates to:
  /// **'The server rejected the changes. Previous settings were restored.'**
  String get nsOfflineFailed;

  /// No description provided for @nsChatFolders.
  ///
  /// In en, this message translates to:
  /// **'Chat folders'**
  String get nsChatFolders;

  /// No description provided for @nsBehaviorRead.
  ///
  /// In en, this message translates to:
  /// **'Read receipts'**
  String get nsBehaviorRead;

  /// No description provided for @nsCategories.
  ///
  /// In en, this message translates to:
  /// **'Categories'**
  String get nsCategories;

  /// No description provided for @ahRecent.
  ///
  /// In en, this message translates to:
  /// **'Recently used'**
  String get ahRecent;

  /// No description provided for @ahSuggested.
  ///
  /// In en, this message translates to:
  /// **'Suggested settings'**
  String get ahSuggested;

  /// No description provided for @ahAbout.
  ///
  /// In en, this message translates to:
  /// **'About NChat'**
  String get ahAbout;

  /// No description provided for @ahCenter.
  ///
  /// In en, this message translates to:
  /// **'Notification center'**
  String get ahCenter;

  /// No description provided for @ahIssues.
  ///
  /// In en, this message translates to:
  /// **'Report a problem'**
  String get ahIssues;

  /// No description provided for @ahLogs.
  ///
  /// In en, this message translates to:
  /// **'Review and save diagnostic logs'**
  String get ahLogs;

  /// No description provided for @ahChatSupport.
  ///
  /// In en, this message translates to:
  /// **'Talk to the support team'**
  String get ahChatSupport;

  /// No description provided for @ahPrivacy.
  ///
  /// In en, this message translates to:
  /// **'Profile visibility, messages and calls'**
  String get ahPrivacy;

  /// No description provided for @ahPremium.
  ///
  /// In en, this message translates to:
  /// **'Premium'**
  String get ahPremium;

  /// No description provided for @ahSyncing.
  ///
  /// In en, this message translates to:
  /// **'Waiting to sync'**
  String get ahSyncing;

  /// No description provided for @ahStorageData.
  ///
  /// In en, this message translates to:
  /// **'Storage & data'**
  String get ahStorageData;

  /// No description provided for @ahAppearance.
  ///
  /// In en, this message translates to:
  /// **'Themes, wallpapers and message bubbles'**
  String get ahAppearance;

  /// No description provided for @ahWallpaper.
  ///
  /// In en, this message translates to:
  /// **'Chat wallpaper'**
  String get ahWallpaper;

  /// No description provided for @ahWallpaperHelp.
  ///
  /// In en, this message translates to:
  /// **'Gallery, color, patterns and backgrounds'**
  String get ahWallpaperHelp;

  /// No description provided for @ahBubbles.
  ///
  /// In en, this message translates to:
  /// **'Chat bubbles'**
  String get ahBubbles;

  /// No description provided for @ahBubblesHelp.
  ///
  /// In en, this message translates to:
  /// **'Message color, shape, spacing and opacity'**
  String get ahBubblesHelp;

  /// No description provided for @ahLibrary.
  ///
  /// In en, this message translates to:
  /// **'Saved themes'**
  String get ahLibrary;

  /// No description provided for @ahLibraryHelp.
  ///
  /// In en, this message translates to:
  /// **'Import, export and manage themes'**
  String get ahLibraryHelp;

  /// No description provided for @ahVoice.
  ///
  /// In en, this message translates to:
  /// **'Voice & video'**
  String get ahVoice;

  /// No description provided for @ahVoiceHelp.
  ///
  /// In en, this message translates to:
  /// **'Microphone, camera and audio output'**
  String get ahVoiceHelp;

  /// No description provided for @ahLimit.
  ///
  /// In en, this message translates to:
  /// **'Cache limit: {count} MB'**
  String ahLimit(int count);

  /// No description provided for @ahData.
  ///
  /// In en, this message translates to:
  /// **'Data usage'**
  String get ahData;

  /// No description provided for @ahDataSaver.
  ///
  /// In en, this message translates to:
  /// **'Data saver'**
  String get ahDataSaver;

  /// No description provided for @ahCacheHelp.
  ///
  /// In en, this message translates to:
  /// **'Downloads, media and cleanup'**
  String get ahCacheHelp;

  /// No description provided for @ahNetwork.
  ///
  /// In en, this message translates to:
  /// **'Wi-Fi, mobile data, roaming and auto-download'**
  String get ahNetwork;

  /// No description provided for @ahLanguage.
  ///
  /// In en, this message translates to:
  /// **'Language & region'**
  String get ahLanguage;

  /// No description provided for @ahUid.
  ///
  /// In en, this message translates to:
  /// **'Nova user ID'**
  String get ahUid;

  /// No description provided for @ahPerformanceAccessibility.
  ///
  /// In en, this message translates to:
  /// **'Performance & Accessibility'**
  String get ahPerformanceAccessibility;

  /// No description provided for @ahPerformanceSummary.
  ///
  /// In en, this message translates to:
  /// **'Performance mode, text size, motion and touch feedback'**
  String get ahPerformanceSummary;

  /// No description provided for @ahPerformanceMode.
  ///
  /// In en, this message translates to:
  /// **'Performance mode'**
  String get ahPerformanceMode;

  /// No description provided for @ahPerformanceDevice.
  ///
  /// In en, this message translates to:
  /// **'Only on this device. Your accessibility settings always take priority.'**
  String get ahPerformanceDevice;

  /// No description provided for @ahPerformanceAuto.
  ///
  /// In en, this message translates to:
  /// **'Adjusts effects and media loading to memory, battery and frame rate.'**
  String get ahPerformanceAuto;

  /// No description provided for @ahPerformanceActive.
  ///
  /// In en, this message translates to:
  /// **'Current mode: {mode}'**
  String ahPerformanceActive(String mode);

  /// No description provided for @ahLite.
  ///
  /// In en, this message translates to:
  /// **'Lite'**
  String get ahLite;

  /// No description provided for @ahLiteHelp.
  ///
  /// In en, this message translates to:
  /// **'Tap to play stickers. Use static decorations and load less media in advance.'**
  String get ahLiteHelp;

  /// No description provided for @ahBalanced.
  ///
  /// In en, this message translates to:
  /// **'Balanced'**
  String get ahBalanced;

  /// No description provided for @ahBalancedHelp.
  ///
  /// In en, this message translates to:
  /// **'Play visible stickers and limit decorative effects.'**
  String get ahBalancedHelp;

  /// No description provided for @ahHighHelp.
  ///
  /// In en, this message translates to:
  /// **'Show full effects and load more media in advance.'**
  String get ahHighHelp;

  /// No description provided for @ahDisableAnimations.
  ///
  /// In en, this message translates to:
  /// **'Disable animations'**
  String get ahDisableAnimations;

  /// No description provided for @ahSpeed.
  ///
  /// In en, this message translates to:
  /// **'Animation speed'**
  String get ahSpeed;

  /// No description provided for @ahReading.
  ///
  /// In en, this message translates to:
  /// **'Reading & visibility'**
  String get ahReading;

  /// No description provided for @ahLarge.
  ///
  /// In en, this message translates to:
  /// **'Larger text'**
  String get ahLarge;

  /// No description provided for @ahBold.
  ///
  /// In en, this message translates to:
  /// **'Bold text'**
  String get ahBold;

  /// No description provided for @ahContrast.
  ///
  /// In en, this message translates to:
  /// **'High contrast'**
  String get ahContrast;

  /// No description provided for @ahOpaque.
  ///
  /// In en, this message translates to:
  /// **'Reduce transparency'**
  String get ahOpaque;

  /// No description provided for @ahBlur.
  ///
  /// In en, this message translates to:
  /// **'Disable blur'**
  String get ahBlur;

  /// No description provided for @ahAvatar.
  ///
  /// In en, this message translates to:
  /// **'Disable animated avatars'**
  String get ahAvatar;

  /// No description provided for @ahEffects.
  ///
  /// In en, this message translates to:
  /// **'Disable profile effects'**
  String get ahEffects;

  /// No description provided for @ahSeasonal.
  ///
  /// In en, this message translates to:
  /// **'Hide seasonal decorations'**
  String get ahSeasonal;

  /// No description provided for @ahSimple.
  ///
  /// In en, this message translates to:
  /// **'Simplified chats'**
  String get ahSimple;

  /// No description provided for @ahReader.
  ///
  /// In en, this message translates to:
  /// **'NChat follows your device’s screen reader and accessibility settings.'**
  String get ahReader;

  /// No description provided for @ahSystem.
  ///
  /// In en, this message translates to:
  /// **'Enabled by your device'**
  String get ahSystem;

  /// No description provided for @ahDevices.
  ///
  /// In en, this message translates to:
  /// **'Connected devices'**
  String get ahDevices;

  /// No description provided for @ahSessions.
  ///
  /// In en, this message translates to:
  /// **'Active sessions and sign-in alerts'**
  String get ahSessions;

  /// No description provided for @ahSecurityDetail.
  ///
  /// In en, this message translates to:
  /// **'Password, recovery and device lock'**
  String get ahSecurityDetail;

  /// No description provided for @ahProtected.
  ///
  /// In en, this message translates to:
  /// **'Device protection on'**
  String get ahProtected;

  /// No description provided for @ahDeviceSecurity.
  ///
  /// In en, this message translates to:
  /// **'On this device'**
  String get ahDeviceSecurity;

  /// No description provided for @ahAppLock.
  ///
  /// In en, this message translates to:
  /// **'App lock'**
  String get ahAppLock;

  /// No description provided for @ahChatLock.
  ///
  /// In en, this message translates to:
  /// **'Lock all chats'**
  String get ahChatLock;

  /// No description provided for @ahAutoLock.
  ///
  /// In en, this message translates to:
  /// **'Auto-lock after leaving Nova'**
  String get ahAutoLock;

  /// No description provided for @ahHideRecents.
  ///
  /// In en, this message translates to:
  /// **'Hide content in recent apps'**
  String get ahHideRecents;

  /// No description provided for @ahSecureScreen.
  ///
  /// In en, this message translates to:
  /// **'Also blocks screenshots and screen recording on Android.'**
  String get ahSecureScreen;

  /// No description provided for @ahBio.
  ///
  /// In en, this message translates to:
  /// **'Use biometrics or your device PIN or passcode.'**
  String get ahBio;

  /// No description provided for @ahLockBody.
  ///
  /// In en, this message translates to:
  /// **'Locks use your device’s screen lock. Enabling a lock also hides notification previews on all devices. You can restore previews after disabling the locks.'**
  String get ahLockBody;

  /// No description provided for @ahVerifyDevice.
  ///
  /// In en, this message translates to:
  /// **'Verify with your screen lock to continue'**
  String get ahVerifyDevice;

  /// No description provided for @ahVerifyDeviceError.
  ///
  /// In en, this message translates to:
  /// **'Could not verify. Check that a screen lock is configured, then try again.'**
  String get ahVerifyDeviceError;

  /// No description provided for @ahLockError.
  ///
  /// In en, this message translates to:
  /// **'Cannot read your security preferences. Unlock your device and retry.'**
  String get ahLockError;

  /// No description provided for @ahUnlock.
  ///
  /// In en, this message translates to:
  /// **'Unlock'**
  String get ahUnlock;

  /// No description provided for @ahVerify.
  ///
  /// In en, this message translates to:
  /// **'Verify'**
  String get ahVerify;

  /// No description provided for @ahVerifyPassword.
  ///
  /// In en, this message translates to:
  /// **'Enter your current Nova password to confirm your identity.'**
  String get ahVerifyPassword;

  /// No description provided for @ahPassword.
  ///
  /// In en, this message translates to:
  /// **'Change password'**
  String get ahPassword;

  /// No description provided for @ahNewPassword.
  ///
  /// In en, this message translates to:
  /// **'New password'**
  String get ahNewPassword;

  /// No description provided for @ahSamePassword.
  ///
  /// In en, this message translates to:
  /// **'Choose a different password.'**
  String get ahSamePassword;

  /// No description provided for @ahRecoveryEmail.
  ///
  /// In en, this message translates to:
  /// **'Recovery email'**
  String get ahRecoveryEmail;

  /// No description provided for @ahVerifyEmail.
  ///
  /// In en, this message translates to:
  /// **'Verify your email'**
  String get ahVerifyEmail;

  /// No description provided for @ahCheckEmail.
  ///
  /// In en, this message translates to:
  /// **'Check your inbox for a verification link.'**
  String get ahCheckEmail;

  /// No description provided for @ahVerified.
  ///
  /// In en, this message translates to:
  /// **'Email verified'**
  String get ahVerified;

  /// No description provided for @ahRecovery.
  ///
  /// In en, this message translates to:
  /// **'Reset password by email'**
  String get ahRecovery;

  /// No description provided for @ahRecoveryBody.
  ///
  /// In en, this message translates to:
  /// **'Send a password reset link to {email}?'**
  String ahRecoveryBody(String email);

  /// No description provided for @ahEmailLink.
  ///
  /// In en, this message translates to:
  /// **'Send link'**
  String get ahEmailLink;

  /// No description provided for @ahSignInAgain.
  ///
  /// In en, this message translates to:
  /// **'Please sign in again.'**
  String get ahSignInAgain;

  /// No description provided for @ahDeviceMissing.
  ///
  /// In en, this message translates to:
  /// **'This device is no longer connected. Refresh the list.'**
  String get ahDeviceMissing;

  /// No description provided for @ahExport.
  ///
  /// In en, this message translates to:
  /// **'Export account data'**
  String get ahExport;

  /// No description provided for @ahExportBody.
  ///
  /// In en, this message translates to:
  /// **'The file contains your profile, email, NChat preferences and recent sign-in activity. It does not include chat history. Only share it with people you trust.'**
  String get ahExportBody;

  /// No description provided for @ahDeleteBody.
  ///
  /// In en, this message translates to:
  /// **'Delete the Nova account for {email}? Your login, profile and private NChat settings will be permanently removed. Shared messages and payment records will remain.'**
  String ahDeleteBody(String email);

  /// No description provided for @ahPermanent.
  ///
  /// In en, this message translates to:
  /// **'I understand that this cannot be undone.'**
  String get ahPermanent;

  /// No description provided for @ahDeleted.
  ///
  /// In en, this message translates to:
  /// **'Account deleted'**
  String get ahDeleted;

  /// No description provided for @ahCurrent.
  ///
  /// In en, this message translates to:
  /// **'This device'**
  String get ahCurrent;

  /// No description provided for @ahActive.
  ///
  /// In en, this message translates to:
  /// **'Other active sessions'**
  String get ahActive;

  /// No description provided for @ahNoOthers.
  ///
  /// In en, this message translates to:
  /// **'No other devices are signed in'**
  String get ahNoOthers;

  /// No description provided for @ahDeviceScope.
  ///
  /// In en, this message translates to:
  /// **'Revoking a device ends its chat access. Sessions expire after 30 days of inactivity.'**
  String get ahDeviceScope;

  /// No description provided for @ahExpiredSession.
  ///
  /// In en, this message translates to:
  /// **'Session expired'**
  String get ahExpiredSession;

  /// No description provided for @ahActiveSession.
  ///
  /// In en, this message translates to:
  /// **'Active'**
  String get ahActiveSession;

  /// No description provided for @ahDeviceLoadFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t refresh connected devices. Check your connection and try again.'**
  String get ahDeviceLoadFailed;

  /// No description provided for @novaAccessDenied.
  ///
  /// In en, this message translates to:
  /// **'You don’t have access to this item. Check which account you’re using.'**
  String get novaAccessDenied;

  /// No description provided for @novaRequestTimeout.
  ///
  /// In en, this message translates to:
  /// **'The request timed out. Check your connection and try again.'**
  String get novaRequestTimeout;

  /// No description provided for @novaMissingEndpoint.
  ///
  /// In en, this message translates to:
  /// **'This feature isn’t available on this server. Check for an update.'**
  String get novaMissingEndpoint;

  /// No description provided for @novaInvalidResponse.
  ///
  /// In en, this message translates to:
  /// **'Nova couldn\'t read the response. Refresh to get the latest data.'**
  String get novaInvalidResponse;

  /// No description provided for @novaValidationFailed.
  ///
  /// In en, this message translates to:
  /// **'Check the details you entered and try again.'**
  String get novaValidationFailed;

  /// No description provided for @novaResourceMissing.
  ///
  /// In en, this message translates to:
  /// **'This item is no longer available. Refresh the list.'**
  String get novaResourceMissing;

  /// No description provided for @novaServiceUnavailable.
  ///
  /// In en, this message translates to:
  /// **'The service is temporarily unavailable. Try again later.'**
  String get novaServiceUnavailable;

  /// No description provided for @novaRefreshFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t refresh this page. Try again.'**
  String get novaRefreshFailed;

  /// No description provided for @novaClipboardFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t copy to the clipboard. Try again.'**
  String get novaClipboardFailed;

  /// No description provided for @ahLogin.
  ///
  /// In en, this message translates to:
  /// **'Signed in'**
  String get ahLogin;

  /// No description provided for @ahLastActive.
  ///
  /// In en, this message translates to:
  /// **'Last active'**
  String get ahLastActive;

  /// No description provided for @ahActivity.
  ///
  /// In en, this message translates to:
  /// **'Sign-in activity'**
  String get ahActivity;

  /// No description provided for @ahAlerts.
  ///
  /// In en, this message translates to:
  /// **'Security alerts'**
  String get ahAlerts;

  /// No description provided for @ahAlertsBody.
  ///
  /// In en, this message translates to:
  /// **'Notify other connected devices when a new session signs in.'**
  String get ahAlertsBody;

  /// No description provided for @ahTrust.
  ///
  /// In en, this message translates to:
  /// **'Mark as trusted'**
  String get ahTrust;

  /// No description provided for @ahUntrust.
  ///
  /// In en, this message translates to:
  /// **'Remove trust'**
  String get ahUntrust;

  /// No description provided for @ahNotTrusted.
  ///
  /// In en, this message translates to:
  /// **'Not marked as trusted'**
  String get ahNotTrusted;

  /// No description provided for @ahRename.
  ///
  /// In en, this message translates to:
  /// **'Rename device'**
  String get ahRename;

  /// No description provided for @ahInvalidName.
  ///
  /// In en, this message translates to:
  /// **'Use 1–48 characters for the device name.'**
  String get ahInvalidName;

  /// No description provided for @ahRevoke.
  ///
  /// In en, this message translates to:
  /// **'End session'**
  String get ahRevoke;

  /// No description provided for @ahRevokeBody.
  ///
  /// In en, this message translates to:
  /// **'End NChat access on {device}? You’ll need to sign in again on that device.'**
  String ahRevokeBody(String device);

  /// No description provided for @ahOthers.
  ///
  /// In en, this message translates to:
  /// **'Log out all other devices'**
  String get ahOthers;

  /// No description provided for @ahOthersBody.
  ///
  /// In en, this message translates to:
  /// **'All other sessions will lose NChat access immediately. This session will stay signed in.'**
  String get ahOthersBody;

  /// No description provided for @ahMinutes.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =0{Immediately} =1{After 1 minute} other{After {count} minutes}}'**
  String ahMinutes(int count);

  /// No description provided for @naAppearance.
  ///
  /// In en, this message translates to:
  /// **'Appearance'**
  String get naAppearance;

  /// No description provided for @naInboxPreview.
  ///
  /// In en, this message translates to:
  /// **'Preview chat list'**
  String get naInboxPreview;

  /// No description provided for @naChatAppearance.
  ///
  /// In en, this message translates to:
  /// **'Chat appearance'**
  String get naChatAppearance;

  /// No description provided for @naTheme.
  ///
  /// In en, this message translates to:
  /// **'Theme'**
  String get naTheme;

  /// No description provided for @naWallpaper.
  ///
  /// In en, this message translates to:
  /// **'Wallpaper'**
  String get naWallpaper;

  /// No description provided for @naBubbles.
  ///
  /// In en, this message translates to:
  /// **'Bubbles'**
  String get naBubbles;

  /// No description provided for @naLibrary.
  ///
  /// In en, this message translates to:
  /// **'My themes'**
  String get naLibrary;

  /// No description provided for @naMode.
  ///
  /// In en, this message translates to:
  /// **'Color mode'**
  String get naMode;

  /// No description provided for @naApp.
  ///
  /// In en, this message translates to:
  /// **'Match Nova'**
  String get naApp;

  /// No description provided for @naSystem.
  ///
  /// In en, this message translates to:
  /// **'Follow system'**
  String get naSystem;

  /// No description provided for @naLight.
  ///
  /// In en, this message translates to:
  /// **'Light'**
  String get naLight;

  /// No description provided for @naDark.
  ///
  /// In en, this message translates to:
  /// **'Dark'**
  String get naDark;

  /// No description provided for @naAmoled.
  ///
  /// In en, this message translates to:
  /// **'AMOLED'**
  String get naAmoled;

  /// No description provided for @naCustom.
  ///
  /// In en, this message translates to:
  /// **'Custom'**
  String get naCustom;

  /// No description provided for @naDynamicAccent.
  ///
  /// In en, this message translates to:
  /// **'Use Nova’s current accent'**
  String get naDynamicAccent;

  /// No description provided for @naAccent.
  ///
  /// In en, this message translates to:
  /// **'Accent color'**
  String get naAccent;

  /// No description provided for @naBackground.
  ///
  /// In en, this message translates to:
  /// **'Background color'**
  String get naBackground;

  /// No description provided for @naLayout.
  ///
  /// In en, this message translates to:
  /// **'Text and layout'**
  String get naLayout;

  /// No description provided for @naCompact.
  ///
  /// In en, this message translates to:
  /// **'Compact'**
  String get naCompact;

  /// No description provided for @naNormal.
  ///
  /// In en, this message translates to:
  /// **'Standard'**
  String get naNormal;

  /// No description provided for @naRoomy.
  ///
  /// In en, this message translates to:
  /// **'Spacious'**
  String get naRoomy;

  /// No description provided for @naListDensity.
  ///
  /// In en, this message translates to:
  /// **'Chat list density'**
  String get naListDensity;

  /// No description provided for @naMessageDensity.
  ///
  /// In en, this message translates to:
  /// **'Message density'**
  String get naMessageDensity;

  /// No description provided for @naFontSize.
  ///
  /// In en, this message translates to:
  /// **'Message text size'**
  String get naFontSize;

  /// No description provided for @naFont.
  ///
  /// In en, this message translates to:
  /// **'Font'**
  String get naFont;

  /// No description provided for @naAvatar.
  ///
  /// In en, this message translates to:
  /// **'Avatar size'**
  String get naAvatar;

  /// No description provided for @naNavigation.
  ///
  /// In en, this message translates to:
  /// **'Navigation'**
  String get naNavigation;

  /// No description provided for @naLabeled.
  ///
  /// In en, this message translates to:
  /// **'Show labels'**
  String get naLabeled;

  /// No description provided for @naIcons.
  ///
  /// In en, this message translates to:
  /// **'Icon style'**
  String get naIcons;

  /// No description provided for @naOutline.
  ///
  /// In en, this message translates to:
  /// **'Outline'**
  String get naOutline;

  /// No description provided for @naFilled.
  ///
  /// In en, this message translates to:
  /// **'Filled'**
  String get naFilled;

  /// No description provided for @naActive.
  ///
  /// In en, this message translates to:
  /// **'Accented'**
  String get naActive;

  /// No description provided for @naIntensity.
  ///
  /// In en, this message translates to:
  /// **'Animation intensity'**
  String get naIntensity;

  /// No description provided for @naShortcut.
  ///
  /// In en, this message translates to:
  /// **'Quick reaction'**
  String get naShortcut;

  /// No description provided for @naSeasonal.
  ///
  /// In en, this message translates to:
  /// **'Seasonal events'**
  String get naSeasonal;

  /// No description provided for @naReset.
  ///
  /// In en, this message translates to:
  /// **'Reset'**
  String get naReset;

  /// No description provided for @naResetAll.
  ///
  /// In en, this message translates to:
  /// **'Reset appearance'**
  String get naResetAll;

  /// No description provided for @naResetField.
  ///
  /// In en, this message translates to:
  /// **'Reset {field}'**
  String naResetField(String field);

  /// No description provided for @naResetHint.
  ///
  /// In en, this message translates to:
  /// **'Preview the reset first. Your saved themes and palette won’t be deleted.'**
  String get naResetHint;

  /// No description provided for @naDiscardTitle.
  ///
  /// In en, this message translates to:
  /// **'Discard unsaved changes?'**
  String get naDiscardTitle;

  /// No description provided for @naDiscard.
  ///
  /// In en, this message translates to:
  /// **'Discard'**
  String get naDiscard;

  /// No description provided for @naSaveFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn’t save changes. Try again.'**
  String get naSaveFailed;

  /// No description provided for @naSaved.
  ///
  /// In en, this message translates to:
  /// **'Appearance saved'**
  String get naSaved;

  /// No description provided for @naPartial.
  ///
  /// In en, this message translates to:
  /// **'Some chats may not have been updated. Check your connection and try again.'**
  String get naPartial;

  /// No description provided for @naPreview.
  ///
  /// In en, this message translates to:
  /// **'Preview conversation'**
  String get naPreview;

  /// No description provided for @naPreviewName.
  ///
  /// In en, this message translates to:
  /// **'Nova'**
  String get naPreviewName;

  /// No description provided for @naPreviewIn.
  ///
  /// In en, this message translates to:
  /// **'New episode tonight?'**
  String get naPreviewIn;

  /// No description provided for @naPreviewNext.
  ///
  /// In en, this message translates to:
  /// **'It starts at eight.'**
  String get naPreviewNext;

  /// No description provided for @naPreviewOut.
  ///
  /// In en, this message translates to:
  /// **'Let’s watch together!'**
  String get naPreviewOut;

  /// No description provided for @naAccessibility.
  ///
  /// In en, this message translates to:
  /// **'Your accessibility settings take priority in this preview and in chats.'**
  String get naAccessibility;

  /// No description provided for @naNova.
  ///
  /// In en, this message translates to:
  /// **'NChat'**
  String get naNova;

  /// No description provided for @naNone.
  ///
  /// In en, this message translates to:
  /// **'No wallpaper'**
  String get naNone;

  /// No description provided for @naGallery.
  ///
  /// In en, this message translates to:
  /// **'Gallery'**
  String get naGallery;

  /// No description provided for @naSolid.
  ///
  /// In en, this message translates to:
  /// **'Solid color'**
  String get naSolid;

  /// No description provided for @naGradient.
  ///
  /// In en, this message translates to:
  /// **'Gradient'**
  String get naGradient;

  /// No description provided for @naAbstract.
  ///
  /// In en, this message translates to:
  /// **'Abstract'**
  String get naAbstract;

  /// No description provided for @naAnime.
  ///
  /// In en, this message translates to:
  /// **'Anime'**
  String get naAnime;

  /// No description provided for @naNature.
  ///
  /// In en, this message translates to:
  /// **'Nature'**
  String get naNature;

  /// No description provided for @naMinimal.
  ///
  /// In en, this message translates to:
  /// **'Minimal'**
  String get naMinimal;

  /// No description provided for @naDynamic.
  ///
  /// In en, this message translates to:
  /// **'Dynamic'**
  String get naDynamic;

  /// No description provided for @naWaves.
  ///
  /// In en, this message translates to:
  /// **'Waves'**
  String get naWaves;

  /// No description provided for @naBlossom.
  ///
  /// In en, this message translates to:
  /// **'Cherry blossoms'**
  String get naBlossom;

  /// No description provided for @naGrid.
  ///
  /// In en, this message translates to:
  /// **'Grid'**
  String get naGrid;

  /// No description provided for @naGlow.
  ///
  /// In en, this message translates to:
  /// **'Glow'**
  String get naGlow;

  /// No description provided for @naSeparate.
  ///
  /// In en, this message translates to:
  /// **'Separate wallpaper for dark mode'**
  String get naSeparate;

  /// No description provided for @naLocalImage.
  ///
  /// In en, this message translates to:
  /// **'Gallery photos stay on this device. Select the photo again on other devices.'**
  String get naLocalImage;

  /// No description provided for @naPhotoError.
  ///
  /// In en, this message translates to:
  /// **'Couldn’t load this photo. Check gallery access and available storage.'**
  String get naPhotoError;

  /// No description provided for @naAdjust.
  ///
  /// In en, this message translates to:
  /// **'Adjust wallpaper'**
  String get naAdjust;

  /// No description provided for @naStart.
  ///
  /// In en, this message translates to:
  /// **'Base color'**
  String get naStart;

  /// No description provided for @naEnd.
  ///
  /// In en, this message translates to:
  /// **'End color'**
  String get naEnd;

  /// No description provided for @naDirection.
  ///
  /// In en, this message translates to:
  /// **'Gradient angle (°)'**
  String get naDirection;

  /// No description provided for @naPattern.
  ///
  /// In en, this message translates to:
  /// **'Pattern opacity'**
  String get naPattern;

  /// No description provided for @naZoom.
  ///
  /// In en, this message translates to:
  /// **'Crop and zoom'**
  String get naZoom;

  /// No description provided for @naHorizontal.
  ///
  /// In en, this message translates to:
  /// **'Horizontal position'**
  String get naHorizontal;

  /// No description provided for @naVertical.
  ///
  /// In en, this message translates to:
  /// **'Vertical position'**
  String get naVertical;

  /// No description provided for @naBlur.
  ///
  /// In en, this message translates to:
  /// **'Blur'**
  String get naBlur;

  /// No description provided for @naBrightness.
  ///
  /// In en, this message translates to:
  /// **'Brightness'**
  String get naBrightness;

  /// No description provided for @naDim.
  ///
  /// In en, this message translates to:
  /// **'Dark overlay'**
  String get naDim;

  /// No description provided for @naSaturation.
  ///
  /// In en, this message translates to:
  /// **'Saturation'**
  String get naSaturation;

  /// No description provided for @naParallax.
  ///
  /// In en, this message translates to:
  /// **'Move wallpaper on scroll'**
  String get naParallax;

  /// No description provided for @naApply.
  ///
  /// In en, this message translates to:
  /// **'Apply wallpaper'**
  String get naApply;

  /// No description provided for @naAll.
  ///
  /// In en, this message translates to:
  /// **'Apply to all chats'**
  String get naAll;

  /// No description provided for @naAllHint.
  ///
  /// In en, this message translates to:
  /// **'This replaces the default wallpaper and individual chat wallpapers now. Other appearance changes are not saved.'**
  String get naAllHint;

  /// No description provided for @naSelected.
  ///
  /// In en, this message translates to:
  /// **'Apply to selected chats'**
  String get naSelected;

  /// No description provided for @naResetWallpaper.
  ///
  /// In en, this message translates to:
  /// **'Reset wallpaper'**
  String get naResetWallpaper;

  /// No description provided for @naApplyCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Apply to 1 chat} other{Apply to {count} chats}}'**
  String naApplyCount(int count);

  /// No description provided for @naSearch.
  ///
  /// In en, this message translates to:
  /// **'Search chats'**
  String get naSearch;

  /// No description provided for @naLoadError.
  ///
  /// In en, this message translates to:
  /// **'Couldn’t load chats. Reopen this list to try again.'**
  String get naLoadError;

  /// No description provided for @naEmpty.
  ///
  /// In en, this message translates to:
  /// **'No chats found'**
  String get naEmpty;

  /// No description provided for @naRetry.
  ///
  /// In en, this message translates to:
  /// **'Couldn’t load artwork. Retry'**
  String get naRetry;

  /// No description provided for @naStyle.
  ///
  /// In en, this message translates to:
  /// **'Bubble style'**
  String get naStyle;

  /// No description provided for @naClassic.
  ///
  /// In en, this message translates to:
  /// **'Classic'**
  String get naClassic;

  /// No description provided for @naRounded.
  ///
  /// In en, this message translates to:
  /// **'Modern rounded'**
  String get naRounded;

  /// No description provided for @naSoft.
  ///
  /// In en, this message translates to:
  /// **'Soft gradient'**
  String get naSoft;

  /// No description provided for @naGlass.
  ///
  /// In en, this message translates to:
  /// **'Glass'**
  String get naGlass;

  /// No description provided for @naIncoming.
  ///
  /// In en, this message translates to:
  /// **'Incoming messages'**
  String get naIncoming;

  /// No description provided for @naOutgoing.
  ///
  /// In en, this message translates to:
  /// **'Outgoing messages'**
  String get naOutgoing;

  /// No description provided for @naIncomingEnd.
  ///
  /// In en, this message translates to:
  /// **'Incoming gradient end'**
  String get naIncomingEnd;

  /// No description provided for @naOutgoingEnd.
  ///
  /// In en, this message translates to:
  /// **'Outgoing gradient end'**
  String get naOutgoingEnd;

  /// No description provided for @naText.
  ///
  /// In en, this message translates to:
  /// **'Message text'**
  String get naText;

  /// No description provided for @naContrast.
  ///
  /// In en, this message translates to:
  /// **'Contrast adjusted so text stays readable over the wallpaper.'**
  String get naContrast;

  /// No description provided for @naShape.
  ///
  /// In en, this message translates to:
  /// **'Shape and spacing'**
  String get naShape;

  /// No description provided for @naRadius.
  ///
  /// In en, this message translates to:
  /// **'Corner radius'**
  String get naRadius;

  /// No description provided for @naPadding.
  ///
  /// In en, this message translates to:
  /// **'Inner padding'**
  String get naPadding;

  /// No description provided for @naSpacing.
  ///
  /// In en, this message translates to:
  /// **'Space between bubbles'**
  String get naSpacing;

  /// No description provided for @naTail.
  ///
  /// In en, this message translates to:
  /// **'Show bubble tails'**
  String get naTail;

  /// No description provided for @naOpacity.
  ///
  /// In en, this message translates to:
  /// **'Bubble opacity'**
  String get naOpacity;

  /// No description provided for @naBorder.
  ///
  /// In en, this message translates to:
  /// **'Border color'**
  String get naBorder;

  /// No description provided for @naBorderWidth.
  ///
  /// In en, this message translates to:
  /// **'Border thickness'**
  String get naBorderWidth;

  /// No description provided for @naShadow.
  ///
  /// In en, this message translates to:
  /// **'Shadow intensity'**
  String get naShadow;

  /// No description provided for @naDetails.
  ///
  /// In en, this message translates to:
  /// **'Message details'**
  String get naDetails;

  /// No description provided for @naTime.
  ///
  /// In en, this message translates to:
  /// **'Timestamp'**
  String get naTime;

  /// No description provided for @naRead.
  ///
  /// In en, this message translates to:
  /// **'Read receipts'**
  String get naRead;

  /// No description provided for @naReply.
  ///
  /// In en, this message translates to:
  /// **'Reply indicator'**
  String get naReply;

  /// No description provided for @naReaction.
  ///
  /// In en, this message translates to:
  /// **'Reaction background'**
  String get naReaction;

  /// No description provided for @naLinks.
  ///
  /// In en, this message translates to:
  /// **'Compact link previews'**
  String get naLinks;

  /// No description provided for @naGroup.
  ///
  /// In en, this message translates to:
  /// **'Group consecutive messages'**
  String get naGroup;

  /// No description provided for @naResetBubbles.
  ///
  /// In en, this message translates to:
  /// **'Reset bubbles'**
  String get naResetBubbles;

  /// No description provided for @naSaveTheme.
  ///
  /// In en, this message translates to:
  /// **'Save current theme'**
  String get naSaveTheme;

  /// No description provided for @naDuplicate.
  ///
  /// In en, this message translates to:
  /// **'Duplicate'**
  String get naDuplicate;

  /// No description provided for @naRename.
  ///
  /// In en, this message translates to:
  /// **'Rename'**
  String get naRename;

  /// No description provided for @naThemeName.
  ///
  /// In en, this message translates to:
  /// **'Theme name'**
  String get naThemeName;

  /// No description provided for @naInvalidName.
  ///
  /// In en, this message translates to:
  /// **'Choose a unique name of 1–40 characters.'**
  String get naInvalidName;

  /// No description provided for @naLibraryFull.
  ///
  /// In en, this message translates to:
  /// **'Theme library full. Delete a theme before saving another.'**
  String get naLibraryFull;

  /// No description provided for @naDeleteTheme.
  ///
  /// In en, this message translates to:
  /// **'Delete “{name}”?'**
  String naDeleteTheme(String name);

  /// No description provided for @naInvalidTheme.
  ///
  /// In en, this message translates to:
  /// **'Invalid or unsupported NChat theme.'**
  String get naInvalidTheme;

  /// No description provided for @naCopied.
  ///
  /// In en, this message translates to:
  /// **'Theme code copied'**
  String get naCopied;

  /// No description provided for @naClipboardError.
  ///
  /// In en, this message translates to:
  /// **'Couldn’t copy the theme code.'**
  String get naClipboardError;

  /// No description provided for @naImport.
  ///
  /// In en, this message translates to:
  /// **'Import theme'**
  String get naImport;

  /// No description provided for @naExport.
  ///
  /// In en, this message translates to:
  /// **'Copy theme code'**
  String get naExport;

  /// No description provided for @naPaste.
  ///
  /// In en, this message translates to:
  /// **'Paste an NChat theme code'**
  String get naPaste;

  /// No description provided for @naLibraryHint.
  ///
  /// In en, this message translates to:
  /// **'Tap a theme to preview it. Save to keep changes. Gallery photos and reaction shortcuts are excluded.'**
  String get naLibraryHint;

  /// No description provided for @naSavedThemes.
  ///
  /// In en, this message translates to:
  /// **'Saved themes'**
  String get naSavedThemes;

  /// No description provided for @naHex.
  ///
  /// In en, this message translates to:
  /// **'HEX (#RRGGBB)'**
  String get naHex;

  /// No description provided for @naInvalidHex.
  ///
  /// In en, this message translates to:
  /// **'Enter six hexadecimal digits.'**
  String get naInvalidHex;

  /// No description provided for @naRed.
  ///
  /// In en, this message translates to:
  /// **'R'**
  String get naRed;

  /// No description provided for @naGreen.
  ///
  /// In en, this message translates to:
  /// **'G'**
  String get naGreen;

  /// No description provided for @naBlue.
  ///
  /// In en, this message translates to:
  /// **'B'**
  String get naBlue;

  /// No description provided for @naPalette.
  ///
  /// In en, this message translates to:
  /// **'My colors'**
  String get naPalette;

  /// No description provided for @naRemoveColor.
  ///
  /// In en, this message translates to:
  /// **'Remove from palette'**
  String get naRemoveColor;

  /// No description provided for @naAddColor.
  ///
  /// In en, this message translates to:
  /// **'Add to palette'**
  String get naAddColor;

  /// No description provided for @naUseColor.
  ///
  /// In en, this message translates to:
  /// **'Use color'**
  String get naUseColor;

  /// No description provided for @naAuto.
  ///
  /// In en, this message translates to:
  /// **'Automatic'**
  String get naAuto;

  /// No description provided for @ncvRecordHint.
  ///
  /// In en, this message translates to:
  /// **'Tap to record hands-free, or hold to record.'**
  String get ncvRecordHint;

  /// No description provided for @ncvSlideHint.
  ///
  /// In en, this message translates to:
  /// **'Slide up to lock, or across to cancel'**
  String get ncvSlideHint;

  /// No description provided for @ncvCancelRelease.
  ///
  /// In en, this message translates to:
  /// **'Release to cancel'**
  String get ncvCancelRelease;

  /// No description provided for @ncvPause.
  ///
  /// In en, this message translates to:
  /// **'Pause recording'**
  String get ncvPause;

  /// No description provided for @ncvResume.
  ///
  /// In en, this message translates to:
  /// **'Resume recording'**
  String get ncvResume;

  /// No description provided for @ncvPreview.
  ///
  /// In en, this message translates to:
  /// **'Stop and preview'**
  String get ncvPreview;

  /// No description provided for @ncvRetake.
  ///
  /// In en, this message translates to:
  /// **'Record again'**
  String get ncvRetake;

  /// No description provided for @ncvDelete.
  ///
  /// In en, this message translates to:
  /// **'Delete voice note'**
  String get ncvDelete;

  /// No description provided for @ncvSend.
  ///
  /// In en, this message translates to:
  /// **'Send voice note'**
  String get ncvSend;

  /// No description provided for @ncvPaused.
  ///
  /// In en, this message translates to:
  /// **'Recording paused'**
  String get ncvPaused;

  /// No description provided for @ncvBusy.
  ///
  /// In en, this message translates to:
  /// **'Audio is in use. Try again after the call or recording ends.'**
  String get ncvBusy;

  /// No description provided for @ncvRecordError.
  ///
  /// In en, this message translates to:
  /// **'Could not record this voice note. Check your microphone and try again.'**
  String get ncvRecordError;

  /// No description provided for @ncvPlayError.
  ///
  /// In en, this message translates to:
  /// **'Could not play this voice note. Try again.'**
  String get ncvPlayError;

  /// No description provided for @ncvOutputError.
  ///
  /// In en, this message translates to:
  /// **'This audio output is no longer available.'**
  String get ncvOutputError;

  /// No description provided for @ncvRoute.
  ///
  /// In en, this message translates to:
  /// **'Audio output'**
  String get ncvRoute;

  /// No description provided for @ncvAutomatic.
  ///
  /// In en, this message translates to:
  /// **'System default'**
  String get ncvAutomatic;

  /// No description provided for @ncvSpeaker.
  ///
  /// In en, this message translates to:
  /// **'Speaker'**
  String get ncvSpeaker;

  /// No description provided for @ncvEarpiece.
  ///
  /// In en, this message translates to:
  /// **'Earpiece'**
  String get ncvEarpiece;

  /// No description provided for @ncvBluetooth.
  ///
  /// In en, this message translates to:
  /// **'Bluetooth'**
  String get ncvBluetooth;

  /// No description provided for @ncvSeek.
  ///
  /// In en, this message translates to:
  /// **'Voice note position'**
  String get ncvSeek;

  /// No description provided for @ncvPlay.
  ///
  /// In en, this message translates to:
  /// **'Play voice note'**
  String get ncvPlay;

  /// No description provided for @ncvPausePlay.
  ///
  /// In en, this message translates to:
  /// **'Pause voice note'**
  String get ncvPausePlay;

  /// No description provided for @ncvSpeed.
  ///
  /// In en, this message translates to:
  /// **'Playback speed: {rate}×'**
  String ncvSpeed(String rate);

  /// No description provided for @ncvRate.
  ///
  /// In en, this message translates to:
  /// **'{rate}×'**
  String ncvRate(String rate);

  /// No description provided for @ncvTime.
  ///
  /// In en, this message translates to:
  /// **'{minutes}:{seconds}'**
  String ncvTime(String minutes, String seconds);

  /// No description provided for @chHistoryTitle.
  ///
  /// In en, this message translates to:
  /// **'Calls'**
  String get chHistoryTitle;

  /// No description provided for @chHistorySettings.
  ///
  /// In en, this message translates to:
  /// **'Voice and video settings'**
  String get chHistorySettings;

  /// No description provided for @chHistorySignIn.
  ///
  /// In en, this message translates to:
  /// **'Sign in to NChat to see your calls.'**
  String get chHistorySignIn;

  /// No description provided for @chHistoryNew.
  ///
  /// In en, this message translates to:
  /// **'New call'**
  String get chHistoryNew;

  /// No description provided for @chHistoryRooms.
  ///
  /// In en, this message translates to:
  /// **'Group calls & links'**
  String get chHistoryRooms;

  /// No description provided for @chHistorySearch.
  ///
  /// In en, this message translates to:
  /// **'Search calls by name or username'**
  String get chHistorySearch;

  /// No description provided for @chHistoryReadAll.
  ///
  /// In en, this message translates to:
  /// **'Mark all missed calls as read'**
  String get chHistoryReadAll;

  /// No description provided for @chHistoryRetry.
  ///
  /// In en, this message translates to:
  /// **'Couldn’t sync all calls. Try again'**
  String get chHistoryRetry;

  /// No description provided for @chHistoryGroup.
  ///
  /// In en, this message translates to:
  /// **'Group call'**
  String get chHistoryGroup;

  /// No description provided for @chHistoryUnknown.
  ///
  /// In en, this message translates to:
  /// **'Unknown caller'**
  String get chHistoryUnknown;

  /// No description provided for @chHistoryUnseen.
  ///
  /// In en, this message translates to:
  /// **'Unread missed call'**
  String get chHistoryUnseen;

  /// No description provided for @chHistoryFavorite.
  ///
  /// In en, this message translates to:
  /// **'Favorite'**
  String get chHistoryFavorite;

  /// No description provided for @chHistoryOpenRoom.
  ///
  /// In en, this message translates to:
  /// **'Open call room'**
  String get chHistoryOpenRoom;

  /// No description provided for @chHistoryMissed.
  ///
  /// In en, this message translates to:
  /// **'Missed'**
  String get chHistoryMissed;

  /// No description provided for @chHistoryIncoming.
  ///
  /// In en, this message translates to:
  /// **'Incoming'**
  String get chHistoryIncoming;

  /// No description provided for @chHistoryOutgoing.
  ///
  /// In en, this message translates to:
  /// **'Outgoing'**
  String get chHistoryOutgoing;

  /// No description provided for @chHistoryActive.
  ///
  /// In en, this message translates to:
  /// **'In progress'**
  String get chHistoryActive;

  /// No description provided for @chHistoryUndated.
  ///
  /// In en, this message translates to:
  /// **'Date unavailable'**
  String get chHistoryUndated;

  /// No description provided for @chHistoryToday.
  ///
  /// In en, this message translates to:
  /// **'Today'**
  String get chHistoryToday;

  /// No description provided for @chHistoryUnread.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{1 unread missed call} other{{count} unread missed calls}}'**
  String chHistoryUnread(int count);

  /// No description provided for @chHistoryDetails.
  ///
  /// In en, this message translates to:
  /// **'Call details'**
  String get chHistoryDetails;

  /// No description provided for @chHistoryStarted.
  ///
  /// In en, this message translates to:
  /// **'Started'**
  String get chHistoryStarted;

  /// No description provided for @chHistoryJoined.
  ///
  /// In en, this message translates to:
  /// **'Joined'**
  String get chHistoryJoined;

  /// No description provided for @chHistoryAnswered.
  ///
  /// In en, this message translates to:
  /// **'Answered'**
  String get chHistoryAnswered;

  /// No description provided for @chHistoryEnded.
  ///
  /// In en, this message translates to:
  /// **'Ended'**
  String get chHistoryEnded;

  /// No description provided for @chHistoryDuration.
  ///
  /// In en, this message translates to:
  /// **'Duration'**
  String get chHistoryDuration;

  /// No description provided for @chHistoryPeople.
  ///
  /// In en, this message translates to:
  /// **'Search NChat by name or username'**
  String get chHistoryPeople;

  /// No description provided for @chHistoryFindPeople.
  ///
  /// In en, this message translates to:
  /// **'Search for someone on NChat to start a call.'**
  String get chHistoryFindPeople;

  /// No description provided for @directReconnect.
  ///
  /// In en, this message translates to:
  /// **'Reconnecting…'**
  String get directReconnect;

  /// No description provided for @directFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn’t connect the call'**
  String get directFailed;

  /// No description provided for @directOngoing.
  ///
  /// In en, this message translates to:
  /// **'Ongoing calls'**
  String get directOngoing;

  /// No description provided for @directEnding.
  ///
  /// In en, this message translates to:
  /// **'Ending call…'**
  String get directEnding;

  /// No description provided for @directRestore.
  ///
  /// In en, this message translates to:
  /// **'Return to call'**
  String get directRestore;

  /// No description provided for @directMinimize.
  ///
  /// In en, this message translates to:
  /// **'Minimize call'**
  String get directMinimize;

  /// No description provided for @directPip.
  ///
  /// In en, this message translates to:
  /// **'Picture in picture'**
  String get directPip;

  /// No description provided for @directSwap.
  ///
  /// In en, this message translates to:
  /// **'Swap video views'**
  String get directSwap;

  /// No description provided for @directMove.
  ///
  /// In en, this message translates to:
  /// **'Move preview'**
  String get directMove;

  /// No description provided for @directOutput.
  ///
  /// In en, this message translates to:
  /// **'Audio output'**
  String get directOutput;

  /// No description provided for @directAuto.
  ///
  /// In en, this message translates to:
  /// **'Automatic'**
  String get directAuto;

  /// No description provided for @directPhone.
  ///
  /// In en, this message translates to:
  /// **'Earpiece'**
  String get directPhone;

  /// No description provided for @directBluetooth.
  ///
  /// In en, this message translates to:
  /// **'Bluetooth'**
  String get directBluetooth;

  /// No description provided for @directHeadset.
  ///
  /// In en, this message translates to:
  /// **'Wired headset'**
  String get directHeadset;

  /// No description provided for @directRouteError.
  ///
  /// In en, this message translates to:
  /// **'This audio device is unavailable'**
  String get directRouteError;

  /// No description provided for @directBluetoothPermission.
  ///
  /// In en, this message translates to:
  /// **'Allow nearby devices to use your Bluetooth headset'**
  String get directBluetoothPermission;

  /// No description provided for @directUnmute.
  ///
  /// In en, this message translates to:
  /// **'Unmute microphone'**
  String get directUnmute;

  /// No description provided for @directPeerMuted.
  ///
  /// In en, this message translates to:
  /// **'Microphone muted'**
  String get directPeerMuted;

  /// No description provided for @directCameraOn.
  ///
  /// In en, this message translates to:
  /// **'Turn on camera'**
  String get directCameraOn;

  /// No description provided for @directCameraOff.
  ///
  /// In en, this message translates to:
  /// **'Turn off camera'**
  String get directCameraOff;

  /// No description provided for @directStartSharing.
  ///
  /// In en, this message translates to:
  /// **'Share screen'**
  String get directStartSharing;

  /// No description provided for @directStopSharing.
  ///
  /// In en, this message translates to:
  /// **'Stop sharing'**
  String get directStopSharing;

  /// No description provided for @directSharing.
  ///
  /// In en, this message translates to:
  /// **'Sharing your screen'**
  String get directSharing;

  /// No description provided for @directRemoteSharing.
  ///
  /// In en, this message translates to:
  /// **'Viewing shared screen'**
  String get directRemoteSharing;

  /// No description provided for @directVideoError.
  ///
  /// In en, this message translates to:
  /// **'Couldn’t change the video source'**
  String get directVideoError;

  /// No description provided for @directQualityGood.
  ///
  /// In en, this message translates to:
  /// **'Good connection'**
  String get directQualityGood;

  /// No description provided for @directQualityFair.
  ///
  /// In en, this message translates to:
  /// **'Unstable connection'**
  String get directQualityFair;

  /// No description provided for @directQualityPoor.
  ///
  /// In en, this message translates to:
  /// **'Poor connection'**
  String get directQualityPoor;

  /// No description provided for @directLatency.
  ///
  /// In en, this message translates to:
  /// **'{millis} ms'**
  String directLatency(int millis);

  /// No description provided for @directLoss.
  ///
  /// In en, this message translates to:
  /// **'Packet loss: {percent}'**
  String directLoss(String percent);

  /// No description provided for @nfwdGroups.
  ///
  /// In en, this message translates to:
  /// **'Groups'**
  String get nfwdGroups;

  /// No description provided for @nfwdCommunities.
  ///
  /// In en, this message translates to:
  /// **'Communities'**
  String get nfwdCommunities;

  /// No description provided for @nfwdRemove.
  ///
  /// In en, this message translates to:
  /// **'Remove {name}'**
  String nfwdRemove(String name);

  /// No description provided for @nfwdLoadFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn’t load recipients. Check your connection and try again.'**
  String get nfwdLoadFailed;

  /// No description provided for @nfwdRestricted.
  ///
  /// In en, this message translates to:
  /// **'This message can’t be forwarded. Check the sender’s permissions or choose a different message.'**
  String get nfwdRestricted;

  /// No description provided for @nfwdPrivate.
  ///
  /// In en, this message translates to:
  /// **'Messages from other people in this private chat can only be forwarded here.'**
  String get nfwdPrivate;

  /// No description provided for @nfwdNoPermission.
  ///
  /// In en, this message translates to:
  /// **'Message unavailable or forwarding not allowed'**
  String get nfwdNoPermission;

  /// No description provided for @nfwdTryLater.
  ///
  /// In en, this message translates to:
  /// **'Sending too quickly. Wait a moment before retrying.'**
  String get nfwdTryLater;

  /// No description provided for @nfwdSent.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Forwarded to one chat} other{Forwarded to {count} chats}}'**
  String nfwdSent(int count);

  /// No description provided for @nfwdProgress.
  ///
  /// In en, this message translates to:
  /// **'{done} of {total} sent'**
  String nfwdProgress(int done, int total);

  /// No description provided for @nfwdRetry.
  ///
  /// In en, this message translates to:
  /// **'Retry unsent messages'**
  String get nfwdRetry;

  /// No description provided for @nfwdStop.
  ///
  /// In en, this message translates to:
  /// **'Stop after this message'**
  String get nfwdStop;

  /// No description provided for @nfwdStopped.
  ///
  /// In en, this message translates to:
  /// **'Sending paused'**
  String get nfwdStopped;

  /// No description provided for @nfwdStopPending.
  ///
  /// In en, this message translates to:
  /// **'Finishing the current message…'**
  String get nfwdStopPending;

  /// No description provided for @nfwdRecipients.
  ///
  /// In en, this message translates to:
  /// **'Recipients'**
  String get nfwdRecipients;

  /// No description provided for @nfwdNote.
  ///
  /// In en, this message translates to:
  /// **'Add a note (optional)'**
  String get nfwdNote;

  /// No description provided for @nfwdReview.
  ///
  /// In en, this message translates to:
  /// **'Review'**
  String get nfwdReview;

  /// No description provided for @nfwdNoRecipients.
  ///
  /// In en, this message translates to:
  /// **'No chats available for forwarding.'**
  String get nfwdNoRecipients;

  /// No description provided for @grTitle.
  ///
  /// In en, this message translates to:
  /// **'Call rooms'**
  String get grTitle;

  /// No description provided for @grChoose.
  ///
  /// In en, this message translates to:
  /// **'Choose a group, community or clan'**
  String get grChoose;

  /// No description provided for @grNoSpaces.
  ///
  /// In en, this message translates to:
  /// **'Join a group, community or clan to start a group call.'**
  String get grNoSpaces;

  /// No description provided for @grSearch.
  ///
  /// In en, this message translates to:
  /// **'Search chats'**
  String get grSearch;

  /// No description provided for @grJoinLink.
  ///
  /// In en, this message translates to:
  /// **'Open a call link'**
  String get grJoinLink;

  /// No description provided for @grLink.
  ///
  /// In en, this message translates to:
  /// **'Call link'**
  String get grLink;

  /// No description provided for @grNew.
  ///
  /// In en, this message translates to:
  /// **'New call link'**
  String get grNew;

  /// No description provided for @grNewChannel.
  ///
  /// In en, this message translates to:
  /// **'New voice channel'**
  String get grNewChannel;

  /// No description provided for @grChannel.
  ///
  /// In en, this message translates to:
  /// **'Voice channel'**
  String get grChannel;

  /// No description provided for @grSchedule.
  ///
  /// In en, this message translates to:
  /// **'Schedule a call'**
  String get grSchedule;

  /// No description provided for @grName.
  ///
  /// In en, this message translates to:
  /// **'Call name'**
  String get grName;

  /// No description provided for @grChannelName.
  ///
  /// In en, this message translates to:
  /// **'Channel name'**
  String get grChannelName;

  /// No description provided for @grNameRequired.
  ///
  /// In en, this message translates to:
  /// **'Enter a name using up to 64 characters.'**
  String get grNameRequired;

  /// No description provided for @grCreate.
  ///
  /// In en, this message translates to:
  /// **'Create link'**
  String get grCreate;

  /// No description provided for @grCreateChannel.
  ///
  /// In en, this message translates to:
  /// **'Create channel'**
  String get grCreateChannel;

  /// No description provided for @grPrivacy.
  ///
  /// In en, this message translates to:
  /// **'Only current members of this chat can join. Links expire after 7 days.'**
  String get grPrivacy;

  /// No description provided for @grChannelPrivacy.
  ///
  /// In en, this message translates to:
  /// **'Members can join or leave at any time. The channel stays open until a manager closes it.'**
  String get grChannelPrivacy;

  /// No description provided for @grSchedulePrivacy.
  ///
  /// In en, this message translates to:
  /// **'Members can join from the scheduled time for 24 hours. You’ll get a reminder at the start if call alerts are on.'**
  String get grSchedulePrivacy;

  /// No description provided for @grDate.
  ///
  /// In en, this message translates to:
  /// **'Start date'**
  String get grDate;

  /// No description provided for @grTime.
  ///
  /// In en, this message translates to:
  /// **'Local start time'**
  String get grTime;

  /// No description provided for @grEarly.
  ///
  /// In en, this message translates to:
  /// **'This call hasn’t started yet.'**
  String get grEarly;

  /// No description provided for @grPast.
  ///
  /// In en, this message translates to:
  /// **'Choose a time in the next 12 months.'**
  String get grPast;

  /// No description provided for @grExpires.
  ///
  /// In en, this message translates to:
  /// **'Expires {when}'**
  String grExpires(String when);

  /// No description provided for @grStarts.
  ///
  /// In en, this message translates to:
  /// **'Starts {when}'**
  String grStarts(String when);

  /// No description provided for @grCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =0{No one here yet} =1{1 person in the call} other{{count} people in the call}}'**
  String grCount(int count);

  /// No description provided for @grNoRooms.
  ///
  /// In en, this message translates to:
  /// **'No calls here yet. Create a link to talk now or schedule a time for later.'**
  String get grNoRooms;

  /// No description provided for @grMemberOnly.
  ///
  /// In en, this message translates to:
  /// **'Only current members of this chat can join.'**
  String get grMemberOnly;

  /// No description provided for @grNoAccess.
  ///
  /// In en, this message translates to:
  /// **'You don’t have access to this call. Check membership and call permissions.'**
  String get grNoAccess;

  /// No description provided for @grClosed.
  ///
  /// In en, this message translates to:
  /// **'This call link has expired or been closed.'**
  String get grClosed;

  /// No description provided for @grFull.
  ///
  /// In en, this message translates to:
  /// **'This call is full.'**
  String get grFull;

  /// No description provided for @grLimit.
  ///
  /// In en, this message translates to:
  /// **'Close an unused link before creating another one.'**
  String get grLimit;

  /// No description provided for @grThrottled.
  ///
  /// In en, this message translates to:
  /// **'Too many requests. Wait a moment and try again.'**
  String get grThrottled;

  /// No description provided for @grNoServer.
  ///
  /// In en, this message translates to:
  /// **'Group calling isn’t configured on this server. You can still manage links and schedules.'**
  String get grNoServer;

  /// No description provided for @grOffline.
  ///
  /// In en, this message translates to:
  /// **'Couldn’t reach the call server. Check your connection and try again.'**
  String get grOffline;

  /// No description provided for @grSendLink.
  ///
  /// In en, this message translates to:
  /// **'Send link to chat'**
  String get grSendLink;

  /// No description provided for @grLinkSent.
  ///
  /// In en, this message translates to:
  /// **'Call link sent'**
  String get grLinkSent;

  /// No description provided for @grLinkCopied.
  ///
  /// In en, this message translates to:
  /// **'Call link copied'**
  String get grLinkCopied;

  /// No description provided for @grJoin.
  ///
  /// In en, this message translates to:
  /// **'Join call'**
  String get grJoin;

  /// No description provided for @grClose.
  ///
  /// In en, this message translates to:
  /// **'Close for everyone'**
  String get grClose;

  /// No description provided for @grCloseConfirm.
  ///
  /// In en, this message translates to:
  /// **'Everyone will leave this call. Its link and any reminders will stop working.'**
  String get grCloseConfirm;

  /// No description provided for @grReminder.
  ///
  /// In en, this message translates to:
  /// **'Remind me when it starts'**
  String get grReminder;

  /// No description provided for @grReminderOff.
  ///
  /// In en, this message translates to:
  /// **'Turn off reminder'**
  String get grReminderOff;

  /// No description provided for @grReminderSet.
  ///
  /// In en, this message translates to:
  /// **'Reminder saved. Call alerts and quiet hours apply.'**
  String get grReminderSet;

  /// No description provided for @grReminderRemoved.
  ///
  /// In en, this message translates to:
  /// **'Reminder removed'**
  String get grReminderRemoved;

  /// No description provided for @grLive.
  ///
  /// In en, this message translates to:
  /// **'In the call'**
  String get grLive;

  /// No description provided for @grMe.
  ///
  /// In en, this message translates to:
  /// **'You'**
  String get grMe;

  /// No description provided for @grSpeaking.
  ///
  /// In en, this message translates to:
  /// **'Speaking'**
  String get grSpeaking;

  /// No description provided for @grMuted.
  ///
  /// In en, this message translates to:
  /// **'Muted'**
  String get grMuted;

  /// No description provided for @grUnmute.
  ///
  /// In en, this message translates to:
  /// **'Unmute microphone'**
  String get grUnmute;

  /// No description provided for @grAudio.
  ///
  /// In en, this message translates to:
  /// **'Audio output'**
  String get grAudio;

  /// No description provided for @grAuto.
  ///
  /// In en, this message translates to:
  /// **'Automatic'**
  String get grAuto;

  /// No description provided for @grPhone.
  ///
  /// In en, this message translates to:
  /// **'Earpiece'**
  String get grPhone;

  /// No description provided for @grHeadset.
  ///
  /// In en, this message translates to:
  /// **'Wired headset'**
  String get grHeadset;

  /// No description provided for @grBluetooth.
  ///
  /// In en, this message translates to:
  /// **'Bluetooth'**
  String get grBluetooth;

  /// No description provided for @grOutputMissing.
  ///
  /// In en, this message translates to:
  /// **'Audio device unavailable. Check the connection and permissions.'**
  String get grOutputMissing;

  /// No description provided for @grStartVideo.
  ///
  /// In en, this message translates to:
  /// **'Turn camera on'**
  String get grStartVideo;

  /// No description provided for @grStopVideo.
  ///
  /// In en, this message translates to:
  /// **'Turn camera off'**
  String get grStopVideo;

  /// No description provided for @grPresent.
  ///
  /// In en, this message translates to:
  /// **'Share screen'**
  String get grPresent;

  /// No description provided for @grStopPresent.
  ///
  /// In en, this message translates to:
  /// **'Stop sharing'**
  String get grStopPresent;

  /// No description provided for @grSharing.
  ///
  /// In en, this message translates to:
  /// **'Sharing screen'**
  String get grSharing;

  /// No description provided for @grMinimize.
  ///
  /// In en, this message translates to:
  /// **'Minimize call'**
  String get grMinimize;

  /// No description provided for @grPip.
  ///
  /// In en, this message translates to:
  /// **'Picture in picture'**
  String get grPip;

  /// No description provided for @grLeave.
  ///
  /// In en, this message translates to:
  /// **'Leave call'**
  String get grLeave;

  /// No description provided for @grFocus.
  ///
  /// In en, this message translates to:
  /// **'Focus on {name}'**
  String grFocus(String name);

  /// No description provided for @grShowAll.
  ///
  /// In en, this message translates to:
  /// **'Show everyone'**
  String get grShowAll;

  /// No description provided for @grInvite.
  ///
  /// In en, this message translates to:
  /// **'Invite chat members'**
  String get grInvite;

  /// No description provided for @grMicStart.
  ///
  /// In en, this message translates to:
  /// **'Join with microphone on'**
  String get grMicStart;

  /// No description provided for @grCameraStart.
  ///
  /// In en, this message translates to:
  /// **'Join with camera on'**
  String get grCameraStart;

  /// No description provided for @homeTitle.
  ///
  /// In en, this message translates to:
  /// **'NChat'**
  String get homeTitle;

  /// No description provided for @homePeople.
  ///
  /// In en, this message translates to:
  /// **'People'**
  String get homePeople;

  /// No description provided for @homeCommunities.
  ///
  /// In en, this message translates to:
  /// **'Communities'**
  String get homeCommunities;

  /// No description provided for @homeClans.
  ///
  /// In en, this message translates to:
  /// **'Clans'**
  String get homeClans;

  /// No description provided for @homeFiles.
  ///
  /// In en, this message translates to:
  /// **'Files'**
  String get homeFiles;

  /// No description provided for @homeLinks.
  ///
  /// In en, this message translates to:
  /// **'Links'**
  String get homeLinks;

  /// No description provided for @homePersonal.
  ///
  /// In en, this message translates to:
  /// **'Personal'**
  String get homePersonal;

  /// No description provided for @homeBoardUpdate.
  ///
  /// In en, this message translates to:
  /// **'Board update'**
  String get homeBoardUpdate;

  /// No description provided for @homeMore.
  ///
  /// In en, this message translates to:
  /// **'Show more'**
  String get homeMore;

  /// No description provided for @homeUndo.
  ///
  /// In en, this message translates to:
  /// **'Undo'**
  String get homeUndo;

  /// No description provided for @homeMove.
  ///
  /// In en, this message translates to:
  /// **'Press and hold to reorder'**
  String get homeMove;

  /// No description provided for @homeKeep.
  ///
  /// In en, this message translates to:
  /// **'Keep chats archived'**
  String get homeKeep;

  /// No description provided for @homeSearchAll.
  ///
  /// In en, this message translates to:
  /// **'Search all of NChat'**
  String get homeSearchAll;

  /// No description provided for @homeClearSearch.
  ///
  /// In en, this message translates to:
  /// **'Clear recent searches'**
  String get homeClearSearch;

  /// No description provided for @homeDate.
  ///
  /// In en, this message translates to:
  /// **'Filter by date'**
  String get homeDate;

  /// No description provided for @homeFoldersAuto.
  ///
  /// In en, this message translates to:
  /// **'Automatically include'**
  String get homeFoldersAuto;

  /// No description provided for @homeCategories.
  ///
  /// In en, this message translates to:
  /// **'Visible categories'**
  String get homeCategories;

  /// No description provided for @homeArchiveDone.
  ///
  /// In en, this message translates to:
  /// **'Chat archived'**
  String get homeArchiveDone;

  /// No description provided for @homeUnarchiveDone.
  ///
  /// In en, this message translates to:
  /// **'Chat moved to Chats'**
  String get homeUnarchiveDone;

  /// No description provided for @homeReadDone.
  ///
  /// In en, this message translates to:
  /// **'Marked as read'**
  String get homeReadDone;

  /// No description provided for @homeUnreadDone.
  ///
  /// In en, this message translates to:
  /// **'Marked as unread'**
  String get homeUnreadDone;

  /// No description provided for @homePinDone.
  ///
  /// In en, this message translates to:
  /// **'Chat pinned'**
  String get homePinDone;

  /// No description provided for @homeUnpinDone.
  ///
  /// In en, this message translates to:
  /// **'Chat unpinned'**
  String get homeUnpinDone;

  /// No description provided for @homeMuteDone.
  ///
  /// In en, this message translates to:
  /// **'Chat muted'**
  String get homeMuteDone;

  /// No description provided for @homeUnmuteDone.
  ///
  /// In en, this message translates to:
  /// **'Chat unmuted'**
  String get homeUnmuteDone;

  /// No description provided for @homeMention.
  ///
  /// In en, this message translates to:
  /// **'You were mentioned'**
  String get homeMention;

  /// No description provided for @homeBlockPrompt.
  ///
  /// In en, this message translates to:
  /// **'You’ll no longer receive messages from this account.'**
  String get homeBlockPrompt;

  /// No description provided for @homeDraft.
  ///
  /// In en, this message translates to:
  /// **'Draft: {text}'**
  String homeDraft(String text);

  /// No description provided for @homeSaved.
  ///
  /// In en, this message translates to:
  /// **'Saved messages'**
  String get homeSaved;

  /// No description provided for @homeNoSaved.
  ///
  /// In en, this message translates to:
  /// **'No saved messages yet'**
  String get homeNoSaved;

  /// No description provided for @homeSaveMessage.
  ///
  /// In en, this message translates to:
  /// **'Save message'**
  String get homeSaveMessage;

  /// No description provided for @homeUnsaveMessage.
  ///
  /// In en, this message translates to:
  /// **'Remove from saved messages'**
  String get homeUnsaveMessage;

  /// No description provided for @homeRemoved.
  ///
  /// In en, this message translates to:
  /// **'Removed from saved messages'**
  String get homeRemoved;

  /// No description provided for @homeRequests.
  ///
  /// In en, this message translates to:
  /// **'Message requests'**
  String get homeRequests;

  /// No description provided for @homeNoRequests.
  ///
  /// In en, this message translates to:
  /// **'No new message requests'**
  String get homeNoRequests;

  /// No description provided for @homeAccept.
  ///
  /// In en, this message translates to:
  /// **'Accept and open chat'**
  String get homeAccept;

  /// No description provided for @homeRequestHint.
  ///
  /// In en, this message translates to:
  /// **'Message from someone outside your friends list'**
  String get homeRequestHint;

  /// No description provided for @homeCalls.
  ///
  /// In en, this message translates to:
  /// **'Calls'**
  String get homeCalls;

  /// No description provided for @homeArchiveCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 chat archived} other{{count} chats archived}}'**
  String homeArchiveCount(int count);

  /// No description provided for @homeUnarchiveCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 chat unarchived} other{{count} chats unarchived}}'**
  String homeUnarchiveCount(int count);

  /// No description provided for @nciSaved.
  ///
  /// In en, this message translates to:
  /// **'Changes saved'**
  String get nciSaved;

  /// No description provided for @nciNew.
  ///
  /// In en, this message translates to:
  /// **'New'**
  String get nciNew;

  /// No description provided for @nciContact.
  ///
  /// In en, this message translates to:
  /// **'Contact info'**
  String get nciContact;

  /// No description provided for @nciShare.
  ///
  /// In en, this message translates to:
  /// **'Share profile'**
  String get nciShare;

  /// No description provided for @nciNickname.
  ///
  /// In en, this message translates to:
  /// **'Edit nickname'**
  String get nciNickname;

  /// No description provided for @nciNicknameHint.
  ///
  /// In en, this message translates to:
  /// **'Clear to use the profile name'**
  String get nciNicknameHint;

  /// No description provided for @nciMutualGroups.
  ///
  /// In en, this message translates to:
  /// **'Mutual groups'**
  String get nciMutualGroups;

  /// No description provided for @nciBehavior.
  ///
  /// In en, this message translates to:
  /// **'Chat controls'**
  String get nciBehavior;

  /// No description provided for @nciPrivacy.
  ///
  /// In en, this message translates to:
  /// **'Account privacy'**
  String get nciPrivacy;

  /// No description provided for @nciLock.
  ///
  /// In en, this message translates to:
  /// **'App lock and security'**
  String get nciLock;

  /// No description provided for @nciDeleteConfirm.
  ///
  /// In en, this message translates to:
  /// **'Remove this conversation and its history from your devices? The other person keeps their copy.'**
  String get nciDeleteConfirm;

  /// No description provided for @nciBlockBody.
  ///
  /// In en, this message translates to:
  /// **'This will remove your friendship and stop messages and calls from this person.'**
  String get nciBlockBody;

  /// No description provided for @nciUnblockBody.
  ///
  /// In en, this message translates to:
  /// **'This person will be able to contact you again, subject to your privacy settings.'**
  String get nciUnblockBody;

  /// No description provided for @nciDisappear.
  ///
  /// In en, this message translates to:
  /// **'Disappearing messages'**
  String get nciDisappear;

  /// No description provided for @nciDisableExpiry.
  ///
  /// In en, this message translates to:
  /// **'Keep new messages. Existing timers on earlier messages will continue.'**
  String get nciDisableExpiry;

  /// No description provided for @nciApplyExpiry.
  ///
  /// In en, this message translates to:
  /// **'New messages will disappear for everyone after {duration}. Earlier messages will keep their current settings.'**
  String nciApplyExpiry(String duration);

  /// No description provided for @nciOff.
  ///
  /// In en, this message translates to:
  /// **'Off'**
  String get nciOff;

  /// No description provided for @nciDay.
  ///
  /// In en, this message translates to:
  /// **'24 hours'**
  String get nciDay;

  /// No description provided for @nciWeek.
  ///
  /// In en, this message translates to:
  /// **'7 days'**
  String get nciWeek;

  /// No description provided for @nciMonth.
  ///
  /// In en, this message translates to:
  /// **'30 days'**
  String get nciMonth;

  /// No description provided for @nciHour.
  ///
  /// In en, this message translates to:
  /// **'1 hour'**
  String get nciHour;

  /// No description provided for @nciMinutes.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{1 minute} other{{count} minutes}}'**
  String nciMinutes(int count);

  /// No description provided for @nciSeconds.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{1 second} other{{count} seconds}}'**
  String nciSeconds(int count);

  /// No description provided for @nciChanged.
  ///
  /// In en, this message translates to:
  /// **'Someone changed this setting. Review the new value and try again.'**
  String get nciChanged;

  /// No description provided for @nciWhoPosts.
  ///
  /// In en, this message translates to:
  /// **'Who can send messages'**
  String get nciWhoPosts;

  /// No description provided for @nciPublishers.
  ///
  /// In en, this message translates to:
  /// **'Anyone with publishing permission'**
  String get nciPublishers;

  /// No description provided for @nciEveryone.
  ///
  /// In en, this message translates to:
  /// **'All members'**
  String get nciEveryone;

  /// No description provided for @nciModsUp.
  ///
  /// In en, this message translates to:
  /// **'Moderators and admins'**
  String get nciModsUp;

  /// No description provided for @nciAdminsUp.
  ///
  /// In en, this message translates to:
  /// **'Owner and admins'**
  String get nciAdminsUp;

  /// No description provided for @nciSlow.
  ///
  /// In en, this message translates to:
  /// **'Slow mode for members'**
  String get nciSlow;

  /// No description provided for @nciSlowWait.
  ///
  /// In en, this message translates to:
  /// **'Slow mode is on. Wait before sending your next message.'**
  String get nciSlowWait;

  /// No description provided for @nciAddConfirm.
  ///
  /// In en, this message translates to:
  /// **'Add {friend} directly to {room}? They will be able to read the conversation.'**
  String nciAddConfirm(String friend, String room);

  /// No description provided for @nciInviteInstead.
  ///
  /// In en, this message translates to:
  /// **'No friends available to add. Use an invitation instead.'**
  String get nciInviteInstead;

  /// No description provided for @nciModerator.
  ///
  /// In en, this message translates to:
  /// **'Moderator'**
  String get nciModerator;

  /// No description provided for @nciRestrict.
  ///
  /// In en, this message translates to:
  /// **'Restrict posting for'**
  String get nciRestrict;

  /// No description provided for @nciForever.
  ///
  /// In en, this message translates to:
  /// **'Until lifted'**
  String get nciForever;

  /// No description provided for @nciRestricted.
  ///
  /// In en, this message translates to:
  /// **'Restricted'**
  String get nciRestricted;

  /// No description provided for @nciUntil.
  ///
  /// In en, this message translates to:
  /// **'Restricted until {date}'**
  String nciUntil(String date);

  /// No description provided for @nciAdded.
  ///
  /// In en, this message translates to:
  /// **'Added member'**
  String get nciAdded;

  /// No description provided for @nciPermissionsChanged.
  ///
  /// In en, this message translates to:
  /// **'Changed posting permissions'**
  String get nciPermissionsChanged;

  /// No description provided for @nciPinnedBoard.
  ///
  /// In en, this message translates to:
  /// **'Pinned on the board'**
  String get nciPinnedBoard;

  /// No description provided for @nciCreated.
  ///
  /// In en, this message translates to:
  /// **'Created'**
  String get nciCreated;

  /// No description provided for @nciWelcome.
  ///
  /// In en, this message translates to:
  /// **'Welcome message'**
  String get nciWelcome;

  /// No description provided for @nciRules.
  ///
  /// In en, this message translates to:
  /// **'Membership rules'**
  String get nciRules;

  /// No description provided for @nciApproval.
  ///
  /// In en, this message translates to:
  /// **'New members require approval'**
  String get nciApproval;

  /// No description provided for @nciManage.
  ///
  /// In en, this message translates to:
  /// **'Manage member'**
  String get nciManage;

  /// No description provided for @nciMedia.
  ///
  /// In en, this message translates to:
  /// **'Shared media'**
  String get nciMedia;

  /// No description provided for @nciModeration.
  ///
  /// In en, this message translates to:
  /// **'Moderation'**
  String get nciModeration;

  /// No description provided for @nciBans.
  ///
  /// In en, this message translates to:
  /// **'Banned members'**
  String get nciBans;

  /// No description provided for @nciRequests.
  ///
  /// In en, this message translates to:
  /// **'Join requests'**
  String get nciRequests;

  /// No description provided for @nciHistory.
  ///
  /// In en, this message translates to:
  /// **'Activity history'**
  String get nciHistory;

  /// No description provided for @nciRole.
  ///
  /// In en, this message translates to:
  /// **'Base role'**
  String get nciRole;

  /// No description provided for @nciCustomRole.
  ///
  /// In en, this message translates to:
  /// **'Custom role'**
  String get nciCustomRole;

  /// No description provided for @nciNoRole.
  ///
  /// In en, this message translates to:
  /// **'No custom role'**
  String get nciNoRole;

  /// No description provided for @nciAllowPosting.
  ///
  /// In en, this message translates to:
  /// **'Allow posting'**
  String get nciAllowPosting;

  /// No description provided for @nciBan.
  ///
  /// In en, this message translates to:
  /// **'Ban member'**
  String get nciBan;

  /// No description provided for @nciTransfer.
  ///
  /// In en, this message translates to:
  /// **'Transfer ownership'**
  String get nciTransfer;

  /// No description provided for @nciTransferBody.
  ///
  /// In en, this message translates to:
  /// **'{name} ({uid}) will control roles and can delete this room. You will no longer be the owner.'**
  String nciTransferBody(String name, String uid);

  /// No description provided for @nciBanBody.
  ///
  /// In en, this message translates to:
  /// **'{name} will be removed and cannot rejoin until unbanned.'**
  String nciBanBody(String name);

  /// No description provided for @nciTagLimit.
  ///
  /// In en, this message translates to:
  /// **'Use up to 24 characters.'**
  String get nciTagLimit;

  /// No description provided for @ncmTitle.
  ///
  /// In en, this message translates to:
  /// **'Shared media'**
  String get ncmTitle;

  /// No description provided for @ncmAll.
  ///
  /// In en, this message translates to:
  /// **'All media'**
  String get ncmAll;

  /// No description provided for @ncmPhotos.
  ///
  /// In en, this message translates to:
  /// **'Photos'**
  String get ncmPhotos;

  /// No description provided for @ncmVideos.
  ///
  /// In en, this message translates to:
  /// **'Videos'**
  String get ncmVideos;

  /// No description provided for @ncmFiles.
  ///
  /// In en, this message translates to:
  /// **'Files'**
  String get ncmFiles;

  /// No description provided for @ncmLinks.
  ///
  /// In en, this message translates to:
  /// **'Links'**
  String get ncmLinks;

  /// No description provided for @ncmAudio.
  ///
  /// In en, this message translates to:
  /// **'Audio'**
  String get ncmAudio;

  /// No description provided for @ncmVoice.
  ///
  /// In en, this message translates to:
  /// **'Voice notes'**
  String get ncmVoice;

  /// No description provided for @ncmGifs.
  ///
  /// In en, this message translates to:
  /// **'GIFs'**
  String get ncmGifs;

  /// No description provided for @ncmShared.
  ///
  /// In en, this message translates to:
  /// **'Shared content'**
  String get ncmShared;

  /// No description provided for @ncmSearch.
  ///
  /// In en, this message translates to:
  /// **'Search media or sender'**
  String get ncmSearch;

  /// No description provided for @ncmSearchLinks.
  ///
  /// In en, this message translates to:
  /// **'Search links or domains'**
  String get ncmSearchLinks;

  /// No description provided for @ncmRecent.
  ///
  /// In en, this message translates to:
  /// **'No matches in the messages loaded so far.'**
  String get ncmRecent;

  /// No description provided for @ncmLoadFailed.
  ///
  /// In en, this message translates to:
  /// **'Unable to load shared media.'**
  String get ncmLoadFailed;

  /// No description provided for @ncmOffline.
  ///
  /// In en, this message translates to:
  /// **'Showing cached messages'**
  String get ncmOffline;

  /// No description provided for @ncmJump.
  ///
  /// In en, this message translates to:
  /// **'Go to message'**
  String get ncmJump;

  /// No description provided for @ncmMissing.
  ///
  /// In en, this message translates to:
  /// **'This message is no longer available.'**
  String get ncmMissing;

  /// No description provided for @ncmThrough.
  ///
  /// In en, this message translates to:
  /// **'Show messages up to this date'**
  String get ncmThrough;

  /// No description provided for @ncmColumns.
  ///
  /// In en, this message translates to:
  /// **'Gallery columns'**
  String get ncmColumns;

  /// No description provided for @ncmGroupBy.
  ///
  /// In en, this message translates to:
  /// **'Group media by'**
  String get ncmGroupBy;

  /// No description provided for @ncmDay.
  ///
  /// In en, this message translates to:
  /// **'Day'**
  String get ncmDay;

  /// No description provided for @ncmMonth.
  ///
  /// In en, this message translates to:
  /// **'Month'**
  String get ncmMonth;

  /// No description provided for @ncmYear.
  ///
  /// In en, this message translates to:
  /// **'Year'**
  String get ncmYear;

  /// No description provided for @ncmSort.
  ///
  /// In en, this message translates to:
  /// **'Sort by'**
  String get ncmSort;

  /// No description provided for @ncmNewest.
  ///
  /// In en, this message translates to:
  /// **'Newest first'**
  String get ncmNewest;

  /// No description provided for @ncmOldest.
  ///
  /// In en, this message translates to:
  /// **'Oldest first'**
  String get ncmOldest;

  /// No description provided for @ncmName.
  ///
  /// In en, this message translates to:
  /// **'File name'**
  String get ncmName;

  /// No description provided for @ncmSize.
  ///
  /// In en, this message translates to:
  /// **'Largest first'**
  String get ncmSize;

  /// No description provided for @ncmInfo.
  ///
  /// In en, this message translates to:
  /// **'Media information'**
  String get ncmInfo;

  /// No description provided for @ncmDownload.
  ///
  /// In en, this message translates to:
  /// **'Download'**
  String get ncmDownload;

  /// No description provided for @ncmDownloads.
  ///
  /// In en, this message translates to:
  /// **'Downloads'**
  String get ncmDownloads;

  /// No description provided for @ncmDownloading.
  ///
  /// In en, this message translates to:
  /// **'Downloading'**
  String get ncmDownloading;

  /// No description provided for @ncmNoDownloads.
  ///
  /// In en, this message translates to:
  /// **'No recent downloads in this chat.'**
  String get ncmNoDownloads;

  /// No description provided for @ncmDownloadFailed.
  ///
  /// In en, this message translates to:
  /// **'Download failed. Try again.'**
  String get ncmDownloadFailed;

  /// No description provided for @ncmClear.
  ///
  /// In en, this message translates to:
  /// **'Remove local copy'**
  String get ncmClear;

  /// No description provided for @ncmClearHint.
  ///
  /// In en, this message translates to:
  /// **'The message stays in this chat. You can download the file again.'**
  String get ncmClearHint;

  /// No description provided for @ncmOpenFailed.
  ///
  /// In en, this message translates to:
  /// **'No app could open this file.'**
  String get ncmOpenFailed;

  /// No description provided for @ncmPause.
  ///
  /// In en, this message translates to:
  /// **'Pause'**
  String get ncmPause;

  /// No description provided for @ncmPaused.
  ///
  /// In en, this message translates to:
  /// **'Paused'**
  String get ncmPaused;

  /// No description provided for @ncmResume.
  ///
  /// In en, this message translates to:
  /// **'Resume'**
  String get ncmResume;

  /// No description provided for @ncmPlay.
  ///
  /// In en, this message translates to:
  /// **'Play'**
  String get ncmPlay;

  /// No description provided for @ncmAudioBusy.
  ///
  /// In en, this message translates to:
  /// **'Playback is unavailable during a call.'**
  String get ncmAudioBusy;

  /// No description provided for @ncmSaved.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Saved one item to your gallery.} other{Saved {count} items to your gallery.}}'**
  String ncmSaved(int count);

  /// No description provided for @ncmSaveFailed.
  ///
  /// In en, this message translates to:
  /// **'Saved {count} of {total}. Check available space and photo access.'**
  String ncmSaveFailed(int count, int total);

  /// No description provided for @ncmDocs.
  ///
  /// In en, this message translates to:
  /// **'Documents'**
  String get ncmDocs;

  /// No description provided for @ncmPdf.
  ///
  /// In en, this message translates to:
  /// **'PDF'**
  String get ncmPdf;

  /// No description provided for @ncmArchives.
  ///
  /// In en, this message translates to:
  /// **'Archives'**
  String get ncmArchives;

  /// No description provided for @ncmSheets.
  ///
  /// In en, this message translates to:
  /// **'Spreadsheets'**
  String get ncmSheets;

  /// No description provided for @ncmSlides.
  ///
  /// In en, this message translates to:
  /// **'Presentations'**
  String get ncmSlides;

  /// No description provided for @ncmOther.
  ///
  /// In en, this message translates to:
  /// **'Other files'**
  String get ncmOther;

  /// No description provided for @ncmEpisode.
  ///
  /// In en, this message translates to:
  /// **'Episode'**
  String get ncmEpisode;

  /// No description provided for @ncmMusic.
  ///
  /// In en, this message translates to:
  /// **'Music'**
  String get ncmMusic;

  /// No description provided for @ncmPlaylist.
  ///
  /// In en, this message translates to:
  /// **'Playlist'**
  String get ncmPlaylist;

  /// No description provided for @ncmProfile.
  ///
  /// In en, this message translates to:
  /// **'Nova profile'**
  String get ncmProfile;

  /// No description provided for @ncmGroupInvite.
  ///
  /// In en, this message translates to:
  /// **'Group invitation'**
  String get ncmGroupInvite;

  /// No description provided for @ncmCommunityInvite.
  ///
  /// In en, this message translates to:
  /// **'Community invitation'**
  String get ncmCommunityInvite;

  /// No description provided for @ncmClanInvite.
  ///
  /// In en, this message translates to:
  /// **'Clan invitation'**
  String get ncmClanInvite;

  /// No description provided for @ncmEvent.
  ///
  /// In en, this message translates to:
  /// **'Event'**
  String get ncmEvent;

  /// No description provided for @ncmWorld.
  ///
  /// In en, this message translates to:
  /// **'Nova World'**
  String get ncmWorld;

  /// No description provided for @ncmEdit.
  ///
  /// In en, this message translates to:
  /// **'Edit photo'**
  String get ncmEdit;

  /// No description provided for @ncmMoveText.
  ///
  /// In en, this message translates to:
  /// **'Tap text to edit or drag to move it.'**
  String get ncmMoveText;

  /// No description provided for @ncmCropHint.
  ///
  /// In en, this message translates to:
  /// **'Drag the edges to crop'**
  String get ncmCropHint;

  /// No description provided for @ncmCaption.
  ///
  /// In en, this message translates to:
  /// **'Add a caption…'**
  String get ncmCaption;

  /// No description provided for @ncmQuality.
  ///
  /// In en, this message translates to:
  /// **'Image quality'**
  String get ncmQuality;

  /// No description provided for @ncmOriginal.
  ///
  /// In en, this message translates to:
  /// **'Original quality'**
  String get ncmOriginal;

  /// No description provided for @ncmCompressed.
  ///
  /// In en, this message translates to:
  /// **'Compressed'**
  String get ncmCompressed;

  /// No description provided for @ncmHd.
  ///
  /// In en, this message translates to:
  /// **'HD'**
  String get ncmHd;

  /// No description provided for @ncmSd.
  ///
  /// In en, this message translates to:
  /// **'SD'**
  String get ncmSd;

  /// No description provided for @ncmNatural.
  ///
  /// In en, this message translates to:
  /// **'Original'**
  String get ncmNatural;

  /// No description provided for @ncmVivid.
  ///
  /// In en, this message translates to:
  /// **'Vivid'**
  String get ncmVivid;

  /// No description provided for @ncmWarm.
  ///
  /// In en, this message translates to:
  /// **'Warm'**
  String get ncmWarm;

  /// No description provided for @ncmCool.
  ///
  /// In en, this message translates to:
  /// **'Cool'**
  String get ncmCool;

  /// No description provided for @ncmMono.
  ///
  /// In en, this message translates to:
  /// **'Mono'**
  String get ncmMono;

  /// No description provided for @ncmSepia.
  ///
  /// In en, this message translates to:
  /// **'Sepia'**
  String get ncmSepia;

  /// No description provided for @ncmFade.
  ///
  /// In en, this message translates to:
  /// **'Fade'**
  String get ncmFade;

  /// No description provided for @ncmNoir.
  ///
  /// In en, this message translates to:
  /// **'Noir'**
  String get ncmNoir;

  /// No description provided for @ncmBrightness.
  ///
  /// In en, this message translates to:
  /// **'Brightness'**
  String get ncmBrightness;

  /// No description provided for @ncmContrast.
  ///
  /// In en, this message translates to:
  /// **'Contrast'**
  String get ncmContrast;

  /// No description provided for @ncmSaturation.
  ///
  /// In en, this message translates to:
  /// **'Saturation'**
  String get ncmSaturation;

  /// No description provided for @ncmCrop.
  ///
  /// In en, this message translates to:
  /// **'Crop or rotate'**
  String get ncmCrop;

  /// No description provided for @ncmDraw.
  ///
  /// In en, this message translates to:
  /// **'Draw'**
  String get ncmDraw;

  /// No description provided for @ncmAddText.
  ///
  /// In en, this message translates to:
  /// **'Add text'**
  String get ncmAddText;

  /// No description provided for @ncmFilter.
  ///
  /// In en, this message translates to:
  /// **'Filter'**
  String get ncmFilter;

  /// No description provided for @ncmAdjust.
  ///
  /// In en, this message translates to:
  /// **'Adjust'**
  String get ncmAdjust;

  /// No description provided for @ncmBlur.
  ///
  /// In en, this message translates to:
  /// **'Blur'**
  String get ncmBlur;

  /// No description provided for @ncmFree.
  ///
  /// In en, this message translates to:
  /// **'Freeform'**
  String get ncmFree;

  /// No description provided for @ncNoticeCenter.
  ///
  /// In en, this message translates to:
  /// **'Notifications'**
  String get ncNoticeCenter;

  /// No description provided for @ncNoticeReadAll.
  ///
  /// In en, this message translates to:
  /// **'Mark all notifications as read'**
  String get ncNoticeReadAll;

  /// No description provided for @ncNoticeUnread.
  ///
  /// In en, this message translates to:
  /// **'Unread'**
  String get ncNoticeUnread;

  /// No description provided for @ncNoticeAll.
  ///
  /// In en, this message translates to:
  /// **'All'**
  String get ncNoticeAll;

  /// No description provided for @ncNoticeEmpty.
  ///
  /// In en, this message translates to:
  /// **'No new activity'**
  String get ncNoticeEmpty;

  /// No description provided for @ncNoticeEmptyDetail.
  ///
  /// In en, this message translates to:
  /// **'Invitations, replies and updates will appear here.'**
  String get ncNoticeEmptyDetail;

  /// No description provided for @ncNoticeOffline.
  ///
  /// In en, this message translates to:
  /// **'Couldn’t load notifications. Check your connection.'**
  String get ncNoticeOffline;

  /// No description provided for @ncNoticeActionFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn’t complete that action. Open NChat and try again.'**
  String get ncNoticeActionFailed;

  /// No description provided for @ncNoticeOlder.
  ///
  /// In en, this message translates to:
  /// **'Show earlier notifications'**
  String get ncNoticeOlder;

  /// No description provided for @ncNoticeNew.
  ///
  /// In en, this message translates to:
  /// **'New message'**
  String get ncNoticeNew;

  /// No description provided for @ncNoticeReply.
  ///
  /// In en, this message translates to:
  /// **'Reply'**
  String get ncNoticeReply;

  /// No description provided for @ncNoticeRead.
  ///
  /// In en, this message translates to:
  /// **'Mark as read'**
  String get ncNoticeRead;

  /// No description provided for @ncNoticeSend.
  ///
  /// In en, this message translates to:
  /// **'Send'**
  String get ncNoticeSend;

  /// No description provided for @ncNoticeFriend.
  ///
  /// In en, this message translates to:
  /// **'New friend request'**
  String get ncNoticeFriend;

  /// No description provided for @ncNoticeMention.
  ///
  /// In en, this message translates to:
  /// **'You were mentioned'**
  String get ncNoticeMention;

  /// No description provided for @ncNoticeResponse.
  ///
  /// In en, this message translates to:
  /// **'Reply to your message'**
  String get ncNoticeResponse;

  /// No description provided for @ncNoticeReaction.
  ///
  /// In en, this message translates to:
  /// **'Reaction to your message'**
  String get ncNoticeReaction;

  /// No description provided for @ncNoticeGroup.
  ///
  /// In en, this message translates to:
  /// **'Group invitation'**
  String get ncNoticeGroup;

  /// No description provided for @ncNoticeCommunity.
  ///
  /// In en, this message translates to:
  /// **'Community invitation'**
  String get ncNoticeCommunity;

  /// No description provided for @ncNoticeClan.
  ///
  /// In en, this message translates to:
  /// **'Clan invitation'**
  String get ncNoticeClan;

  /// No description provided for @ncNoticeQuest.
  ///
  /// In en, this message translates to:
  /// **'Quest completed'**
  String get ncNoticeQuest;

  /// No description provided for @ncNoticeAchievement.
  ///
  /// In en, this message translates to:
  /// **'Achievement unlocked'**
  String get ncNoticeAchievement;

  /// No description provided for @ncNoticeMonth.
  ///
  /// In en, this message translates to:
  /// **'One month with Nova'**
  String get ncNoticeMonth;

  /// No description provided for @ncNoticeYear.
  ///
  /// In en, this message translates to:
  /// **'One year with Nova'**
  String get ncNoticeYear;

  /// No description provided for @ncNoticeFounding.
  ///
  /// In en, this message translates to:
  /// **'Founding member'**
  String get ncNoticeFounding;

  /// No description provided for @ncNoticeEarly.
  ///
  /// In en, this message translates to:
  /// **'Early supporter'**
  String get ncNoticeEarly;

  /// No description provided for @ncNoticeTester.
  ///
  /// In en, this message translates to:
  /// **'Beta tester'**
  String get ncNoticeTester;

  /// No description provided for @ncNoticeSubscription.
  ///
  /// In en, this message translates to:
  /// **'Subscription updated'**
  String get ncNoticeSubscription;

  /// No description provided for @ncNoticeExpired.
  ///
  /// In en, this message translates to:
  /// **'Subscription ended'**
  String get ncNoticeExpired;

  /// No description provided for @ncNoticeEvent.
  ///
  /// In en, this message translates to:
  /// **'New event'**
  String get ncNoticeEvent;

  /// No description provided for @ncNoticeAnnouncement.
  ///
  /// In en, this message translates to:
  /// **'Announcement'**
  String get ncNoticeAnnouncement;

  /// No description provided for @ncNoticeRequest.
  ///
  /// In en, this message translates to:
  /// **'Content request update'**
  String get ncNoticeRequest;

  /// No description provided for @ncNoticeOpen.
  ///
  /// In en, this message translates to:
  /// **'Open'**
  String get ncNoticeOpen;

  /// No description provided for @ncNoticeMessages.
  ///
  /// In en, this message translates to:
  /// **'Messages'**
  String get ncNoticeMessages;

  /// No description provided for @ncNoticeMessagesHint.
  ///
  /// In en, this message translates to:
  /// **'Messages and conversation activity'**
  String get ncNoticeMessagesHint;

  /// No description provided for @ncNoticeCalls.
  ///
  /// In en, this message translates to:
  /// **'Calls'**
  String get ncNoticeCalls;

  /// No description provided for @ncNoticeCallsHint.
  ///
  /// In en, this message translates to:
  /// **'Incoming voice and video calls'**
  String get ncNoticeCallsHint;

  /// No description provided for @ncNoticeQuiet.
  ///
  /// In en, this message translates to:
  /// **'Silent'**
  String get ncNoticeQuiet;

  /// No description provided for @ncNoticeDefault.
  ///
  /// In en, this message translates to:
  /// **'Default'**
  String get ncNoticeDefault;

  /// No description provided for @ncNoticeAlarm.
  ///
  /// In en, this message translates to:
  /// **'Alarm'**
  String get ncNoticeAlarm;

  /// No description provided for @ncNoticeRingtone.
  ///
  /// In en, this message translates to:
  /// **'Ringtone'**
  String get ncNoticeRingtone;

  /// No description provided for @ncNoticeShort.
  ///
  /// In en, this message translates to:
  /// **'Short vibration'**
  String get ncNoticeShort;

  /// No description provided for @ncNoticeDouble.
  ///
  /// In en, this message translates to:
  /// **'Double vibration'**
  String get ncNoticeDouble;

  /// No description provided for @ncNoticeGeneral.
  ///
  /// In en, this message translates to:
  /// **'General'**
  String get ncNoticeGeneral;

  /// No description provided for @ncNoticeGeneralHint.
  ///
  /// In en, this message translates to:
  /// **'News, requests and updates'**
  String get ncNoticeGeneralHint;

  /// No description provided for @ncNoticeDownloadHint.
  ///
  /// In en, this message translates to:
  /// **'Download progress and completed files'**
  String get ncNoticeDownloadHint;

  /// No description provided for @ncNoticeDownloaded.
  ///
  /// In en, this message translates to:
  /// **'Download complete'**
  String get ncNoticeDownloaded;

  /// No description provided for @ncNoticeDownloading.
  ///
  /// In en, this message translates to:
  /// **'Downloading'**
  String get ncNoticeDownloading;

  /// No description provided for @ncNoticePlay.
  ///
  /// In en, this message translates to:
  /// **'Play'**
  String get ncNoticePlay;

  /// No description provided for @spShareActivity.
  ///
  /// In en, this message translates to:
  /// **'Share what I watch, listen to and play'**
  String get spShareActivity;

  /// No description provided for @spWatching.
  ///
  /// In en, this message translates to:
  /// **'Currently watching'**
  String get spWatching;

  /// No description provided for @spListening.
  ///
  /// In en, this message translates to:
  /// **'Currently listening'**
  String get spListening;

  /// No description provided for @spPlaying.
  ///
  /// In en, this message translates to:
  /// **'Playing'**
  String get spPlaying;

  /// No description provided for @spFavorites.
  ///
  /// In en, this message translates to:
  /// **'Favorite anime and movies'**
  String get spFavorites;

  /// No description provided for @spOverview.
  ///
  /// In en, this message translates to:
  /// **'Overview'**
  String get spOverview;

  /// No description provided for @spGroups.
  ///
  /// In en, this message translates to:
  /// **'Mutual groups and communities'**
  String get spGroups;

  /// No description provided for @spNoGroups.
  ///
  /// In en, this message translates to:
  /// **'No shared groups or communities yet.'**
  String get spNoGroups;

  /// No description provided for @spMedia.
  ///
  /// In en, this message translates to:
  /// **'Shared media'**
  String get spMedia;

  /// No description provided for @spNoMedia.
  ///
  /// In en, this message translates to:
  /// **'No shared conversation yet.'**
  String get spNoMedia;

  /// No description provided for @spLink.
  ///
  /// In en, this message translates to:
  /// **'Copy profile link'**
  String get spLink;

  /// No description provided for @spShareContact.
  ///
  /// In en, this message translates to:
  /// **'Share contact'**
  String get spShareContact;

  /// No description provided for @spNickname.
  ///
  /// In en, this message translates to:
  /// **'Edit nickname'**
  String get spNickname;

  /// No description provided for @spClearNickname.
  ///
  /// In en, this message translates to:
  /// **'Clear nickname'**
  String get spClearNickname;

  /// No description provided for @spOnlyFriends.
  ///
  /// In en, this message translates to:
  /// **'Friends only'**
  String get spOnlyFriends;

  /// No description provided for @spHidden.
  ///
  /// In en, this message translates to:
  /// **'This section is private.'**
  String get spHidden;

  /// No description provided for @spPost.
  ///
  /// In en, this message translates to:
  /// **'New post'**
  String get spPost;

  /// No description provided for @spWrite.
  ///
  /// In en, this message translates to:
  /// **'What would you like to share?'**
  String get spWrite;

  /// No description provided for @spEmptyBoard.
  ///
  /// In en, this message translates to:
  /// **'No posts yet.'**
  String get spEmptyBoard;

  /// No description provided for @spEmptyList.
  ///
  /// In en, this message translates to:
  /// **'No titles to show.'**
  String get spEmptyList;

  /// No description provided for @spEmptyComments.
  ///
  /// In en, this message translates to:
  /// **'Start the conversation.'**
  String get spEmptyComments;

  /// No description provided for @spSaveWish.
  ///
  /// In en, this message translates to:
  /// **'Save to wishlist'**
  String get spSaveWish;

  /// No description provided for @spCollection.
  ///
  /// In en, this message translates to:
  /// **'Collection'**
  String get spCollection;

  /// No description provided for @spFavorite.
  ///
  /// In en, this message translates to:
  /// **'Show in favorites'**
  String get spFavorite;

  /// No description provided for @spTotal.
  ///
  /// In en, this message translates to:
  /// **'Total episodes or tracks'**
  String get spTotal;

  /// No description provided for @spInvalidProgress.
  ///
  /// In en, this message translates to:
  /// **'Use whole numbers from 0 to 100,000. Progress cannot exceed the total.'**
  String get spInvalidProgress;

  /// No description provided for @spProgress.
  ///
  /// In en, this message translates to:
  /// **'{watched} / {total}'**
  String spProgress(int watched, int total);

  /// No description provided for @spRecent.
  ///
  /// In en, this message translates to:
  /// **'Recently updated'**
  String get spRecent;

  /// No description provided for @spCatalog.
  ///
  /// In en, this message translates to:
  /// **'Anime, movie or series'**
  String get spCatalog;

  /// No description provided for @spLibrary.
  ///
  /// In en, this message translates to:
  /// **'From my watchlist'**
  String get spLibrary;

  /// No description provided for @spMusicSearch.
  ///
  /// In en, this message translates to:
  /// **'Find a song or artist'**
  String get spMusicSearch;

  /// No description provided for @spRemove.
  ///
  /// In en, this message translates to:
  /// **'Remove this item?'**
  String get spRemove;

  /// No description provided for @spEmptyPost.
  ///
  /// In en, this message translates to:
  /// **'Add text, media or a title before posting.'**
  String get spEmptyPost;

  /// No description provided for @spVideo.
  ///
  /// In en, this message translates to:
  /// **'Video'**
  String get spVideo;

  /// No description provided for @spReact.
  ///
  /// In en, this message translates to:
  /// **'Like'**
  String get spReact;

  /// No description provided for @spUnreact.
  ///
  /// In en, this message translates to:
  /// **'Unlike'**
  String get spUnreact;

  /// No description provided for @spWriteComment.
  ///
  /// In en, this message translates to:
  /// **'Write a comment'**
  String get spWriteComment;

  /// No description provided for @spReplyTo.
  ///
  /// In en, this message translates to:
  /// **'Replying to {name}'**
  String spReplyTo(String name);

  /// No description provided for @spCommentCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =0{Comment} =1{1 comment} other{{count} comments}}'**
  String spCommentCount(int count);

  /// No description provided for @spDuplicate.
  ///
  /// In en, this message translates to:
  /// **'This title is already on your wishlist.'**
  String get spDuplicate;

  /// No description provided for @spStale.
  ///
  /// In en, this message translates to:
  /// **'This item changed. Refresh before editing it again.'**
  String get spStale;

  /// No description provided for @spNicknameLimit.
  ///
  /// In en, this message translates to:
  /// **'Use up to 32 characters.'**
  String get spNicknameLimit;

  /// No description provided for @spVisibility.
  ///
  /// In en, this message translates to:
  /// **'Who can see this?'**
  String get spVisibility;

  /// No description provided for @spPinned.
  ///
  /// In en, this message translates to:
  /// **'Pin to board'**
  String get spPinned;

  /// No description provided for @spNoMusic.
  ///
  /// In en, this message translates to:
  /// **'Search for music or choose a favorite.'**
  String get spNoMusic;

  /// No description provided for @spViewDetails.
  ///
  /// In en, this message translates to:
  /// **'Open details'**
  String get spViewDetails;

  /// No description provided for @spNewWish.
  ///
  /// In en, this message translates to:
  /// **'Add a title'**
  String get spNewWish;

  /// No description provided for @spMyActivity.
  ///
  /// In en, this message translates to:
  /// **'Activity'**
  String get spMyActivity;

  /// No description provided for @spUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Profile unavailable'**
  String get spUnavailable;

  /// No description provided for @spNoConnection.
  ///
  /// In en, this message translates to:
  /// **'Reconnect to see this profile.'**
  String get spNoConnection;

  /// No description provided for @spClose.
  ///
  /// In en, this message translates to:
  /// **'Close profile'**
  String get spClose;

  /// No description provided for @spInvalidMedia.
  ///
  /// In en, this message translates to:
  /// **'Choose a smaller image or video.'**
  String get spInvalidMedia;

  /// No description provided for @spLinkUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Could not open this profile link.'**
  String get spLinkUnavailable;

  /// No description provided for @spEditPost.
  ///
  /// In en, this message translates to:
  /// **'Edit post'**
  String get spEditPost;

  /// No description provided for @spEditWish.
  ///
  /// In en, this message translates to:
  /// **'Edit wishlist item'**
  String get spEditWish;

  /// No description provided for @spFilter.
  ///
  /// In en, this message translates to:
  /// **'Filter by type'**
  String get spFilter;

  /// No description provided for @spSort.
  ///
  /// In en, this message translates to:
  /// **'Sort wishlist'**
  String get spSort;

  /// No description provided for @spReplyMissing.
  ///
  /// In en, this message translates to:
  /// **'Original comment unavailable'**
  String get spReplyMissing;

  /// No description provided for @spBack.
  ///
  /// In en, this message translates to:
  /// **'Cancel changes'**
  String get spBack;

  /// No description provided for @novaRankUsers.
  ///
  /// In en, this message translates to:
  /// **'People'**
  String get novaRankUsers;

  /// No description provided for @novaRankClans.
  ///
  /// In en, this message translates to:
  /// **'Clans'**
  String get novaRankClans;

  /// No description provided for @novaRankCommunities.
  ///
  /// In en, this message translates to:
  /// **'Communities'**
  String get novaRankCommunities;

  /// No description provided for @novaRankPeriod.
  ///
  /// In en, this message translates to:
  /// **'Ranking period'**
  String get novaRankPeriod;

  /// No description provided for @novaRankScope.
  ///
  /// In en, this message translates to:
  /// **'Compare with'**
  String get novaRankScope;

  /// No description provided for @novaRankGlobal.
  ///
  /// In en, this message translates to:
  /// **'Global'**
  String get novaRankGlobal;

  /// No description provided for @novaRankRegional.
  ///
  /// In en, this message translates to:
  /// **'My region'**
  String get novaRankRegional;

  /// No description provided for @novaRankFriends.
  ///
  /// In en, this message translates to:
  /// **'Friends'**
  String get novaRankFriends;

  /// No description provided for @novaRankMetric.
  ///
  /// In en, this message translates to:
  /// **'Rank by'**
  String get novaRankMetric;

  /// No description provided for @novaRankScore.
  ///
  /// In en, this message translates to:
  /// **'Overall score'**
  String get novaRankScore;

  /// No description provided for @novaRankXp.
  ///
  /// In en, this message translates to:
  /// **'XP'**
  String get novaRankXp;

  /// No description provided for @novaRankLevel.
  ///
  /// In en, this message translates to:
  /// **'Level'**
  String get novaRankLevel;

  /// No description provided for @novaRankLevelGain.
  ///
  /// In en, this message translates to:
  /// **'Levels gained'**
  String get novaRankLevelGain;

  /// No description provided for @novaRankAchievements.
  ///
  /// In en, this message translates to:
  /// **'Achievements'**
  String get novaRankAchievements;

  /// No description provided for @novaRankQuests.
  ///
  /// In en, this message translates to:
  /// **'Completed quests'**
  String get novaRankQuests;

  /// No description provided for @novaRankContribution.
  ///
  /// In en, this message translates to:
  /// **'Contribution'**
  String get novaRankContribution;

  /// No description provided for @novaRankWorld.
  ///
  /// In en, this message translates to:
  /// **'Nova World progress days'**
  String get novaRankWorld;

  /// No description provided for @novaRankEpisodes.
  ///
  /// In en, this message translates to:
  /// **'Episodes watched'**
  String get novaRankEpisodes;

  /// No description provided for @novaRankActive.
  ///
  /// In en, this message translates to:
  /// **'Active members'**
  String get novaRankActive;

  /// No description provided for @novaRankEngagement.
  ///
  /// In en, this message translates to:
  /// **'Community engagement'**
  String get novaRankEngagement;

  /// No description provided for @novaRankEvents.
  ///
  /// In en, this message translates to:
  /// **'Event registrations'**
  String get novaRankEvents;

  /// No description provided for @novaRankGrowth.
  ///
  /// In en, this message translates to:
  /// **'New members'**
  String get novaRankGrowth;

  /// No description provided for @novaRankPersonal.
  ///
  /// In en, this message translates to:
  /// **'Your rank'**
  String get novaRankPersonal;

  /// No description provided for @novaRankMissing.
  ///
  /// In en, this message translates to:
  /// **'Not ranked yet'**
  String get novaRankMissing;

  /// No description provided for @novaRankNew.
  ///
  /// In en, this message translates to:
  /// **'New'**
  String get novaRankNew;

  /// No description provided for @novaRankRewards.
  ///
  /// In en, this message translates to:
  /// **'Ranking rewards'**
  String get novaRankRewards;

  /// No description provided for @novaRankRewardEmpty.
  ///
  /// In en, this message translates to:
  /// **'No prizes have been announced for this ranking.'**
  String get novaRankRewardEmpty;

  /// No description provided for @novaRankPrevious.
  ///
  /// In en, this message translates to:
  /// **'Arrows compare with the previous period. All-time rankings compare with yesterday.'**
  String get novaRankPrevious;

  /// No description provided for @novaRankSearch.
  ///
  /// In en, this message translates to:
  /// **'Search by name or tag'**
  String get novaRankSearch;

  /// No description provided for @novaRankRegionMissing.
  ///
  /// In en, this message translates to:
  /// **'Set your country in your profile to enter regional rankings.'**
  String get novaRankRegionMissing;

  /// No description provided for @novaRankMore.
  ///
  /// In en, this message translates to:
  /// **'Show more'**
  String get novaRankMore;

  /// No description provided for @novaRankUp.
  ///
  /// In en, this message translates to:
  /// **'Up {places}'**
  String novaRankUp(String places);

  /// No description provided for @novaRankDown.
  ///
  /// In en, this message translates to:
  /// **'Down {places}'**
  String novaRankDown(String places);

  /// No description provided for @novaRankPlace.
  ///
  /// In en, this message translates to:
  /// **'Rank {place}'**
  String novaRankPlace(String place);

  /// No description provided for @novaRankLoadFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not refresh the rankings. Try again.'**
  String get novaRankLoadFailed;

  /// No description provided for @novaPeriodDaily.
  ///
  /// In en, this message translates to:
  /// **'Daily'**
  String get novaPeriodDaily;

  /// No description provided for @novaPeriodWeekly.
  ///
  /// In en, this message translates to:
  /// **'Weekly'**
  String get novaPeriodWeekly;

  /// No description provided for @novaPeriodMonthly.
  ///
  /// In en, this message translates to:
  /// **'Monthly'**
  String get novaPeriodMonthly;

  /// No description provided for @novaPeriodSeasonal.
  ///
  /// In en, this message translates to:
  /// **'Seasonal'**
  String get novaPeriodSeasonal;

  /// No description provided for @novaPeriodAll.
  ///
  /// In en, this message translates to:
  /// **'All time'**
  String get novaPeriodAll;

  /// No description provided for @novaPeriodTime.
  ///
  /// In en, this message translates to:
  /// **'{days}d {hours}h {minutes}m'**
  String novaPeriodTime(String days, String hours, String minutes);

  /// No description provided for @novaPeriodSoon.
  ///
  /// In en, this message translates to:
  /// **'Less than a minute left'**
  String get novaPeriodSoon;

  /// No description provided for @novaPeriodReset.
  ///
  /// In en, this message translates to:
  /// **'Resets in {duration}'**
  String novaPeriodReset(String duration);

  /// No description provided for @novaQuestEvent.
  ///
  /// In en, this message translates to:
  /// **'Special events'**
  String get novaQuestEvent;

  /// No description provided for @novaQuestSocial.
  ///
  /// In en, this message translates to:
  /// **'Social'**
  String get novaQuestSocial;

  /// No description provided for @novaQuestWorld.
  ///
  /// In en, this message translates to:
  /// **'Nova World'**
  String get novaQuestWorld;

  /// No description provided for @novaQuestAchievement.
  ///
  /// In en, this message translates to:
  /// **'Milestones'**
  String get novaQuestAchievement;

  /// No description provided for @novaQuestCategory.
  ///
  /// In en, this message translates to:
  /// **'Mission category'**
  String get novaQuestCategory;

  /// No description provided for @novaQuestStreak.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =0{Start your streak} one{1-day streak} other{{count}-day streak}}'**
  String novaQuestStreak(int count);

  /// No description provided for @novaQuestCheckIn.
  ///
  /// In en, this message translates to:
  /// **'Check in'**
  String get novaQuestCheckIn;

  /// No description provided for @novaQuestChecked.
  ///
  /// In en, this message translates to:
  /// **'Checked in today'**
  String get novaQuestChecked;

  /// No description provided for @novaQuestClaimed.
  ///
  /// In en, this message translates to:
  /// **'Claimed'**
  String get novaQuestClaimed;

  /// No description provided for @novaQuestCompleted.
  ///
  /// In en, this message translates to:
  /// **'Completed'**
  String get novaQuestCompleted;

  /// No description provided for @novaQuestReady.
  ///
  /// In en, this message translates to:
  /// **'Ready to claim'**
  String get novaQuestReady;

  /// No description provided for @novaQuestClaimAll.
  ///
  /// In en, this message translates to:
  /// **'Claim all ({count})'**
  String novaQuestClaimAll(String count);

  /// No description provided for @novaQuestOpen.
  ///
  /// In en, this message translates to:
  /// **'Go to mission'**
  String get novaQuestOpen;

  /// No description provided for @novaQuestHistory.
  ///
  /// In en, this message translates to:
  /// **'Completed missions'**
  String get novaQuestHistory;

  /// No description provided for @novaQuestHistoryEmpty.
  ///
  /// In en, this message translates to:
  /// **'Completed missions will appear here.'**
  String get novaQuestHistoryEmpty;

  /// No description provided for @novaQuestClaimError.
  ///
  /// In en, this message translates to:
  /// **'Could not confirm your reward. Refresh to check its status.'**
  String get novaQuestClaimError;

  /// No description provided for @novaQuestExpired.
  ///
  /// In en, this message translates to:
  /// **'This mission has changed. Check the updated list.'**
  String get novaQuestExpired;

  /// No description provided for @novaQuestReward.
  ///
  /// In en, this message translates to:
  /// **'{amount} Orbs'**
  String novaQuestReward(String amount);

  /// No description provided for @novaQuestEarned.
  ///
  /// In en, this message translates to:
  /// **'You earned {amount} Orbs'**
  String novaQuestEarned(String amount);

  /// No description provided for @novaQuestCompleteAlert.
  ///
  /// In en, this message translates to:
  /// **'Mission complete: {name}'**
  String novaQuestCompleteAlert(String name);

  /// No description provided for @novaQuestCompleteBatch.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{One mission completed} other{{count} missions completed}}'**
  String novaQuestCompleteBatch(int count);

  /// No description provided for @novaQuestLogin.
  ///
  /// In en, this message translates to:
  /// **'Check in once a day. Missing a day resets your streak.'**
  String get novaQuestLogin;

  /// No description provided for @novaQuestWatch.
  ///
  /// In en, this message translates to:
  /// **'Only completed episodes that qualify for a watch reward count.'**
  String get novaQuestWatch;

  /// No description provided for @novaQuestClan.
  ///
  /// In en, this message translates to:
  /// **'Contribute XP through chat, rewarded episodes or your clan in Nova World.'**
  String get novaQuestClan;

  /// No description provided for @novaQuestSocialHint.
  ///
  /// In en, this message translates to:
  /// **'Only messages that earn XP count. Repeated or forwarded messages do not count.'**
  String get novaQuestSocialHint;

  /// No description provided for @novaQuestEventHint.
  ///
  /// In en, this message translates to:
  /// **'Choose Going on another member’s event in a public community. Each event counts once.'**
  String get novaQuestEventHint;

  /// No description provided for @novaQuestWorldHint.
  ///
  /// In en, this message translates to:
  /// **'Save a new season best in Nova World. Only one improvement per day counts.'**
  String get novaQuestWorldHint;

  /// No description provided for @novaQuestLevelHint.
  ///
  /// In en, this message translates to:
  /// **'Earn XP through chat or by finishing episodes.'**
  String get novaQuestLevelHint;

  /// No description provided for @novaQuestInviteHint.
  ///
  /// In en, this message translates to:
  /// **'Referral rewards are paid automatically after approval.'**
  String get novaQuestInviteHint;

  /// No description provided for @novaQuestExpiredReward.
  ///
  /// In en, this message translates to:
  /// **'Claim window closed'**
  String get novaQuestExpiredReward;

  /// No description provided for @novaQuestSignIn.
  ///
  /// In en, this message translates to:
  /// **'Sign in with a member account to view missions.'**
  String get novaQuestSignIn;

  /// No description provided for @novaQuestSchedule.
  ///
  /// In en, this message translates to:
  /// **'Daily resets use midnight UTC. Weekly resets are on Monday.'**
  String get novaQuestSchedule;

  /// No description provided for @novaQuestUnable.
  ///
  /// In en, this message translates to:
  /// **'Could not open this mission. Try again.'**
  String get novaQuestUnable;

  /// No description provided for @roomBehavior.
  ///
  /// In en, this message translates to:
  /// **'Chat behavior'**
  String get roomBehavior;

  /// No description provided for @roomAlerts.
  ///
  /// In en, this message translates to:
  /// **'Notifications for this chat'**
  String get roomAlerts;

  /// No description provided for @roomStorage.
  ///
  /// In en, this message translates to:
  /// **'Chat storage'**
  String get roomStorage;

  /// No description provided for @roomMuted.
  ///
  /// In en, this message translates to:
  /// **'You’re muted in this chat.'**
  String get roomMuted;

  /// No description provided for @roomReadOnly.
  ///
  /// In en, this message translates to:
  /// **'Only permitted members can post here.'**
  String get roomReadOnly;

  /// No description provided for @roomRecording.
  ///
  /// In en, this message translates to:
  /// **'{name} is recording a voice note…'**
  String roomRecording(String name);

  /// No description provided for @roomExpand.
  ///
  /// In en, this message translates to:
  /// **'Expand pinned message'**
  String get roomExpand;

  /// No description provided for @roomCollapse.
  ///
  /// In en, this message translates to:
  /// **'Collapse pinned message'**
  String get roomCollapse;

  /// No description provided for @roomReactions.
  ///
  /// In en, this message translates to:
  /// **'Reactions'**
  String get roomReactions;

  /// No description provided for @roomSaveGallery.
  ///
  /// In en, this message translates to:
  /// **'Save to gallery'**
  String get roomSaveGallery;

  /// No description provided for @roomSaved.
  ///
  /// In en, this message translates to:
  /// **'Saved to gallery'**
  String get roomSaved;

  /// No description provided for @roomOriginal.
  ///
  /// In en, this message translates to:
  /// **'Original quality'**
  String get roomOriginal;

  /// No description provided for @roomCompressed.
  ///
  /// In en, this message translates to:
  /// **'Compressed quality'**
  String get roomCompressed;

  /// No description provided for @roomAlbumIndex.
  ///
  /// In en, this message translates to:
  /// **'{position} of {total}'**
  String roomAlbumIndex(int position, int total);

  /// No description provided for @roomSend.
  ///
  /// In en, this message translates to:
  /// **'Send'**
  String get roomSend;

  /// No description provided for @roomCaption.
  ///
  /// In en, this message translates to:
  /// **'Add a caption'**
  String get roomCaption;

  /// No description provided for @roomDownload.
  ///
  /// In en, this message translates to:
  /// **'Download'**
  String get roomDownload;

  /// No description provided for @roomStorageFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn’t save the message. Free up space and retry.'**
  String get roomStorageFailed;

  /// No description provided for @roomOfflineQueued.
  ///
  /// In en, this message translates to:
  /// **'Queued until you’re back online'**
  String get roomOfflineQueued;

  /// No description provided for @roomSlowMode.
  ///
  /// In en, this message translates to:
  /// **'Wait a moment before sending again.'**
  String get roomSlowMode;

  /// No description provided for @roomSpam.
  ///
  /// In en, this message translates to:
  /// **'Remove repeated text, mass mentions or spam links.'**
  String get roomSpam;

  /// No description provided for @roomPasteImage.
  ///
  /// In en, this message translates to:
  /// **'Paste image'**
  String get roomPasteImage;

  /// No description provided for @roomClipboardEmpty.
  ///
  /// In en, this message translates to:
  /// **'No image available to paste.'**
  String get roomClipboardEmpty;

  /// No description provided for @roomSpoiler.
  ///
  /// In en, this message translates to:
  /// **'Spoiler'**
  String get roomSpoiler;

  /// No description provided for @roomReveal.
  ///
  /// In en, this message translates to:
  /// **'Tap to reveal spoiler'**
  String get roomReveal;

  /// No description provided for @roomShare.
  ///
  /// In en, this message translates to:
  /// **'Share'**
  String get roomShare;

  /// No description provided for @roomEpisode.
  ///
  /// In en, this message translates to:
  /// **'Episode'**
  String get roomEpisode;

  /// No description provided for @roomSong.
  ///
  /// In en, this message translates to:
  /// **'Song'**
  String get roomSong;

  /// No description provided for @roomPlaylist.
  ///
  /// In en, this message translates to:
  /// **'Playlist'**
  String get roomPlaylist;

  /// No description provided for @roomMediaLink.
  ///
  /// In en, this message translates to:
  /// **'Paste an HTTPS link'**
  String get roomMediaLink;

  /// No description provided for @roomMediaTitle.
  ///
  /// In en, this message translates to:
  /// **'Title'**
  String get roomMediaTitle;

  /// No description provided for @roomCatalog.
  ///
  /// In en, this message translates to:
  /// **'Anime, movies and news'**
  String get roomCatalog;

  /// No description provided for @roomManage.
  ///
  /// In en, this message translates to:
  /// **'Manage member'**
  String get roomManage;

  /// No description provided for @roomUnavailable.
  ///
  /// In en, this message translates to:
  /// **'This chat is no longer available.'**
  String get roomUnavailable;

  /// No description provided for @roomLimit.
  ///
  /// In en, this message translates to:
  /// **'Unpin another message first.'**
  String get roomLimit;

  /// No description provided for @roomMore.
  ///
  /// In en, this message translates to:
  /// **'Load older messages'**
  String get roomMore;

  /// No description provided for @roomFavAdd.
  ///
  /// In en, this message translates to:
  /// **'Add to favorites'**
  String get roomFavAdd;

  /// No description provided for @roomFavRemove.
  ///
  /// In en, this message translates to:
  /// **'Remove from favorites'**
  String get roomFavRemove;

  /// No description provided for @roomReviewFile.
  ///
  /// In en, this message translates to:
  /// **'Send this file?'**
  String get roomReviewFile;

  /// No description provided for @roomRetryAttachment.
  ///
  /// In en, this message translates to:
  /// **'Retry attachment'**
  String get roomRetryAttachment;

  /// No description provided for @roomMissingReply.
  ///
  /// In en, this message translates to:
  /// **'Original message unavailable'**
  String get roomMissingReply;

  /// No description provided for @roomNoPreview.
  ///
  /// In en, this message translates to:
  /// **'Preview unavailable'**
  String get roomNoPreview;

  /// No description provided for @nstoreStorage.
  ///
  /// In en, this message translates to:
  /// **'Storage'**
  String get nstoreStorage;

  /// No description provided for @nstoreChatStorage.
  ///
  /// In en, this message translates to:
  /// **'Chat storage'**
  String get nstoreChatStorage;

  /// No description provided for @nstoreData.
  ///
  /// In en, this message translates to:
  /// **'Data usage'**
  String get nstoreData;

  /// No description provided for @nstoreAccount.
  ///
  /// In en, this message translates to:
  /// **'Sign in to view usage for this account.'**
  String get nstoreAccount;

  /// No description provided for @nstoreAuto.
  ///
  /// In en, this message translates to:
  /// **'Automatic downloads'**
  String get nstoreAuto;

  /// No description provided for @nstoreWifi.
  ///
  /// In en, this message translates to:
  /// **'Wi-Fi'**
  String get nstoreWifi;

  /// No description provided for @nstoreMobile.
  ///
  /// In en, this message translates to:
  /// **'Mobile data'**
  String get nstoreMobile;

  /// No description provided for @nstoreRoaming.
  ///
  /// In en, this message translates to:
  /// **'Roaming'**
  String get nstoreRoaming;

  /// No description provided for @nstoreFileLimit.
  ///
  /// In en, this message translates to:
  /// **'Auto-download limit per file'**
  String get nstoreFileLimit;

  /// No description provided for @nstoreNoLimit.
  ///
  /// In en, this message translates to:
  /// **'No extra limit'**
  String get nstoreNoLimit;

  /// No description provided for @nstoreInherit.
  ///
  /// In en, this message translates to:
  /// **'Use account preferences'**
  String get nstoreInherit;

  /// No description provided for @nstoreAutoNote.
  ///
  /// In en, this message translates to:
  /// **'Manual downloads still work. On networks where roaming can’t be identified, both mobile data and roaming must be on. Unknown connections never auto-download.'**
  String get nstoreAutoNote;

  /// No description provided for @nstoreRetention.
  ///
  /// In en, this message translates to:
  /// **'Keep cached media'**
  String get nstoreRetention;

  /// No description provided for @nstoreForever.
  ///
  /// In en, this message translates to:
  /// **'Until space is needed'**
  String get nstoreForever;

  /// No description provided for @nstoreThreeDays.
  ///
  /// In en, this message translates to:
  /// **'3 days'**
  String get nstoreThreeDays;

  /// No description provided for @nstoreWeek.
  ///
  /// In en, this message translates to:
  /// **'7 days'**
  String get nstoreWeek;

  /// No description provided for @nstoreMonth.
  ///
  /// In en, this message translates to:
  /// **'30 days'**
  String get nstoreMonth;

  /// No description provided for @nstoreQuarter.
  ///
  /// In en, this message translates to:
  /// **'90 days'**
  String get nstoreQuarter;

  /// No description provided for @nstoreReset.
  ///
  /// In en, this message translates to:
  /// **'Reset statistics'**
  String get nstoreReset;

  /// No description provided for @nstoreResetBody.
  ///
  /// In en, this message translates to:
  /// **'Remove all network statistics for this account on this device? This won’t change downloads or messages.'**
  String get nstoreResetBody;

  /// No description provided for @nstoreResetDone.
  ///
  /// In en, this message translates to:
  /// **'Network statistics reset'**
  String get nstoreResetDone;

  /// No description provided for @nstoreAdaptive.
  ///
  /// In en, this message translates to:
  /// **'Automatic'**
  String get nstoreAdaptive;

  /// No description provided for @nstoreLow.
  ///
  /// In en, this message translates to:
  /// **'Low'**
  String get nstoreLow;

  /// No description provided for @nstoreHigh.
  ///
  /// In en, this message translates to:
  /// **'High'**
  String get nstoreHigh;

  /// No description provided for @nstoreSavings.
  ///
  /// In en, this message translates to:
  /// **'Data saving'**
  String get nstoreSavings;

  /// No description provided for @nstoreSaver.
  ///
  /// In en, this message translates to:
  /// **'Data saver'**
  String get nstoreSaver;

  /// No description provided for @nstoreLowBandwidth.
  ///
  /// In en, this message translates to:
  /// **'Low bandwidth mode'**
  String get nstoreLowBandwidth;

  /// No description provided for @nstoreReduceCalls.
  ///
  /// In en, this message translates to:
  /// **'Use less data for calls'**
  String get nstoreReduceCalls;

  /// No description provided for @nstoreStopDownloads.
  ///
  /// In en, this message translates to:
  /// **'Pause downloads in background'**
  String get nstoreStopDownloads;

  /// No description provided for @nstoreBackgroundSync.
  ///
  /// In en, this message translates to:
  /// **'Sync chats in background'**
  String get nstoreBackgroundSync;

  /// No description provided for @nstoreSaverNote.
  ///
  /// In en, this message translates to:
  /// **'Data saver limits automatic downloads to Wi-Fi. Low bandwidth mode loads only previews automatically. Both reduce thumbnail quality and pause background downloads and live chat sync, not calls.'**
  String get nstoreSaverNote;

  /// No description provided for @nstoreMedia.
  ///
  /// In en, this message translates to:
  /// **'Media transfers'**
  String get nstoreMedia;

  /// No description provided for @nstoreCompress.
  ///
  /// In en, this message translates to:
  /// **'Compress images automatically'**
  String get nstoreCompress;

  /// No description provided for @nstoreVideoQuality.
  ///
  /// In en, this message translates to:
  /// **'Video upload quality'**
  String get nstoreVideoQuality;

  /// No description provided for @nstoreThumbQuality.
  ///
  /// In en, this message translates to:
  /// **'Thumbnail quality'**
  String get nstoreThumbQuality;

  /// No description provided for @nstoreDisableDecorations.
  ///
  /// In en, this message translates to:
  /// **'Disable animated decorations'**
  String get nstoreDisableDecorations;

  /// No description provided for @nstoreAutoPlay.
  ///
  /// In en, this message translates to:
  /// **'Play GIFs automatically'**
  String get nstoreAutoPlay;

  /// No description provided for @nstoreAutoVoice.
  ///
  /// In en, this message translates to:
  /// **'Play next voice note'**
  String get nstoreAutoVoice;

  /// No description provided for @nstoreAllTime.
  ///
  /// In en, this message translates to:
  /// **'Since reset'**
  String get nstoreAllTime;

  /// No description provided for @nstoreToday.
  ///
  /// In en, this message translates to:
  /// **'Today'**
  String get nstoreToday;

  /// No description provided for @nstoreTotalData.
  ///
  /// In en, this message translates to:
  /// **'Measured data on this device'**
  String get nstoreTotalData;

  /// No description provided for @nstoreUpload.
  ///
  /// In en, this message translates to:
  /// **'Upload'**
  String get nstoreUpload;

  /// No description provided for @nstoreDownload.
  ///
  /// In en, this message translates to:
  /// **'Download'**
  String get nstoreDownload;

  /// No description provided for @nstoreNetwork.
  ///
  /// In en, this message translates to:
  /// **'By connection'**
  String get nstoreNetwork;

  /// No description provided for @nstoreOther.
  ///
  /// In en, this message translates to:
  /// **'Other or unknown'**
  String get nstoreOther;

  /// No description provided for @nstoreByUse.
  ///
  /// In en, this message translates to:
  /// **'By activity'**
  String get nstoreByUse;

  /// No description provided for @nstoreMessages.
  ///
  /// In en, this message translates to:
  /// **'Chat and signaling'**
  String get nstoreMessages;

  /// No description provided for @nstoreStreaming.
  ///
  /// In en, this message translates to:
  /// **'Media for immediate playback'**
  String get nstoreStreaming;

  /// No description provided for @nstoreVoiceCalls.
  ///
  /// In en, this message translates to:
  /// **'Voice calls'**
  String get nstoreVoiceCalls;

  /// No description provided for @nstoreVideoCalls.
  ///
  /// In en, this message translates to:
  /// **'Video calls'**
  String get nstoreVideoCalls;

  /// No description provided for @nstoreBackground.
  ///
  /// In en, this message translates to:
  /// **'Of which, in background'**
  String get nstoreBackground;

  /// No description provided for @nstoreScope.
  ///
  /// In en, this message translates to:
  /// **'Counts completed NChat database payloads, live updates, tracked media and available call counters for this account. Connections reflect the active network at measurement time. Playback counts fetched bytes, not cached replays. Direct external streams, unmetered services, network overhead and some failed transfers aren’t included. Carrier totals may differ.'**
  String get nstoreScope;

  /// No description provided for @nstoreImages.
  ///
  /// In en, this message translates to:
  /// **'Images'**
  String get nstoreImages;

  /// No description provided for @nstoreVideos.
  ///
  /// In en, this message translates to:
  /// **'Videos'**
  String get nstoreVideos;

  /// No description provided for @nstoreAudio.
  ///
  /// In en, this message translates to:
  /// **'Audio'**
  String get nstoreAudio;

  /// No description provided for @nstoreVoice.
  ///
  /// In en, this message translates to:
  /// **'Voice notes'**
  String get nstoreVoice;

  /// No description provided for @nstoreDocuments.
  ///
  /// In en, this message translates to:
  /// **'Documents'**
  String get nstoreDocuments;

  /// No description provided for @nstoreStickers.
  ///
  /// In en, this message translates to:
  /// **'Stickers and GIFs'**
  String get nstoreStickers;

  /// No description provided for @nstoreThumbnails.
  ///
  /// In en, this message translates to:
  /// **'Thumbnails'**
  String get nstoreThumbnails;

  /// No description provided for @nstoreTemp.
  ///
  /// In en, this message translates to:
  /// **'Temporary files'**
  String get nstoreTemp;

  /// No description provided for @nstoreWallpapers.
  ///
  /// In en, this message translates to:
  /// **'Wallpapers'**
  String get nstoreWallpapers;

  /// No description provided for @nstoreDatabase.
  ///
  /// In en, this message translates to:
  /// **'Local database'**
  String get nstoreDatabase;

  /// No description provided for @nstoreConfirm.
  ///
  /// In en, this message translates to:
  /// **'Free up {size}?'**
  String nstoreConfirm(String size);

  /// No description provided for @nstoreClearAccount.
  ///
  /// In en, this message translates to:
  /// **'Remove only the selected downloaded copies for this account on this device. Messages, drafts, uploads, originals and other accounts are kept.'**
  String get nstoreClearAccount;

  /// No description provided for @nstoreClearRoom.
  ///
  /// In en, this message translates to:
  /// **'Remove only the selected downloaded copies in this chat on this device. Chat history, drafts, uploads and originals are kept.'**
  String get nstoreClearRoom;

  /// No description provided for @nstoreClear.
  ///
  /// In en, this message translates to:
  /// **'Clear cache'**
  String get nstoreClear;

  /// No description provided for @nstoreSkipped.
  ///
  /// In en, this message translates to:
  /// **'No files removed. Active or changed files were skipped.'**
  String get nstoreSkipped;

  /// No description provided for @nstoreFreed.
  ///
  /// In en, this message translates to:
  /// **'Freed {size}'**
  String nstoreFreed(String size);

  /// No description provided for @nstoreRefresh.
  ///
  /// In en, this message translates to:
  /// **'Refresh usage'**
  String get nstoreRefresh;

  /// No description provided for @nstoreTotalStorage.
  ///
  /// In en, this message translates to:
  /// **'NChat on this device'**
  String get nstoreTotalStorage;

  /// No description provided for @nstoreFree.
  ///
  /// In en, this message translates to:
  /// **'{size} available on device'**
  String nstoreFree(String size);

  /// No description provided for @nstoreReclaim.
  ///
  /// In en, this message translates to:
  /// **'{size} can be cleared'**
  String nstoreReclaim(String size);

  /// No description provided for @nstoreLocal.
  ///
  /// In en, this message translates to:
  /// **'Downloaded copies · Cache'**
  String get nstoreLocal;

  /// No description provided for @nstoreClearSelected.
  ///
  /// In en, this message translates to:
  /// **'Clear selected'**
  String get nstoreClearSelected;

  /// No description provided for @nstoreClearAll.
  ///
  /// In en, this message translates to:
  /// **'Clear all cache'**
  String get nstoreClearAll;

  /// No description provided for @nstoreKeep.
  ///
  /// In en, this message translates to:
  /// **'Only downloaded copies are cleared. Active transfers and unsent media are kept. Removed copies need a connection to download again.'**
  String get nstoreKeep;

  /// No description provided for @nstoreProtected.
  ///
  /// In en, this message translates to:
  /// **'Kept on this device'**
  String get nstoreProtected;

  /// No description provided for @nstoreDecorations.
  ///
  /// In en, this message translates to:
  /// **'Profile decorations'**
  String get nstoreDecorations;

  /// No description provided for @nstoreShared.
  ///
  /// In en, this message translates to:
  /// **'Shared cache'**
  String get nstoreShared;

  /// No description provided for @nstoreStorageScope.
  ///
  /// In en, this message translates to:
  /// **'Totals include managed files and estimated chat database payloads for this account. Shared Nova decoration, sticker and image caches can’t be attributed to one chat or account and are excluded.'**
  String get nstoreStorageScope;

  /// No description provided for @nstoreManage.
  ///
  /// In en, this message translates to:
  /// **'Manage storage'**
  String get nstoreManage;

  /// No description provided for @nstoreCleanup.
  ///
  /// In en, this message translates to:
  /// **'Cache preferences'**
  String get nstoreCleanup;

  /// No description provided for @nstoreAutoCleanup.
  ///
  /// In en, this message translates to:
  /// **'Automatic cache cleanup'**
  String get nstoreAutoCleanup;

  /// No description provided for @nstoreLimit.
  ///
  /// In en, this message translates to:
  /// **'Cache size limit'**
  String get nstoreLimit;

  /// No description provided for @nstoreCleanupNote.
  ///
  /// In en, this message translates to:
  /// **'When enabled, NChat removes expired downloads and day-old partial files, then the oldest copies over the account limit. Runs when the app opens and after downloads.'**
  String get nstoreCleanupNote;

  /// No description provided for @nstoreRooms.
  ///
  /// In en, this message translates to:
  /// **'By conversation'**
  String get nstoreRooms;

  /// No description provided for @nstoreLargest.
  ///
  /// In en, this message translates to:
  /// **'Largest files'**
  String get nstoreLargest;

  /// No description provided for @nstoreRecent.
  ///
  /// In en, this message translates to:
  /// **'Recently downloaded'**
  String get nstoreRecent;

  /// No description provided for @nstoreDuplicates.
  ///
  /// In en, this message translates to:
  /// **'Duplicate media'**
  String get nstoreDuplicates;

  /// No description provided for @nstoreTransfers.
  ///
  /// In en, this message translates to:
  /// **'Download manager'**
  String get nstoreTransfers;

  /// No description provided for @nstoreHistory.
  ///
  /// In en, this message translates to:
  /// **'Storage history'**
  String get nstoreHistory;

  /// No description provided for @nstoreEmpty.
  ///
  /// In en, this message translates to:
  /// **'No downloaded files here yet.'**
  String get nstoreEmpty;

  /// No description provided for @nstoreConversation.
  ///
  /// In en, this message translates to:
  /// **'Conversation {number}'**
  String nstoreConversation(int number);

  /// No description provided for @nstoreHistoryNote.
  ///
  /// In en, this message translates to:
  /// **'Last measurement each day you checked storage, for up to 30 days.'**
  String get nstoreHistoryNote;

  /// No description provided for @nstoreNoTransfers.
  ///
  /// In en, this message translates to:
  /// **'No active, paused or failed downloads.'**
  String get nstoreNoTransfers;

  /// No description provided for @nstorePause.
  ///
  /// In en, this message translates to:
  /// **'Pause'**
  String get nstorePause;

  /// No description provided for @nstorePaused.
  ///
  /// In en, this message translates to:
  /// **'Paused'**
  String get nstorePaused;

  /// No description provided for @nstoreResume.
  ///
  /// In en, this message translates to:
  /// **'Resume'**
  String get nstoreResume;

  /// No description provided for @nstoreDuplicateNote.
  ///
  /// In en, this message translates to:
  /// **'Only extra copies with identical contents are shown. The newest copy is kept.'**
  String get nstoreDuplicateNote;

  /// No description provided for @nstoreNoDuplicates.
  ///
  /// In en, this message translates to:
  /// **'No duplicate files found.'**
  String get nstoreNoDuplicates;

  /// No description provided for @nstoreClearCopies.
  ///
  /// In en, this message translates to:
  /// **'Clear extra copies'**
  String get nstoreClearCopies;

  /// No description provided for @notificationProcessing.
  ///
  /// In en, this message translates to:
  /// **'Processing…'**
  String get notificationProcessing;

  /// No description provided for @navMusic.
  ///
  /// In en, this message translates to:
  /// **'Music'**
  String get navMusic;

  /// No description provided for @musicSearch.
  ///
  /// In en, this message translates to:
  /// **'Find a track or artist'**
  String get musicSearch;

  /// No description provided for @musicTrend.
  ///
  /// In en, this message translates to:
  /// **'Trending'**
  String get musicTrend;

  /// No description provided for @musicPlaylists.
  ///
  /// In en, this message translates to:
  /// **'Playlists'**
  String get musicPlaylists;

  /// No description provided for @musicQueue.
  ///
  /// In en, this message translates to:
  /// **'Queue'**
  String get musicQueue;

  /// No description provided for @musicNow.
  ///
  /// In en, this message translates to:
  /// **'Now playing'**
  String get musicNow;

  /// No description provided for @musicWatchYouTube.
  ///
  /// In en, this message translates to:
  /// **'Watch on YouTube'**
  String get musicWatchYouTube;

  /// No description provided for @musicSleepTimer.
  ///
  /// In en, this message translates to:
  /// **'Sleep timer'**
  String get musicSleepTimer;

  /// No description provided for @musicLyrics.
  ///
  /// In en, this message translates to:
  /// **'Lyrics'**
  String get musicLyrics;

  /// No description provided for @musicUpNext.
  ///
  /// In en, this message translates to:
  /// **'Up Next'**
  String get musicUpNext;

  /// No description provided for @musicNoLyrics.
  ///
  /// In en, this message translates to:
  /// **'No lyrics available for this track.'**
  String get musicNoLyrics;

  /// No description provided for @musicInstrumental.
  ///
  /// In en, this message translates to:
  /// **'Instrumental track'**
  String get musicInstrumental;

  /// No description provided for @musicLyricsEarlier.
  ///
  /// In en, this message translates to:
  /// **'Show lyrics 250 ms earlier'**
  String get musicLyricsEarlier;

  /// No description provided for @musicLyricsLater.
  ///
  /// In en, this message translates to:
  /// **'Show lyrics 250 ms later'**
  String get musicLyricsLater;

  /// No description provided for @musicNoRelated.
  ///
  /// In en, this message translates to:
  /// **'No related tracks found.'**
  String get musicNoRelated;

  /// No description provided for @musicAutoplay.
  ///
  /// In en, this message translates to:
  /// **'Autoplay'**
  String get musicAutoplay;

  /// No description provided for @musicAutoplayOff.
  ///
  /// In en, this message translates to:
  /// **'Autoplay off'**
  String get musicAutoplayOff;

  /// No description provided for @musicRadio.
  ///
  /// In en, this message translates to:
  /// **'Radio'**
  String get musicRadio;

  /// No description provided for @musicShuffle.
  ///
  /// In en, this message translates to:
  /// **'Shuffle'**
  String get musicShuffle;

  /// No description provided for @musicOff.
  ///
  /// In en, this message translates to:
  /// **'Repeat off'**
  String get musicOff;

  /// No description provided for @musicOne.
  ///
  /// In en, this message translates to:
  /// **'Repeat track'**
  String get musicOne;

  /// No description provided for @musicAll.
  ///
  /// In en, this message translates to:
  /// **'Repeat queue'**
  String get musicAll;

  /// No description provided for @musicPrevious.
  ///
  /// In en, this message translates to:
  /// **'Previous track'**
  String get musicPrevious;

  /// No description provided for @musicNext.
  ///
  /// In en, this message translates to:
  /// **'Next track'**
  String get musicNext;

  /// No description provided for @musicPlay.
  ///
  /// In en, this message translates to:
  /// **'Play'**
  String get musicPlay;

  /// No description provided for @musicStop.
  ///
  /// In en, this message translates to:
  /// **'Stop playback'**
  String get musicStop;

  /// No description provided for @musicSource.
  ///
  /// In en, this message translates to:
  /// **'Open on YouTube'**
  String get musicSource;

  /// No description provided for @musicAdd.
  ///
  /// In en, this message translates to:
  /// **'Add to playlist'**
  String get musicAdd;

  /// No description provided for @musicUnsave.
  ///
  /// In en, this message translates to:
  /// **'Remove from playlist'**
  String get musicUnsave;

  /// No description provided for @musicNew.
  ///
  /// In en, this message translates to:
  /// **'New playlist'**
  String get musicNew;

  /// No description provided for @musicName.
  ///
  /// In en, this message translates to:
  /// **'Playlist name'**
  String get musicName;

  /// No description provided for @musicEnqueue.
  ///
  /// In en, this message translates to:
  /// **'Add to queue'**
  String get musicEnqueue;

  /// No description provided for @musicRemove.
  ///
  /// In en, this message translates to:
  /// **'Remove from queue'**
  String get musicRemove;

  /// No description provided for @musicEmpty.
  ///
  /// In en, this message translates to:
  /// **'No public tracks found. Try another title or artist.'**
  String get musicEmpty;

  /// No description provided for @musicLibraryEmpty.
  ///
  /// In en, this message translates to:
  /// **'Play a track or save it with the heart button.'**
  String get musicLibraryEmpty;

  /// No description provided for @musicPlaylistEmpty.
  ///
  /// In en, this message translates to:
  /// **'Open the menu on a track to create a playlist.'**
  String get musicPlaylistEmpty;

  /// No description provided for @musicUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Can’t play this track in Nova.'**
  String get musicUnavailable;

  /// No description provided for @musicSaveError.
  ///
  /// In en, this message translates to:
  /// **'Changes could not be saved on this device.'**
  String get musicSaveError;

  /// No description provided for @musicCredit.
  ///
  /// In en, this message translates to:
  /// **'Music from YouTube · Curated by Nova'**
  String get musicCredit;

  /// No description provided for @musicUnfavorite.
  ///
  /// In en, this message translates to:
  /// **'Remove from favorites'**
  String get musicUnfavorite;

  /// No description provided for @musicFavorite.
  ///
  /// In en, this message translates to:
  /// **'Add to favorites'**
  String get musicFavorite;

  /// No description provided for @musicLinkError.
  ///
  /// In en, this message translates to:
  /// **'Could not open the track link.'**
  String get musicLinkError;

  /// No description provided for @musicListError.
  ///
  /// In en, this message translates to:
  /// **'Could not load music. Check your connection and try again.'**
  String get musicListError;

  /// No description provided for @musicApiSetup.
  ///
  /// In en, this message translates to:
  /// **'YouTube is not available with this app configuration.'**
  String get musicApiSetup;

  /// No description provided for @musicApiQuota.
  ///
  /// In en, this message translates to:
  /// **'YouTube has reached its request limit. Try again later.'**
  String get musicApiQuota;

  /// No description provided for @musicApiTimeout.
  ///
  /// In en, this message translates to:
  /// **'YouTube took too long to respond. Try again.'**
  String get musicApiTimeout;

  /// No description provided for @musicApiUnavailable.
  ///
  /// In en, this message translates to:
  /// **'This item is no longer available on YouTube.'**
  String get musicApiUnavailable;

  /// No description provided for @musicDuplicateName.
  ///
  /// In en, this message translates to:
  /// **'A playlist with that name already exists.'**
  String get musicDuplicateName;

  /// No description provided for @musicPlaylistDelete.
  ///
  /// In en, this message translates to:
  /// **'Delete this playlist?'**
  String get musicPlaylistDelete;

  /// No description provided for @musicPlaylistRename.
  ///
  /// In en, this message translates to:
  /// **'Rename playlist'**
  String get musicPlaylistRename;

  /// No description provided for @musicExplore.
  ///
  /// In en, this message translates to:
  /// **'Explore'**
  String get musicExplore;

  /// No description provided for @musicArtists.
  ///
  /// In en, this message translates to:
  /// **'Artists'**
  String get musicArtists;

  /// No description provided for @musicAlbums.
  ///
  /// In en, this message translates to:
  /// **'Albums'**
  String get musicAlbums;

  /// No description provided for @musicSongs.
  ///
  /// In en, this message translates to:
  /// **'Songs'**
  String get musicSongs;

  /// No description provided for @musicVideos.
  ///
  /// In en, this message translates to:
  /// **'Videos'**
  String get musicVideos;

  /// No description provided for @musicFilterAll.
  ///
  /// In en, this message translates to:
  /// **'All'**
  String get musicFilterAll;

  /// No description provided for @musicQuickPicks.
  ///
  /// In en, this message translates to:
  /// **'Quick picks'**
  String get musicQuickPicks;

  /// No description provided for @musicPlayAll.
  ///
  /// In en, this message translates to:
  /// **'Play all'**
  String get musicPlayAll;

  /// No description provided for @musicTrackMenu.
  ///
  /// In en, this message translates to:
  /// **'Track options'**
  String get musicTrackMenu;

  /// No description provided for @musicClearHistory.
  ///
  /// In en, this message translates to:
  /// **'Clear history'**
  String get musicClearHistory;

  /// No description provided for @musicUploads.
  ///
  /// In en, this message translates to:
  /// **'Tracks'**
  String get musicUploads;

  /// No description provided for @musicCollections.
  ///
  /// In en, this message translates to:
  /// **'Albums & playlists'**
  String get musicCollections;

  /// No description provided for @musicMoreFrom.
  ///
  /// In en, this message translates to:
  /// **'More from {artist}'**
  String musicMoreFrom(String artist);

  /// No description provided for @musicJapan.
  ///
  /// In en, this message translates to:
  /// **'Japan'**
  String get musicJapan;

  /// No description provided for @musicNextInQueue.
  ///
  /// In en, this message translates to:
  /// **'Play next'**
  String get musicNextInQueue;

  /// No description provided for @musicArtistPage.
  ///
  /// In en, this message translates to:
  /// **'Go to artist'**
  String get musicArtistPage;

  /// No description provided for @musicAlbumPage.
  ///
  /// In en, this message translates to:
  /// **'Go to album'**
  String get musicAlbumPage;

  /// No description provided for @navHome.
  ///
  /// In en, this message translates to:
  /// **'Home'**
  String get navHome;

  /// No description provided for @navDiscover.
  ///
  /// In en, this message translates to:
  /// **'Discover'**
  String get navDiscover;

  /// No description provided for @navSearch.
  ///
  /// In en, this message translates to:
  /// **'Search'**
  String get navSearch;

  /// No description provided for @navUpdates.
  ///
  /// In en, this message translates to:
  /// **'Anime Updates'**
  String get navUpdates;

  /// No description provided for @navCategories.
  ///
  /// In en, this message translates to:
  /// **'Categories'**
  String get navCategories;

  /// No description provided for @navLibrary.
  ///
  /// In en, this message translates to:
  /// **'Library'**
  String get navLibrary;

  /// No description provided for @navMore.
  ///
  /// In en, this message translates to:
  /// **'More'**
  String get navMore;

  /// No description provided for @libContinueWatching.
  ///
  /// In en, this message translates to:
  /// **'Continue Watching'**
  String get libContinueWatching;

  /// No description provided for @libMostWatched.
  ///
  /// In en, this message translates to:
  /// **'Most Watched'**
  String get libMostWatched;

  /// No description provided for @libDownloads.
  ///
  /// In en, this message translates to:
  /// **'Downloaded Anime'**
  String get libDownloads;

  /// No description provided for @libHistory.
  ///
  /// In en, this message translates to:
  /// **'Watch History'**
  String get libHistory;

  /// No description provided for @libWatchlist.
  ///
  /// In en, this message translates to:
  /// **'Watchlist'**
  String get libWatchlist;

  /// No description provided for @libManage.
  ///
  /// In en, this message translates to:
  /// **'Manage'**
  String get libManage;

  /// No description provided for @libEmpty.
  ///
  /// In en, this message translates to:
  /// **'Your library is still empty. Start watching something!'**
  String get libEmpty;

  /// No description provided for @apLiquidNavbar.
  ///
  /// In en, this message translates to:
  /// **'Floating navigation'**
  String get apLiquidNavbar;

  /// No description provided for @apLiquidNavbarDesc.
  ///
  /// In en, this message translates to:
  /// **'Compact bar with a sliding tab indicator'**
  String get apLiquidNavbarDesc;

  /// No description provided for @settingsTitle.
  ///
  /// In en, this message translates to:
  /// **'Settings'**
  String get settingsTitle;

  /// No description provided for @novaSettingsAccount.
  ///
  /// In en, this message translates to:
  /// **'Account & Profile'**
  String get novaSettingsAccount;

  /// No description provided for @novaSettingsAppearance.
  ///
  /// In en, this message translates to:
  /// **'Appearance & Theme'**
  String get novaSettingsAppearance;

  /// No description provided for @novaSettingsAppearanceDetail.
  ///
  /// In en, this message translates to:
  /// **'Theme, colors and font'**
  String get novaSettingsAppearanceDetail;

  /// No description provided for @novaSettingsPersonalization.
  ///
  /// In en, this message translates to:
  /// **'Personalization'**
  String get novaSettingsPersonalization;

  /// No description provided for @novaSettingsPersonalizationDetail.
  ///
  /// In en, this message translates to:
  /// **'Layout, titles and content filters'**
  String get novaSettingsPersonalizationDetail;

  /// No description provided for @novaSettingsMusic.
  ///
  /// In en, this message translates to:
  /// **'Music & Playback'**
  String get novaSettingsMusic;

  /// No description provided for @novaSettingsMusicDetail.
  ///
  /// In en, this message translates to:
  /// **'Player style, lyrics and autoplay'**
  String get novaSettingsMusicDetail;

  /// No description provided for @novaSettingsVideo.
  ///
  /// In en, this message translates to:
  /// **'Video Player'**
  String get novaSettingsVideo;

  /// No description provided for @novaSettingsChat.
  ///
  /// In en, this message translates to:
  /// **'Chat & Messaging'**
  String get novaSettingsChat;

  /// No description provided for @novaSettingsChatPreferences.
  ///
  /// In en, this message translates to:
  /// **'Chat settings'**
  String get novaSettingsChatPreferences;

  /// No description provided for @novaSettingsChatDetail.
  ///
  /// In en, this message translates to:
  /// **'Folders, archived chats and emoji'**
  String get novaSettingsChatDetail;

  /// No description provided for @novaSettingsStorage.
  ///
  /// In en, this message translates to:
  /// **'Download & Storage'**
  String get novaSettingsStorage;

  /// No description provided for @novaSettingsStorageDetail.
  ///
  /// In en, this message translates to:
  /// **'Download folder, providers and cache'**
  String get novaSettingsStorageDetail;

  /// No description provided for @novaSettingsPrivacy.
  ///
  /// In en, this message translates to:
  /// **'Privacy & Security'**
  String get novaSettingsPrivacy;

  /// No description provided for @novaSettingsSecurityDetail.
  ///
  /// In en, this message translates to:
  /// **'Password, online status and read receipts'**
  String get novaSettingsSecurityDetail;

  /// No description provided for @novaSettingsAccessibilityDetail.
  ///
  /// In en, this message translates to:
  /// **'Text size, motion and touch feedback'**
  String get novaSettingsAccessibilityDetail;

  /// No description provided for @novaSettingsSubscription.
  ///
  /// In en, this message translates to:
  /// **'Subscription'**
  String get novaSettingsSubscription;

  /// No description provided for @novaSettingsSubscriptionDetail.
  ///
  /// In en, this message translates to:
  /// **'Plans and transaction history'**
  String get novaSettingsSubscriptionDetail;

  /// No description provided for @novaSettingsHelpDetail.
  ///
  /// In en, this message translates to:
  /// **'Contact us, report a problem or view logs'**
  String get novaSettingsHelpDetail;

  /// No description provided for @novaSettingsAbout.
  ///
  /// In en, this message translates to:
  /// **'About Nova'**
  String get novaSettingsAbout;

  /// No description provided for @novaSettingsPreferences.
  ///
  /// In en, this message translates to:
  /// **'Preferences'**
  String get novaSettingsPreferences;

  /// No description provided for @novaSettingsMedia.
  ///
  /// In en, this message translates to:
  /// **'Media'**
  String get novaSettingsMedia;

  /// No description provided for @novaSettingsDevice.
  ///
  /// In en, this message translates to:
  /// **'App & Support'**
  String get novaSettingsDevice;

  /// No description provided for @novaSettingsHaptics.
  ///
  /// In en, this message translates to:
  /// **'Haptic feedback'**
  String get novaSettingsHaptics;

  /// No description provided for @novaSettingsHapticsDetail.
  ///
  /// In en, this message translates to:
  /// **'Feel a vibration when switching tabs or receiving alerts'**
  String get novaSettingsHapticsDetail;

  /// No description provided for @novaSettingsDaily.
  ///
  /// In en, this message translates to:
  /// **'Daily'**
  String get novaSettingsDaily;

  /// No description provided for @novaSettingsWeekly.
  ///
  /// In en, this message translates to:
  /// **'Weekly'**
  String get novaSettingsWeekly;

  /// No description provided for @novaSettingsResetAppearanceBody.
  ///
  /// In en, this message translates to:
  /// **'This also resets layout, text size and motion preferences.'**
  String get novaSettingsResetAppearanceBody;

  /// No description provided for @novaSettingsDeveloper.
  ///
  /// In en, this message translates to:
  /// **'Founder, lead developer and UI/UX designer'**
  String get novaSettingsDeveloper;

  /// No description provided for @novaSettingsCacheCleared.
  ///
  /// In en, this message translates to:
  /// **'Image and temporary caches cleared'**
  String get novaSettingsCacheCleared;

  /// No description provided for @novaSettingsLandscape.
  ///
  /// In en, this message translates to:
  /// **'Landscape'**
  String get novaSettingsLandscape;

  /// No description provided for @novaSettingsPortrait.
  ///
  /// In en, this message translates to:
  /// **'Portrait'**
  String get novaSettingsPortrait;

  /// No description provided for @novaSettingsStandard.
  ///
  /// In en, this message translates to:
  /// **'Standard'**
  String get novaSettingsStandard;

  /// No description provided for @novaSettingsWavy.
  ///
  /// In en, this message translates to:
  /// **'Wavy'**
  String get novaSettingsWavy;

  /// No description provided for @novaSettingsThick.
  ///
  /// In en, this message translates to:
  /// **'Thick'**
  String get novaSettingsThick;

  /// No description provided for @novaSettingsCircular.
  ///
  /// In en, this message translates to:
  /// **'Circular'**
  String get novaSettingsCircular;

  /// No description provided for @novaSettingsSimple.
  ///
  /// In en, this message translates to:
  /// **'Simple'**
  String get novaSettingsSimple;

  /// No description provided for @settingsAccount.
  ///
  /// In en, this message translates to:
  /// **'Account'**
  String get settingsAccount;

  /// No description provided for @settingsAccountDesc.
  ///
  /// In en, this message translates to:
  /// **'Personal stuff'**
  String get settingsAccountDesc;

  /// No description provided for @settingsUi.
  ///
  /// In en, this message translates to:
  /// **'UI'**
  String get settingsUi;

  /// No description provided for @settingsUiDesc.
  ///
  /// In en, this message translates to:
  /// **'Colors n Visuals'**
  String get settingsUiDesc;

  /// No description provided for @settingsPlayer.
  ///
  /// In en, this message translates to:
  /// **'Player'**
  String get settingsPlayer;

  /// No description provided for @settingsPlayerDesc.
  ///
  /// In en, this message translates to:
  /// **'Tailor your playback'**
  String get settingsPlayerDesc;

  /// No description provided for @settingsGeneral.
  ///
  /// In en, this message translates to:
  /// **'General'**
  String get settingsGeneral;

  /// No description provided for @settingsGeneralDesc.
  ///
  /// In en, this message translates to:
  /// **'Basic tweaks'**
  String get settingsGeneralDesc;

  /// No description provided for @settingsAppInfo.
  ///
  /// In en, this message translates to:
  /// **'App Info'**
  String get settingsAppInfo;

  /// No description provided for @settingsAppInfoDesc.
  ///
  /// In en, this message translates to:
  /// **'The App stuff'**
  String get settingsAppInfoDesc;

  /// No description provided for @settingsAppearance.
  ///
  /// In en, this message translates to:
  /// **'Appearance'**
  String get settingsAppearance;

  /// No description provided for @settingsAppearanceDesc.
  ///
  /// In en, this message translates to:
  /// **'Accent, font, text size & layout'**
  String get settingsAppearanceDesc;

  /// No description provided for @settingsPlayback.
  ///
  /// In en, this message translates to:
  /// **'Playback'**
  String get settingsPlayback;

  /// No description provided for @settingsPlaybackDesc.
  ///
  /// In en, this message translates to:
  /// **'Quality, buffer, auto-play & orientation'**
  String get settingsPlaybackDesc;

  /// No description provided for @settingsContent.
  ///
  /// In en, this message translates to:
  /// **'Content & Language'**
  String get settingsContent;

  /// No description provided for @settingsContentDesc.
  ///
  /// In en, this message translates to:
  /// **'Language, adult content & genre filter'**
  String get settingsContentDesc;

  /// No description provided for @settingsNotifications.
  ///
  /// In en, this message translates to:
  /// **'Notifications'**
  String get settingsNotifications;

  /// No description provided for @settingsNotificationsDesc.
  ///
  /// In en, this message translates to:
  /// **'Episodes, news & updates'**
  String get settingsNotificationsDesc;

  /// No description provided for @settingsStorage.
  ///
  /// In en, this message translates to:
  /// **'Storage & Cache'**
  String get settingsStorage;

  /// No description provided for @settingsStorageDesc.
  ///
  /// In en, this message translates to:
  /// **'Cache size & clear data'**
  String get settingsStorageDesc;

  /// No description provided for @generalTitle.
  ///
  /// In en, this message translates to:
  /// **'General'**
  String get generalTitle;

  /// No description provided for @showErrors.
  ///
  /// In en, this message translates to:
  /// **'Show errors'**
  String get showErrors;

  /// No description provided for @receiveBetaUpdates.
  ///
  /// In en, this message translates to:
  /// **'Receive beta updates'**
  String get receiveBetaUpdates;

  /// No description provided for @receiveBetaUpdatesDesc.
  ///
  /// In en, this message translates to:
  /// **'*maybe unstable'**
  String get receiveBetaUpdatesDesc;

  /// No description provided for @fasterDownloading.
  ///
  /// In en, this message translates to:
  /// **'Use faster downloading'**
  String get fasterDownloading;

  /// No description provided for @fasterDownloadingDesc.
  ///
  /// In en, this message translates to:
  /// **'*download 2x items per batch'**
  String get fasterDownloadingDesc;

  /// No description provided for @queuedDownloads.
  ///
  /// In en, this message translates to:
  /// **'Queued downloads'**
  String get queuedDownloads;

  /// No description provided for @queuedDownloadsDesc.
  ///
  /// In en, this message translates to:
  /// **'Download items one by one'**
  String get queuedDownloadsDesc;

  /// No description provided for @downloadPath.
  ///
  /// In en, this message translates to:
  /// **'Download path'**
  String get downloadPath;

  /// No description provided for @defaultProvider.
  ///
  /// In en, this message translates to:
  /// **'Default provider'**
  String get defaultProvider;

  /// No description provided for @selectProvider.
  ///
  /// In en, this message translates to:
  /// **'Select Provider'**
  String get selectProvider;

  /// No description provided for @manageProviders.
  ///
  /// In en, this message translates to:
  /// **'Manage Providers'**
  String get manageProviders;

  /// No description provided for @manageProvidersDesc.
  ///
  /// In en, this message translates to:
  /// **'Add or remove providers'**
  String get manageProvidersDesc;

  /// No description provided for @enableLogging.
  ///
  /// In en, this message translates to:
  /// **'Enable Logging'**
  String get enableLogging;

  /// No description provided for @enableLoggingDesc.
  ///
  /// In en, this message translates to:
  /// **'Helps with debugging issues'**
  String get enableLoggingDesc;

  /// No description provided for @language.
  ///
  /// In en, this message translates to:
  /// **'Language'**
  String get language;

  /// No description provided for @selectLanguage.
  ///
  /// In en, this message translates to:
  /// **'Select Language'**
  String get selectLanguage;

  /// No description provided for @subIndo.
  ///
  /// In en, this message translates to:
  /// **'Indonesia'**
  String get subIndo;

  /// No description provided for @subEng.
  ///
  /// In en, this message translates to:
  /// **'English'**
  String get subEng;

  /// No description provided for @subEngSearchHint.
  ///
  /// In en, this message translates to:
  /// **'Search anime...'**
  String get subEngSearchHint;

  /// No description provided for @subIndoTagline.
  ///
  /// In en, this message translates to:
  /// **'Subtitle Indonesia'**
  String get subIndoTagline;

  /// No description provided for @subIndoOngoing.
  ///
  /// In en, this message translates to:
  /// **'Ongoing'**
  String get subIndoOngoing;

  /// No description provided for @subIndoCompleted.
  ///
  /// In en, this message translates to:
  /// **'Completed'**
  String get subIndoCompleted;

  /// No description provided for @subIndoGenres.
  ///
  /// In en, this message translates to:
  /// **'Genres'**
  String get subIndoGenres;

  /// No description provided for @subIndoSearchHint.
  ///
  /// In en, this message translates to:
  /// **'Search Indonesian anime...'**
  String get subIndoSearchHint;

  /// No description provided for @subIndoEpisodes.
  ///
  /// In en, this message translates to:
  /// **'Episodes'**
  String get subIndoEpisodes;

  /// No description provided for @episode.
  ///
  /// In en, this message translates to:
  /// **'Episode'**
  String get episode;

  /// No description provided for @movie.
  ///
  /// In en, this message translates to:
  /// **'Movie'**
  String get movie;

  /// No description provided for @watchMovie.
  ///
  /// In en, this message translates to:
  /// **'Watch Movie'**
  String get watchMovie;

  /// No description provided for @subIndoSynopsis.
  ///
  /// In en, this message translates to:
  /// **'Synopsis'**
  String get subIndoSynopsis;

  /// No description provided for @subIndoSelectServer.
  ///
  /// In en, this message translates to:
  /// **'Select Server'**
  String get subIndoSelectServer;

  /// No description provided for @subIndoSelectEpisode.
  ///
  /// In en, this message translates to:
  /// **'Select Episode'**
  String get subIndoSelectEpisode;

  /// No description provided for @subIndoCharacters.
  ///
  /// In en, this message translates to:
  /// **'Characters'**
  String get subIndoCharacters;

  /// No description provided for @subIndoRecommended.
  ///
  /// In en, this message translates to:
  /// **'Recommended'**
  String get subIndoRecommended;

  /// No description provided for @subIndoTags.
  ///
  /// In en, this message translates to:
  /// **'Tags'**
  String get subIndoTags;

  /// No description provided for @subIndoWatchNow.
  ///
  /// In en, this message translates to:
  /// **'Watch Now'**
  String get subIndoWatchNow;

  /// No description provided for @subIndoPopular.
  ///
  /// In en, this message translates to:
  /// **'Trending Now'**
  String get subIndoPopular;

  /// No description provided for @markAllWatched.
  ///
  /// In en, this message translates to:
  /// **'Mark all watched'**
  String get markAllWatched;

  /// No description provided for @resetProgress.
  ///
  /// In en, this message translates to:
  /// **'Reset progress'**
  String get resetProgress;

  /// No description provided for @resetProgressConfirm.
  ///
  /// In en, this message translates to:
  /// **'Reset watch progress for this anime?'**
  String get resetProgressConfirm;

  /// No description provided for @showMore.
  ///
  /// In en, this message translates to:
  /// **'Show more'**
  String get showMore;

  /// No description provided for @showLess.
  ///
  /// In en, this message translates to:
  /// **'Show less'**
  String get showLess;

  /// No description provided for @subIndoEmpty.
  ///
  /// In en, this message translates to:
  /// **'Nothing found'**
  String get subIndoEmpty;

  /// No description provided for @subIndoLoadError.
  ///
  /// In en, this message translates to:
  /// **'Failed to load. Check your Indonesia source URL in build config.'**
  String get subIndoLoadError;

  /// No description provided for @startupFailedTitle.
  ///
  /// In en, this message translates to:
  /// **'Nova couldn’t start'**
  String get startupFailedTitle;

  /// No description provided for @startupFailedHelp.
  ///
  /// In en, this message translates to:
  /// **'Try again. If the problem continues, close Nova and reopen it.'**
  String get startupFailedHelp;

  /// No description provided for @startupTimedOutHelp.
  ///
  /// In en, this message translates to:
  /// **'Startup took too long. Please try again.'**
  String get startupTimedOutHelp;

  /// No description provided for @retry.
  ///
  /// In en, this message translates to:
  /// **'Retry'**
  String get retry;

  /// No description provided for @loadMore.
  ///
  /// In en, this message translates to:
  /// **'Load more'**
  String get loadMore;

  /// No description provided for @newsTitle.
  ///
  /// In en, this message translates to:
  /// **'News'**
  String get newsTitle;

  /// No description provided for @newsSourceGlobal.
  ///
  /// In en, this message translates to:
  /// **'Global'**
  String get newsSourceGlobal;

  /// No description provided for @newsSourceIndo.
  ///
  /// In en, this message translates to:
  /// **'Indonesia'**
  String get newsSourceIndo;

  /// No description provided for @newsLoadError.
  ///
  /// In en, this message translates to:
  /// **'Failed to load news.'**
  String get newsLoadError;

  /// No description provided for @readFullArticle.
  ///
  /// In en, this message translates to:
  /// **'Read full article'**
  String get readFullArticle;

  /// No description provided for @apAccentColor.
  ///
  /// In en, this message translates to:
  /// **'Accent Color'**
  String get apAccentColor;

  /// No description provided for @apFont.
  ///
  /// In en, this message translates to:
  /// **'Font'**
  String get apFont;

  /// No description provided for @apTextSize.
  ///
  /// In en, this message translates to:
  /// **'Text Size'**
  String get apTextSize;

  /// No description provided for @apAnimeListLayout.
  ///
  /// In en, this message translates to:
  /// **'Anime List Layout'**
  String get apAnimeListLayout;

  /// No description provided for @apCardSize.
  ///
  /// In en, this message translates to:
  /// **'Card Size'**
  String get apCardSize;

  /// No description provided for @apAmoledBlack.
  ///
  /// In en, this message translates to:
  /// **'AMOLED pure black'**
  String get apAmoledBlack;

  /// No description provided for @apAmoledBlackDesc.
  ///
  /// In en, this message translates to:
  /// **'Pure black background in dark mode'**
  String get apAmoledBlackDesc;

  /// No description provided for @apBlurHero.
  ///
  /// In en, this message translates to:
  /// **'Blur behind floating controls'**
  String get apBlurHero;

  /// No description provided for @apReduceMotion.
  ///
  /// In en, this message translates to:
  /// **'Reduce motion'**
  String get apReduceMotion;

  /// No description provided for @apReduceMotionDesc.
  ///
  /// In en, this message translates to:
  /// **'Disable heavy animations'**
  String get apReduceMotionDesc;

  /// No description provided for @apAnimation.
  ///
  /// In en, this message translates to:
  /// **'Animation'**
  String get apAnimation;

  /// No description provided for @apAnimationHelp.
  ///
  /// In en, this message translates to:
  /// **'Controls how much motion appears across the app. Automatically turned down when your battery is low.'**
  String get apAnimationHelp;

  /// No description provided for @apAnimationIntensity.
  ///
  /// In en, this message translates to:
  /// **'Animation Intensity'**
  String get apAnimationIntensity;

  /// No description provided for @apAutoReduceLowBattery.
  ///
  /// In en, this message translates to:
  /// **'Reduce automatically on low battery'**
  String get apAutoReduceLowBattery;

  /// No description provided for @apAutoReduceLowBatteryDesc.
  ///
  /// In en, this message translates to:
  /// **'Lower animation intensity when your battery is running low'**
  String get apAutoReduceLowBatteryDesc;

  /// No description provided for @apResetAppearance.
  ///
  /// In en, this message translates to:
  /// **'Reset appearance'**
  String get apResetAppearance;

  /// No description provided for @apThemeResetDone.
  ///
  /// In en, this message translates to:
  /// **'Theme reset to default'**
  String get apThemeResetDone;

  /// No description provided for @sizeSmall.
  ///
  /// In en, this message translates to:
  /// **'Small'**
  String get sizeSmall;

  /// No description provided for @sizeMedium.
  ///
  /// In en, this message translates to:
  /// **'Medium'**
  String get sizeMedium;

  /// No description provided for @sizeLarge.
  ///
  /// In en, this message translates to:
  /// **'Large'**
  String get sizeLarge;

  /// No description provided for @layoutGrid.
  ///
  /// In en, this message translates to:
  /// **'Grid'**
  String get layoutGrid;

  /// No description provided for @layoutList.
  ///
  /// In en, this message translates to:
  /// **'List'**
  String get layoutList;

  /// No description provided for @layoutCompact.
  ///
  /// In en, this message translates to:
  /// **'Compact'**
  String get layoutCompact;

  /// No description provided for @pbPlayback.
  ///
  /// In en, this message translates to:
  /// **'Playback'**
  String get pbPlayback;

  /// No description provided for @pbHardwareAcceleration.
  ///
  /// In en, this message translates to:
  /// **'Hardware acceleration'**
  String get pbHardwareAcceleration;

  /// No description provided for @pbHardwareAccelerationDesc.
  ///
  /// In en, this message translates to:
  /// **'Use GPU decoding when available'**
  String get pbHardwareAccelerationDesc;

  /// No description provided for @pbResumePlayback.
  ///
  /// In en, this message translates to:
  /// **'Resume playback'**
  String get pbResumePlayback;

  /// No description provided for @pbResumePlaybackDesc.
  ///
  /// In en, this message translates to:
  /// **'Continue from the last watched position'**
  String get pbResumePlaybackDesc;

  /// No description provided for @pbAutoPlayNext.
  ///
  /// In en, this message translates to:
  /// **'Auto-play next episode'**
  String get pbAutoPlayNext;

  /// No description provided for @pbAutoPlayCountdown.
  ///
  /// In en, this message translates to:
  /// **'Auto-play countdown'**
  String get pbAutoPlayCountdown;

  /// No description provided for @pbBufferSize.
  ///
  /// In en, this message translates to:
  /// **'Buffer size'**
  String get pbBufferSize;

  /// No description provided for @pbScreenOrientation.
  ///
  /// In en, this message translates to:
  /// **'Screen orientation'**
  String get pbScreenOrientation;

  /// No description provided for @pbPreferredQuality.
  ///
  /// In en, this message translates to:
  /// **'Preferred quality'**
  String get pbPreferredQuality;

  /// No description provided for @pbPreferredQualityDesc.
  ///
  /// In en, this message translates to:
  /// **'Used when a stream offers several resolutions'**
  String get pbPreferredQualityDesc;

  /// No description provided for @pbResetPlayback.
  ///
  /// In en, this message translates to:
  /// **'Reset playback'**
  String get pbResetPlayback;

  /// No description provided for @pbPlaybackReset.
  ///
  /// In en, this message translates to:
  /// **'Playback settings reset'**
  String get pbPlaybackReset;

  /// No description provided for @ntfNotifications.
  ///
  /// In en, this message translates to:
  /// **'Notifications'**
  String get ntfNotifications;

  /// No description provided for @ntfNewEpisodeAlerts.
  ///
  /// In en, this message translates to:
  /// **'New episode alerts'**
  String get ntfNewEpisodeAlerts;

  /// No description provided for @ntfNewEpisodeAlertsDesc.
  ///
  /// In en, this message translates to:
  /// **'Notify me when a title I follow has a new release.'**
  String get ntfNewEpisodeAlertsDesc;

  /// No description provided for @ntfNewsFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn’t update the news subscription.'**
  String get ntfNewsFailed;

  /// No description provided for @ntfThisDevice.
  ///
  /// In en, this message translates to:
  /// **'On this device'**
  String get ntfThisDevice;

  /// No description provided for @ntfAnimeNews.
  ///
  /// In en, this message translates to:
  /// **'Anime news'**
  String get ntfAnimeNews;

  /// No description provided for @ntfAnimeNewsDesc.
  ///
  /// In en, this message translates to:
  /// **'Notify on new anime news'**
  String get ntfAnimeNewsDesc;

  /// No description provided for @ntfDownloadComplete.
  ///
  /// In en, this message translates to:
  /// **'Download complete'**
  String get ntfDownloadComplete;

  /// No description provided for @ntfBackgroundUpdateCheck.
  ///
  /// In en, this message translates to:
  /// **'Background update check'**
  String get ntfBackgroundUpdateCheck;

  /// No description provided for @ntfResetNotifications.
  ///
  /// In en, this message translates to:
  /// **'Reset notifications'**
  String get ntfResetNotifications;

  /// No description provided for @ntfNotificationsReset.
  ///
  /// In en, this message translates to:
  /// **'Notification settings reset'**
  String get ntfNotificationsReset;

  /// No description provided for @ntfCheckFrequency.
  ///
  /// In en, this message translates to:
  /// **'Check frequency'**
  String get ntfCheckFrequency;

  /// No description provided for @stgStorageCache.
  ///
  /// In en, this message translates to:
  /// **'Storage & Cache'**
  String get stgStorageCache;

  /// No description provided for @stgInMemoryImageCache.
  ///
  /// In en, this message translates to:
  /// **'In-memory image cache'**
  String get stgInMemoryImageCache;

  /// No description provided for @stgClearImageCache.
  ///
  /// In en, this message translates to:
  /// **'Clear image cache'**
  String get stgClearImageCache;

  /// No description provided for @stgClearImageCacheDesc.
  ///
  /// In en, this message translates to:
  /// **'Free up memory used by thumbnails'**
  String get stgClearImageCacheDesc;

  /// No description provided for @stgClearAllLocalData.
  ///
  /// In en, this message translates to:
  /// **'Clear all local data'**
  String get stgClearAllLocalData;

  /// No description provided for @stgClearAllLocalDataDesc.
  ///
  /// In en, this message translates to:
  /// **'Reset caches and temporary files'**
  String get stgClearAllLocalDataDesc;

  /// No description provided for @stgMaxCacheSize.
  ///
  /// In en, this message translates to:
  /// **'Max cache size'**
  String get stgMaxCacheSize;

  /// No description provided for @stgAutoClearCacheOnExit.
  ///
  /// In en, this message translates to:
  /// **'Auto-clear cache on exit'**
  String get stgAutoClearCacheOnExit;

  /// No description provided for @stgResetStorage.
  ///
  /// In en, this message translates to:
  /// **'Reset storage'**
  String get stgResetStorage;

  /// No description provided for @stgStorageReset.
  ///
  /// In en, this message translates to:
  /// **'Storage settings reset'**
  String get stgStorageReset;

  /// No description provided for @stgImageCacheCleared.
  ///
  /// In en, this message translates to:
  /// **'Image cache cleared'**
  String get stgImageCacheCleared;

  /// No description provided for @stgClearAllLocalDataConfirm.
  ///
  /// In en, this message translates to:
  /// **'This clears image and temporary caches. Your settings and history stay.'**
  String get stgClearAllLocalDataConfirm;

  /// No description provided for @stgCancel.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get stgCancel;

  /// No description provided for @stgClear.
  ///
  /// In en, this message translates to:
  /// **'Clear'**
  String get stgClear;

  /// No description provided for @ctContentAndLanguage.
  ///
  /// In en, this message translates to:
  /// **'Content & Language'**
  String get ctContentAndLanguage;

  /// No description provided for @ctLanguage.
  ///
  /// In en, this message translates to:
  /// **'Language'**
  String get ctLanguage;

  /// No description provided for @ctShowAdultContent.
  ///
  /// In en, this message translates to:
  /// **'Show adult content'**
  String get ctShowAdultContent;

  /// No description provided for @ctRequiresAgeVerification.
  ///
  /// In en, this message translates to:
  /// **'Requires age verification'**
  String get ctRequiresAgeVerification;

  /// No description provided for @ctBlockedGenres.
  ///
  /// In en, this message translates to:
  /// **'Blocked genres'**
  String get ctBlockedGenres;

  /// No description provided for @ctResetContent.
  ///
  /// In en, this message translates to:
  /// **'Reset content'**
  String get ctResetContent;

  /// No description provided for @ctContentSettingsReset.
  ///
  /// In en, this message translates to:
  /// **'Content settings reset'**
  String get ctContentSettingsReset;

  /// No description provided for @ctAgeVerification.
  ///
  /// In en, this message translates to:
  /// **'Age verification'**
  String get ctAgeVerification;

  /// No description provided for @ctAgeVerificationBody.
  ///
  /// In en, this message translates to:
  /// **'Are you 18 years or older? Enabling this shows adult content.'**
  String get ctAgeVerificationBody;

  /// No description provided for @ctCancel.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get ctCancel;

  /// No description provided for @ctIAm18Plus.
  ///
  /// In en, this message translates to:
  /// **'I am 18+'**
  String get ctIAm18Plus;

  /// No description provided for @ctSelectLanguage.
  ///
  /// In en, this message translates to:
  /// **'Select Language'**
  String get ctSelectLanguage;

  /// No description provided for @plrPlayer.
  ///
  /// In en, this message translates to:
  /// **'Player'**
  String get plrPlayer;

  /// No description provided for @plrSeekbarStyle.
  ///
  /// In en, this message translates to:
  /// **'Seekbar style'**
  String get plrSeekbarStyle;

  /// No description provided for @plrSeekbarStyleDesc.
  ///
  /// In en, this message translates to:
  /// **'Choose the look of the player progress bar'**
  String get plrSeekbarStyleDesc;

  /// No description provided for @plrSkipDuration.
  ///
  /// In en, this message translates to:
  /// **'Skip duration'**
  String get plrSkipDuration;

  /// No description provided for @plrMegaSkipDuration.
  ///
  /// In en, this message translates to:
  /// **'Mega skip duration'**
  String get plrMegaSkipDuration;

  /// No description provided for @plrShowSkipButton.
  ///
  /// In en, this message translates to:
  /// **'Show skip button'**
  String get plrShowSkipButton;

  /// No description provided for @plrShowSkipButtonDesc.
  ///
  /// In en, this message translates to:
  /// **'The +{count} button on the player'**
  String plrShowSkipButtonDesc(int count);

  /// No description provided for @plrSubtitleSettings.
  ///
  /// In en, this message translates to:
  /// **'Subtitle settings'**
  String get plrSubtitleSettings;

  /// No description provided for @plrCustomizeSubtitles.
  ///
  /// In en, this message translates to:
  /// **'customize the subtitles'**
  String get plrCustomizeSubtitles;

  /// No description provided for @plrEnableSuperSpeeds.
  ///
  /// In en, this message translates to:
  /// **'Enable super speeds'**
  String get plrEnableSuperSpeeds;

  /// No description provided for @plrEnableSuperSpeedsDesc.
  ///
  /// In en, this message translates to:
  /// **'Enable extra player speeds'**
  String get plrEnableSuperSpeedsDesc;

  /// No description provided for @plrDoubleTapToSeek.
  ///
  /// In en, this message translates to:
  /// **'Double tap to seek'**
  String get plrDoubleTapToSeek;

  /// No description provided for @plrDoubleTapToSeekDesc.
  ///
  /// In en, this message translates to:
  /// **'Double tap left/right to jump {seconds} seconds'**
  String plrDoubleTapToSeekDesc(int seconds);

  /// No description provided for @plrAutoPip.
  ///
  /// In en, this message translates to:
  /// **'Auto Picture-in-Picture'**
  String get plrAutoPip;

  /// No description provided for @plrAutoPipDesc.
  ///
  /// In en, this message translates to:
  /// **'Enter PiP automatically when minimized'**
  String get plrAutoPipDesc;

  /// No description provided for @plrAutoOpEdSkip.
  ///
  /// In en, this message translates to:
  /// **'Auto Op/Ed Skip'**
  String get plrAutoOpEdSkip;

  /// No description provided for @plrAutoOpEdSkipDesc.
  ///
  /// In en, this message translates to:
  /// **'Auto skip opening and ending themes'**
  String get plrAutoOpEdSkipDesc;

  /// No description provided for @plrHoldToSpeedUp.
  ///
  /// In en, this message translates to:
  /// **'Hold to Speed Up'**
  String get plrHoldToSpeedUp;

  /// No description provided for @plrHoldToSpeedUpDesc.
  ///
  /// In en, this message translates to:
  /// **'Long press the player to speed up the video'**
  String get plrHoldToSpeedUpDesc;

  /// No description provided for @plrPlayerGestures.
  ///
  /// In en, this message translates to:
  /// **'Player Gestures'**
  String get plrPlayerGestures;

  /// No description provided for @plrPlayerGesturesDesc.
  ///
  /// In en, this message translates to:
  /// **'Gestures for brightness & volume controls'**
  String get plrPlayerGesturesDesc;

  /// No description provided for @stStats.
  ///
  /// In en, this message translates to:
  /// **'Stats'**
  String get stStats;

  /// No description provided for @stGenre.
  ///
  /// In en, this message translates to:
  /// **'Genre'**
  String get stGenre;

  /// No description provided for @stWatched.
  ///
  /// In en, this message translates to:
  /// **'Watched'**
  String get stWatched;

  /// No description provided for @stMinutes.
  ///
  /// In en, this message translates to:
  /// **'Minutes'**
  String get stMinutes;

  /// No description provided for @stAnimesWatched.
  ///
  /// In en, this message translates to:
  /// **'Animes watched/watching: '**
  String get stAnimesWatched;

  /// No description provided for @stEpisodesWatched.
  ///
  /// In en, this message translates to:
  /// **'Episodes watched: '**
  String get stEpisodesWatched;

  /// No description provided for @stTotalTime.
  ///
  /// In en, this message translates to:
  /// **'Total time: '**
  String get stTotalTime;

  /// No description provided for @stMinutesValue.
  ///
  /// In en, this message translates to:
  /// **'{count} minutes '**
  String stMinutesValue(int count);

  /// No description provided for @stAight.
  ///
  /// In en, this message translates to:
  /// **'aight!'**
  String get stAight;

  /// No description provided for @stTimeSpentDetail.
  ///
  /// In en, this message translates to:
  /// **'Its about {years} years, {months} months, {days} days, {hours} hours and {minutes} minutes!'**
  String stTimeSpentDetail(
    int years,
    int months,
    int days,
    int hours,
    int minutes,
  );

  /// No description provided for @stMostWatchedGenre.
  ///
  /// In en, this message translates to:
  /// **'Most Watched Genre'**
  String get stMostWatchedGenre;

  /// No description provided for @stNoGenreData.
  ///
  /// In en, this message translates to:
  /// **'No Genre Data'**
  String get stNoGenreData;

  /// No description provided for @stWatchedLabel.
  ///
  /// In en, this message translates to:
  /// **'Watched: '**
  String get stWatchedLabel;

  /// No description provided for @stTimeSpent.
  ///
  /// In en, this message translates to:
  /// **'Time spent: '**
  String get stTimeSpent;

  /// No description provided for @stMinValue.
  ///
  /// In en, this message translates to:
  /// **'{count} min'**
  String stMinValue(int count);

  /// No description provided for @discoverTitle.
  ///
  /// In en, this message translates to:
  /// **'Discover'**
  String get discoverTitle;

  /// No description provided for @discoverNews.
  ///
  /// In en, this message translates to:
  /// **'News'**
  String get discoverNews;

  /// No description provided for @discoverGenres.
  ///
  /// In en, this message translates to:
  /// **'Genres'**
  String get discoverGenres;

  /// No description provided for @discoverRecentlyUpdated.
  ///
  /// In en, this message translates to:
  /// **'Recently updated'**
  String get discoverRecentlyUpdated;

  /// No description provided for @discoverThisSeason.
  ///
  /// In en, this message translates to:
  /// **'This season'**
  String get discoverThisSeason;

  /// No description provided for @discoverRecommended.
  ///
  /// In en, this message translates to:
  /// **'Recommended'**
  String get discoverRecommended;

  /// No description provided for @ndCredits.
  ///
  /// In en, this message translates to:
  /// **'credits: {credit}'**
  String ndCredits(String credit);

  /// No description provided for @listsUserList.
  ///
  /// In en, this message translates to:
  /// **'{name}\'s List'**
  String listsUserList(String name);

  /// No description provided for @listsSortTooltip.
  ///
  /// In en, this message translates to:
  /// **'Sort'**
  String get listsSortTooltip;

  /// No description provided for @listsSortAtoZ.
  ///
  /// In en, this message translates to:
  /// **'A-Z'**
  String get listsSortAtoZ;

  /// No description provided for @listsSortTopRated.
  ///
  /// In en, this message translates to:
  /// **'Top rated'**
  String get listsSortTopRated;

  /// No description provided for @listsSortRecent.
  ///
  /// In en, this message translates to:
  /// **'Recent'**
  String get listsSortRecent;

  /// No description provided for @listsWatching.
  ///
  /// In en, this message translates to:
  /// **'Watching ({count})'**
  String listsWatching(int count);

  /// No description provided for @listsPlanning.
  ///
  /// In en, this message translates to:
  /// **'Planning ({count})'**
  String listsPlanning(int count);

  /// No description provided for @listsDropped.
  ///
  /// In en, this message translates to:
  /// **'Dropped ({count})'**
  String listsDropped(int count);

  /// No description provided for @listsCompleted.
  ///
  /// In en, this message translates to:
  /// **'Completed ({count})'**
  String listsCompleted(int count);

  /// No description provided for @listsNavWatching.
  ///
  /// In en, this message translates to:
  /// **'Watching'**
  String get listsNavWatching;

  /// No description provided for @listsNavPlanned.
  ///
  /// In en, this message translates to:
  /// **'Planned'**
  String get listsNavPlanned;

  /// No description provided for @listsNavDropped.
  ///
  /// In en, this message translates to:
  /// **'Dropped'**
  String get listsNavDropped;

  /// No description provided for @listsNavCompleted.
  ///
  /// In en, this message translates to:
  /// **'Completed'**
  String get listsNavCompleted;

  /// No description provided for @listsEmpty.
  ///
  /// In en, this message translates to:
  /// **'Such a void!'**
  String get listsEmpty;

  /// No description provided for @dlTitle.
  ///
  /// In en, this message translates to:
  /// **'Downloads'**
  String get dlTitle;

  /// No description provided for @dlLogsTooltip.
  ///
  /// In en, this message translates to:
  /// **'Logs'**
  String get dlLogsTooltip;

  /// No description provided for @dlTabActive.
  ///
  /// In en, this message translates to:
  /// **'Active'**
  String get dlTabActive;

  /// No description provided for @dlTabHistory.
  ///
  /// In en, this message translates to:
  /// **'History'**
  String get dlTabHistory;

  /// No description provided for @dlTabDownloads.
  ///
  /// In en, this message translates to:
  /// **'Downloads'**
  String get dlTabDownloads;

  /// No description provided for @dlStartDownload.
  ///
  /// In en, this message translates to:
  /// **'Start a download!!'**
  String get dlStartDownload;

  /// No description provided for @dlEmptyHistory.
  ///
  /// In en, this message translates to:
  /// **'Just like the search history!'**
  String get dlEmptyHistory;

  /// No description provided for @dlDownloadSize.
  ///
  /// In en, this message translates to:
  /// **' • {size} MB'**
  String dlDownloadSize(String size);

  /// No description provided for @dlOpen.
  ///
  /// In en, this message translates to:
  /// **'Open'**
  String get dlOpen;

  /// No description provided for @dlDelete.
  ///
  /// In en, this message translates to:
  /// **'Delete'**
  String get dlDelete;

  /// No description provided for @dlDeleteTitle.
  ///
  /// In en, this message translates to:
  /// **'You Sure?'**
  String get dlDeleteTitle;

  /// No description provided for @dlNo.
  ///
  /// In en, this message translates to:
  /// **'no'**
  String get dlNo;

  /// No description provided for @dlYes.
  ///
  /// In en, this message translates to:
  /// **'Yes'**
  String get dlYes;

  /// No description provided for @dlDeleteConfirm.
  ///
  /// In en, this message translates to:
  /// **'Are you sure to delete \"{name}\" from your device?'**
  String dlDeleteConfirm(String name);

  /// No description provided for @dlFileNotFound.
  ///
  /// In en, this message translates to:
  /// **'File Not Found!'**
  String get dlFileNotFound;

  /// No description provided for @mcSkipOp.
  ///
  /// In en, this message translates to:
  /// **'Skip Op'**
  String get mcSkipOp;

  /// No description provided for @mcSkipEd.
  ///
  /// In en, this message translates to:
  /// **'Skip Ed'**
  String get mcSkipEd;

  /// No description provided for @mcMegaSkipSeconds.
  ///
  /// In en, this message translates to:
  /// **'+{seconds}'**
  String mcMegaSkipSeconds(int seconds);

  /// No description provided for @mcAlreadyFirstEpisode.
  ///
  /// In en, this message translates to:
  /// **'Already on the first episode'**
  String get mcAlreadyFirstEpisode;

  /// No description provided for @mcAlreadyFinalEpisode.
  ///
  /// In en, this message translates to:
  /// **'You are already in the final episode!'**
  String get mcAlreadyFinalEpisode;

  /// No description provided for @tcEpisodeNumber.
  ///
  /// In en, this message translates to:
  /// **'Episode {number}'**
  String tcEpisodeNumber(int number);

  /// No description provided for @tcMovieLabel.
  ///
  /// In en, this message translates to:
  /// **'Movie'**
  String get tcMovieLabel;

  /// No description provided for @pcMovie.
  ///
  /// In en, this message translates to:
  /// **'Movie'**
  String get pcMovie;

  /// No description provided for @tcPlayerSettings.
  ///
  /// In en, this message translates to:
  /// **'Player settings'**
  String get tcPlayerSettings;

  /// No description provided for @bcChooseQuality.
  ///
  /// In en, this message translates to:
  /// **'Choose Quality'**
  String get bcChooseQuality;

  /// No description provided for @bcQualities.
  ///
  /// In en, this message translates to:
  /// **'Qualities'**
  String get bcQualities;

  /// No description provided for @bcServers.
  ///
  /// In en, this message translates to:
  /// **'Servers'**
  String get bcServers;

  /// No description provided for @bcSelectEpisode.
  ///
  /// In en, this message translates to:
  /// **'Select Episode'**
  String get bcSelectEpisode;

  /// No description provided for @bcEpisodeList.
  ///
  /// In en, this message translates to:
  /// **'Episode list'**
  String get bcEpisodeList;

  /// No description provided for @bcPlaybackSpeed.
  ///
  /// In en, this message translates to:
  /// **'Playback speed'**
  String get bcPlaybackSpeed;

  /// No description provided for @bcSubtitles.
  ///
  /// In en, this message translates to:
  /// **'Subtitles'**
  String get bcSubtitles;

  /// No description provided for @bcPictureInPicture.
  ///
  /// In en, this message translates to:
  /// **'Picture in Picture'**
  String get bcPictureInPicture;

  /// No description provided for @bcSpeed.
  ///
  /// In en, this message translates to:
  /// **'Speed'**
  String get bcSpeed;

  /// No description provided for @bcClose.
  ///
  /// In en, this message translates to:
  /// **'Close'**
  String get bcClose;

  /// No description provided for @dcEpisodeNumber.
  ///
  /// In en, this message translates to:
  /// **'Episode {number}'**
  String dcEpisodeNumber(int number);

  /// No description provided for @dcAlreadyFirstEpisode.
  ///
  /// In en, this message translates to:
  /// **'Already on the first episode'**
  String get dcAlreadyFirstEpisode;

  /// No description provided for @dcAlreadyFinalEpisode.
  ///
  /// In en, this message translates to:
  /// **'You are already in the final episode!'**
  String get dcAlreadyFinalEpisode;

  /// No description provided for @dcCustomizeSubs.
  ///
  /// In en, this message translates to:
  /// **'Customize Subs'**
  String get dcCustomizeSubs;

  /// No description provided for @dcQualities.
  ///
  /// In en, this message translates to:
  /// **'Qualities'**
  String get dcQualities;

  /// No description provided for @dcServers.
  ///
  /// In en, this message translates to:
  /// **'Servers'**
  String get dcServers;

  /// No description provided for @dcEpisodes.
  ///
  /// In en, this message translates to:
  /// **'Episodes'**
  String get dcEpisodes;

  /// No description provided for @genSecureDns.
  ///
  /// In en, this message translates to:
  /// **'Secure DNS'**
  String get genSecureDns;

  /// No description provided for @genAllowAllFilesHint.
  ///
  /// In en, this message translates to:
  /// **'You may need to grant \'allow access to all files\' while downloading!'**
  String get genAllowAllFilesHint;

  /// No description provided for @genDnsAuto.
  ///
  /// In en, this message translates to:
  /// **'Automatic'**
  String get genDnsAuto;

  /// No description provided for @genDnsOff.
  ///
  /// In en, this message translates to:
  /// **'Off'**
  String get genDnsOff;

  /// No description provided for @subFontFamily.
  ///
  /// In en, this message translates to:
  /// **'Font Family'**
  String get subFontFamily;

  /// No description provided for @subBold.
  ///
  /// In en, this message translates to:
  /// **'Bold'**
  String get subBold;

  /// No description provided for @subShadows.
  ///
  /// In en, this message translates to:
  /// **'Shadows'**
  String get subShadows;

  /// No description provided for @subEmbeddedStyles.
  ///
  /// In en, this message translates to:
  /// **'Use subtitle file styling'**
  String get subEmbeddedStyles;

  /// No description provided for @subEmbeddedStylesBody.
  ///
  /// In en, this message translates to:
  /// **'Keep the font and colours the subtitle author set. Turn off to force your own look.'**
  String get subEmbeddedStylesBody;

  /// No description provided for @subFontSize.
  ///
  /// In en, this message translates to:
  /// **'Font Size'**
  String get subFontSize;

  /// No description provided for @subStrokeWidth.
  ///
  /// In en, this message translates to:
  /// **'Stroke Width'**
  String get subStrokeWidth;

  /// No description provided for @subBackgroundOpacity.
  ///
  /// In en, this message translates to:
  /// **'Background Opacity'**
  String get subBackgroundOpacity;

  /// No description provided for @subBottomMargin.
  ///
  /// In en, this message translates to:
  /// **'Bottom Margin'**
  String get subBottomMargin;

  /// No description provided for @subPreviewMode.
  ///
  /// In en, this message translates to:
  /// **'Preview Mode'**
  String get subPreviewMode;

  /// No description provided for @subSample1.
  ///
  /// In en, this message translates to:
  /// **'It was a really tiring day...'**
  String get subSample1;

  /// No description provided for @subSample2.
  ///
  /// In en, this message translates to:
  /// **'I\'ve seen this before, almost as if I\'ve lived here before.'**
  String get subSample2;

  /// No description provided for @subSample3.
  ///
  /// In en, this message translates to:
  /// **'Something\'s really strange. Better check it out alone when it\'s night.'**
  String get subSample3;

  /// No description provided for @plgManageProviders.
  ///
  /// In en, this message translates to:
  /// **'Manage Providers [Beta]'**
  String get plgManageProviders;

  /// No description provided for @plgComingSoon.
  ///
  /// In en, this message translates to:
  /// **'Should arrive soon!'**
  String get plgComingSoon;

  /// No description provided for @logTitle.
  ///
  /// In en, this message translates to:
  /// **'Logs'**
  String get logTitle;

  /// No description provided for @logSaveTooltip.
  ///
  /// In en, this message translates to:
  /// **'Save logs'**
  String get logSaveTooltip;

  /// No description provided for @nsLogSaveFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn’t save logs. Check access to your Downloads folder.'**
  String get nsLogSaveFailed;

  /// No description provided for @nsLogCopyFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn’t copy logs to the clipboard.'**
  String get nsLogCopyFailed;

  /// No description provided for @nsAboutFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn’t read app or device information.'**
  String get nsAboutFailed;

  /// No description provided for @logSavedToDownloads.
  ///
  /// In en, this message translates to:
  /// **'Logs saved to your downloads folder!'**
  String get logSavedToDownloads;

  /// No description provided for @logNoLogsYet.
  ///
  /// In en, this message translates to:
  /// **'No Logs On This Yet!'**
  String get logNoLogsYet;

  /// No description provided for @logSearchHint.
  ///
  /// In en, this message translates to:
  /// **'Filter logs…'**
  String get logSearchHint;

  /// No description provided for @logFollowTooltip.
  ///
  /// In en, this message translates to:
  /// **'Follow newest'**
  String get logFollowTooltip;

  /// No description provided for @logCopyTooltip.
  ///
  /// In en, this message translates to:
  /// **'Copy all'**
  String get logCopyTooltip;

  /// No description provided for @logCopied.
  ///
  /// In en, this message translates to:
  /// **'Logs copied to clipboard'**
  String get logCopied;

  /// No description provided for @logClearTooltip.
  ///
  /// In en, this message translates to:
  /// **'Clear'**
  String get logClearTooltip;

  /// No description provided for @logCleared.
  ///
  /// In en, this message translates to:
  /// **'Log buffer cleared'**
  String get logCleared;

  /// No description provided for @logDisabledTitle.
  ///
  /// In en, this message translates to:
  /// **'Logging is off'**
  String get logDisabledTitle;

  /// No description provided for @logDisabledBody.
  ///
  /// In en, this message translates to:
  /// **'Turn on logging to start collecting entries for this session.'**
  String get logDisabledBody;

  /// No description provided for @logDisabledAction.
  ///
  /// In en, this message translates to:
  /// **'Turn on'**
  String get logDisabledAction;

  /// No description provided for @logEntryCount.
  ///
  /// In en, this message translates to:
  /// **'{count} entries'**
  String logEntryCount(Object count);

  /// No description provided for @logNoMatches.
  ///
  /// In en, this message translates to:
  /// **'No entries match that filter'**
  String get logNoMatches;

  /// No description provided for @aiAppInfo.
  ///
  /// In en, this message translates to:
  /// **'App Info'**
  String get aiAppInfo;

  /// No description provided for @aiOpenSecretLink.
  ///
  /// In en, this message translates to:
  /// **'Open secret link'**
  String get aiOpenSecretLink;

  /// No description provided for @aiVersion.
  ///
  /// In en, this message translates to:
  /// **'v{version}'**
  String aiVersion(String version);

  /// No description provided for @aiGithubRepo.
  ///
  /// In en, this message translates to:
  /// **'GitHub Repository'**
  String get aiGithubRepo;

  /// No description provided for @aiGithubRepoDesc.
  ///
  /// In en, this message translates to:
  /// **'Source code n stuff'**
  String get aiGithubRepoDesc;

  /// No description provided for @aiReportIssue.
  ///
  /// In en, this message translates to:
  /// **'Report an Issue'**
  String get aiReportIssue;

  /// No description provided for @aiReportIssueDesc.
  ///
  /// In en, this message translates to:
  /// **'Found a bug? Let us know!'**
  String get aiReportIssueDesc;

  /// No description provided for @aiRepoLinkCopied.
  ///
  /// In en, this message translates to:
  /// **'Repository link copied!'**
  String get aiRepoLinkCopied;

  /// No description provided for @aiShareApp.
  ///
  /// In en, this message translates to:
  /// **'Share App'**
  String get aiShareApp;

  /// No description provided for @aiCopyToClipboard.
  ///
  /// In en, this message translates to:
  /// **'Copy link to clipboard'**
  String get aiCopyToClipboard;

  /// No description provided for @aiCodename.
  ///
  /// In en, this message translates to:
  /// **'Codename: {name}'**
  String aiCodename(String name);

  /// No description provided for @aiBuyMeCoffee.
  ///
  /// In en, this message translates to:
  /// **'Buy me a coffee'**
  String get aiBuyMeCoffee;

  /// No description provided for @aiMadeWith.
  ///
  /// In en, this message translates to:
  /// **'Made with ❤️ & Flutter'**
  String get aiMadeWith;

  /// No description provided for @aiDescription.
  ///
  /// In en, this message translates to:
  /// **'Stream and download your favorite anime with subtitles, multiple servers and a beautiful modern experience.'**
  String get aiDescription;

  /// No description provided for @aiSectionDeveloper.
  ///
  /// In en, this message translates to:
  /// **'Developer'**
  String get aiSectionDeveloper;

  /// No description provided for @aiSectionApp.
  ///
  /// In en, this message translates to:
  /// **'About App'**
  String get aiSectionApp;

  /// No description provided for @aiSectionPolicies.
  ///
  /// In en, this message translates to:
  /// **'Policies'**
  String get aiSectionPolicies;

  /// No description provided for @aiSectionMore.
  ///
  /// In en, this message translates to:
  /// **'More'**
  String get aiSectionMore;

  /// No description provided for @aiSectionSocial.
  ///
  /// In en, this message translates to:
  /// **'Social Links'**
  String get aiSectionSocial;

  /// No description provided for @aiRowVersion.
  ///
  /// In en, this message translates to:
  /// **'Version'**
  String get aiRowVersion;

  /// No description provided for @aiRowBuild.
  ///
  /// In en, this message translates to:
  /// **'Build number'**
  String get aiRowBuild;

  /// No description provided for @aiRowBuildTime.
  ///
  /// In en, this message translates to:
  /// **'Build timestamp'**
  String get aiRowBuildTime;

  /// No description provided for @aiRowEngine.
  ///
  /// In en, this message translates to:
  /// **'Engine'**
  String get aiRowEngine;

  /// No description provided for @aiRowSdk.
  ///
  /// In en, this message translates to:
  /// **'Android SDK'**
  String get aiRowSdk;

  /// No description provided for @aiRowArch.
  ///
  /// In en, this message translates to:
  /// **'Architecture'**
  String get aiRowArch;

  /// No description provided for @aiPrivacy.
  ///
  /// In en, this message translates to:
  /// **'Privacy Policy'**
  String get aiPrivacy;

  /// No description provided for @aiPrivacyBody.
  ///
  /// In en, this message translates to:
  /// **'Nova does not collect, sell or share personal data. Watch history, settings and preferences are stored locally on your device. Optional social features (comments, likes, profile) store only the nickname and avatar you provide, anonymously, in our database. No advertising trackers are used.'**
  String get aiPrivacyBody;

  /// No description provided for @aiTerms.
  ///
  /// In en, this message translates to:
  /// **'Terms of Service'**
  String get aiTerms;

  /// No description provided for @aiTermsBody.
  ///
  /// In en, this message translates to:
  /// **'By using Nova you agree to use the app for personal, non-commercial purposes only. The app aggregates publicly available third-party streaming sources; availability and quality of those sources are outside our control. You are responsible for complying with the laws of your country.'**
  String get aiTermsBody;

  /// No description provided for @aiDmca.
  ///
  /// In en, this message translates to:
  /// **'DMCA Policy'**
  String get aiDmca;

  /// No description provided for @aiDmcaBody.
  ///
  /// In en, this message translates to:
  /// **'Nova does not host, upload or store any video files on its servers. All content is provided by third-party sources publicly available on the internet. If you are a copyright owner and believe content accessible through this app infringes your rights, please contact the respective hosting websites, or reach the developer to request source removal from the app.'**
  String get aiDmcaBody;

  /// No description provided for @aiCopyrightInfo.
  ///
  /// In en, this message translates to:
  /// **'Copyright Information'**
  String get aiCopyrightInfo;

  /// No description provided for @aiCopyrightBody.
  ///
  /// In en, this message translates to:
  /// **'All anime titles, artwork, posters and metadata belong to their respective copyright holders. Metadata is provided by AniList. Nova is an independent project and is not affiliated with any streaming service or studio.'**
  String get aiCopyrightBody;

  /// No description provided for @aiDisclaimer.
  ///
  /// In en, this message translates to:
  /// **'Disclaimer'**
  String get aiDisclaimer;

  /// No description provided for @aiDisclaimerBody.
  ///
  /// In en, this message translates to:
  /// **'This application is provided as is, without warranty of any kind. The developer is not responsible for the content served by third-party sources, nor for any damage arising from the use of this application.'**
  String get aiDisclaimerBody;

  /// No description provided for @aiLicenses.
  ///
  /// In en, this message translates to:
  /// **'Open Source Licenses'**
  String get aiLicenses;

  /// No description provided for @aiThirdParty.
  ///
  /// In en, this message translates to:
  /// **'Third Party Libraries'**
  String get aiThirdParty;

  /// No description provided for @aiCredits.
  ///
  /// In en, this message translates to:
  /// **'Credits'**
  String get aiCredits;

  /// No description provided for @aiBasedOnAnimeStream.
  ///
  /// In en, this message translates to:
  /// **'Based on AnimeStream by frostnova721 · GPL-3.0'**
  String get aiBasedOnAnimeStream;

  /// No description provided for @aiVersionInfo.
  ///
  /// In en, this message translates to:
  /// **'Version Information'**
  String get aiVersionInfo;

  /// No description provided for @aiChangelog.
  ///
  /// In en, this message translates to:
  /// **'Changelog'**
  String get aiChangelog;

  /// No description provided for @aiContactDev.
  ///
  /// In en, this message translates to:
  /// **'Contact Developer'**
  String get aiContactDev;

  /// No description provided for @uiTitle.
  ///
  /// In en, this message translates to:
  /// **'UI'**
  String get uiTitle;

  /// No description provided for @uiMaterialTheme.
  ///
  /// In en, this message translates to:
  /// **'Material Theme'**
  String get uiMaterialTheme;

  /// No description provided for @uiMaterialThemeDesc.
  ///
  /// In en, this message translates to:
  /// **'wallpaper dependent theme'**
  String get uiMaterialThemeDesc;

  /// No description provided for @uiAndroid12Required.
  ///
  /// In en, this message translates to:
  /// **'Android 12 or greater is required'**
  String get uiAndroid12Required;

  /// No description provided for @uiThemeMode.
  ///
  /// In en, this message translates to:
  /// **'Theme Mode'**
  String get uiThemeMode;

  /// No description provided for @uiPreferNativeTitles.
  ///
  /// In en, this message translates to:
  /// **'Prefer Native Titles'**
  String get uiPreferNativeTitles;

  /// No description provided for @uiAmoledBackground.
  ///
  /// In en, this message translates to:
  /// **'AMOLED Background'**
  String get uiAmoledBackground;

  /// No description provided for @uiAmoledBackgroundDesc.
  ///
  /// In en, this message translates to:
  /// **'Full black background'**
  String get uiAmoledBackgroundDesc;

  /// No description provided for @uiUseOldNavbar.
  ///
  /// In en, this message translates to:
  /// **'Use Old Navbar'**
  String get uiUseOldNavbar;

  /// No description provided for @uiNavbarTransparency.
  ///
  /// In en, this message translates to:
  /// **'Navbar Transparency'**
  String get uiNavbarTransparency;

  /// No description provided for @uiNavbarTransparencyDesc.
  ///
  /// In en, this message translates to:
  /// **'Transparency of the navbar'**
  String get uiNavbarTransparencyDesc;

  /// No description provided for @uiThemes.
  ///
  /// In en, this message translates to:
  /// **'Themes'**
  String get uiThemes;

  /// No description provided for @uiChangeThemes.
  ///
  /// In en, this message translates to:
  /// **'Change your themes'**
  String get uiChangeThemes;

  /// No description provided for @uiSelectTheme.
  ///
  /// In en, this message translates to:
  /// **'Select Theme'**
  String get uiSelectTheme;

  /// No description provided for @accountTitle.
  ///
  /// In en, this message translates to:
  /// **'Account'**
  String get accountTitle;

  /// No description provided for @authLoginContributor.
  ///
  /// In en, this message translates to:
  /// **'Login as Contributor'**
  String get authLoginContributor;

  /// No description provided for @authLogout.
  ///
  /// In en, this message translates to:
  /// **'Logout'**
  String get authLogout;

  /// No description provided for @authLinkContinue.
  ///
  /// In en, this message translates to:
  /// **'Continue as Guest'**
  String get authLinkContinue;

  /// No description provided for @authJoinedDate.
  ///
  /// In en, this message translates to:
  /// **'Joined {date}'**
  String authJoinedDate(Object date);

  /// No description provided for @accountCommunityProfile.
  ///
  /// In en, this message translates to:
  /// **'Community Profile'**
  String get accountCommunityProfile;

  /// No description provided for @accountNameShownHint.
  ///
  /// In en, this message translates to:
  /// **'Name shown on comments & likes'**
  String get accountNameShownHint;

  /// No description provided for @accountSocialUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Social features unavailable'**
  String get accountSocialUnavailable;

  /// No description provided for @accountEditProfile.
  ///
  /// In en, this message translates to:
  /// **'Edit Profile'**
  String get accountEditProfile;

  /// No description provided for @accountUsername.
  ///
  /// In en, this message translates to:
  /// **'Username'**
  String get accountUsername;

  /// No description provided for @accountPhotoUpdated.
  ///
  /// In en, this message translates to:
  /// **'Profile photo updated'**
  String get accountPhotoUpdated;

  /// No description provided for @accountPhotoUploadFailed.
  ///
  /// In en, this message translates to:
  /// **'Failed to upload photo'**
  String get accountPhotoUploadFailed;

  /// No description provided for @accountGalleryError.
  ///
  /// In en, this message translates to:
  /// **'Failed to open gallery: {error}'**
  String accountGalleryError(String error);

  /// No description provided for @accountUploading.
  ///
  /// In en, this message translates to:
  /// **'Uploading...'**
  String get accountUploading;

  /// No description provided for @accountUploadPhoto.
  ///
  /// In en, this message translates to:
  /// **'Upload photo (max 2MB)'**
  String get accountUploadPhoto;

  /// No description provided for @accountOrPickIcon.
  ///
  /// In en, this message translates to:
  /// **'Or pick an icon'**
  String get accountOrPickIcon;

  /// No description provided for @accountSave.
  ///
  /// In en, this message translates to:
  /// **'Save'**
  String get accountSave;

  /// No description provided for @accountProfileSaved.
  ///
  /// In en, this message translates to:
  /// **'Profile saved'**
  String get accountProfileSaved;

  /// No description provided for @accountRankTitle.
  ///
  /// In en, this message translates to:
  /// **'Rank & Achievements'**
  String get accountRankTitle;

  /// No description provided for @accountRankAchievedOn.
  ///
  /// In en, this message translates to:
  /// **'Achieved {date}'**
  String accountRankAchievedOn(String date);

  /// No description provided for @accountRankTimeNext.
  ///
  /// In en, this message translates to:
  /// **'Toward {emoji} {name} • {days} days to go'**
  String accountRankTimeNext(String emoji, String name, int days);

  /// No description provided for @accountRankTimeMax.
  ///
  /// In en, this message translates to:
  /// **'Highest time rank reached 🎉'**
  String get accountRankTimeMax;

  /// No description provided for @accountEpisodesWatched.
  ///
  /// In en, this message translates to:
  /// **'{count} episodes watched'**
  String accountEpisodesWatched(int count);

  /// No description provided for @accountRankActivityNext.
  ///
  /// In en, this message translates to:
  /// **'Toward {emoji} {name} • {count} episodes to go'**
  String accountRankActivityNext(String emoji, String name, int count);

  /// No description provided for @accountRankActivityMax.
  ///
  /// In en, this message translates to:
  /// **'Highest activity rank reached 🎉'**
  String get accountRankActivityMax;

  /// No description provided for @accountBadge.
  ///
  /// In en, this message translates to:
  /// **'Badges'**
  String get accountBadge;

  /// No description provided for @accountMonthJan.
  ///
  /// In en, this message translates to:
  /// **'Jan'**
  String get accountMonthJan;

  /// No description provided for @accountMonthFeb.
  ///
  /// In en, this message translates to:
  /// **'Feb'**
  String get accountMonthFeb;

  /// No description provided for @accountMonthMar.
  ///
  /// In en, this message translates to:
  /// **'Mar'**
  String get accountMonthMar;

  /// No description provided for @accountMonthApr.
  ///
  /// In en, this message translates to:
  /// **'Apr'**
  String get accountMonthApr;

  /// No description provided for @accountMonthMay.
  ///
  /// In en, this message translates to:
  /// **'May'**
  String get accountMonthMay;

  /// No description provided for @accountMonthJun.
  ///
  /// In en, this message translates to:
  /// **'Jun'**
  String get accountMonthJun;

  /// No description provided for @accountMonthJul.
  ///
  /// In en, this message translates to:
  /// **'Jul'**
  String get accountMonthJul;

  /// No description provided for @accountMonthAug.
  ///
  /// In en, this message translates to:
  /// **'Aug'**
  String get accountMonthAug;

  /// No description provided for @accountMonthSep.
  ///
  /// In en, this message translates to:
  /// **'Sep'**
  String get accountMonthSep;

  /// No description provided for @accountMonthOct.
  ///
  /// In en, this message translates to:
  /// **'Oct'**
  String get accountMonthOct;

  /// No description provided for @accountMonthNov.
  ///
  /// In en, this message translates to:
  /// **'Nov'**
  String get accountMonthNov;

  /// No description provided for @accountMonthDec.
  ///
  /// In en, this message translates to:
  /// **'Dec'**
  String get accountMonthDec;

  /// No description provided for @homeHome.
  ///
  /// In en, this message translates to:
  /// **'Home'**
  String get homeHome;

  /// No description provided for @homeSearchHint.
  ///
  /// In en, this message translates to:
  /// **'Find your next anime'**
  String get homeSearchHint;

  /// No description provided for @homeContinueWatching.
  ///
  /// In en, this message translates to:
  /// **'Continue Watching'**
  String get homeContinueWatching;

  /// No description provided for @homeContinueListening.
  ///
  /// In en, this message translates to:
  /// **'Continue listening'**
  String get homeContinueListening;

  /// No description provided for @homeMusicDiscovery.
  ///
  /// In en, this message translates to:
  /// **'Discover music'**
  String get homeMusicDiscovery;

  /// No description provided for @homePopularFilms.
  ///
  /// In en, this message translates to:
  /// **'Popular movies'**
  String get homePopularFilms;

  /// No description provided for @homeMorning.
  ///
  /// In en, this message translates to:
  /// **'Good morning'**
  String get homeMorning;

  /// No description provided for @homeAfternoon.
  ///
  /// In en, this message translates to:
  /// **'Good afternoon'**
  String get homeAfternoon;

  /// No description provided for @homeEvening.
  ///
  /// In en, this message translates to:
  /// **'Good evening'**
  String get homeEvening;

  /// No description provided for @homeRequest.
  ///
  /// In en, this message translates to:
  /// **'Requests'**
  String get homeRequest;

  /// No description provided for @homeForYou.
  ///
  /// In en, this message translates to:
  /// **'Picked for you'**
  String get homeForYou;

  /// No description provided for @homeAiredThisSeason.
  ///
  /// In en, this message translates to:
  /// **'Aired This Season'**
  String get homeAiredThisSeason;

  /// No description provided for @homeFromYourPlanned.
  ///
  /// In en, this message translates to:
  /// **'From Your Planned'**
  String get homeFromYourPlanned;

  /// No description provided for @homeUnknownList.
  ///
  /// In en, this message translates to:
  /// **'Which list might this be?'**
  String get homeUnknownList;

  /// No description provided for @homeLists.
  ///
  /// In en, this message translates to:
  /// **'Lists'**
  String get homeLists;

  /// No description provided for @homeErrorMessage.
  ///
  /// In en, this message translates to:
  /// **'Aww... Something\'s wrong!'**
  String get homeErrorMessage;

  /// No description provided for @homeEmptyMessage.
  ///
  /// In en, this message translates to:
  /// **'Boo! Nothing\'s here!'**
  String get homeEmptyMessage;

  /// No description provided for @newHomeNoName.
  ///
  /// In en, this message translates to:
  /// **'No name'**
  String get newHomeNoName;

  /// No description provided for @newHomeContinueWatching.
  ///
  /// In en, this message translates to:
  /// **'Continue Watching'**
  String get newHomeContinueWatching;

  /// No description provided for @newHomeTrending.
  ///
  /// In en, this message translates to:
  /// **'Trending'**
  String get newHomeTrending;

  /// No description provided for @mainNavExitPrompt.
  ///
  /// In en, this message translates to:
  /// **'Hit back once again to exit the app'**
  String get mainNavExitPrompt;

  /// No description provided for @searchTitle.
  ///
  /// In en, this message translates to:
  /// **'Search'**
  String get searchTitle;

  /// No description provided for @searchSearching.
  ///
  /// In en, this message translates to:
  /// **'searching...'**
  String get searchSearching;

  /// No description provided for @searchExactMatch.
  ///
  /// In en, this message translates to:
  /// **'exact match'**
  String get searchExactMatch;

  /// No description provided for @searchListView.
  ///
  /// In en, this message translates to:
  /// **'list view'**
  String get searchListView;

  /// No description provided for @searchLabel.
  ///
  /// In en, this message translates to:
  /// **'search'**
  String get searchLabel;

  /// No description provided for @searchHint.
  ///
  /// In en, this message translates to:
  /// **'Search...'**
  String get searchHint;

  /// No description provided for @sidEpisodesCount.
  ///
  /// In en, this message translates to:
  /// **'{count} eps'**
  String sidEpisodesCount(String count);

  /// No description provided for @sidNo.
  ///
  /// In en, this message translates to:
  /// **'No'**
  String get sidNo;

  /// No description provided for @genresTitle.
  ///
  /// In en, this message translates to:
  /// **'Genres'**
  String get genresTitle;

  /// No description provided for @genresTabBrowse.
  ///
  /// In en, this message translates to:
  /// **'Browse'**
  String get genresTabBrowse;

  /// No description provided for @genresTabAdvanced.
  ///
  /// In en, this message translates to:
  /// **'Advanced Search'**
  String get genresTabAdvanced;

  /// No description provided for @genresResults.
  ///
  /// In en, this message translates to:
  /// **'Results'**
  String get genresResults;

  /// No description provided for @genresFilters.
  ///
  /// In en, this message translates to:
  /// **'Filters'**
  String get genresFilters;

  /// No description provided for @genresTagsTitle.
  ///
  /// In en, this message translates to:
  /// **'Tags'**
  String get genresTagsTitle;

  /// No description provided for @genresSortTitle.
  ///
  /// In en, this message translates to:
  /// **'Sort'**
  String get genresSortTitle;

  /// No description provided for @genresRatingRange.
  ///
  /// In en, this message translates to:
  /// **'Rating range'**
  String get genresRatingRange;

  /// No description provided for @genresCancel.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get genresCancel;

  /// No description provided for @genresApply.
  ///
  /// In en, this message translates to:
  /// **'Apply'**
  String get genresApply;

  /// No description provided for @genresFiltersButton.
  ///
  /// In en, this message translates to:
  /// **'filters'**
  String get genresFiltersButton;

  /// No description provided for @genresNoMatches.
  ///
  /// In en, this message translates to:
  /// **'~~nooo matches~~'**
  String get genresNoMatches;

  /// No description provided for @genresApplyFiltersHint.
  ///
  /// In en, this message translates to:
  /// **'Apply filters to discover animes!'**
  String get genresApplyFiltersHint;

  /// No description provided for @genresClose.
  ///
  /// In en, this message translates to:
  /// **'close'**
  String get genresClose;

  /// No description provided for @imError.
  ///
  /// In en, this message translates to:
  /// **'oops! something went wrong'**
  String get imError;

  /// No description provided for @imGoBack.
  ///
  /// In en, this message translates to:
  /// **'Go Back'**
  String get imGoBack;

  /// No description provided for @imSynopsis.
  ///
  /// In en, this message translates to:
  /// **'Synopsis'**
  String get imSynopsis;

  /// No description provided for @imDurationMinutes.
  ///
  /// In en, this message translates to:
  /// **'{duration} min'**
  String imDurationMinutes(String duration);

  /// No description provided for @imWatchNow.
  ///
  /// In en, this message translates to:
  /// **'Watch Now'**
  String get imWatchNow;

  /// No description provided for @imInfo.
  ///
  /// In en, this message translates to:
  /// **'Info'**
  String get imInfo;

  /// No description provided for @imNo.
  ///
  /// In en, this message translates to:
  /// **'No'**
  String get imNo;

  /// No description provided for @imYes.
  ///
  /// In en, this message translates to:
  /// **'Yes'**
  String get imYes;

  /// No description provided for @imRemovePrefix.
  ///
  /// In en, this message translates to:
  /// **'Remove \"'**
  String get imRemovePrefix;

  /// No description provided for @imRemoveSuffix.
  ///
  /// In en, this message translates to:
  /// **'\" from your watch history?'**
  String get imRemoveSuffix;

  /// No description provided for @imShowLess.
  ///
  /// In en, this message translates to:
  /// **'Show less'**
  String get imShowLess;

  /// No description provided for @imShowMore.
  ///
  /// In en, this message translates to:
  /// **'Show more'**
  String get imShowMore;

  /// No description provided for @imEpisodes.
  ///
  /// In en, this message translates to:
  /// **'Episodes'**
  String get imEpisodes;

  /// No description provided for @imNoResults.
  ///
  /// In en, this message translates to:
  /// **'Couldnt get any results :('**
  String get imNoResults;

  /// No description provided for @imDub.
  ///
  /// In en, this message translates to:
  /// **'dub'**
  String get imDub;

  /// No description provided for @imSub.
  ///
  /// In en, this message translates to:
  /// **'sub'**
  String get imSub;

  /// No description provided for @imType.
  ///
  /// In en, this message translates to:
  /// **'Type'**
  String get imType;

  /// No description provided for @imStatus.
  ///
  /// In en, this message translates to:
  /// **'Status'**
  String get imStatus;

  /// No description provided for @imRating.
  ///
  /// In en, this message translates to:
  /// **'Rating'**
  String get imRating;

  /// No description provided for @imDuration.
  ///
  /// In en, this message translates to:
  /// **'Duration'**
  String get imDuration;

  /// No description provided for @imStartDate.
  ///
  /// In en, this message translates to:
  /// **'Start Date'**
  String get imStartDate;

  /// No description provided for @imStudios.
  ///
  /// In en, this message translates to:
  /// **'Studios'**
  String get imStudios;

  /// No description provided for @imTags.
  ///
  /// In en, this message translates to:
  /// **'Tags'**
  String get imTags;

  /// No description provided for @imCharacters.
  ///
  /// In en, this message translates to:
  /// **'Characters'**
  String get imCharacters;

  /// No description provided for @imRelated.
  ///
  /// In en, this message translates to:
  /// **'Related'**
  String get imRelated;

  /// No description provided for @imRecommended.
  ///
  /// In en, this message translates to:
  /// **'Recommended'**
  String get imRecommended;

  /// No description provided for @imNothingHere.
  ///
  /// In en, this message translates to:
  /// **'Nothing to see here!'**
  String get imNothingHere;

  /// No description provided for @imMangaNotSupported.
  ///
  /// In en, this message translates to:
  /// **'Mangas/Novels arent supported'**
  String get imMangaNotSupported;

  /// No description provided for @imBannerTitle.
  ///
  /// In en, this message translates to:
  /// **'{title} - Banner'**
  String imBannerTitle(String title);

  /// No description provided for @imBannerSaved.
  ///
  /// In en, this message translates to:
  /// **'Succesfully saved to your downloads folder!'**
  String get imBannerSaved;

  /// No description provided for @imBannerSaveError.
  ///
  /// In en, this message translates to:
  /// **'Couldnt save the image!'**
  String get imBannerSaveError;

  /// No description provided for @imSave.
  ///
  /// In en, this message translates to:
  /// **'save'**
  String get imSave;

  /// No description provided for @animeCardMangaNotSupported.
  ///
  /// In en, this message translates to:
  /// **'Coming Soon'**
  String get animeCardMangaNotSupported;

  /// No description provided for @animeCardAddToWatching.
  ///
  /// In en, this message translates to:
  /// **'Add to Watching'**
  String get animeCardAddToWatching;

  /// No description provided for @animeCardAddedToWatching.
  ///
  /// In en, this message translates to:
  /// **'Added to watching!'**
  String get animeCardAddedToWatching;

  /// No description provided for @animeCardAddToPlanned.
  ///
  /// In en, this message translates to:
  /// **'Add to Planned'**
  String get animeCardAddToPlanned;

  /// No description provided for @animeCardAddedToPlanned.
  ///
  /// In en, this message translates to:
  /// **'Added to planned!'**
  String get animeCardAddedToPlanned;

  /// No description provided for @animeCardAddToCompleted.
  ///
  /// In en, this message translates to:
  /// **'Add to Completed'**
  String get animeCardAddToCompleted;

  /// No description provided for @animeCardAddedToCompleted.
  ///
  /// In en, this message translates to:
  /// **'Added to completed!'**
  String get animeCardAddedToCompleted;

  /// No description provided for @animeCardExtMangaNotSupported.
  ///
  /// In en, this message translates to:
  /// **'Mangas/Novels aren\'t supported'**
  String get animeCardExtMangaNotSupported;

  /// No description provided for @slCharacters.
  ///
  /// In en, this message translates to:
  /// **'Characters'**
  String get slCharacters;

  /// No description provided for @isecEpisodesCount.
  ///
  /// In en, this message translates to:
  /// **'{count} Episodes'**
  String isecEpisodesCount(String count);

  /// No description provided for @isecSynopsis.
  ///
  /// In en, this message translates to:
  /// **'Synopsis'**
  String get isecSynopsis;

  /// No description provided for @isecNoSynopsis.
  ///
  /// In en, this message translates to:
  /// **'No synopsis available'**
  String get isecNoSynopsis;

  /// No description provided for @isecStatus.
  ///
  /// In en, this message translates to:
  /// **'Status:'**
  String get isecStatus;

  /// No description provided for @isecDuration.
  ///
  /// In en, this message translates to:
  /// **'Duration:'**
  String get isecDuration;

  /// No description provided for @isecStudios.
  ///
  /// In en, this message translates to:
  /// **'Studios:'**
  String get isecStudios;

  /// No description provided for @isecAirStart.
  ///
  /// In en, this message translates to:
  /// **'Air start'**
  String get isecAirStart;

  /// No description provided for @isecAirEnd.
  ///
  /// In en, this message translates to:
  /// **'Air end'**
  String get isecAirEnd;

  /// No description provided for @isecGenres.
  ///
  /// In en, this message translates to:
  /// **'Genres'**
  String get isecGenres;

  /// No description provided for @isecTags.
  ///
  /// In en, this message translates to:
  /// **'Tags'**
  String get isecTags;

  /// No description provided for @isecRecommended.
  ///
  /// In en, this message translates to:
  /// **'Recommended'**
  String get isecRecommended;

  /// No description provided for @wsLoadingEpisodes.
  ///
  /// In en, this message translates to:
  /// **'Loading episodes...'**
  String get wsLoadingEpisodes;

  /// No description provided for @wsEpisodes.
  ///
  /// In en, this message translates to:
  /// **'Episodes'**
  String get wsEpisodes;

  /// No description provided for @wsPreviousPage.
  ///
  /// In en, this message translates to:
  /// **'Previous page'**
  String get wsPreviousPage;

  /// No description provided for @wsSelectEpisodeRange.
  ///
  /// In en, this message translates to:
  /// **'Select Episode Range'**
  String get wsSelectEpisodeRange;

  /// No description provided for @wsNextPage.
  ///
  /// In en, this message translates to:
  /// **'Next page'**
  String get wsNextPage;

  /// No description provided for @wsNoEpisodesFound.
  ///
  /// In en, this message translates to:
  /// **'No episodes found'**
  String get wsNoEpisodesFound;

  /// No description provided for @wsTryChangingSource.
  ///
  /// In en, this message translates to:
  /// **'Try changing the source or using manual search'**
  String get wsTryChangingSource;

  /// No description provided for @wsDub.
  ///
  /// In en, this message translates to:
  /// **'dub'**
  String get wsDub;

  /// No description provided for @wsSub.
  ///
  /// In en, this message translates to:
  /// **'sub'**
  String get wsSub;

  /// No description provided for @wsPreferDubs.
  ///
  /// In en, this message translates to:
  /// **'prefer dubs'**
  String get wsPreferDubs;

  /// No description provided for @wsPreferSubs.
  ///
  /// In en, this message translates to:
  /// **'prefer subs'**
  String get wsPreferSubs;

  /// No description provided for @wsListView.
  ///
  /// In en, this message translates to:
  /// **'List view'**
  String get wsListView;

  /// No description provided for @wsGridView.
  ///
  /// In en, this message translates to:
  /// **'Grid view'**
  String get wsGridView;

  /// No description provided for @wsCompactGrid.
  ///
  /// In en, this message translates to:
  /// **'Compact grid'**
  String get wsCompactGrid;

  /// No description provided for @sbSearching.
  ///
  /// In en, this message translates to:
  /// **'Searching... '**
  String get sbSearching;

  /// No description provided for @sbMatchingTitleFound.
  ///
  /// In en, this message translates to:
  /// **'Matching title found'**
  String get sbMatchingTitleFound;

  /// No description provided for @sbMatchingTitleNotFound.
  ///
  /// In en, this message translates to:
  /// **'Matching title not found'**
  String get sbMatchingTitleNotFound;

  /// No description provided for @sbSelectSource.
  ///
  /// In en, this message translates to:
  /// **'Select Source'**
  String get sbSelectSource;

  /// No description provided for @sbSourceStatus.
  ///
  /// In en, this message translates to:
  /// **'Source Status'**
  String get sbSourceStatus;

  /// No description provided for @sbManualSearch.
  ///
  /// In en, this message translates to:
  /// **'Manual Search'**
  String get sbManualSearch;

  /// No description provided for @sbManualSearchHint.
  ///
  /// In en, this message translates to:
  /// **'Use manual search if automatic matching fails'**
  String get sbManualSearchHint;

  /// No description provided for @sbSourceSelection.
  ///
  /// In en, this message translates to:
  /// **'Source Selection'**
  String get sbSourceSelection;

  /// No description provided for @sbMatched.
  ///
  /// In en, this message translates to:
  /// **'Matched'**
  String get sbMatched;

  /// No description provided for @sbNotMatched.
  ///
  /// In en, this message translates to:
  /// **'Not Matched'**
  String get sbNotMatched;

  /// No description provided for @sbSearchingStatus.
  ///
  /// In en, this message translates to:
  /// **'Searching'**
  String get sbSearchingStatus;

  /// No description provided for @cbContinueWatching.
  ///
  /// In en, this message translates to:
  /// **'Continue Watching'**
  String get cbContinueWatching;

  /// No description provided for @cbContinue.
  ///
  /// In en, this message translates to:
  /// **'Continue'**
  String get cbContinue;

  /// No description provided for @cbStart.
  ///
  /// In en, this message translates to:
  /// **'Start'**
  String get cbStart;

  /// No description provided for @cbEpisodeNumber.
  ///
  /// In en, this message translates to:
  /// **'Episode {number}'**
  String cbEpisodeNumber(int number);

  /// No description provided for @cbYourProgress.
  ///
  /// In en, this message translates to:
  /// **'Your Progress'**
  String get cbYourProgress;

  /// No description provided for @cbContinueEpisode.
  ///
  /// In en, this message translates to:
  /// **'Continue Episode {number}'**
  String cbContinueEpisode(int number);

  /// No description provided for @cbYourProgressLower.
  ///
  /// In en, this message translates to:
  /// **'Your progress'**
  String get cbYourProgressLower;

  /// No description provided for @watchServerDenied403.
  ///
  /// In en, this message translates to:
  /// **'Server denied access (403). Trying another server...'**
  String get watchServerDenied403;

  /// No description provided for @watchPlaybackFailed.
  ///
  /// In en, this message translates to:
  /// **'Failed to play the video. Trying another server...'**
  String get watchPlaybackFailed;

  /// No description provided for @watchNoOtherServers.
  ///
  /// In en, this message translates to:
  /// **'No other servers are available for this episode.'**
  String get watchNoOtherServers;

  /// No description provided for @watchSwitchedToServer.
  ///
  /// In en, this message translates to:
  /// **'Switched to server {server}'**
  String watchSwitchedToServer(String server);

  /// No description provided for @watchDownloadingEpisode.
  ///
  /// In en, this message translates to:
  /// **'Downloading episode to your downloads folder'**
  String get watchDownloadingEpisode;

  /// No description provided for @wssLoadingDescription.
  ///
  /// In en, this message translates to:
  /// **'Loading description...'**
  String get wssLoadingDescription;

  /// No description provided for @wssClose.
  ///
  /// In en, this message translates to:
  /// **'Close'**
  String get wssClose;

  /// No description provided for @wssReadMore.
  ///
  /// In en, this message translates to:
  /// **'...read more'**
  String get wssReadMore;

  /// No description provided for @wssShareText.
  ///
  /// In en, this message translates to:
  /// **'Watch {title} on Nova{link}'**
  String wssShareText(String title, String link);

  /// No description provided for @wssShare.
  ///
  /// In en, this message translates to:
  /// **'Share'**
  String get wssShare;

  /// No description provided for @wssDownload.
  ///
  /// In en, this message translates to:
  /// **'Download'**
  String get wssDownload;

  /// No description provided for @wssCommentSendFailed.
  ///
  /// In en, this message translates to:
  /// **'Comment failed to send: {error}'**
  String wssCommentSendFailed(String error);

  /// No description provided for @wssComments.
  ///
  /// In en, this message translates to:
  /// **'Comments'**
  String get wssComments;

  /// No description provided for @wssSocialUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Social features are unavailable'**
  String get wssSocialUnavailable;

  /// No description provided for @wssNoComments.
  ///
  /// In en, this message translates to:
  /// **'No comments yet. Be the first!'**
  String get wssNoComments;

  /// No description provided for @wssCommentAuthorYou.
  ///
  /// In en, this message translates to:
  /// **'{nickname} (you)'**
  String wssCommentAuthorYou(String nickname);

  /// No description provided for @wssJustNow.
  ///
  /// In en, this message translates to:
  /// **'just now'**
  String get wssJustNow;

  /// No description provided for @wssMinutesShort.
  ///
  /// In en, this message translates to:
  /// **'{count}m'**
  String wssMinutesShort(int count);

  /// No description provided for @wssHoursShort.
  ///
  /// In en, this message translates to:
  /// **'{count}h'**
  String wssHoursShort(int count);

  /// No description provided for @wssDaysShort.
  ///
  /// In en, this message translates to:
  /// **'{count}d'**
  String wssDaysShort(int count);

  /// No description provided for @wssWeeksShort.
  ///
  /// In en, this message translates to:
  /// **'{count}w'**
  String wssWeeksShort(int count);

  /// No description provided for @wssCommentHint.
  ///
  /// In en, this message translates to:
  /// **'Write a comment...'**
  String get wssCommentHint;

  /// No description provided for @wssRecommendedForYou.
  ///
  /// In en, this message translates to:
  /// **'Recommended for you'**
  String get wssRecommendedForYou;

  /// No description provided for @wssNoRecommendations.
  ///
  /// In en, this message translates to:
  /// **'No recommendations for this title yet'**
  String get wssNoRecommendations;

  /// No description provided for @ccSelectServer.
  ///
  /// In en, this message translates to:
  /// **'Select Server'**
  String get ccSelectServer;

  /// No description provided for @ccBackup.
  ///
  /// In en, this message translates to:
  /// **'backup'**
  String get ccBackup;

  /// No description provided for @sssBackup.
  ///
  /// In en, this message translates to:
  /// **'backup'**
  String get sssBackup;

  /// No description provided for @sssSelectServer.
  ///
  /// In en, this message translates to:
  /// **'Select Server'**
  String get sssSelectServer;

  /// No description provided for @sssEpisodeNumber.
  ///
  /// In en, this message translates to:
  /// **'Episode {number}'**
  String sssEpisodeNumber(int number);

  /// No description provided for @sssEmptyServers.
  ///
  /// In en, this message translates to:
  /// **'Woah! empty list of servers!'**
  String get sssEmptyServers;

  /// No description provided for @sssDownloadingEpisode.
  ///
  /// In en, this message translates to:
  /// **'Downloading the episode to your downloads folder'**
  String get sssDownloadingEpisode;

  /// No description provided for @msSearchLabel.
  ///
  /// In en, this message translates to:
  /// **'search'**
  String get msSearchLabel;

  /// No description provided for @msNoResults.
  ///
  /// In en, this message translates to:
  /// **'No Results!'**
  String get msNoResults;

  /// No description provided for @mlsUpdateProgress.
  ///
  /// In en, this message translates to:
  /// **'Update Progress'**
  String get mlsUpdateProgress;

  /// No description provided for @mlsStatus.
  ///
  /// In en, this message translates to:
  /// **'Status'**
  String get mlsStatus;

  /// No description provided for @mlsRemoved.
  ///
  /// In en, this message translates to:
  /// **'REMOVED'**
  String get mlsRemoved;

  /// No description provided for @mlsProgress.
  ///
  /// In en, this message translates to:
  /// **'Progress'**
  String get mlsProgress;

  /// No description provided for @mlsOfCount.
  ///
  /// In en, this message translates to:
  /// **'of {count}'**
  String mlsOfCount(int count);

  /// No description provided for @mlsCancel.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get mlsCancel;

  /// No description provided for @mlsSave.
  ///
  /// In en, this message translates to:
  /// **'Save'**
  String get mlsSave;

  /// No description provided for @mlsEntryDeleted.
  ///
  /// In en, this message translates to:
  /// **'Entry deleted!'**
  String get mlsEntryDeleted;

  /// No description provided for @mlsListUpdated.
  ///
  /// In en, this message translates to:
  /// **'The list has been updated!'**
  String get mlsListUpdated;

  /// No description provided for @usIssueDownloading.
  ///
  /// In en, this message translates to:
  /// **'There was an issue downloading the update.'**
  String get usIssueDownloading;

  /// No description provided for @usUpdateAvailable.
  ///
  /// In en, this message translates to:
  /// **'Update Available'**
  String get usUpdateAvailable;

  /// No description provided for @usBeta.
  ///
  /// In en, this message translates to:
  /// **'beta'**
  String get usBeta;

  /// No description provided for @usStable.
  ///
  /// In en, this message translates to:
  /// **'stable'**
  String get usStable;

  /// No description provided for @usOpenInBrowser.
  ///
  /// In en, this message translates to:
  /// **'Open In Browser'**
  String get usOpenInBrowser;

  /// No description provided for @usDownload.
  ///
  /// In en, this message translates to:
  /// **'Download'**
  String get usDownload;

  /// No description provided for @usDownloading.
  ///
  /// In en, this message translates to:
  /// **'Downloading... {percent}%'**
  String usDownloading(int percent);

  /// No description provided for @usInstall.
  ///
  /// In en, this message translates to:
  /// **'Install'**
  String get usInstall;

  /// No description provided for @tabTerbaru.
  ///
  /// In en, this message translates to:
  /// **'Recent'**
  String get tabTerbaru;

  /// No description provided for @tabTerbaruEpisodes.
  ///
  /// In en, this message translates to:
  /// **'New Episodes'**
  String get tabTerbaruEpisodes;

  /// No description provided for @tabTerbaruAnime.
  ///
  /// In en, this message translates to:
  /// **'New Anime'**
  String get tabTerbaruAnime;

  /// No description provided for @tabTerbaruManga.
  ///
  /// In en, this message translates to:
  /// **'New Manga'**
  String get tabTerbaruManga;

  /// No description provided for @stateOffline.
  ///
  /// In en, this message translates to:
  /// **'No internet connection.'**
  String get stateOffline;

  /// No description provided for @stateOfflineSub.
  ///
  /// In en, this message translates to:
  /// **'Schedule unavailable.'**
  String get stateOfflineSub;

  /// No description provided for @stateOfflineTitle.
  ///
  /// In en, this message translates to:
  /// **'You\'re Offline'**
  String get stateOfflineTitle;

  /// No description provided for @stateOfflineGenericSub.
  ///
  /// In en, this message translates to:
  /// **'Check your connection and try again.'**
  String get stateOfflineGenericSub;

  /// No description provided for @stateErrorGeneric.
  ///
  /// In en, this message translates to:
  /// **'Something went wrong'**
  String get stateErrorGeneric;

  /// No description provided for @btnRetryGeneric.
  ///
  /// In en, this message translates to:
  /// **'Retry'**
  String get btnRetryGeneric;

  /// No description provided for @stateOfflineCacheAlert.
  ///
  /// In en, this message translates to:
  /// **'You are offline. Showing cached local data.'**
  String get stateOfflineCacheAlert;

  /// No description provided for @stateError.
  ///
  /// In en, this message translates to:
  /// **'Failed to load recent updates'**
  String get stateError;

  /// No description provided for @stateEmpty.
  ///
  /// In en, this message translates to:
  /// **'No data available'**
  String get stateEmpty;

  /// No description provided for @stateEndOfList.
  ///
  /// In en, this message translates to:
  /// **'You\'ve reached the end'**
  String get stateEndOfList;

  /// No description provided for @btnRetry.
  ///
  /// In en, this message translates to:
  /// **'Retry.'**
  String get btnRetry;

  /// No description provided for @tabJadwal.
  ///
  /// In en, this message translates to:
  /// **'Schedule'**
  String get tabJadwal;

  /// No description provided for @stateErrorJadwal.
  ///
  /// In en, this message translates to:
  /// **'Failed to load schedule.'**
  String get stateErrorJadwal;

  /// No description provided for @stateEmptyJadwal.
  ///
  /// In en, this message translates to:
  /// **'No anime scheduled today.'**
  String get stateEmptyJadwal;

  /// No description provided for @labelAiringTime.
  ///
  /// In en, this message translates to:
  /// **'Airing {time}'**
  String labelAiringTime(String time);

  /// No description provided for @daysSenin.
  ///
  /// In en, this message translates to:
  /// **'Monday'**
  String get daysSenin;

  /// No description provided for @daysSelasa.
  ///
  /// In en, this message translates to:
  /// **'Tuesday'**
  String get daysSelasa;

  /// No description provided for @daysRabu.
  ///
  /// In en, this message translates to:
  /// **'Wednesday'**
  String get daysRabu;

  /// No description provided for @daysKamis.
  ///
  /// In en, this message translates to:
  /// **'Thursday'**
  String get daysKamis;

  /// No description provided for @daysJumat.
  ///
  /// In en, this message translates to:
  /// **'Friday'**
  String get daysJumat;

  /// No description provided for @daysSabtu.
  ///
  /// In en, this message translates to:
  /// **'Saturday'**
  String get daysSabtu;

  /// No description provided for @daysMinggu.
  ///
  /// In en, this message translates to:
  /// **'Sunday'**
  String get daysMinggu;

  /// No description provided for @subSelectorTitle.
  ///
  /// In en, this message translates to:
  /// **'Subtitle (Beta)'**
  String get subSelectorTitle;

  /// No description provided for @subSelectorTooltip.
  ///
  /// In en, this message translates to:
  /// **'Subtitle Settings'**
  String get subSelectorTooltip;

  /// No description provided for @subSelectorOff.
  ///
  /// In en, this message translates to:
  /// **'Off'**
  String get subSelectorOff;

  /// No description provided for @subSelectorUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Subtitles not available for this episode'**
  String get subSelectorUnavailable;

  /// No description provided for @subLoading.
  ///
  /// In en, this message translates to:
  /// **'Loading Subtitles...'**
  String get subLoading;

  /// No description provided for @subSettingsTitle.
  ///
  /// In en, this message translates to:
  /// **'Subtitle Settings'**
  String get subSettingsTitle;

  /// No description provided for @subSettingsDefaultLang.
  ///
  /// In en, this message translates to:
  /// **'Default Language'**
  String get subSettingsDefaultLang;

  /// No description provided for @subSettingsTextColor.
  ///
  /// In en, this message translates to:
  /// **'Text Color'**
  String get subSettingsTextColor;

  /// No description provided for @subSettingsStrokeColor.
  ///
  /// In en, this message translates to:
  /// **'Outline Color'**
  String get subSettingsStrokeColor;

  /// No description provided for @subSettingsBgColor.
  ///
  /// In en, this message translates to:
  /// **'Background Color'**
  String get subSettingsBgColor;

  /// No description provided for @subSettingsTextOpacity.
  ///
  /// In en, this message translates to:
  /// **'Text Opacity'**
  String get subSettingsTextOpacity;

  /// No description provided for @subSettingsOffset.
  ///
  /// In en, this message translates to:
  /// **'Speed Sync (Offset Delay)'**
  String get subSettingsOffset;

  /// No description provided for @badgeNew.
  ///
  /// In en, this message translates to:
  /// **'NEW'**
  String get badgeNew;

  /// No description provided for @labelAiringTimeAgo.
  ///
  /// In en, this message translates to:
  /// **'{time} ago'**
  String labelAiringTimeAgo(String time);

  /// No description provided for @labelAiringTimeHoursAgo.
  ///
  /// In en, this message translates to:
  /// **'{count} hours ago'**
  String labelAiringTimeHoursAgo(int count);

  /// No description provided for @labelAiringTimeMinutesAgo.
  ///
  /// In en, this message translates to:
  /// **'{count} minutes ago'**
  String labelAiringTimeMinutesAgo(int count);

  /// No description provided for @labelAiringTimeJustNow.
  ///
  /// In en, this message translates to:
  /// **'Just now'**
  String get labelAiringTimeJustNow;

  /// No description provided for @labelAiringTimeDaysAgo.
  ///
  /// In en, this message translates to:
  /// **'{count} days ago'**
  String labelAiringTimeDaysAgo(int count);

  /// No description provided for @labelAiringTimeYesterday.
  ///
  /// In en, this message translates to:
  /// **'Yesterday'**
  String get labelAiringTimeYesterday;

  /// No description provided for @betaAnnouncementTitle.
  ///
  /// In en, this message translates to:
  /// **'Beta Version Announcement'**
  String get betaAnnouncementTitle;

  /// No description provided for @betaAnnouncementBody.
  ///
  /// In en, this message translates to:
  /// **'This application is in the Beta stage and active development. You may encounter bugs or instability. Your feedback and bug reports are highly appreciated to help improve future releases.'**
  String get betaAnnouncementBody;

  /// No description provided for @betaAnnouncementContinue.
  ///
  /// In en, this message translates to:
  /// **'Continue'**
  String get betaAnnouncementContinue;

  /// No description provided for @betaAnnouncementDontShow.
  ///
  /// In en, this message translates to:
  /// **'Don\'t Show Again'**
  String get betaAnnouncementDontShow;

  /// No description provided for @betaAnnouncementLearnMore.
  ///
  /// In en, this message translates to:
  /// **'Learn More'**
  String get betaAnnouncementLearnMore;

  /// No description provided for @genresSearchPlaceholder.
  ///
  /// In en, this message translates to:
  /// **'Search genres...'**
  String get genresSearchPlaceholder;

  /// No description provided for @genresNoResults.
  ///
  /// In en, this message translates to:
  /// **'No genres found'**
  String get genresNoResults;

  /// No description provided for @genresSortAlphabeticalAsc.
  ///
  /// In en, this message translates to:
  /// **'Alphabetical (A-Z)'**
  String get genresSortAlphabeticalAsc;

  /// No description provided for @genresSortAlphabeticalDesc.
  ///
  /// In en, this message translates to:
  /// **'Alphabetical (Z-A)'**
  String get genresSortAlphabeticalDesc;

  /// No description provided for @genresErrorLoading.
  ///
  /// In en, this message translates to:
  /// **'Failed to load genres. Please check your connection and try again.'**
  String get genresErrorLoading;

  /// No description provided for @genresRetry.
  ///
  /// In en, this message translates to:
  /// **'Retry'**
  String get genresRetry;

  /// No description provided for @genreAnimeListTitle.
  ///
  /// In en, this message translates to:
  /// **'{genre} Anime'**
  String genreAnimeListTitle(String genre);

  /// No description provided for @genreAnimeNoResults.
  ///
  /// In en, this message translates to:
  /// **'No anime found in this genre'**
  String get genreAnimeNoResults;

  /// No description provided for @sortTrending.
  ///
  /// In en, this message translates to:
  /// **'Trending'**
  String get sortTrending;

  /// No description provided for @sortPopularity.
  ///
  /// In en, this message translates to:
  /// **'Popularity'**
  String get sortPopularity;

  /// No description provided for @sortScore.
  ///
  /// In en, this message translates to:
  /// **'Average Score'**
  String get sortScore;

  /// No description provided for @sortNewest.
  ///
  /// In en, this message translates to:
  /// **'Newest Release'**
  String get sortNewest;

  /// No description provided for @comingSoonTitle.
  ///
  /// In en, this message translates to:
  /// **'Coming Soon'**
  String get comingSoonTitle;

  /// No description provided for @comingSoonBadge.
  ///
  /// In en, this message translates to:
  /// **'Coming Soon'**
  String get comingSoonBadge;

  /// No description provided for @comingSoonMangaDescription.
  ///
  /// In en, this message translates to:
  /// **'The Manga feature is still under development and will be available in a future update. Stay tuned!'**
  String get comingSoonMangaDescription;

  /// No description provided for @comingSoonMangaSnackBar.
  ///
  /// In en, this message translates to:
  /// **'Manga feature is coming soon. Stay tuned for the next update!'**
  String get comingSoonMangaSnackBar;

  /// No description provided for @audioSettingsTitle.
  ///
  /// In en, this message translates to:
  /// **'Audio Output Settings'**
  String get audioSettingsTitle;

  /// No description provided for @audioDevice.
  ///
  /// In en, this message translates to:
  /// **'Audio Output Device'**
  String get audioDevice;

  /// No description provided for @audioDeviceDefault.
  ///
  /// In en, this message translates to:
  /// **'Default Speaker'**
  String get audioDeviceDefault;

  /// No description provided for @audioDeviceFollowWindows.
  ///
  /// In en, this message translates to:
  /// **'Follow Windows Default Device'**
  String get audioDeviceFollowWindows;

  /// No description provided for @audioVolume.
  ///
  /// In en, this message translates to:
  /// **'Volume'**
  String get audioVolume;

  /// No description provided for @audioMute.
  ///
  /// In en, this message translates to:
  /// **'Mute Audio'**
  String get audioMute;

  /// No description provided for @audioSync.
  ///
  /// In en, this message translates to:
  /// **'Audio Sync Delay'**
  String get audioSync;

  /// No description provided for @audioResetDefault.
  ///
  /// In en, this message translates to:
  /// **'Reset to Default Device'**
  String get audioResetDefault;

  /// No description provided for @audioNoDevices.
  ///
  /// In en, this message translates to:
  /// **'No audio output devices found'**
  String get audioNoDevices;

  /// No description provided for @audioStatusDefault.
  ///
  /// In en, this message translates to:
  /// **'Default'**
  String get audioStatusDefault;

  /// No description provided for @audioStatusConnected.
  ///
  /// In en, this message translates to:
  /// **'Connected'**
  String get audioStatusConnected;

  /// No description provided for @audioStatusDisconnected.
  ///
  /// In en, this message translates to:
  /// **'Disconnected'**
  String get audioStatusDisconnected;

  /// No description provided for @audioToolTip.
  ///
  /// In en, this message translates to:
  /// **'Audio Settings'**
  String get audioToolTip;

  /// No description provided for @settingsAudio.
  ///
  /// In en, this message translates to:
  /// **'Audio & Sound'**
  String get settingsAudio;

  /// No description provided for @settingsAudioDesc.
  ///
  /// In en, this message translates to:
  /// **'Equalizer, sound profiles and audio effects'**
  String get settingsAudioDesc;

  /// No description provided for @audioFxTitle.
  ///
  /// In en, this message translates to:
  /// **'Nova Audio FX'**
  String get audioFxTitle;

  /// No description provided for @audioFxStatusWaitingPlayer.
  ///
  /// In en, this message translates to:
  /// **'Play a supported song or episode in Nova to apply these effects.'**
  String get audioFxStatusWaitingPlayer;

  /// No description provided for @audioFxStatusUnsupported.
  ///
  /// In en, this message translates to:
  /// **'This device does not support in-app audio effects. Use your system equalizer instead.'**
  String get audioFxStatusUnsupported;

  /// No description provided for @audioFxStatusFailed.
  ///
  /// In en, this message translates to:
  /// **'Some audio effects could not be applied: {reason}'**
  String audioFxStatusFailed(String reason);

  /// No description provided for @audioFxEnable.
  ///
  /// In en, this message translates to:
  /// **'Enable Audio FX'**
  String get audioFxEnable;

  /// No description provided for @audioFxEnableDesc.
  ///
  /// In en, this message translates to:
  /// **'Apply equalizer, profiles and effects to playback'**
  String get audioFxEnableDesc;

  /// No description provided for @audioFxProfiles.
  ///
  /// In en, this message translates to:
  /// **'Sound Profiles'**
  String get audioFxProfiles;

  /// No description provided for @audioFxProfileFlat.
  ///
  /// In en, this message translates to:
  /// **'Flat'**
  String get audioFxProfileFlat;

  /// No description provided for @audioFxProfileAnime.
  ///
  /// In en, this message translates to:
  /// **'Anime'**
  String get audioFxProfileAnime;

  /// No description provided for @audioFxProfileMovie.
  ///
  /// In en, this message translates to:
  /// **'Movie'**
  String get audioFxProfileMovie;

  /// No description provided for @audioFxProfileMusic.
  ///
  /// In en, this message translates to:
  /// **'Music'**
  String get audioFxProfileMusic;

  /// No description provided for @audioFxProfileGame.
  ///
  /// In en, this message translates to:
  /// **'Game'**
  String get audioFxProfileGame;

  /// No description provided for @audioFxProfileVoice.
  ///
  /// In en, this message translates to:
  /// **'Voice'**
  String get audioFxProfileVoice;

  /// No description provided for @audioFxSaveAsPreset.
  ///
  /// In en, this message translates to:
  /// **'Save current as preset'**
  String get audioFxSaveAsPreset;

  /// No description provided for @audioFxPresetNameHint.
  ///
  /// In en, this message translates to:
  /// **'Preset name'**
  String get audioFxPresetNameHint;

  /// No description provided for @audioFxDeletePreset.
  ///
  /// In en, this message translates to:
  /// **'Delete preset'**
  String get audioFxDeletePreset;

  /// No description provided for @audioFxEqualizer.
  ///
  /// In en, this message translates to:
  /// **'Equalizer'**
  String get audioFxEqualizer;

  /// No description provided for @audioFxBandCount.
  ///
  /// In en, this message translates to:
  /// **'Bands'**
  String get audioFxBandCount;

  /// No description provided for @audioFxPreamp.
  ///
  /// In en, this message translates to:
  /// **'Pre-amp'**
  String get audioFxPreamp;

  /// No description provided for @audioFxDialogue.
  ///
  /// In en, this message translates to:
  /// **'Dialogue Enhancement'**
  String get audioFxDialogue;

  /// No description provided for @audioFxDialogueDesc.
  ///
  /// In en, this message translates to:
  /// **'Boost voice clarity over effects and music'**
  String get audioFxDialogueDesc;

  /// No description provided for @audioFxVirtualizer.
  ///
  /// In en, this message translates to:
  /// **'Virtualizer'**
  String get audioFxVirtualizer;

  /// No description provided for @audioFxVirtualizerDesc.
  ///
  /// In en, this message translates to:
  /// **'Widen the soundstage on stereo headphones'**
  String get audioFxVirtualizerDesc;

  /// No description provided for @audioFxDeviceMemory.
  ///
  /// In en, this message translates to:
  /// **'Per-device sound memory'**
  String get audioFxDeviceMemory;

  /// No description provided for @audioFxDeviceMemoryDesc.
  ///
  /// In en, this message translates to:
  /// **'Remember and restore settings for each audio device'**
  String get audioFxDeviceMemoryDesc;

  /// No description provided for @audioFxSavedDevices.
  ///
  /// In en, this message translates to:
  /// **'Saved devices'**
  String get audioFxSavedDevices;

  /// No description provided for @audioFxForgetDevice.
  ///
  /// In en, this message translates to:
  /// **'Forget'**
  String get audioFxForgetDevice;

  /// No description provided for @audioFxAutoProfile.
  ///
  /// In en, this message translates to:
  /// **'Auto profile by content'**
  String get audioFxAutoProfile;

  /// No description provided for @audioFxAutoProfileDesc.
  ///
  /// In en, this message translates to:
  /// **'Switch to Movie or Music profile automatically'**
  String get audioFxAutoProfileDesc;

  /// No description provided for @audioFxActiveDevice.
  ///
  /// In en, this message translates to:
  /// **'Active device'**
  String get audioFxActiveDevice;

  /// No description provided for @audioFxActiveProfile.
  ///
  /// In en, this message translates to:
  /// **'Active profile'**
  String get audioFxActiveProfile;

  /// No description provided for @audioFxCustomProfile.
  ///
  /// In en, this message translates to:
  /// **'Custom'**
  String get audioFxCustomProfile;

  /// No description provided for @audioFxStereoNote.
  ///
  /// In en, this message translates to:
  /// **'Virtualizer downmixes surround audio to stereo'**
  String get audioFxStereoNote;

  /// No description provided for @audioFxNotAtmos.
  ///
  /// In en, this message translates to:
  /// **'Audio FX uses standard audio effects, not Dolby Atmos. Atmos requires compatible firmware, content and audio output.'**
  String get audioFxNotAtmos;

  /// No description provided for @audioFxLimitedMode.
  ///
  /// In en, this message translates to:
  /// **'Limited audio effect support on this device'**
  String get audioFxLimitedMode;

  /// No description provided for @audioFxToolTip.
  ///
  /// In en, this message translates to:
  /// **'Audio FX'**
  String get audioFxToolTip;

  /// No description provided for @audioFxResetAll.
  ///
  /// In en, this message translates to:
  /// **'Reset Audio & Sound'**
  String get audioFxResetAll;

  /// No description provided for @audioFxResetDone.
  ///
  /// In en, this message translates to:
  /// **'Audio settings reset'**
  String get audioFxResetDone;

  /// No description provided for @audioFxPresetSaved.
  ///
  /// In en, this message translates to:
  /// **'Preset saved'**
  String get audioFxPresetSaved;

  /// No description provided for @audioFxOff.
  ///
  /// In en, this message translates to:
  /// **'Off'**
  String get audioFxOff;

  /// No description provided for @audioFxOn.
  ///
  /// In en, this message translates to:
  /// **'On'**
  String get audioFxOn;

  /// No description provided for @settingsGroupAccount.
  ///
  /// In en, this message translates to:
  /// **'Account & Customization'**
  String get settingsGroupAccount;

  /// No description provided for @settingsGroupPreferences.
  ///
  /// In en, this message translates to:
  /// **'Preferences & Media'**
  String get settingsGroupPreferences;

  /// No description provided for @appIconTitle.
  ///
  /// In en, this message translates to:
  /// **'App Icon'**
  String get appIconTitle;

  /// No description provided for @appIconDescription.
  ///
  /// In en, this message translates to:
  /// **'Choose how Nova looks on your home screen.'**
  String get appIconDescription;

  /// No description provided for @appIconDefault.
  ///
  /// In en, this message translates to:
  /// **'Default'**
  String get appIconDefault;

  /// No description provided for @appIconPreview.
  ///
  /// In en, this message translates to:
  /// **'Home screen preview'**
  String get appIconPreview;

  /// No description provided for @appIconApply.
  ///
  /// In en, this message translates to:
  /// **'Apply Icon'**
  String get appIconApply;

  /// No description provided for @appIconRestore.
  ///
  /// In en, this message translates to:
  /// **'Restore Default'**
  String get appIconRestore;

  /// No description provided for @appIconSubscriberOnly.
  ///
  /// In en, this message translates to:
  /// **'Preview any icon. You need Nova Premium to use a locked icon.'**
  String get appIconSubscriberOnly;

  /// No description provided for @appIconSubscriberActive.
  ///
  /// In en, this message translates to:
  /// **'Nova Premium is active. All icons are available.'**
  String get appIconSubscriberActive;

  /// No description provided for @appIconApplied.
  ///
  /// In en, this message translates to:
  /// **'Currently in use'**
  String get appIconApplied;

  /// No description provided for @appIconApplying.
  ///
  /// In en, this message translates to:
  /// **'Changing icon…'**
  String get appIconApplying;

  /// No description provided for @appIconChanged.
  ///
  /// In en, this message translates to:
  /// **'App Icon Updated'**
  String get appIconChanged;

  /// No description provided for @appIconChangedBody.
  ///
  /// In en, this message translates to:
  /// **'Your new Nova icon has been applied.'**
  String get appIconChangedBody;

  /// No description provided for @appIconExpired.
  ///
  /// In en, this message translates to:
  /// **'Premium expired'**
  String get appIconExpired;

  /// No description provided for @appIconRestored.
  ///
  /// In en, this message translates to:
  /// **'Your app icon has been restored to default.'**
  String get appIconRestored;

  /// No description provided for @appIconUnsupported.
  ///
  /// In en, this message translates to:
  /// **'This device doesn’t support changing the app icon.'**
  String get appIconUnsupported;

  /// No description provided for @appIconVerifyFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not verify your subscription. Connect to the internet and try again.'**
  String get appIconVerifyFailed;

  /// No description provided for @appIconApplyFailed.
  ///
  /// In en, this message translates to:
  /// **'The icon could not be changed. Your current icon has been kept.'**
  String get appIconApplyFailed;

  /// No description provided for @appIconLoadFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not load the launcher icon. Try again.'**
  String get appIconLoadFailed;

  /// No description provided for @appIconNativeRequired.
  ///
  /// In en, this message translates to:
  /// **'This app version does not include the icon switcher yet.'**
  String get appIconNativeRequired;

  /// No description provided for @appIconChecking.
  ///
  /// In en, this message translates to:
  /// **'Checking subscription…'**
  String get appIconChecking;

  /// No description provided for @appIconSubscribe.
  ///
  /// In en, this message translates to:
  /// **'View Nova Premium'**
  String get appIconSubscribe;

  /// No description provided for @appIconLocked.
  ///
  /// In en, this message translates to:
  /// **'Locked, requires Nova Premium'**
  String get appIconLocked;

  /// No description provided for @settingsGroupSystem.
  ///
  /// In en, this message translates to:
  /// **'System & Info'**
  String get settingsGroupSystem;

  /// No description provided for @settingsSearchHint.
  ///
  /// In en, this message translates to:
  /// **'Search settings...'**
  String get settingsSearchHint;

  /// No description provided for @settingsSearchEmpty.
  ///
  /// In en, this message translates to:
  /// **'No settings match your search'**
  String get settingsSearchEmpty;

  /// No description provided for @settingsBackToApp.
  ///
  /// In en, this message translates to:
  /// **'Back to app'**
  String get settingsBackToApp;

  /// No description provided for @settingsMessages.
  ///
  /// In en, this message translates to:
  /// **'Messages'**
  String get settingsMessages;

  /// No description provided for @settingsMessagesDesc.
  ///
  /// In en, this message translates to:
  /// **'Chat with other users'**
  String get settingsMessagesDesc;

  /// No description provided for @settingsAnimeRequest.
  ///
  /// In en, this message translates to:
  /// **'Anime Request'**
  String get settingsAnimeRequest;

  /// No description provided for @settingsAnimeRequestDesc.
  ///
  /// In en, this message translates to:
  /// **'Request new anime and vote on other requests'**
  String get settingsAnimeRequestDesc;

  /// No description provided for @settingsProfiles.
  ///
  /// In en, this message translates to:
  /// **'Profiles'**
  String get settingsProfiles;

  /// No description provided for @settingsProfilesDesc.
  ///
  /// In en, this message translates to:
  /// **'Customize your community profile'**
  String get settingsProfilesDesc;

  /// No description provided for @uiVisualCustomization.
  ///
  /// In en, this message translates to:
  /// **'Visual Customization'**
  String get uiVisualCustomization;

  /// No description provided for @uiAdditionalEnhancements.
  ///
  /// In en, this message translates to:
  /// **'Additional Enhancements'**
  String get uiAdditionalEnhancements;

  /// No description provided for @genDownloadsProviders.
  ///
  /// In en, this message translates to:
  /// **'Downloads & Providers'**
  String get genDownloadsProviders;

  /// No description provided for @genSystemDiagnostics.
  ///
  /// In en, this message translates to:
  /// **'System & Diagnostics'**
  String get genSystemDiagnostics;

  /// No description provided for @genShowErrorsDesc2.
  ///
  /// In en, this message translates to:
  /// **'Display diagnostic errors in playback interface'**
  String get genShowErrorsDesc2;

  /// No description provided for @pbControlsGestures.
  ///
  /// In en, this message translates to:
  /// **'Controls & Gestures'**
  String get pbControlsGestures;

  /// No description provided for @stgInMemoryImageCacheDesc.
  ///
  /// In en, this message translates to:
  /// **'Current RAM usage of loaded images'**
  String get stgInMemoryImageCacheDesc;

  /// No description provided for @stgAutoClearCacheOnExitDesc.
  ///
  /// In en, this message translates to:
  /// **'Clear temporary images automatically on app exit'**
  String get stgAutoClearCacheOnExitDesc;

  /// No description provided for @epTitle.
  ///
  /// In en, this message translates to:
  /// **'Edit Profile'**
  String get epTitle;

  /// No description provided for @epSaveChanges.
  ///
  /// In en, this message translates to:
  /// **'Save changes'**
  String get epSaveChanges;

  /// No description provided for @epReset.
  ///
  /// In en, this message translates to:
  /// **'Reset'**
  String get epReset;

  /// No description provided for @epResetQuestion.
  ///
  /// In en, this message translates to:
  /// **'Reset your changes?'**
  String get epResetQuestion;

  /// No description provided for @epDiscard.
  ///
  /// In en, this message translates to:
  /// **'Discard'**
  String get epDiscard;

  /// No description provided for @epDiscardQuestion.
  ///
  /// In en, this message translates to:
  /// **'Discard unsaved changes?'**
  String get epDiscardQuestion;

  /// No description provided for @epDiscardDetail.
  ///
  /// In en, this message translates to:
  /// **'You’ll lose the edits made since your last save.'**
  String get epDiscardDetail;

  /// No description provided for @epShowStatus.
  ///
  /// In en, this message translates to:
  /// **'Show status on profile'**
  String get epShowStatus;

  /// No description provided for @epShowLinks.
  ///
  /// In en, this message translates to:
  /// **'Show links on profile'**
  String get epShowLinks;

  /// No description provided for @epPrivateHint.
  ///
  /// In en, this message translates to:
  /// **'Only you can see hidden details in this editor.'**
  String get epPrivateHint;

  /// No description provided for @epLoadFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn’t load your profile. Check your connection and try again.'**
  String get epLoadFailed;

  /// No description provided for @epLinkHint.
  ///
  /// In en, this message translates to:
  /// **'Add up to three HTTPS links. These links don’t verify account ownership or sync activity.'**
  String get epLinkHint;

  /// No description provided for @epLinkInvalid.
  ///
  /// In en, this message translates to:
  /// **'Enter a valid public https:// address.'**
  String get epLinkInvalid;

  /// No description provided for @epLinkDuplicate.
  ///
  /// In en, this message translates to:
  /// **'You already added this link.'**
  String get epLinkDuplicate;

  /// No description provided for @epAddLink.
  ///
  /// In en, this message translates to:
  /// **'Add link'**
  String get epAddLink;

  /// No description provided for @epProfileTheme.
  ///
  /// In en, this message translates to:
  /// **'Profile theme'**
  String get epProfileTheme;

  /// No description provided for @epAvatarStyle.
  ///
  /// In en, this message translates to:
  /// **'Avatar decoration'**
  String get epAvatarStyle;

  /// No description provided for @epCropHint.
  ///
  /// In en, this message translates to:
  /// **'Drag to reposition. Pinch or use the slider to zoom.'**
  String get epCropHint;

  /// No description provided for @epZoom.
  ///
  /// In en, this message translates to:
  /// **'Zoom'**
  String get epZoom;

  /// No description provided for @epMoveLeft.
  ///
  /// In en, this message translates to:
  /// **'Move crop left'**
  String get epMoveLeft;

  /// No description provided for @epMoveRight.
  ///
  /// In en, this message translates to:
  /// **'Move crop right'**
  String get epMoveRight;

  /// No description provided for @epMoveUp.
  ///
  /// In en, this message translates to:
  /// **'Move crop up'**
  String get epMoveUp;

  /// No description provided for @epMoveDown.
  ///
  /// In en, this message translates to:
  /// **'Move crop down'**
  String get epMoveDown;

  /// No description provided for @epImageInvalid.
  ///
  /// In en, this message translates to:
  /// **'Choose an image under 20 MB with enough detail for the crop.'**
  String get epImageInvalid;

  /// No description provided for @epApplyFailed.
  ///
  /// In en, this message translates to:
  /// **'Some cosmetics weren’t applied. Review your selection and save again.'**
  String get epApplyFailed;

  /// No description provided for @epChangesConflict.
  ///
  /// In en, this message translates to:
  /// **'Your account changed. Reopen the editor to continue.'**
  String get epChangesConflict;

  /// No description provided for @epTextTooLong.
  ///
  /// In en, this message translates to:
  /// **'This text is too long. Try fewer characters.'**
  String get epTextTooLong;

  /// No description provided for @epIdentity.
  ///
  /// In en, this message translates to:
  /// **'Identity'**
  String get epIdentity;

  /// No description provided for @epDisplayName.
  ///
  /// In en, this message translates to:
  /// **'Display Name'**
  String get epDisplayName;

  /// No description provided for @epDisplayNameEmpty.
  ///
  /// In en, this message translates to:
  /// **'Display name cannot be blank or invisible characters only'**
  String get epDisplayNameEmpty;

  /// No description provided for @epDisplayNameTooLong.
  ///
  /// In en, this message translates to:
  /// **'Display name must be 24 characters or fewer'**
  String get epDisplayNameTooLong;

  /// No description provided for @epDisplayNameInvalid.
  ///
  /// In en, this message translates to:
  /// **'Display name contains characters that are not allowed'**
  String get epDisplayNameInvalid;

  /// No description provided for @epDisplayNameInappropriate.
  ///
  /// In en, this message translates to:
  /// **'That display name is not allowed'**
  String get epDisplayNameInappropriate;

  /// No description provided for @epMainProfile.
  ///
  /// In en, this message translates to:
  /// **'Main Profile'**
  String get epMainProfile;

  /// No description provided for @epPerServerProfiles.
  ///
  /// In en, this message translates to:
  /// **'Per-server Profiles'**
  String get epPerServerProfiles;

  /// No description provided for @epAddStatus.
  ///
  /// In en, this message translates to:
  /// **'Add Status'**
  String get epAddStatus;

  /// No description provided for @epBio.
  ///
  /// In en, this message translates to:
  /// **'Bio'**
  String get epBio;

  /// No description provided for @epAvatar.
  ///
  /// In en, this message translates to:
  /// **'Avatar'**
  String get epAvatar;

  /// No description provided for @epCosmetics.
  ///
  /// In en, this message translates to:
  /// **'Cosmetics'**
  String get epCosmetics;

  /// No description provided for @epCustomization.
  ///
  /// In en, this message translates to:
  /// **'More Customization'**
  String get epCustomization;

  /// No description provided for @epAvatarDecoration.
  ///
  /// In en, this message translates to:
  /// **'Profile Customization'**
  String get epAvatarDecoration;

  /// No description provided for @epProfileEffect.
  ///
  /// In en, this message translates to:
  /// **'Profile Effect'**
  String get epProfileEffect;

  /// No description provided for @epProfileFrame.
  ///
  /// In en, this message translates to:
  /// **'Profile Frame'**
  String get epProfileFrame;

  /// No description provided for @epNameplate.
  ///
  /// In en, this message translates to:
  /// **'Nameplate'**
  String get epNameplate;

  /// No description provided for @epServerTag.
  ///
  /// In en, this message translates to:
  /// **'Server Tag'**
  String get epServerTag;

  /// No description provided for @epLegacyUsername.
  ///
  /// In en, this message translates to:
  /// **'Legacy Username Badge'**
  String get epLegacyUsername;

  /// No description provided for @epLegacyUsernameDesc.
  ///
  /// In en, this message translates to:
  /// **'Display your old-style username on your profile.'**
  String get epLegacyUsernameDesc;

  /// No description provided for @epChangeAvatarDecoration.
  ///
  /// In en, this message translates to:
  /// **'Change Avatar Decoration'**
  String get epChangeAvatarDecoration;

  /// No description provided for @epChangeProfileEffect.
  ///
  /// In en, this message translates to:
  /// **'Change Profile Effect'**
  String get epChangeProfileEffect;

  /// No description provided for @epChangeProfileFrame.
  ///
  /// In en, this message translates to:
  /// **'Change Profile Frame'**
  String get epChangeProfileFrame;

  /// No description provided for @epChangeNameplate.
  ///
  /// In en, this message translates to:
  /// **'Change Nameplate'**
  String get epChangeNameplate;

  /// No description provided for @epChangeServerTag.
  ///
  /// In en, this message translates to:
  /// **'Change Server Tag'**
  String get epChangeServerTag;

  /// No description provided for @epShopHint.
  ///
  /// In en, this message translates to:
  /// **'Go to the Shop to buy and collect this item.'**
  String get epShopHint;

  /// No description provided for @epEquippedHint.
  ///
  /// In en, this message translates to:
  /// **'Tap to equip this item.'**
  String get epEquippedHint;

  /// No description provided for @epPremiumLocked.
  ///
  /// In en, this message translates to:
  /// **'Premium item — unlock it in the Shop.'**
  String get epPremiumLocked;

  /// No description provided for @epUnlock.
  ///
  /// In en, this message translates to:
  /// **'Unlock'**
  String get epUnlock;

  /// No description provided for @epUnlockCost.
  ///
  /// In en, this message translates to:
  /// **'Cost:'**
  String get epUnlockCost;

  /// No description provided for @epUnlocked.
  ///
  /// In en, this message translates to:
  /// **'Unlocked!'**
  String get epUnlocked;

  /// No description provided for @epNotEnoughOrbs.
  ///
  /// In en, this message translates to:
  /// **'Not enough Orbs.'**
  String get epNotEnoughOrbs;

  /// No description provided for @epUsername.
  ///
  /// In en, this message translates to:
  /// **'Username'**
  String get epUsername;

  /// No description provided for @epPronouns.
  ///
  /// In en, this message translates to:
  /// **'Pronouns'**
  String get epPronouns;

  /// No description provided for @epCountry.
  ///
  /// In en, this message translates to:
  /// **'Country'**
  String get epCountry;

  /// No description provided for @epAbout.
  ///
  /// In en, this message translates to:
  /// **'About'**
  String get epAbout;

  /// No description provided for @epStatus.
  ///
  /// In en, this message translates to:
  /// **'Status'**
  String get epStatus;

  /// No description provided for @epAboutMe.
  ///
  /// In en, this message translates to:
  /// **'About Me'**
  String get epAboutMe;

  /// No description provided for @epAppearanceSection.
  ///
  /// In en, this message translates to:
  /// **'Appearance'**
  String get epAppearanceSection;

  /// No description provided for @epChangeBanner.
  ///
  /// In en, this message translates to:
  /// **'Change Banner'**
  String get epChangeBanner;

  /// No description provided for @epUploadAvatar.
  ///
  /// In en, this message translates to:
  /// **'Upload Avatar Photo'**
  String get epUploadAvatar;

  /// No description provided for @epFontStyle.
  ///
  /// In en, this message translates to:
  /// **'Font Style'**
  String get epFontStyle;

  /// No description provided for @epNameStyle.
  ///
  /// In en, this message translates to:
  /// **'Name Style'**
  String get epNameStyle;

  /// No description provided for @epRoleBadge.
  ///
  /// In en, this message translates to:
  /// **'Role Badge'**
  String get epRoleBadge;

  /// No description provided for @epBadgeServerManaged.
  ///
  /// In en, this message translates to:
  /// **'Badges are awarded by the team and cannot be changed here.'**
  String get epBadgeServerManaged;

  /// No description provided for @epEditionBadge.
  ///
  /// In en, this message translates to:
  /// **'Edition Badge'**
  String get epEditionBadge;

  /// No description provided for @epProfileEffects.
  ///
  /// In en, this message translates to:
  /// **'Profile Effects'**
  String get epProfileEffects;

  /// No description provided for @epReplayPreview.
  ///
  /// In en, this message translates to:
  /// **'Replay Preview'**
  String get epReplayPreview;

  /// No description provided for @epParallax.
  ///
  /// In en, this message translates to:
  /// **'Parallax'**
  String get epParallax;

  /// No description provided for @epParallaxDetail.
  ///
  /// In en, this message translates to:
  /// **'Tilt the decorations as you touch or move the pointer.'**
  String get epParallaxDetail;

  /// No description provided for @epEffectSettings.
  ///
  /// In en, this message translates to:
  /// **'Profile animation'**
  String get epEffectSettings;

  /// No description provided for @epEffectSeconds.
  ///
  /// In en, this message translates to:
  /// **'{seconds} s'**
  String epEffectSeconds(int seconds);

  /// No description provided for @epEffectHint.
  ///
  /// In en, this message translates to:
  /// **'Choose an effect in Profile Customization. Save your profile to sync these animation settings.'**
  String get epEffectHint;

  /// No description provided for @epDecorations.
  ///
  /// In en, this message translates to:
  /// **'Decorations'**
  String get epDecorations;

  /// No description provided for @epDefault.
  ///
  /// In en, this message translates to:
  /// **'Default'**
  String get epDefault;

  /// No description provided for @epPreview.
  ///
  /// In en, this message translates to:
  /// **'Preview'**
  String get epPreview;

  /// No description provided for @epSave.
  ///
  /// In en, this message translates to:
  /// **'Save'**
  String get epSave;

  /// No description provided for @epSaving.
  ///
  /// In en, this message translates to:
  /// **'Saving...'**
  String get epSaving;

  /// No description provided for @epSaved.
  ///
  /// In en, this message translates to:
  /// **'Profile saved'**
  String get epSaved;

  /// No description provided for @epSaveFailed.
  ///
  /// In en, this message translates to:
  /// **'Failed to save profile, try again'**
  String get epSaveFailed;

  /// No description provided for @epImageFailed.
  ///
  /// In en, this message translates to:
  /// **'Failed to process image'**
  String get epImageFailed;

  /// No description provided for @epImagePickFailed.
  ///
  /// In en, this message translates to:
  /// **'Failed to pick image: {error}'**
  String epImagePickFailed(String error);

  /// No description provided for @msgWorkspaceTitle.
  ///
  /// In en, this message translates to:
  /// **'Messages'**
  String get msgWorkspaceTitle;

  /// No description provided for @msgUnsupportedTitle.
  ///
  /// In en, this message translates to:
  /// **'Messages lives on mobile for now'**
  String get msgUnsupportedTitle;

  /// No description provided for @msgUnsupportedBody.
  ///
  /// In en, this message translates to:
  /// **'Private chat relies on services that are currently only available in the Android and iOS app. Open Nova on your phone to chat — everything else keeps working here.'**
  String get msgUnsupportedBody;

  /// No description provided for @msgGuestTitle.
  ///
  /// In en, this message translates to:
  /// **'Sign in to use Messages'**
  String get msgGuestTitle;

  /// No description provided for @msgGuestBody.
  ///
  /// In en, this message translates to:
  /// **'Private chat is tied to your community account. Sign in first, then come back here to start chatting.'**
  String get msgGuestBody;

  /// No description provided for @msgSignInHint.
  ///
  /// In en, this message translates to:
  /// **'You can sign in from the Account section in Settings.'**
  String get msgSignInHint;

  /// No description provided for @msgLockedTitle.
  ///
  /// In en, this message translates to:
  /// **'Private chat is locked'**
  String get msgLockedTitle;

  /// No description provided for @msgLockedBody.
  ///
  /// In en, this message translates to:
  /// **'Your account role doesn\'t include access to private chat yet.'**
  String get msgLockedBody;

  /// No description provided for @msgLockedRolesLine.
  ///
  /// In en, this message translates to:
  /// **'Available for: Member, Beta Tester, Contributor, Moderator, Admin, Developer, Owner and Founder.'**
  String get msgLockedRolesLine;

  /// No description provided for @msgRecheckAccess.
  ///
  /// In en, this message translates to:
  /// **'Re-check access'**
  String get msgRecheckAccess;

  /// No description provided for @msgPreviewPhoto.
  ///
  /// In en, this message translates to:
  /// **'📷 Photo'**
  String get msgPreviewPhoto;

  /// No description provided for @msgPreviewVideo.
  ///
  /// In en, this message translates to:
  /// **'🎥 Video'**
  String get msgPreviewVideo;

  /// No description provided for @msgPreviewVoice.
  ///
  /// In en, this message translates to:
  /// **'🎤 Voice message'**
  String get msgPreviewVoice;

  /// No description provided for @msgPreviewGif.
  ///
  /// In en, this message translates to:
  /// **'🎬 GIF'**
  String get msgPreviewGif;

  /// No description provided for @msgPreviewSticker.
  ///
  /// In en, this message translates to:
  /// **'🩵 Sticker'**
  String get msgPreviewSticker;

  /// No description provided for @msgPreviewFile.
  ///
  /// In en, this message translates to:
  /// **'📎 File'**
  String get msgPreviewFile;

  /// No description provided for @msgPreviewDeleted.
  ///
  /// In en, this message translates to:
  /// **'Message deleted'**
  String get msgPreviewDeleted;

  /// No description provided for @msgTyping.
  ///
  /// In en, this message translates to:
  /// **'typing…'**
  String get msgTyping;

  /// No description provided for @msgOnline.
  ///
  /// In en, this message translates to:
  /// **'online'**
  String get msgOnline;

  /// No description provided for @msgJustNow.
  ///
  /// In en, this message translates to:
  /// **'last seen just now'**
  String get msgJustNow;

  /// No description provided for @msgLastSeenMinutes.
  ///
  /// In en, this message translates to:
  /// **'last seen {count} min ago'**
  String msgLastSeenMinutes(int count);

  /// No description provided for @msgLastSeenHours.
  ///
  /// In en, this message translates to:
  /// **'last seen {count} h ago'**
  String msgLastSeenHours(int count);

  /// No description provided for @msgLastSeenDays.
  ///
  /// In en, this message translates to:
  /// **'last seen {count} d ago'**
  String msgLastSeenDays(int count);

  /// No description provided for @msgReply.
  ///
  /// In en, this message translates to:
  /// **'Reply'**
  String get msgReply;

  /// No description provided for @msgCopy.
  ///
  /// In en, this message translates to:
  /// **'Copy'**
  String get msgCopy;

  /// No description provided for @msgCopied.
  ///
  /// In en, this message translates to:
  /// **'Message copied'**
  String get msgCopied;

  /// No description provided for @msgForward.
  ///
  /// In en, this message translates to:
  /// **'Forward'**
  String get msgForward;

  /// No description provided for @msgForwardTo.
  ///
  /// In en, this message translates to:
  /// **'Forward to…'**
  String get msgForwardTo;

  /// No description provided for @msgForwarded.
  ///
  /// In en, this message translates to:
  /// **'Message forwarded'**
  String get msgForwarded;

  /// No description provided for @msgForwardedFrom.
  ///
  /// In en, this message translates to:
  /// **'Forwarded from {sender}'**
  String msgForwardedFrom(String sender);

  /// No description provided for @msgEdit.
  ///
  /// In en, this message translates to:
  /// **'Edit'**
  String get msgEdit;

  /// No description provided for @msgEditingMessage.
  ///
  /// In en, this message translates to:
  /// **'Edit message'**
  String get msgEditingMessage;

  /// No description provided for @msgEdited.
  ///
  /// In en, this message translates to:
  /// **'edited'**
  String get msgEdited;

  /// No description provided for @msgDelete.
  ///
  /// In en, this message translates to:
  /// **'Delete'**
  String get msgDelete;

  /// No description provided for @msgDeleteConfirm.
  ///
  /// In en, this message translates to:
  /// **'Delete this message for everyone?'**
  String get msgDeleteConfirm;

  /// No description provided for @msgReport.
  ///
  /// In en, this message translates to:
  /// **'Report'**
  String get msgReport;

  /// No description provided for @msgReportUser.
  ///
  /// In en, this message translates to:
  /// **'Report user'**
  String get msgReportUser;

  /// No description provided for @msgReportReasonHint.
  ///
  /// In en, this message translates to:
  /// **'Tell us what\'s wrong…'**
  String get msgReportReasonHint;

  /// No description provided for @msgReportSent.
  ///
  /// In en, this message translates to:
  /// **'Report sent. Thank you.'**
  String get msgReportSent;

  /// No description provided for @msgPin.
  ///
  /// In en, this message translates to:
  /// **'Pin'**
  String get msgPin;

  /// No description provided for @msgUnpin.
  ///
  /// In en, this message translates to:
  /// **'Unpin'**
  String get msgUnpin;

  /// No description provided for @msgViewPinned.
  ///
  /// In en, this message translates to:
  /// **'Pinned messages'**
  String get msgViewPinned;

  /// No description provided for @msgNoPinned.
  ///
  /// In en, this message translates to:
  /// **'No pinned messages'**
  String get msgNoPinned;

  /// No description provided for @msgBlock.
  ///
  /// In en, this message translates to:
  /// **'Block'**
  String get msgBlock;

  /// No description provided for @msgUnblock.
  ///
  /// In en, this message translates to:
  /// **'Unblock'**
  String get msgUnblock;

  /// No description provided for @msgMute.
  ///
  /// In en, this message translates to:
  /// **'Mute'**
  String get msgMute;

  /// No description provided for @msgUnmute.
  ///
  /// In en, this message translates to:
  /// **'Unmute'**
  String get msgUnmute;

  /// No description provided for @msgArchive.
  ///
  /// In en, this message translates to:
  /// **'Archive'**
  String get msgArchive;

  /// No description provided for @msgUnarchive.
  ///
  /// In en, this message translates to:
  /// **'Unarchive'**
  String get msgUnarchive;

  /// No description provided for @msgMarkRead.
  ///
  /// In en, this message translates to:
  /// **'Mark as read'**
  String get msgMarkRead;

  /// No description provided for @msgBlockedBanner.
  ///
  /// In en, this message translates to:
  /// **'You blocked this user. Unblock to send messages again.'**
  String get msgBlockedBanner;

  /// No description provided for @msgBlockedByPeer.
  ///
  /// In en, this message translates to:
  /// **'You can\'t send messages to this conversation.'**
  String get msgBlockedByPeer;

  /// No description provided for @msgVoiceComingSoon.
  ///
  /// In en, this message translates to:
  /// **'Voice messages coming soon'**
  String get msgVoiceComingSoon;

  /// No description provided for @msgInputHint.
  ///
  /// In en, this message translates to:
  /// **'Type a message…'**
  String get msgInputHint;

  /// No description provided for @msgSearchHint.
  ///
  /// In en, this message translates to:
  /// **'Search or start a new chat'**
  String get msgSearchHint;

  /// No description provided for @msgSearchInChat.
  ///
  /// In en, this message translates to:
  /// **'Search in conversation'**
  String get msgSearchInChat;

  /// No description provided for @msgSearchMessagesHint.
  ///
  /// In en, this message translates to:
  /// **'Search messages…'**
  String get msgSearchMessagesHint;

  /// No description provided for @msgSearchPrompt.
  ///
  /// In en, this message translates to:
  /// **'Type and press Enter to search'**
  String get msgSearchPrompt;

  /// No description provided for @msgSearchNoResults.
  ///
  /// In en, this message translates to:
  /// **'No messages found'**
  String get msgSearchNoResults;

  /// No description provided for @msgSearchUsersSection.
  ///
  /// In en, this message translates to:
  /// **'Users'**
  String get msgSearchUsersSection;

  /// No description provided for @msgNewChat.
  ///
  /// In en, this message translates to:
  /// **'New chat'**
  String get msgNewChat;

  /// No description provided for @msgEmptyTitle.
  ///
  /// In en, this message translates to:
  /// **'No conversations yet'**
  String get msgEmptyTitle;

  /// No description provided for @msgEmptyBody.
  ///
  /// In en, this message translates to:
  /// **'Search for a user above to start your first chat.'**
  String get msgEmptyBody;

  /// No description provided for @msgEmptyArchived.
  ///
  /// In en, this message translates to:
  /// **'No archived conversations'**
  String get msgEmptyArchived;

  /// No description provided for @msgEmptyUnread.
  ///
  /// In en, this message translates to:
  /// **'You\'re all caught up'**
  String get msgEmptyUnread;

  /// No description provided for @msgNoConversationSelected.
  ///
  /// In en, this message translates to:
  /// **'No conversation selected'**
  String get msgNoConversationSelected;

  /// No description provided for @msgNoConversationSelectedBody.
  ///
  /// In en, this message translates to:
  /// **'Pick a conversation from the list, or start a new one.'**
  String get msgNoConversationSelectedBody;

  /// No description provided for @msgEmptyChatGreeting.
  ///
  /// In en, this message translates to:
  /// **'Say hi to {name} by tapping the sticker below.'**
  String msgEmptyChatGreeting(String name);

  /// No description provided for @msgEmptyChatHint.
  ///
  /// In en, this message translates to:
  /// **'Tap the sticker below to say hi.'**
  String get msgEmptyChatHint;

  /// No description provided for @msgSendGreeting.
  ///
  /// In en, this message translates to:
  /// **'Send {name} sticker'**
  String msgSendGreeting(String name);

  /// No description provided for @msgBunnyWave.
  ///
  /// In en, this message translates to:
  /// **'Waving Bunny'**
  String get msgBunnyWave;

  /// No description provided for @msgBunnyJump.
  ///
  /// In en, this message translates to:
  /// **'Jumping Bunny'**
  String get msgBunnyJump;

  /// No description provided for @msgBunnyWink.
  ///
  /// In en, this message translates to:
  /// **'Winking Bunny'**
  String get msgBunnyWink;

  /// No description provided for @msgBunnyPeek.
  ///
  /// In en, this message translates to:
  /// **'Peek-a-boo Bunny'**
  String get msgBunnyPeek;

  /// No description provided for @msgGifDisabled.
  ///
  /// In en, this message translates to:
  /// **'GIF search is not available in this build'**
  String get msgGifDisabled;

  /// No description provided for @msgGifEmpty.
  ///
  /// In en, this message translates to:
  /// **'No GIFs found'**
  String get msgGifEmpty;

  /// No description provided for @msgUploading.
  ///
  /// In en, this message translates to:
  /// **'Uploading image…'**
  String get msgUploading;

  /// No description provided for @msgUploadFailed.
  ///
  /// In en, this message translates to:
  /// **'Image upload failed. Try again.'**
  String get msgUploadFailed;

  /// No description provided for @msgSendFailed.
  ///
  /// In en, this message translates to:
  /// **'Failed to send message'**
  String get msgSendFailed;

  /// No description provided for @msgStartChatFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t open the chat. Try again.'**
  String get msgStartChatFailed;

  /// No description provided for @msgFilterAll.
  ///
  /// In en, this message translates to:
  /// **'All'**
  String get msgFilterAll;

  /// No description provided for @msgFilterUnread.
  ///
  /// In en, this message translates to:
  /// **'Unread'**
  String get msgFilterUnread;

  /// No description provided for @msgFilterArchived.
  ///
  /// In en, this message translates to:
  /// **'Archived'**
  String get msgFilterArchived;

  /// No description provided for @novaInboxGroups.
  ///
  /// In en, this message translates to:
  /// **'Groups'**
  String get novaInboxGroups;

  /// No description provided for @novaInboxChannels.
  ///
  /// In en, this message translates to:
  /// **'Channels'**
  String get novaInboxChannels;

  /// No description provided for @novaInboxFavorites.
  ///
  /// In en, this message translates to:
  /// **'Favorites'**
  String get novaInboxFavorites;

  /// No description provided for @novaInboxFavorite.
  ///
  /// In en, this message translates to:
  /// **'Add to favorites'**
  String get novaInboxFavorite;

  /// No description provided for @novaInboxUnfavorite.
  ///
  /// In en, this message translates to:
  /// **'Remove from favorites'**
  String get novaInboxUnfavorite;

  /// No description provided for @novaInboxNoFavorites.
  ///
  /// In en, this message translates to:
  /// **'No favorite chats'**
  String get novaInboxNoFavorites;

  /// No description provided for @novaInboxFavoritesHint.
  ///
  /// In en, this message translates to:
  /// **'Press and hold a chat, then choose Add to favorites.'**
  String get novaInboxFavoritesHint;

  /// No description provided for @novaInboxMuted.
  ///
  /// In en, this message translates to:
  /// **'Muted'**
  String get novaInboxMuted;

  /// No description provided for @novaInboxDeleteMany.
  ///
  /// In en, this message translates to:
  /// **'Delete {count} chats? This cannot be undone.'**
  String novaInboxDeleteMany(int count);

  /// No description provided for @msgTabStickers.
  ///
  /// In en, this message translates to:
  /// **'Stickers'**
  String get msgTabStickers;

  /// No description provided for @msgTabGifs.
  ///
  /// In en, this message translates to:
  /// **'GIFs'**
  String get msgTabGifs;

  /// No description provided for @msgTabImage.
  ///
  /// In en, this message translates to:
  /// **'Image'**
  String get msgTabImage;

  /// No description provided for @msgStickerFavorites.
  ///
  /// In en, this message translates to:
  /// **'Favorites'**
  String get msgStickerFavorites;

  /// No description provided for @msgStickerRecents.
  ///
  /// In en, this message translates to:
  /// **'Recent'**
  String get msgStickerRecents;

  /// No description provided for @msgStickerRecentlyUsed.
  ///
  /// In en, this message translates to:
  /// **'Recently Used'**
  String get msgStickerRecentlyUsed;

  /// No description provided for @msgStickerCreatePack.
  ///
  /// In en, this message translates to:
  /// **'Create'**
  String get msgStickerCreatePack;

  /// No description provided for @msgStickerClearRecentsTitle.
  ///
  /// In en, this message translates to:
  /// **'Clear recent stickers?'**
  String get msgStickerClearRecentsTitle;

  /// No description provided for @msgStickerClear.
  ///
  /// In en, this message translates to:
  /// **'Clear'**
  String get msgStickerClear;

  /// No description provided for @msgTabEmoji.
  ///
  /// In en, this message translates to:
  /// **'Emoji'**
  String get msgTabEmoji;

  /// No description provided for @msgShowKeyboard.
  ///
  /// In en, this message translates to:
  /// **'Show keyboard'**
  String get msgShowKeyboard;

  /// No description provided for @msgStickerPackImport.
  ///
  /// In en, this message translates to:
  /// **'Import a pack'**
  String get msgStickerPackImport;

  /// No description provided for @msgStickerPackHint.
  ///
  /// In en, this message translates to:
  /// **'Pack name or t.me/addstickers/… link'**
  String get msgStickerPackHint;

  /// No description provided for @msgStickerPackEmpty.
  ///
  /// In en, this message translates to:
  /// **'No packs yet. Import one with its Telegram link.'**
  String get msgStickerPackEmpty;

  /// No description provided for @msgStickerPackFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not import that pack'**
  String get msgStickerPackFailed;

  /// No description provided for @msgStickerPackDisabled.
  ///
  /// In en, this message translates to:
  /// **'Telegram stickers are unavailable right now.'**
  String get msgStickerPackDisabled;

  /// No description provided for @msgStickerPackInvalid.
  ///
  /// In en, this message translates to:
  /// **'Enter a pack name or a t.me/addstickers link.'**
  String get msgStickerPackInvalid;

  /// No description provided for @msgStickerPackRemove.
  ///
  /// In en, this message translates to:
  /// **'Remove “{title}” from your sticker packs?'**
  String msgStickerPackRemove(String title);

  /// No description provided for @msgStickerPackLoadFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn’t load sticker packs.'**
  String get msgStickerPackLoadFailed;

  /// No description provided for @msgStickerPackLimit.
  ///
  /// In en, this message translates to:
  /// **'Free accounts can keep up to {limit} sticker packs. Remove one or subscribe to add more.'**
  String msgStickerPackLimit(int limit);

  /// No description provided for @msgStickerDownloadTitle.
  ///
  /// In en, this message translates to:
  /// **'Downloading stickers…'**
  String get msgStickerDownloadTitle;

  /// No description provided for @msgStickerDownloadProgress.
  ///
  /// In en, this message translates to:
  /// **'{done} of {total}'**
  String msgStickerDownloadProgress(String done, String total);

  /// No description provided for @msgStickerDownloadRetryTitle.
  ///
  /// In en, this message translates to:
  /// **'Some stickers failed'**
  String get msgStickerDownloadRetryTitle;

  /// No description provided for @msgStickerDownloadRetryBody.
  ///
  /// In en, this message translates to:
  /// **'{count} stickers could not be downloaded. Retry?'**
  String msgStickerDownloadRetryBody(String count);

  /// No description provided for @msgStickerDownloadRetry.
  ///
  /// In en, this message translates to:
  /// **'Retry'**
  String get msgStickerDownloadRetry;

  /// No description provided for @msgStickerDownloadSkip.
  ///
  /// In en, this message translates to:
  /// **'Skip'**
  String get msgStickerDownloadSkip;

  /// No description provided for @ncEmojiFont.
  ///
  /// In en, this message translates to:
  /// **'Emoji font'**
  String get ncEmojiFont;

  /// No description provided for @ncEmojiFontSystem.
  ///
  /// In en, this message translates to:
  /// **'Android default'**
  String get ncEmojiFontSystem;

  /// No description provided for @ncEmojiFontImport.
  ///
  /// In en, this message translates to:
  /// **'Import a font file'**
  String get ncEmojiFontImport;

  /// No description provided for @ncEmojiFontFormats.
  ///
  /// In en, this message translates to:
  /// **'TTF, OTF, TTC or the original Nova emoji pack (kuma_res_01.bin)'**
  String get ncEmojiFontFormats;

  /// No description provided for @ncEmojiFontHelp.
  ///
  /// In en, this message translates to:
  /// **'NChat uses your device\'s emoji font. You can load a different one from a file you already have; nothing is downloaded.'**
  String get ncEmojiFontHelp;

  /// No description provided for @ncEmojiFontRestart.
  ///
  /// In en, this message translates to:
  /// **'Restart the app to apply everywhere'**
  String get ncEmojiFontRestart;

  /// No description provided for @nsEmojiFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn’t change the emoji font. Check the file and available storage.'**
  String get nsEmojiFailed;

  /// No description provided for @msgPickFromGallery.
  ///
  /// In en, this message translates to:
  /// **'Choose from gallery'**
  String get msgPickFromGallery;

  /// No description provided for @msgPickVideo.
  ///
  /// In en, this message translates to:
  /// **'Choose a video'**
  String get msgPickVideo;

  /// No description provided for @msgVoiceHoldToRecord.
  ///
  /// In en, this message translates to:
  /// **'Hold to record'**
  String get msgVoiceHoldToRecord;

  /// No description provided for @msgVoiceRecording.
  ///
  /// In en, this message translates to:
  /// **'Recording…'**
  String get msgVoiceRecording;

  /// No description provided for @msgVoiceCancelled.
  ///
  /// In en, this message translates to:
  /// **'Voice message cancelled'**
  String get msgVoiceCancelled;

  /// No description provided for @msgVoiceTooShort.
  ///
  /// In en, this message translates to:
  /// **'Hold longer to record'**
  String get msgVoiceTooShort;

  /// No description provided for @msgVoiceNoPermission.
  ///
  /// In en, this message translates to:
  /// **'Microphone permission denied'**
  String get msgVoiceNoPermission;

  /// No description provided for @msgVoiceSlideToCancel.
  ///
  /// In en, this message translates to:
  /// **'Slide to cancel'**
  String get msgVoiceSlideToCancel;

  /// No description provided for @msgCaptionHint.
  ///
  /// In en, this message translates to:
  /// **'Add a caption…'**
  String get msgCaptionHint;

  /// No description provided for @msgCharsLeft.
  ///
  /// In en, this message translates to:
  /// **'{count} left'**
  String msgCharsLeft(int count);

  /// No description provided for @msgFormatBold.
  ///
  /// In en, this message translates to:
  /// **'Bold'**
  String get msgFormatBold;

  /// No description provided for @msgFormatItalic.
  ///
  /// In en, this message translates to:
  /// **'Italic'**
  String get msgFormatItalic;

  /// No description provided for @msgFormatUnderline.
  ///
  /// In en, this message translates to:
  /// **'Underline'**
  String get msgFormatUnderline;

  /// No description provided for @msgFormatStrikethrough.
  ///
  /// In en, this message translates to:
  /// **'Strikethrough'**
  String get msgFormatStrikethrough;

  /// No description provided for @msgFormatMonospace.
  ///
  /// In en, this message translates to:
  /// **'Monospace'**
  String get msgFormatMonospace;

  /// No description provided for @msgFormatLink.
  ///
  /// In en, this message translates to:
  /// **'Link'**
  String get msgFormatLink;

  /// No description provided for @msgForwardTitle.
  ///
  /// In en, this message translates to:
  /// **'Forward message'**
  String get msgForwardTitle;

  /// No description provided for @msgForwardSubtitle.
  ///
  /// In en, this message translates to:
  /// **'The recipient will see this message as forwarded.'**
  String get msgForwardSubtitle;

  /// No description provided for @msgForwardHideSender.
  ///
  /// In en, this message translates to:
  /// **'Hide Sender Name'**
  String get msgForwardHideSender;

  /// No description provided for @msgForwardHideCaption.
  ///
  /// In en, this message translates to:
  /// **'Hide Caption'**
  String get msgForwardHideCaption;

  /// No description provided for @msgForwardOpenChat.
  ///
  /// In en, this message translates to:
  /// **'Open chat'**
  String get msgForwardOpenChat;

  /// No description provided for @msgForwardChangeRecipient.
  ///
  /// In en, this message translates to:
  /// **'Change Recipient'**
  String get msgForwardChangeRecipient;

  /// No description provided for @msgForwardApply.
  ///
  /// In en, this message translates to:
  /// **'Apply Changes'**
  String get msgForwardApply;

  /// No description provided for @msgForwardCancel.
  ///
  /// In en, this message translates to:
  /// **'Do Not Forward'**
  String get msgForwardCancel;

  /// No description provided for @msgForwardSelected.
  ///
  /// In en, this message translates to:
  /// **'{count} selected'**
  String msgForwardSelected(int count);

  /// No description provided for @msgMoreReactions.
  ///
  /// In en, this message translates to:
  /// **'More reactions'**
  String get msgMoreReactions;

  /// No description provided for @msgCancel.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get msgCancel;

  /// No description provided for @msgViewProfile.
  ///
  /// In en, this message translates to:
  /// **'View profile'**
  String get msgViewProfile;

  /// No description provided for @msgProfileAbout.
  ///
  /// In en, this message translates to:
  /// **'About'**
  String get msgProfileAbout;

  /// No description provided for @msgProfileStatus.
  ///
  /// In en, this message translates to:
  /// **'Status'**
  String get msgProfileStatus;

  /// No description provided for @msgSendMessage.
  ///
  /// In en, this message translates to:
  /// **'Message'**
  String get msgSendMessage;

  /// No description provided for @chatpTitle.
  ///
  /// In en, this message translates to:
  /// **'Messages Policy'**
  String get chatpTitle;

  /// No description provided for @chatpIntro.
  ///
  /// In en, this message translates to:
  /// **'Please read this policy before you start chatting. It explains what\'s expected of you and how your conversations are handled.'**
  String get chatpIntro;

  /// No description provided for @chatpVersionLine.
  ///
  /// In en, this message translates to:
  /// **'Policy version {version}'**
  String chatpVersionLine(int version);

  /// No description provided for @chatpScrollHint.
  ///
  /// In en, this message translates to:
  /// **'Scroll to the end to continue'**
  String get chatpScrollHint;

  /// No description provided for @chatpAgree.
  ///
  /// In en, this message translates to:
  /// **'I have read and agree to the Messages Policy'**
  String get chatpAgree;

  /// No description provided for @chatpContinue.
  ///
  /// In en, this message translates to:
  /// **'Agree & Continue'**
  String get chatpContinue;

  /// No description provided for @chatpAcceptFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t save your acceptance. Check your connection and try again.'**
  String get chatpAcceptFailed;

  /// No description provided for @chatpEnd.
  ///
  /// In en, this message translates to:
  /// **'— End of policy —'**
  String get chatpEnd;

  /// No description provided for @chatpSec1Title.
  ///
  /// In en, this message translates to:
  /// **'Respectful Conduct'**
  String get chatpSec1Title;

  /// No description provided for @chatpSec1Body.
  ///
  /// In en, this message translates to:
  /// **'Treat every member of the community with respect. Harassment, hate speech, threats and personal attacks are not tolerated in private messages. Disagreeing is fine; abuse is not.'**
  String get chatpSec1Body;

  /// No description provided for @chatpSec2Title.
  ///
  /// In en, this message translates to:
  /// **'Your Privacy'**
  String get chatpSec2Title;

  /// No description provided for @chatpSec2Body.
  ///
  /// In en, this message translates to:
  /// **'Messages are only visible to you and the person you are chatting with. Your online status, last-seen time, typing indicator and read receipts are shared with your conversation partners to make chat feel responsive.'**
  String get chatpSec2Body;

  /// No description provided for @chatpSec3Title.
  ///
  /// In en, this message translates to:
  /// **'Prohibited Content'**
  String get chatpSec3Title;

  /// No description provided for @chatpSec3Body.
  ///
  /// In en, this message translates to:
  /// **'Do not send unlawful content, spam, scams, or content that infringes the rights of others. Impersonating other users or staff is strictly prohibited.'**
  String get chatpSec3Body;

  /// No description provided for @chatpSec4Title.
  ///
  /// In en, this message translates to:
  /// **'Moderation & Reporting'**
  String get chatpSec4Title;

  /// No description provided for @chatpSec4Body.
  ///
  /// In en, this message translates to:
  /// **'Every message can be reported. Reported content and its context are reviewed to keep the community safe. Private conversations are not routinely monitored; review only happens in response to a report or where required by law. Violations may restrict your account.'**
  String get chatpSec4Body;

  /// No description provided for @chatpSec5Title.
  ///
  /// In en, this message translates to:
  /// **'Blocking'**
  String get chatpSec5Title;

  /// No description provided for @chatpSec5Body.
  ///
  /// In en, this message translates to:
  /// **'You are in control of who can reach you. Block any user at any time to stop receiving their messages — they will not be notified. You can also mute or archive conversations to keep your inbox calm.'**
  String get chatpSec5Body;

  /// No description provided for @chatpSec6Title.
  ///
  /// In en, this message translates to:
  /// **'Data Storage'**
  String get chatpSec6Title;

  /// No description provided for @chatpSec6Body.
  ///
  /// In en, this message translates to:
  /// **'Nova syncs messages and delivery metadata. New private chat attachments are encrypted on your device and sent directly or held temporarily on Nova’s server until confirmed or expired. Clearing the cache keeps local originals. Older links and support attachments may use earlier storage providers. Optional encrypted backups use your own Google Drive.'**
  String get chatpSec6Body;

  /// No description provided for @chatpSec7Title.
  ///
  /// In en, this message translates to:
  /// **'Changes to This Policy'**
  String get chatpSec7Title;

  /// No description provided for @chatpSec7Body.
  ///
  /// In en, this message translates to:
  /// **'This policy may be updated as Messages evolves. When a new version is published, you will be asked to review and accept it again before you can continue chatting.'**
  String get chatpSec7Body;

  /// No description provided for @navMessages.
  ///
  /// In en, this message translates to:
  /// **'Messages'**
  String get navMessages;

  /// No description provided for @homeTrending.
  ///
  /// In en, this message translates to:
  /// **'Trending'**
  String get homeTrending;

  /// No description provided for @homeHeroUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Trending titles aren\'t available right now.'**
  String get homeHeroUnavailable;

  /// No description provided for @homeShortcuts.
  ///
  /// In en, this message translates to:
  /// **'Explore'**
  String get homeShortcuts;

  /// No description provided for @homeWatch.
  ///
  /// In en, this message translates to:
  /// **'Watch'**
  String get homeWatch;

  /// No description provided for @homeAddToList.
  ///
  /// In en, this message translates to:
  /// **'Add to list'**
  String get homeAddToList;

  /// No description provided for @homeAddedToList.
  ///
  /// In en, this message translates to:
  /// **'Added to your list'**
  String get homeAddedToList;

  /// No description provided for @homeAlreadyInList.
  ///
  /// In en, this message translates to:
  /// **'Already in your list'**
  String get homeAlreadyInList;

  /// No description provided for @homeAddFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t add to your list'**
  String get homeAddFailed;

  /// No description provided for @homeViewAll.
  ///
  /// In en, this message translates to:
  /// **'View all'**
  String get homeViewAll;

  /// No description provided for @homeEpisodeOf.
  ///
  /// In en, this message translates to:
  /// **'Episode {watched} of {total}'**
  String homeEpisodeOf(int watched, int total);

  /// No description provided for @libContinue.
  ///
  /// In en, this message translates to:
  /// **'Continue'**
  String get libContinue;

  /// No description provided for @libResume.
  ///
  /// In en, this message translates to:
  /// **'Resume'**
  String get libResume;

  /// No description provided for @libLocalBookmarks.
  ///
  /// In en, this message translates to:
  /// **'Saved on this device'**
  String get libLocalBookmarks;

  /// No description provided for @updEpisodes.
  ///
  /// In en, this message translates to:
  /// **'Episodes'**
  String get updEpisodes;

  /// No description provided for @updAnime.
  ///
  /// In en, this message translates to:
  /// **'Anime'**
  String get updAnime;

  /// No description provided for @updManga.
  ///
  /// In en, this message translates to:
  /// **'Manga'**
  String get updManga;

  /// No description provided for @dlActive.
  ///
  /// In en, this message translates to:
  /// **'Active'**
  String get dlActive;

  /// No description provided for @dlCompleted.
  ///
  /// In en, this message translates to:
  /// **'Completed'**
  String get dlCompleted;

  /// No description provided for @dlBrowse.
  ///
  /// In en, this message translates to:
  /// **'Browse'**
  String get dlBrowse;

  /// No description provided for @dlPause.
  ///
  /// In en, this message translates to:
  /// **'Pause'**
  String get dlPause;

  /// No description provided for @dlResume.
  ///
  /// In en, this message translates to:
  /// **'Resume'**
  String get dlResume;

  /// No description provided for @dlCancel.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get dlCancel;

  /// No description provided for @dlRetry.
  ///
  /// In en, this message translates to:
  /// **'Retry'**
  String get dlRetry;

  /// No description provided for @dlSpeed.
  ///
  /// In en, this message translates to:
  /// **'{value} MB/s'**
  String dlSpeed(String value);

  /// No description provided for @dlEta.
  ///
  /// In en, this message translates to:
  /// **'{seconds}s left'**
  String dlEta(int seconds);

  /// No description provided for @dlNoActive.
  ///
  /// In en, this message translates to:
  /// **'No active downloads'**
  String get dlNoActive;

  /// No description provided for @dlNoCompleted.
  ///
  /// In en, this message translates to:
  /// **'Nothing downloaded yet'**
  String get dlNoCompleted;

  /// No description provided for @adEpisodesTab.
  ///
  /// In en, this message translates to:
  /// **'Episodes'**
  String get adEpisodesTab;

  /// No description provided for @adAboutTab.
  ///
  /// In en, this message translates to:
  /// **'About'**
  String get adAboutTab;

  /// No description provided for @adSource.
  ///
  /// In en, this message translates to:
  /// **'Source'**
  String get adSource;

  /// No description provided for @adChangeSource.
  ///
  /// In en, this message translates to:
  /// **'Change source'**
  String get adChangeSource;

  /// No description provided for @adManualSearch.
  ///
  /// In en, this message translates to:
  /// **'Search manually'**
  String get adManualSearch;

  /// No description provided for @adManualSearchHint.
  ///
  /// In en, this message translates to:
  /// **'Type the title used by this source'**
  String get adManualSearchHint;

  /// No description provided for @adContinueEpisode.
  ///
  /// In en, this message translates to:
  /// **'Continue Ep {number}'**
  String adContinueEpisode(int number);

  /// No description provided for @adFiller.
  ///
  /// In en, this message translates to:
  /// **'Filler'**
  String get adFiller;

  /// No description provided for @adOtherSources.
  ///
  /// In en, this message translates to:
  /// **'From other sources'**
  String get adOtherSources;

  /// No description provided for @adShare.
  ///
  /// In en, this message translates to:
  /// **'Share'**
  String get adShare;

  /// No description provided for @adNoEpisodesTitle.
  ///
  /// In en, this message translates to:
  /// **'No episodes found'**
  String get adNoEpisodesTitle;

  /// No description provided for @adNoEpisodesBody.
  ///
  /// In en, this message translates to:
  /// **'No source returned episodes for this title. Try another source or search manually.'**
  String get adNoEpisodesBody;

  /// No description provided for @adRemoveTitle.
  ///
  /// In en, this message translates to:
  /// **'Remove from watching?'**
  String get adRemoveTitle;

  /// No description provided for @adMatched.
  ///
  /// In en, this message translates to:
  /// **'Matched'**
  String get adMatched;

  /// No description provided for @adNotMatched.
  ///
  /// In en, this message translates to:
  /// **'Not matched'**
  String get adNotMatched;

  /// No description provided for @adInfoTable.
  ///
  /// In en, this message translates to:
  /// **'Details'**
  String get adInfoTable;

  /// No description provided for @adDownloadEpisode.
  ///
  /// In en, this message translates to:
  /// **'Download episode'**
  String get adDownloadEpisode;

  /// No description provided for @adLastWatched.
  ///
  /// In en, this message translates to:
  /// **'Last watched'**
  String get adLastWatched;

  /// No description provided for @adPage.
  ///
  /// In en, this message translates to:
  /// **'Page {number}'**
  String adPage(int number);

  /// No description provided for @pcQuality.
  ///
  /// In en, this message translates to:
  /// **'Quality'**
  String get pcQuality;

  /// No description provided for @pcServers.
  ///
  /// In en, this message translates to:
  /// **'Servers'**
  String get pcServers;

  /// No description provided for @pcEpisodes.
  ///
  /// In en, this message translates to:
  /// **'Episodes'**
  String get pcEpisodes;

  /// No description provided for @pcSubtitles.
  ///
  /// In en, this message translates to:
  /// **'Subtitles'**
  String get pcSubtitles;

  /// No description provided for @pcSpeed.
  ///
  /// In en, this message translates to:
  /// **'Speed'**
  String get pcSpeed;

  /// No description provided for @pcAudioFx.
  ///
  /// In en, this message translates to:
  /// **'Audio'**
  String get pcAudioFx;

  /// No description provided for @pcAudioTracks.
  ///
  /// In en, this message translates to:
  /// **'Audio tracks'**
  String get pcAudioTracks;

  /// No description provided for @pcAudioTrackFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not switch audio. Playback kept unchanged.'**
  String get pcAudioTrackFailed;

  /// No description provided for @pcVolume.
  ///
  /// In en, this message translates to:
  /// **'Volume'**
  String get pcVolume;

  /// No description provided for @pcPip.
  ///
  /// In en, this message translates to:
  /// **'Picture in picture'**
  String get pcPip;

  /// No description provided for @pcCastSettings.
  ///
  /// In en, this message translates to:
  /// **'Cast screen'**
  String get pcCastSettings;

  /// No description provided for @pcCastUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Screen casting isn’t available on this device.'**
  String get pcCastUnavailable;

  /// No description provided for @pcExternalPlayer.
  ///
  /// In en, this message translates to:
  /// **'Open in another player'**
  String get pcExternalPlayer;

  /// No description provided for @pcFit.
  ///
  /// In en, this message translates to:
  /// **'Fit'**
  String get pcFit;

  /// No description provided for @pcFitContain.
  ///
  /// In en, this message translates to:
  /// **'Fit'**
  String get pcFitContain;

  /// No description provided for @pcFitFill.
  ///
  /// In en, this message translates to:
  /// **'Fill'**
  String get pcFitFill;

  /// No description provided for @pcFitCover.
  ///
  /// In en, this message translates to:
  /// **'Crop'**
  String get pcFitCover;

  /// No description provided for @pcNextIn.
  ///
  /// In en, this message translates to:
  /// **'Next episode in {seconds}s'**
  String pcNextIn(int seconds);

  /// No description provided for @pcPlayNow.
  ///
  /// In en, this message translates to:
  /// **'Play now'**
  String get pcPlayNow;

  /// No description provided for @pcCancel.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get pcCancel;

  /// No description provided for @pcSubSearchHint.
  ///
  /// In en, this message translates to:
  /// **'Search subtitles (SubSource)'**
  String get pcSubSearchHint;

  /// No description provided for @pcLocked.
  ///
  /// In en, this message translates to:
  /// **'Controls locked'**
  String get pcLocked;

  /// No description provided for @pcUnlock.
  ///
  /// In en, this message translates to:
  /// **'Unlock'**
  String get pcUnlock;

  /// No description provided for @pcEpisodeStrip.
  ///
  /// In en, this message translates to:
  /// **'Episodes'**
  String get pcEpisodeStrip;

  /// No description provided for @pcNowPlaying.
  ///
  /// In en, this message translates to:
  /// **'Now playing'**
  String get pcNowPlaying;

  /// No description provided for @accountRole.
  ///
  /// In en, this message translates to:
  /// **'Role'**
  String get accountRole;

  /// No description provided for @accountEdition.
  ///
  /// In en, this message translates to:
  /// **'Edition'**
  String get accountEdition;

  /// No description provided for @accountJoined.
  ///
  /// In en, this message translates to:
  /// **'Joined'**
  String get accountJoined;

  /// No description provided for @accountUid.
  ///
  /// In en, this message translates to:
  /// **'User ID'**
  String get accountUid;

  /// No description provided for @accountCopied.
  ///
  /// In en, this message translates to:
  /// **'Copied'**
  String get accountCopied;

  /// No description provided for @accountSynced.
  ///
  /// In en, this message translates to:
  /// **'Synced with cloud'**
  String get accountSynced;

  /// No description provided for @accountLocal.
  ///
  /// In en, this message translates to:
  /// **'Stored on this device'**
  String get accountLocal;

  /// No description provided for @accountGuestAnonymous.
  ///
  /// In en, this message translates to:
  /// **'Guest Anonymous'**
  String get accountGuestAnonymous;

  /// No description provided for @accountGuestHint.
  ///
  /// In en, this message translates to:
  /// **'Sign in to access your profile, chat, and content requests.'**
  String get accountGuestHint;

  /// No description provided for @accountGuestBenefitChat.
  ///
  /// In en, this message translates to:
  /// **'Chat with the community'**
  String get accountGuestBenefitChat;

  /// No description provided for @accountGuestBenefitSync.
  ///
  /// In en, this message translates to:
  /// **'Sync your watch progress everywhere'**
  String get accountGuestBenefitSync;

  /// No description provided for @accountGuestBenefitRequests.
  ///
  /// In en, this message translates to:
  /// **'Request anime, movies, series and music'**
  String get accountGuestBenefitRequests;

  /// No description provided for @rankingTitle.
  ///
  /// In en, this message translates to:
  /// **'Leaderboard'**
  String get rankingTitle;

  /// No description provided for @rankingActivity.
  ///
  /// In en, this message translates to:
  /// **'Activity'**
  String get rankingActivity;

  /// No description provided for @rankingSeniority.
  ///
  /// In en, this message translates to:
  /// **'Seniority'**
  String get rankingSeniority;

  /// No description provided for @rankingViewLeaderboard.
  ///
  /// In en, this message translates to:
  /// **'View Leaderboard'**
  String get rankingViewLeaderboard;

  /// No description provided for @rankingEmpty.
  ///
  /// In en, this message translates to:
  /// **'No rankings to show yet.'**
  String get rankingEmpty;

  /// No description provided for @rankingOffline.
  ///
  /// In en, this message translates to:
  /// **'Sign in online to see the leaderboard.'**
  String get rankingOffline;

  /// No description provided for @rankingEps.
  ///
  /// In en, this message translates to:
  /// **'eps'**
  String get rankingEps;

  /// No description provided for @rankingDays.
  ///
  /// In en, this message translates to:
  /// **'days'**
  String get rankingDays;

  /// No description provided for @rankingYou.
  ///
  /// In en, this message translates to:
  /// **'You'**
  String get rankingYou;

  /// No description provided for @rankingSettingsDesc.
  ///
  /// In en, this message translates to:
  /// **'See how you rank against the community'**
  String get rankingSettingsDesc;

  /// No description provided for @rankingSearchHint.
  ///
  /// In en, this message translates to:
  /// **'Search by name or @username'**
  String get rankingSearchHint;

  /// No description provided for @rankingSearchEmpty.
  ///
  /// In en, this message translates to:
  /// **'No members match that search.'**
  String get rankingSearchEmpty;

  /// No description provided for @profileMain.
  ///
  /// In en, this message translates to:
  /// **'Main'**
  String get profileMain;

  /// No description provided for @profileBoard.
  ///
  /// In en, this message translates to:
  /// **'Board'**
  String get profileBoard;

  /// No description provided for @profileWishlist.
  ///
  /// In en, this message translates to:
  /// **'Wishlist'**
  String get profileWishlist;

  /// No description provided for @profileOrbs.
  ///
  /// In en, this message translates to:
  /// **'Orbs Balance'**
  String get profileOrbs;

  /// No description provided for @profileMemberSince.
  ///
  /// In en, this message translates to:
  /// **'Member Since'**
  String get profileMemberSince;

  /// No description provided for @profileConnections.
  ///
  /// In en, this message translates to:
  /// **'Connections'**
  String get profileConnections;

  /// No description provided for @profileNoConnections.
  ///
  /// In en, this message translates to:
  /// **'No connections yet.'**
  String get profileNoConnections;

  /// No description provided for @profileFriends.
  ///
  /// In en, this message translates to:
  /// **'Friends'**
  String get profileFriends;

  /// No description provided for @profileNote.
  ///
  /// In en, this message translates to:
  /// **'Note (only visible to you)'**
  String get profileNote;

  /// No description provided for @profileNoteHint.
  ///
  /// In en, this message translates to:
  /// **'Add a private note...'**
  String get profileNoteHint;

  /// No description provided for @profileNoteSave.
  ///
  /// In en, this message translates to:
  /// **'Save to my account'**
  String get profileNoteSave;

  /// No description provided for @profileBoardEmpty.
  ///
  /// In en, this message translates to:
  /// **'No badges yet.'**
  String get profileBoardEmpty;

  /// No description provided for @profileMemberMonth.
  ///
  /// In en, this message translates to:
  /// **'1 month member'**
  String get profileMemberMonth;

  /// No description provided for @profileMemberYear.
  ///
  /// In en, this message translates to:
  /// **'1 year member'**
  String get profileMemberYear;

  /// No description provided for @profileWishlistEmpty.
  ///
  /// In en, this message translates to:
  /// **'Your wishlist is empty.'**
  String get profileWishlistEmpty;

  /// No description provided for @profileWishlistHint.
  ///
  /// In en, this message translates to:
  /// **'Anime you save shows up here.'**
  String get profileWishlistHint;

  /// No description provided for @friendsTitle.
  ///
  /// In en, this message translates to:
  /// **'Friends'**
  String get friendsTitle;

  /// No description provided for @friendsTab.
  ///
  /// In en, this message translates to:
  /// **'Friends'**
  String get friendsTab;

  /// No description provided for @friendsRequestsTab.
  ///
  /// In en, this message translates to:
  /// **'Requests'**
  String get friendsRequestsTab;

  /// No description provided for @friendsAddTab.
  ///
  /// In en, this message translates to:
  /// **'Add'**
  String get friendsAddTab;

  /// No description provided for @friendsEmpty.
  ///
  /// In en, this message translates to:
  /// **'You have no friends yet.'**
  String get friendsEmpty;

  /// No description provided for @friendsRequestsEmpty.
  ///
  /// In en, this message translates to:
  /// **'No pending requests.'**
  String get friendsRequestsEmpty;

  /// No description provided for @friendsSearchHint.
  ///
  /// In en, this message translates to:
  /// **'Username or UID'**
  String get friendsSearchHint;

  /// No description provided for @friendsIncoming.
  ///
  /// In en, this message translates to:
  /// **'Received'**
  String get friendsIncoming;

  /// No description provided for @friendsOutgoing.
  ///
  /// In en, this message translates to:
  /// **'Sent'**
  String get friendsOutgoing;

  /// No description provided for @friendsCancel.
  ///
  /// In en, this message translates to:
  /// **'Cancel request'**
  String get friendsCancel;

  /// No description provided for @friendsRemoveTitle.
  ///
  /// In en, this message translates to:
  /// **'Remove this friend?'**
  String get friendsRemoveTitle;

  /// No description provided for @friendsBlockTitle.
  ///
  /// In en, this message translates to:
  /// **'Block this account?'**
  String get friendsBlockTitle;

  /// No description provided for @friendsBlockBody.
  ///
  /// In en, this message translates to:
  /// **'This ends your friendship or pending request and stops new messages and friend requests.'**
  String get friendsBlockBody;

  /// No description provided for @friendsBlocked.
  ///
  /// In en, this message translates to:
  /// **'Blocked accounts'**
  String get friendsBlocked;

  /// No description provided for @friendsBlockedEmpty.
  ///
  /// In en, this message translates to:
  /// **'You haven’t blocked anyone.'**
  String get friendsBlockedEmpty;

  /// No description provided for @friendsMutual.
  ///
  /// In en, this message translates to:
  /// **'Mutual friends'**
  String get friendsMutual;

  /// No description provided for @friendsMutualEmpty.
  ///
  /// In en, this message translates to:
  /// **'No mutual friends yet.'**
  String get friendsMutualEmpty;

  /// No description provided for @friendsKnownBy.
  ///
  /// In en, this message translates to:
  /// **'Friends with {name}'**
  String friendsKnownBy(String name);

  /// No description provided for @friendsRecent.
  ///
  /// In en, this message translates to:
  /// **'Recent searches'**
  String get friendsRecent;

  /// No description provided for @friendsSuggestions.
  ///
  /// In en, this message translates to:
  /// **'People you may know'**
  String get friendsSuggestions;

  /// No description provided for @friendsReceived.
  ///
  /// In en, this message translates to:
  /// **'{name} sent you a friend request.'**
  String friendsReceived(String name);

  /// No description provided for @friendsSignIn.
  ///
  /// In en, this message translates to:
  /// **'Sign in to find and add friends.'**
  String get friendsSignIn;

  /// No description provided for @friendsCooldown.
  ///
  /// In en, this message translates to:
  /// **'Please wait before sending another request.'**
  String get friendsCooldown;

  /// No description provided for @friendsUnavailable.
  ///
  /// In en, this message translates to:
  /// **'You can’t send a request to this account.'**
  String get friendsUnavailable;

  /// No description provided for @friendsChanged.
  ///
  /// In en, this message translates to:
  /// **'This request or friendship has already changed.'**
  String get friendsChanged;

  /// No description provided for @friendsAccepted.
  ///
  /// In en, this message translates to:
  /// **'Friend request accepted.'**
  String get friendsAccepted;

  /// No description provided for @friendsDeclined.
  ///
  /// In en, this message translates to:
  /// **'Friend request declined.'**
  String get friendsDeclined;

  /// No description provided for @friendsCancelled.
  ///
  /// In en, this message translates to:
  /// **'Friend request cancelled.'**
  String get friendsCancelled;

  /// No description provided for @friendsRemoved.
  ///
  /// In en, this message translates to:
  /// **'Friend removed.'**
  String get friendsRemoved;

  /// No description provided for @friendsBlockedDone.
  ///
  /// In en, this message translates to:
  /// **'Account blocked.'**
  String get friendsBlockedDone;

  /// No description provided for @friendsUnblockedDone.
  ///
  /// In en, this message translates to:
  /// **'Account unblocked.'**
  String get friendsUnblockedDone;

  /// No description provided for @friendsSearchPrompt.
  ///
  /// In en, this message translates to:
  /// **'Search for people to add.'**
  String get friendsSearchPrompt;

  /// No description provided for @friendsSearchEmpty.
  ///
  /// In en, this message translates to:
  /// **'No users found.'**
  String get friendsSearchEmpty;

  /// No description provided for @friendsAdd.
  ///
  /// In en, this message translates to:
  /// **'Add friend'**
  String get friendsAdd;

  /// No description provided for @friendsAccept.
  ///
  /// In en, this message translates to:
  /// **'Accept'**
  String get friendsAccept;

  /// No description provided for @friendsDecline.
  ///
  /// In en, this message translates to:
  /// **'Decline'**
  String get friendsDecline;

  /// No description provided for @friendsRemove.
  ///
  /// In en, this message translates to:
  /// **'Remove'**
  String get friendsRemove;

  /// No description provided for @friendsRequestSent.
  ///
  /// In en, this message translates to:
  /// **'Friend request sent.'**
  String get friendsRequestSent;

  /// No description provided for @friendsActionFailed.
  ///
  /// In en, this message translates to:
  /// **'Something went wrong. Try again.'**
  String get friendsActionFailed;

  /// No description provided for @nchatLoading.
  ///
  /// In en, this message translates to:
  /// **'Preparing NChat...'**
  String get nchatLoading;

  /// No description provided for @nchatWelcomeTitle.
  ///
  /// In en, this message translates to:
  /// **'Welcome to NChat!'**
  String get nchatWelcomeTitle;

  /// No description provided for @nchatWelcomeBody.
  ///
  /// In en, this message translates to:
  /// **'A cozy space to chat with the community.'**
  String get nchatWelcomeBody;

  /// No description provided for @nchatGetStarted.
  ///
  /// In en, this message translates to:
  /// **'Get Started'**
  String get nchatGetStarted;

  /// No description provided for @nchatRegisterTitle.
  ///
  /// In en, this message translates to:
  /// **'Create your NChat profile'**
  String get nchatRegisterTitle;

  /// No description provided for @nchatRegisterBody.
  ///
  /// In en, this message translates to:
  /// **'Pick a username and avatar to get started.'**
  String get nchatRegisterBody;

  /// No description provided for @nchatUsername.
  ///
  /// In en, this message translates to:
  /// **'Username'**
  String get nchatUsername;

  /// No description provided for @nchatUsernameHint.
  ///
  /// In en, this message translates to:
  /// **'your_handle'**
  String get nchatUsernameHint;

  /// No description provided for @nchatDisplayName.
  ///
  /// In en, this message translates to:
  /// **'Display Name'**
  String get nchatDisplayName;

  /// No description provided for @nchatChooseAvatar.
  ///
  /// In en, this message translates to:
  /// **'Choose an avatar'**
  String get nchatChooseAvatar;

  /// No description provided for @nchatFinish.
  ///
  /// In en, this message translates to:
  /// **'Finish'**
  String get nchatFinish;

  /// No description provided for @nchatUsernameRequired.
  ///
  /// In en, this message translates to:
  /// **'Please enter a username.'**
  String get nchatUsernameRequired;

  /// No description provided for @nchatRegisterFailed.
  ///
  /// In en, this message translates to:
  /// **'Registration failed. Please try again.'**
  String get nchatRegisterFailed;

  /// No description provided for @nchatPassword.
  ///
  /// In en, this message translates to:
  /// **'Password'**
  String get nchatPassword;

  /// No description provided for @nchatPasswordHint.
  ///
  /// In en, this message translates to:
  /// **'At least 6 characters'**
  String get nchatPasswordHint;

  /// No description provided for @nchatPasswordRequired.
  ///
  /// In en, this message translates to:
  /// **'Password must be at least 6 characters.'**
  String get nchatPasswordRequired;

  /// No description provided for @nchatUsernameTaken.
  ///
  /// In en, this message translates to:
  /// **'That username is already taken.'**
  String get nchatUsernameTaken;

  /// No description provided for @nchatUsernameInvalid.
  ///
  /// In en, this message translates to:
  /// **'Use letters, numbers, dot or underscore only.'**
  String get nchatUsernameInvalid;

  /// No description provided for @nchatPhoto.
  ///
  /// In en, this message translates to:
  /// **'Profile photo'**
  String get nchatPhoto;

  /// No description provided for @nchatUploadPhoto.
  ///
  /// In en, this message translates to:
  /// **'Upload photo'**
  String get nchatUploadPhoto;

  /// No description provided for @nchatYourId.
  ///
  /// In en, this message translates to:
  /// **'Your NChat ID'**
  String get nchatYourId;

  /// No description provided for @nchatIdNote.
  ///
  /// In en, this message translates to:
  /// **'Your ID never changes. Your username can.'**
  String get nchatIdNote;

  /// No description provided for @nchatChecking.
  ///
  /// In en, this message translates to:
  /// **'Checking availability...'**
  String get nchatChecking;

  /// No description provided for @nchatUsernameFree.
  ///
  /// In en, this message translates to:
  /// **'Username is available'**
  String get nchatUsernameFree;

  /// No description provided for @nchatChannelEmpty.
  ///
  /// In en, this message translates to:
  /// **'No announcements yet.'**
  String get nchatChannelEmpty;

  /// No description provided for @nchatAnnouncementHint.
  ///
  /// In en, this message translates to:
  /// **'Write an announcement...'**
  String get nchatAnnouncementHint;

  /// No description provided for @nchatPostFailed.
  ///
  /// In en, this message translates to:
  /// **'Failed to post. Please try again.'**
  String get nchatPostFailed;

  /// No description provided for @sessionLogoutConfirm.
  ///
  /// In en, this message translates to:
  /// **'Sign out of Nova and continue as a guest?'**
  String get sessionLogoutConfirm;

  /// No description provided for @sessionSendReset.
  ///
  /// In en, this message translates to:
  /// **'Send reset link'**
  String get sessionSendReset;

  /// No description provided for @accountGuest.
  ///
  /// In en, this message translates to:
  /// **'Guest'**
  String get accountGuest;

  /// No description provided for @accountManage.
  ///
  /// In en, this message translates to:
  /// **'Manage account'**
  String get accountManage;

  /// No description provided for @reqTitle.
  ///
  /// In en, this message translates to:
  /// **'Content Requests'**
  String get reqTitle;

  /// No description provided for @reqMine.
  ///
  /// In en, this message translates to:
  /// **'Mine'**
  String get reqMine;

  /// No description provided for @reqAll.
  ///
  /// In en, this message translates to:
  /// **'All'**
  String get reqAll;

  /// No description provided for @reqOpenedBy.
  ///
  /// In en, this message translates to:
  /// **'opened {time} ago by {name}'**
  String reqOpenedBy(String time, String name);

  /// No description provided for @reqOpenedByNow.
  ///
  /// In en, this message translates to:
  /// **'opened by {name}'**
  String reqOpenedByNow(String name);

  /// No description provided for @reqCountLabel.
  ///
  /// In en, this message translates to:
  /// **'{count} requests'**
  String reqCountLabel(int count);

  /// No description provided for @reqNew.
  ///
  /// In en, this message translates to:
  /// **'New request'**
  String get reqNew;

  /// No description provided for @reqEmpty.
  ///
  /// In en, this message translates to:
  /// **'No requests yet'**
  String get reqEmpty;

  /// No description provided for @reqEmptyMine.
  ///
  /// In en, this message translates to:
  /// **'You haven\'t requested anything yet'**
  String get reqEmptyMine;

  /// No description provided for @reqDetail.
  ///
  /// In en, this message translates to:
  /// **'Request'**
  String get reqDetail;

  /// No description provided for @reqVote.
  ///
  /// In en, this message translates to:
  /// **'Vote'**
  String get reqVote;

  /// No description provided for @reqVotes.
  ///
  /// In en, this message translates to:
  /// **'{count} votes'**
  String reqVotes(int count);

  /// No description provided for @reqProgress.
  ///
  /// In en, this message translates to:
  /// **'Progress'**
  String get reqProgress;

  /// No description provided for @reqProgressDone.
  ///
  /// In en, this message translates to:
  /// **'{percent}% done'**
  String reqProgressDone(int percent);

  /// No description provided for @reqType.
  ///
  /// In en, this message translates to:
  /// **'Type'**
  String get reqType;

  /// No description provided for @reqEpisodes.
  ///
  /// In en, this message translates to:
  /// **'Episodes'**
  String get reqEpisodes;

  /// No description provided for @reqGenre.
  ///
  /// In en, this message translates to:
  /// **'Genre'**
  String get reqGenre;

  /// No description provided for @reqStudio.
  ///
  /// In en, this message translates to:
  /// **'Studio'**
  String get reqStudio;

  /// No description provided for @reqSearchHint.
  ///
  /// In en, this message translates to:
  /// **'Search requests...'**
  String get reqSearchHint;

  /// No description provided for @reqAnon.
  ///
  /// In en, this message translates to:
  /// **'Otaku'**
  String get reqAnon;

  /// No description provided for @reqDetails.
  ///
  /// In en, this message translates to:
  /// **'Details'**
  String get reqDetails;

  /// No description provided for @reqMinutes.
  ///
  /// In en, this message translates to:
  /// **'{count} min'**
  String reqMinutes(int count);

  /// No description provided for @reqVoteCount.
  ///
  /// In en, this message translates to:
  /// **'Vote · {count}'**
  String reqVoteCount(int count);

  /// No description provided for @reqVotedCount.
  ///
  /// In en, this message translates to:
  /// **'Voted · {count}'**
  String reqVotedCount(int count);

  /// No description provided for @reqYear.
  ///
  /// In en, this message translates to:
  /// **'Year'**
  String get reqYear;

  /// No description provided for @reqStatus.
  ///
  /// In en, this message translates to:
  /// **'Status'**
  String get reqStatus;

  /// No description provided for @reqPriority.
  ///
  /// In en, this message translates to:
  /// **'Priority'**
  String get reqPriority;

  /// No description provided for @reqRequestedBy.
  ///
  /// In en, this message translates to:
  /// **'Requested by'**
  String get reqRequestedBy;

  /// No description provided for @reqReason.
  ///
  /// In en, this message translates to:
  /// **'Reason'**
  String get reqReason;

  /// No description provided for @reqComments.
  ///
  /// In en, this message translates to:
  /// **'Comments'**
  String get reqComments;

  /// No description provided for @reqNoComments.
  ///
  /// In en, this message translates to:
  /// **'No comments yet'**
  String get reqNoComments;

  /// No description provided for @reqCommentCancel.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get reqCommentCancel;

  /// No description provided for @reqCommentCopied.
  ///
  /// In en, this message translates to:
  /// **'Copied'**
  String get reqCommentCopied;

  /// No description provided for @reqCommentCopy.
  ///
  /// In en, this message translates to:
  /// **'Copy text'**
  String get reqCommentCopy;

  /// No description provided for @reqCommentDelete.
  ///
  /// In en, this message translates to:
  /// **'Delete'**
  String get reqCommentDelete;

  /// No description provided for @reqCommentEdit.
  ///
  /// In en, this message translates to:
  /// **'Edit'**
  String get reqCommentEdit;

  /// No description provided for @reqCommentEditSaved.
  ///
  /// In en, this message translates to:
  /// **'Comment updated'**
  String get reqCommentEditSaved;

  /// No description provided for @reqCommentEdited.
  ///
  /// In en, this message translates to:
  /// **'edited'**
  String get reqCommentEdited;

  /// No description provided for @reqCommentEmptyBody.
  ///
  /// In en, this message translates to:
  /// **'Be the first to comment on this request.'**
  String get reqCommentEmptyBody;

  /// No description provided for @reqCommentEmptyTitle.
  ///
  /// In en, this message translates to:
  /// **'Start the conversation'**
  String get reqCommentEmptyTitle;

  /// No description provided for @reqCommentHideReplies.
  ///
  /// In en, this message translates to:
  /// **'Hide replies'**
  String get reqCommentHideReplies;

  /// No description provided for @reqCommentPin.
  ///
  /// In en, this message translates to:
  /// **'Pin'**
  String get reqCommentPin;

  /// No description provided for @reqCommentPinned.
  ///
  /// In en, this message translates to:
  /// **'Pinned'**
  String get reqCommentPinned;

  /// No description provided for @reqCommentReply.
  ///
  /// In en, this message translates to:
  /// **'Reply'**
  String get reqCommentReply;

  /// No description provided for @reqCommentReplyingTo.
  ///
  /// In en, this message translates to:
  /// **'Replying to {name}'**
  String reqCommentReplyingTo(String name);

  /// No description provided for @reqCommentReport.
  ///
  /// In en, this message translates to:
  /// **'Report'**
  String get reqCommentReport;

  /// No description provided for @reqCommentSave.
  ///
  /// In en, this message translates to:
  /// **'Save'**
  String get reqCommentSave;

  /// No description provided for @reqCommentShowReplies.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Show 1 reply} other{Show {count} replies}}'**
  String reqCommentShowReplies(int count);

  /// No description provided for @reqCommentSortNewest.
  ///
  /// In en, this message translates to:
  /// **'Newest'**
  String get reqCommentSortNewest;

  /// No description provided for @reqCommentSortOldest.
  ///
  /// In en, this message translates to:
  /// **'Oldest'**
  String get reqCommentSortOldest;

  /// No description provided for @reqCommentSortTop.
  ///
  /// In en, this message translates to:
  /// **'Top'**
  String get reqCommentSortTop;

  /// No description provided for @reqCommentUnpin.
  ///
  /// In en, this message translates to:
  /// **'Unpin'**
  String get reqCommentUnpin;

  /// No description provided for @reqCommentHint.
  ///
  /// In en, this message translates to:
  /// **'Write a comment...'**
  String get reqCommentHint;

  /// No description provided for @reqCommentSent.
  ///
  /// In en, this message translates to:
  /// **'Comment sent'**
  String get reqCommentSent;

  /// No description provided for @reqFormTitle.
  ///
  /// In en, this message translates to:
  /// **'New request'**
  String get reqFormTitle;

  /// No description provided for @reqFieldTitle.
  ///
  /// In en, this message translates to:
  /// **'Title'**
  String get reqFieldTitle;

  /// No description provided for @reqFieldTitleHint.
  ///
  /// In en, this message translates to:
  /// **'Type a title to autofill'**
  String get reqFieldTitleHint;

  /// No description provided for @reqFieldJapanese.
  ///
  /// In en, this message translates to:
  /// **'Japanese title'**
  String get reqFieldJapanese;

  /// No description provided for @reqFieldEpisodes.
  ///
  /// In en, this message translates to:
  /// **'Episodes'**
  String get reqFieldEpisodes;

  /// No description provided for @reqFieldGenre.
  ///
  /// In en, this message translates to:
  /// **'Genre'**
  String get reqFieldGenre;

  /// No description provided for @reqFieldGenreHint.
  ///
  /// In en, this message translates to:
  /// **'Action, Fantasy, ...'**
  String get reqFieldGenreHint;

  /// No description provided for @reqFieldStudio.
  ///
  /// In en, this message translates to:
  /// **'Studio'**
  String get reqFieldStudio;

  /// No description provided for @reqFieldAiring.
  ///
  /// In en, this message translates to:
  /// **'Airing status'**
  String get reqFieldAiring;

  /// No description provided for @reqFieldPriority.
  ///
  /// In en, this message translates to:
  /// **'Priority'**
  String get reqFieldPriority;

  /// No description provided for @reqFieldReason.
  ///
  /// In en, this message translates to:
  /// **'Why should this be added?'**
  String get reqFieldReason;

  /// No description provided for @reqFieldReasonHint.
  ///
  /// In en, this message translates to:
  /// **'Tell us why this anime matters'**
  String get reqFieldReasonHint;

  /// No description provided for @reqSubmit.
  ///
  /// In en, this message translates to:
  /// **'Send request'**
  String get reqSubmit;

  /// No description provided for @reqSubmitting.
  ///
  /// In en, this message translates to:
  /// **'Sending...'**
  String get reqSubmitting;

  /// No description provided for @reqSubmitted.
  ///
  /// In en, this message translates to:
  /// **'Request sent!'**
  String get reqSubmitted;

  /// No description provided for @reqErrTitle.
  ///
  /// In en, this message translates to:
  /// **'Use 2–160 characters for the title'**
  String get reqErrTitle;

  /// No description provided for @reqErrReason.
  ///
  /// In en, this message translates to:
  /// **'Use 10–1,000 characters for the reason'**
  String get reqErrReason;

  /// No description provided for @reqErrEpisodes.
  ///
  /// In en, this message translates to:
  /// **'Episodes must be between 0 and 10000'**
  String get reqErrEpisodes;

  /// No description provided for @reqAiringAiring.
  ///
  /// In en, this message translates to:
  /// **'Airing'**
  String get reqAiringAiring;

  /// No description provided for @reqAiringFinished.
  ///
  /// In en, this message translates to:
  /// **'Finished'**
  String get reqAiringFinished;

  /// No description provided for @reqAiringUpcoming.
  ///
  /// In en, this message translates to:
  /// **'Upcoming'**
  String get reqAiringUpcoming;

  /// No description provided for @reqStatusPending.
  ///
  /// In en, this message translates to:
  /// **'Pending'**
  String get reqStatusPending;

  /// No description provided for @reqStatusUnderReview.
  ///
  /// In en, this message translates to:
  /// **'Under review'**
  String get reqStatusUnderReview;

  /// No description provided for @reqStatusProcessing.
  ///
  /// In en, this message translates to:
  /// **'Processing'**
  String get reqStatusProcessing;

  /// No description provided for @reqStatusCompleted.
  ///
  /// In en, this message translates to:
  /// **'Completed'**
  String get reqStatusCompleted;

  /// No description provided for @reqStatusCancelled.
  ///
  /// In en, this message translates to:
  /// **'Cancelled'**
  String get reqStatusCancelled;

  /// No description provided for @reqDuplicate.
  ///
  /// In en, this message translates to:
  /// **'This title has already been requested. Open it to vote or follow its progress.'**
  String get reqDuplicate;

  /// No description provided for @reqCooldown.
  ///
  /// In en, this message translates to:
  /// **'Too many requests. Wait before trying again.'**
  String get reqCooldown;

  /// No description provided for @reqChanged.
  ///
  /// In en, this message translates to:
  /// **'This request changed. Refresh and try again.'**
  String get reqChanged;

  /// No description provided for @reqDenied.
  ///
  /// In en, this message translates to:
  /// **'You cannot make this change.'**
  String get reqDenied;

  /// No description provided for @reqTrending.
  ///
  /// In en, this message translates to:
  /// **'Trending'**
  String get reqTrending;

  /// No description provided for @reqMostRequested.
  ///
  /// In en, this message translates to:
  /// **'Most requested'**
  String get reqMostRequested;

  /// No description provided for @reqMyRequests.
  ///
  /// In en, this message translates to:
  /// **'My requests'**
  String get reqMyRequests;

  /// No description provided for @reqAdmin.
  ///
  /// In en, this message translates to:
  /// **'Review queue'**
  String get reqAdmin;

  /// No description provided for @reqUpdated.
  ///
  /// In en, this message translates to:
  /// **'Recently updated'**
  String get reqUpdated;

  /// No description provided for @reqCategorySeries.
  ///
  /// In en, this message translates to:
  /// **'Series'**
  String get reqCategorySeries;

  /// No description provided for @reqCached.
  ///
  /// In en, this message translates to:
  /// **'Showing saved requests'**
  String get reqCached;

  /// No description provided for @reqNextPage.
  ///
  /// In en, this message translates to:
  /// **'Load more requests'**
  String get reqNextPage;

  /// No description provided for @reqStatusUpdate.
  ///
  /// In en, this message translates to:
  /// **'{title} · {status}'**
  String reqStatusUpdate(String title, String status);

  /// No description provided for @reqStatusRejected.
  ///
  /// In en, this message translates to:
  /// **'Rejected'**
  String get reqStatusRejected;

  /// No description provided for @reqPriorityLow.
  ///
  /// In en, this message translates to:
  /// **'Low'**
  String get reqPriorityLow;

  /// No description provided for @reqPriorityNormal.
  ///
  /// In en, this message translates to:
  /// **'Normal'**
  String get reqPriorityNormal;

  /// No description provided for @reqPriorityHigh.
  ///
  /// In en, this message translates to:
  /// **'High'**
  String get reqPriorityHigh;

  /// No description provided for @reqSubmitFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not send the request, try again'**
  String get reqSubmitFailed;

  /// No description provided for @reqUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Requests need an internet connection and an active account'**
  String get reqUnavailable;

  /// No description provided for @stateNoResultsTitle.
  ///
  /// In en, this message translates to:
  /// **'No results'**
  String get stateNoResultsTitle;

  /// No description provided for @stateNoResultsBody.
  ///
  /// In en, this message translates to:
  /// **'Try a different title or spelling.'**
  String get stateNoResultsBody;

  /// No description provided for @stateNoMessagesTitle.
  ///
  /// In en, this message translates to:
  /// **'No messages yet'**
  String get stateNoMessagesTitle;

  /// No description provided for @stateNoMessagesBody.
  ///
  /// In en, this message translates to:
  /// **'Start a conversation from the search bar.'**
  String get stateNoMessagesBody;

  /// No description provided for @stateMaintenanceTitle.
  ///
  /// In en, this message translates to:
  /// **'Temporarily unavailable'**
  String get stateMaintenanceTitle;

  /// No description provided for @stateMaintenanceBody.
  ///
  /// In en, this message translates to:
  /// **'This feature is paused right now. Please check back later.'**
  String get stateMaintenanceBody;

  /// No description provided for @statePermissionTitle.
  ///
  /// In en, this message translates to:
  /// **'Permission needed'**
  String get statePermissionTitle;

  /// No description provided for @statePermissionBody.
  ///
  /// In en, this message translates to:
  /// **'Nova needs this permission to continue.'**
  String get statePermissionBody;

  /// No description provided for @stateOpenSettings.
  ///
  /// In en, this message translates to:
  /// **'Open settings'**
  String get stateOpenSettings;

  /// No description provided for @stateAuthErrorTitle.
  ///
  /// In en, this message translates to:
  /// **'Sign-in problem'**
  String get stateAuthErrorTitle;

  /// No description provided for @stateAuthErrorBody.
  ///
  /// In en, this message translates to:
  /// **'We couldn\'t verify your account. Try signing in again.'**
  String get stateAuthErrorBody;

  /// No description provided for @stateGoBack.
  ///
  /// In en, this message translates to:
  /// **'Go back'**
  String get stateGoBack;

  /// No description provided for @sheetClose.
  ///
  /// In en, this message translates to:
  /// **'Close'**
  String get sheetClose;

  /// No description provided for @sheetDone.
  ///
  /// In en, this message translates to:
  /// **'Done'**
  String get sheetDone;

  /// No description provided for @langOngoing.
  ///
  /// In en, this message translates to:
  /// **'Ongoing'**
  String get langOngoing;

  /// No description provided for @langCompleted.
  ///
  /// In en, this message translates to:
  /// **'Completed'**
  String get langCompleted;

  /// No description provided for @langGenres.
  ///
  /// In en, this message translates to:
  /// **'Genres'**
  String get langGenres;

  /// No description provided for @langWatchNow.
  ///
  /// In en, this message translates to:
  /// **'Watch now'**
  String get langWatchNow;

  /// No description provided for @langEpisodes.
  ///
  /// In en, this message translates to:
  /// **'Episodes'**
  String get langEpisodes;

  /// No description provided for @langMarkAll.
  ///
  /// In en, this message translates to:
  /// **'Mark all watched'**
  String get langMarkAll;

  /// No description provided for @langReset.
  ///
  /// In en, this message translates to:
  /// **'Reset progress'**
  String get langReset;

  /// No description provided for @langLoadingStream.
  ///
  /// In en, this message translates to:
  /// **'Finding a server...'**
  String get langLoadingStream;

  /// No description provided for @langNoStream.
  ///
  /// In en, this message translates to:
  /// **'No server available for this episode.'**
  String get langNoStream;

  /// No description provided for @langStreamFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t load a server. Please try again.'**
  String get langStreamFailed;

  /// No description provided for @langCancel.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get langCancel;

  /// No description provided for @langSearchHint.
  ///
  /// In en, this message translates to:
  /// **'Search anime...'**
  String get langSearchHint;

  /// No description provided for @langWatched.
  ///
  /// In en, this message translates to:
  /// **'Watched'**
  String get langWatched;

  /// No description provided for @settingsSubtitles.
  ///
  /// In en, this message translates to:
  /// **'Subtitles'**
  String get settingsSubtitles;

  /// No description provided for @settingsLogs.
  ///
  /// In en, this message translates to:
  /// **'Logs'**
  String get settingsLogs;

  /// No description provided for @settingsProviders.
  ///
  /// In en, this message translates to:
  /// **'Providers'**
  String get settingsProviders;

  /// No description provided for @uiSystemMode.
  ///
  /// In en, this message translates to:
  /// **'System'**
  String get uiSystemMode;

  /// No description provided for @uiLightMode.
  ///
  /// In en, this message translates to:
  /// **'Light'**
  String get uiLightMode;

  /// No description provided for @uiDarkMode.
  ///
  /// In en, this message translates to:
  /// **'Dark'**
  String get uiDarkMode;

  /// No description provided for @loginWelcomeTitle.
  ///
  /// In en, this message translates to:
  /// **'Welcome back'**
  String get loginWelcomeTitle;

  /// No description provided for @loginWelcomeSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Sign in to sync your list and join the community.'**
  String get loginWelcomeSubtitle;

  /// No description provided for @registerTitle.
  ///
  /// In en, this message translates to:
  /// **'Create account'**
  String get registerTitle;

  /// No description provided for @registerSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Set up your profile to unlock chat and requests.'**
  String get registerSubtitle;

  /// No description provided for @loginNicknameLabel.
  ///
  /// In en, this message translates to:
  /// **'Display name'**
  String get loginNicknameLabel;

  /// No description provided for @loginNicknameHint.
  ///
  /// In en, this message translates to:
  /// **'How others will see you'**
  String get loginNicknameHint;

  /// No description provided for @loginEmailLabel.
  ///
  /// In en, this message translates to:
  /// **'Email'**
  String get loginEmailLabel;

  /// No description provided for @loginEmailHint.
  ///
  /// In en, this message translates to:
  /// **'you@example.com'**
  String get loginEmailHint;

  /// No description provided for @loginIdentifierLabel.
  ///
  /// In en, this message translates to:
  /// **'Email or username'**
  String get loginIdentifierLabel;

  /// No description provided for @loginIdentifierHint.
  ///
  /// In en, this message translates to:
  /// **'you@example.com or username'**
  String get loginIdentifierHint;

  /// No description provided for @loginPasswordLabel.
  ///
  /// In en, this message translates to:
  /// **'Password'**
  String get loginPasswordLabel;

  /// No description provided for @loginPasswordHint.
  ///
  /// In en, this message translates to:
  /// **'Enter your password'**
  String get loginPasswordHint;

  /// No description provided for @loginConfirmPasswordLabel.
  ///
  /// In en, this message translates to:
  /// **'Confirm password'**
  String get loginConfirmPasswordLabel;

  /// No description provided for @loginConfirmPasswordHint.
  ///
  /// In en, this message translates to:
  /// **'Re-enter your password'**
  String get loginConfirmPasswordHint;

  /// No description provided for @loginForgotPassword.
  ///
  /// In en, this message translates to:
  /// **'Forgot your password?'**
  String get loginForgotPassword;

  /// No description provided for @loginSubmit.
  ///
  /// In en, this message translates to:
  /// **'Log In'**
  String get loginSubmit;

  /// No description provided for @registerSubmit.
  ///
  /// In en, this message translates to:
  /// **'Sign Up'**
  String get registerSubmit;

  /// No description provided for @loginHaveAccount.
  ///
  /// In en, this message translates to:
  /// **'Already have an account?'**
  String get loginHaveAccount;

  /// No description provided for @loginNoAccount.
  ///
  /// In en, this message translates to:
  /// **'Don\'t have an account?'**
  String get loginNoAccount;

  /// No description provided for @loginToLogin.
  ///
  /// In en, this message translates to:
  /// **'Log in'**
  String get loginToLogin;

  /// No description provided for @loginToRegister.
  ///
  /// In en, this message translates to:
  /// **'Sign up'**
  String get loginToRegister;

  /// No description provided for @loginResetEnterEmail.
  ///
  /// In en, this message translates to:
  /// **'Enter your email to reset your password.'**
  String get loginResetEnterEmail;

  /// No description provided for @loginResetSent.
  ///
  /// In en, this message translates to:
  /// **'If an account matches this email, a reset link will arrive shortly.'**
  String get loginResetSent;

  /// No description provided for @loginErrorEmptyFields.
  ///
  /// In en, this message translates to:
  /// **'Please fill in all required fields.'**
  String get loginErrorEmptyFields;

  /// No description provided for @loginErrorPasswordMismatch.
  ///
  /// In en, this message translates to:
  /// **'Passwords do not match.'**
  String get loginErrorPasswordMismatch;

  /// No description provided for @loginErrorInvalidEmail.
  ///
  /// In en, this message translates to:
  /// **'That email address looks invalid.'**
  String get loginErrorInvalidEmail;

  /// No description provided for @loginErrorUserNotFound.
  ///
  /// In en, this message translates to:
  /// **'No account found with that email.'**
  String get loginErrorUserNotFound;

  /// No description provided for @loginErrorWrongPassword.
  ///
  /// In en, this message translates to:
  /// **'Incorrect email or password.'**
  String get loginErrorWrongPassword;

  /// No description provided for @loginErrorEmailInUse.
  ///
  /// In en, this message translates to:
  /// **'An account already exists with that email.'**
  String get loginErrorEmailInUse;

  /// No description provided for @loginErrorWeakPassword.
  ///
  /// In en, this message translates to:
  /// **'Use at least 8 characters for your password.'**
  String get loginErrorWeakPassword;

  /// No description provided for @loginErrorNetwork.
  ///
  /// In en, this message translates to:
  /// **'Network error. Check your connection and try again.'**
  String get loginErrorNetwork;

  /// No description provided for @loginErrorTooMany.
  ///
  /// In en, this message translates to:
  /// **'Too many attempts. Please try again later.'**
  String get loginErrorTooMany;

  /// No description provided for @loginErrorGeneric.
  ///
  /// In en, this message translates to:
  /// **'Something went wrong. Please try again.'**
  String get loginErrorGeneric;

  /// No description provided for @loginErrorUsernameNotFound.
  ///
  /// In en, this message translates to:
  /// **'No account uses that username.'**
  String get loginErrorUsernameNotFound;

  /// No description provided for @loginErrorUsernameLookup.
  ///
  /// In en, this message translates to:
  /// **'Could not reach the server to check that username. Check your connection.'**
  String get loginErrorUsernameLookup;

  /// No description provided for @loginErrorUsernameTaken.
  ///
  /// In en, this message translates to:
  /// **'That username is already taken.'**
  String get loginErrorUsernameTaken;

  /// No description provided for @loginErrorUsernameInvalid.
  ///
  /// In en, this message translates to:
  /// **'That username is not allowed.'**
  String get loginErrorUsernameInvalid;

  /// No description provided for @loginDisplayNameLabel.
  ///
  /// In en, this message translates to:
  /// **'Display Name'**
  String get loginDisplayNameLabel;

  /// No description provided for @loginDisplayNameHint.
  ///
  /// In en, this message translates to:
  /// **'How others will see you'**
  String get loginDisplayNameHint;

  /// No description provided for @usernameChecking.
  ///
  /// In en, this message translates to:
  /// **'Checking availability...'**
  String get usernameChecking;

  /// No description provided for @usernameAvailable.
  ///
  /// In en, this message translates to:
  /// **'Username is available'**
  String get usernameAvailable;

  /// No description provided for @usernameTaken.
  ///
  /// In en, this message translates to:
  /// **'That username is already taken'**
  String get usernameTaken;

  /// No description provided for @usernameTooShort.
  ///
  /// In en, this message translates to:
  /// **'Username must be at least 3 characters'**
  String get usernameTooShort;

  /// No description provided for @usernameTooLong.
  ///
  /// In en, this message translates to:
  /// **'Username must be 20 characters or fewer'**
  String get usernameTooLong;

  /// No description provided for @usernameInvalidChars.
  ///
  /// In en, this message translates to:
  /// **'Use lowercase letters, numbers, dot or underscore only'**
  String get usernameInvalidChars;

  /// No description provided for @usernameReserved.
  ///
  /// In en, this message translates to:
  /// **'That username is reserved and cannot be used'**
  String get usernameReserved;

  /// No description provided for @usernameInappropriate.
  ///
  /// In en, this message translates to:
  /// **'That username is not allowed'**
  String get usernameInappropriate;

  /// No description provided for @usernameCheckFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not check availability. Check your connection.'**
  String get usernameCheckFailed;

  /// No description provided for @passwordStrengthWeak.
  ///
  /// In en, this message translates to:
  /// **'Weak'**
  String get passwordStrengthWeak;

  /// No description provided for @passwordStrengthFair.
  ///
  /// In en, this message translates to:
  /// **'Fair'**
  String get passwordStrengthFair;

  /// No description provided for @passwordStrengthGood.
  ///
  /// In en, this message translates to:
  /// **'Good'**
  String get passwordStrengthGood;

  /// No description provided for @passwordStrengthStrong.
  ///
  /// In en, this message translates to:
  /// **'Strong'**
  String get passwordStrengthStrong;

  /// No description provided for @passwordStrengthLabel.
  ///
  /// In en, this message translates to:
  /// **'Password strength'**
  String get passwordStrengthLabel;

  /// No description provided for @passwordRuleMinLength.
  ///
  /// In en, this message translates to:
  /// **'At least {count} characters'**
  String passwordRuleMinLength(int count);

  /// No description provided for @passwordRuleLowercase.
  ///
  /// In en, this message translates to:
  /// **'One lowercase letter'**
  String get passwordRuleLowercase;

  /// No description provided for @passwordRuleUppercase.
  ///
  /// In en, this message translates to:
  /// **'One uppercase letter'**
  String get passwordRuleUppercase;

  /// No description provided for @passwordRuleNumber.
  ///
  /// In en, this message translates to:
  /// **'One number'**
  String get passwordRuleNumber;

  /// No description provided for @passwordRuleSymbol.
  ///
  /// In en, this message translates to:
  /// **'One symbol'**
  String get passwordRuleSymbol;

  /// No description provided for @accountRankEntry.
  ///
  /// In en, this message translates to:
  /// **'Rank & Achievements'**
  String get accountRankEntry;

  /// No description provided for @accountRankEntrySub.
  ///
  /// In en, this message translates to:
  /// **'See your ranks, badges and the leaderboard'**
  String get accountRankEntrySub;

  /// No description provided for @rankAchievementsTitle.
  ///
  /// In en, this message translates to:
  /// **'Rank & Achievements'**
  String get rankAchievementsTitle;

  /// No description provided for @nchatAccountTitle.
  ///
  /// In en, this message translates to:
  /// **'NChat Account'**
  String get nchatAccountTitle;

  /// No description provided for @nchatAccountSection.
  ///
  /// In en, this message translates to:
  /// **'Account'**
  String get nchatAccountSection;

  /// No description provided for @nchatAccountStatus.
  ///
  /// In en, this message translates to:
  /// **'Status'**
  String get nchatAccountStatus;

  /// No description provided for @nchatAccountStatusOnline.
  ///
  /// In en, this message translates to:
  /// **'Online'**
  String get nchatAccountStatusOnline;

  /// No description provided for @nchatAccountStatusAway.
  ///
  /// In en, this message translates to:
  /// **'Away'**
  String get nchatAccountStatusAway;

  /// No description provided for @nchatAccountStatusBusy.
  ///
  /// In en, this message translates to:
  /// **'Do Not Disturb'**
  String get nchatAccountStatusBusy;

  /// No description provided for @nchatAccountStatusOffline.
  ///
  /// In en, this message translates to:
  /// **'Offline'**
  String get nchatAccountStatusOffline;

  /// No description provided for @nchatAccountCustomStatus.
  ///
  /// In en, this message translates to:
  /// **'Custom status'**
  String get nchatAccountCustomStatus;

  /// No description provided for @nchatAccountCustomStatusHint.
  ///
  /// In en, this message translates to:
  /// **'What\'s on your mind?'**
  String get nchatAccountCustomStatusHint;

  /// No description provided for @nchatAccountCustomStatusClear.
  ///
  /// In en, this message translates to:
  /// **'Clear status'**
  String get nchatAccountCustomStatusClear;

  /// No description provided for @nchatAccountIdentity.
  ///
  /// In en, this message translates to:
  /// **'Identity'**
  String get nchatAccountIdentity;

  /// No description provided for @nchatAccountId.
  ///
  /// In en, this message translates to:
  /// **'NChat ID'**
  String get nchatAccountId;

  /// No description provided for @nchatAccountUsername.
  ///
  /// In en, this message translates to:
  /// **'Username'**
  String get nchatAccountUsername;

  /// No description provided for @nchatAccountDisplayName.
  ///
  /// In en, this message translates to:
  /// **'Display name'**
  String get nchatAccountDisplayName;

  /// No description provided for @nchatAccountBio.
  ///
  /// In en, this message translates to:
  /// **'Bio'**
  String get nchatAccountBio;

  /// No description provided for @nchatAccountBioHint.
  ///
  /// In en, this message translates to:
  /// **'Tell people a little about yourself'**
  String get nchatAccountBioHint;

  /// No description provided for @nchatAccountPrivacy.
  ///
  /// In en, this message translates to:
  /// **'Privacy'**
  String get nchatAccountPrivacy;

  /// No description provided for @nchatAccountLastSeen.
  ///
  /// In en, this message translates to:
  /// **'Show last seen'**
  String get nchatAccountLastSeen;

  /// No description provided for @nchatAccountReadReceipts.
  ///
  /// In en, this message translates to:
  /// **'Send read receipts'**
  String get nchatAccountReadReceipts;

  /// No description provided for @nchatAccountOnlineVisible.
  ///
  /// In en, this message translates to:
  /// **'Show when I\'m online'**
  String get nchatAccountOnlineVisible;

  /// No description provided for @nchatAccountNotifications.
  ///
  /// In en, this message translates to:
  /// **'Notifications'**
  String get nchatAccountNotifications;

  /// No description provided for @nchatAccountMessagePreview.
  ///
  /// In en, this message translates to:
  /// **'Show message preview'**
  String get nchatAccountMessagePreview;

  /// No description provided for @nchatAccountSaved.
  ///
  /// In en, this message translates to:
  /// **'Saved'**
  String get nchatAccountSaved;

  /// No description provided for @nchatAccountSaveFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not save. Try again.'**
  String get nchatAccountSaveFailed;

  /// No description provided for @nchatAccountCopiedId.
  ///
  /// In en, this message translates to:
  /// **'NChat ID copied'**
  String get nchatAccountCopiedId;

  /// No description provided for @ncSearchChats.
  ///
  /// In en, this message translates to:
  /// **'Search chats'**
  String get ncSearchChats;

  /// No description provided for @ncWelcomeTitle.
  ///
  /// In en, this message translates to:
  /// **'Welcome to NChat'**
  String get ncWelcomeTitle;

  /// No description provided for @ncWelcomeBody.
  ///
  /// In en, this message translates to:
  /// **'Start a conversation with your friends, follow channels, and keep everything in one place.'**
  String get ncWelcomeBody;

  /// No description provided for @ncContactsSection.
  ///
  /// In en, this message translates to:
  /// **'Your contacts on NChat'**
  String get ncContactsSection;

  /// No description provided for @ncPinnedSection.
  ///
  /// In en, this message translates to:
  /// **'Pinned'**
  String get ncPinnedSection;

  /// No description provided for @ncPinnedMessage.
  ///
  /// In en, this message translates to:
  /// **'Pinned Message'**
  String get ncPinnedMessage;

  /// No description provided for @ncPinnedMessageNumbered.
  ///
  /// In en, this message translates to:
  /// **'Pinned Message #{index}'**
  String ncPinnedMessageNumbered(int index);

  /// No description provided for @ncOtherChats.
  ///
  /// In en, this message translates to:
  /// **'Other chats ({count})'**
  String ncOtherChats(int count);

  /// No description provided for @ncNewChat.
  ///
  /// In en, this message translates to:
  /// **'New chat'**
  String get ncNewChat;

  /// No description provided for @ncCamera.
  ///
  /// In en, this message translates to:
  /// **'Camera'**
  String get ncCamera;

  /// No description provided for @ncAttach.
  ///
  /// In en, this message translates to:
  /// **'Attach'**
  String get ncAttach;

  /// No description provided for @ncChatNotAllowed.
  ///
  /// In en, this message translates to:
  /// **'Your account can\'t start chats yet. Verify your account first.'**
  String get ncChatNotAllowed;

  /// No description provided for @ncUsernameCooldown.
  ///
  /// In en, this message translates to:
  /// **'You can change your username again in {days} days.'**
  String ncUsernameCooldown(int days);

  /// No description provided for @ncUsernameCooldownSoon.
  ///
  /// In en, this message translates to:
  /// **'You can change your username again tomorrow.'**
  String get ncUsernameCooldownSoon;

  /// No description provided for @ncUsernameCooldownHint.
  ///
  /// In en, this message translates to:
  /// **'Changing this locks your username for 14 days.'**
  String get ncUsernameCooldownHint;

  /// No description provided for @ncMarkUnread.
  ///
  /// In en, this message translates to:
  /// **'Mark as unread'**
  String get ncMarkUnread;

  /// No description provided for @ncMarkRead.
  ///
  /// In en, this message translates to:
  /// **'Mark as read'**
  String get ncMarkRead;

  /// No description provided for @ncPin.
  ///
  /// In en, this message translates to:
  /// **'Pin'**
  String get ncPin;

  /// No description provided for @ncUnpin.
  ///
  /// In en, this message translates to:
  /// **'Unpin'**
  String get ncUnpin;

  /// No description provided for @ncPinnedCount.
  ///
  /// In en, this message translates to:
  /// **'{count} Pinned Messages'**
  String ncPinnedCount(int count);

  /// No description provided for @ncUnpinAll.
  ///
  /// In en, this message translates to:
  /// **'Unpin all Messages'**
  String get ncUnpinAll;

  /// No description provided for @ncUnpinAllConfirm.
  ///
  /// In en, this message translates to:
  /// **'Unpin all messages in this chat?'**
  String get ncUnpinAllConfirm;

  /// No description provided for @ncMute.
  ///
  /// In en, this message translates to:
  /// **'Mute'**
  String get ncMute;

  /// No description provided for @ncUnmute.
  ///
  /// In en, this message translates to:
  /// **'Unmute'**
  String get ncUnmute;

  /// No description provided for @ncSelect.
  ///
  /// In en, this message translates to:
  /// **'Select'**
  String get ncSelect;

  /// No description provided for @ncAddToFolder.
  ///
  /// In en, this message translates to:
  /// **'Add to folder'**
  String get ncAddToFolder;

  /// No description provided for @ncArchive.
  ///
  /// In en, this message translates to:
  /// **'Archive'**
  String get ncArchive;

  /// No description provided for @ncUnarchive.
  ///
  /// In en, this message translates to:
  /// **'Unarchive'**
  String get ncUnarchive;

  /// No description provided for @ncDelete.
  ///
  /// In en, this message translates to:
  /// **'Delete'**
  String get ncDelete;

  /// No description provided for @ncDeleteChatConfirm.
  ///
  /// In en, this message translates to:
  /// **'Delete this chat? This cannot be undone.'**
  String get ncDeleteChatConfirm;

  /// No description provided for @ncFolders.
  ///
  /// In en, this message translates to:
  /// **'Folders'**
  String get ncFolders;

  /// No description provided for @ncNewFolder.
  ///
  /// In en, this message translates to:
  /// **'New folder'**
  String get ncNewFolder;

  /// No description provided for @ncFolderName.
  ///
  /// In en, this message translates to:
  /// **'Folder name'**
  String get ncFolderName;

  /// No description provided for @ncRenameFolder.
  ///
  /// In en, this message translates to:
  /// **'Rename folder'**
  String get ncRenameFolder;

  /// No description provided for @ncDeleteFolder.
  ///
  /// In en, this message translates to:
  /// **'Delete folder'**
  String get ncDeleteFolder;

  /// No description provided for @ncNoFolders.
  ///
  /// In en, this message translates to:
  /// **'No folders yet'**
  String get ncNoFolders;

  /// No description provided for @ncArchived.
  ///
  /// In en, this message translates to:
  /// **'Archived'**
  String get ncArchived;

  /// No description provided for @ncNoArchived.
  ///
  /// In en, this message translates to:
  /// **'No archived chats'**
  String get ncNoArchived;

  /// No description provided for @ncSearchTitle.
  ///
  /// In en, this message translates to:
  /// **'Search'**
  String get ncSearchTitle;

  /// No description provided for @ncTabChats.
  ///
  /// In en, this message translates to:
  /// **'Chats'**
  String get ncTabChats;

  /// No description provided for @ncDiscoverSection.
  ///
  /// In en, this message translates to:
  /// **'Global search'**
  String get ncDiscoverSection;

  /// No description provided for @ncInviteInvalid.
  ///
  /// In en, this message translates to:
  /// **'This invite link is invalid or expired.'**
  String get ncInviteInvalid;

  /// No description provided for @ncTabContacts.
  ///
  /// In en, this message translates to:
  /// **'Contacts'**
  String get ncTabContacts;

  /// No description provided for @ncTabMessages.
  ///
  /// In en, this message translates to:
  /// **'Messages'**
  String get ncTabMessages;

  /// No description provided for @ncNoResults.
  ///
  /// In en, this message translates to:
  /// **'No results'**
  String get ncNoResults;

  /// No description provided for @ncSearchPrompt.
  ///
  /// In en, this message translates to:
  /// **'Type to search chats, contacts and messages'**
  String get ncSearchPrompt;

  /// No description provided for @ncOnline.
  ///
  /// In en, this message translates to:
  /// **'Online'**
  String get ncOnline;

  /// No description provided for @ncLastSeen.
  ///
  /// In en, this message translates to:
  /// **'Last seen recently'**
  String get ncLastSeen;

  /// No description provided for @ncTyping.
  ///
  /// In en, this message translates to:
  /// **'typing…'**
  String get ncTyping;

  /// No description provided for @ncReply.
  ///
  /// In en, this message translates to:
  /// **'Reply'**
  String get ncReply;

  /// No description provided for @ncReplyTo.
  ///
  /// In en, this message translates to:
  /// **'Reply to {name}'**
  String ncReplyTo(String name);

  /// No description provided for @ncGallerySave.
  ///
  /// In en, this message translates to:
  /// **'Save to gallery'**
  String get ncGallerySave;

  /// No description provided for @ncGallerySenderInfo.
  ///
  /// In en, this message translates to:
  /// **'Sender info'**
  String get ncGallerySenderInfo;

  /// No description provided for @ncGalleryPosition.
  ///
  /// In en, this message translates to:
  /// **'{index} of {total}'**
  String ncGalleryPosition(int index, int total);

  /// No description provided for @ncForward.
  ///
  /// In en, this message translates to:
  /// **'Forward'**
  String get ncForward;

  /// No description provided for @ncCopy.
  ///
  /// In en, this message translates to:
  /// **'Copy'**
  String get ncCopy;

  /// No description provided for @ncInfo.
  ///
  /// In en, this message translates to:
  /// **'Info'**
  String get ncInfo;

  /// No description provided for @ncMessageInfo.
  ///
  /// In en, this message translates to:
  /// **'Message info'**
  String get ncMessageInfo;

  /// No description provided for @ncSend.
  ///
  /// In en, this message translates to:
  /// **'Send'**
  String get ncSend;

  /// No description provided for @ncSending.
  ///
  /// In en, this message translates to:
  /// **'Sending'**
  String get ncSending;

  /// No description provided for @ncSent.
  ///
  /// In en, this message translates to:
  /// **'Sent'**
  String get ncSent;

  /// No description provided for @ncDelivered.
  ///
  /// In en, this message translates to:
  /// **'Delivered'**
  String get ncDelivered;

  /// No description provided for @ncDiscussion.
  ///
  /// In en, this message translates to:
  /// **'Title discussion'**
  String get ncDiscussion;

  /// No description provided for @ncJumpToLatest.
  ///
  /// In en, this message translates to:
  /// **'Jump to latest message'**
  String get ncJumpToLatest;

  /// No description provided for @ncChatSyncFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t sync messages.'**
  String get ncChatSyncFailed;

  /// No description provided for @ncActionFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t save changes. Try again.'**
  String get ncActionFailed;

  /// No description provided for @ncDiscussionPrompt.
  ///
  /// In en, this message translates to:
  /// **'Join the public discussion for this title? Other members can see your profile and messages.'**
  String get ncDiscussionPrompt;

  /// No description provided for @ncRead.
  ///
  /// In en, this message translates to:
  /// **'Read'**
  String get ncRead;

  /// No description provided for @ncDeleteMessage.
  ///
  /// In en, this message translates to:
  /// **'Delete message'**
  String get ncDeleteMessage;

  /// No description provided for @ncDeleteMessagePrompt.
  ///
  /// In en, this message translates to:
  /// **'Are you sure you want to delete this message?'**
  String get ncDeleteMessagePrompt;

  /// No description provided for @ncDeleteAlsoFor.
  ///
  /// In en, this message translates to:
  /// **'Also delete for {name}'**
  String ncDeleteAlsoFor(String name);

  /// No description provided for @ncDeleteAlsoForEveryone.
  ///
  /// In en, this message translates to:
  /// **'Also delete for everyone'**
  String get ncDeleteAlsoForEveryone;

  /// No description provided for @ncDeleteForEveryone.
  ///
  /// In en, this message translates to:
  /// **'Delete for everyone'**
  String get ncDeleteForEveryone;

  /// No description provided for @ncDeleteForEveryoneDesc.
  ///
  /// In en, this message translates to:
  /// **'Removes it from this chat for all members'**
  String get ncDeleteForEveryoneDesc;

  /// No description provided for @ncDeleteForMe.
  ///
  /// In en, this message translates to:
  /// **'Delete for me'**
  String get ncDeleteForMe;

  /// No description provided for @ncDeleteForMeDesc.
  ///
  /// In en, this message translates to:
  /// **'Hides it on your devices only'**
  String get ncDeleteForMeDesc;

  /// No description provided for @ncSelected.
  ///
  /// In en, this message translates to:
  /// **'{count} selected'**
  String ncSelected(int count);

  /// No description provided for @ncMoreReactions.
  ///
  /// In en, this message translates to:
  /// **'More reactions'**
  String get ncMoreReactions;

  /// No description provided for @ncChatSearch.
  ///
  /// In en, this message translates to:
  /// **'Search in chat'**
  String get ncChatSearch;

  /// No description provided for @ncChangeWallpaper.
  ///
  /// In en, this message translates to:
  /// **'Change wallpaper'**
  String get ncChangeWallpaper;

  /// No description provided for @ncClearHistory.
  ///
  /// In en, this message translates to:
  /// **'Clear history'**
  String get ncClearHistory;

  /// No description provided for @ncClearHistoryConfirm.
  ///
  /// In en, this message translates to:
  /// **'Clear this chat history for you only? This cannot be undone.'**
  String get ncClearHistoryConfirm;

  /// No description provided for @ncDeleteChat.
  ///
  /// In en, this message translates to:
  /// **'Delete chat'**
  String get ncDeleteChat;

  /// No description provided for @ncWallpaperNone.
  ///
  /// In en, this message translates to:
  /// **'None'**
  String get ncWallpaperNone;

  /// No description provided for @ncWallpaperDots.
  ///
  /// In en, this message translates to:
  /// **'Dots'**
  String get ncWallpaperDots;

  /// No description provided for @ncWallpaperWaves.
  ///
  /// In en, this message translates to:
  /// **'Waves'**
  String get ncWallpaperWaves;

  /// No description provided for @ncWallpaperSakura.
  ///
  /// In en, this message translates to:
  /// **'Sakura'**
  String get ncWallpaperSakura;

  /// No description provided for @ncWallpaperGrid.
  ///
  /// In en, this message translates to:
  /// **'Grid'**
  String get ncWallpaperGrid;

  /// No description provided for @ncWallpaperGlow.
  ///
  /// In en, this message translates to:
  /// **'Glow'**
  String get ncWallpaperGlow;

  /// No description provided for @ncMuteFor.
  ///
  /// In en, this message translates to:
  /// **'Mute for'**
  String get ncMuteFor;

  /// No description provided for @ncMute8h.
  ///
  /// In en, this message translates to:
  /// **'8 hours'**
  String get ncMute8h;

  /// No description provided for @ncMute1d.
  ///
  /// In en, this message translates to:
  /// **'1 day'**
  String get ncMute1d;

  /// No description provided for @ncMute1w.
  ///
  /// In en, this message translates to:
  /// **'1 week'**
  String get ncMute1w;

  /// No description provided for @ncMuteAlways.
  ///
  /// In en, this message translates to:
  /// **'Always'**
  String get ncMuteAlways;

  /// No description provided for @ncUnreadCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 unread message} other{{count} unread messages}}'**
  String ncUnreadCount(int count);

  /// No description provided for @ncCallIncoming.
  ///
  /// In en, this message translates to:
  /// **'Incoming call'**
  String get ncCallIncoming;

  /// No description provided for @ncCallOutgoing.
  ///
  /// In en, this message translates to:
  /// **'Outgoing call'**
  String get ncCallOutgoing;

  /// No description provided for @ncCallMissed.
  ///
  /// In en, this message translates to:
  /// **'Missed call'**
  String get ncCallMissed;

  /// No description provided for @ncVoiceNote.
  ///
  /// In en, this message translates to:
  /// **'Voice note'**
  String get ncVoiceNote;

  /// No description provided for @ncVoiceUnsupported.
  ///
  /// In en, this message translates to:
  /// **'Voice notes are not supported on this device yet.'**
  String get ncVoiceUnsupported;

  /// No description provided for @ncFile.
  ///
  /// In en, this message translates to:
  /// **'File'**
  String get ncFile;

  /// No description provided for @ncSubscribers.
  ///
  /// In en, this message translates to:
  /// **'{count} subscribers'**
  String ncSubscribers(String count);

  /// No description provided for @ncViews.
  ///
  /// In en, this message translates to:
  /// **'{count} views'**
  String ncViews(String count);

  /// No description provided for @ncJoin.
  ///
  /// In en, this message translates to:
  /// **'Join'**
  String get ncJoin;

  /// No description provided for @ncJoined.
  ///
  /// In en, this message translates to:
  /// **'Joined'**
  String get ncJoined;

  /// No description provided for @ncInstantView.
  ///
  /// In en, this message translates to:
  /// **'Instant view'**
  String get ncInstantView;

  /// No description provided for @ncChannelPost.
  ///
  /// In en, this message translates to:
  /// **'Channel post'**
  String get ncChannelPost;

  /// No description provided for @ncProfile.
  ///
  /// In en, this message translates to:
  /// **'Profile'**
  String get ncProfile;

  /// No description provided for @ncMainProfile.
  ///
  /// In en, this message translates to:
  /// **'Main profile'**
  String get ncMainProfile;

  /// No description provided for @ncBoard.
  ///
  /// In en, this message translates to:
  /// **'Board'**
  String get ncBoard;

  /// No description provided for @ncBio.
  ///
  /// In en, this message translates to:
  /// **'Bio'**
  String get ncBio;

  /// No description provided for @ncMemberSince.
  ///
  /// In en, this message translates to:
  /// **'Member since'**
  String get ncMemberSince;

  /// No description provided for @ncRoles.
  ///
  /// In en, this message translates to:
  /// **'Roles'**
  String get ncRoles;

  /// No description provided for @ncConnections.
  ///
  /// In en, this message translates to:
  /// **'Connections'**
  String get ncConnections;

  /// No description provided for @ncMutualServers.
  ///
  /// In en, this message translates to:
  /// **'Mutual servers'**
  String get ncMutualServers;

  /// No description provided for @ncAddFriend.
  ///
  /// In en, this message translates to:
  /// **'Add friend'**
  String get ncAddFriend;

  /// No description provided for @ncFriends.
  ///
  /// In en, this message translates to:
  /// **'Friends'**
  String get ncFriends;

  /// No description provided for @ncSendMessage.
  ///
  /// In en, this message translates to:
  /// **'Message'**
  String get ncSendMessage;

  /// No description provided for @ncCall.
  ///
  /// In en, this message translates to:
  /// **'Call'**
  String get ncCall;

  /// No description provided for @ncViewMainProfile.
  ///
  /// In en, this message translates to:
  /// **'View main profile'**
  String get ncViewMainProfile;

  /// No description provided for @ncInviteToGroup.
  ///
  /// In en, this message translates to:
  /// **'Invite to group'**
  String get ncInviteToGroup;

  /// No description provided for @ncCopyUsername.
  ///
  /// In en, this message translates to:
  /// **'Copy username'**
  String get ncCopyUsername;

  /// No description provided for @ncCopyUserId.
  ///
  /// In en, this message translates to:
  /// **'Copy user ID'**
  String get ncCopyUserId;

  /// No description provided for @ncApps.
  ///
  /// In en, this message translates to:
  /// **'Apps'**
  String get ncApps;

  /// No description provided for @ncIgnore.
  ///
  /// In en, this message translates to:
  /// **'Ignore'**
  String get ncIgnore;

  /// No description provided for @ncUnignore.
  ///
  /// In en, this message translates to:
  /// **'Stop ignoring'**
  String get ncUnignore;

  /// No description provided for @ncBlock.
  ///
  /// In en, this message translates to:
  /// **'Block'**
  String get ncBlock;

  /// No description provided for @ncUnblock.
  ///
  /// In en, this message translates to:
  /// **'Unblock'**
  String get ncUnblock;

  /// No description provided for @ncReportProfile.
  ///
  /// In en, this message translates to:
  /// **'Report profile'**
  String get ncReportProfile;

  /// No description provided for @ncCopiedUsername.
  ///
  /// In en, this message translates to:
  /// **'Username copied'**
  String get ncCopiedUsername;

  /// No description provided for @ncCopiedUserId.
  ///
  /// In en, this message translates to:
  /// **'User ID copied'**
  String get ncCopiedUserId;

  /// No description provided for @ncSecurity.
  ///
  /// In en, this message translates to:
  /// **'Security'**
  String get ncSecurity;

  /// No description provided for @ncStanding.
  ///
  /// In en, this message translates to:
  /// **'Account standing'**
  String get ncStanding;

  /// No description provided for @ncStandingClear.
  ///
  /// In en, this message translates to:
  /// **'All features are available.'**
  String get ncStandingClear;

  /// No description provided for @ncStandingWatch.
  ///
  /// In en, this message translates to:
  /// **'Streaming videos'**
  String get ncStandingWatch;

  /// No description provided for @ncStandingMedia.
  ///
  /// In en, this message translates to:
  /// **'Sending or forwarding media, files, stickers and live locations'**
  String get ncStandingMedia;

  /// No description provided for @ncStandingCalls.
  ///
  /// In en, this message translates to:
  /// **'Direct and group calls'**
  String get ncStandingCalls;

  /// No description provided for @ncStandingSpaces.
  ///
  /// In en, this message translates to:
  /// **'Creating, joining or managing spaces and clans, invitations and board activity'**
  String get ncStandingSpaces;

  /// No description provided for @ncStandingMessages.
  ///
  /// In en, this message translates to:
  /// **'Sending or editing messages and adding reactions'**
  String get ncStandingMessages;

  /// No description provided for @ncStandingNChat.
  ///
  /// In en, this message translates to:
  /// **'NChat access. Account, security, notifications and appeals remain available.'**
  String get ncStandingNChat;

  /// No description provided for @ncStandingRestrictions.
  ///
  /// In en, this message translates to:
  /// **'Restricted features'**
  String get ncStandingRestrictions;

  /// No description provided for @ncStandingRestored.
  ///
  /// In en, this message translates to:
  /// **'Restrictions lift when they expire or a moderator removes them. Other active violations may still limit access.'**
  String get ncStandingRestored;

  /// No description provided for @ncStandingHistory.
  ///
  /// In en, this message translates to:
  /// **'Violation history'**
  String get ncStandingHistory;

  /// No description provided for @ncStandingEmpty.
  ///
  /// In en, this message translates to:
  /// **'No violations on record.'**
  String get ncStandingEmpty;

  /// No description provided for @ncStandingDetails.
  ///
  /// In en, this message translates to:
  /// **'Violation details'**
  String get ncStandingDetails;

  /// No description provided for @ncStandingReason.
  ///
  /// In en, this message translates to:
  /// **'Reason'**
  String get ncStandingReason;

  /// No description provided for @ncStandingIssued.
  ///
  /// In en, this message translates to:
  /// **'Issued'**
  String get ncStandingIssued;

  /// No description provided for @ncStandingDuration.
  ///
  /// In en, this message translates to:
  /// **'Duration'**
  String get ncStandingDuration;

  /// No description provided for @ncStandingEnds.
  ///
  /// In en, this message translates to:
  /// **'Scheduled recovery'**
  String get ncStandingEnds;

  /// No description provided for @ncStandingEnded.
  ///
  /// In en, this message translates to:
  /// **'Restriction ended'**
  String get ncStandingEnded;

  /// No description provided for @ncStandingPermanent.
  ///
  /// In en, this message translates to:
  /// **'Permanent'**
  String get ncStandingPermanent;

  /// No description provided for @ncStandingUnknown.
  ///
  /// In en, this message translates to:
  /// **'Not recorded'**
  String get ncStandingUnknown;

  /// No description provided for @ncStandingLegacy.
  ///
  /// In en, this message translates to:
  /// **'This older restriction has no recorded reason or recovery date. You can request a review while it is active.'**
  String get ncStandingLegacy;

  /// No description provided for @ncStandingActive.
  ///
  /// In en, this message translates to:
  /// **'Active'**
  String get ncStandingActive;

  /// No description provided for @ncStandingExpired.
  ///
  /// In en, this message translates to:
  /// **'Expired'**
  String get ncStandingExpired;

  /// No description provided for @ncStandingRevoked.
  ///
  /// In en, this message translates to:
  /// **'Revoked'**
  String get ncStandingRevoked;

  /// No description provided for @ncStandingDays.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{1 day} other{{count} days}}'**
  String ncStandingDays(int count);

  /// No description provided for @ncStandingHours.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{1 hour} other{{count} hours}}'**
  String ncStandingHours(int count);

  /// No description provided for @ncStandingAppeal.
  ///
  /// In en, this message translates to:
  /// **'Appeal'**
  String get ncStandingAppeal;

  /// No description provided for @ncStandingAppealGuide.
  ///
  /// In en, this message translates to:
  /// **'Explain why the decision should be changed. You can appeal once per active violation. Do not include passwords or payment details.'**
  String get ncStandingAppealGuide;

  /// No description provided for @ncStandingSubmit.
  ///
  /// In en, this message translates to:
  /// **'Submit appeal'**
  String get ncStandingSubmit;

  /// No description provided for @ncStandingPending.
  ///
  /// In en, this message translates to:
  /// **'Appeal under review'**
  String get ncStandingPending;

  /// No description provided for @ncStandingApproved.
  ///
  /// In en, this message translates to:
  /// **'Appeal approved'**
  String get ncStandingApproved;

  /// No description provided for @ncStandingRejected.
  ///
  /// In en, this message translates to:
  /// **'Appeal rejected'**
  String get ncStandingRejected;

  /// No description provided for @ncStandingSubmitted.
  ///
  /// In en, this message translates to:
  /// **'Submitted'**
  String get ncStandingSubmitted;

  /// No description provided for @ncStandingReviewed.
  ///
  /// In en, this message translates to:
  /// **'Reviewed'**
  String get ncStandingReviewed;

  /// No description provided for @ncStandingDecision.
  ///
  /// In en, this message translates to:
  /// **'Review notes'**
  String get ncStandingDecision;

  /// No description provided for @ncStandingLookup.
  ///
  /// In en, this message translates to:
  /// **'Look up account'**
  String get ncStandingLookup;

  /// No description provided for @ncStandingNotFound.
  ///
  /// In en, this message translates to:
  /// **'No account found for this user ID.'**
  String get ncStandingNotFound;

  /// No description provided for @ncStandingAppeals.
  ///
  /// In en, this message translates to:
  /// **'Appeals to review'**
  String get ncStandingAppeals;

  /// No description provided for @ncStandingNoAppeals.
  ///
  /// In en, this message translates to:
  /// **'No pending appeals.'**
  String get ncStandingNoAppeals;

  /// No description provided for @ncStandingIssue.
  ///
  /// In en, this message translates to:
  /// **'Issue restriction'**
  String get ncStandingIssue;

  /// No description provided for @ncStandingLevel.
  ///
  /// In en, this message translates to:
  /// **'Restriction level'**
  String get ncStandingLevel;

  /// No description provided for @ncStandingMinutes.
  ///
  /// In en, this message translates to:
  /// **'Duration in minutes'**
  String get ncStandingMinutes;

  /// No description provided for @ncStandingNoEnd.
  ///
  /// In en, this message translates to:
  /// **'Permanent suspension'**
  String get ncStandingNoEnd;

  /// No description provided for @ncStandingRevoke.
  ///
  /// In en, this message translates to:
  /// **'Revoke restriction'**
  String get ncStandingRevoke;

  /// No description provided for @ncStandingApprove.
  ///
  /// In en, this message translates to:
  /// **'Approve appeal'**
  String get ncStandingApprove;

  /// No description provided for @ncStandingReject.
  ///
  /// In en, this message translates to:
  /// **'Reject appeal'**
  String get ncStandingReject;

  /// No description provided for @ncStandingConfirm.
  ///
  /// In en, this message translates to:
  /// **'Apply this decision to {uid}? It will be recorded and the member will be notified.'**
  String ncStandingConfirm(String uid);

  /// No description provided for @ncStandingOnlyOther.
  ///
  /// In en, this message translates to:
  /// **'You can’t moderate your own account.'**
  String get ncStandingOnlyOther;

  /// No description provided for @ncStandingMissing.
  ///
  /// In en, this message translates to:
  /// **'This violation is no longer available.'**
  String get ncStandingMissing;

  /// No description provided for @ncStandingTextLimit.
  ///
  /// In en, this message translates to:
  /// **'Use 1 to 1,000 characters.'**
  String get ncStandingTextLimit;

  /// No description provided for @ncStandingCheckWatch.
  ///
  /// In en, this message translates to:
  /// **'Connect to Nova and check your standing before watching.'**
  String get ncStandingCheckWatch;

  /// No description provided for @ncAccountInfo.
  ///
  /// In en, this message translates to:
  /// **'Account info'**
  String get ncAccountInfo;

  /// No description provided for @ncUsername.
  ///
  /// In en, this message translates to:
  /// **'Username'**
  String get ncUsername;

  /// No description provided for @ncDisplayName.
  ///
  /// In en, this message translates to:
  /// **'Display name'**
  String get ncDisplayName;

  /// No description provided for @ncEmail.
  ///
  /// In en, this message translates to:
  /// **'Email'**
  String get ncEmail;

  /// No description provided for @ncPhone.
  ///
  /// In en, this message translates to:
  /// **'Phone'**
  String get ncPhone;

  /// No description provided for @ncPasskeyTitle.
  ///
  /// In en, this message translates to:
  /// **'Sign in with a passkey'**
  String get ncPasskeyTitle;

  /// No description provided for @ncPasskeyBody.
  ///
  /// In en, this message translates to:
  /// **'Skip the password and use your fingerprint, face or screen lock instead.'**
  String get ncPasskeyBody;

  /// No description provided for @ncPasskeyAction.
  ///
  /// In en, this message translates to:
  /// **'Create a passkey'**
  String get ncPasskeyAction;

  /// No description provided for @ncHowYouSignIn.
  ///
  /// In en, this message translates to:
  /// **'How you sign in'**
  String get ncHowYouSignIn;

  /// No description provided for @ncPassword.
  ///
  /// In en, this message translates to:
  /// **'Password'**
  String get ncPassword;

  /// No description provided for @ncSecurityKeys.
  ///
  /// In en, this message translates to:
  /// **'Security keys'**
  String get ncSecurityKeys;

  /// No description provided for @ncSecurityKeysValue.
  ///
  /// In en, this message translates to:
  /// **'{count} added'**
  String ncSecurityKeysValue(int count);

  /// No description provided for @ncBackupCodes.
  ///
  /// In en, this message translates to:
  /// **'Backup codes'**
  String get ncBackupCodes;

  /// No description provided for @ncRemoveAuthenticator.
  ///
  /// In en, this message translates to:
  /// **'Remove authenticator app'**
  String get ncRemoveAuthenticator;

  /// No description provided for @ncSmsBackup.
  ///
  /// In en, this message translates to:
  /// **'SMS backup'**
  String get ncSmsBackup;

  /// No description provided for @ncAccountManagement.
  ///
  /// In en, this message translates to:
  /// **'Account management'**
  String get ncAccountManagement;

  /// No description provided for @ncDisableAccount.
  ///
  /// In en, this message translates to:
  /// **'Disable account'**
  String get ncDisableAccount;

  /// No description provided for @ncDeleteAccount.
  ///
  /// In en, this message translates to:
  /// **'Delete account'**
  String get ncDeleteAccount;

  /// No description provided for @ncStandingAllGood.
  ///
  /// In en, this message translates to:
  /// **'all good'**
  String get ncStandingAllGood;

  /// No description provided for @ncStandingLimited.
  ///
  /// In en, this message translates to:
  /// **'limited'**
  String get ncStandingLimited;

  /// No description provided for @ncStandingVeryLimited.
  ///
  /// In en, this message translates to:
  /// **'very limited'**
  String get ncStandingVeryLimited;

  /// No description provided for @ncStandingAtRisk.
  ///
  /// In en, this message translates to:
  /// **'at risk'**
  String get ncStandingAtRisk;

  /// No description provided for @ncStandingSuspended.
  ///
  /// In en, this message translates to:
  /// **'suspended'**
  String get ncStandingSuspended;

  /// No description provided for @ncStandingHeadline.
  ///
  /// In en, this message translates to:
  /// **'Your account is {status}'**
  String ncStandingHeadline(String status);

  /// No description provided for @ncStandingBody.
  ///
  /// In en, this message translates to:
  /// **'Follow the Terms of Service and Community Guidelines to keep your account in good standing.'**
  String get ncStandingBody;

  /// No description provided for @ncTermsOfService.
  ///
  /// In en, this message translates to:
  /// **'Terms of Service'**
  String get ncTermsOfService;

  /// No description provided for @ncCommunityGuidelines.
  ///
  /// In en, this message translates to:
  /// **'Community Guidelines'**
  String get ncCommunityGuidelines;

  /// No description provided for @ncSettings.
  ///
  /// In en, this message translates to:
  /// **'Settings'**
  String get ncSettings;

  /// No description provided for @ncGroupGeneral.
  ///
  /// In en, this message translates to:
  /// **'General'**
  String get ncGroupGeneral;

  /// No description provided for @ncAdvanced.
  ///
  /// In en, this message translates to:
  /// **'Advanced'**
  String get ncAdvanced;

  /// No description provided for @ncGroupSupport.
  ///
  /// In en, this message translates to:
  /// **'Support'**
  String get ncGroupSupport;

  /// No description provided for @ncSupport.
  ///
  /// In en, this message translates to:
  /// **'Help & support'**
  String get ncSupport;

  /// No description provided for @ncUploadLogs.
  ///
  /// In en, this message translates to:
  /// **'Upload logs'**
  String get ncUploadLogs;

  /// No description provided for @ncAcknowledgements.
  ///
  /// In en, this message translates to:
  /// **'Acknowledgements'**
  String get ncAcknowledgements;

  /// No description provided for @ncGroupWhatsNew.
  ///
  /// In en, this message translates to:
  /// **'What\'s new'**
  String get ncGroupWhatsNew;

  /// No description provided for @ncWhatsNew.
  ///
  /// In en, this message translates to:
  /// **'What\'s new in NChat'**
  String get ncWhatsNew;

  /// No description provided for @ncLogOut.
  ///
  /// In en, this message translates to:
  /// **'Log out'**
  String get ncLogOut;

  /// No description provided for @ncLogOutConfirm.
  ///
  /// In en, this message translates to:
  /// **'Log out of NChat?'**
  String get ncLogOutConfirm;

  /// No description provided for @ncDeveloperSettings.
  ///
  /// In en, this message translates to:
  /// **'Developer settings'**
  String get ncDeveloperSettings;

  /// No description provided for @ncAppVersion.
  ///
  /// In en, this message translates to:
  /// **'App version'**
  String get ncAppVersion;

  /// No description provided for @ncDeviceInfo.
  ///
  /// In en, this message translates to:
  /// **'Device info'**
  String get ncDeviceInfo;

  /// No description provided for @ncClientInfo.
  ///
  /// In en, this message translates to:
  /// **'Client info'**
  String get ncClientInfo;

  /// No description provided for @ncLogs.
  ///
  /// In en, this message translates to:
  /// **'Logs'**
  String get ncLogs;

  /// No description provided for @ncCacheActions.
  ///
  /// In en, this message translates to:
  /// **'Clear cache'**
  String get ncCacheActions;

  /// No description provided for @ncCacheCleared.
  ///
  /// In en, this message translates to:
  /// **'Cache cleared'**
  String get ncCacheCleared;

  /// No description provided for @ncAccessibility.
  ///
  /// In en, this message translates to:
  /// **'Accessibility'**
  String get ncAccessibility;

  /// No description provided for @ncRoleColors.
  ///
  /// In en, this message translates to:
  /// **'Role colors'**
  String get ncRoleColors;

  /// No description provided for @ncRoleColorsInName.
  ///
  /// In en, this message translates to:
  /// **'Show in name'**
  String get ncRoleColorsInName;

  /// No description provided for @ncRoleColorsBeside.
  ///
  /// In en, this message translates to:
  /// **'Show beside name'**
  String get ncRoleColorsBeside;

  /// No description provided for @ncRoleColorsHidden.
  ///
  /// In en, this message translates to:
  /// **'Do not show'**
  String get ncRoleColorsHidden;

  /// No description provided for @ncRoleColorsHelp.
  ///
  /// In en, this message translates to:
  /// **'Choose where role colors appear next to a name in chat.'**
  String get ncRoleColorsHelp;

  /// No description provided for @ncOfficialMessages.
  ///
  /// In en, this message translates to:
  /// **'Official messages'**
  String get ncOfficialMessages;

  /// No description provided for @ncOfficialDefault.
  ///
  /// In en, this message translates to:
  /// **'Default'**
  String get ncOfficialDefault;

  /// No description provided for @ncOfficialNoText.
  ///
  /// In en, this message translates to:
  /// **'No text color'**
  String get ncOfficialNoText;

  /// No description provided for @ncOfficialNoBackground.
  ///
  /// In en, this message translates to:
  /// **'No background'**
  String get ncOfficialNoBackground;

  /// No description provided for @ncOfficialNoStyling.
  ///
  /// In en, this message translates to:
  /// **'No styling'**
  String get ncOfficialNoStyling;

  /// No description provided for @ncOfficialHelp.
  ///
  /// In en, this message translates to:
  /// **'Change how messages from official accounts are highlighted.'**
  String get ncOfficialHelp;

  /// No description provided for @ncDisplayNameStyles.
  ///
  /// In en, this message translates to:
  /// **'Display name styles'**
  String get ncDisplayNameStyles;

  /// No description provided for @ncDisplayNameStylesHelp.
  ///
  /// In en, this message translates to:
  /// **'Turn this off to show plain names without decorations or effects.'**
  String get ncDisplayNameStylesHelp;

  /// No description provided for @ncContrast.
  ///
  /// In en, this message translates to:
  /// **'Contrast'**
  String get ncContrast;

  /// No description provided for @ncBeta.
  ///
  /// In en, this message translates to:
  /// **'BETA'**
  String get ncBeta;

  /// No description provided for @ncResetDefault.
  ///
  /// In en, this message translates to:
  /// **'Reset to default'**
  String get ncResetDefault;

  /// No description provided for @ncQuests.
  ///
  /// In en, this message translates to:
  /// **'Quests'**
  String get ncQuests;

  /// No description provided for @ncQuestsBounties.
  ///
  /// In en, this message translates to:
  /// **'Quests & bounties'**
  String get ncQuestsBounties;

  /// No description provided for @ncQuestsBountiesBody.
  ///
  /// In en, this message translates to:
  /// **'Finish quests from our partners and earn orbs you can spend across NChat.'**
  String get ncQuestsBountiesBody;

  /// No description provided for @ncLearnMore.
  ///
  /// In en, this message translates to:
  /// **'Learn more'**
  String get ncLearnMore;

  /// No description provided for @ncQuestsSection.
  ///
  /// In en, this message translates to:
  /// **'Available quests'**
  String get ncQuestsSection;

  /// No description provided for @ncPromotedBy.
  ///
  /// In en, this message translates to:
  /// **'Promoted by'**
  String get ncPromotedBy;

  /// No description provided for @ncQuestLabel.
  ///
  /// In en, this message translates to:
  /// **'{name} Quest'**
  String ncQuestLabel(Object name);

  /// No description provided for @ncOpen.
  ///
  /// In en, this message translates to:
  /// **'Open'**
  String get ncOpen;

  /// No description provided for @ncInviteFriends.
  ///
  /// In en, this message translates to:
  /// **'Invite friends'**
  String get ncInviteFriends;

  /// No description provided for @ncQuestKuma.
  ///
  /// In en, this message translates to:
  /// **'Nova Community'**
  String get ncQuestKuma;

  /// No description provided for @ncEndsAt.
  ///
  /// In en, this message translates to:
  /// **'Ends {date}'**
  String ncEndsAt(String date);

  /// No description provided for @ncClaim.
  ///
  /// In en, this message translates to:
  /// **'Claim'**
  String get ncClaim;

  /// No description provided for @ncPlayNow.
  ///
  /// In en, this message translates to:
  /// **'Play now'**
  String get ncPlayNow;

  /// No description provided for @ncWatch.
  ///
  /// In en, this message translates to:
  /// **'Watch'**
  String get ncWatch;

  /// No description provided for @ncNoQuests.
  ///
  /// In en, this message translates to:
  /// **'No quests right now. Check back later.'**
  String get ncNoQuests;

  /// No description provided for @ncOrbs.
  ///
  /// In en, this message translates to:
  /// **'Orbs'**
  String get ncOrbs;

  /// No description provided for @ncFilter.
  ///
  /// In en, this message translates to:
  /// **'Filter'**
  String get ncFilter;

  /// No description provided for @ncDeveloperMode.
  ///
  /// In en, this message translates to:
  /// **'Developer mode'**
  String get ncDeveloperMode;

  /// No description provided for @ncSelectMessages.
  ///
  /// In en, this message translates to:
  /// **'Select messages'**
  String get ncSelectMessages;

  /// No description provided for @ncCancel.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get ncCancel;

  /// No description provided for @ncSave.
  ///
  /// In en, this message translates to:
  /// **'Save'**
  String get ncSave;

  /// No description provided for @ncRename.
  ///
  /// In en, this message translates to:
  /// **'Rename'**
  String get ncRename;

  /// No description provided for @ncCreate.
  ///
  /// In en, this message translates to:
  /// **'Create'**
  String get ncCreate;

  /// No description provided for @ncFounder.
  ///
  /// In en, this message translates to:
  /// **'Founder'**
  String get ncFounder;

  /// No description provided for @ncFounderTooltip.
  ///
  /// In en, this message translates to:
  /// **'Founder of NChat'**
  String get ncFounderTooltip;

  /// No description provided for @ncVerifiedTooltip.
  ///
  /// In en, this message translates to:
  /// **'Verified account'**
  String get ncVerifiedTooltip;

  /// No description provided for @ncKindGroup.
  ///
  /// In en, this message translates to:
  /// **'Group'**
  String get ncKindGroup;

  /// No description provided for @ncKindChannel.
  ///
  /// In en, this message translates to:
  /// **'Channel'**
  String get ncKindChannel;

  /// No description provided for @ncKindCommunity.
  ///
  /// In en, this message translates to:
  /// **'Community'**
  String get ncKindCommunity;

  /// No description provided for @ncKindGroupBlurb.
  ///
  /// In en, this message translates to:
  /// **'Everyone who joins can send messages.'**
  String get ncKindGroupBlurb;

  /// No description provided for @ncKindChannelBlurb.
  ///
  /// In en, this message translates to:
  /// **'Only you and the admins can post.'**
  String get ncKindChannelBlurb;

  /// No description provided for @ncKindCommunityBlurb.
  ///
  /// In en, this message translates to:
  /// **'A larger space that can hold several chats.'**
  String get ncKindCommunityBlurb;

  /// No description provided for @ncCreateNewMessage.
  ///
  /// In en, this message translates to:
  /// **'New Message'**
  String get ncCreateNewMessage;

  /// No description provided for @ncCreateNewGroup.
  ///
  /// In en, this message translates to:
  /// **'New Group'**
  String get ncCreateNewGroup;

  /// No description provided for @ncCreateNewChannel.
  ///
  /// In en, this message translates to:
  /// **'New Channel'**
  String get ncCreateNewChannel;

  /// No description provided for @ncCreateNewCommunity.
  ///
  /// In en, this message translates to:
  /// **'New Community'**
  String get ncCreateNewCommunity;

  /// No description provided for @ncNewKindTitle.
  ///
  /// In en, this message translates to:
  /// **'New {kind}'**
  String ncNewKindTitle(String kind);

  /// No description provided for @ncKindChatChoice.
  ///
  /// In en, this message translates to:
  /// **'{kind} chat'**
  String ncKindChatChoice(String kind);

  /// No description provided for @ncKindNamePhrase.
  ///
  /// In en, this message translates to:
  /// **'{kind} name'**
  String ncKindNamePhrase(String kind);

  /// No description provided for @ncKindTypeLabel.
  ///
  /// In en, this message translates to:
  /// **'{kind} Type'**
  String ncKindTypeLabel(String kind);

  /// No description provided for @ncPrivateKindLabel.
  ///
  /// In en, this message translates to:
  /// **'Private {kind}'**
  String ncPrivateKindLabel(String kind);

  /// No description provided for @ncPrivateKindDesc.
  ///
  /// In en, this message translates to:
  /// **'Private {kind}s can only be joined via invite link.'**
  String ncPrivateKindDesc(String kind);

  /// No description provided for @ncPublicKindLabel.
  ///
  /// In en, this message translates to:
  /// **'Public {kind}'**
  String ncPublicKindLabel(String kind);

  /// No description provided for @ncPublicKindDesc.
  ///
  /// In en, this message translates to:
  /// **'Public {kind}s can be found in search, anyone can join them.'**
  String ncPublicKindDesc(String kind);

  /// No description provided for @ncPublicLinkFooterNew.
  ///
  /// In en, this message translates to:
  /// **'If you set a public link, other people will be able to find and join your {kind}.\n\nYou can use a–z, 0–9, hyphens and underscores.\nMinimum length is 3 characters.'**
  String ncPublicLinkFooterNew(String kind);

  /// No description provided for @ncInviteLinkFooterNew.
  ///
  /// In en, this message translates to:
  /// **'A private link is generated for you and cannot be customised. You can copy or share it once the {kind} exists.'**
  String ncInviteLinkFooterNew(String kind);

  /// No description provided for @ncKindSettingsTitle.
  ///
  /// In en, this message translates to:
  /// **'{kind} Settings'**
  String ncKindSettingsTitle(String kind);

  /// No description provided for @ncKindUpdated.
  ///
  /// In en, this message translates to:
  /// **'{kind} updated'**
  String ncKindUpdated(String kind);

  /// No description provided for @ncDeleteKind.
  ///
  /// In en, this message translates to:
  /// **'Delete {kind}'**
  String ncDeleteKind(String kind);

  /// No description provided for @ncLeaveKind.
  ///
  /// In en, this message translates to:
  /// **'Leave {kind}'**
  String ncLeaveKind(String kind);

  /// No description provided for @ncDeleteKindBody.
  ///
  /// In en, this message translates to:
  /// **'This removes the {kind} and its messages for everyone. This cannot be undone.'**
  String ncDeleteKindBody(String kind);

  /// No description provided for @ncLeaveKindBody.
  ///
  /// In en, this message translates to:
  /// **'You will stop receiving messages from this {kind}.'**
  String ncLeaveKindBody(String kind);

  /// No description provided for @ncTypeLabel.
  ///
  /// In en, this message translates to:
  /// **'Type'**
  String get ncTypeLabel;

  /// No description provided for @ncNameHint.
  ///
  /// In en, this message translates to:
  /// **'Name'**
  String get ncNameHint;

  /// No description provided for @ncUploadingEllipsis.
  ///
  /// In en, this message translates to:
  /// **'Uploading…'**
  String get ncUploadingEllipsis;

  /// No description provided for @ncSetNewPhoto.
  ///
  /// In en, this message translates to:
  /// **'Set New Photo'**
  String get ncSetNewPhoto;

  /// No description provided for @ncDescriptionOptionalHint.
  ///
  /// In en, this message translates to:
  /// **'Description (optional)'**
  String get ncDescriptionOptionalHint;

  /// No description provided for @ncDescriptionHint.
  ///
  /// In en, this message translates to:
  /// **'Description'**
  String get ncDescriptionHint;

  /// No description provided for @ncPublicLinkLabel.
  ///
  /// In en, this message translates to:
  /// **'Public link'**
  String get ncPublicLinkLabel;

  /// No description provided for @ncInviteLinkLabel.
  ///
  /// In en, this message translates to:
  /// **'Invite link'**
  String get ncInviteLinkLabel;

  /// No description provided for @ncInviteLinkFooterExisting.
  ///
  /// In en, this message translates to:
  /// **'A private link cannot be customised. Share it with the people you want to let in.'**
  String get ncInviteLinkFooterExisting;

  /// No description provided for @ncLinkHint.
  ///
  /// In en, this message translates to:
  /// **'link'**
  String get ncLinkHint;

  /// No description provided for @ncLinkInvalid.
  ///
  /// In en, this message translates to:
  /// **'That link is not available.'**
  String get ncLinkInvalid;

  /// No description provided for @ncLinkAvailable.
  ///
  /// In en, this message translates to:
  /// **'n.chat/{link} is available.'**
  String ncLinkAvailable(String link);

  /// No description provided for @ncLinkTaken.
  ///
  /// In en, this message translates to:
  /// **'Already taken.'**
  String get ncLinkTaken;

  /// No description provided for @ncCheckingEllipsis.
  ///
  /// In en, this message translates to:
  /// **'Checking…'**
  String get ncCheckingEllipsis;

  /// No description provided for @ncCopyLinkAction.
  ///
  /// In en, this message translates to:
  /// **'Copy link'**
  String get ncCopyLinkAction;

  /// No description provided for @ncShareLinkAction.
  ///
  /// In en, this message translates to:
  /// **'Share link'**
  String get ncShareLinkAction;

  /// No description provided for @ncLinkCopied.
  ///
  /// In en, this message translates to:
  /// **'Link copied'**
  String get ncLinkCopied;

  /// No description provided for @ncSubscribersRowLabel.
  ///
  /// In en, this message translates to:
  /// **'Subscribers'**
  String get ncSubscribersRowLabel;

  /// No description provided for @ncOwnerRowLabel.
  ///
  /// In en, this message translates to:
  /// **'Owner'**
  String get ncOwnerRowLabel;

  /// No description provided for @ncDeletePermanentFooter.
  ///
  /// In en, this message translates to:
  /// **'Deleting is permanent and affects every member.'**
  String get ncDeletePermanentFooter;

  /// No description provided for @ncDeleteConfirm.
  ///
  /// In en, this message translates to:
  /// **'Delete'**
  String get ncDeleteConfirm;

  /// No description provided for @ncLeaveConfirm.
  ///
  /// In en, this message translates to:
  /// **'Leave'**
  String get ncLeaveConfirm;

  /// No description provided for @ncVisibilityPublic.
  ///
  /// In en, this message translates to:
  /// **'Public'**
  String get ncVisibilityPublic;

  /// No description provided for @ncVisibilityPrivate.
  ///
  /// In en, this message translates to:
  /// **'Private'**
  String get ncVisibilityPrivate;

  /// No description provided for @ncThemeColor.
  ///
  /// In en, this message translates to:
  /// **'Theme color'**
  String get ncThemeColor;

  /// No description provided for @ncThemeColorHelp.
  ///
  /// In en, this message translates to:
  /// **'Choose the accent color used across the app. It stays readable in both light and dark theme.'**
  String get ncThemeColorHelp;

  /// No description provided for @ncThemeColorTeal.
  ///
  /// In en, this message translates to:
  /// **'Teal'**
  String get ncThemeColorTeal;

  /// No description provided for @ncThemeColorBlue.
  ///
  /// In en, this message translates to:
  /// **'Blue'**
  String get ncThemeColorBlue;

  /// No description provided for @ncThemeColorPurple.
  ///
  /// In en, this message translates to:
  /// **'Purple'**
  String get ncThemeColorPurple;

  /// No description provided for @ncThemeColorRose.
  ///
  /// In en, this message translates to:
  /// **'Rose'**
  String get ncThemeColorRose;

  /// No description provided for @ncThemeColorAmber.
  ///
  /// In en, this message translates to:
  /// **'Amber'**
  String get ncThemeColorAmber;

  /// No description provided for @ncGroupInfo.
  ///
  /// In en, this message translates to:
  /// **'Group Info'**
  String get ncGroupInfo;

  /// No description provided for @ncChannelInfo.
  ///
  /// In en, this message translates to:
  /// **'Channel Info'**
  String get ncChannelInfo;

  /// No description provided for @ncCommunityInfo.
  ///
  /// In en, this message translates to:
  /// **'Community Info'**
  String get ncCommunityInfo;

  /// No description provided for @ncClanInfo.
  ///
  /// In en, this message translates to:
  /// **'Clan Info'**
  String get ncClanInfo;

  /// No description provided for @ncSearchMembers.
  ///
  /// In en, this message translates to:
  /// **'Search members'**
  String get ncSearchMembers;

  /// No description provided for @ncNoMembersFound.
  ///
  /// In en, this message translates to:
  /// **'No members match that search'**
  String get ncNoMembersFound;

  /// No description provided for @ncMessage.
  ///
  /// In en, this message translates to:
  /// **'Message'**
  String get ncMessage;

  /// No description provided for @ncMembers.
  ///
  /// In en, this message translates to:
  /// **'Members'**
  String get ncMembers;

  /// No description provided for @ncMedia.
  ///
  /// In en, this message translates to:
  /// **'Media'**
  String get ncMedia;

  /// No description provided for @ncAddMembers.
  ///
  /// In en, this message translates to:
  /// **'Add Members'**
  String get ncAddMembers;

  /// No description provided for @ncAddMemberHint.
  ///
  /// In en, this message translates to:
  /// **'Username to add'**
  String get ncAddMemberHint;

  /// No description provided for @ncAddMemberFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t find that user'**
  String get ncAddMemberFailed;

  /// No description provided for @ncAddMemberDone.
  ///
  /// In en, this message translates to:
  /// **'Added to the group'**
  String get ncAddMemberDone;

  /// No description provided for @ncMakeAdmin.
  ///
  /// In en, this message translates to:
  /// **'Make Admin'**
  String get ncMakeAdmin;

  /// No description provided for @ncRemoveAdmin.
  ///
  /// In en, this message translates to:
  /// **'Remove Admin'**
  String get ncRemoveAdmin;

  /// No description provided for @ncSetTag.
  ///
  /// In en, this message translates to:
  /// **'Set Tag'**
  String get ncSetTag;

  /// No description provided for @ncSetTagHint.
  ///
  /// In en, this message translates to:
  /// **'Tag shown next to their name'**
  String get ncSetTagHint;

  /// No description provided for @ncRemoveMember.
  ///
  /// In en, this message translates to:
  /// **'Remove from Group'**
  String get ncRemoveMember;

  /// No description provided for @ncRemoveMemberConfirm.
  ///
  /// In en, this message translates to:
  /// **'Remove {name} from this group?'**
  String ncRemoveMemberConfirm(String name);

  /// No description provided for @ncViewProfile.
  ///
  /// In en, this message translates to:
  /// **'View Profile'**
  String get ncViewProfile;

  /// No description provided for @ncAdminTag.
  ///
  /// In en, this message translates to:
  /// **'Admin'**
  String get ncAdminTag;

  /// No description provided for @ncNoMedia.
  ///
  /// In en, this message translates to:
  /// **'No media shared yet'**
  String get ncNoMedia;

  /// No description provided for @ncMemberCount.
  ///
  /// In en, this message translates to:
  /// **'{count} members'**
  String ncMemberCount(String count);

  /// No description provided for @ncOnlineCount.
  ///
  /// In en, this message translates to:
  /// **'{count} online'**
  String ncOnlineCount(String count);

  /// No description provided for @ncKindDirect.
  ///
  /// In en, this message translates to:
  /// **'Direct message'**
  String get ncKindDirect;

  /// No description provided for @ncIncludedChats.
  ///
  /// In en, this message translates to:
  /// **'Included Chats'**
  String get ncIncludedChats;

  /// No description provided for @ncIncludedChatsHelp.
  ///
  /// In en, this message translates to:
  /// **'Messages from these chats will be moved to this folder.'**
  String get ncIncludedChatsHelp;

  /// No description provided for @ncAddChats.
  ///
  /// In en, this message translates to:
  /// **'Add Chats'**
  String get ncAddChats;

  /// No description provided for @ncExcludedChats.
  ///
  /// In en, this message translates to:
  /// **'Excluded Chats'**
  String get ncExcludedChats;

  /// No description provided for @ncExcludedChatsHelp.
  ///
  /// In en, this message translates to:
  /// **'Messages from these chats will not appear in this folder, even if they match the rules above.'**
  String get ncExcludedChatsHelp;

  /// No description provided for @ncAddChatsToExclude.
  ///
  /// In en, this message translates to:
  /// **'Add Chats to Exclude'**
  String get ncAddChatsToExclude;

  /// No description provided for @ncFolderColorLabel.
  ///
  /// In en, this message translates to:
  /// **'Folder color in chat list'**
  String get ncFolderColorLabel;

  /// No description provided for @ncFolderColorHelp.
  ///
  /// In en, this message translates to:
  /// **'This color marks the folder\'s chats in the main chat list.'**
  String get ncFolderColorHelp;

  /// No description provided for @ncShareFolder.
  ///
  /// In en, this message translates to:
  /// **'Share folder'**
  String get ncShareFolder;

  /// No description provided for @ncShareFolderNewBadge.
  ///
  /// In en, this message translates to:
  /// **'NEW'**
  String get ncShareFolderNewBadge;

  /// No description provided for @ncCreateInviteLink.
  ///
  /// In en, this message translates to:
  /// **'Create an Invite Link'**
  String get ncCreateInviteLink;

  /// No description provided for @ncShareFolderHelp.
  ///
  /// In en, this message translates to:
  /// **'Anyone who follows this link will be able to add the public chats from this folder to their own account.'**
  String get ncShareFolderHelp;

  /// No description provided for @ncNoShareableChats.
  ///
  /// In en, this message translates to:
  /// **'This folder has no public groups, channels, or communities to share. Private chats can\'t be shared this way.'**
  String get ncNoShareableChats;

  /// No description provided for @ncInviteLinkCreated.
  ///
  /// In en, this message translates to:
  /// **'Invite link created and copied.'**
  String get ncInviteLinkCreated;

  /// No description provided for @ncRemoveFromFolder.
  ///
  /// In en, this message translates to:
  /// **'Remove'**
  String get ncRemoveFromFolder;

  /// No description provided for @ncImportFolderLink.
  ///
  /// In en, this message translates to:
  /// **'Have an invite link?'**
  String get ncImportFolderLink;

  /// No description provided for @ncImportFolderLinkHint.
  ///
  /// In en, this message translates to:
  /// **'Paste the folder link here'**
  String get ncImportFolderLinkHint;

  /// No description provided for @ncImportFolderTitle.
  ///
  /// In en, this message translates to:
  /// **'Import Folder'**
  String get ncImportFolderTitle;

  /// No description provided for @ncFolderImported.
  ///
  /// In en, this message translates to:
  /// **'Joined {count} chats from the folder.'**
  String ncFolderImported(int count);

  /// No description provided for @ncFolderInviteInvalid.
  ///
  /// In en, this message translates to:
  /// **'This invite link is invalid or has expired.'**
  String get ncFolderInviteInvalid;

  /// No description provided for @ncAddChatsSheetTitle.
  ///
  /// In en, this message translates to:
  /// **'Add Chats'**
  String get ncAddChatsSheetTitle;

  /// No description provided for @ncNoOtherChats.
  ///
  /// In en, this message translates to:
  /// **'No other chats available.'**
  String get ncNoOtherChats;

  /// No description provided for @ncFolderSaved.
  ///
  /// In en, this message translates to:
  /// **'Folder saved.'**
  String get ncFolderSaved;

  /// No description provided for @ncCallVoice.
  ///
  /// In en, this message translates to:
  /// **'Voice call'**
  String get ncCallVoice;

  /// No description provided for @ncCallBotUnavailable.
  ///
  /// In en, this message translates to:
  /// **'You cannot call a bot.'**
  String get ncCallBotUnavailable;

  /// No description provided for @ncCallVideo.
  ///
  /// In en, this message translates to:
  /// **'Video call'**
  String get ncCallVideo;

  /// No description provided for @ncCallCalling.
  ///
  /// In en, this message translates to:
  /// **'Calling…'**
  String get ncCallCalling;

  /// No description provided for @ncCallConnecting.
  ///
  /// In en, this message translates to:
  /// **'Connecting…'**
  String get ncCallConnecting;

  /// No description provided for @ncCallIncomingVoice.
  ///
  /// In en, this message translates to:
  /// **'Incoming voice call'**
  String get ncCallIncomingVoice;

  /// No description provided for @ncCallIncomingVideo.
  ///
  /// In en, this message translates to:
  /// **'Incoming video call'**
  String get ncCallIncomingVideo;

  /// No description provided for @ncCallAccept.
  ///
  /// In en, this message translates to:
  /// **'Accept'**
  String get ncCallAccept;

  /// No description provided for @ncCallDecline.
  ///
  /// In en, this message translates to:
  /// **'Decline'**
  String get ncCallDecline;

  /// No description provided for @ncCallEnd.
  ///
  /// In en, this message translates to:
  /// **'End call'**
  String get ncCallEnd;

  /// No description provided for @ncCallMute.
  ///
  /// In en, this message translates to:
  /// **'Mute'**
  String get ncCallMute;

  /// No description provided for @ncCallSpeaker.
  ///
  /// In en, this message translates to:
  /// **'Speaker'**
  String get ncCallSpeaker;

  /// No description provided for @ncCallCamera.
  ///
  /// In en, this message translates to:
  /// **'Camera'**
  String get ncCallCamera;

  /// No description provided for @ncCallFlipCamera.
  ///
  /// In en, this message translates to:
  /// **'Flip camera'**
  String get ncCallFlipCamera;

  /// No description provided for @ncCallDeclined.
  ///
  /// In en, this message translates to:
  /// **'Call declined'**
  String get ncCallDeclined;

  /// No description provided for @ncCallBusy.
  ///
  /// In en, this message translates to:
  /// **'Busy on another call'**
  String get ncCallBusy;

  /// No description provided for @ncCallNoAnswer.
  ///
  /// In en, this message translates to:
  /// **'No answer'**
  String get ncCallNoAnswer;

  /// No description provided for @ncCallEnded.
  ///
  /// In en, this message translates to:
  /// **'Call ended'**
  String get ncCallEnded;

  /// No description provided for @ncCallUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Call unavailable right now'**
  String get ncCallUnavailable;

  /// No description provided for @ncCallMicPermission.
  ///
  /// In en, this message translates to:
  /// **'Microphone permission is required for calls'**
  String get ncCallMicPermission;

  /// No description provided for @ncCallCamPermission.
  ///
  /// In en, this message translates to:
  /// **'Camera permission is required for video calls'**
  String get ncCallCamPermission;

  /// No description provided for @ncCallOpenSettings.
  ///
  /// In en, this message translates to:
  /// **'Settings'**
  String get ncCallOpenSettings;

  /// No description provided for @ncCallLog.
  ///
  /// In en, this message translates to:
  /// **'Call Log'**
  String get ncCallLog;

  /// No description provided for @ncNoCalls.
  ///
  /// In en, this message translates to:
  /// **'No calls yet'**
  String get ncNoCalls;

  /// No description provided for @ncCallCancelled.
  ///
  /// In en, this message translates to:
  /// **'Cancelled'**
  String get ncCallCancelled;

  /// No description provided for @filmTitle.
  ///
  /// In en, this message translates to:
  /// **'Movies'**
  String get filmTitle;

  /// No description provided for @filmSearchHint.
  ///
  /// In en, this message translates to:
  /// **'Search movies...'**
  String get filmSearchHint;

  /// No description provided for @filmLoadError.
  ///
  /// In en, this message translates to:
  /// **'Failed to load movies. Please try again.'**
  String get filmLoadError;

  /// No description provided for @filmSourceUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Movie sources are unavailable right now. Please try again later.'**
  String get filmSourceUnavailable;

  /// No description provided for @filmEmpty.
  ///
  /// In en, this message translates to:
  /// **'No movies found'**
  String get filmEmpty;

  /// No description provided for @filmFeatured.
  ///
  /// In en, this message translates to:
  /// **'Featured'**
  String get filmFeatured;

  /// No description provided for @filmLatest.
  ///
  /// In en, this message translates to:
  /// **'Latest'**
  String get filmLatest;

  /// No description provided for @filmPopular.
  ///
  /// In en, this message translates to:
  /// **'Popular'**
  String get filmPopular;

  /// No description provided for @filmTopRated.
  ///
  /// In en, this message translates to:
  /// **'Top Rated'**
  String get filmTopRated;

  /// No description provided for @filmRelease.
  ///
  /// In en, this message translates to:
  /// **'Release'**
  String get filmRelease;

  /// No description provided for @filmGenres.
  ///
  /// In en, this message translates to:
  /// **'Genres'**
  String get filmGenres;

  /// No description provided for @filmCountries.
  ///
  /// In en, this message translates to:
  /// **'Country'**
  String get filmCountries;

  /// No description provided for @filmCountryTitle.
  ///
  /// In en, this message translates to:
  /// **'Browse by country'**
  String get filmCountryTitle;

  /// No description provided for @filmCountryEmpty.
  ///
  /// In en, this message translates to:
  /// **'No countries available'**
  String get filmCountryEmpty;

  /// No description provided for @filmTopTen.
  ///
  /// In en, this message translates to:
  /// **'Top 10 in {section} today'**
  String filmTopTen(String section);

  /// No description provided for @filmJustAdded.
  ///
  /// In en, this message translates to:
  /// **'Just added'**
  String get filmJustAdded;

  /// No description provided for @filmHighestRated.
  ///
  /// In en, this message translates to:
  /// **'Highest rated'**
  String get filmHighestRated;

  /// No description provided for @filmAllTitles.
  ///
  /// In en, this message translates to:
  /// **'All titles'**
  String get filmAllTitles;

  /// No description provided for @filmSpotlight.
  ///
  /// In en, this message translates to:
  /// **'Spotlight'**
  String get filmSpotlight;

  /// No description provided for @filmRelated.
  ///
  /// In en, this message translates to:
  /// **'Related Movies'**
  String get filmRelated;

  /// No description provided for @filmServers.
  ///
  /// In en, this message translates to:
  /// **'Playback Sources'**
  String get filmServers;

  /// No description provided for @filmNoServers.
  ///
  /// In en, this message translates to:
  /// **'No playback source available for this movie.'**
  String get filmNoServers;

  /// No description provided for @filmDirector.
  ///
  /// In en, this message translates to:
  /// **'Director'**
  String get filmDirector;

  /// No description provided for @filmCast.
  ///
  /// In en, this message translates to:
  /// **'Cast'**
  String get filmCast;

  /// No description provided for @filmWatch.
  ///
  /// In en, this message translates to:
  /// **'Watch'**
  String get filmWatch;

  /// No description provided for @filmNoStream.
  ///
  /// In en, this message translates to:
  /// **'No video server available for this movie.'**
  String get filmNoStream;

  /// No description provided for @filmStreamFailed.
  ///
  /// In en, this message translates to:
  /// **'Failed to load the video server. Please try again.'**
  String get filmStreamFailed;

  /// No description provided for @filmLoadingStream.
  ///
  /// In en, this message translates to:
  /// **'Preparing video'**
  String get filmLoadingStream;

  /// No description provided for @filmVotes.
  ///
  /// In en, this message translates to:
  /// **'{count} votes'**
  String filmVotes(int count);

  /// No description provided for @filmSectionHome.
  ///
  /// In en, this message translates to:
  /// **'Movies for You'**
  String get filmSectionHome;

  /// No description provided for @reqCategory.
  ///
  /// In en, this message translates to:
  /// **'Category'**
  String get reqCategory;

  /// No description provided for @reqCategoryAll.
  ///
  /// In en, this message translates to:
  /// **'All'**
  String get reqCategoryAll;

  /// No description provided for @reqCategoryAnime.
  ///
  /// In en, this message translates to:
  /// **'Anime'**
  String get reqCategoryAnime;

  /// No description provided for @reqCategoryFilm.
  ///
  /// In en, this message translates to:
  /// **'Movie'**
  String get reqCategoryFilm;

  /// No description provided for @reqFieldAltTitleAnime.
  ///
  /// In en, this message translates to:
  /// **'Japanese title'**
  String get reqFieldAltTitleAnime;

  /// No description provided for @reqFieldAltTitleFilm.
  ///
  /// In en, this message translates to:
  /// **'Original title'**
  String get reqFieldAltTitleFilm;

  /// No description provided for @reqFieldCountAnime.
  ///
  /// In en, this message translates to:
  /// **'Episode count'**
  String get reqFieldCountAnime;

  /// No description provided for @reqFieldCountFilm.
  ///
  /// In en, this message translates to:
  /// **'Duration (minutes)'**
  String get reqFieldCountFilm;

  /// No description provided for @reqFieldCreatorAnime.
  ///
  /// In en, this message translates to:
  /// **'Studio'**
  String get reqFieldCreatorAnime;

  /// No description provided for @reqFieldCreatorFilm.
  ///
  /// In en, this message translates to:
  /// **'Director'**
  String get reqFieldCreatorFilm;

  /// No description provided for @reqFieldYear.
  ///
  /// In en, this message translates to:
  /// **'Year'**
  String get reqFieldYear;

  /// No description provided for @reqCountEpisodes.
  ///
  /// In en, this message translates to:
  /// **'{count} eps'**
  String reqCountEpisodes(int count);

  /// No description provided for @reqCountMinutes.
  ///
  /// In en, this message translates to:
  /// **'{count} min'**
  String reqCountMinutes(int count);

  /// No description provided for @reqDuration.
  ///
  /// In en, this message translates to:
  /// **'Duration'**
  String get reqDuration;

  /// No description provided for @reqDirector.
  ///
  /// In en, this message translates to:
  /// **'Director'**
  String get reqDirector;

  /// No description provided for @reqReleaseStatus.
  ///
  /// In en, this message translates to:
  /// **'Release status'**
  String get reqReleaseStatus;

  /// No description provided for @reqReleased.
  ///
  /// In en, this message translates to:
  /// **'Released'**
  String get reqReleased;

  /// No description provided for @reqUnreleased.
  ///
  /// In en, this message translates to:
  /// **'Upcoming'**
  String get reqUnreleased;

  /// No description provided for @reqErrYear.
  ///
  /// In en, this message translates to:
  /// **'Invalid year'**
  String get reqErrYear;

  /// No description provided for @reqErrDuration.
  ///
  /// In en, this message translates to:
  /// **'Invalid duration'**
  String get reqErrDuration;

  /// No description provided for @reqStatTotal.
  ///
  /// In en, this message translates to:
  /// **'Total'**
  String get reqStatTotal;

  /// No description provided for @reqStatOpen.
  ///
  /// In en, this message translates to:
  /// **'Open'**
  String get reqStatOpen;

  /// No description provided for @reqStatDone.
  ///
  /// In en, this message translates to:
  /// **'Completed'**
  String get reqStatDone;

  /// No description provided for @reqTopVoted.
  ///
  /// In en, this message translates to:
  /// **'Most wanted'**
  String get reqTopVoted;

  /// No description provided for @reqFilters.
  ///
  /// In en, this message translates to:
  /// **'Filters'**
  String get reqFilters;

  /// No description provided for @reqHeroSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Request anime, movies, series or music and vote for what you want next.'**
  String get reqHeroSubtitle;

  /// No description provided for @reqStepContent.
  ///
  /// In en, this message translates to:
  /// **'What do you want?'**
  String get reqStepContent;

  /// No description provided for @reqStepDetails.
  ///
  /// In en, this message translates to:
  /// **'Details'**
  String get reqStepDetails;

  /// No description provided for @reqStepWhy.
  ///
  /// In en, this message translates to:
  /// **'Why add it?'**
  String get reqStepWhy;

  /// No description provided for @reqStepOf.
  ///
  /// In en, this message translates to:
  /// **'Step {current} of {total}'**
  String reqStepOf(int current, int total);

  /// No description provided for @reqNext.
  ///
  /// In en, this message translates to:
  /// **'Continue'**
  String get reqNext;

  /// No description provided for @reqBack.
  ///
  /// In en, this message translates to:
  /// **'Back'**
  String get reqBack;

  /// No description provided for @reqSearchPlaceholder.
  ///
  /// In en, this message translates to:
  /// **'Search a title to autofill'**
  String get reqSearchPlaceholder;

  /// No description provided for @reqNoSuggestions.
  ///
  /// In en, this message translates to:
  /// **'No matches. You can still fill it in manually.'**
  String get reqNoSuggestions;

  /// No description provided for @reqPickedTitle.
  ///
  /// In en, this message translates to:
  /// **'Selected'**
  String get reqPickedTitle;

  /// No description provided for @reqClearPick.
  ///
  /// In en, this message translates to:
  /// **'Change'**
  String get reqClearPick;

  /// No description provided for @reqOptional.
  ///
  /// In en, this message translates to:
  /// **'Optional'**
  String get reqOptional;

  /// No description provided for @reqVoteAction.
  ///
  /// In en, this message translates to:
  /// **'Vote'**
  String get reqVoteAction;

  /// No description provided for @reqVotedAction.
  ///
  /// In en, this message translates to:
  /// **'Voted'**
  String get reqVotedAction;

  /// No description provided for @reqCommentsCount.
  ///
  /// In en, this message translates to:
  /// **'{count} comments'**
  String reqCommentsCount(int count);

  /// No description provided for @settingsContentRequest.
  ///
  /// In en, this message translates to:
  /// **'Content Request'**
  String get settingsContentRequest;

  /// No description provided for @settingsContentRequestDesc.
  ///
  /// In en, this message translates to:
  /// **'Request anime, movies, series or music and track progress'**
  String get settingsContentRequestDesc;

  /// No description provided for @updCheckTooltip.
  ///
  /// In en, this message translates to:
  /// **'Check for updates'**
  String get updCheckTooltip;

  /// No description provided for @updChecking.
  ///
  /// In en, this message translates to:
  /// **'Checking for updates...'**
  String get updChecking;

  /// No description provided for @updUpToDate.
  ///
  /// In en, this message translates to:
  /// **'You are on the latest version ({version})'**
  String updUpToDate(String version);

  /// No description provided for @updCheckFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not check for updates. Check your connection.'**
  String get updCheckFailed;

  /// No description provided for @updAvailableBadge.
  ///
  /// In en, this message translates to:
  /// **'Update available'**
  String get updAvailableBadge;

  /// No description provided for @accountRewardsSection.
  ///
  /// In en, this message translates to:
  /// **'Rewards & support'**
  String get accountRewardsSection;

  /// No description provided for @adminAction.
  ///
  /// In en, this message translates to:
  /// **'Action'**
  String get adminAction;

  /// No description provided for @adminApprove.
  ///
  /// In en, this message translates to:
  /// **'Approve'**
  String get adminApprove;

  /// No description provided for @adminCode.
  ///
  /// In en, this message translates to:
  /// **'Code'**
  String get adminCode;

  /// No description provided for @adminDevice.
  ///
  /// In en, this message translates to:
  /// **'Device'**
  String get adminDevice;

  /// No description provided for @adminDone.
  ///
  /// In en, this message translates to:
  /// **'Decision saved.'**
  String get adminDone;

  /// No description provided for @adminEligibleAt.
  ///
  /// In en, this message translates to:
  /// **'Hold ends'**
  String get adminEligibleAt;

  /// No description provided for @adminEmpty.
  ///
  /// In en, this message translates to:
  /// **'Nothing to review here.'**
  String get adminEmpty;

  /// No description provided for @adminEmulator.
  ///
  /// In en, this message translates to:
  /// **'Emulator'**
  String get adminEmulator;

  /// No description provided for @adminFlags.
  ///
  /// In en, this message translates to:
  /// **'Fraud signals'**
  String get adminFlags;

  /// No description provided for @adminMarkPaid.
  ///
  /// In en, this message translates to:
  /// **'Mark as paid'**
  String get adminMarkPaid;

  /// No description provided for @adminNotAllowed.
  ///
  /// In en, this message translates to:
  /// **'This page is for admins only.'**
  String get adminNotAllowed;

  /// No description provided for @adminReasonHint.
  ///
  /// In en, this message translates to:
  /// **'Reason (required, saved to the audit log)'**
  String get adminReasonHint;

  /// No description provided for @adminReasons.
  ///
  /// In en, this message translates to:
  /// **'Reasons'**
  String get adminReasons;

  /// No description provided for @adminReferenceHint.
  ///
  /// In en, this message translates to:
  /// **'Transfer reference or receipt number'**
  String get adminReferenceHint;

  /// No description provided for @adminReferralDetail.
  ///
  /// In en, this message translates to:
  /// **'Referral detail'**
  String get adminReferralDetail;

  /// No description provided for @adminReferred.
  ///
  /// In en, this message translates to:
  /// **'Referred user'**
  String get adminReferred;

  /// No description provided for @adminReferrer.
  ///
  /// In en, this message translates to:
  /// **'Referrer'**
  String get adminReferrer;

  /// No description provided for @adminReject.
  ///
  /// In en, this message translates to:
  /// **'Reject'**
  String get adminReject;

  /// No description provided for @adminRejectBlock.
  ///
  /// In en, this message translates to:
  /// **'Reject and block referrer'**
  String get adminRejectBlock;

  /// No description provided for @adminRevealPayout.
  ///
  /// In en, this message translates to:
  /// **'Show payout details (logged)'**
  String get adminRevealPayout;

  /// No description provided for @adminUser.
  ///
  /// In en, this message translates to:
  /// **'User'**
  String get adminUser;

  /// No description provided for @adminWaiting.
  ///
  /// In en, this message translates to:
  /// **'Waiting for'**
  String get adminWaiting;

  /// No description provided for @monErrAccountName.
  ///
  /// In en, this message translates to:
  /// **'Enter the account holder\'s name.'**
  String get monErrAccountName;

  /// No description provided for @monErrAccountRequired.
  ///
  /// In en, this message translates to:
  /// **'Sign in with an account first.'**
  String get monErrAccountRequired;

  /// No description provided for @monErrAccountTooNew.
  ///
  /// In en, this message translates to:
  /// **'Your account is too new for this.'**
  String get monErrAccountTooNew;

  /// No description provided for @monErrAlreadyReferred.
  ///
  /// In en, this message translates to:
  /// **'You\'ve already used a referral code.'**
  String get monErrAlreadyReferred;

  /// No description provided for @monErrAmount.
  ///
  /// In en, this message translates to:
  /// **'That amount can\'t be redeemed.'**
  String get monErrAmount;

  /// No description provided for @monErrClaimWindow.
  ///
  /// In en, this message translates to:
  /// **'The time to enter a referral code has passed.'**
  String get monErrClaimWindow;

  /// No description provided for @monErrDevice.
  ///
  /// In en, this message translates to:
  /// **'This device can\'t be used for another referral.'**
  String get monErrDevice;

  /// No description provided for @monErrEventInactive.
  ///
  /// In en, this message translates to:
  /// **'The event isn\'t running right now.'**
  String get monErrEventInactive;

  /// No description provided for @monErrGeneric.
  ///
  /// In en, this message translates to:
  /// **'Something went wrong. Please try again.'**
  String get monErrGeneric;

  /// No description provided for @monErrInvalidCode.
  ///
  /// In en, this message translates to:
  /// **'That referral code isn\'t valid.'**
  String get monErrInvalidCode;

  /// No description provided for @monErrMonthlyLimit.
  ///
  /// In en, this message translates to:
  /// **'You\'ve reached this month\'s redemption limit.'**
  String get monErrMonthlyLimit;

  /// No description provided for @monErrNotAvailable.
  ///
  /// In en, this message translates to:
  /// **'This isn\'t available for your account yet.'**
  String get monErrNotAvailable;

  /// No description provided for @monErrOpenRequest.
  ///
  /// In en, this message translates to:
  /// **'You already have a request being reviewed.'**
  String get monErrOpenRequest;

  /// No description provided for @monErrRateLimit.
  ///
  /// In en, this message translates to:
  /// **'This code has reached its limit for now.'**
  String get monErrRateLimit;

  /// No description provided for @monErrSelfReferral.
  ///
  /// In en, this message translates to:
  /// **'You can\'t use your own code.'**
  String get monErrSelfReferral;

  /// No description provided for @monErrTooManyAttempts.
  ///
  /// In en, this message translates to:
  /// **'Too many attempts with invalid codes.'**
  String get monErrTooManyAttempts;

  /// No description provided for @monHistory.
  ///
  /// In en, this message translates to:
  /// **'Status history'**
  String get monHistory;

  /// No description provided for @monLedgerAdjustment.
  ///
  /// In en, this message translates to:
  /// **'Adjustment'**
  String get monLedgerAdjustment;

  /// No description provided for @monLedgerRedemptionHold.
  ///
  /// In en, this message translates to:
  /// **'Redemption request'**
  String get monLedgerRedemptionHold;

  /// No description provided for @monLedgerRedemptionPaid.
  ///
  /// In en, this message translates to:
  /// **'Redemption paid out'**
  String get monLedgerRedemptionPaid;

  /// No description provided for @monLedgerRedemptionRelease.
  ///
  /// In en, this message translates to:
  /// **'Returned from redemption'**
  String get monLedgerRedemptionRelease;

  /// No description provided for @monLedgerReferralReward.
  ///
  /// In en, this message translates to:
  /// **'Referral reward'**
  String get monLedgerReferralReward;

  /// No description provided for @monLedgerReferredBonus.
  ///
  /// In en, this message translates to:
  /// **'Welcome bonus'**
  String get monLedgerReferredBonus;

  /// No description provided for @monStatusApproved.
  ///
  /// In en, this message translates to:
  /// **'Approved'**
  String get monStatusApproved;

  /// No description provided for @monStatusAwaitingReview.
  ///
  /// In en, this message translates to:
  /// **'Awaiting review'**
  String get monStatusAwaitingReview;

  /// No description provided for @monStatusCancelled.
  ///
  /// In en, this message translates to:
  /// **'Cancelled'**
  String get monStatusCancelled;

  /// No description provided for @monStatusExpired.
  ///
  /// In en, this message translates to:
  /// **'Expired'**
  String get monStatusExpired;

  /// No description provided for @monStatusFailed.
  ///
  /// In en, this message translates to:
  /// **'Failed'**
  String get monStatusFailed;

  /// No description provided for @monStatusHeld.
  ///
  /// In en, this message translates to:
  /// **'On hold'**
  String get monStatusHeld;

  /// No description provided for @monStatusPaid.
  ///
  /// In en, this message translates to:
  /// **'Paid'**
  String get monStatusPaid;

  /// No description provided for @monStatusRefunded.
  ///
  /// In en, this message translates to:
  /// **'Refunded'**
  String get monStatusRefunded;

  /// No description provided for @monStatusRejected.
  ///
  /// In en, this message translates to:
  /// **'Rejected'**
  String get monStatusRejected;

  /// No description provided for @monStatusUnderReview.
  ///
  /// In en, this message translates to:
  /// **'Under review'**
  String get monStatusUnderReview;

  /// No description provided for @monStatusWaitingPayment.
  ///
  /// In en, this message translates to:
  /// **'Waiting for payment'**
  String get monStatusWaitingPayment;

  /// No description provided for @orbsAdminReview.
  ///
  /// In en, this message translates to:
  /// **'Orbs review'**
  String get orbsAdminReview;

  /// No description provided for @orbsAdminReviewSub.
  ///
  /// In en, this message translates to:
  /// **'Referrals and redemptions awaiting a decision'**
  String get orbsAdminReviewSub;

  /// No description provided for @orbsAmount.
  ///
  /// In en, this message translates to:
  /// **'{orbs} Orbs'**
  String orbsAmount(String orbs);

  /// No description provided for @orbsBalanceAfter.
  ///
  /// In en, this message translates to:
  /// **'Balance {orbs}'**
  String orbsBalanceAfter(String orbs);

  /// No description provided for @orbsCheckEligibility.
  ///
  /// In en, this message translates to:
  /// **'Check my eligibility'**
  String get orbsCheckEligibility;

  /// No description provided for @orbsClaim.
  ///
  /// In en, this message translates to:
  /// **'Apply code'**
  String get orbsClaim;

  /// No description provided for @orbsClaimAccepted.
  ///
  /// In en, this message translates to:
  /// **'Referral code applied. It will be verified before rewards are given.'**
  String get orbsClaimAccepted;

  /// No description provided for @orbsCodeSaved.
  ///
  /// In en, this message translates to:
  /// **'Referral code saved. Use it when you create your account.'**
  String get orbsCodeSaved;

  /// No description provided for @orbsCopy.
  ///
  /// In en, this message translates to:
  /// **'Copy'**
  String get orbsCopy;

  /// No description provided for @orbsEnterCode.
  ///
  /// In en, this message translates to:
  /// **'Enter referral code'**
  String get orbsEnterCode;

  /// No description provided for @orbsEntrySub.
  ///
  /// In en, this message translates to:
  /// **'Invite friends and earn redeemable Orbs'**
  String get orbsEntrySub;

  /// No description provided for @orbsEventEnded.
  ///
  /// In en, this message translates to:
  /// **'This event isn\'t available right now.'**
  String get orbsEventEnded;

  /// No description provided for @orbsEventEndsOn.
  ///
  /// In en, this message translates to:
  /// **'Ends {date}'**
  String orbsEventEndsOn(String date);

  /// No description provided for @orbsEventTitle.
  ///
  /// In en, this message translates to:
  /// **'Reward Orbs'**
  String get orbsEventTitle;

  /// No description provided for @orbsGetCode.
  ///
  /// In en, this message translates to:
  /// **'Get my referral code'**
  String get orbsGetCode;

  /// No description provided for @orbsHaveCode.
  ///
  /// In en, this message translates to:
  /// **'Have a referral code?'**
  String get orbsHaveCode;

  /// No description provided for @orbsHaveCodeBody.
  ///
  /// In en, this message translates to:
  /// **'You can enter a code within {hours} hours of creating your account.'**
  String orbsHaveCodeBody(int hours);

  /// No description provided for @orbsHoldNote.
  ///
  /// In en, this message translates to:
  /// **'New rewards are held for {hours} hours and checked for fraud before they reach your balance.'**
  String orbsHoldNote(int hours);

  /// No description provided for @orbsHowItWorks.
  ///
  /// In en, this message translates to:
  /// **'How to earn'**
  String get orbsHowItWorks;

  /// No description provided for @orbsVerifiedTitle.
  ///
  /// In en, this message translates to:
  /// **'Verified Badge'**
  String get orbsVerifiedTitle;

  /// No description provided for @orbsVerifiedSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Verification costs {cost} Orbs and is deducted on claim'**
  String orbsVerifiedSubtitle(String cost);

  /// No description provided for @orbsVerifiedOwned.
  ///
  /// In en, this message translates to:
  /// **'Your account is verified'**
  String get orbsVerifiedOwned;

  /// No description provided for @orbsVerifiedClaimCta.
  ///
  /// In en, this message translates to:
  /// **'Claim via Orbs Verified'**
  String get orbsVerifiedClaimCta;

  /// No description provided for @orbsVerifiedOpenBot.
  ///
  /// In en, this message translates to:
  /// **'Open Orbs Verified'**
  String get orbsVerifiedOpenBot;

  /// No description provided for @orbsIneligible.
  ///
  /// In en, this message translates to:
  /// **'Your account isn\'t eligible to invite friends in this event.'**
  String get orbsIneligible;

  /// No description provided for @orbsLedger.
  ///
  /// In en, this message translates to:
  /// **'Orbs history'**
  String get orbsLedger;

  /// No description provided for @orbsLedgerEmpty.
  ///
  /// In en, this message translates to:
  /// **'No Orbs transactions yet.'**
  String get orbsLedgerEmpty;

  /// No description provided for @orbsRedeemClosed.
  ///
  /// In en, this message translates to:
  /// **'Redemption is closed right now.'**
  String get orbsRedeemClosed;

  /// No description provided for @orbsRedeemMin.
  ///
  /// In en, this message translates to:
  /// **'Minimum {orbs} Orbs'**
  String orbsRedeemMin(String orbs);

  /// No description provided for @orbsRedeemRate.
  ///
  /// In en, this message translates to:
  /// **'{orbs} Orbs = {amount}'**
  String orbsRedeemRate(String orbs, String amount);

  /// No description provided for @orbsRedeemTitle.
  ///
  /// In en, this message translates to:
  /// **'Redeem Orbs'**
  String get orbsRedeemTitle;

  /// No description provided for @orbsRedeemUntil.
  ///
  /// In en, this message translates to:
  /// **'Redeem until {date}'**
  String orbsRedeemUntil(String date);

  /// No description provided for @orbsRedemptionDetail.
  ///
  /// In en, this message translates to:
  /// **'Redemption'**
  String get orbsRedemptionDetail;

  /// No description provided for @orbsRedemptions.
  ///
  /// In en, this message translates to:
  /// **'Redemptions'**
  String get orbsRedemptions;

  /// No description provided for @orbsRedemptionsEmpty.
  ///
  /// In en, this message translates to:
  /// **'You haven\'t redeemed any Orbs yet.'**
  String get orbsRedemptionsEmpty;

  /// No description provided for @orbsReferrals.
  ///
  /// In en, this message translates to:
  /// **'Referrals'**
  String get orbsReferrals;

  /// No description provided for @orbsReferralsEmpty.
  ///
  /// In en, this message translates to:
  /// **'No referrals yet. Share your code to start earning.'**
  String get orbsReferralsEmpty;

  /// No description provided for @orbsReferredBy.
  ///
  /// In en, this message translates to:
  /// **'You joined with a referral code.'**
  String get orbsReferredBy;

  /// No description provided for @orbsRewardAction.
  ///
  /// In en, this message translates to:
  /// **'Friend: {action}'**
  String orbsRewardAction(String action);

  /// No description provided for @orbsRewardAfterDays.
  ///
  /// In en, this message translates to:
  /// **'after {days} days'**
  String orbsRewardAfterDays(int days);

  /// No description provided for @orbsRewardSignup.
  ///
  /// In en, this message translates to:
  /// **'A friend signs up with your code'**
  String get orbsRewardSignup;

  /// No description provided for @orbsRewardValue.
  ///
  /// In en, this message translates to:
  /// **'+{orbs} Orbs'**
  String orbsRewardValue(String orbs);

  /// No description provided for @orbsSeeAll.
  ///
  /// In en, this message translates to:
  /// **'See all'**
  String get orbsSeeAll;

  /// No description provided for @orbsShare.
  ///
  /// In en, this message translates to:
  /// **'Share'**
  String get orbsShare;

  /// No description provided for @orbsWalletBalance.
  ///
  /// In en, this message translates to:
  /// **'Available Orbs'**
  String get orbsWalletBalance;

  /// No description provided for @orbsWalletBalanceOf.
  ///
  /// In en, this message translates to:
  /// **'Balance {orbs}'**
  String orbsWalletBalanceOf(String orbs);

  /// No description provided for @orbsWalletEarned.
  ///
  /// In en, this message translates to:
  /// **'Total earned'**
  String get orbsWalletEarned;

  /// No description provided for @orbsWalletLocked.
  ///
  /// In en, this message translates to:
  /// **'In redemption'**
  String get orbsWalletLocked;

  /// No description provided for @orbsWalletPending.
  ///
  /// In en, this message translates to:
  /// **'Under verification'**
  String get orbsWalletPending;

  /// No description provided for @orbsWorthAbout.
  ///
  /// In en, this message translates to:
  /// **'Worth about {amount}'**
  String orbsWorthAbout(String amount);

  /// No description provided for @orbsYourCode.
  ///
  /// In en, this message translates to:
  /// **'Your referral code'**
  String get orbsYourCode;

  /// No description provided for @redeemAccountName.
  ///
  /// In en, this message translates to:
  /// **'Account holder name'**
  String get redeemAccountName;

  /// No description provided for @redeemAccountNumber.
  ///
  /// In en, this message translates to:
  /// **'Account number'**
  String get redeemAccountNumber;

  /// No description provided for @redeemAmountOrbs.
  ///
  /// In en, this message translates to:
  /// **'Orbs used'**
  String get redeemAmountOrbs;

  /// No description provided for @redeemCancel.
  ///
  /// In en, this message translates to:
  /// **'Cancel request'**
  String get redeemCancel;

  /// No description provided for @redeemCancelConfirm.
  ///
  /// In en, this message translates to:
  /// **'Cancel this request and return the Orbs to your balance?'**
  String get redeemCancelConfirm;

  /// No description provided for @redeemCancelled.
  ///
  /// In en, this message translates to:
  /// **'Request cancelled. Orbs returned to your balance.'**
  String get redeemCancelled;

  /// No description provided for @redeemConfirmBody.
  ///
  /// In en, this message translates to:
  /// **'About {amount} will be sent via {method} after manual review. Your Orbs stay locked until then.'**
  String redeemConfirmBody(String amount, String method);

  /// No description provided for @redeemConfirmTitle.
  ///
  /// In en, this message translates to:
  /// **'Redeem {orbs} Orbs?'**
  String redeemConfirmTitle(String orbs);

  /// No description provided for @redeemEstimate.
  ///
  /// In en, this message translates to:
  /// **'Estimated payout'**
  String get redeemEstimate;

  /// No description provided for @redeemInvalidNumber.
  ///
  /// In en, this message translates to:
  /// **'Check the account number format.'**
  String get redeemInvalidNumber;

  /// No description provided for @redeemMethod.
  ///
  /// In en, this message translates to:
  /// **'Payout method'**
  String get redeemMethod;

  /// No description provided for @redeemNotEnough.
  ///
  /// In en, this message translates to:
  /// **'You need at least {orbs} Orbs to redeem.'**
  String redeemNotEnough(String orbs);

  /// No description provided for @redeemNote.
  ///
  /// In en, this message translates to:
  /// **'Reviewer note'**
  String get redeemNote;

  /// No description provided for @redeemPayoutDetails.
  ///
  /// In en, this message translates to:
  /// **'Payout details'**
  String get redeemPayoutDetails;

  /// No description provided for @redeemReference.
  ///
  /// In en, this message translates to:
  /// **'Payout reference'**
  String get redeemReference;

  /// No description provided for @redeemRequestedAt.
  ///
  /// In en, this message translates to:
  /// **'Requested'**
  String get redeemRequestedAt;

  /// No description provided for @redeemReviewNote.
  ///
  /// In en, this message translates to:
  /// **'Every request is reviewed manually and paid out by the Nova team. Only the last digits of your account are shown after submitting.'**
  String get redeemReviewNote;

  /// No description provided for @redeemSubmit.
  ///
  /// In en, this message translates to:
  /// **'Submit request'**
  String get redeemSubmit;

  /// No description provided for @redeemSubmitted.
  ///
  /// In en, this message translates to:
  /// **'Request submitted. We\'ll review it soon.'**
  String get redeemSubmitted;

  /// No description provided for @registerReferralHint.
  ///
  /// In en, this message translates to:
  /// **'Optional'**
  String get registerReferralHint;

  /// No description provided for @registerReferralLabel.
  ///
  /// In en, this message translates to:
  /// **'Referral code'**
  String get registerReferralLabel;

  /// No description provided for @subActiveUntil.
  ///
  /// In en, this message translates to:
  /// **'Active until {date}'**
  String subActiveUntil(String date);

  /// No description provided for @subInvoice.
  ///
  /// In en, this message translates to:
  /// **'Invoice'**
  String get subInvoice;

  /// No description provided for @subInvoiceCopied.
  ///
  /// In en, this message translates to:
  /// **'Invoice ID copied.'**
  String get subInvoiceCopied;

  /// No description provided for @subBody.
  ///
  /// In en, this message translates to:
  /// **'Your support pays for servers and development.'**
  String get subBody;

  /// No description provided for @subCheckoutTitle.
  ///
  /// In en, this message translates to:
  /// **'Checkout'**
  String get subCheckoutTitle;

  /// No description provided for @subComparePlans.
  ///
  /// In en, this message translates to:
  /// **'Compare benefits'**
  String get subComparePlans;

  /// No description provided for @subQrisGuide.
  ///
  /// In en, this message translates to:
  /// **'How to pay'**
  String get subQrisGuide;

  /// No description provided for @subQrisInactive.
  ///
  /// In en, this message translates to:
  /// **'The provider hasn’t activated QRIS for this merchant.'**
  String get subQrisInactive;

  /// No description provided for @subQrisOutage.
  ///
  /// In en, this message translates to:
  /// **'QRIS is temporarily unavailable. If you’ve paid, don’t pay again.'**
  String get subQrisOutage;

  /// No description provided for @subQrisUnverified.
  ///
  /// In en, this message translates to:
  /// **'We couldn’t verify this payment. If charged, contact support with your invoice ID.'**
  String get subQrisUnverified;

  /// No description provided for @subQrisPending.
  ///
  /// In en, this message translates to:
  /// **'Instructions unavailable. Nova will check again.'**
  String get subQrisPending;

  /// No description provided for @subQrisScan.
  ///
  /// In en, this message translates to:
  /// **'Scan QRIS in your banking app or e-wallet. On the same phone, download the code and select it from your gallery.'**
  String get subQrisScan;

  /// No description provided for @subQrisVerify.
  ///
  /// In en, this message translates to:
  /// **'Check the merchant and amount. Confirm only once.'**
  String get subQrisVerify;

  /// No description provided for @subQrisMerchant.
  ///
  /// In en, this message translates to:
  /// **'Merchant'**
  String get subQrisMerchant;

  /// No description provided for @subQrisDownload.
  ///
  /// In en, this message translates to:
  /// **'Download QR code'**
  String get subQrisDownload;

  /// No description provided for @subQrisSaved.
  ///
  /// In en, this message translates to:
  /// **'QR code saved. Use it before the invoice expires.'**
  String get subQrisSaved;

  /// No description provided for @subQrisSaveFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn’t save the QR code. Try again or scan it from another device.'**
  String get subQrisSaveFailed;

  /// No description provided for @subQrisCancel.
  ///
  /// In en, this message translates to:
  /// **'Cancel payment'**
  String get subQrisCancel;

  /// No description provided for @subQrisCancelTitle.
  ///
  /// In en, this message translates to:
  /// **'Cancel this checkout?'**
  String get subQrisCancelTitle;

  /// No description provided for @subQrisKeep.
  ///
  /// In en, this message translates to:
  /// **'Keep invoice'**
  String get subQrisKeep;

  /// No description provided for @subQrisCancelWarning.
  ///
  /// In en, this message translates to:
  /// **'Don’t use a saved code. If you’ve paid, check status instead. Cancelling won’t refund a transfer.'**
  String get subQrisCancelWarning;

  /// No description provided for @subQrisCancelled.
  ///
  /// In en, this message translates to:
  /// **'This QR code is no longer valid.'**
  String get subQrisCancelled;

  /// No description provided for @subQrisGenerate.
  ///
  /// In en, this message translates to:
  /// **'Generate new QRIS'**
  String get subQrisGenerate;

  /// No description provided for @subQrisClosing.
  ///
  /// In en, this message translates to:
  /// **'Payment window closed. Don’t pay again. Waiting for final confirmation.'**
  String get subQrisClosing;

  /// No description provided for @subQrisAuto.
  ///
  /// In en, this message translates to:
  /// **'Status updates automatically. Your receipt is in transaction history.'**
  String get subQrisAuto;

  /// No description provided for @subQrisChecking.
  ///
  /// In en, this message translates to:
  /// **'Checking payment'**
  String get subQrisChecking;

  /// No description provided for @subQrisProcessing.
  ///
  /// In en, this message translates to:
  /// **'Preparing QRIS'**
  String get subQrisProcessing;

  /// No description provided for @subQrisReceived.
  ///
  /// In en, this message translates to:
  /// **'Payment received. We’re checking your membership. Don’t pay again.'**
  String get subQrisReceived;

  /// No description provided for @subQrisReceipt.
  ///
  /// In en, this message translates to:
  /// **'Payment receipt'**
  String get subQrisReceipt;

  /// No description provided for @subQrisVerified.
  ///
  /// In en, this message translates to:
  /// **'Payment verified.'**
  String get subQrisVerified;

  /// No description provided for @subQrisRestore.
  ///
  /// In en, this message translates to:
  /// **'Restore membership'**
  String get subQrisRestore;

  /// No description provided for @subQrisWindow.
  ///
  /// In en, this message translates to:
  /// **'Time left'**
  String get subQrisWindow;

  /// No description provided for @subQrisCheck.
  ///
  /// In en, this message translates to:
  /// **'Check status'**
  String get subQrisCheck;

  /// No description provided for @subQrisUnavailable.
  ///
  /// In en, this message translates to:
  /// **'We can’t open that invoice. Check your transaction history.'**
  String get subQrisUnavailable;

  /// No description provided for @subChoose.
  ///
  /// In en, this message translates to:
  /// **'Choose plan'**
  String get subChoose;

  /// No description provided for @subCurrent.
  ///
  /// In en, this message translates to:
  /// **'Current plan'**
  String get subCurrent;

  /// No description provided for @subDonationLabel.
  ///
  /// In en, this message translates to:
  /// **'Donation'**
  String get subDonationLabel;

  /// No description provided for @subEntrySub.
  ///
  /// In en, this message translates to:
  /// **'Subscriptions and donations'**
  String get subEntrySub;

  /// No description provided for @subExtend.
  ///
  /// In en, this message translates to:
  /// **'Extend plan'**
  String get subExtend;

  /// No description provided for @subForDays.
  ///
  /// In en, this message translates to:
  /// **'for {days} days'**
  String subForDays(int days);

  /// No description provided for @subGatewayMissing.
  ///
  /// In en, this message translates to:
  /// **'This payment method isn\'t available.'**
  String get subGatewayMissing;

  /// No description provided for @subCurrencyEstimate.
  ///
  /// In en, this message translates to:
  /// **'≈ {amount}'**
  String subCurrencyEstimate(String amount);

  /// No description provided for @subHistory.
  ///
  /// In en, this message translates to:
  /// **'Transaction history'**
  String get subHistory;

  /// No description provided for @subHistoryEmpty.
  ///
  /// In en, this message translates to:
  /// **'No transactions yet.'**
  String get subHistoryEmpty;

  /// No description provided for @subLifetime.
  ///
  /// In en, this message translates to:
  /// **'Lifetime'**
  String get subLifetime;

  /// No description provided for @subNone.
  ///
  /// In en, this message translates to:
  /// **'No active plan'**
  String get subNone;

  /// No description provided for @subPerMonth.
  ///
  /// In en, this message translates to:
  /// **'/ month'**
  String get subPerMonth;

  /// No description provided for @subPerYear.
  ///
  /// In en, this message translates to:
  /// **'/ year'**
  String get subPerYear;

  /// No description provided for @subPopular.
  ///
  /// In en, this message translates to:
  /// **'Popular'**
  String get subPopular;

  /// No description provided for @subProcessing.
  ///
  /// In en, this message translates to:
  /// **'Payment is still processing. Check your history shortly.'**
  String get subProcessing;

  /// No description provided for @subResultCancelled.
  ///
  /// In en, this message translates to:
  /// **'Payment cancelled.'**
  String get subResultCancelled;

  /// No description provided for @subResultExpired.
  ///
  /// In en, this message translates to:
  /// **'Payment session expired.'**
  String get subResultExpired;

  /// No description provided for @subResultFailed.
  ///
  /// In en, this message translates to:
  /// **'Payment failed.'**
  String get subResultFailed;

  /// No description provided for @subResultPaid.
  ///
  /// In en, this message translates to:
  /// **'Payment successful. Thank you for your support!'**
  String get subResultPaid;

  /// No description provided for @subSupporter.
  ///
  /// In en, this message translates to:
  /// **'Donated {amount} in total. Thank you!'**
  String subSupporter(String amount);

  /// No description provided for @subTiers.
  ///
  /// In en, this message translates to:
  /// **'Plans'**
  String get subTiers;

  /// No description provided for @subTitle.
  ///
  /// In en, this message translates to:
  /// **'Give Support'**
  String get subTitle;

  /// No description provided for @subTransactionId.
  ///
  /// In en, this message translates to:
  /// **'Transaction'**
  String get subTransactionId;

  /// No description provided for @subUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Plans aren\'t available right now.'**
  String get subUnavailable;

  /// No description provided for @standingRestricted.
  ///
  /// In en, this message translates to:
  /// **'Watch Access Restricted'**
  String get standingRestricted;

  /// No description provided for @standingRestrictedDesc.
  ///
  /// In en, this message translates to:
  /// **'Your account standing is {level}. Watch access is currently unavailable.'**
  String standingRestrictedDesc(String level);

  /// No description provided for @standingLimitedDesc.
  ///
  /// In en, this message translates to:
  /// **'Some features are temporarily limited. Please review our community guidelines.'**
  String get standingLimitedDesc;

  /// No description provided for @standingVeryLimitedDesc.
  ///
  /// In en, this message translates to:
  /// **'Your account has been flagged for review. Watch access is suspended pending review.'**
  String get standingVeryLimitedDesc;

  /// No description provided for @standingAtRiskDesc.
  ///
  /// In en, this message translates to:
  /// **'Your account is at risk of suspension. Please contact support to resolve this.'**
  String get standingAtRiskDesc;

  /// No description provided for @standingSuspendedDesc.
  ///
  /// In en, this message translates to:
  /// **'Your account has been suspended. Please contact support for assistance.'**
  String get standingSuspendedDesc;

  /// No description provided for @standingViewDetails.
  ///
  /// In en, this message translates to:
  /// **'View Account Standing'**
  String get standingViewDetails;

  /// No description provided for @standingContactSupport.
  ///
  /// In en, this message translates to:
  /// **'Contact Support'**
  String get standingContactSupport;

  /// No description provided for @ncClan.
  ///
  /// In en, this message translates to:
  /// **'Clan'**
  String get ncClan;

  /// No description provided for @ncCreateClan.
  ///
  /// In en, this message translates to:
  /// **'Create Clan'**
  String get ncCreateClan;

  /// No description provided for @ncClanName.
  ///
  /// In en, this message translates to:
  /// **'Clan Name'**
  String get ncClanName;

  /// No description provided for @ncClanDescription.
  ///
  /// In en, this message translates to:
  /// **'Description'**
  String get ncClanDescription;

  /// No description provided for @ncClanMembers.
  ///
  /// In en, this message translates to:
  /// **'{count} members'**
  String ncClanMembers(String count);

  /// No description provided for @ncLevel.
  ///
  /// In en, this message translates to:
  /// **'Level {level}'**
  String ncLevel(int level);

  /// No description provided for @ncXpProgress.
  ///
  /// In en, this message translates to:
  /// **'{current} / {needed} XP'**
  String ncXpProgress(int current, int needed);

  /// No description provided for @ncLeaderboard.
  ///
  /// In en, this message translates to:
  /// **'Leaderboard'**
  String get ncLeaderboard;

  /// No description provided for @ncJoinClan.
  ///
  /// In en, this message translates to:
  /// **'Join Clan'**
  String get ncJoinClan;

  /// No description provided for @ncLeaveClan.
  ///
  /// In en, this message translates to:
  /// **'Leave Clan'**
  String get ncLeaveClan;

  /// No description provided for @watchQuotaExhausted.
  ///
  /// In en, this message translates to:
  /// **'Daily watch limit reached'**
  String get watchQuotaExhausted;

  /// No description provided for @watchQuotaResetIn.
  ///
  /// In en, this message translates to:
  /// **'Quota resets in {hours} hours'**
  String watchQuotaResetIn(int hours);

  /// No description provided for @watchQuotaLoginHint.
  ///
  /// In en, this message translates to:
  /// **'Log in to get higher quota'**
  String get watchQuotaLoginHint;

  /// No description provided for @watchQuotaRemaining.
  ///
  /// In en, this message translates to:
  /// **'{count} watches remaining today'**
  String watchQuotaRemaining(int count);

  /// No description provided for @watchQuotaBody.
  ///
  /// In en, this message translates to:
  /// **'You\'ve used all {limit} of today\'s watch sessions. Your quota refills automatically.'**
  String watchQuotaBody(int limit);

  /// No description provided for @watchQuotaGuestBody.
  ///
  /// In en, this message translates to:
  /// **'Guests get a smaller daily quota. Sign in to double it and keep your watch history.'**
  String get watchQuotaGuestBody;

  /// No description provided for @watchQuotaLogin.
  ///
  /// In en, this message translates to:
  /// **'Sign in'**
  String get watchQuotaLogin;

  /// No description provided for @watchQuotaResetsIn.
  ///
  /// In en, this message translates to:
  /// **'Resets in {time}'**
  String watchQuotaResetsIn(String time);

  /// No description provided for @watchQuotaUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Watch access could not be verified'**
  String get watchQuotaUnavailable;

  /// No description provided for @watchQuotaUnavailableBody.
  ///
  /// In en, this message translates to:
  /// **'The access server could not be reached. Check your connection and try again.'**
  String get watchQuotaUnavailableBody;

  /// No description provided for @watchQuotaRetry.
  ///
  /// In en, this message translates to:
  /// **'Try again'**
  String get watchQuotaRetry;

  /// No description provided for @watchQuotaPlans.
  ///
  /// In en, this message translates to:
  /// **'Get more watch access'**
  String get watchQuotaPlans;

  /// No description provided for @watchQuotaResetSoon.
  ///
  /// In en, this message translates to:
  /// **'Reset time is being updated'**
  String get watchQuotaResetSoon;

  /// No description provided for @watchLimitTitle.
  ///
  /// In en, this message translates to:
  /// **'Watch limits'**
  String get watchLimitTitle;

  /// No description provided for @watchLimitDailyUsage.
  ///
  /// In en, this message translates to:
  /// **'Daily usage'**
  String get watchLimitDailyUsage;

  /// No description provided for @watchLimitUsed.
  ///
  /// In en, this message translates to:
  /// **'{used} of {limit} sessions used'**
  String watchLimitUsed(int used, int limit);

  /// No description provided for @watchLimitAbout.
  ///
  /// In en, this message translates to:
  /// **'About daily limits'**
  String get watchLimitAbout;

  /// No description provided for @watchLimitAboutBody.
  ///
  /// In en, this message translates to:
  /// **'Limits keep streaming available for everyone. Your usage resets automatically each day, and unused sessions do not carry over.'**
  String get watchLimitAboutBody;

  /// No description provided for @watchLimitOpenSupport.
  ///
  /// In en, this message translates to:
  /// **'Open support chat'**
  String get watchLimitOpenSupport;

  /// No description provided for @watchLimitHelp.
  ///
  /// In en, this message translates to:
  /// **'Help center'**
  String get watchLimitHelp;

  /// No description provided for @supportChatTitle.
  ///
  /// In en, this message translates to:
  /// **'Nova Support'**
  String get supportChatTitle;

  /// No description provided for @supportChatGuestBody.
  ///
  /// In en, this message translates to:
  /// **'Guests can contact Nova Support without signing in. Other NChat conversations stay locked until you sign in.'**
  String get supportChatGuestBody;

  /// No description provided for @supportChatOpen.
  ///
  /// In en, this message translates to:
  /// **'Contact support'**
  String get supportChatOpen;

  /// No description provided for @supportChatUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Support chat is unavailable right now. Try again shortly.'**
  String get supportChatUnavailable;

  /// No description provided for @supportServiceNotDeployed.
  ///
  /// In en, this message translates to:
  /// **'Support chat has not been activated on the server. No message has been sent. You can still read the help below or return to the previous page.'**
  String get supportServiceNotDeployed;

  /// No description provided for @supportResponseSchedule.
  ///
  /// In en, this message translates to:
  /// **'Daily {start}–{end} WIB'**
  String supportResponseSchedule(String start, String end);

  /// No description provided for @supportWithinHours.
  ///
  /// In en, this message translates to:
  /// **'Within response hours'**
  String get supportWithinHours;

  /// No description provided for @supportOutsideHours.
  ///
  /// In en, this message translates to:
  /// **'Outside response hours'**
  String get supportOutsideHours;

  /// No description provided for @supportWaitingForStaff.
  ///
  /// In en, this message translates to:
  /// **'Awaiting founder or moderator response'**
  String get supportWaitingForStaff;

  /// No description provided for @supportReplyUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Original message unavailable'**
  String get supportReplyUnavailable;

  /// No description provided for @earlyAccessBadge.
  ///
  /// In en, this message translates to:
  /// **'EARLY ACCESS'**
  String get earlyAccessBadge;

  /// No description provided for @clanHubSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Team up and climb the ranks together'**
  String get clanHubSubtitle;

  /// No description provided for @clanEmptyTitle.
  ///
  /// In en, this message translates to:
  /// **'You\'re not in a clan yet'**
  String get clanEmptyTitle;

  /// No description provided for @clanEmptyBody.
  ///
  /// In en, this message translates to:
  /// **'Create your own clan or join one to pool XP and chat with your team.'**
  String get clanEmptyBody;

  /// No description provided for @clanYourClan.
  ///
  /// In en, this message translates to:
  /// **'Your clan'**
  String get clanYourClan;

  /// No description provided for @clanBrowse.
  ///
  /// In en, this message translates to:
  /// **'Browse clans'**
  String get clanBrowse;

  /// No description provided for @clanSearchHint.
  ///
  /// In en, this message translates to:
  /// **'Search public clans'**
  String get clanSearchHint;

  /// No description provided for @clanNoResults.
  ///
  /// In en, this message translates to:
  /// **'No clans found'**
  String get clanNoResults;

  /// No description provided for @clanLeaderboardEmpty.
  ///
  /// In en, this message translates to:
  /// **'No clans yet'**
  String get clanLeaderboardEmpty;

  /// No description provided for @clanJoinWithLink.
  ///
  /// In en, this message translates to:
  /// **'Join with invite link'**
  String get clanJoinWithLink;

  /// No description provided for @clanInviteLinkHint.
  ///
  /// In en, this message translates to:
  /// **'Paste an invite link or code'**
  String get clanInviteLinkHint;

  /// No description provided for @clanTag.
  ///
  /// In en, this message translates to:
  /// **'Tag'**
  String get clanTag;

  /// No description provided for @clanTagHint.
  ///
  /// In en, this message translates to:
  /// **'3–5 letters or numbers'**
  String get clanTagHint;

  /// No description provided for @clanNameHint.
  ///
  /// In en, this message translates to:
  /// **'3–24 characters'**
  String get clanNameHint;

  /// No description provided for @clanDescriptionHint.
  ///
  /// In en, this message translates to:
  /// **'What is your clan about?'**
  String get clanDescriptionHint;

  /// No description provided for @clanIcon.
  ///
  /// In en, this message translates to:
  /// **'Icon'**
  String get clanIcon;

  /// No description provided for @clanBanner.
  ///
  /// In en, this message translates to:
  /// **'Banner'**
  String get clanBanner;

  /// No description provided for @clanChangeBanner.
  ///
  /// In en, this message translates to:
  /// **'Change banner'**
  String get clanChangeBanner;

  /// No description provided for @clanPrivacy.
  ///
  /// In en, this message translates to:
  /// **'Privacy'**
  String get clanPrivacy;

  /// No description provided for @clanPrivacyPublic.
  ///
  /// In en, this message translates to:
  /// **'Public'**
  String get clanPrivacyPublic;

  /// No description provided for @clanPrivacyInvite.
  ///
  /// In en, this message translates to:
  /// **'Invite only'**
  String get clanPrivacyInvite;

  /// No description provided for @clanPrivacyClosed.
  ///
  /// In en, this message translates to:
  /// **'Closed'**
  String get clanPrivacyClosed;

  /// No description provided for @clanPrivacyPublicDesc.
  ///
  /// In en, this message translates to:
  /// **'Anyone can find the clan and ask to join.'**
  String get clanPrivacyPublicDesc;

  /// No description provided for @clanPrivacyInviteDesc.
  ///
  /// In en, this message translates to:
  /// **'People join only through an invite link.'**
  String get clanPrivacyInviteDesc;

  /// No description provided for @clanPrivacyClosedDesc.
  ///
  /// In en, this message translates to:
  /// **'Only the leader and officers can add people.'**
  String get clanPrivacyClosedDesc;

  /// No description provided for @clanAutoAccept.
  ///
  /// In en, this message translates to:
  /// **'Auto-accept join requests'**
  String get clanAutoAccept;

  /// No description provided for @clanAutoAcceptDesc.
  ///
  /// In en, this message translates to:
  /// **'New members join instantly without approval.'**
  String get clanAutoAcceptDesc;

  /// No description provided for @clanCreateCost.
  ///
  /// In en, this message translates to:
  /// **'Creating a clan costs {cost} Orbs'**
  String clanCreateCost(int cost);

  /// No description provided for @clanOrbsBalance.
  ///
  /// In en, this message translates to:
  /// **'Your balance: {balance} Orbs'**
  String clanOrbsBalance(int balance);

  /// No description provided for @clanCreateAction.
  ///
  /// In en, this message translates to:
  /// **'Create for {cost} Orbs'**
  String clanCreateAction(int cost);

  /// No description provided for @clanCreated.
  ///
  /// In en, this message translates to:
  /// **'Clan created'**
  String get clanCreated;

  /// No description provided for @clanAvailable.
  ///
  /// In en, this message translates to:
  /// **'Available'**
  String get clanAvailable;

  /// No description provided for @clanRoleLeader.
  ///
  /// In en, this message translates to:
  /// **'Leader'**
  String get clanRoleLeader;

  /// No description provided for @clanRoleOfficer.
  ///
  /// In en, this message translates to:
  /// **'Officer'**
  String get clanRoleOfficer;

  /// No description provided for @clanRoleMember.
  ///
  /// In en, this message translates to:
  /// **'Member'**
  String get clanRoleMember;

  /// No description provided for @clanLevelLabel.
  ///
  /// In en, this message translates to:
  /// **'Clan level {level}'**
  String clanLevelLabel(int level);

  /// No description provided for @clanMembersCapacity.
  ///
  /// In en, this message translates to:
  /// **'{count}/{capacity} members'**
  String clanMembersCapacity(int count, int capacity);

  /// No description provided for @clanTotalXp.
  ///
  /// In en, this message translates to:
  /// **'{xp} XP'**
  String clanTotalXp(int xp);

  /// No description provided for @clanNextLevelXp.
  ///
  /// In en, this message translates to:
  /// **'{current} / {needed} XP to the next level'**
  String clanNextLevelXp(int current, int needed);

  /// No description provided for @clanContribution.
  ///
  /// In en, this message translates to:
  /// **'{xp} XP contributed'**
  String clanContribution(int xp);

  /// No description provided for @clanTabMembers.
  ///
  /// In en, this message translates to:
  /// **'Members'**
  String get clanTabMembers;

  /// No description provided for @clanTabRanking.
  ///
  /// In en, this message translates to:
  /// **'Ranking'**
  String get clanTabRanking;

  /// No description provided for @clanTabRequests.
  ///
  /// In en, this message translates to:
  /// **'Requests'**
  String get clanTabRequests;

  /// No description provided for @clanOpenChat.
  ///
  /// In en, this message translates to:
  /// **'Clan chat'**
  String get clanOpenChat;

  /// No description provided for @clanInvite.
  ///
  /// In en, this message translates to:
  /// **'Invite'**
  String get clanInvite;

  /// No description provided for @clanAddMember.
  ///
  /// In en, this message translates to:
  /// **'Add member'**
  String get clanAddMember;

  /// No description provided for @clanAddMemberHint.
  ///
  /// In en, this message translates to:
  /// **'Search by name or username'**
  String get clanAddMemberHint;

  /// No description provided for @clanMemberAdded.
  ///
  /// In en, this message translates to:
  /// **'{name} was added to the clan'**
  String clanMemberAdded(String name);

  /// No description provided for @clanSettings.
  ///
  /// In en, this message translates to:
  /// **'Clan settings'**
  String get clanSettings;

  /// No description provided for @clanSaved.
  ///
  /// In en, this message translates to:
  /// **'Changes saved'**
  String get clanSaved;

  /// No description provided for @clanRequestJoin.
  ///
  /// In en, this message translates to:
  /// **'Request to join'**
  String get clanRequestJoin;

  /// No description provided for @clanRequestPending.
  ///
  /// In en, this message translates to:
  /// **'Request sent'**
  String get clanRequestPending;

  /// No description provided for @clanCancelRequest.
  ///
  /// In en, this message translates to:
  /// **'Cancel request'**
  String get clanCancelRequest;

  /// No description provided for @clanJoined.
  ///
  /// In en, this message translates to:
  /// **'You joined the clan'**
  String get clanJoined;

  /// No description provided for @clanRequestSent.
  ///
  /// In en, this message translates to:
  /// **'Join request sent'**
  String get clanRequestSent;

  /// No description provided for @clanInviteOnlyNote.
  ///
  /// In en, this message translates to:
  /// **'This clan accepts members through invite links only.'**
  String get clanInviteOnlyNote;

  /// No description provided for @clanClosedNote.
  ///
  /// In en, this message translates to:
  /// **'This clan is closed. Only its leader or officers can add members.'**
  String get clanClosedNote;

  /// No description provided for @clanInClanNote.
  ///
  /// In en, this message translates to:
  /// **'Leave your current clan before joining another one.'**
  String get clanInClanNote;

  /// No description provided for @clanFullNote.
  ///
  /// In en, this message translates to:
  /// **'This clan is full.'**
  String get clanFullNote;

  /// No description provided for @clanNoRequests.
  ///
  /// In en, this message translates to:
  /// **'No pending requests'**
  String get clanNoRequests;

  /// No description provided for @clanAccept.
  ///
  /// In en, this message translates to:
  /// **'Accept'**
  String get clanAccept;

  /// No description provided for @clanReject.
  ///
  /// In en, this message translates to:
  /// **'Reject'**
  String get clanReject;

  /// No description provided for @clanPromote.
  ///
  /// In en, this message translates to:
  /// **'Make officer'**
  String get clanPromote;

  /// No description provided for @clanDemote.
  ///
  /// In en, this message translates to:
  /// **'Remove officer role'**
  String get clanDemote;

  /// No description provided for @clanTransfer.
  ///
  /// In en, this message translates to:
  /// **'Transfer leadership'**
  String get clanTransfer;

  /// No description provided for @clanTransferConfirm.
  ///
  /// In en, this message translates to:
  /// **'{name} will become the leader and you will become an officer.'**
  String clanTransferConfirm(String name);

  /// No description provided for @clanKick.
  ///
  /// In en, this message translates to:
  /// **'Remove from clan'**
  String get clanKick;

  /// No description provided for @clanKickConfirm.
  ///
  /// In en, this message translates to:
  /// **'{name} will be removed and can\'t rejoin for {hours} hours.'**
  String clanKickConfirm(String name, int hours);

  /// No description provided for @clanViewProfile.
  ///
  /// In en, this message translates to:
  /// **'View profile'**
  String get clanViewProfile;

  /// No description provided for @clanLeaveConfirm.
  ///
  /// In en, this message translates to:
  /// **'You will leave the clan and its chat.'**
  String get clanLeaveConfirm;

  /// No description provided for @clanLeaveHandover.
  ///
  /// In en, this message translates to:
  /// **'Leadership will pass to {name}, the officer with the highest contribution.'**
  String clanLeaveHandover(String name);

  /// No description provided for @clanLeaveDisbandConfirm.
  ///
  /// In en, this message translates to:
  /// **'No officer can take over. Leaving will disband the clan for everyone. Transfer leadership first if you want the clan to continue.'**
  String get clanLeaveDisbandConfirm;

  /// No description provided for @clanLeaveAndDisband.
  ///
  /// In en, this message translates to:
  /// **'Leave and disband'**
  String get clanLeaveAndDisband;

  /// No description provided for @clanLeft.
  ///
  /// In en, this message translates to:
  /// **'You left the clan'**
  String get clanLeft;

  /// No description provided for @clanDisband.
  ///
  /// In en, this message translates to:
  /// **'Disband clan'**
  String get clanDisband;

  /// No description provided for @clanDisbandConfirm.
  ///
  /// In en, this message translates to:
  /// **'The clan, its member list and its chat will be deleted. You can\'t create a new clan for {hours} hours.'**
  String clanDisbandConfirm(int hours);

  /// No description provided for @clanDisbanded.
  ///
  /// In en, this message translates to:
  /// **'Clan disbanded'**
  String get clanDisbanded;

  /// No description provided for @clanModDisband.
  ///
  /// In en, this message translates to:
  /// **'Disband (moderation)'**
  String get clanModDisband;

  /// No description provided for @clanModDisbandConfirm.
  ///
  /// In en, this message translates to:
  /// **'Disband this clan as a moderator? This can\'t be undone.'**
  String get clanModDisbandConfirm;

  /// No description provided for @clanReport.
  ///
  /// In en, this message translates to:
  /// **'Report clan'**
  String get clanReport;

  /// No description provided for @clanReportReasonName.
  ///
  /// In en, this message translates to:
  /// **'Offensive name or tag'**
  String get clanReportReasonName;

  /// No description provided for @clanReportReasonImage.
  ///
  /// In en, this message translates to:
  /// **'Offensive icon or banner'**
  String get clanReportReasonImage;

  /// No description provided for @clanReportReasonDescription.
  ///
  /// In en, this message translates to:
  /// **'Offensive description'**
  String get clanReportReasonDescription;

  /// No description provided for @clanReportReasonOther.
  ///
  /// In en, this message translates to:
  /// **'Something else'**
  String get clanReportReasonOther;

  /// No description provided for @clanReportSent.
  ///
  /// In en, this message translates to:
  /// **'Report sent. Thanks for keeping NChat safe.'**
  String get clanReportSent;

  /// No description provided for @clanInviteTitle.
  ///
  /// In en, this message translates to:
  /// **'Invite link'**
  String get clanInviteTitle;

  /// No description provided for @clanInviteBody.
  ///
  /// In en, this message translates to:
  /// **'Anyone with this link can join during the next {days} days.'**
  String clanInviteBody(int days);

  /// No description provided for @clanInviteShare.
  ///
  /// In en, this message translates to:
  /// **'Share'**
  String get clanInviteShare;

  /// No description provided for @clanInviteCopy.
  ///
  /// In en, this message translates to:
  /// **'Copy link'**
  String get clanInviteCopy;

  /// No description provided for @clanInviteCopied.
  ///
  /// In en, this message translates to:
  /// **'Link copied'**
  String get clanInviteCopied;

  /// No description provided for @clanInviteRevoke.
  ///
  /// In en, this message translates to:
  /// **'Revoke all links'**
  String get clanInviteRevoke;

  /// No description provided for @clanInviteRevoked.
  ///
  /// In en, this message translates to:
  /// **'All invite links were revoked'**
  String get clanInviteRevoked;

  /// No description provided for @clanInviteShareText.
  ///
  /// In en, this message translates to:
  /// **'Join my clan {name} on NChat: {link}'**
  String clanInviteShareText(String name, String link);

  /// No description provided for @clanInvitePreviewTitle.
  ///
  /// In en, this message translates to:
  /// **'Clan invitation'**
  String get clanInvitePreviewTitle;

  /// No description provided for @clanCooldownCreate.
  ///
  /// In en, this message translates to:
  /// **'You can create a new clan again on {date}.'**
  String clanCooldownCreate(String date);

  /// No description provided for @clanCooldownKick.
  ///
  /// In en, this message translates to:
  /// **'You were removed from this clan. You can rejoin on {date}.'**
  String clanCooldownKick(String date);

  /// No description provided for @clanChatManagedNote.
  ///
  /// In en, this message translates to:
  /// **'Members of this chat follow the clan. Manage them from the clan page.'**
  String get clanChatManagedNote;

  /// No description provided for @clanOpenClanPage.
  ///
  /// In en, this message translates to:
  /// **'Open clan page'**
  String get clanOpenClanPage;

  /// No description provided for @clanErrLoginRequired.
  ///
  /// In en, this message translates to:
  /// **'Log in with an account to use clans.'**
  String get clanErrLoginRequired;

  /// No description provided for @clanErrNotLeader.
  ///
  /// In en, this message translates to:
  /// **'Only the clan leader can do this.'**
  String get clanErrNotLeader;

  /// No description provided for @clanErrNotOfficer.
  ///
  /// In en, this message translates to:
  /// **'Only the leader or officers can do this.'**
  String get clanErrNotOfficer;

  /// No description provided for @clanErrCannotKick.
  ///
  /// In en, this message translates to:
  /// **'You can\'t remove someone with an equal or higher role.'**
  String get clanErrCannotKick;

  /// No description provided for @clanErrClosed.
  ///
  /// In en, this message translates to:
  /// **'This clan is closed.'**
  String get clanErrClosed;

  /// No description provided for @clanErrAlreadyInClan.
  ///
  /// In en, this message translates to:
  /// **'You\'re already in a clan. Leave it first.'**
  String get clanErrAlreadyInClan;

  /// No description provided for @clanErrNotInClan.
  ///
  /// In en, this message translates to:
  /// **'You\'re not in a clan.'**
  String get clanErrNotInClan;

  /// No description provided for @clanErrInsufficientOrbs.
  ///
  /// In en, this message translates to:
  /// **'You don\'t have enough Orbs.'**
  String get clanErrInsufficientOrbs;

  /// No description provided for @clanErrCreateCooldown.
  ///
  /// In en, this message translates to:
  /// **'You disbanded a clan recently. Try again later.'**
  String get clanErrCreateCooldown;

  /// No description provided for @clanErrKickCooldown.
  ///
  /// In en, this message translates to:
  /// **'You were removed from this clan recently. Try again later.'**
  String get clanErrKickCooldown;

  /// No description provided for @clanErrFull.
  ///
  /// In en, this message translates to:
  /// **'This clan is full.'**
  String get clanErrFull;

  /// No description provided for @clanErrInviteRequired.
  ///
  /// In en, this message translates to:
  /// **'This clan only accepts invite links.'**
  String get clanErrInviteRequired;

  /// No description provided for @clanErrInviteExpired.
  ///
  /// In en, this message translates to:
  /// **'This invite link has expired.'**
  String get clanErrInviteExpired;

  /// No description provided for @clanErrInviteInvalid.
  ///
  /// In en, this message translates to:
  /// **'This invite link isn\'t valid.'**
  String get clanErrInviteInvalid;

  /// No description provided for @clanErrTargetInClan.
  ///
  /// In en, this message translates to:
  /// **'That user is already in a clan.'**
  String get clanErrTargetInClan;

  /// No description provided for @clanErrTargetGuest.
  ///
  /// In en, this message translates to:
  /// **'That user hasn\'t signed in with an account.'**
  String get clanErrTargetGuest;

  /// No description provided for @clanErrRequestLimit.
  ///
  /// In en, this message translates to:
  /// **'This clan has too many pending requests. Try again later.'**
  String get clanErrRequestLimit;

  /// No description provided for @clanErrRequestGone.
  ///
  /// In en, this message translates to:
  /// **'That request no longer exists.'**
  String get clanErrRequestGone;

  /// No description provided for @clanErrMemberGone.
  ///
  /// In en, this message translates to:
  /// **'That member is no longer in the clan.'**
  String get clanErrMemberGone;

  /// No description provided for @clanErrClanGone.
  ///
  /// In en, this message translates to:
  /// **'This clan no longer exists.'**
  String get clanErrClanGone;

  /// No description provided for @clanErrNameInvalid.
  ///
  /// In en, this message translates to:
  /// **'Use 3–24 letters, numbers, spaces, dots, dashes or underscores.'**
  String get clanErrNameInvalid;

  /// No description provided for @clanErrNameReserved.
  ///
  /// In en, this message translates to:
  /// **'That name is reserved.'**
  String get clanErrNameReserved;

  /// No description provided for @clanErrNameTaken.
  ///
  /// In en, this message translates to:
  /// **'That name is already taken.'**
  String get clanErrNameTaken;

  /// No description provided for @clanErrTagInvalid.
  ///
  /// In en, this message translates to:
  /// **'Tags are 3–5 letters or numbers.'**
  String get clanErrTagInvalid;

  /// No description provided for @clanErrTagReserved.
  ///
  /// In en, this message translates to:
  /// **'That tag is reserved.'**
  String get clanErrTagReserved;

  /// No description provided for @clanErrTagTaken.
  ///
  /// In en, this message translates to:
  /// **'That tag is already taken.'**
  String get clanErrTagTaken;

  /// No description provided for @clanErrInappropriate.
  ///
  /// In en, this message translates to:
  /// **'Contains words that aren\'t allowed.'**
  String get clanErrInappropriate;

  /// No description provided for @clanErrDescriptionLong.
  ///
  /// In en, this message translates to:
  /// **'The description is too long.'**
  String get clanErrDescriptionLong;

  /// No description provided for @clanErrImage.
  ///
  /// In en, this message translates to:
  /// **'The image couldn\'t be used. Upload it again.'**
  String get clanErrImage;

  /// No description provided for @clanErrConflict.
  ///
  /// In en, this message translates to:
  /// **'Something changed at the same time. Try again.'**
  String get clanErrConflict;

  /// No description provided for @clanErrGeneric.
  ///
  /// In en, this message translates to:
  /// **'Something went wrong. Try again.'**
  String get clanErrGeneric;

  /// No description provided for @ncAttachGallery.
  ///
  /// In en, this message translates to:
  /// **'Gallery'**
  String get ncAttachGallery;

  /// No description provided for @ncAttachFile.
  ///
  /// In en, this message translates to:
  /// **'File'**
  String get ncAttachFile;

  /// No description provided for @ncAttachLocation.
  ///
  /// In en, this message translates to:
  /// **'Location'**
  String get ncAttachLocation;

  /// No description provided for @ncAttachCatalog.
  ///
  /// In en, this message translates to:
  /// **'Article'**
  String get ncAttachCatalog;

  /// No description provided for @ncAttachPoll.
  ///
  /// In en, this message translates to:
  /// **'Poll'**
  String get ncAttachPoll;

  /// No description provided for @ncAttachChecklist.
  ///
  /// In en, this message translates to:
  /// **'Checklist'**
  String get ncAttachChecklist;

  /// No description provided for @ncAttachCamera.
  ///
  /// In en, this message translates to:
  /// **'Camera'**
  String get ncAttachCamera;

  /// No description provided for @ncAttachGalleryPermission.
  ///
  /// In en, this message translates to:
  /// **'Allow access to your photos and videos to pick them here.'**
  String get ncAttachGalleryPermission;

  /// No description provided for @ncAttachGalleryAllow.
  ///
  /// In en, this message translates to:
  /// **'Allow access'**
  String get ncAttachGalleryAllow;

  /// No description provided for @ncAttachGalleryEmpty.
  ///
  /// In en, this message translates to:
  /// **'No photos or videos on this device yet.'**
  String get ncAttachGalleryEmpty;

  /// No description provided for @ncAttachGalleryLimited.
  ///
  /// In en, this message translates to:
  /// **'Only some items are shared with Nova. Tap to choose more.'**
  String get ncAttachGalleryLimited;

  /// No description provided for @ncAttachSelectedCount.
  ///
  /// In en, this message translates to:
  /// **'{count} selected'**
  String ncAttachSelectedCount(String count);

  /// No description provided for @ncAttachCaptionHint.
  ///
  /// In en, this message translates to:
  /// **'Add a caption...'**
  String get ncAttachCaptionHint;

  /// No description provided for @ncAttachSendCount.
  ///
  /// In en, this message translates to:
  /// **'Send {count}'**
  String ncAttachSendCount(String count);

  /// No description provided for @ncAttachSendingCount.
  ///
  /// In en, this message translates to:
  /// **'Sending {done} of {total}...'**
  String ncAttachSendingCount(String done, String total);

  /// No description provided for @ncAttachOpenGallery.
  ///
  /// In en, this message translates to:
  /// **'Open system gallery'**
  String get ncAttachOpenGallery;

  /// No description provided for @ncPollNew.
  ///
  /// In en, this message translates to:
  /// **'New Poll'**
  String get ncPollNew;

  /// No description provided for @ncPollQuestionLabel.
  ///
  /// In en, this message translates to:
  /// **'Question'**
  String get ncPollQuestionLabel;

  /// No description provided for @ncPollQuestionHint.
  ///
  /// In en, this message translates to:
  /// **'Ask a question'**
  String get ncPollQuestionHint;

  /// No description provided for @ncPollOptionsLabel.
  ///
  /// In en, this message translates to:
  /// **'Poll options'**
  String get ncPollOptionsLabel;

  /// No description provided for @ncPollOptionHint.
  ///
  /// In en, this message translates to:
  /// **'Option {index}'**
  String ncPollOptionHint(String index);

  /// No description provided for @ncPollAddOption.
  ///
  /// In en, this message translates to:
  /// **'Add an option'**
  String get ncPollAddOption;

  /// No description provided for @ncPollAnonymous.
  ///
  /// In en, this message translates to:
  /// **'Anonymous voting'**
  String get ncPollAnonymous;

  /// No description provided for @ncPollMultiple.
  ///
  /// In en, this message translates to:
  /// **'Multiple answers'**
  String get ncPollMultiple;

  /// No description provided for @ncPollQuiz.
  ///
  /// In en, this message translates to:
  /// **'Quiz mode'**
  String get ncPollQuiz;

  /// No description provided for @ncPollQuizHint.
  ///
  /// In en, this message translates to:
  /// **'A quiz has one correct answer. Tap an option to mark it.'**
  String get ncPollQuizHint;

  /// No description provided for @ncPollCreate.
  ///
  /// In en, this message translates to:
  /// **'Create'**
  String get ncPollCreate;

  /// No description provided for @ncPollNeedQuestion.
  ///
  /// In en, this message translates to:
  /// **'Write the question first.'**
  String get ncPollNeedQuestion;

  /// No description provided for @ncPollNeedOptions.
  ///
  /// In en, this message translates to:
  /// **'Add at least two options.'**
  String get ncPollNeedOptions;

  /// No description provided for @ncPollNeedCorrect.
  ///
  /// In en, this message translates to:
  /// **'Pick the correct answer.'**
  String get ncPollNeedCorrect;

  /// No description provided for @ncPollVotesCount.
  ///
  /// In en, this message translates to:
  /// **'{count} votes'**
  String ncPollVotesCount(String count);

  /// No description provided for @ncPollNoVotes.
  ///
  /// In en, this message translates to:
  /// **'No votes yet'**
  String get ncPollNoVotes;

  /// No description provided for @ncPollAnonymousNote.
  ///
  /// In en, this message translates to:
  /// **'Anonymous poll'**
  String get ncPollAnonymousNote;

  /// No description provided for @ncPollPublicNote.
  ///
  /// In en, this message translates to:
  /// **'Public poll'**
  String get ncPollPublicNote;

  /// No description provided for @ncPollQuizNote.
  ///
  /// In en, this message translates to:
  /// **'Quiz'**
  String get ncPollQuizNote;

  /// No description provided for @ncPollMultipleNote.
  ///
  /// In en, this message translates to:
  /// **'Pick more than one'**
  String get ncPollMultipleNote;

  /// No description provided for @ncPollClosedNote.
  ///
  /// In en, this message translates to:
  /// **'Final results'**
  String get ncPollClosedNote;

  /// No description provided for @ncPollStop.
  ///
  /// In en, this message translates to:
  /// **'Stop poll'**
  String get ncPollStop;

  /// No description provided for @ncPollStopConfirm.
  ///
  /// In en, this message translates to:
  /// **'Stop this poll? Nobody can vote after that.'**
  String get ncPollStopConfirm;

  /// No description provided for @ncPollTapToVote.
  ///
  /// In en, this message translates to:
  /// **'Tap an option to vote'**
  String get ncPollTapToVote;

  /// No description provided for @ncChecklistNew.
  ///
  /// In en, this message translates to:
  /// **'New Checklist'**
  String get ncChecklistNew;

  /// No description provided for @ncChecklistTitleLabel.
  ///
  /// In en, this message translates to:
  /// **'Title'**
  String get ncChecklistTitleLabel;

  /// No description provided for @ncChecklistTitleHint.
  ///
  /// In en, this message translates to:
  /// **'Checklist title'**
  String get ncChecklistTitleHint;

  /// No description provided for @ncChecklistTasksLabel.
  ///
  /// In en, this message translates to:
  /// **'Tasks'**
  String get ncChecklistTasksLabel;

  /// No description provided for @ncChecklistTaskHint.
  ///
  /// In en, this message translates to:
  /// **'Task {index}'**
  String ncChecklistTaskHint(String index);

  /// No description provided for @ncChecklistAddTask.
  ///
  /// In en, this message translates to:
  /// **'Add a task'**
  String get ncChecklistAddTask;

  /// No description provided for @ncChecklistOthers.
  ///
  /// In en, this message translates to:
  /// **'Anyone can tick items'**
  String get ncChecklistOthers;

  /// No description provided for @ncChecklistOthersHint.
  ///
  /// In en, this message translates to:
  /// **'Turn this off to keep the list yours only.'**
  String get ncChecklistOthersHint;

  /// No description provided for @ncChecklistNeedTask.
  ///
  /// In en, this message translates to:
  /// **'Add at least one task.'**
  String get ncChecklistNeedTask;

  /// No description provided for @ncChecklistProgress.
  ///
  /// In en, this message translates to:
  /// **'{done} of {total} done'**
  String ncChecklistProgress(String done, String total);

  /// No description provided for @ncChecklistDoneBy.
  ///
  /// In en, this message translates to:
  /// **'Done by {name}'**
  String ncChecklistDoneBy(String name);

  /// No description provided for @ncLocationTitle.
  ///
  /// In en, this message translates to:
  /// **'Location'**
  String get ncLocationTitle;

  /// No description provided for @ncLocationSend.
  ///
  /// In en, this message translates to:
  /// **'Send this location'**
  String get ncLocationSend;

  /// No description provided for @ncLocationCurrent.
  ///
  /// In en, this message translates to:
  /// **'Current location'**
  String get ncLocationCurrent;

  /// No description provided for @ncLocationAccuracy.
  ///
  /// In en, this message translates to:
  /// **'Accurate to about {meters} m'**
  String ncLocationAccuracy(String meters);

  /// No description provided for @ncLocationDenied.
  ///
  /// In en, this message translates to:
  /// **'Location permission is required to share a place.'**
  String get ncLocationDenied;

  /// No description provided for @ncLocationDisabled.
  ///
  /// In en, this message translates to:
  /// **'Turn on location services first.'**
  String get ncLocationDisabled;

  /// No description provided for @ncLocationFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not get your location. Try again.'**
  String get ncLocationFailed;

  /// No description provided for @ncLocationDragHint.
  ///
  /// In en, this message translates to:
  /// **'Drag the map to fine-tune the point.'**
  String get ncLocationDragHint;

  /// No description provided for @ncLocationRecenter.
  ///
  /// In en, this message translates to:
  /// **'Recenter'**
  String get ncLocationRecenter;

  /// No description provided for @ncLocationOpenMaps.
  ///
  /// In en, this message translates to:
  /// **'Open in Maps'**
  String get ncLocationOpenMaps;

  /// No description provided for @ncLocationNoMaps.
  ///
  /// In en, this message translates to:
  /// **'No maps app found on this device.'**
  String get ncLocationNoMaps;

  /// No description provided for @ncShareTitle.
  ///
  /// In en, this message translates to:
  /// **'Share content'**
  String get ncShareTitle;

  /// No description provided for @ncShareTabArticle.
  ///
  /// In en, this message translates to:
  /// **'Article'**
  String get ncShareTabArticle;

  /// No description provided for @ncShareTabAnime.
  ///
  /// In en, this message translates to:
  /// **'Anime'**
  String get ncShareTabAnime;

  /// No description provided for @ncShareTabFilm.
  ///
  /// In en, this message translates to:
  /// **'Film'**
  String get ncShareTabFilm;

  /// No description provided for @ncShareSearchArticle.
  ///
  /// In en, this message translates to:
  /// **'Search articles'**
  String get ncShareSearchArticle;

  /// No description provided for @ncShareSearchAnime.
  ///
  /// In en, this message translates to:
  /// **'Search anime'**
  String get ncShareSearchAnime;

  /// No description provided for @ncShareSearchFilm.
  ///
  /// In en, this message translates to:
  /// **'Search movies and series'**
  String get ncShareSearchFilm;

  /// No description provided for @ncShareEmpty.
  ///
  /// In en, this message translates to:
  /// **'Nothing matched that search.'**
  String get ncShareEmpty;

  /// No description provided for @ncShareStart.
  ///
  /// In en, this message translates to:
  /// **'Type to search the catalog.'**
  String get ncShareStart;

  /// No description provided for @ncShareFailed.
  ///
  /// In en, this message translates to:
  /// **'Content is not reachable right now.'**
  String get ncShareFailed;

  /// No description provided for @ncShareSend.
  ///
  /// In en, this message translates to:
  /// **'Share'**
  String get ncShareSend;

  /// No description provided for @ncShareOpen.
  ///
  /// In en, this message translates to:
  /// **'Open'**
  String get ncShareOpen;

  /// No description provided for @ncShareSeries.
  ///
  /// In en, this message translates to:
  /// **'Series'**
  String get ncShareSeries;

  /// No description provided for @ncShareMovie.
  ///
  /// In en, this message translates to:
  /// **'Movie'**
  String get ncShareMovie;

  /// No description provided for @ncPreviewLocation.
  ///
  /// In en, this message translates to:
  /// **'Location'**
  String get ncPreviewLocation;

  /// No description provided for @ncPreviewPoll.
  ///
  /// In en, this message translates to:
  /// **'Poll'**
  String get ncPreviewPoll;

  /// No description provided for @ncPreviewChecklist.
  ///
  /// In en, this message translates to:
  /// **'Checklist'**
  String get ncPreviewChecklist;

  /// No description provided for @ncPreviewShare.
  ///
  /// In en, this message translates to:
  /// **'Shared content'**
  String get ncPreviewShare;

  /// No description provided for @ncFileTooBig.
  ///
  /// In en, this message translates to:
  /// **'That file is bigger than 20 MB.'**
  String get ncFileTooBig;

  /// No description provided for @ncFilePickFailed.
  ///
  /// In en, this message translates to:
  /// **'The file could not be read.'**
  String get ncFilePickFailed;
}

class _AppLocalizationsDelegate
    extends LocalizationsDelegate<AppLocalizations> {
  const _AppLocalizationsDelegate();

  @override
  Future<AppLocalizations> load(Locale locale) {
    return SynchronousFuture<AppLocalizations>(lookupAppLocalizations(locale));
  }

  @override
  bool isSupported(Locale locale) =>
      <String>['en', 'id'].contains(locale.languageCode);

  @override
  bool shouldReload(_AppLocalizationsDelegate old) => false;
}

AppLocalizations lookupAppLocalizations(Locale locale) {
  // Lookup logic when only language code is specified.
  switch (locale.languageCode) {
    case 'en':
      return AppLocalizationsEn();
    case 'id':
      return AppLocalizationsId();
  }

  throw FlutterError(
    'AppLocalizations.delegate failed to load unsupported locale "$locale". This is likely '
    'an issue with the localizations generation tool. Please file an issue '
    'on GitHub with a reproducible sample app and the gen-l10n configuration '
    'that was used.',
  );
}
