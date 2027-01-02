import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'data/services/cloud_sync_service.dart';
import 'data/services/lastfm_service.dart';
import 'data/services/local_storage_service.dart';
import 'data/services/lyrics_service.dart';
import 'data/services/music_metadata_service.dart';
import 'data/services/offbeat_audio_handler.dart';
import 'data/services/sponsorblock_service.dart';
import 'data/services/spotify_import_service.dart';
import 'data/services/youtube_music_service.dart';
import 'ui/core/motion_widgets.dart';
import 'ui/core/offbeat_theme.dart';
import 'ui/features/onboarding/onboarding_screen.dart';
import 'ui/features/shell/app_shell.dart';
import 'ui/view_models/audio_player_viewmodel.dart';
import 'ui/view_models/library_viewmodel.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (!kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS)) {
    try {
      offbeatAudioHandler = await AudioService.init(
        builder: () => OffbeatAudioHandler(),
        config: const AudioServiceConfig(
          androidNotificationChannelId: 'com.offbeat.offbeat.channel.audio',
          androidNotificationChannelName: 'offBeat Playback',
          androidNotificationOngoing: true,
          androidShowNotificationBadge: true,
          androidNotificationIcon: 'drawable/ic_stat_offbeat',
        ),
      );
    } catch (_) {}
  }
  runApp(const OffbeatApp());
}

class OffbeatApp extends StatefulWidget {
  const OffbeatApp({super.key});

  @override
  State<OffbeatApp> createState() => _OffbeatAppState();
}

class _OffbeatAppState extends State<OffbeatApp> with WidgetsBindingObserver {
  late final LocalStorageService _storage;
  late final SpotifyImportService _spotify;
  late final YouTubeMusicService _youtube;
  late final LyricsService _lyrics;
  late final SponsorBlockService _sponsorBlock;
  late final CloudSyncService _cloudSync;
  late final LastFmService _lastFm;
  late final MusicMetadataService _metadata;
  late final LibraryViewModel _library;
  late final AudioPlayerViewModel _player;
  int _initialTabIndex = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _storage = LocalStorageService();
    _spotify = SpotifyImportService();
    _youtube = YouTubeMusicService();
    _lyrics = LyricsService();
    _sponsorBlock = SponsorBlockService();
    _cloudSync = CloudSyncService();
    _lastFm = LastFmService();
    _metadata = MusicMetadataService();

    _library = LibraryViewModel(
      storage: _storage,
      spotify: _spotify,
      youtube: _youtube,
      lyrics: _lyrics,
      cloudSync: _cloudSync,
      lastFm: _lastFm,
    );
    _player = AudioPlayerViewModel(
      library: _library,
      storage: _storage,
      youtube: _youtube,
      lyricsService: _lyrics,
      sponsorBlock: _sponsorBlock,
    );
    _library.addListener(_onTopLevelStateChanged);
    _player.addListener(_onTopLevelStateChanged);
    _library.initialize().then((_) {
      if (mounted) {
        unawaited(_player.syncDspSettings());
      }
    }).catchError((Object e) {
      debugPrint('[Offbeat] Library init error: $e');
    });
  }

  void _onTopLevelStateChanged() {
    final dynamicAccent = _library.dynamicAccentEnabled
        ? _player.dynamicAccentColor
        : null;
    final themeChanged = _cachedThemeMode != _library.themeMode ||
        _cachedIsDark != _library.isDarkMode ||
        _cachedDynamicAccent != dynamicAccent;
    final routeChanged = _cachedInitialized != _library.isInitialized ||
        _cachedOnboardingDone != _library.onboardingDone;
    if ((themeChanged || routeChanged) && mounted) {
      setState(() {});
    }
  }

  @override
  void didChangePlatformBrightness() {
    if (_library.themeMode == ThemeMode.system && mounted) {
      setState(() {});
      _player.syncThemeToWidget();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(_library.pullCloudSnapshot(silent: true));
      return;
    }
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive ||
        state == AppLifecycleState.detached) {
      _player.persistPlaybackSession();
      _library.flushPlayStats();
      if (_player.currentTrack != null && _player.lastLocalPlaybackAt != null) {
        unawaited(
          _library.pushHandoffInBackground(
            currentTrack: _player.currentTrack,
            currentPositionSeconds: _player.position.inSeconds,
          ),
        );
      }
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _library.removeListener(_onTopLevelStateChanged);
    _player.removeListener(_onTopLevelStateChanged);
    _library.flushPlayStats();
    _player.dispose();
    _library.dispose();
    _lyrics.dispose();
    _sponsorBlock.dispose();
    _youtube.dispose();
    _lastFm.dispose();
    _metadata.dispose();
    super.dispose();
  }

  ThemeMode? _cachedThemeMode;
  bool? _cachedIsDark;
  Color? _cachedDynamicAccent;
  ThemeData? _cachedLightTheme;
  ThemeData? _cachedDarkTheme;
  Color? _cachedLightAccent;
  Color? _cachedDarkAccent;
  bool? _cachedInitialized;
  bool? _cachedOnboardingDone;
  Widget? _cachedHome;

  ThemeData _resolveTheme(bool isDark, Color? dynamicAccent) {
    if (isDark) {
      if (_cachedDarkTheme == null || _cachedDarkAccent != dynamicAccent) {
        _cachedDarkAccent = dynamicAccent;
        _cachedDarkTheme = OffbeatTheme.buildTheme(
          isDark: true,
          dynamicAccent: dynamicAccent,
        );
      }
      return _cachedDarkTheme!;
    }
    if (_cachedLightTheme == null || _cachedLightAccent != dynamicAccent) {
      _cachedLightAccent = dynamicAccent;
      _cachedLightTheme = OffbeatTheme.buildTheme(
        isDark: false,
        dynamicAccent: dynamicAccent,
      );
    }
    return _cachedLightTheme!;
  }

  Widget _resolveHome() {
    final init = _library.isInitialized;
    final done = _library.onboardingDone;
    if (_cachedHome == null ||
        _cachedInitialized != init ||
        _cachedOnboardingDone != done) {
      _cachedInitialized = init;
      _cachedOnboardingDone = done;
      _cachedHome = !init
          ? const Scaffold(
              body: Center(child: CircularProgressIndicator(strokeWidth: 2)),
            )
          : (!done
              ? OnboardingScreen(
                  library: _library,
                  onConnectSpotify: () => setState(() {
                    _initialTabIndex = 2;
                    _cachedHome = null;
                  }),
                )
              : AnimatedBuilder(
                  animation: Listenable.merge([_library, _player]),
                  builder: (context, _) => AppShell(
                    key: ValueKey('shell_$_initialTabIndex'),
                    library: _library,
                    player: _player,
                    youtube: _youtube,
                    spotify: _spotify,
                    metadata: _metadata,
                    initialTabIndex: _initialTabIndex,
                  ),
                ));
    }
    return _cachedHome!;
  }

  @override
  Widget build(BuildContext context) {
    final dynamicAccent = _library.dynamicAccentEnabled
        ? _player.dynamicAccentColor
        : null;
    _cachedThemeMode = _library.themeMode;
    _cachedIsDark = _library.isDarkMode;
    _cachedDynamicAccent = dynamicAccent;
    final app = MaterialApp(
      title: 'offBeat',
      debugShowCheckedModeBanner: false,
      themeMode: _library.themeMode,
      theme: _resolveTheme(false, dynamicAccent),
      darkTheme: _resolveTheme(true, dynamicAccent),
      themeAnimationDuration: OffbeatMotion.transition,
      themeAnimationCurve: OffbeatMotion.curve,
      home: _resolveHome(),
    );
    // Avoid Flutter Windows accessibility_bridge.cc AXTree corruption (0xc0000005 / Not Responding).
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.windows) {
      return ExcludeSemantics(child: app);
    }
    return app;
  }
}
