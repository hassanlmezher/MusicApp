<img src="brand/app-icon.svg" width="96" alt="MusicApp icon">

# MusicApp

Native music player for iOS 16+ (SwiftUI) and Android 8+ (Kotlin, Jetpack Compose, Material 3).

- **Search** songs, albums and artists (Deezer public catalog, iTunes high-res artwork).
- **Full-length playback**: each song is matched to a YouTube upload (title + artist + duration) and its best M4A audio stream is extracted on-device with [YouTubeKit](https://github.com/alexeichhorn/YouTubeKit).
- **Unlimited offline downloads**: background `URLSession`; audio `.m4a`, `cover.jpg` and `lyrics.lrc` are saved in `Documents/Offline/<track>/`, excluded from iCloud backup. Downloaded songs always play from disk, including in Airplane Mode.
- **Synced lyrics** from lrclib.net, Apple-Music-style auto-scroll, tap a line to seek.
- **7-band EQ** (`AVAudioEngine` + `AVAudioUnitEQ`) with Flat, Bass Boost, Pop, Rock and Vocal presets plus custom sliders.
- **Background audio**, lock screen and Control Center controls, AirPods controls.
- **Library**: liked songs, playlists, downloads, "Downloaded only" filter, queue editing.
- **Personal Home, no login**: each phone counts its own plays, likes and downloads (with each artist's Deezer ID). Home picks that phone's top 3 artists and builds **Suggested for You** (Deezer `/artist/{id}/radio`, falling back to `/top`) and **More Like _Artist_** (`/artist/{id}/related`). The global `/chart` is shown only while a phone has no history yet. On iOS the counts live in `Application Support/listening-stats.json`; on Android in Jetpack DataStore.
- **Import from Spotify**: paste a public playlist link (Library → Import from Spotify). Every song is matched to the Deezer catalog (ISRC, then title + artist + duration), so imported songs play, download and show lyrics like any other song. Songs not in the catalog are kept with Spotify's title and artist. Without keys the public embed page is read (first 100 songs); add your own Spotify developer Client ID / Secret in the import sheet to read whole playlists through the official Web API.

## Build

The Xcode project is generated from `project.yml`:

```bash
brew install xcodegen
xcodegen generate
```

GitHub Actions (`.github/workflows/build.yml`) runs two jobs in parallel on every push to `main`:

| Job | Runner | Artifact |
| --- | --- | --- |
| iOS | `macos-latest` | **MusicApp-iOS** (zip with the unsigned `MusicApp.ipa`; sideload with AltStore or SideStore) |
| Android | `ubuntu-latest` | **MusicApp-Android** (zip with the signed `MusicApp.apk`; open it on the phone to install) |

The iOS bundle ID (`com.musicapp.player`) and the `Documents/Offline` layout are unchanged, so a new IPA installs over the old app and keeps every downloaded song.

### Android

```bash
cd android
./gradlew assembleRelease   # app/build/outputs/apk/release/app-release.apk
```

Needs JDK 17 and the Android SDK (API 35). The app uses NewPipeExtractor for on-device YouTube audio, Media3 ExoPlayer with a `MediaSessionService` for background playback and lock-screen controls, `android.media.audiofx.Equalizer` for the 7-band EQ, and stores downloads (`audio.m4a`, `cover.jpg`, `lyrics.lrc`) in `filesDir/Offline/<track>/`.

Every APK is signed with the same key, `android/keystore/musicapp-release.jks` (alias `musicapp`, password `musicapp-release`), so each new build installs over the previous one. That key is public in this repository: anyone can sign an APK that Android accepts as an update to this app. To use a private key instead, add the repository secrets `ANDROID_KEYSTORE_BASE64`, `ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEY_ALIAS` and `ANDROID_KEY_PASSWORD`; the workflow then signs with those. Switching keys means uninstalling the old APK once.

## Layout

| Folder | Contents |
| --- | --- |
| `MusicApp/App` | App entry point, app delegate, theme |
| `MusicApp/Audio` | Player engine, EQ, stream cache and remuxing |
| `MusicApp/Services` | Deezer, lrclib, iTunes artwork, stream resolver, image cache |
| `MusicApp/Library` | Offline download manager, local files, likes and playlists |
| `MusicApp/Views` | SwiftUI screens |
| `android` | Android app (Gradle project, package `com.musicapp.player`) |
| `brand` | Logo masters, icon sources and brand notes (`brand/README.md`) |

YouTube changes its player often. If playback stops working, bump the YouTubeKit version in `project.yml` (iOS) or the NewPipeExtractor version in `android/app/build.gradle.kts` (Android).
