import 'dart:async';
import 'dart:math';

import 'package:audio_service/audio_service.dart';
import 'package:audio_session/audio_session.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:just_audio/just_audio.dart';

import '../../data/services/discord_rpc_service.dart';
import '../../data/services/home_widget_bridge.dart';
import '../../data/services/local_storage_service.dart';
import '../../data/services/lyrics_service.dart';
import '../../data/services/offbeat_audio_handler.dart';
import '../../data/services/platform_file_helper.dart';
import '../../data/services/sponsorblock_service.dart';
import '../../data/services/web_cors_client.dart';
import '../../data/services/youtube_music_service.dart';
import '../../domain/models/lyric_line.dart';
import '../../domain/models/track.dart';
import '../core/offbeat_theme.dart';
import 'library_viewmodel.dart';

export '../../domain/models/track.dart' show OffbeatRepeatMode;

/// Playback engine ViewModel coordinating just_audio, DSP/EQ, lock-screen media, widget, lyrics, SponsorBlock, and Last.fm.
class AudioPlayerViewModel extends ChangeNotifier {
  AudioPlayerViewModel({
    required LibraryViewModel library,
    required YouTubeMusicService youtube,
    required LyricsService lyricsService,
    required SponsorBlockService sponsorBlock,
    LocalStorageService? storage,
  })  : _library = library,
        _storage = storage ?? library.storage,
        _youtube = youtube,
        _lyricsService = lyricsService,
        _sponsorBlock = sponsorBlock {
    _buildAndBindPlayer(enableAndroidEffects: _isAndroid);
    _initAudio();
  }

  static bool get _isAndroid =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;
  static bool get _isWindows =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.windows;
  static const MethodChannel _windowsDesktopChannel =
      MethodChannel('com.offbeat.offbeat/windows_desktop');
  String? _lastWindowTitle;
  bool? _lastWindowDarkTitleBar;

  @visibleForTesting
  static bool isAndroidEffectInitError(Object error) {
    final msg = error.toString().toLowerCase();
    return msg.contains('effect engine') ||
        msg.contains('0bed4300') ||
        msg.contains('audioeffect') ||
        msg.contains('equalizer') ||
        msg.contains('loudnessenhancer');
  }

  static const Map<String, List<double>> eqPresets = {
    'Flat': [0.0, 0.0, 0.0, 0.0, 0.0],
    'Bass Boost': [4.5, 2.5, 0.0, -0.5, 1.0],
    'Vocal': [-2.0, -0.5, 3.0, 3.5, 1.0],
    'Electronic': [4.0, 2.0, -1.0, 2.5, 4.0],
    'Rock': [3.5, 1.5, -1.5, 2.0, 3.5],
    'Late Night': [-1.5, 1.0, 2.5, 1.5, -2.0],
  };

  static const MethodChannel _audioFxChannel =
      MethodChannel('com.offbeat.offbeat/audio_fx');

  final LibraryViewModel _library;
  final LocalStorageService _storage;
  final YouTubeMusicService _youtube;
  final LyricsService _lyricsService;
  final SponsorBlockService _sponsorBlock;
  final DiscordRpcService _discordRpc = DiscordRpcService();
  late final VoidCallback _libraryListener;
  AudioPlayer? _playerInstance;
  AudioPlayer get _player => _playerInstance!;
  final List<StreamSubscription<dynamic>> _playerSubscriptions = [];
  bool _androidEffectsUnsupported = false;
  AndroidEqualizer? _equalizer;
  AndroidLoudnessEnhancer? _loudnessEnhancer;

  List<AndroidEqualizerBand> _eqBands = const [];
  List<AndroidEqualizerBand> get eqBands => _eqBands;
  double _eqMinDb = -15.0;
  double get eqMinDb => _eqMinDb;
  double _eqMaxDb = 15.0;
  double get eqMaxDb => _eqMaxDb;

  bool get isAndroidDspSupported => _isAndroid && !_androidEffectsUnsupported;
  double get playbackSpeed => _library.playbackSpeed;
  bool get normalizationEnabled => _library.normalizationEnabled;
  bool get equalizerEnabled => _library.equalizerEnabled;
  String get equalizerPreset => _library.equalizerPreset;
  int get crossfadeSeconds => _library.crossfadeSeconds;
  bool get slowedReverb => _library.slowedReverb;
  int get lyricsOffsetMs => _library.lyricsOffsetMs;
  bool get preferOriginalLyrics => _library.preferOriginalLyrics;

  Color? _dynamicAccentColor;
  Color? get dynamicAccentColor => _dynamicAccentColor;
  ({Color primary, Color secondary})? _dynamicGradientColors;
  ({Color primary, Color secondary})? get dynamicGradientColors =>
      _dynamicGradientColors;
  String? _accentArtworkUrl;
  final Map<String, ({Color accent, Color primary, Color secondary})>
      _artworkColorCache = {};

  DateTime? _scrobbleStartedAt;
  String? _scrobbleTrackId;
  bool _scrobbleSubmitted = false;
  bool? _lastWidgetPlayingState;
  String? _lastWidgetTrackId;
  bool? _lastWidgetLikedState;
  bool? _lastWidgetDarkMode;
  int? _lastWidgetAccentArgb;
  int _lastStatSecond = -1;
  bool _pausedByInterruption = false;
  int? _androidAudioSessionId;
  bool _isUsbDacConnected = false;
  bool get isUsbDacConnected => _isUsbDacConnected;
  bool _usbDacNormalizationOverride = false;
  bool get isNormalizationBypassedForUsbDac =>
      _isUsbDacConnected && !_usbDacNormalizationOverride;

  bool _sessionRestored = false;
  bool _restoredSourcePending = false;
  DateTime? _lastSessionSaveAt;
  double _volume = 1.0;
  double get volume => _volume;
  bool _isMuted = false;
  bool get isMuted => _isMuted;
  double get effectiveVolume => _isMuted ? 0.0 : _volume;

  List<Track> _queue = [];
  List<Track> get queue => List.unmodifiable(_queue);

  int _currentIndex = -1;
  int get currentIndex => _currentIndex;

  Track? get currentTrack =>
      (_currentIndex >= 0 && _currentIndex < _queue.length)
          ? _library.enrichTrack(_queue[_currentIndex])
          : null;

  bool _isPlaying = false;
  bool get isPlaying => _isPlaying;

  bool _isLoadingTrack = false;
  bool get isLoadingTrack => _isLoadingTrack;

  String? _playbackError;
  String? get playbackError => _playbackError;

  Duration _position = Duration.zero;
  Duration get position => _position;
  final ValueNotifier<Duration> positionNotifier = ValueNotifier(Duration.zero);
  final ValueNotifier<int> activeLyricIndexNotifier = ValueNotifier(-1);

  Duration _duration = Duration.zero;
  Duration get duration => _duration;

  bool _shuffle = false;
  bool get shuffle => _shuffle;

  OffbeatRepeatMode _repeatMode = OffbeatRepeatMode.off;
  OffbeatRepeatMode get repeatMode => _repeatMode;

  List<LyricLine> _romanizedLyrics = const [];
  List<LyricLine> _originalLyrics = const [];
  bool _hasAlternateScript = false;
  bool get hasAlternateScript => _hasAlternateScript;

  List<LyricLine> get lyrics => List.unmodifiable(
        (_library.preferOriginalLyrics && _originalLyrics.isNotEmpty)
            ? _originalLyrics
            : _romanizedLyrics,
      );

  List<SkipSegment> _skipSegments = const [];
  Timer? _sleepTimer;
  Duration? _sleepRemaining;
  Duration? get sleepRemaining => _sleepRemaining;
  bool _sleepAfterCurrentTrack = false;
  bool get sleepAfterCurrentTrack => _sleepAfterCurrentTrack;

  final Map<
      String,
      ({
        String url,
        Map<String, String> headers,
        String codec,
        int kbps,
        DateTime cachedAt,
      })> _preloadedStreams = {};
  Timer? _preloadTimer;
  Timer? _autoRadioTimer;
  int _loadRequestId = 0;
  int _autoRecoveryAttempts = 0;
  bool _isRecoveringPlayback = false;
  bool _isHandlingCompletion = false;
  bool _sponsorBlockSeekInFlight = false;
  bool _disposed = false;
  bool _inCrossfadeWindow = false;
  bool _restoringInProgress = false;
  StreamSubscription<void>? _becomingNoisySub;
  StreamSubscription<AudioInterruptionEvent>? _interruptionSub;
  static const MethodChannel _widgetActionsChannel =
      MethodChannel('com.offbeat.offbeat/widget_actions');
  DateTime? _lastLocalPlaybackAt;
  DateTime? get lastLocalPlaybackAt => _lastLocalPlaybackAt;
  static const Duration _streamCacheTtl = Duration(minutes: 15);
  static const int _maxAutoRecoveryAttempts = 2;

  bool _isLoadStale(int requestId) => _disposed || requestId != _loadRequestId;

  void _safeNotify() {
    if (!_disposed) {
      notifyListeners();
    }
  }

  double get progressFraction {
    final totalMs = _duration.inMilliseconds;
    if (totalMs <= 0) return 0.0;
    return (_position.inMilliseconds / totalMs).clamp(0.0, 1.0);
  }

  double progressFractionFor(Duration pos) {
    final totalMs = _duration.inMilliseconds;
    if (totalMs <= 0) return 0.0;
    return (pos.inMilliseconds / totalMs).clamp(0.0, 1.0);
  }

  int get activeLyricIndex => activeLyricIndexNotifier.value;

  int _findActiveLyricIndex(List<LyricLine> activeLines, Duration pos) {
    if (activeLines.isEmpty) return -1;
    final adjustedPos = pos + Duration(milliseconds: _library.lyricsOffsetMs);
    if (adjustedPos < activeLines.first.timestamp) return 0;
    var lo = 0;
    var hi = activeLines.length - 1;
    var best = 0;
    while (lo <= hi) {
      final mid = (lo + hi) >> 1;
      if (activeLines[mid].timestamp <= adjustedPos) {
        best = mid;
        lo = mid + 1;
      } else {
        hi = mid - 1;
      }
    }
    return best;
  }

  void _updateActiveLyricIndex(Duration pos) {
    final nextIdx = _findActiveLyricIndex(lyrics, pos);
    if (activeLyricIndexNotifier.value != nextIdx) {
      activeLyricIndexNotifier.value = nextIdx;
    }
  }

  Future<void> _initAudio() async {
    _bindAudioHandler();
    _libraryListener = () {
      _syncDiscordConfig();
      _syncWindowsDesktopChrome();
      _syncHomeWidgetIfNeeded();
    };
    _library.addListener(_libraryListener);
    _syncDiscordConfig();
    _syncWindowsDesktopChrome();

    if (_isWindows) {
      try {
        _windowsDesktopChannel.setMethodCallHandler((call) async {
          switch (call.method) {
            case 'play_pause':
              await togglePlayPause();
            case 'play':
              if (!_player.playing) {
                await togglePlayPause();
              }
            case 'pause':
              if (_player.playing) {
                await togglePlayPause();
              }
            case 'next':
              await skipNext();
            case 'prev':
              await skipPrevious();
            case 'stop':
              if (_player.playing) {
                await _player.pause();
              }
          }
        });
      } catch (_) {}
    }

    if (_isAndroid) {
      try {
        _widgetActionsChannel.setMethodCallHandler((call) async {
          if (_disposed) return;
          switch (call.method) {
            case 'play_pause':
              await togglePlayPause();
            case 'play':
              if (!_player.playing) {
                await togglePlayPause();
              }
            case 'pause':
              if (_player.playing) {
                await togglePlayPause();
              }
            case 'next':
              await skipNext();
            case 'prev':
              await skipPrevious();
            case 'toggle_like':
              final current = currentTrack;
              if (current != null) {
                await _library.toggleLike(current);
              }
          }
        });
      } catch (_) {}

      try {
        _audioFxChannel.setMethodCallHandler((call) async {
          if (_disposed) return;
          if (call.method == 'usbDacChanged') {
            final connected = call.arguments == true;
            if (_isUsbDacConnected != connected) {
              _isUsbDacConnected = connected;
              _usbDacNormalizationOverride = false;
              unawaited(syncDspSettings());
              _safeNotify();
            }
          }
        });
        final initialUsb =
            await _audioFxChannel.invokeMethod<bool>('isUsbDacConnected');
        if (!_disposed && initialUsb != null) {
          _isUsbDacConnected = initialUsb;
        }
      } catch (_) {}
    }

    try {
      final session = await AudioSession.instance;
      await session.configure(const AudioSessionConfiguration.music());
      _becomingNoisySub = session.becomingNoisyEventStream.listen((_) {
        if (!_disposed && _player.playing) {
          unawaited(_player.pause());
        }
      });
      _interruptionSub = session.interruptionEventStream.listen((event) {
        if (_disposed) return;
        if (event.begin) {
          if (event.type == AudioInterruptionType.duck) {
            unawaited(_player.setVolume(effectiveVolume * 0.3));
          } else if (_player.playing) {
            _pausedByInterruption = true;
            unawaited(_player.pause());
          }
        } else {
          if (event.type == AudioInterruptionType.duck) {
            unawaited(_player.setVolume(effectiveVolume));
          } else if (_pausedByInterruption &&
              event.type == AudioInterruptionType.pause) {
            _pausedByInterruption = false;
            unawaited(_player.play());
          }
        }
      });
    } catch (_) {}

    _attachPlayerListeners();
    if (_library.isInitialized) {
      await _restorePlaybackSession();
      unawaited(syncDspSettings());
    } else {
      // Wait for LibraryViewModel.initialize() so offlineMode/downloads/rematches are loaded first.
      void onLibInit() {
        if (_disposed) {
          _library.removeListener(onLibInit);
          return;
        }
        if (_library.isInitialized) {
          _library.removeListener(onLibInit);
          unawaited(_restorePlaybackSession());
          unawaited(syncDspSettings());
        }
      }
      _library.addListener(onLibInit);
    }
  }

  void _buildAndBindPlayer({required bool enableAndroidEffects}) {
    for (final sub in _playerSubscriptions) {
      unawaited(sub.cancel());
    }
    _playerSubscriptions.clear();
    final previous = _playerInstance;
    if (previous != null) {
      unawaited(previous.dispose());
    }

    _androidAudioSessionId = null;
    if (_isAndroid && enableAndroidEffects && !_androidEffectsUnsupported) {
      _equalizer = AndroidEqualizer();
      _loudnessEnhancer = AndroidLoudnessEnhancer();
      _playerInstance = AudioPlayer(
        useProxyForRequestHeaders: false,
        audioPipeline: AudioPipeline(
          androidAudioEffects: [_equalizer!, _loudnessEnhancer!],
        ),
      );
    } else {
      _equalizer = null;
      _loudnessEnhancer = null;
      _eqBands = const [];
      _playerInstance = AudioPlayer(
        useProxyForRequestHeaders: !(_isAndroid || _isWindows),
      );
    }
  }

  void _attachPlayerListeners() {
    for (final sub in _playerSubscriptions) {
      unawaited(sub.cancel());
    }
    _playerSubscriptions.clear();

    _playerSubscriptions.add(
      _player.androidAudioSessionIdStream.listen((sid) {
        if (sid == null || sid <= 0) return;
        final sessionChanged = _androidAudioSessionId != sid;
        _androidAudioSessionId = sid;
        if (sessionChanged) {
          unawaited(_applyNativeReverb(_library.slowedReverb, sid));
          unawaited(syncDspSettings());
          unawaited(_refreshEqualizerParameters());
        }
      }),
    );

    _playerSubscriptions.add(
      _player.playerStateStream.listen(
        (state) {
          final wasPlaying = _isPlaying;
          _isPlaying = state.playing;
          if (state.processingState == ProcessingState.completed) {
            _handleTrackCompleted();
          }
          if (!wasPlaying && state.playing && _sessionRestored) {
            _lastLocalPlaybackAt = DateTime.now().toUtc();
          }
          if (wasPlaying && !state.playing && _sessionRestored) {
            _lastLocalPlaybackAt = DateTime.now().toUtc();
            unawaited(persistPlaybackSession());
            unawaited(
              _library.pushHandoffInBackground(
                currentTrack: currentTrack,
                currentPositionSeconds: _position.inSeconds,
              ),
            );
          }
          _syncAudioHandlerPlayback(state.processingState);
          _syncHomeWidgetIfNeeded();
          _syncDiscordPresence();
          _syncWindowsDesktopChrome();
          notifyListeners();
        },
        onError: (Object e, StackTrace _) {
          final track = currentTrack;
          if (track != null &&
              !_library.offlineMode &&
              !_isRecoveringPlayback &&
              _autoRecoveryAttempts < _maxAutoRecoveryAttempts) {
            final vid = track.youtubeVideoId;
            if (vid != null && vid.isNotEmpty) {
              _preloadedStreams.remove(vid);
            }
            _autoRecoveryAttempts++;
            _isRecoveringPlayback = true;
            unawaited(_recoverFromStreamError(track, e));
            return;
          }
          _isLoadingTrack = false;
          _isPlaying = false;
          _playbackError = YouTubeMusicService.formatUserFriendlyError(e);
          notifyListeners();
        },
      ),
    );

    _playerSubscriptions.add(
      _player.positionStream.listen((pos) {
        if (_disposed || _isLoadingTrack) return;
        if (_restoredSourcePending &&
            !_player.playing &&
            pos == Duration.zero &&
            _position > Duration.zero) {
          return;
        }
        _position = pos;
        positionNotifier.value = pos;
        _updateActiveLyricIndex(pos);
        _checkSponsorBlockSkip(pos);
        _checkLastFmScrobble(pos);
        _checkCrossfade(pos);
        _recordListeningTick(pos);
        _maybeSaveThrottledSession();
      }),
    );

    _playerSubscriptions.add(
      _player.durationStream.listen((dur) {
        if (dur != null && dur > Duration.zero) {
          _duration = dur;
          _syncAudioHandlerMetadata();
          notifyListeners();
        }
      }),
    );
  }

  void _fallbackToPlainAndroidPlayer() {
    if (_androidEffectsUnsupported) return;
    _androidEffectsUnsupported = true;
    _buildAndBindPlayer(enableAndroidEffects: false);
    _attachPlayerListeners();
    unawaited(_player.setVolume(effectiveVolume));
    unawaited(
      _player.setSpeed(_library.slowedReverb ? 0.85 : _library.playbackSpeed),
    );
    _safeNotify();
  }

  Future<void> _setAudioSourceWithEffectFallback(
    AudioSource source, {
    bool preload = true,
    Duration? initialPosition,
    Duration? timeout,
  }) async {
    Future<void> loadOnce() {
      final future = _player.setAudioSource(
        source,
        preload: preload,
        initialPosition: initialPosition,
      );
      return timeout != null ? future.timeout(timeout) : future;
    }

    try {
      await loadOnce();
    } catch (e) {
      if (_isAndroid &&
          !_androidEffectsUnsupported &&
          isAndroidEffectInitError(e)) {
        _fallbackToPlainAndroidPlayer();
        await loadOnce();
        return;
      }
      rethrow;
    }
  }

  Future<void> persistPlaybackSession() async {
    if (!_sessionRestored) return;
    _lastSessionSaveAt = DateTime.now();
    await _storage.savePlaybackSession(
      _queue,
      _currentIndex,
      _position.inMilliseconds,
      _shuffle,
      _repeatMode,
    );
  }

  void _maybeSaveThrottledSession() {
    if (!_sessionRestored || !_isPlaying || _queue.isEmpty) return;
    final now = DateTime.now();
    if (_lastSessionSaveAt == null ||
        now.difference(_lastSessionSaveAt!).inSeconds >= 20) {
      unawaited(persistPlaybackSession());
    }
  }

  Future<void> _restorePlaybackSession() async {
    if (_restoringInProgress || _sessionRestored || _disposed) return;
    _restoringInProgress = true;
    final requestId = _loadRequestId;
    try {
      final session = await _storage.loadPlaybackSession();
      if (_isLoadStale(requestId) || _queue.isNotEmpty) {
        _sessionRestored = true;
        return;
      }
      if (session.queue.isEmpty ||
          session.currentIndex < 0 ||
          session.currentIndex >= session.queue.length) {
        _sessionRestored = true;
        return;
      }

      _queue = session.queue.map(_library.enrichTrack).toList();
      _currentIndex = session.currentIndex;
      _shuffle = session.shuffle;
      _repeatMode = session.repeat;

      final savedPos = Duration(milliseconds: session.positionMs);
      final track = currentTrack;
      if (track == null) {
        _sessionRestored = true;
        return;
      }

      _position = savedPos;
      positionNotifier.value = savedPos;
      _duration = Duration(seconds: track.durationSeconds);
      _restoredSourcePending = true;
      _sessionRestored = true;
      _syncAudioHandlerMetadata();
      _syncAudioHandlerPlayback(ProcessingState.idle);
      _syncHomeWidgetIfNeeded(force: true);
      unawaited(_extractDynamicAccent(track));
      unawaited(_loadLyrics(track, requestId: requestId));
      _safeNotify();

      final hasLocalFile = track.localPath != null &&
          track.localPath!.isNotEmpty &&
          await PlatformFileHelper.fileExists(track.localPath!) &&
          await PlatformFileHelper.fileSize(track.localPath!) >= 1024;
      if (_isLoadStale(requestId)) return;
      if (hasLocalFile) {
        try {
          await _setAudioSourceWithEffectFallback(
            AudioSource.file(track.localPath!),
            preload: true,
            initialPosition: savedPos,
          );
          if (_isLoadStale(requestId)) return;
          _restoredSourcePending = false;
          _syncAudioHandlerMetadata();
          _syncAudioHandlerPlayback(_player.processingState);
          return;
        } catch (_) {
          if (_library.offlineMode) return;
        }
      }
      if (!_library.offlineMode && !_isLoadStale(requestId)) {
        try {
          await _resolveAndLoadStream(
            track,
            initialPosition: savedPos,
            requestId: requestId,
          );
          if (_isLoadStale(requestId)) return;
          _restoredSourcePending = false;
          _syncAudioHandlerMetadata();
          _syncAudioHandlerPlayback(_player.processingState);
        } catch (_) {
          // Keep _restoredSourcePending = true so tapping Play retries loading at savedPos.
        }
      }
    } catch (_) {
      _sessionRestored = true;
    } finally {
      _restoringInProgress = false;
    }
  }

  void _bindAudioHandler() {
    final handler = offbeatAudioHandler;
    if (handler == null) return;
    handler.onPlayRequested = () async {
      if (!_player.playing) await togglePlayPause();
    };
    handler.onPauseRequested = () async {
      if (_player.playing) await _player.pause();
    };
    handler.onSkipNextRequested = skipNext;
    handler.onSkipPreviousRequested = skipPrevious;
    handler.onSeekRequested = seekTo;
    handler.onStopRequested = () async {
      _loadRequestId++;
      _isLoadingTrack = false;
      _pausedByInterruption = false;
      _preloadTimer?.cancel();
      _autoRadioTimer?.cancel();
      await persistPlaybackSession();
      await _player.stop();
      _isPlaying = false;
      _syncDiscordPresence();
      _safeNotify();
    };
    handler.onTaskRemovedRequested = persistPlaybackSession;

    handler.onGetChildrenRequested = (parentMediaId) async {
      if (parentMediaId == AudioService.browsableRootId ||
          parentMediaId == 'auto:root') {
        return [
          const MediaItem(
            id: 'auto:liked',
            title: 'Liked Songs',
            playable: false,
          ),
          const MediaItem(
            id: 'auto:offline',
            title: 'Offline Downloads',
            playable: false,
          ),
          if (_library.localTracks.isNotEmpty)
            const MediaItem(
              id: 'auto:local',
              title: 'Local Device Music',
              playable: false,
            ),
          const MediaItem(
            id: 'auto:playlists',
            title: 'Playlists',
            playable: false,
          ),
        ];
      }
      if (parentMediaId == 'auto:playlists') {
        return _library.playlists.take(50).map((pl) {
          return MediaItem(
            id: 'auto:pl:${pl.id}',
            title: pl.name,
            displaySubtitle: '${pl.tracks.length} tracks',
            playable: false,
            artUri: pl.artworkUrl != null ? Uri.tryParse(pl.artworkUrl!) : null,
          );
        }).toList();
      }
      if (parentMediaId == 'auto:liked') {
        return _library.likedTracks
            .take(80)
            .map((t) => handler.toBrowseMediaItem(t, collectionId: 'liked'))
            .toList();
      }
      if (parentMediaId == 'auto:offline') {
        return _library.downloadedTracks
            .take(80)
            .map((t) => handler.toBrowseMediaItem(t, collectionId: 'offline'))
            .toList();
      }
      if (parentMediaId == 'auto:local') {
        return _library.localTracks
            .take(80)
            .map((t) => handler.toBrowseMediaItem(t, collectionId: 'local'))
            .toList();
      }
      if (parentMediaId.startsWith('auto:pl:')) {
        final plId = parentMediaId.substring('auto:pl:'.length);
        final pl = _library.playlists.cast<dynamic>().firstWhere(
              (p) => p?.id == plId,
              orElse: () => null,
            );
        if (pl == null) return const <MediaItem>[];
        return (pl.tracks as List<Track>)
            .take(80)
            .map(
              (t) => handler.toBrowseMediaItem(
                _library.enrichTrack(t),
                collectionId: plId,
              ),
            )
            .toList();
      }
      return const <MediaItem>[];
    };

    handler.onPlayFromMediaIdRequested = (mediaId) async {
      if (!mediaId.startsWith('auto:track:')) return;
      final rest = mediaId.substring('auto:track:'.length);
      final sep = rest.indexOf(':');
      if (sep <= 0) return;
      final collectionId = rest.substring(0, sep);
      final trackId = rest.substring(sep + 1);

      List<Track> contextTracks;
      if (collectionId == 'liked') {
        contextTracks = _library.likedTracks;
      } else if (collectionId == 'offline') {
        contextTracks = _library.downloadedTracks;
      } else if (collectionId == 'local') {
        contextTracks = _library.localTracks;
      } else {
        final pl = _library.playlists.cast<dynamic>().firstWhere(
              (p) => p?.id == collectionId,
              orElse: () => null,
            );
        contextTracks =
            pl != null ? (pl.tracks as List<Track>) : _library.allTracks;
      }
      final match = contextTracks.cast<Track?>().firstWhere(
            (t) => t?.id == trackId,
            orElse: () => null,
          );
      if (match != null) {
        await playTrack(match, queueContext: contextTracks);
      }
    };

    handler.onSearchRequested = (query) async {
      final q = query.trim().toLowerCase();
      if (q.isEmpty) return const <MediaItem>[];
      return _library.allTracks
          .where((t) {
            final hay = '${t.title} ${t.artist} ${t.album}'.toLowerCase();
            return hay.contains(q);
          })
          .take(25)
          .map((t) => handler.toBrowseMediaItem(t, collectionId: 'all'))
          .toList();
    };
  }

  void _syncDiscordConfig() {
    _discordRpc.updateConfig(
      enabled: _library.discordRpcEnabled && !_library.offlineMode,
      token: _library.discordToken,
    );
  }

  void _syncDiscordPresence() {
    _discordRpc.updatePresence(
      track: currentTrack,
      isPlaying: _isPlaying,
      position: _position,
      duration: _duration,
    );
  }

  bool get isDiscordConnected => _discordRpc.isConnected;

  void _syncAudioHandlerMetadata() {
    _syncWindowsDesktopChrome();
    offbeatAudioHandler?.updateNowPlayingTrack(
      track: currentTrack,
      duration: _duration,
      queueTracks: _queue,
    );
  }

  void _syncWindowsDesktopChrome() {
    if (!_isWindows) return;
    final track = currentTrack;
    final nextTitle = track != null
        ? '${track.displayTitle} — ${track.artist} • offBeat'
        : 'offBeat';
    if (nextTitle != _lastWindowTitle) {
      _lastWindowTitle = nextTitle;
      unawaited(
        _windowsDesktopChannel
            .invokeMethod('setWindowTitle', {'title': nextTitle})
            .catchError((_) {}),
      );
    }
    final isDark = _library.isDarkMode;
    if (isDark != _lastWindowDarkTitleBar) {
      _lastWindowDarkTitleBar = isDark;
      unawaited(
        _windowsDesktopChannel
            .invokeMethod('setDarkTitleBar', {'enabled': isDark})
            .catchError((_) {}),
      );
    }
  }

  void _syncAudioHandlerPlayback(ProcessingState procState) {
    offbeatAudioHandler?.updatePlayback(
      playing: _isPlaying,
      processingState: procState,
      position: _position,
      bufferedPosition: _player.bufferedPosition,
      speed: _library.slowedReverb ? 0.85 : _library.playbackSpeed,
      queueIndex: _currentIndex,
      hasQueue: _queue.isNotEmpty,
    );
  }

  Future<void> _applyNativeReverb(bool enabled, int? sessionId) async {
    if (!_isAndroid || sessionId == null || sessionId <= 0) return;
    try {
      await _audioFxChannel.invokeMethod('setReverb', {
        'enabled': enabled,
        'sessionId': sessionId,
      });
    } catch (_) {}
  }

  void _checkCrossfade(Duration pos) {
    final cfSec = _library.crossfadeSeconds;
    if (cfSec <= 0 || !_isPlaying || _duration.inSeconds < 12) return;
    final remainingMs = (_duration - pos).inMilliseconds;
    final fadeWindowMs = cfSec * 1000;
    if (remainingMs > 0 && remainingMs <= fadeWindowMs) {
      _inCrossfadeWindow = true;
      final vol = (remainingMs / fadeWindowMs).clamp(0.12, 1.0) * effectiveVolume;
      unawaited(_player.setVolume(vol));
    } else if (_inCrossfadeWindow) {
      _inCrossfadeWindow = false;
      unawaited(_player.setVolume(effectiveVolume));
    }
  }

  Future<void> setVolume(double value) async {
    _volume = value.clamp(0.0, 1.0);
    if (_volume > 0 && _isMuted) {
      _isMuted = false;
    }
    try {
      await _player.setVolume(effectiveVolume);
    } catch (_) {}
    notifyListeners();
  }

  Future<void> toggleMute() async {
    _isMuted = !_isMuted;
    try {
      await _player.setVolume(effectiveVolume);
    } catch (_) {}
    notifyListeners();
  }

  void _recordListeningTick(Duration pos) {
    if (!_isPlaying) return;
    final sec = pos.inSeconds;
    if (sec > 0 && sec % 15 == 0 && sec != _lastStatSecond) {
      _lastStatSecond = sec;
      unawaited(_library.recordListeningSeconds(15));
    }
  }

  Future<void> syncDspSettings() async {
    try {
      await _player.setSpeed(
        _library.slowedReverb ? 0.85 : _library.playbackSpeed,
      );
    } catch (_) {}
    await _applyNativeReverb(
      _library.slowedReverb,
      _androidAudioSessionId ?? _player.androidAudioSessionId,
    );
    if (_loudnessEnhancer != null) {
      try {
        final effectiveNorm =
            _library.normalizationEnabled && !isNormalizationBypassedForUsbDac;
        await _loudnessEnhancer!.setEnabled(effectiveNorm);
        await _loudnessEnhancer!
            .setTargetGain(effectiveNorm ? 2.5 : 0.0);
      } catch (_) {}
    }
    if (_equalizer != null) {
      try {
        await _equalizer!.setEnabled(_library.equalizerEnabled);
      } catch (_) {}
    }
  }

  Future<void> setSlowedReverb(bool enabled) async {
    await _library.setSlowedReverb(enabled);
    final speed = enabled ? 0.85 : 1.0;
    await _library.setPlaybackSpeed(speed);
    try {
      await _player.setSpeed(speed);
    } catch (_) {}
    await _applyNativeReverb(
      enabled,
      _androidAudioSessionId ?? _player.androidAudioSessionId,
    );
    _syncAudioHandlerPlayback(_player.processingState);
    notifyListeners();
  }

  Future<void> setCrossfadeSeconds(int seconds) async {
    await _library.setCrossfadeSeconds(seconds);
    if (seconds == 0) {
      unawaited(_player.setVolume(effectiveVolume));
    }
    notifyListeners();
  }

  Future<void> nudgeLyricsOffset(int deltaMs) async {
    await _library.setLyricsOffsetMs(_library.lyricsOffsetMs + deltaMs);
    _updateActiveLyricIndex(_position);
    notifyListeners();
  }

  Future<void> resetLyricsOffset() async {
    await _library.setLyricsOffsetMs(0);
    _updateActiveLyricIndex(_position);
    notifyListeners();
  }

  Future<void> setPreferOriginalLyrics(bool value) async {
    await _library.setPreferOriginalLyrics(value);
    _updateActiveLyricIndex(_position);
    notifyListeners();
  }

  Future<void> _refreshEqualizerParameters() async {
    if (_equalizer == null) return;
    try {
      final params = await _equalizer!.parameters
          .timeout(const Duration(milliseconds: 800));
      _eqMinDb = params.minDecibels;
      _eqMaxDb = params.maxDecibels;
      _eqBands = params.bands;
      final preset = _library.equalizerPreset;
      if (eqPresets.containsKey(preset) && preset != 'Flat') {
        await _applyCurveToBands(eqPresets[preset]!);
      }
      notifyListeners();
    } catch (_) {}
  }

  Future<void> _applyCurveToBands(List<double> curve) async {
    if (_eqBands.isEmpty || curve.isEmpty) return;
    final len = _eqBands.length;
    for (var i = 0; i < len; i++) {
      final ratio = len == 1 ? 0.0 : i / (len - 1);
      final curvePos = ratio * (curve.length - 1);
      final lo = curvePos.floor();
      final hi = curvePos.ceil();
      final t = curvePos - lo;
      final gain = curve[lo] * (1 - t) + curve[hi] * t;
      try {
        await _eqBands[i].setGain(gain.clamp(_eqMinDb, _eqMaxDb));
      } catch (_) {}
    }
  }

  Future<void> setPlaybackSpeed(double speed) async {
    final clamped = speed.clamp(0.5, 2.0);
    if (_library.slowedReverb && (clamped - 0.85).abs() > 0.01) {
      await _library.setSlowedReverb(false);
      await _applyNativeReverb(
        false,
        _androidAudioSessionId ?? _player.androidAudioSessionId,
      );
    }
    await _library.setPlaybackSpeed(clamped);
    try {
      await _player.setSpeed(clamped);
    } catch (_) {}
    _syncAudioHandlerPlayback(_player.processingState);
    _safeNotify();
  }

  Future<void> setNormalizationEnabled(bool enabled) async {
    if (_isUsbDacConnected) {
      _usbDacNormalizationOverride = enabled;
    }
    await _library.setNormalizationEnabled(enabled);
    if (_loudnessEnhancer != null) {
      try {
        final effectiveNorm =
            enabled && !isNormalizationBypassedForUsbDac;
        await _loudnessEnhancer!.setEnabled(effectiveNorm);
        await _loudnessEnhancer!.setTargetGain(effectiveNorm ? 2.5 : 0.0);
      } catch (_) {}
    }
    notifyListeners();
  }

  Future<void> setEqualizerEnabled(bool enabled) async {
    await _library.setEqualizerEnabled(enabled);
    if (_equalizer != null) {
      try {
        await _equalizer!.setEnabled(enabled);
      } catch (_) {}
      unawaited(_refreshEqualizerParameters());
    }
    notifyListeners();
  }

  Future<void> applyEqPreset(String presetName) async {
    await _library.setEqualizerPreset(presetName);
    if (presetName != 'Flat' && !_library.equalizerEnabled) {
      await _library.setEqualizerEnabled(true);
      if (_equalizer != null) {
        try {
          await _equalizer!.setEnabled(true);
        } catch (_) {}
      }
    }
    if (_eqBands.isEmpty && _equalizer != null) {
      await _refreshEqualizerParameters();
    }
    final curve = eqPresets[presetName];
    if (curve != null) {
      await _applyCurveToBands(curve);
    }
    notifyListeners();
  }

  Future<void> setEqBandGain(int index, double gain) async {
    if (index < 0 || index >= _eqBands.length) return;
    try {
      await _eqBands[index].setGain(gain.clamp(_eqMinDb, _eqMaxDb));
    } catch (_) {}
    await _library.setEqualizerPreset('Custom');
    notifyListeners();
  }

  void _syncHomeWidgetIfNeeded({bool force = false}) {
    final track = currentTrack;
    final dark = _library.isDarkMode;
    final liked = track?.isLiked ?? false;
    final accent =
        _library.dynamicAccentEnabled ? _dynamicAccentColor : null;
    final accentArgb = accent?.toARGB32() ?? 0;

    if (!force &&
        _lastWidgetTrackId == track?.id &&
        _lastWidgetPlayingState == _isPlaying &&
        _lastWidgetLikedState == liked &&
        _lastWidgetDarkMode == dark &&
        _lastWidgetAccentArgb == accentArgb) {
      return;
    }
    _lastWidgetTrackId = track?.id;
    _lastWidgetPlayingState = _isPlaying;
    _lastWidgetLikedState = liked;
    _lastWidgetDarkMode = dark;
    _lastWidgetAccentArgb = accentArgb;
    unawaited(
      HomeWidgetBridge.updateNowPlaying(
        track: track,
        isPlaying: _isPlaying,
        isDark: dark,
        isLiked: liked,
        offlineMode: _library.offlineMode,
        progressFraction: progressFractionFor(_position),
        accentColor: accent,
      ),
    );
  }

  void syncThemeToWidget() => _syncHomeWidgetIfNeeded(force: true);

  void _checkLastFmScrobble(Duration pos) {
    if (_scrobbleSubmitted || _scrobbleStartedAt == null) return;
    final track = currentTrack;
    if (track == null || track.id != _scrobbleTrackId) return;
    final totalSec = _duration.inSeconds > 0
        ? _duration.inSeconds
        : track.durationSeconds;
    final thresholdSec = totalSec > 0 ? min(120, (totalSec * 0.5).round()) : 90;
    if (pos.inSeconds >= 30 && pos.inSeconds >= thresholdSec) {
      _scrobbleSubmitted = true;
      unawaited(_library.scrobbleLastFm(track, _scrobbleStartedAt!));
    }
  }

  Future<void> _extractDynamicAccent(Track track) async {
    if (!_library.dynamicAccentEnabled) {
      if (_dynamicAccentColor != null || _dynamicGradientColors != null) {
        _dynamicAccentColor = null;
        _dynamicGradientColors = null;
        _accentArtworkUrl = null;
        _safeNotify();
      }
      return;
    }
    final art = track.artworkUrl;
    if (art == null || !art.startsWith('http')) {
      if (_dynamicAccentColor != null || _dynamicGradientColors != null) {
        _dynamicAccentColor = null;
        _dynamicGradientColors = null;
        _accentArtworkUrl = null;
        _syncHomeWidgetIfNeeded(force: true);
        _safeNotify();
      }
      return;
    }
    if (_accentArtworkUrl == art && _dynamicAccentColor != null) return;

    final cached = _artworkColorCache[art];
    if (cached != null) {
      _accentArtworkUrl = art;
      _dynamicAccentColor = cached.accent;
      _dynamicGradientColors = (
        primary: cached.primary,
        secondary: cached.secondary,
      );
      _syncHomeWidgetIfNeeded(force: true);
      _safeNotify();
      return;
    }
    if (_library.offlineMode) return;

    try {
      // Decode a tiny 64x64 thumbnail instead of full-res artwork to avoid UI/raster jank.
      final scheme = await ColorScheme.fromImageProvider(
        provider: ResizeImage(NetworkImage(art), width: 64, height: 64),
        brightness: Brightness.light,
        dynamicSchemeVariant: DynamicSchemeVariant.vibrant,
      ).timeout(const Duration(seconds: 6));
      final accent = OffbeatTheme.sanitizeSeedColor(scheme.primary);
      final secondary = OffbeatTheme.sanitizeSeedColor(scheme.tertiary);
      if (_artworkColorCache.length >= 40) {
        _artworkColorCache.remove(_artworkColorCache.keys.first);
      }
      _artworkColorCache[art] = (
        accent: accent,
        primary: accent,
        secondary: secondary,
      );
      if (!_disposed && currentTrack?.artworkUrl == art) {
        _accentArtworkUrl = art;
        _dynamicAccentColor = accent;
        _dynamicGradientColors = (primary: accent, secondary: secondary);
        _syncHomeWidgetIfNeeded(force: true);
        _safeNotify();
      }
    } catch (_) {
      // Do not lock _accentArtworkUrl on failure so retries succeed when online.
    }
  }

  /// Plays [track] immediately, optionally setting [queueContext] and [startAt].
  Future<void> playTrack(
    Track track, {
    List<Track>? queueContext,
    Duration? startAt,
  }) async {
    if (queueContext != null && queueContext.isNotEmpty) {
      _queue = queueContext.map(_library.enrichTrack).toList();
      _currentIndex = _queue.indexWhere((t) => t.id == track.id);
      if (_currentIndex < 0) {
        _queue.insert(0, _library.enrichTrack(track));
        _currentIndex = 0;
      }
    } else {
      final existingIdx = _queue.indexWhere((t) => t.id == track.id);
      if (existingIdx >= 0) {
        _currentIndex = existingIdx;
      } else {
        _queue = [_library.enrichTrack(track), ..._queue];
        _currentIndex = 0;
      }
    }

    await _loadAndPlayCurrent(startAt: startAt);
  }

  Future<void> _loadAndPlayCurrent({
    Duration? startAt,
    bool resetRecoveryBudget = true,
    bool preferStreamOverride = false,
  }) async {
    final track = currentTrack;
    if (track == null || _disposed) return;

    final requestId = ++_loadRequestId;
    if (resetRecoveryBudget) {
      _autoRecoveryAttempts = 0;
    }
    _isRecoveringPlayback = false;
    _isLoadingTrack = true;
    _inCrossfadeWindow = false;
    _restoredSourcePending = false;
    _playbackError = null;
    _romanizedLyrics = const [];
    _originalLyrics = const [];
    _hasAlternateScript = false;
    _skipSegments = const [];
    _lastStatSecond = -1;
    _position = startAt ?? Duration.zero;
    positionNotifier.value = _position;
    activeLyricIndexNotifier.value = -1;
    _duration = Duration(seconds: track.durationSeconds);
    _scrobbleStartedAt = DateTime.now();
    _scrobbleTrackId = track.id;
    _scrobbleSubmitted = false;
    unawaited(_extractDynamicAccent(track));
    unawaited(_loadLyrics(track, requestId: requestId));
    _syncAudioHandlerMetadata();
    _syncAudioHandlerPlayback(ProcessingState.loading);
    _syncHomeWidgetIfNeeded();
    unawaited(persistPlaybackSession());
    _safeNotify();

    try {
      final localPath = preferStreamOverride ? null : track.localPath;
      final hasLocalFile = localPath != null &&
          localPath.isNotEmpty &&
          await PlatformFileHelper.fileExists(localPath) &&
          await PlatformFileHelper.fileSize(localPath) >= 1024;
      if (_isLoadStale(requestId)) return;

      var loadedLocal = false;
      if (hasLocalFile) {
        try {
          await _setAudioSourceWithEffectFallback(
            AudioSource.file(localPath),
            initialPosition: startAt,
          );
          loadedLocal = true;
        } catch (localErr) {
          if (_library.offlineMode) rethrow;
          debugPrint(
            '[OffbeatPlayer] Local file failed for ${track.id}, falling back to stream: $localErr',
          );
        }
      }

      if (!loadedLocal) {
        if (_library.offlineMode) {
          throw StateError('Offline Mode is on — download this track first.');
        }
        final playedVideoId = await _resolveAndLoadStream(
          track,
          initialPosition: startAt,
          requestId: requestId,
        );
        if (_isLoadStale(requestId)) return;
        if (_library.sponsorBlockEnabled) {
          unawaited(_loadSponsorBlock(playedVideoId, requestId: requestId));
        }
      }

      if (_isLoadStale(requestId)) return;
      if (_library.crossfadeSeconds > 0) {
        await _player.setVolume(0.25 * effectiveVolume);
        _startPlayback(requestId);
        unawaited(_fadeInVolume(requestId));
      } else {
        await _player.setVolume(effectiveVolume);
        _startPlayback(requestId);
      }
      if (_isLoadStale(requestId)) return;
      await syncDspSettings();
      if (_isLoadStale(requestId)) return;
      _isLoadingTrack = false;
      _isPlaying = true;
      unawaited(_refreshEqualizerParameters());
      _syncAudioHandlerMetadata();
      _syncAudioHandlerPlayback(ProcessingState.ready);
      _syncHomeWidgetIfNeeded(force: true);
      unawaited(persistPlaybackSession());
      if (resetRecoveryBudget && !preferStreamOverride) {
        unawaited(_library.recordRecentPlay(_queue[_currentIndex]));
        unawaited(_library.notifyLastFmNowPlaying(_queue[_currentIndex]));
      }
      // Defer background preload & auto-radio so track start stays snappy.
      _scheduleBackgroundPrefetch(requestId);
      _safeNotify();
    } catch (e) {
      if (_isLoadStale(requestId)) return;
      if (_isAndroid &&
          !_androidEffectsUnsupported &&
          isAndroidEffectInitError(e)) {
        _fallbackToPlainAndroidPlayer();
        await _loadAndPlayCurrent(
          startAt: startAt,
          resetRecoveryBudget: resetRecoveryBudget,
          preferStreamOverride: preferStreamOverride,
        );
        return;
      }
      try {
        await _player.stop();
      } catch (_) {}
      _isPlaying = false;
      _playbackError = YouTubeMusicService.formatUserFriendlyError(e);
      _syncAudioHandlerPlayback(ProcessingState.idle);
    } finally {
      if (!_isLoadStale(requestId)) {
        _isLoadingTrack = false;
        _safeNotify();
      }
    }
  }

  /// Automatically re-resolves a fresh stream or alternative video match after a mid-stream error.
  Future<void> _recoverFromStreamError(Track track, Object originalError) async {
    final requestId = _loadRequestId;
    final resumeAt = _position;
    final vid = track.youtubeVideoId;
    debugPrint(
      '[OffbeatPlayer] Auto-recovering ${track.id} (attempt $_autoRecoveryAttempts/$_maxAutoRecoveryAttempts) at $resumeAt: $originalError',
    );
    try {
      await _player.stop();
    } catch (_) {}
    if (vid != null && vid.isNotEmpty) {
      _preloadedStreams.remove(vid);
    }
    await Future<void>.delayed(
      Duration(milliseconds: 500 * _autoRecoveryAttempts),
    );
    if (_isLoadStale(requestId) || currentTrack?.id != track.id) {
      _isRecoveringPlayback = false;
      return;
    }
    await _loadAndPlayCurrent(
      startAt: resumeAt,
      resetRecoveryBudget: false,
    );
  }

  /// Manually retries the current track from its last position with a fresh YouTube resolution.
  Future<void> retryCurrentTrack() async {
    final track = currentTrack;
    if (track == null) return;
    if (_library.offlineMode && !track.isOfflineReady) {
      _playbackError = 'Offline Mode is on — download this track first.';
      _safeNotify();
      return;
    }
    final vid = track.youtubeVideoId;
    if (vid != null && vid.isNotEmpty) {
      _preloadedStreams.remove(vid);
    }
    _youtube.invalidateVisitorData();
    await _loadAndPlayCurrent(startAt: _position);
  }

  /// Triggers `just_audio` playback without awaiting its pause/completion Future.
  void _startPlayback(int requestId) {
    unawaited(
      _player.play().catchError((Object e) {
        if (_isLoadStale(requestId)) return;
        _isPlaying = false;
        _playbackError = YouTubeMusicService.formatUserFriendlyError(e);
        notifyListeners();
      }),
    );
  }

  Future<String> _resolveAndLoadStream(
    Track track, {
    Duration? initialPosition,
    int? requestId,
  }) async {
    final resolved = await _youtube.resolveBestMatch(track);
    if (requestId != null && _isLoadStale(requestId)) {
      return resolved.youtubeVideoId ?? '';
    }
    final primaryId = resolved.youtubeVideoId!;
    _queue[_currentIndex] = resolved;

    try {
      await _loadVideoIdIntoPlayer(
        resolved,
        primaryId,
        initialPosition: initialPosition,
        requestId: requestId,
      );
      return primaryId;
    } catch (primaryError) {
      if (requestId != null && _isLoadStale(requestId)) {
        return primaryId;
      }
      // Try multiple queries & up to 5 alternative YouTube matches if the primary video fails.
      final cleanTitle = track.displayTitle.trim().isNotEmpty
          ? track.displayTitle.trim()
          : track.title.trim();
      final fallbackQueries = <String>{
        '$cleanTitle ${track.artist} audio'.trim(),
        '$cleanTitle ${track.artist}'.trim(),
        cleanTitle,
      };
      final triedIds = <String>{primaryId};
      var triedAlternatives = 0;
      const maxAlternatives = 5;

      for (final query in fallbackQueries) {
        if (triedAlternatives >= maxAlternatives) break;
        if (requestId != null && _isLoadStale(requestId)) {
          return primaryId;
        }
        List<TrackSourceCandidate> candidates = const [];
        try {
          candidates = await _youtube.searchCandidates(
            query,
            expectedTitle: cleanTitle,
            expectedArtist: track.artist,
            expectedDurationSeconds: track.durationSeconds,
            limit: 8,
          );
        } catch (searchErr) {
          debugPrint('[OffbeatPlayer] Fallback search "$query" failed: $searchErr');
          continue;
        }
        for (final cand in candidates) {
          if (requestId != null && _isLoadStale(requestId)) {
            return primaryId;
          }
          if (!triedIds.add(cand.videoId)) continue;
          triedAlternatives++;
          try {
            final fallbackTrack = resolved.copyWith(
              youtubeVideoId: cand.videoId,
              durationSeconds: resolved.durationSeconds > 0
                  ? resolved.durationSeconds
                  : cand.durationSeconds,
            );
            await _loadVideoIdIntoPlayer(
              fallbackTrack,
              cand.videoId,
              initialPosition: initialPosition,
              requestId: requestId,
            );
            // Commit and persist the working source so future plays never hit the dead video again.
            _queue[_currentIndex] = fallbackTrack;
            unawaited(_library.saveRematchedSource(track, cand.videoId));
            return cand.videoId;
          } catch (_) {}
          if (triedAlternatives >= maxAlternatives) break;
        }
      }
      rethrow;
    }
  }

  Future<void> _fadeInVolume(int requestId) async {
    final startVol = effectiveVolume;
    for (var step = 3; step <= 10; step++) {
      await Future<void>.delayed(const Duration(milliseconds: 90));
      if (_isLoadStale(requestId) || !_isPlaying || _inCrossfadeWindow) break;
      if ((effectiveVolume - startVol).abs() > 0.01) break;
      try {
        await _player.setVolume((step / 10).clamp(0.25, 1.0) * effectiveVolume);
      } catch (_) {}
    }
  }

  Future<void> _loadVideoIdIntoPlayer(
    Track baseTrack,
    String videoId, {
    Duration? initialPosition,
    int? requestId,
  }) async {
    final preloaded = _preloadedStreams[videoId];
    if (preloaded != null &&
        DateTime.now().difference(preloaded.cachedAt) < _streamCacheTtl) {
      try {
        _queue[_currentIndex] = baseTrack.copyWith(
          codecLabel: preloaded.codec,
          bitrateKbps: preloaded.kbps,
        );
        final resolvedUrl =
            rewriteWebAudioUrl(preloaded.url, preloaded.headers);
        await _setAudioSourceWithEffectFallback(
          AudioSource.uri(
            Uri.parse(resolvedUrl),
            headers: (kIsWeb || _isWindows) ? null : preloaded.headers,
          ),
          initialPosition: initialPosition,
          timeout: const Duration(seconds: 15),
        );
        return;
      } catch (_) {
        // Preloaded URL expired or became stale; clear and resolve fresh stream URL.
        _preloadedStreams.remove(videoId);
      }
    } else if (preloaded != null) {
      _preloadedStreams.remove(videoId);
    }

    if (requestId != null && _isLoadStale(requestId)) return;

    Future<void> tryPlayStream(ResolvedAudioStream stream) async {
      if (requestId != null && _isLoadStale(requestId)) return;
      final resolvedUrl = rewriteWebAudioUrl(stream.streamUrl, stream.headers);
      final headers = (kIsWeb || _isWindows) ? null : stream.headers;
      await _setAudioSourceWithEffectFallback(
        AudioSource.uri(
          Uri.parse(resolvedUrl),
          headers: headers,
        ),
        initialPosition: initialPosition,
        timeout: const Duration(seconds: 15),
      );
      final updatedTrack = baseTrack.copyWith(
        codecLabel: stream.codecLabel,
        bitrateKbps: stream.bitrateKbps,
      );
      _queue[_currentIndex] = updatedTrack;
    }

    // Windows Media Foundation plays AAC/M4A reliably and without stalling; prefer it over WebM/OPUS on Windows.
    final streamTier = (_isWindows && _library.qualityTier == AudioQualityTier.high)
        ? AudioQualityTier.medium
        : _library.qualityTier;
    final candidates = await _youtube.getAudioStreamCandidates(
      videoId,
      qualityTier: streamTier,
    );

    Object? lastErr;
    var triedAac = false;
    for (final stream in candidates) {
      if (requestId != null && _isLoadStale(requestId)) return;
      if (stream.codecLabel != 'OPUS') triedAac = true;
      try {
        await tryPlayStream(stream);
        _preloadedStreams[videoId] = (
          url: stream.streamUrl,
          headers: stream.headers,
          codec: stream.codecLabel,
          kbps: stream.bitrateKbps,
          cachedAt: DateTime.now(),
        );
        return;
      } catch (e) {
        lastErr = e;
        try {
          await _player.stop();
        } catch (_) {}
      }
    }

    // If only OPUS/WebM candidates were returned and failed to decode, try AAC M4A explicitly.
    if (!triedAac &&
        _library.qualityTier == AudioQualityTier.high &&
        (requestId == null || !_isLoadStale(requestId))) {
      try {
        final aacFallback = await _youtube.getAudioStream(
          videoId,
          qualityTier: AudioQualityTier.medium,
        );
        await tryPlayStream(aacFallback);
        _preloadedStreams[videoId] = (
          url: aacFallback.streamUrl,
          headers: aacFallback.headers,
          codec: aacFallback.codecLabel,
          kbps: aacFallback.bitrateKbps,
          cachedAt: DateTime.now(),
        );
        return;
      } catch (e) {
        lastErr = e;
      }
    }

    throw lastErr ?? StateError('Unable to load audio stream for $videoId');
  }

  Future<void> togglePlayPause() async {
    if (_queue.isEmpty) return;
    if (_isLoadingTrack && _playbackError == null) {
      return;
    }
    if (_restoredSourcePending ||
        _player.processingState == ProcessingState.idle ||
        (_playbackError != null && !_player.playing)) {
      await _loadAndPlayCurrent(startAt: _position);
      return;
    }
    if (_player.processingState == ProcessingState.completed) {
      _scrobbleSubmitted = false;
      _scrobbleStartedAt = DateTime.now();
      _lastStatSecond = -1;
      await _player.seek(Duration.zero);
      unawaited(
        _player.play().catchError((Object e) {
          _isPlaying = false;
          _playbackError = YouTubeMusicService.formatUserFriendlyError(e);
          _safeNotify();
        }),
      );
      return;
    }
    if (_player.playing) {
      _pausedByInterruption = false;
      await _player.pause();
    } else {
      unawaited(
        _player.play().catchError((Object e) {
          _isPlaying = false;
          _playbackError = YouTubeMusicService.formatUserFriendlyError(e);
          _safeNotify();
        }),
      );
    }
  }

  Future<void> seekToFraction(double fraction) async {
    final targetMs = (_duration.inMilliseconds * fraction.clamp(0.0, 1.0)).round();
    await seekTo(Duration(milliseconds: targetMs));
  }

  Future<void> seekTo(Duration target) async {
    final clamped = _duration > Duration.zero
        ? (target < Duration.zero
            ? Duration.zero
            : (target > _duration ? _duration : target))
        : (target < Duration.zero ? Duration.zero : target);
    _position = clamped;
    positionNotifier.value = clamped;
    _updateActiveLyricIndex(clamped);
    if (_inCrossfadeWindow) {
      final cfSec = _library.crossfadeSeconds;
      final remainingMs = (_duration - clamped).inMilliseconds;
      if (cfSec <= 0 || remainingMs > cfSec * 1000) {
        _inCrossfadeWindow = false;
        unawaited(_player.setVolume(effectiveVolume));
      }
    }
    if (!_restoredSourcePending &&
        _player.processingState != ProcessingState.idle) {
      await _player.seek(clamped);
    }
    _syncAudioHandlerPlayback(_player.processingState);
    _syncDiscordPresence();
    unawaited(persistPlaybackSession());
  }

  Future<void> skipNext() async {
    if (_queue.isEmpty) return;
    if (_shuffle && _queue.length > 1) {
      final next = Random().nextInt(_queue.length);
      _currentIndex = next == _currentIndex ? (next + 1) % _queue.length : next;
    } else if (_currentIndex + 1 < _queue.length) {
      _currentIndex++;
    } else if (_repeatMode == OffbeatRepeatMode.all) {
      _currentIndex = 0;
    } else {
      return;
    }
    await _loadAndPlayCurrent();
  }

  Future<void> skipPrevious() async {
    if (_queue.isEmpty) return;
    if (_position.inMilliseconds > 4000) {
      await seekTo(Duration.zero);
      return;
    }
    if (_currentIndex > 0) {
      _currentIndex--;
      await _loadAndPlayCurrent();
    } else if (_repeatMode == OffbeatRepeatMode.all) {
      _currentIndex = _queue.length - 1;
      await _loadAndPlayCurrent();
    } else {
      await seekTo(Duration.zero);
    }
  }

  void toggleShuffle() {
    _shuffle = !_shuffle;
    unawaited(persistPlaybackSession());
    notifyListeners();
  }

  void cycleRepeatMode() {
    final nextIdx = (_repeatMode.index + 1) % OffbeatRepeatMode.values.length;
    _repeatMode = OffbeatRepeatMode.values[nextIdx];
    unawaited(persistPlaybackSession());
    notifyListeners();
  }

  void addToQueue(Track track) {
    _queue.add(_library.enrichTrack(track));
    _syncAudioHandlerMetadata();
    unawaited(persistPlaybackSession());
    _safeNotify();
  }

  void playNext(Track track) {
    final enriched = _library.enrichTrack(track);
    if (_queue.isEmpty) {
      unawaited(playTrack(enriched));
      return;
    }
    final insertAt = (_currentIndex + 1).clamp(0, _queue.length);
    _queue.insert(insertAt, enriched);
    _syncAudioHandlerMetadata();
    unawaited(persistPlaybackSession());
    _safeNotify();
  }

  void clearQueue() {
    if (_queue.isEmpty) return;
    final current = currentTrack;
    if (current != null) {
      _queue = [current];
      _currentIndex = 0;
    } else {
      _queue = [];
      _currentIndex = -1;
    }
    _syncAudioHandlerMetadata();
    _syncAudioHandlerPlayback(_player.processingState);
    unawaited(persistPlaybackSession());
    _safeNotify();
  }

  void removeFromQueue(int index) {
    if (index < 0 || index >= _queue.length || index == _currentIndex) return;
    _queue.removeAt(index);
    if (index < _currentIndex) _currentIndex--;
    _syncAudioHandlerMetadata();
    _syncAudioHandlerPlayback(_player.processingState);
    unawaited(persistPlaybackSession());
    _safeNotify();
  }

  void reorderQueue(int oldIndex, int newIndex) {
    if (oldIndex < 0 || oldIndex >= _queue.length) return;
    if (oldIndex < newIndex) newIndex--;
    if (newIndex < 0 || newIndex >= _queue.length || oldIndex == newIndex) return;
    final item = _queue.removeAt(oldIndex);
    _queue.insert(newIndex, item);
    if (oldIndex == _currentIndex) {
      _currentIndex = newIndex;
    } else if (oldIndex < _currentIndex && newIndex >= _currentIndex) {
      _currentIndex--;
    } else if (oldIndex > _currentIndex && newIndex <= _currentIndex) {
      _currentIndex++;
    }
    _syncAudioHandlerMetadata();
    _syncAudioHandlerPlayback(_player.processingState);
    unawaited(persistPlaybackSession());
    _safeNotify();
  }

  void setSleepTimer(Duration? duration) {
    _sleepTimer?.cancel();
    _sleepAfterCurrentTrack = false;
    _sleepRemaining = duration;
    _safeNotify();
    if (duration == null) return;

    _sleepTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (_disposed) {
        timer.cancel();
        return;
      }
      if (_sleepRemaining == null || _sleepRemaining!.inSeconds <= 1) {
        timer.cancel();
        _sleepRemaining = null;
        _loadRequestId++;
        _isLoadingTrack = false;
        unawaited(_player.pause().catchError((_) {}));
        _safeNotify();
        return;
      }
      _sleepRemaining = _sleepRemaining! - const Duration(seconds: 1);
      _safeNotify();
    });
  }

  void setSleepAfterCurrentTrack(bool enabled) {
    _sleepTimer?.cancel();
    _sleepRemaining = null;
    _sleepAfterCurrentTrack = enabled;
    _safeNotify();
  }

  /// Searches top YT Music audio candidates so user can switch wrong track matches.
  Future<List<TrackSourceCandidate>> fetchSourceCandidates(Track track) {
    if (_library.offlineMode) {
      return Future<List<TrackSourceCandidate>>.error(
        StateError('Offline Mode is on — go online to search alternate sources.'),
      );
    }
    return _youtube.searchCandidates(
      '${track.title} ${track.artist}',
      expectedTitle: track.title,
      expectedArtist: track.artist,
      expectedDurationSeconds: track.durationSeconds,
      limit: 5,
    );
  }

  /// Applies a user-selected YT Music match and replays immediately (bypassing any cached local copy).
  Future<void> switchTrackSource(
    Track track,
    TrackSourceCandidate candidate,
  ) async {
    await _library.saveRematchedSource(track, candidate.videoId);
    final updated = track.copyWith(
      youtubeVideoId: candidate.videoId,
      durationSeconds: candidate.durationSeconds > 0
          ? candidate.durationSeconds
          : track.durationSeconds,
      sourceType: TrackSourceType.ytStream,
      clearLocalPath: true,
    );
    if (currentTrack?.id == track.id) {
      _queue[_currentIndex] = updated;
      await _loadAndPlayCurrent(preferStreamOverride: true);
    }
  }

  Future<void> _handleTrackCompleted() async {
    if (_isHandlingCompletion || _disposed) return;
    _isHandlingCompletion = true;
    try {
      _inCrossfadeWindow = false;
      if (_sleepAfterCurrentTrack) {
        _sleepAfterCurrentTrack = false;
        _isPlaying = false;
        await _player.pause();
        await _player.seek(Duration.zero);
        _safeNotify();
        return;
      }
      if (_repeatMode == OffbeatRepeatMode.one) {
        _scrobbleSubmitted = false;
        _scrobbleStartedAt = DateTime.now();
        _lastStatSecond = -1;
        await _player.setVolume(effectiveVolume);
        await _player.seek(Duration.zero);
        unawaited(_player.play().catchError((_) {}));
        return;
      }
      await skipNext();
    } finally {
      _isHandlingCompletion = false;
    }
  }

  Future<void> _loadLyrics(Track track, {required int requestId}) async {
    if (_library.offlineMode &&
        (track.cachedLyricsLrc == null || track.cachedLyricsLrc!.isEmpty)) {
      return;
    }
    try {
      final result = await _lyricsService.fetchLyrics(track);
      if (!_isLoadStale(requestId) && currentTrack?.id == track.id) {
        _romanizedLyrics = result.lines;
        _originalLyrics = result.originalLines;
        _hasAlternateScript = result.hasAlternateScript;
        _updateActiveLyricIndex(_position);
        _safeNotify();
      }
    } catch (_) {}
  }

  Future<void> _loadSponsorBlock(String videoId, {required int requestId}) async {
    try {
      final segments = await _sponsorBlock.fetchMusicSkipSegments(videoId);
      if (!_isLoadStale(requestId) &&
          _library.sponsorBlockEnabled &&
          currentTrack?.youtubeVideoId == videoId) {
        _skipSegments = segments;
      }
    } catch (_) {}
  }

  void _checkSponsorBlockSkip(Duration pos) {
    if (!_library.sponsorBlockEnabled ||
        _skipSegments.isEmpty ||
        _sponsorBlockSeekInFlight) {
      return;
    }
    final sec = pos.inMilliseconds / 1000.0;
    for (final seg in _skipSegments) {
      if (sec >= seg.startSec && sec < seg.endSec - 0.5) {
        _sponsorBlockSeekInFlight = true;
        final target = Duration(milliseconds: (seg.endSec * 1000).round());
        _position = target;
        positionNotifier.value = target;
        unawaited(
          _player.seek(target).catchError((_) {}).whenComplete(() {
            _sponsorBlockSeekInFlight = false;
          }),
        );
        break;
      }
    }
  }

  void _scheduleBackgroundPrefetch(int requestId) {
    _preloadTimer?.cancel();
    _autoRadioTimer?.cancel();
    _preloadTimer = Timer(const Duration(seconds: 4), () {
      if (_isLoadStale(requestId)) return;
      unawaited(_preloadNextTrack(requestId));
    });
    _autoRadioTimer = Timer(const Duration(seconds: 2), () {
      if (_isLoadStale(requestId)) return;
      unawaited(_fillAutoRadioIfNeeded(requestId));
    });
  }

  Future<void> _preloadNextTrack(int requestId) async {
    if (_currentIndex + 1 >= _queue.length) return;
    if (_library.hasActiveDownloads || _library.offlineMode) return;
    final next = _library.enrichTrack(_queue[_currentIndex + 1]);
    if (next.isOfflineReady) return;
    try {
      final resolved = await _youtube.resolveBestMatch(next);
      if (_isLoadStale(requestId)) return;
      final vid = resolved.youtubeVideoId;
      if (vid == null) return;
      final existing = _preloadedStreams[vid];
      if (existing != null &&
          DateTime.now().difference(existing.cachedAt) < _streamCacheTtl) {
        return;
      }
      final streamTier =
          (_isWindows && _library.qualityTier == AudioQualityTier.high)
              ? AudioQualityTier.medium
              : _library.qualityTier;
      final stream = await _youtube.getAudioStream(
        vid,
        qualityTier: streamTier,
      );
      if (_isLoadStale(requestId)) return;
      if (_preloadedStreams.length >= 20) {
        _preloadedStreams.remove(_preloadedStreams.keys.first);
      }
      _preloadedStreams[vid] = (
        url: stream.streamUrl,
        headers: stream.headers,
        codec: stream.codecLabel,
        kbps: stream.bitrateKbps,
        cachedAt: DateTime.now(),
      );
    } catch (_) {}
  }

  Future<void> _fillAutoRadioIfNeeded(int requestId) async {
    if (!_library.autoRadio || _library.offlineMode) return;
    if (_currentIndex < _queue.length - 1) return;
    final vid = currentTrack?.youtubeVideoId;
    if (vid == null || vid.isEmpty) return;
    try {
      final related = await _youtube.fetchRelatedTracks(vid, limit: 5);
      if (_isLoadStale(requestId) ||
          !_library.autoRadio ||
          _library.offlineMode) {
        return;
      }
      final existingIds = _queue.map((t) => t.id).toSet();
      final fresh = related.where((t) => !existingIds.contains(t.id)).toList();
      if (fresh.isNotEmpty) {
        _queue.addAll(fresh);
        _syncAudioHandlerMetadata();
        unawaited(persistPlaybackSession());
        _safeNotify();
      }
    } catch (_) {}
  }

  @override
  void dispose() {
    _disposed = true;
    _loadRequestId++;
    _library.removeListener(_libraryListener);
    _discordRpc.dispose();
    unawaited(persistPlaybackSession());
    _sleepTimer?.cancel();
    _preloadTimer?.cancel();
    _autoRadioTimer?.cancel();
    unawaited(_becomingNoisySub?.cancel());
    unawaited(_interruptionSub?.cancel());
    if (_isWindows) {
      try {
        _windowsDesktopChannel.setMethodCallHandler(null);
      } catch (_) {}
    }
    if (_isAndroid) {
      try {
        _widgetActionsChannel.setMethodCallHandler(null);
        _audioFxChannel.setMethodCallHandler(null);
      } catch (_) {}
    }
    final handler = offbeatAudioHandler;
    if (handler != null) {
      handler.onPlayRequested = null;
      handler.onPauseRequested = null;
      handler.onSkipNextRequested = null;
      handler.onSkipPreviousRequested = null;
      handler.onSeekRequested = null;
      handler.onStopRequested = null;
      handler.onTaskRemovedRequested = null;
      handler.onGetChildrenRequested = null;
      handler.onPlayFromMediaIdRequested = null;
      handler.onSearchRequested = null;
    }
    for (final sub in _playerSubscriptions) {
      unawaited(sub.cancel());
    }
    _playerSubscriptions.clear();
    positionNotifier.dispose();
    activeLyricIndexNotifier.dispose();
    _playerInstance?.dispose();
    super.dispose();
  }
}
