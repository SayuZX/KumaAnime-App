
## Unreleased — Nova

- Add opt-in local Kuma Engine builds on Flutter 3.50.3, with separate host/target checks, signed Android asset packaging, runtime identification and a same-device benchmark. Keep the existing Android renderer preference unless explicitly overridden. Set the iOS deployment target to 15.0.

- Add the Nova icon family, quieter light and dark themes, solid cards, and a compact Messages inbox with filters beside search.
- Open Home banners directly without playback controls. Stop automatic changes when motion is reduced.
- Support optional YouTube discovery and visible YouTube playback alongside Audius. Keep favorites, playlists and queue controls in Music.

- Rename application display names, native/web metadata, installer output, and app-owned service copy to Nova while retaining stable package and account identities.
- Redesign the shared Android/desktop home with responsive featured artwork, accessible controls, and existing navigation and catalog features.
- Share selected avatar effects across profiles, comments, user lists, and chat surfaces; bound effects to their avatar footprint and pause hidden or reduced-motion animation.
- Align reply previews and message text, shrink short quoted bubbles, and place timestamps and delivery marks alongside the reply when space permits, with a safe trailing footer otherwise.
- Preserve desktop support/cache data during the product-name change without overwriting newer records or reimporting deleted credentials.
- Process decoded Android PCM16 in the Better Player/Media3 pipeline with capability-aware EQ, preamp, dialogue shaping and stereo widening; fail open to public session effects for unsupported output, without proprietary components.
- Use native audio-track identities and acknowledged selection, preserve unambiguous choices after reload, and apply desktop effects through MDK's `audio.avfilter` API.
- Bundle the upstream `DolbySound.apk` and `daxService.apk` as Android-only assets, without installation or playback integration; record source revision, checksums and proprietary redistribution limitations in NOTICE.

### 🎉 New Features
* [7d8a9ac](https://github.com/SayuZX/KumaAnime-App/commit/7d8a9ac): feat: rollback animepahe to HLS streams
* [bf77d31](https://github.com/SayuZX/KumaAnime-App/commit/bf77d31): feat: + linux support
* [68077ae](https://github.com/SayuZX/KumaAnime-App/commit/68077ae): feat: alignment parsing for VTT subs, speed indicator in watch page
* [a66782a](https://github.com/SayuZX/KumaAnime-App/commit/a66782a): feat: still on downloader (UI!!)
* [8414845](https://github.com/SayuZX/KumaAnime-App/commit/8414845): feat: new theme, some tweaks

### 🐛 Bug Fixes & Improvements
* [bc8abd2](https://github.com/SayuZX/KumaAnime-App/commit/bc8abd2): fix: animeonsen
* [5a9e2bc](https://github.com/SayuZX/KumaAnime-App/commit/5a9e2bc): fix: gojo, speedup when in lock mode on watch page
* [2e7a5bf](https://github.com/SayuZX/KumaAnime-App/commit/2e7a5bf): fix comment scoring logic
* [3a453b4](https://github.com/SayuZX/KumaAnime-App/commit/3a453b4): fix: pip on inactive instead of pause, gojo source fix
* [481916d](https://github.com/SayuZX/KumaAnime-App/commit/481916d): fixed gojo
* [5d16bf9](https://github.com/SayuZX/KumaAnime-App/commit/5d16bf9): fixes and addition
* [b6f366c](https://github.com/SayuZX/KumaAnime-App/commit/b6f366c): fix linux downloader
* [1a3ab5c](https://github.com/SayuZX/KumaAnime-App/commit/1a3ab5c): fix: animepahe, anilist list load error for custom list
* [97c026a](https://github.com/SayuZX/KumaAnime-App/commit/97c026a): fix indexing error to edge case where episodes available < episode watched
* [d71dace](https://github.com/SayuZX/KumaAnime-App/commit/d71dace): fix preload quality selection edgecase
* [8526406](https://github.com/SayuZX/KumaAnime-App/commit/8526406): fix quality selection on episode change
* [c084433](https://github.com/SayuZX/KumaAnime-App/commit/c084433): fixes, additions
* [973622e](https://github.com/SayuZX/KumaAnime-App/commit/973622e): fix asp source setting issue, image download completion fix
* [bff8517](https://github.com/SayuZX/KumaAnime-App/commit/bff8517): fix userPrefs value defaulting, refactor animeSpecifcPrefs
* [0aaf001](https://github.com/SayuZX/KumaAnime-App/commit/0aaf001): fixed subtitle settings resetting, changelog update
* [4452b89](https://github.com/SayuZX/KumaAnime-App/commit/4452b89): fix animeonsen
* [179d521](https://github.com/SayuZX/KumaAnime-App/commit/179d521): fix gojo, subs weird characters
* [5aac175](https://github.com/SayuZX/KumaAnime-App/commit/5aac175): fix subs fetching
* [a96789e](https://github.com/SayuZX/KumaAnime-App/commit/a96789e): fixed player not opening offline files
* [298c261](https://github.com/SayuZX/KumaAnime-App/commit/298c261): fix downloader, add subs downloading
* [6fd176e](https://github.com/SayuZX/KumaAnime-App/commit/6fd176e): fix: #22, dub not playing on navigation from watch page
* [214ac75](https://github.com/SayuZX/KumaAnime-App/commit/214ac75): fix n add
* [5c14d8b](https://github.com/SayuZX/KumaAnime-App/commit/5c14d8b): fixes n additions
* [594fc19](https://github.com/SayuZX/KumaAnime-App/commit/594fc19): fix: lime zest id, invalid theme application
* [224187e](https://github.com/SayuZX/KumaAnime-App/commit/224187e): fix gojo, remove d4rt, remove todo
* [1c203c0](https://github.com/SayuZX/KumaAnime-App/commit/1c203c0): fixes
* [42a8d1c](https://github.com/SayuZX/KumaAnime-App/commit/42a8d1c): fix alignment issues in windows
* [d5c3c4c](https://github.com/SayuZX/KumaAnime-App/commit/d5c3c4c): fixes and UI changes
* [7619d86](https://github.com/SayuZX/KumaAnime-App/commit/7619d86): fixes and changes
* [9f24980](https://github.com/SayuZX/KumaAnime-App/commit/9f24980): fix grey screen in infopage
* [dd2dbe2](https://github.com/SayuZX/KumaAnime-App/commit/dd2dbe2): fixes
* [d58154e](https://github.com/SayuZX/KumaAnime-App/commit/d58154e): improvements, fix aniplay
* [424e1a8](https://github.com/SayuZX/KumaAnime-App/commit/424e1a8): fixes and changes
* [fb658a3](https://github.com/SayuZX/KumaAnime-App/commit/fb658a3): fix theme option splash effect on background
* [52dae44](https://github.com/SayuZX/KumaAnime-App/commit/52dae44): fix infinite loading on error(home)
* [7438b5e](https://github.com/SayuZX/KumaAnime-App/commit/7438b5e): fix aniplay update, removed ryuk, subtitle screen?
* [b389e25](https://github.com/SayuZX/KumaAnime-App/commit/b389e25): fix default downloadpath value
* [497756e](https://github.com/SayuZX/KumaAnime-App/commit/497756e): fix: infinite load when planned list length is 0
* [18cd643](https://github.com/SayuZX/KumaAnime-App/commit/18cd643): fixes, additions
* [cef92c1](https://github.com/SayuZX/KumaAnime-App/commit/cef92c1): fix: monochrome black not applying, animeonsen token issue
* [51cf16b](https://github.com/SayuZX/KumaAnime-App/commit/51cf16b): fix streamwish server
* [2221ca1](https://github.com/SayuZX/KumaAnime-App/commit/2221ca1): fixed skip button ignoring server preference, removed backup server
* [8600e9d](https://github.com/SayuZX/KumaAnime-App/commit/8600e9d): fix: player slider showing incorrect value
* [e671885](https://github.com/SayuZX/KumaAnime-App/commit/e671885): fixes
* [d321a36](https://github.com/SayuZX/KumaAnime-App/commit/d321a36): fixes, addition
* [ca0bf5c](https://github.com/SayuZX/KumaAnime-App/commit/ca0bf5c): fix title not showing on home
* [6cb3b21](https://github.com/SayuZX/KumaAnime-App/commit/6cb3b21): fixes and addition
* [86fbb3b](https://github.com/SayuZX/KumaAnime-App/commit/86fbb3b): fixes and improvements
* [a643abd](https://github.com/SayuZX/KumaAnime-App/commit/a643abd): fixes and additions
* [e75e31e](https://github.com/SayuZX/KumaAnime-App/commit/e75e31e): fixed
* [112664e](https://github.com/SayuZX/KumaAnime-App/commit/112664e): fixes and changes
* [741e129](https://github.com/SayuZX/KumaAnime-App/commit/741e129): fixed minor fuckup
* [228e7f4](https://github.com/SayuZX/KumaAnime-App/commit/228e7f4): fixes and additions
* [789ed52](https://github.com/SayuZX/KumaAnime-App/commit/789ed52): fixes and addition
* [d9a1c25](https://github.com/SayuZX/KumaAnime-App/commit/d9a1c25): fixes: time not retained after quality change
* [0e3f2c3](https://github.com/SayuZX/KumaAnime-App/commit/0e3f2c3): fixes in watching indexing
* [678537d](https://github.com/SayuZX/KumaAnime-App/commit/678537d): fixes and additions
* [a998eee](https://github.com/SayuZX/KumaAnime-App/commit/a998eee): fix: nav bar transparency, updates
* [d5cbf62](https://github.com/SayuZX/KumaAnime-App/commit/d5cbf62): fixed completed notification

### 🔧 Refactors
* [d671f3d](https://github.com/SayuZX/KumaAnime-App/commit/d671f3d): refactoring... nothing new
* [20e9c3b](https://github.com/SayuZX/KumaAnime-App/commit/20e9c3b): refactor episodes paging
* [d2aa5fb](https://github.com/SayuZX/KumaAnime-App/commit/d2aa5fb): refactor and additions
* [17b506e](https://github.com/SayuZX/KumaAnime-App/commit/17b506e): refactor
* [306b5fd](https://github.com/SayuZX/KumaAnime-App/commit/306b5fd): refactor making cards, add amoled background
* [b5156a6](https://github.com/SayuZX/KumaAnime-App/commit/b5156a6): refactored enums, made it a separarte file
* [ac87b61](https://github.com/SayuZX/KumaAnime-App/commit/ac87b61): refactor and changes

### 🧹 Chores & Documentation
* [5c1c5f3](https://github.com/SayuZX/KumaAnime-App/commit/5c1c5f3): docs: update changelog for v1.4.3
* [4922f0d](https://github.com/SayuZX/KumaAnime-App/commit/4922f0d): docs: remove placeholder role mentions
* [30e9e37](https://github.com/SayuZX/KumaAnime-App/commit/30e9e37): chore: add build & release workflows with Discord notifications

---
**Full Changelog**: https://github.com/SayuZX/KumaAnime-App/compare/5fecc3929cb7ecbdcf809811e8aec0f78b302f51...v1.4.4
