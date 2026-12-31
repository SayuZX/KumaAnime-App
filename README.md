# Nova

A Flutter application for streaming and downloading anime on Android and desktop.

When upgrading from Kuma Anime, package identifiers, sign-in configuration, and existing data keys stay unchanged. Close the old desktop app before starting Nova; the startup migration preserves its support/cache files and stops with a retryable error if storage cannot be migrated safely.

## Features

- **Responsive Home:** Shared Android and desktop discovery with artwork-led featured titles, search, shortcuts, watch history, and existing catalog actions.
- **Catalog:** Search movies, series, anime and comics from Home. Each title links to its provider and license. [TVmaze](https://www.tvmaze.com/api), [Wikidata](https://www.wikidata.org/wiki/Wikidata:Licensing) and [MangaUpdates](https://api.mangaupdates.com/) supply metadata, not streaming or download rights. The catalog offers selected, verified silent films and public-domain scans from [Wikimedia Commons](https://commons.wikimedia.org/wiki/Commons:Reusing_content_outside_Wikimedia), and [David Revoy’s comics](https://www.peppercarrot.com/en/about/index.html). Available editions and translations vary by title. Offline access is limited to copies the provider permits.
- **Library and releases:** Open the bookmark in Search for watch and reading lists. Follow a title to receive releases, and control alerts under **NChat → Settings → Notifications**. Downloads are managed from Search or Storage. Catalog administrators can change source priority, suspend a source and review reports from Home. These features require the updated Nova gateway.
- **Watch history:** Nova keeps watched anime and episode positions on this device, including your existing history. Home, Library, History and search share the same records, even when signed out or offline. Remove a title in History to clear its local progress and matching resume session. Editing an AniList entry does not change your Nova history. Streaming and online catalog results still need a connection.
- **Music:** Browse YouTube video metadata or explicitly select Audius audio, search by title or artist, and save songs to local playlists. Expand the mini player to manage artwork, synced lyrics, playback and the queue.
- **Settings:** Open Settings from the Home header on Android. Search in English or Indonesian, including inside collapsed sections. On wide desktop windows, the selected page stays open beside the list.
- **Chats:** From the conversation list, swipe right to mark read or unread, further to pin. Swipe left to archive, further to mute. In right-to-left layouts the gestures mirror. Change them in **NChat → Settings → Chat settings**. Hold a conversation for selection, folders and favorites. Inside a conversation, swipe to reply or hold a message to react. Open the title for contact or group settings, shared files, media and links.
- **Privacy and appearance:** Search NChat settings in English or Indonesian. Account settings sync when connected; individual conversations can override their appearance, media and alerts. Photos selected as wallpaper stay on the device. Device lock uses the OS credential screen. In **Connected devices**, select a session to review, rename or revoke it. This closes its live connection and ends access to the Nova chat gateway, including after token refresh. Sessions expire after 30 days without activity. Update both devices to manage simultaneous sign-ins separately.
- **Two-step verification:** After the operator enables [Firebase TOTP](https://firebase.google.com/docs/auth/android/totp-mfa) and `nova_totp_enrollment`, verified email accounts can add an authenticator in **NChat → Settings → Security** on Android or iOS. Keep access to the authenticator when changing phones. Turning off new enrollments does not turn off an existing second factor.
- **Calls:** Open **Calls** in NChat to view history or call back. Back minimizes an active call; use the end button to disconnect. Group calls, scheduled links and voice channels require the server's conferencing service. A room link does not grant membership. See [call setup](firebase/CALLS.md).
- **Groups and Communities:** Open a room’s title to see members, shared media, rules, invitations, and activity. Owners can transfer ownership before leaving. Public spaces are discoverable; private links request approval, and invite-only spaces require a valid invitation. Verification adds moderator approval to any of these modes. Scan the invitation QR with your phone camera or paste the code into **Invitations**.
- **Community boards:** Open the board in a room for announcements and scheduled events. Use **Communities** to choose interests, browse channels and reply in threads. Watch and listening parties synchronize playback time; each participant selects a local copy. No media is uploaded to the party.
- **Clans:** Open **Clans** in NChat or **Guild** in Nova World with the same signed-in account. Chat, finish episodes or complete clan objectives on a connected World server to earn XP and supplies. Donate supplies to the shared stock; officers and leaders can spend it on the Aurelia hall. Daily missions reset at midnight UTC and weekly missions on Mondays. Guest saves stay separate.
- **Notifications:** Chat messages use the device notification center. Reply or mark a conversation read from a notification where permitted. Activity, invitations and rewards appear in NChat's notification center. In-app action confirmations and errors stay in the top capsule. System download and playback notifications stay in the notification shade.
- **Nova World:** Choose **Nova World** in the mobile Home shortcuts. Follow the gold marker to Sora, use the interaction button and claim the reward in the journal. Drag to orbit, pinch to zoom, and use the joystick to move. The atlas lets you mark destinations and revisit discovered regions. The four-square menu opens your sessions, seasonal track, settings and controls. Guest saves stay on the device, separate from signed-in saves.
- **Edit Profile → Profile Customization:** Preview your banner, theme, avatar sizes, chat and member list. **Apply** stages an item and **Save Changes** publishes the profile. **Cancel** leaves the selection unchanged. From **Nova Store**, Apply changes the selected slot directly. Filter by collection or access, save favorites, or reset all three slots after confirmation. New premium items require a subscription or an individual grant. Animation quality, reduced motion, data saving and chat visibility sync with your account. **Original timing** follows each effect’s intro and loops; a shorter maximum stops playback early.
- **Nameplates:** Preview your identity in conversations, friends and a chat profile. **Reset** shows the currently selected plate without saving. Lists use still images; opening a profile or replaying its preview animates for up to three seconds. Message bubbles stay undecorated. Availability depends on the server catalog and distribution rights. See [NOTICE](NOTICE).
- **Friends:** Search by username or UID and open a profile before sending a request. Manage incoming and outgoing requests, friends and blocked accounts from the Friends screen.
- **Content Requests:** Open Requests from Home or Settings. Choose Anime, Movie, Series or Music. Check the suggested title and availability before sending. Vote for existing requests instead of resubmitting. **My requests** includes cancelled submissions and status history. You can edit or cancel until processing begins. Staff use the **Review queue** to set priority, report progress, explain a rejection or link to completed content.
- **Readable Replies:** Quoted chat messages share a compact content width. Timestamps and delivery marks sit beside short replies and move below longer replies when space is insufficient.
- **Chat emoji:** Nova uses the device emoji font by default. Import a TTF, OTF, TTC or your existing `kuma_res_01.bin` Nova emoji pack under **NChat → Emoji font**. The app does not fetch fonts at startup.
- **Streaming & Downloading:** Fast streaming and offline download manager.
- **External Subtitles (Beta):** Highly customizable subtitle settings (adjust font size, family, colors, opacity, outline, background, and timing offset).
- **Weekly Schedule:** Tracking currently releasing weekly airing anime grouped by day.
- **Terbaru Page:** Discover recent episodes, newly added anime, and manga updates.
- **Appearance:** Choose System, Light, Dark or AMOLED and set the accent and font in **Appearance & Theme**. Adjust layout in **Personalization** and text size and motion in **Accessibility**. Reduce motion skips the opening animation. Returning from the background resumes the current screen.

### Audio and sound

Music offers two explicitly selected sources. YouTube uses the Data API for video metadata and its embedded player for playback; a missing API key shows an error and retry instead of silently switching sources. Audius plays independently available audio with background playback and Android media controls. Use the Music source menu to select **Audius audio** or **YouTube video**. Playlists, favorites, recently played tracks, the queue and the last position stay on this device. Choose Classic, Vinyl, Lyrics First, Minimal, Cassette, Halo or Polaroid in **Music settings → Player Appearance**, with live artwork, blur, animation and dynamic color controls. Queue actions include Play All, Shuffle Play, Play Next, Add to Queue, reorder and repeat; compatible Audius tracks on Android support gapless preloading and optional crossfade; desktop playback uses sequential audio tracks.

Enable [YouTube Data API v3](https://developers.google.com/youtube/v3/getting-started) and allow it on the key used by Music. On Android, Nova uses the Firebase Android app key unless you supply a dedicated `YOUTUBE_API_KEY`. Register `app.kumaanime` with the SHA-1 of each installed signing certificate (debug or Play App Signing). Nova reads the certificate from the APK; `YOUTUBE_ANDROID_CERT_SHA1` is an optional override. Enabling the API alone does not change key restrictions. Keep existing Firebase API permissions intact.

Prefer separate restricted keys per platform. Supply `YOUTUBE_API_KEY` in an untracked file using `flutter run --dart-define-from-file=.env.json` or the same flag at build time. On iOS restrict the key to the Runner bundle ID. A distributed client key is not secret. Check [project quotas](https://developers.google.com/youtube/v3/determine_quota_cost) if searches stop working while charts still load.

The key is used for public metadata, not streaming. Albums are public album playlists and artists are channels. YouTube playback needs the visible embedded video. Minimizing or covering it pauses playback; reopen the player to resume. For background audio and Android media controls, select Audius and enable background playback. If a video is unavailable, use the link to open YouTube. See [Nova Music](docs/nova-cinema.md).

- The player Audio panel shares volume, native audio-track selection and Audio FX settings. A track is marked selected only after the player confirms it; duplicate-language tracks remain distinct.
- Android first processes decoded PCM16 inside the local Better Player/Media3 pipeline, exposing only effects supported by the active channel format. Non-PCM output fails open to public per-session `DynamicsProcessing`/`Equalizer`/`Virtualizer` effects. Neither path is Atmos.
- Desktop uses the existing fvp/MDK engine's `audio.avfilter` processing. Web and iOS do not expose these native effects.
- Audio FX runs inside Nova using standard platform audio APIs, without detecting or opening any device-provided Dolby app.
- Android builds exclude the two inert Dolby APKs. Playback and Audio FX do not depend on them. See [NOTICE](NOTICE) for provenance.

## Getting Started

### Prerequisites

Ensure you have the Flutter SDK installed on your system:
- Flutter compatible with `pubspec.lock` (Flutter 3.47 or later for the current dependency resolution).
- Android SDK (compile SDK version 37, target SDK version 34)
- The local Better Player fork at `betterplayer/`, as configured in `pubspec.yaml`. It contains Nova's native audio-track APIs and decoded-PCM Audio FX processor.

### Kuma Engine

Android release APKs default to ARM64 with Flutter assets signed inside `libpayload.so`. Set up the [Kuma engine and FEAP keys](custom-engine/docs/BUILDING.md#rilis-feap-v3) first. Missing signing material or an incompatible engine fails the build. Debug and profile builds still use standard Flutter. The multi-ABI GitHub workflow explicitly selects standard APKs (`KUMA_ASSETS=apk`). See the [audit](custom-engine/docs/ENGINE_AUDIT.md), [custom patches](custom-engine/docs/CUSTOM_PATCHES.md), [migration](custom-engine/docs/MIGRATION.md) and [benchmark protocol](custom-engine/docs/BENCHMARK.md).

### Building from Source

Keep the checkout outside synced folders. If D8 reports a numbered copy such as `FlutterState 2.class`, pause sync, run `flutter clean` and rebuild. Do not delete the local `betterplayer/` fork or your global Gradle cache.

To build a release APK, follow these commands:

```bash
flutter pub get
flutter build apk --release
```

The compiled APK will be located at:
`build/app/outputs/flutter-apk/app-release.apk`

For standard Android builds use `KUMA_ASSETS=apk flutter build apk --release --split-per-abi --tree-shake-icons --split-debug-info=build/debug-info/split`. Prefer `app-arm64-v8a-release.apk` for ARM64 devices. Keep the symbols and R8 mapping with your private build records. Android extracts compressed native libraries on install; the download size is not the installed size.

### Nova Update Center

Open **Settings → Update Center** or **About Nova → Update Center**. Stable is the default channel. Update All covers the application and already installed packs, not unused features. The first visit to Nova World offers the required data and an optional HD texture pack. After installation you can play offline, manage storage or restore the previous pack without deleting saves.

For Android installations from the [Nova website](https://nova.axiomcreative.xyz/download), tap **Update now** to download the matching `.patch` files. Nova rebuilds and verifies the signed app on your device, then starts installation. On Android 12 and later, an eligible update can finish without a second tap. Confirm if Android asks. If no patch matches, **Download full APK** is a separate choice, never part of **Update all**. For a `.patch` saved from the site, choose **Install local patch** and confirm the target version. Clearing the update cache discards temporary files, not installed packs or account data. Google Play installations update through Play.

If Android asks for permission, allow installs from Nova and return to Update Center. **Retry** reuses the verified APK. If your version has no **Install local patch** option, download the **full APK** from the Nova website, open it from Downloads, and choose **Update**. If Android reports a package conflict, use the original installation source. Do not uninstall Nova or clear app data.

For a local Android release, Gradle reserves a UTC sequence automatically. To share a release across platforms, reserve once with `node tool/updates/version.cjs` and export the returned `displayVersion` as `NOVA_DISPLAY_VERSION` for that build. Use `tool/updates/build-ios.sh` with the approved export options and `NOVA_DISTRIBUTION=appstore` or `testflight`. Use the protected **Build and Release** workflow for application binaries and **Nova World Resources** for data-only updates. Keep the Ed25519 private signing key outside the checkout. Never publish a client containing server credentials or unapproved artwork; see [NOTICE](NOTICE).

### Running on Device / Emulator

To run the application in developer mode:

```bash
flutter run
```

### Nova World

**Three.js is the active development target.** Normal `flutter run` and `flutter build apk` use Three.js, not Godot. The Android and iOS game requires WebGL 2 and WebAssembly in the system WebView. The engine ships with the app. For a standalone browser session with a separate local save, use Node 22+:

```bash
cd game_engine
npm ci
npm run build
npm start
```

Open `http://127.0.0.1:4173/`. Move with WASD, rotate by dragging, interact with E, open the journal with T and view controls with H. Rebuild the game before packaging Flutter after changing the engine or art. Bundled third-party licenses are in `assets/nova_world/licenses.txt`.

`npm run resources` in `game_engine/` stages maps, models and textures in `build/nova-resources/` without rebuilding the application. `npm run build` also compiles the engine. Changes to application code, scripts or native libraries require a platform release. Flutter stages the standard Android APK under `build/nova-android/threejs/`. The optional [Godot Android build](MIGRATION.md#android-dan-flutter) has its own application ID, private storage and output directory. Use the engine-specific paths rather than the shared, last-built `app-debug.apk`.

NChat, Clan, cloud saves, seasonal rankings and opt-in guild rooms use the Nova VPS at `NOVA_API_BASE_URL/nchat/` over HTTPS with Firebase Auth, SQLite, WebSocket updates and FCM. No Cloud Functions hosting is required for those routes. Use a shared room code to see nearby players and assist them. Combat runs locally; guild rooms exchange player positions and actions, not an authoritative shared boss simulation. Seasons default to 45 days (server setting `NOVA_SEASON_DAYS`, 30–60). Daily resets use UTC midnight and weekly resets use Monday UTC. Guest play uses a separate local calendar and does not contribute to rankings.

## Contributing

Contributions are welcome! Please feel free to open issues, submit feedback, or create pull requests. Refer to [CONTRIBUTING.md](CONTRIBUTING.md) for more details.

## Credits

Nova is based on [AnimeStream](https://github.com/frostnova721/animestream) by [frostnova721](https://github.com/frostnova721), licensed under GPL-3.0. See [NOTICE](NOTICE) for upstream attribution.

## License

This project is licensed under the GNU General Public License v3 - see the [LICENSE](LICENSE) file for details.
