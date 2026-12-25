<div align="center">

<img src="./assets/brand/offbeat_logo.png" width="112" height="112" alt="offBeat Logo" />

# offBeat

### A fast, lightweight, ad-free cross-platform music player for Android, Windows & Web.

Import your Spotify library, stream audio-only YouTube Music, download tracks for offline listening, enjoy real-time synced lyrics, and seamlessly hand off playback between your phone and laptop using your own free-tier Supabase project.

<br/>

![Platforms](https://img.shields.io/badge/Platforms-Android%20%7C%20Windows%20%7C%20Web-14B8A6?style=for-the-badge)
![Flutter](https://img.shields.io/badge/Flutter-Stable-02569B?style=for-the-badge&logo=flutter&logoColor=white)
![Dart](https://img.shields.io/badge/Dart-%5E3.14.2-0175C2?style=for-the-badge&logo=dart&logoColor=white)
![Supabase](https://img.shields.io/badge/Cloud%20Sync-Supabase%20Free-3ECF8E?style=for-the-badge&logo=supabase&logoColor=white)
![Tests](https://img.shields.io/badge/Tests-48%20Passing-22C55E?style=for-the-badge)

<br/>

[**Download Latest Release**](https://github.com/RaiFarhan0/offBeat/releases/latest) · [**Features**](#features) · [**Cloud Sync Guide**](#cross-device-cloud-sync-supabase) · [**Architecture**](#architecture) · [**Build From Source**](#build-from-source) · [**FAQ**](#troubleshooting--faq)

</div>

---

## Preview

### Windows Desktop (Dark System Theme)

<p align="center">
  <img src="./docs/screenshots/desktop-home.png" alt="offBeat Windows Desktop Home" width="100%" />
</p>

<p align="center">
  <sub><em>3-zone Material 3 Expressive shell with dynamic album-art theming, live Android playback handoff banner, Speed Dial, curated mixes, integrated Now Playing deck, and clean inline lyrics.</em></sub>
</p>

| Search & Import | Library |
| :---: | :---: |
| <img src="./docs/screenshots/desktop-search.png" alt="Desktop Search & Import" width="100%" /> | <img src="./docs/screenshots/desktop-library.png" alt="Desktop Library" width="100%" /> |
| **Settings & Cloud Sync** | **offBeat Wrapped Stats** |
| <img src="./docs/screenshots/desktop-settings.png" alt="Desktop Settings & Sync" width="100%" /> | <img src="./docs/screenshots/desktop-stats.png" alt="Desktop Listening Stats" width="100%" /> |

### Android Mobile (Light System Theme)

| Home | Now Playing | Synced Lyrics | Search & Import |
| :---: | :---: | :---: | :---: |
| <img src="./docs/screenshots/mobile-home.png" alt="Mobile Home" width="210" /> | <img src="./docs/screenshots/mobile-now-playing.png" alt="Mobile Now Playing" width="210" /> | <img src="./docs/screenshots/mobile-lyrics.png" alt="Mobile Synced Lyrics" width="210" /> | <img src="./docs/screenshots/mobile-search.png" alt="Mobile Search" width="210" /> |

| Library | Sync & Storage | Playback & DSP | Appearance & Integrations |
| :---: | :---: | :---: | :---: |
| <img src="./docs/screenshots/mobile-library.png" alt="Mobile Library" width="210" /> | <img src="./docs/screenshots/mobile-settings-sync.png" alt="Mobile Settings Sync" width="210" /> | <img src="./docs/screenshots/mobile-settings-audio.png" alt="Mobile Audio Settings" width="210" /> | <img src="./docs/screenshots/mobile-settings-appearance.png" alt="Mobile Appearance Settings" width="210" /> |

---

## Download

Prebuilt binaries are automatically compiled and attached to [**GitHub Releases**](https://github.com/RaiFarhan0/offBeat/releases/latest) on every version tag (`v*`):

| Platform | Asset | Requirements | Installation |
| :--- | :--- | :--- | :--- |
| **Android** | `Offbeat-Android-v*.apk` | Android 6.0+ (API 23+) | Download the APK, allow *Install unknown apps* if prompted, and install. |
| **Windows** | `Offbeat-Windows-v*.zip` | Windows 10 / 11 (x64) | Extract the ZIP archive anywhere and launch `offbeat.exe`. |

> **Updating from a previous Android build:** Install the new APK directly over the existing app (or run `adb install -r Offbeat-Android-v*.apk`). Do **not** uninstall first if you want to preserve offline downloads, playlists, and local settings.

---

## Why offBeat?

Most desktop and mobile music clients either lock features behind subscriptions, bloat RAM with embedded video players, or force you to trust third-party servers with your account data. **offBeat** takes a client-side, privacy-first approach:

- **100% Client-Side Audio:** Streams audio-only `Opus` / `M4A` directly on your device—no paid proxy servers, no ads, and no video decoding overhead.
- **Zero Lock-In:** Your library lives locally in structured JSON, supports full **Export / Restore JSON backups**, **M3U import**, and optional **Bring-Your-Own-Supabase** cloud sync.
- **Native System Integration:** Feels at home on both Android (background audio service, lock-screen controls, home screen widgets, adaptive/monochrome icons) and Windows (3-zone desktop layout, keyboard shortcuts, Discord Rich Presence).
- **Adaptive Design:** Respects your device's **System Light / Dark theme** out of the box and smoothly extracts dynamic Material 3 accent palettes from the currently playing cover art.

---

## Features

### Audio Engine & DSP
- **Audio-Only Streaming:** Fetches clean `Opus` / `M4A` audio streams via YouTube Music (`youtube_explode_dart`) with smart stream probing and fallback clients.
- **Smart Spotify → YouTube Matching:** Matches tracks by title, artist, and duration to prefer official audio / topic uploads.
- **Manual Source Switch (Rematch):** Pick a better audio source from live YouTube Music results in one click; your override is saved locally and synced across devices.
- **Quality Tiers:** Choose between **Low**, **Medium**, and **High** audio quality profiles plus Data Saver behavior.
- **Built-in DSP Controls:** Variable playback speed, loudness normalization, equalizer presets, crossfade, and **Slowed + Reverb** mode.
- **SponsorBlock Auto-Skip:** Automatically skips non-music intros, outros, and silences using the free SponsorBlock API.
- **Queue & Discovery Continuity:** Full Up-Next queue reordering/removal, next-track preloading, **Shuffle**, **Repeat** (`Off` / `All` / `One`), **Auto-Radio / infinite queue**, and **Sleep Timer** (`End of Track` or timed).

### Spotify & Multi-Platform Import
- **Spotify Account Sync:** Sign in once (native Android WebView login or session cookie fallback) to automatically sync **public & private playlists**, **Liked Songs**, **saved albums**, **followed artists**, and **playlist folders**.
- **Public URL Import:** Paste any public **Spotify** or **YouTube / YouTube Music** playlist URL to import tracks without logging in.
- **Local Audio Scanner:** Scan device folders for `.mp3`, `.m4a`, `.flac`, and `.opus` files directly into your library.
- **Smart Playlists:** Build dynamic, rule-based smart playlists inside the app.
- **M3U & JSON Backup:** Export your library JSON to clipboard/file and restore seamlessly on any device.

### Offline-First Playback & Storage
- **Single-Track & Full-Playlist Downloads:** Queue background downloads with live progress tracking, retry, and pause/resume controls.
- **Offline-First Resolution:** Downloaded tracks always play straight from local storage without hitting the network.
- **Wi-Fi Only Toggle & Offline Mode:** Protect mobile data and cleanly filter to offline/local collections when traveling.
- **Built-In Storage Manager:** Inspect total disk usage, export offline songs to `Music/Offbeat`, and remove individual or playlist downloads.

### Lyrics, Discovery & Personalization
- **Real-Time Synced Lyrics (LRCLIB):** Scrolling time-synced lyrics with manual timing offset adjustment and local `.lrc` offline caching.
- **Devanagari Transliteration:** Built-in Hindi/Devanagari-to-Roman script transliteration support for easier sing-along reading.
- **Discovery Views:** Home Speed Dial, Music Category Chips, Recommended Mixes, Artist Profiles, Album Detail screens, and **offBeat Wrapped** listening stats.
- **Share Cards:** Generate clean, shareable track/lyric cards directly from any song.
- **Last.fm Scrobbling:** Optional Now Playing updates and track scrobbling.

### Native Platform Experience
- **Appearance (System / Light / Dark):** Defaults to `ThemeMode.system` and updates in real time when your phone or laptop switches brightness modes (`didChangePlatformBrightness`). Manual `Light` and `Dark` overrides are available in **Settings → Appearance**.
- **Dynamic Cover Accent Theme:** Extracts harmonious Material 3 ColorScheme seeds from album artwork (light and dark safe).
- **Refined Vinyl & Tonearm Identity:** Unified across Android legacy/adaptive/monochrome icons, Windows executable & title bar, Web PWA icons/favicon, Android Home Widget glyph, and in-app brand lockups.
- **Android Home Screen Widgets:** Responsive `2×2`, `4×1`, and `4×2` widgets synced to the active track, playback state, and dynamic theme (`home_widget`).
- **Windows Desktop Ergonomics:** 3-zone layout (Sidebar, Main Workspace, Right Now Playing Deck), `Ctrl+K` search shortcut, `Space` play/pause (safely disabled inside text fields), and **Discord Rich Presence**.

---

## Cross-Device Cloud Sync (Supabase)

**offBeat** includes an optional, zero-cost **Mobile ↔ Laptop** cloud sync powered by your own **Supabase Free Tier** project. No shared backend is required and **zero API keys are hardcoded** in the codebase.

### What Gets Synced
| Data | Column in `offbeat_sync_profiles` | Notes |
| :--- | :--- | :--- |
| Playlists | `playlists_json` (`text`) | Serialized `OffbeatPlaylist` array |
| Liked Tracks | `liked_ids` (`text[]`) | Additive merge across devices |
| Source Rematches | `rematched_sources` (`jsonb`) | Track ID → YouTube `videoId` overrides |
| Playback Handoff | `handoff_track_id`, `handoff_track_title`, `handoff_position_seconds`, `handoff_device_name` | Shows a one-tap **Resume** banner on other devices |
| Conflict Timestamp | `updated_at` (`timestamptz`) | UTC timestamp used to protect newer playback |

> Audio binaries, offline files, local folder tracks, play stats, EQ/theme preferences, and Spotify session cookies stay strictly local to each device.

### Architecture & Timestamp-Safe Handoff

```mermaid
flowchart LR
  subgraph Mobile["Android Device"]
    MP["AudioPlayerViewModel"]
    ML["LibraryViewModel"]
  end

  subgraph Cloud["Supabase (Your Free Project)"]
    AUTH["Supabase Auth (Email/Password)"]
    DB["offbeat_sync_profiles (RLS: auth.uid = user_id)"]
  end

  subgraph Desktop["Windows Desktop"]
    DL["LibraryViewModel"]
    DH["Home Handoff Banner"]
  end

  MP -- "Pause / Background (throttled)" --> DB
  ML -- "Startup / Resume Pull" --> DB
  DB -- "Timestamp-Safe Pull First" --> DL
  DL -- "Resume at Exact Second" --> DH
  AUTH --- DB
```

### Automatic Sync Triggers
| Event | Action | Safeguards |
| :--- | :--- | :--- |
| App Startup | `pullCloudSnapshot(silent: true)` | Skips if offline, unauthenticated, or in flight |
| App Resume | `pullCloudSnapshot(silent: true)` | Keeps UI non-blocking |
| Playback Pause | `pushHandoffInBackground()` | Throttled: skips if same track, `< 2s` delta, and `< 5s` since last send |
| App Background / Close | `pushHandoffInBackground()` | Only pushes if `currentTrack != null && lastLocalPlaybackAt != null` |
| Manual **Sync Now** | `syncWithCloud()` | **Pulls remote first**, runs `shouldUseLocalHandoff()`, then upserts winner |

### Setup Instructions (2 Minutes)
1. Create a free project at [supabase.com](https://supabase.com).
2. Open **SQL Editor** and execute [`supabase/schema.sql`](./supabase/schema.sql):
   - Creates `public.offbeat_sync_profiles`.
   - Enables **Row Level Security (RLS)** so each authenticated user can only access their own row (`auth.uid() = user_id`).
3. In **offBeat**, navigate to **Settings → Account & Sync → Setup Free Cloud Sync**.
4. Enter your **Project URL**, **Publishable / Anon Key**, **Email**, and **Password**, then press **Connect & Sync**.
5. Repeat on your second device with the same credentials. When you pause a track on Android and open Windows, a **Resume** banner appears at the top of the Home screen.

---

## Tech Stack

| Category | Package / Technology | Version |
| :--- | :--- | :--- |
| Framework | Flutter (Material 3) / Dart | SDK `^3.14.2` |
| Audio Playback | `just_audio` / `just_audio_windows` / `audio_session` | `^0.10.6` / `^0.2.4` / `^0.2.4` |
| Background Media | `audio_service` | `^0.18.19` |
| Stream Extraction | `youtube_explode_dart` | `^3.1.0` |
| Cloud Sync & Auth | `supabase_flutter` | `^2.18.3` |
| Home Widgets | `home_widget` | `^0.10.0` |
| Persistence | `shared_preferences` / `path_provider` | `^2.5.6` / `^2.1.6` |
| Networking & Utils | `http` / `crypto` / `file_picker` / `url_launcher` | `^1.6.0` / `^3.0.8` / `8.3.7` / `^6.3.3` |
| External Free APIs | LRCLIB (Lyrics), SponsorBlock, Last.fm (Optional) | REST / JSON |

---

## Project Structure

```text
.
├── .github/workflows/
│   ├── ci.yml                         # Static analysis & automated test suite on push/PR
│   └── release.yml                    # Builds & publishes Android APK + Windows ZIP on v* tags
├── assets/brand/
│   └── offbeat_logo.png               # Refined 256×256 in-app vinyl logo
├── docs/screenshots/
│   ├── desktop-*.png                  # Windows Desktop UI gallery (5 screens)
│   └── mobile-*.png                   # Android Mobile UI gallery (8 screens)
├── lib/
│   ├── main.dart                      # App bootstrap, ThemeMode.system & lifecycle sync hooks
│   ├── domain/models/                 # Track, Playlist, SmartPlaylist, LyricLine, SyncDeviceState
│   ├── data/services/
│   │   ├── cloud_sync_service.dart    # Supabase auth, snapshot push/pull & handoff updates
│   │   ├── youtube_music_service.dart # Audio-only extraction, search & stream probing
│   │   ├── spotify_import_service.dart
│   │   ├── spotify_web_session_client.dart
│   │   ├── spotify_loopback_server*.dart
│   │   ├── multi_platform_import_service.dart
│   │   ├── lyrics_service.dart        # LRCLIB synced lyrics + offline caching
│   │   ├── devanagari_transliterator.dart
│   │   ├── sponsorblock_service.dart
│   │   ├── lastfm_service.dart
│   │   ├── discord_rpc_service*.dart
│   │   ├── home_widget_bridge.dart
│   │   ├── offbeat_audio_handler.dart
│   │   ├── local_storage_service.dart
│   │   ├── platform_file_helper*.dart
│   │   ├── share_card_helper.dart
│   │   └── web_cors_client.dart
│   └── ui/
│       ├── core/                      # Material 3 color palettes, spacing tokens & motion
│       ├── features/                  # Home, Search, Now Playing, Library, Discovery, Stats, Settings, Shell, Onboarding
│       └── view_models/               # LibraryViewModel & AudioPlayerViewModel
├── android/                           # Launcher/adaptive/monochrome icons, widgets, Spotify login activity
├── windows/                           # Windows runner, multi-size app_icon.ico & native CMake config
├── web/                               # PWA manifest, favicon & web icons
├── supabase/
│   └── schema.sql                     # offbeat_sync_profiles DDL + RLS policy
├── test/
│   ├── services_test.dart             # Service, parser, YT probe & handoff merge unit tests
│   └── widget_test.dart               # Responsive layout, navigation, shortcut & theme widget tests
├── tool/
│   └── offbeat_laptop_server.py       # Local static + CORS proxy server for Flutter Web
└── pubspec.yaml
```

---

## Build From Source

### Prerequisites
- [Flutter SDK](https://docs.flutter.dev/get-started/install) (stable channel, Dart `^3.14.2`)
- **Android:** Android Studio / Android SDK (API 23+ target, Java 17)
- **Windows:** Visual Studio 2022 with the **Desktop development with C++** workload

### Quick Start

```bash
# Clone the repository
git clone https://github.com/RaiFarhan0/offBeat.git
cd offBeat

# Install packages
flutter pub get

# Static analysis & automated tests
flutter analyze --no-fatal-infos
flutter test

# Run in debug mode
flutter run -d android
flutter run -d windows
```

### Build Release Binaries

```bash
# Android Release APK
flutter build apk --release
# Output: build/app/outputs/flutter-apk/app-release.apk

# Windows Desktop Release
flutter build windows --release
# Output: build/windows/x64/runner/Release/
```

### Run Web Locally (with CORS Proxy)

Browsers block direct requests to YouTube/audio stream endpoints without CORS headers. offBeat ships with a tiny standard-library Python reverse proxy at [`tool/offbeat_laptop_server.py`](./tool/offbeat_laptop_server.py) that serves `build/web` and proxies `/proxy?url=...` with full `Range` header support:

```bash
flutter build web
python tool/offbeat_laptop_server.py 8094
# Open http://localhost:8094
```

---

## CI/CD & Publishing Releases

Two GitHub Actions workflows ship preconfigured:

1. **Continuous Integration ([`ci.yml`](./.github/workflows/ci.yml))**
   - Runs `flutter pub get`, `flutter analyze --no-fatal-infos`, and `flutter test` on every push and pull request targeting `main` / `master`.
2. **Automated Releases ([`release.yml`](./.github/workflows/release.yml))**
   - Triggered automatically by pushing a version tag matching `v*` (or manually via **Actions → Run workflow**):

```bash
git tag v1.0.0
git push origin v1.0.0
```

GitHub Actions builds `Offbeat-Android-v1.0.0.apk` (`ubuntu-latest`) and `Offbeat-Windows-v1.0.0.zip` (`windows-latest`), generates release notes, and attaches both assets to the new GitHub Release.

---

## Keyboard Shortcuts (Desktop)

| Shortcut | Action |
| :--- | :--- |
| `Ctrl + K` | Focus Search |
| `Space` | Play / Pause *(automatically ignored while typing inside text fields)* |

---

## Troubleshooting & FAQ

- **Can I use offBeat without Supabase or Spotify?**  
  Yes. offBeat works 100% locally out of the box—search/stream via YouTube Music, download offline tracks, scan local folders, and back up via JSON export without creating any account.
- **How do I update my Android device without losing offline downloads?**  
  Install the new APK directly on top of the existing installation (`adb install -r app-release.apk`). Never uninstall first.
- **Why does the app look light or dark automatically?**  
  Appearance defaults to **System**, following your OS light/dark theme in real time. Switch manually under **Settings → Appearance → System / Light / Dark**.
- **Supabase returns an RLS / missing table error during sync:**  
  Confirm you executed [`supabase/schema.sql`](./supabase/schema.sql) inside your Supabase project's **SQL Editor** and used the project's **Publishable / Anon Key** (never the Service Role key).
- **Spotify session expired / private playlists stopped syncing:**  
  Go to **Settings → Spotify Account Sync → Reconnect Spotify** to refresh your session.
- **Android `home_widget` Kotlin Gradle Plugin warning during release build:**  
  This is a harmless upstream informational warning from `home_widget` on newer Flutter releases; builds succeed normally.

---

## Known Limitations & Roadmap

Current known areas open for future contributions:
- Real-time Supabase WebSocket sync (currently event-driven on startup, resume, pause, background, and manual sync).
- Tombstone-based deletes for unliked tracks & removed playlists across devices.
- Dedicated multi-device registry table and an exposed **Sign Out** button inside the Cross-Device Sync Settings card.
- Direct one-tap **Sync Now** trigger without reopening the configuration dialog.
- Custom release signing configuration for Android (`key.properties` is already gitignored).

---

## Credits & Acknowledgements

- Synced lyrics provided by [LRCLIB](https://lrclib.net/).
- Non-music segment skipping powered by [SponsorBlock](https://sponsor.ajay.app/).
- Built with [Flutter](https://flutter.dev/), [Supabase](https://supabase.com/), and the open-source Dart ecosystem.

## Disclaimer

offBeat is an independent, client-side music player with no bundled media server or hosted copyrighted content. Users are responsible for complying with the terms of service and copyright laws applicable to any third-party services or media they connect.
