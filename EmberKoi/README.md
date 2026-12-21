# EmberKoi ⌚️

A standalone Apple Watch app for scrolling Reddit clips without end. Clips are always muted and the feed shows no titles, scores or comments: you just scroll.

The name and the icon were rolled at random (`Scripts/reroll.sh` rolls new ones).

<p align="center"><img src="EmberKoi/Assets.xcassets/AppIcon.appiconset/AppIcon.png" width="160" alt="App icon"></p>

## Features

| | |
|---|---|
| **Always muted** | `SilentPlayer` pins `isMuted = true` and `volume = 0` in its own setters, so nothing can turn audio on. Reddit's DASH fallback streams have no audio track anyway. The app never opens an audio session. |
| **Its own PIN** | A 4-digit PIN, separate from the watch passcode, is asked for on every launch and again after the wrist has been down for 20 s. The PIN is stored only as a salted PBKDF2-SHA256 hash (60k rounds) in the Keychain (`WhenUnlockedThisDeviceOnly`). Wrong PINs lock you out for longer and longer (30 s, then 1 m, 5 m, 15 m, 1 h). The 10th wrong PIN erases the session. |
| **One-tap sign out** | There's no confirmation step. It revokes the token with Reddit, then erases the Keychain, settings, recent searches and the image/video cache. |
| **Doom scroll** | Swipe up, or turn the **Digital Crown** one notch, for the next clip. On Series 9+ and Ultra 2+, the **double-tap** gesture also goes to the next clip. Tap pauses. No text appears on top of the video. |
| **Right pane** | Swipe left to open it. It has **For You** (your home feed), **Subscribed** (only your subscriptions), each of your communities, Search, Hide NSFW, and Sign Out. |
| **HD video and GIFs** | Clips start playing on their own, loop, and play at up to 720p (true HD on a watch panel). Reddit video, Reddit GIFs, Imgur `.gifv`, crossposts, and external clips Reddit has turned into MP4 are all supported. |
| **Search** | Searches Reddit and keeps only results that are playable clips, which also start playing on their own. The last 5 searches are kept. |
| **Privacy in Always-On** | When the wrist drops, the clip pauses and a black cover hides it. |

## Look and feel

* Every clip fills the screen. Tall clips fill the face. Wide clips are fitted over a blurred copy of their own poster.
* The poster appears at once and cross-fades into the video when the first frame arrives.
* Paging uses spring animations with haptic detents on the crown. Buttons use watchOS 26 Liquid Glass.
* The accent palette is made from the random icon, so the app always matches its icon.

## Engineering

* **Stack:** Swift 6 with strict concurrency, SwiftUI, Observation (`@Observable`) and Swift Testing. The deployment target is **watchOS 26** (this supports the same watches as watchOS 11: Series 6 and later, SE 2nd gen, all Ultras). The app target uses MainActor isolation by default.
* **No third-party dependencies.** Networking and parsing live in `Packages/RedditCore`, a pure-Foundation package with unit tests that also builds on Linux.
* **Lightweight:** only the previous, current and next cells exist in the view tree. At most 4 `AVPlayer`s are alive at once, and the 2 clips after the current one are preloaded. Each player buffers 4 s ahead. Posters are about 320 px JPEGs. Clips that won't play, or that stall for 15 s, drop out of the queue on their own.
* **API:** Reddit OAuth "installed app" with `duration=permanent`, so you sign in once. It asks only for the `read` and `mysubreddits` scopes. Token refreshes are shared between requests and retried once on a 401. Requests go to `raw_json=1` endpoints.

```
EmberKoi/
├── project.yml                 XcodeGen spec (EmberKoi.xcodeproj is generated from it and committed)
├── Config/App.xcconfig         name, bundle ID, team, Reddit client ID
├── Packages/RedditCore/        models, media extraction, OAuth, API client and tests
├── EmberKoi/
│   ├── App/                    @main, AppModel (session state machine), config
│   ├── Security/               Keychain, PINVault (PBKDF2, lockouts)
│   ├── Feed/                   FeedModel, PlayerPool, SilentPlayer, FeedPager, VideoCell, FeedScreen
│   ├── Pane/                   SourcePane (right pane)
│   ├── Lock/                   PIN pad, unlock, create-PIN, Always-On privacy cover
│   ├── Onboarding/             Sign-in
│   └── Design/                 Theme, generated Palette
└── Scripts/                    make_icon.py (random icon and palette), reroll.sh
```

## Setup (about 5 minutes)

1. **Register a Reddit app.** Go to <https://www.reddit.com/prefs/apps> and create an app.
   * Type: **installed app**
   * Redirect URI: `emberkoi://oauth`
   * Copy the client ID, which is the short string under the app name. Reddit's Data API terms apply, and personal, non-commercial use fits the free tier. If Reddit asks you to request API access for a new app, do that first.
2. **Configure the build.** Edit `Config/App.xcconfig` and set `REDDIT_CLIENT_ID` and `DEVELOPMENT_TEAM`. Change `APP_BUNDLE_ID` to something you own. To keep these values out of git, put them in a `Config/Local.xcconfig` instead.
3. **Open the project.** Open `EmberKoi.xcodeproj` in **Xcode 26 or later**. If you change `project.yml`, run `brew install xcodegen && xcodegen` to regenerate the project.
4. **Run it.** Pick your Apple Watch, or a watchOS 26 simulator, and press Run. Sign in with Reddit on the watch, choose a PIN, and start scrolling.

To run the core tests, use `cd Packages/RedditCore && swift test`. They run on macOS and Linux.

## Notes

* Signing in happens on the watch through Apple's secure web sheet (`WebAuthenticationSession`, ephemeral, with no shared cookies). Typing a Reddit password on a watch is fiddly, so it's easiest to sign in with a password manager or by dictation.
* Changing `REDDIT_REDIRECT_SCHEME` means you must also change the redirect URI registered at Reddit.
* Reddit allows about 100 requests a minute per OAuth client. A feed page costs 1 to 4 requests, because most posts aren't videos.
