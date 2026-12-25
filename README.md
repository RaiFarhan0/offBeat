<div align="center">

# offbeat

**Lightweight, ad-free, cross-platform music player for Android & Windows.**  
Import Spotify playlists, stream audio-only YouTube Music, download tracks for offline playback, and sync your library & playback handoff across devices using free-tier Supabase.

![Platform](https://img.shields.io/badge/Platform-Android%20%7C%20Windows%20%7C%20Web-14B8A6?style=for-the-badge)
![Flutter](https://img.shields.io/badge/Flutter-3.x-02569B?style=for-the-badge&logo=flutter&logoColor=white)
![Supabase](https://img.shields.io/badge/Sync-Supabase%20Free-3ECF8E?style=for-the-badge&logo=supabase&logoColor=white)
![License](https://img.shields.io/badge/Audio-Ad--Free%20Opus%2FM4A-5EEAD4?style=for-the-badge)

[**Download Latest Release**](https://github.com/YOUR_USERNAME/YOUR_REPO/releases/latest) • [**Preview Video**](./docs/preview.mp4) • [**Cloud Sync Setup**](#cross-device-cloud-sync-supabase) • [**Build From Source**](#run-from-source)

<br/>

[![Offbeat Preview](./docs/preview.jpg)](./docs/preview.mp4)

<sub>*Click the preview image above to watch the 20-second demo video (`docs/preview.mp4`).*</sub>

</div>

---

## Download

Grab the latest prebuilt installers directly from [**GitHub Releases**](https://github.com/YOUR_USERNAME/YOUR_REPO/releases/latest):

| Platform | File | Notes |
| --- | --- | --- |
| **Android** | `Offbeat-Android-v*.apk` | Min Android 6.0 (API 23). Enable *Install unknown apps* if sideloading. |
| **Windows** | `Offbeat-Windows-v*.zip` | Extract the ZIP and run `offbeat.exe`. |

> **First-time setup tip:** Replace `YOUR_USERNAME/YOUR_REPO` in this README once your GitHub repository is created. Every `v*` tag push automatically builds and attaches both the Android APK and Windows ZIP via [`.github/workflows/release.yml`](./.github/workflows/release.yml).

---

## Key Features

### Audio & Playback
- **Audio-only streaming** via YouTube Music (`Opus` / `M4A`) for low data and RAM usage.
- **Smart Spotify → YT matching** with **1-tap Switch Source (rematch)** saved to your account.
- **Quality tiers** (`Low`, `Medium`, `High`), **crossfade**, **playback speed**, **normalization**, **EQ presets**, and **Slowed + Reverb** mode.
- **SponsorBlock auto-skip** for non-music intros, outros, and silences.
- **Queue management**, **Auto-Radio / infinite queue**, **Sleep Timer**, and background media controls (`audio_service`).
- **Desktop extras:** Discord Rich Presence, keyboard shortcuts, and custom Windows chrome.
- **Android extras:** Home screen playback widget (`home_widget`) with theme syncing.

### Spotify & Multi-Platform Import
- **Spotify Account Sync:** Sign in once (native WebView login or session cookie) to sync **public & private playlists**, **Liked Songs**, **saved albums**, **followed artists**, and **folders** automatically.
- **OAuth PKCE / Public URL import:** Import Spotify playlists by link, or pull public **YouTube / YT Music** playlists and **M3U** files.
- **Custom & Smart Playlists:** Create rule-based smart playlists and organize your library locally.

### Offline-First & Local Music
- **Single-track & full-playlist downloads** with live queue progress, retry, and pause/resume state.
- **Wi-Fi Only** downloads, **Offline Mode** toggle, and built-in **Storage Manager**.
- **Local file scanner** for `.mp3`, `.m4a`, `.flac`, and `.opus` audio folders.
- **JSON Backup & Restore** (export/copy to clipboard and restore anytime).

### Lyrics, Discovery & Design
- **Real-time synced lyrics (LRCLIB)** with offset adjustment and offline caching, plus **Devanagari transliteration** support.
- **Material 3 Expressive UI** with dark/light modes and **dynamic accent colors** extracted from album art.
- **Listening Stats**, **Share Cards**, **Artist Profiles**, **Album Details**, and **Last.fm scrobbling**.

---

## Cross-Device Cloud Sync (Supabase)

Offbeat includes an optional, free-tier **Mobile ↔ Laptop** sync powered by your own Supabase project:

- **Synced data:** Playlists (`playlists_json`), liked track IDs (`liked_ids`), rematched YouTube sources (`rematched_sources`), and **playback handoff** (track ID, title, position in seconds, device name, UTC timestamp).
- **Timestamp-safe handoff:** `syncWithCloud()` always pulls remote state first so an idle device never overwrites newer playback from another device.
- **Automatic triggers:** Pulls on startup and app resume; pushes playback handoff in the background on pause or app background/close (throttled to avoid spamming requests).
- **Privacy by design:** No hardcoded API keys or shared backend. Each user plugs in their own Supabase URL & anon/publishable key with Row Level Security (`auth.uid() = user_id`).

### Quick Supabase Setup
1. Create a free project at [supabase.com](https://supabase.com).
2. Open the **SQL Editor** and run [`supabase/schema.sql`](./supabase/schema.sql).
3. In Offbeat, go to **Settings → Cross-Device Sync → Setup Free Cloud Sync**.
4. Enter your **Project URL**, **Publishable / Anon Key**, **Email**, and **Password**, then press **Connect & Sync**.

> When you pause a track on Android and open Offbeat on Windows, a **Resume** handoff banner appears at the top of the Home screen.

---

## Project Structure

```text
.
├── .github/workflows/
│   ├── ci.yml                # Static analysis & unit/widget tests
│   └── release.yml           # Builds & publishes Android APK + Windows ZIP on v* tags
├── docs/
│   ├── preview.mp4           # 20s product preview video
│   └── preview.jpg           # Video poster frame
├── lib/
│   ├── main.dart             # App entry point & lifecycle sync hooks
│   ├── domain/models/        # Track, Playlist, SmartPlaylist, LyricLine, SyncDeviceState
│   ├── data/services/        # CloudSync, Spotify, YT Music, Lyrics, SponsorBlock, Storage, RPC
│   └── ui/
│       ├── core/             # Material 3 theme tokens & motion widgets
│       ├── features/         # Home, Search, Player, Library, Discovery, Stats, Settings, Shell
│       └── view_models/      # LibraryViewModel & AudioPlayerViewModel
├── supabase/
│   └── schema.sql            # offbeat_sync_profiles table + RLS policy
├── test/
│   ├── services_test.dart    # Service & cloud handoff merge unit tests
│   └── widget_test.dart      # UI widget tests
├── tool/
│   └── offbeat_laptop_server.py  # Local static + CORS proxy server for Flutter Web
└── pubspec.yaml
```

---

## Run From Source

### Prerequisites
- [Flutter SDK](https://docs.flutter.dev/get-started/install) (stable channel, Dart `^3.14.2`)
- Android Studio / SDK (for Android builds) or Visual Studio with **Desktop development with C++** (for Windows builds)

### Commands

```bash
# 1. Install dependencies
flutter pub get

# 2. Run static analysis & tests
flutter analyze --no-fatal-infos
flutter test

# 3. Run the app
flutter run -d android     # Android device/emulator
flutter run -d windows     # Windows desktop
```

### Build Release Binaries Locally

```bash
# Android APK
flutter build apk --release
# Output: build/app/outputs/flutter-apk/app-release.apk

# Windows Desktop
flutter build windows --release
# Output: build/windows/x64/runner/Release/
```

### Run Web Locally (with CORS Proxy)

```bash
flutter build web
python tool/offbeat_laptop_server.py 8094
# Open http://localhost:8094
```

---

## Publishing a New Release on GitHub

Push a version tag to trigger [`.github/workflows/release.yml`](./.github/workflows/release.yml):

```bash
git tag v1.0.0
git push origin v1.0.0
```

GitHub Actions will automatically:
1. Build `Offbeat-Android-v1.0.0.apk` on `ubuntu-latest`.
2. Build and zip `Offbeat-Windows-v1.0.0.zip` on `windows-latest`.
3. Create a GitHub Release with auto-generated release notes and attach both downloadable files.

---

## Credits & Attribution

- Preview video background music: *"Happy Beats / Business Moves Vol. 1"* by **Sascha Ende** ([ende.app](https://ende.app/en)), licensed under [CC BY 4.0](https://ende.app/en/standard-license).
- Synced lyrics powered by [LRCLIB](https://lrclib.net/).
- Non-music segment skipping powered by [SponsorBlock](https://sponsor.ajay.app/).

## Disclaimer

Offbeat is a personal/open-source client-side player with no bundled media server or copyrighted audio. Users are responsible for complying with the terms of service of any third-party platforms they connect.
