# Offbeat — Product, Design & Feature Specification

**App Name:** `Offbeat`  
**Platforms:** Mobile (Android) + Laptop/Desktop (Windows / Cross-platform)  
**Core Goal:** Ek lightweight, ad-free, aur 100% free music player jo Spotify se playlists aur library import kare, YouTube Music se audio-only stream kare, local storage me offline downloads save kare, aur Mobile + Laptop ko same account par sync rakhe.

---

## 1. Visual Design System (Modern Minimal — Finalized)

### Aesthetic Direction
- **Style:** Modern, airy, high-contrast minimal editorial UI (zero clutter, zero heavy blur/glassmorphism, 60fps smooth performance on low-end devices).
- **Signature Visual Motif:** Organic wavy/scalloped soundwave frame around album artwork with a circular radial progress seek ring and active seeker dot.

### Color Tokens
| Role | Hex | Usage |
|---|---|---|
| **Canvas Background** | `#F2F1EE` | Main app background (warm alabaster / light stone) |
| **Card Surface** | `#FFFFFF` | Track rows, import/storage/sync cards, mini-player |
| **Secondary Surface** | `#EAE8E2` / `#E7E5DF` | Sidebar, inactive filter pills, secondary buttons |
| **Primary Ink / Accent** | `#111111` | Primary CTAs, active pills, Play/Pause circle, bold titles |
| **Secondary Muted Ink** | `#7A7872` | Artist names, durations, hints, inactive nav items |
| **Hairline Border / Wave** | `#E3E1DA` / `#D5D2CA` | Card borders (`1px`), dividers, concentric background wave lines |

### Typography
- **UI & Headings:** Clean geometric sans-serif (`Inter` / `Plus Jakarta Sans` / system native) with light + bold contrast in display headings (e.g., **Elevate** Every Moment With **Music**).
- **Timestamps & Audio Specs:** Monospace (`Consolas` / `JetBrains Mono` / `tabular-nums`) for `01:23 | 03:40`, `128k OPUS`, `LOCAL FLAC`, and shortcuts (`Ctrl+K`).

### Screen Architecture

#### Mobile Layout (4 Core Screens)
1. **01 • Welcome & Account Sync:**
   - Concentric hairline wave background, floating wavy/circular artwork accents, `Continue & Sync Account` primary pill, `Connect Spotify Playlists` secondary pill, `Skip` option.
2. **02 • Home & Spotify Crate:**
   - Top header with `Offbeat` wordmark + `Laptop Synced` status pill.
   - Filter pills: `All`, `Offline`, `Spotify`, `Local`.
   - Horizontal **Spotify Crate** circular playlist cards + `Refresh` action.
   - Clean **Ready to Play** track cards (`Offline ✓` / `YT Stream`, duration).
   - Floating pill **Mini-Player** (cover, title, thin progress line, Play/Pause) above 3-tab bottom navigation (`Home`, `Search`, `Library`).
3. **03 • Current Track & Lyrics:**
   - Top `<` back circle, `Current Track` + `YT Music • Offline ✓` subtitle, `♡` favorite circle.
   - Centered `01:23 | 03:40` timer above the **wavy circular album art + radial seek ring**.
   - Centered Title & Artist, clean transport row (`Repeat`, `Prev`, solid `#111111` `Play/Pause`, `Next`, `Shuffle`).
   - Quick utility pills: `Switch Source`, `Queue`, `Saved ✓`.
   - Bottom **Inline Lyrics** preview (dimmed past lines + bold `#111111` active line + expand `⤢` button).
4. **04 • Import, Downloads & Sync (`Library & Sync`):**
   - Rounded search/link bar (`Search YT Music or paste Spotify link...`).
   - **Spotify Import** card (`Sync Playlists`, `Paste Link`).
   - **Offline Storage** card (`1.2 GB • 48 songs`, `Wi-Fi Only Downloads` toggle, live download progress bars).
   - **Cross-Device Sync** card (connected devices list + `Resume from Laptop` handoff action).

#### Laptop / Desktop Layout (3-Zone Clean Shell)
1. **Left Sidebar:** `Offbeat` wordmark, main nav (`Home`, `Search Ctrl+K`, `Offline Saved`, `Local Music`), `SPOTIFY PLAYLISTS` list, and bottom `Mobile Synced` status card.
2. **Center Workspace:** Unified Search / Spotify URL bar + `Import Spotify` CTA, Playlist Hero card (`Download All`, `Refresh Sync`, track count badge), and crisp track rows with `Offline ✓`, `Switch YT Source`, and `Local FLAC` badges.
3. **Right Now-Playing Panel:** Integrated `Current Track` view featuring the wavy circular seek ring, `128k OPUS` badge, transport controls, `Switch Source` / `Queue` / `Saved ✓` pills, and inline `LRCLIB` offline lyrics.

---

## 2. Finalized Feature List

### A. Audio Playback Engine (YouTube Music Based)
1. **Audio-Only Streaming:** Fetch sirf `Opus` / `M4A` audio streams (no video) for minimal RAM & data usage.
2. **Smart Spotify-to-YT Matching:** Track ka `Title + Artist + Duration` match karke official audio / "Topic" version select karna.
3. **Manual Source Switch (Rematch):** Agar galat version match ho toh 1-click me top YT Music results me se sahi audio choose karna (choice user account me save rahe).
4. **Full Player Controls & Queue:** Play/Pause, Next/Previous, Circular/Linear Seek, Shuffle, Repeat (`Off` / `All` / `One`), Up-Next Queue (reorder & remove).
5. **Next-Track Preloading:** Agle gaane ko background me pre-buffer karna for zero-delay track switching.
6. **Auto-Radio / Infinite Queue:** Playlist khatam hone par related songs auto-queue hona (toggleable).
7. **Background & System Controls:**
   - Mobile: Lock-screen media notification controls & background playback.
   - Laptop: System Tray minimize, global media keys, aur keyboard shortcuts (`Space`, `Ctrl+K`, arrows).
8. **SponsorBlock Auto-Skip:** Non-music intros, outros, aur silence auto-skip karna (free SponsorBlock API).
9. **Sleep Timer:** 15 / 30 / 60 min auto-stop timer.

### B. Spotify Import & Library Management
10. **Spotify Account Login (OAuth PKCE):** Saari Playlists, Liked Songs, aur Saved Albums import karna (zero backend secret needed).
11. **Public Playlist Link Import:** Bina Spotify login ke kisi bhi public playlist URL se tracks import karna.
12. **One-Tap Playlist Refresh:** Spotify par add ki gayi nayi songs app me sync/update karna.
13. **Custom Playlists & Favorites:** App ke andar apni playlists banana aur tracks Like/Unlike karna.
14. **Local Music Scanner:** Laptop/Mobile folders me maujood `.mp3`, `.m4a`, `.flac` files scan karke library me shamil karna.

### C. Offline Downloads & Local Storage
15. **Single Song & Full Playlist Download:** Ek click me single track ya poori playlist local storage me save karna.
16. **Download Queue Manager:** Background downloads with Pause / Resume / Retry support.
17. **Audio Quality Selector:** `Low (64kbps)`, `Medium (128kbps)`, `High (256kbps)` + Data Saver mode.
18. **Wi-Fi Only Download Toggle:** Mobile data bachane ke liye.
19. **Offline-First Playback:** Downloaded track hamesha local file se play ho (online stream na kare).
20. **Offline Mode Toggle:** Bina internet ke sirf downloaded & local tracks cleanly filter/show karna.
21. **Storage Manager:** Downloaded songs ki total space dekhna, custom download folder select karna (desktop par), aur individual/playlist downloads delete karna.

### D. Lyrics & Discovery
22. **Unified Search:** YouTube Music par Songs, Albums, Artists, aur Playlists fast search karna.
23. **Synced Lyrics (LRCLIB):** Real-time scrolling lyrics using the free LRCLIB API.
24. **Offline Lyrics Cache:** Track download ke saath `.lrc` lyrics local save hona taake offline bhi chalein.
25. **Clean Home Screen:** Recently Played, Quick Picks, aur Imported Spotify Playlists.

### E. Cross-Device Account & Sync (Mobile ↔ Laptop)
26. **Free Cloud Account (Email / Google Sign-In):** Supabase (or Firebase) free tier par lightweight auth & database.
27. **Auto Cloud Sync:**
    - Imported & custom playlists
    - Liked / Favorite songs
    - Listening history & Recently Played
    - Rematched YT source preferences
    - App settings & pinned-for-offline playlist flags
28. **Cross-Device Handoff ("Resume from Laptop/Mobile"):** Ek device par pause kiya track doosre device par same timestamp se resume karne ka option.
29. **JSON / M3U Backup & Export:** Local file export/import taake data lock-in na ho.

### F. Performance & Anti-Bloat Rules
- **No Video Player:** Sirf audio streams (no heavy video decoding).
- **No Heavy Blur / Glassmorphism:** Solid flat surfaces + `1px` crisp borders for maximum FPS and battery efficiency.
- **100% Free Client-Side Architecture:** Audio extraction/streaming aur downloads directly user ke device par hon (no paid media servers).

---

## 3. Recommended Implementation Phases
- **Phase 1 (Core MVP):** Search + YT Music Audio Player + Queue + Spotify Link/OAuth Import + Offline Downloads + Storage Manager.
- **Phase 2 (Sync & Smart):** Cloud Account + Mobile↔Laptop Sync + Handoff + Switch Source (Rematch) + Synced Lyrics (LRCLIB) + Local Files Scanner.
- **Phase 3 (Polish):** SponsorBlock + Auto-Radio + System Tray + Keyboard Shortcuts + JSON/M3U Backup.
