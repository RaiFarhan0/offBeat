import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:offbeat/data/services/cloud_sync_service.dart';
import 'package:offbeat/data/services/local_storage_service.dart';
import 'package:offbeat/data/services/lyrics_service.dart';
import 'package:offbeat/data/services/sponsorblock_service.dart';
import 'package:offbeat/data/services/spotify_import_service.dart';
import 'package:offbeat/data/services/youtube_music_service.dart';
import 'package:offbeat/domain/models/playlist.dart';
import 'package:offbeat/domain/models/track.dart';
import 'package:offbeat/main.dart';
import 'package:offbeat/ui/core/offbeat_theme.dart';
import 'package:offbeat/ui/features/player/now_playing_screen.dart';
import 'package:offbeat/ui/features/search/search_screen.dart';
import 'package:offbeat/ui/features/shell/app_shell.dart';
import 'package:offbeat/ui/view_models/audio_player_viewmodel.dart';
import 'package:offbeat/ui/view_models/library_viewmodel.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('Offbeat navigates Home (Recommended/Artists), Search, Library (Playlists), and Settings', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(const OffbeatApp());
    await tester.pumpAndSettle();

    expect(find.text('offBeat'), findsOneWidget);
    await tester.tap(find.text('Skip'));
    await tester.pumpAndSettle();

    // Fresh install starts clean with no pre-populated starter playlist
    expect(find.text('Late Night Essentials'), findsNothing);
    expect(find.text('RECOMMENDED FOR YOU'), findsOneWidget);

    // Search tab
    await tester.tap(find.text('Search'));
    await tester.pumpAndSettle();
    expect(find.text('Search & Import'), findsOneWidget);
    expect(find.text('YouTube Music'), findsOneWidget);

    // Library tab: Playlists, Folders, Albums, Artists
    await tester.tap(find.text('Library'));
    await tester.pumpAndSettle();
    expect(find.text('Liked Songs'), findsOneWidget);
    expect(find.text('Offline Downloads'), findsOneWidget);
    expect(find.text('Folders (0)'), findsOneWidget);
    expect(find.text('Albums (0)'), findsOneWidget);
    expect(find.text('Artists (0)'), findsOneWidget);
    expect(find.text('Cross-Device Sync'), findsNothing);

    // Settings tab: Sync, Storage & Discord RPC
    await tester.tap(find.text('Settings'));
    await tester.pumpAndSettle();
    expect(find.text('Settings & Sync'), findsOneWidget);
    expect(find.text('Cross-Device Sync'), findsOneWidget);
    expect(find.text('offBeat Wrapped Stats'), findsNothing);
    expect(find.text('ACCOUNT & SYNC'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Offline Storage & Quality'),
      250,
      scrollable: find.byType(Scrollable).last,
    );
    expect(find.text('Offline Storage & Quality'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Discord Rich Presence'),
      300,
      scrollable: find.byType(Scrollable).last,
    );
    expect(find.text('Discord Rich Presence'), findsOneWidget);
  });

  testWidgets('Offbeat desktop layout shows 3-zone shell at 1280px width', (tester) async {
    SharedPreferences.setMockInitialValues({'offbeat_onboarding_done': true});
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    await tester.pumpWidget(const OffbeatApp());
    await tester.pumpAndSettle();

    expect(find.text('PLAYLISTS'), findsOneWidget);
    expect(find.text('Wrapped Stats'), findsOneWidget);
    expect(find.text('No Track Playing'), findsOneWidget);
  });

  testWidgets('SearchScreen displays debounced autocomplete suggestions while typing', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final mockClient = MockClient((request) async {
      if (request.url.host == 'music.youtube.com') {
        return http.Response(
          jsonEncode({
            'contents': [
              {
                'searchSuggestionsSectionRenderer': {
                  'contents': [
                    {
                      'searchSuggestionRenderer': {
                        'suggestion': {
                          'runs': [
                            {'text': 'downers at dusk'},
                          ],
                        },
                      },
                    },
                    {
                      'searchSuggestionRenderer': {
                        'suggestion': {
                          'runs': [
                            {'text': 'downers at dusk talha anjum'},
                          ],
                        },
                      },
                    },
                  ],
                },
              },
            ],
          }),
          200,
        );
      }
      return http.Response('{}', 404);
    });

    final storage = LocalStorageService();
    final yt = YouTubeMusicService(client: mockClient);
    final lyrics = LyricsService();
    final lib = LibraryViewModel(
      storage: storage,
      spotify: SpotifyImportService(),
      youtube: yt,
      lyrics: lyrics,
      cloudSync: CloudSyncService(),
    );
    await lib.initialize();
    final player = AudioPlayerViewModel(
      library: lib,
      youtube: yt,
      lyricsService: lyrics,
      sponsorBlock: SponsorBlockService(),
    );
    addTearDown(() {
      player.dispose();
      lib.dispose();
      yt.dispose();
    });

    await tester.pumpWidget(
      MaterialApp(
        theme: OffbeatTheme.buildTheme(isDark: false),
        home: Scaffold(
          body: SearchScreen(
            library: lib,
            player: player,
            youtube: yt,
            onOpenNowPlaying: () {},
          ),
        ),
      ),
    );

    await tester.enterText(find.byType(TextField), 'downers');
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();

    expect(find.text('downers at dusk'), findsOneWidget);
    expect(find.text('downers at dusk talha anjum'), findsOneWidget);
  });

  testWidgets('NowPlaying returns to playlist in one back press without duplicate routes', (tester) async {
    SharedPreferences.setMockInitialValues({'offbeat_onboarding_done': true});
    tester.view.physicalSize = const Size(420, 880);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final mockClient = MockClient((_) async => http.Response('{}', 404));
    final storage = LocalStorageService();
    await storage.savePlaylists([
      OffbeatPlaylist(
        id: 'test_playlist',
        name: 'Late Night Essentials',
        origin: PlaylistOrigin.custom,
        lastSyncedAt: DateTime(2026),
        tracks: const [
          Track(
            id: 'test_track_1',
            title: 'Midnight City',
            artist: 'M83',
            album: "Hurry Up, We're Dreaming",
            durationSeconds: 243,
            sourceType: TrackSourceType.ytStream,
          ),
        ],
      ),
    ]);
    final yt = YouTubeMusicService(client: mockClient);
    final lyrics = LyricsService(client: mockClient);
    final spotify = SpotifyImportService(client: mockClient);
    final lib = LibraryViewModel(
      storage: storage,
      spotify: spotify,
      youtube: yt,
      lyrics: lyrics,
      cloudSync: CloudSyncService(),
    );
    await lib.initialize();
    final player = AudioPlayerViewModel(
      library: lib,
      youtube: yt,
      lyricsService: lyrics,
      sponsorBlock: SponsorBlockService(client: mockClient),
    );
    addTearDown(() {
      player.dispose();
      lib.dispose();
      yt.dispose();
    });

    await tester.pumpWidget(
      MaterialApp(
        theme: OffbeatTheme.buildTheme(isDark: false),
        home: AppShell(
          library: lib,
          player: player,
          youtube: yt,
          spotify: spotify,
          initialTabIndex: 2,
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Open starter playlist in Library
    await tester.tap(find.text('Late Night Essentials'));
    await tester.pumpAndSettle();
    expect(find.text('All Playlists'), findsOneWidget);
    expect(find.text('Midnight City'), findsOneWidget);

    // Tap track to open Now Playing
    await tester.tap(find.text('Midnight City'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));

    expect(find.text('Now Playing'), findsOneWidget);

    // Tap back button once -> should return directly to the playlist page
    await tester.tap(find.byIcon(Icons.chevron_left_rounded).first);
    await tester.pumpAndSettle();

    expect(find.text('Now Playing'), findsNothing);
    expect(find.text('All Playlists'), findsOneWidget);
  });

  testWidgets('Desktop Space shortcut pauses outside TextFields but does not intercept Search typing', (tester) async {
    SharedPreferences.setMockInitialValues({'offbeat_onboarding_done': true});
    tester.view.physicalSize = const Size(1280, 720);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final storage = LocalStorageService();
    final lib = LibraryViewModel(
      storage: storage,
      spotify: SpotifyImportService(
        client: MockClient((_) async => http.Response('{}', 404)),
      ),
      youtube: YouTubeMusicService(
        client: MockClient((_) async => http.Response('{}', 404)),
      ),
      lyrics: LyricsService(
        client: MockClient((_) async => http.Response('{}', 404)),
      ),
      cloudSync: CloudSyncService(),
    );
    await lib.initialize();
    final player = _SpyAudioPlayerViewModel(
      library: lib,
      youtube: YouTubeMusicService(
        client: MockClient((_) async => http.Response('{}', 404)),
      ),
      lyricsService: LyricsService(
        client: MockClient((_) async => http.Response('{}', 404)),
      ),
      sponsorBlock: SponsorBlockService(
        client: MockClient((_) async => http.Response('[]', 200)),
      ),
    );
    addTearDown(player.dispose);

    await tester.pumpWidget(
      MaterialApp(
        theme: OffbeatTheme.buildTheme(isDark: true),
        home: AppShell(
          library: lib,
          player: player,
          youtube: YouTubeMusicService(
            client: MockClient((_) async => http.Response('{}', 404)),
          ),
          spotify: SpotifyImportService(
            client: MockClient((_) async => http.Response('{}', 404)),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Switch to Search tab and focus the Search TextField
    await tester.tap(find.text('Search'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(TextField).first);
    await tester.pump();

    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pump();
    expect(player.playPauseToggles, 0);

    // Unfocus Search TextField and press Space -> should toggle play/pause
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pump();
    await tester.tap(find.text('Search & Import'));
    await tester.pump();

    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pump();
    expect(player.playPauseToggles, 1);
  });

  test('OffbeatTheme builds harmonious cohesive palettes without expressive hue clashes', () {
    // 1. Warm orange seed should keep secondaryContainer in warm family, not blue/teal
    final orangeDark = OffbeatTheme.buildColorScheme(
      isDark: true,
      dynamicAccent: const Color(0xFFFF8C42),
    );
    final primaryHue = HSLColor.fromColor(orangeDark.primary).hue;
    final secondaryContHue =
        HSLColor.fromColor(orangeDark.secondaryContainer).hue;
    final hueDiff = ((primaryHue - secondaryContHue).abs() + 360) % 360;
    final shortestHueDiff = hueDiff > 180 ? 360 - hueDiff : hueDiff;
    expect(shortestHueDiff, lessThan(35));

    // 2. Murky low-saturation olive seed should sanitize cleanly away from mud
    final sanitizedOlive =
        OffbeatTheme.sanitizeSeedColor(const Color(0xFF8C924C));
    final oliveHsl = HSLColor.fromColor(sanitizedOlive);
    expect(oliveHsl.hue < 64 || oliveHsl.hue > 102, isTrue);

    // 3. Grayscale seed falls back to default signature teal
    expect(
      OffbeatTheme.sanitizeSeedColor(const Color(0xFF777777)),
      OffbeatPalette.defaultSeed,
    );

    // 4. Neutral dark surfaces remain clean neutral charcoal
    expect(orangeDark.surface, const Color(0xFF0D0E12));
    expect(orangeDark.surfaceContainerLow, const Color(0xFF16171D));

    // 5. Primary / onPrimary contrast stays high in both dark and light modes
    for (final isDark in [true, false]) {
      final scheme = OffbeatTheme.buildColorScheme(
        isDark: isDark,
        dynamicAccent: const Color(0xFF14B8A6),
      );
      final l1 = scheme.primary.computeLuminance();
      final l2 = scheme.onPrimary.computeLuminance();
      final contrast = (l1 > l2 ? (l1 + 0.05) / (l2 + 0.05) : (l2 + 0.05) / (l1 + 0.05));
      expect(contrast, greaterThanOrEqualTo(4.5));
    }
  });

  testWidgets('Home Speed Dial, 360px mobile & 900px desktop layout have no overflow', (tester) async {
    const t1 = Track(id: 't1', title: 'Subah', artist: 'aleemrk', durationSeconds: 180);
    final nonEmpty = OffbeatPlaylist(id: 'p_full', name: 'Full Mix', tracks: const [t1]);
    final emptyPl = OffbeatPlaylist(id: 'p_empty', name: 'Empty Crate', tracks: const []);
    final pin = const SpotifyHomeCardItem(
      id: 'p_full',
      uri: 'spotify:playlist:p_full',
      title: 'Full Mix',
      subtitle: '1 track',
      kind: SpotifyHomeItemKind.playlist,
    );

    SharedPreferences.setMockInitialValues({
      'offbeat_onboarding_done': true,
      'offbeat_playlists': jsonEncode([emptyPl.toJson(), nonEmpty.toJson()]),
      'offbeat_speed_dial_pins': jsonEncode([pin.toJson()]),
    });

    // 1. Mobile 360px width
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final storage = LocalStorageService();
    final mockClient = MockClient((_) async => http.Response('{}', 404));
    final yt = YouTubeMusicService(client: mockClient);
    final lyrics = LyricsService(client: mockClient);
    final spotify = SpotifyImportService(client: mockClient);
    final lib = LibraryViewModel(
      storage: storage,
      spotify: spotify,
      youtube: yt,
      lyrics: lyrics,
      cloudSync: CloudSyncService(),
    );
    await lib.initialize();
    final player = _SpyAudioPlayerViewModel(
      library: lib,
      youtube: yt,
      lyricsService: lyrics,
      sponsorBlock: SponsorBlockService(client: mockClient),
      stubCurrentTrack: t1,
      stubQueue: const [t1],
    );
    addTearDown(() {
      player.dispose();
      lib.dispose();
      yt.dispose();
    });

    await tester.pumpWidget(
      MaterialApp(
        theme: OffbeatTheme.buildTheme(isDark: false),
        home: AppShell(
          library: lib,
          player: player,
          youtube: yt,
          spotify: spotify,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('SPEED DIAL'), findsOneWidget);
    expect(find.text('Long-press to unpin'), findsOneWidget);

    // Persisted as seen for next mount
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getBool('offbeat_unpin_hint_seen'), isTrue);

    // 2. Minimum desktop 900px width: no M3 badge, empty playlist at bottom & dimmed
    tester.view.physicalSize = const Size(900, 720);
    await tester.pumpAndSettle();

    expect(find.text('M3'), findsNothing);
    final fullTop = tester.getTopLeft(find.text('Full Mix').first).dy;
    final emptyTop = tester.getTopLeft(find.text('Empty Crate').first).dy;
    expect(emptyTop, greaterThan(fullTop));
    final emptyOpacity = tester.widget<Opacity>(
      find.ancestor(
        of: find.text('Empty Crate').first,
        matching: find.byType(Opacity),
      ).first,
    );
    expect(emptyOpacity.opacity, lessThan(0.6));
  });

  testWidgets('Desktop Now Playing hides heading, groups actions in overflow menu, shows empty lyrics message', (tester) async {
    const t1 = Track(id: 't1', title: 'Subah', artist: 'aleemrk', durationSeconds: 180);
    SharedPreferences.setMockInitialValues({
      'offbeat_onboarding_done': true,
      'offbeat_saved_queue': jsonEncode([t1.toJson()]),
      'offbeat_saved_index': 0,
      'offbeat_saved_position_ms': 30000,
    });
    final mockClient = MockClient((_) async => http.Response('{}', 404));
    final storage = LocalStorageService();
    final yt = YouTubeMusicService(client: mockClient);
    final lyrics = LyricsService(client: mockClient);
    final lib = LibraryViewModel(
      storage: storage,
      spotify: SpotifyImportService(client: mockClient),
      youtube: yt,
      lyrics: lyrics,
      cloudSync: CloudSyncService(),
    );
    await lib.initialize();
    final player = _SpyAudioPlayerViewModel(
      library: lib,
      youtube: yt,
      lyricsService: lyrics,
      sponsorBlock: SponsorBlockService(client: mockClient),
      stubCurrentTrack: t1,
      stubQueue: const [t1],
    );
    addTearDown(() {
      player.dispose();
      lib.dispose();
      yt.dispose();
    });

    await tester.pumpWidget(
      MaterialApp(
        theme: OffbeatTheme.buildTheme(isDark: true),
        home: Scaffold(
          body: SizedBox(
            width: 344,
            height: 760,
            child: NowPlayingPanel(
              player: player,
              library: lib,
              isDesktopPane: true,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Current Track'), findsNothing);
    expect(find.text('Add to Playlist'), findsOneWidget);
    expect(find.text('Save Offline'), findsOneWidget);
    expect(find.text('Switch Source'), findsNothing);
    expect(find.text('Share'), findsNothing);
    expect(find.text('No lyrics found'), findsOneWidget);
    expect(find.byIcon(Icons.lyrics_outlined), findsOneWidget);
    expect(find.text('LRCLIB'), findsNothing);
    expect(find.byIcon(Icons.open_in_full_rounded), findsNothing);
    final titleText = tester.widget<Text>(find.text('SUBAH'));
    expect(titleText.maxLines, 2);

    await tester.tap(find.byIcon(Icons.more_horiz_rounded));
    await tester.pumpAndSettle();
    expect(find.text('Switch Source'), findsOneWidget);
    expect(find.text('Album'), findsOneWidget);
    expect(find.text('Share'), findsOneWidget);
    expect(find.text('Sleep Timer'), findsOneWidget);
  });

  testWidgets('Search persists recent searches and allows Clear', (tester) async {
    SharedPreferences.setMockInitialValues({
      'offbeat_recent_searches': ['Aleemrk', '2Pac'],
    });
    final mockClient = MockClient((_) async => http.Response('{}', 404));
    final storage = LocalStorageService();
    final yt = YouTubeMusicService(client: mockClient);
    final lyrics = LyricsService(client: mockClient);
    final lib = LibraryViewModel(
      storage: storage,
      spotify: SpotifyImportService(client: mockClient),
      youtube: yt,
      lyrics: lyrics,
      cloudSync: CloudSyncService(),
    );
    await lib.initialize();
    final player = _SpyAudioPlayerViewModel(
      library: lib,
      youtube: yt,
      lyricsService: lyrics,
      sponsorBlock: SponsorBlockService(client: mockClient),
    );
    addTearDown(() {
      player.dispose();
      lib.dispose();
      yt.dispose();
    });

    await tester.pumpWidget(
      MaterialApp(
        theme: OffbeatTheme.buildTheme(isDark: false),
        home: Scaffold(
          body: SearchScreen(
            library: lib,
            player: player,
            youtube: yt,
            onOpenNowPlaying: () {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('RECENT SEARCHES'), findsOneWidget);
    expect(find.text('Aleemrk'), findsOneWidget);
    await tester.tap(find.text('Clear'));
    await tester.pumpAndSettle();
    expect(find.text('RECENT SEARCHES'), findsNothing);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getStringList('offbeat_recent_searches'), isNull);
  });

  testWidgets('Light & dark themes with disableAnimations show zero overflow across tabs at 360px and 900px', (tester) async {
    const t1 = Track(id: 't1', title: 'Subah', artist: 'aleemrk', durationSeconds: 180);
    final pl = OffbeatPlaylist(id: 'p1', name: 'Essentials', tracks: const [t1]);
    SharedPreferences.setMockInitialValues({
      'offbeat_onboarding_done': true,
      'offbeat_playlists': jsonEncode([pl.toJson()]),
    });

    final mockClient = MockClient((_) async => http.Response('{}', 404));
    final storage = LocalStorageService();
    final yt = YouTubeMusicService(client: mockClient);
    final lyrics = LyricsService(client: mockClient);
    final spotify = SpotifyImportService(client: mockClient);
    final lib = LibraryViewModel(
      storage: storage,
      spotify: spotify,
      youtube: yt,
      lyrics: lyrics,
      cloudSync: CloudSyncService(),
    );
    await lib.initialize();
    final player = _SpyAudioPlayerViewModel(
      library: lib,
      youtube: yt,
      lyricsService: lyrics,
      sponsorBlock: SponsorBlockService(client: mockClient),
      stubCurrentTrack: t1,
      stubQueue: const [t1],
    );
    addTearDown(() {
      player.dispose();
      lib.dispose();
      yt.dispose();
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    tester.view.devicePixelRatio = 1.0;
    for (final combo in const [
      (size: Size(360, 800), isDark: false),
      (size: Size(900, 720), isDark: true),
    ]) {
      tester.view.physicalSize = combo.size;
      await tester.pumpWidget(
        MaterialApp(
          theme: OffbeatTheme.buildTheme(isDark: combo.isDark),
          home: MediaQuery(
            data: MediaQueryData(
              size: combo.size,
              disableAnimations: true,
            ),
            child: AppShell(
              library: lib,
              player: player,
              youtube: yt,
              spotify: spotify,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      for (final tab in ['Search', 'Library', 'Settings', 'Home']) {
        await tester.tap(find.text(tab).first);
        await tester.pumpAndSettle();
      }
    }
  });

  testWidgets('Mobile mini-player pill floats 8dp above NavigationBar with gesture viewPadding', (tester) async {
    SharedPreferences.setMockInitialValues({'offbeat_onboarding_done': true});
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final mockClient = MockClient((_) async => http.Response('{}', 404));
    final storage = LocalStorageService();
    final yt = YouTubeMusicService(client: mockClient);
    final spotify = SpotifyImportService(client: mockClient);
    final lyrics = LyricsService(client: mockClient);
    final lib = LibraryViewModel(
      storage: storage,
      spotify: spotify,
      youtube: yt,
      lyrics: lyrics,
      cloudSync: CloudSyncService(),
    );
    await lib.initialize();

    const stubTrack = Track(
      id: 'stub_1',
      title: "Can't Tell Me Nothing",
      artist: 'Kanye West',
      durationSeconds: 271,
    );
    final player = _SpyAudioPlayerViewModel(
      library: lib,
      youtube: yt,
      lyricsService: lyrics,
      sponsorBlock: SponsorBlockService(client: mockClient),
      stubCurrentTrack: stubTrack,
      stubQueue: const [stubTrack],
    );
    addTearDown(() {
      player.dispose();
      lib.dispose();
      yt.dispose();
    });

    await tester.pumpWidget(
      MaterialApp(
        theme: OffbeatTheme.buildTheme(isDark: true),
        home: MediaQuery(
          data: const MediaQueryData(
            size: Size(390, 844),
            padding: EdgeInsets.zero,
            viewPadding: EdgeInsets.only(bottom: 24),
          ),
          child: AppShell(
            library: lib,
            player: player,
            youtube: yt,
            spotify: spotify,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final miniRect = tester.getRect(find.byKey(const ValueKey('offbeat_mini_player_surface')));
    final navRect = tester.getRect(find.byType(NavigationBar));
    expect(miniRect.height, 68.0);
    expect(miniRect.bottom, lessThanOrEqualTo(navRect.top - 7.5));
  });
}

class _SpyAudioPlayerViewModel extends AudioPlayerViewModel {
  _SpyAudioPlayerViewModel({
    required super.library,
    required super.youtube,
    required super.lyricsService,
    required super.sponsorBlock,
    this.stubCurrentTrack,
    this.stubQueue = const [],
  });

  final Track? stubCurrentTrack;
  final List<Track> stubQueue;
  int playPauseToggles = 0;

  @override
  Track? get currentTrack => stubCurrentTrack ?? super.currentTrack;

  @override
  List<Track> get queue => stubQueue.isNotEmpty ? stubQueue : super.queue;

  @override
  Future<void> togglePlayPause() async {
    playPauseToggles++;
  }
}
