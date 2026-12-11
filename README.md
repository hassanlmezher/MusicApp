<img src="brand/app-icon.svg" width="96" alt="MusicApp icon">

# MusicApp

Native SwiftUI music player for iOS 16+.

- **Search** songs, albums and artists (Deezer public catalog, iTunes high-res artwork).
- **Full-length playback**: each song is matched to a YouTube upload (title + artist + duration) and its best M4A audio stream is extracted on-device with [YouTubeKit](https://github.com/alexeichhorn/YouTubeKit).
- **Unlimited offline downloads**: background `URLSession`; audio `.m4a`, `cover.jpg` and `lyrics.lrc` are saved in `Documents/Offline/<track>/`, excluded from iCloud backup. Downloaded songs always play from disk, including in Airplane Mode.
- **Synced lyrics** from lrclib.net, Apple-Music-style auto-scroll, tap a line to seek.
- **7-band EQ** (`AVAudioEngine` + `AVAudioUnitEQ`) with Flat, Bass Boost, Pop, Rock and Vocal presets plus custom sliders.
- **Background audio**, lock screen and Control Center controls, AirPods controls.
- **Library**: liked songs, playlists, downloads, "Downloaded only" filter, queue editing.
- **Import from Spotify**: paste a public playlist link (Library → Import from Spotify). Every song is matched to the Deezer catalog (ISRC, then title + artist + duration), so imported songs play, download and show lyrics like any other song. Songs not in the catalog are kept with Spotify's title and artist. Without keys the public embed page is read (first 100 songs); add your own Spotify developer Client ID / Secret in the import sheet to read whole playlists through the official Web API.

## Build

The Xcode project is generated from `project.yml`:

```bash
brew install xcodegen
xcodegen generate
```

GitHub Actions (`.github/workflows/build-ipa.yml`) builds an unsigned `MusicApp.ipa` on every push to `main`.
Download it from the run's **Artifacts** section and sideload it with AltStore or SideStore.

## Layout

| Folder | Contents |
| --- | --- |
| `MusicApp/App` | App entry point, app delegate, theme |
| `MusicApp/Audio` | Player engine, EQ, stream cache and remuxing |
| `MusicApp/Services` | Deezer, lrclib, iTunes artwork, stream resolver, image cache |
| `MusicApp/Library` | Offline download manager, local files, likes and playlists |
| `MusicApp/Views` | SwiftUI screens |
| `brand` | Logo masters, icon sources and brand notes (`brand/README.md`) |

YouTube changes its player often. If playback stops working, bump the YouTubeKit version in `project.yml`.
