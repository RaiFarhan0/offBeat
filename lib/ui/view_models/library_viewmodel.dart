import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart' show ThemeMode;

import '../../data/services/cloud_sync_service.dart';
import '../../data/services/lastfm_service.dart';
import '../../data/services/local_storage_service.dart';
import '../../data/services/lyrics_service.dart';
import '../../data/services/multi_platform_import_service.dart';
import '../../data/services/platform_file_helper.dart';
import '../../data/services/spotify_import_service.dart';
import '../../data/services/youtube_music_service.dart';
import '../../domain/models/playlist.dart';
import '../../domain/models/smart_playlist.dart';
import '../../domain/models/sync_state.dart';
import '../../domain/models/track.dart';

/// Sorting modes for playlist and Liked Songs views (matches Meld `SpotifyTrackSort`).
enum PlaylistTrackSort {
  defaultOrder('Default'),
  title('Title'),
  artist('Artist'),
  album('Album'),
  duration('Duration'),
  dateAdded('Date Added');

  const PlaylistTrackSort(this.label);
  final String label;
}

/// Central state manager for playlists, Spotify import, offline downloads, and cloud sync.
class LibraryViewModel extends ChangeNotifier {
  LibraryViewModel({
    required LocalStorageService storage,
    required SpotifyImportService spotify,
    required YouTubeMusicService youtube,
    required LyricsService lyrics,
    required CloudSyncService cloudSync,
    LastFmService? lastFm,
    MultiPlatformImportService? multiImporter,
  })  : _storage = storage,
        _spotify = spotify,
        _youtube = youtube,
        _lyrics = lyrics,
        _cloudSync = cloudSync,
        _lastFm = lastFm ?? LastFmService(),
        _multiImporter = multiImporter ?? MultiPlatformImportService();

  final LocalStorageService _storage;
  LocalStorageService get storage => _storage;
  final SpotifyImportService _spotify;
  final YouTubeMusicService _youtube;
  final LyricsService _lyrics;
  final CloudSyncService _cloudSync;
  final LastFmService _lastFm;
  final MultiPlatformImportService _multiImporter;

  bool _isInitialized = false;
  bool get isInitialized => _isInitialized;
  bool _disposed = false;

  bool _onboardingDone = false;
  bool get onboardingDone => _onboardingDone;

  ThemeMode _themeMode = ThemeMode.system;
  ThemeMode get themeMode => _themeMode;

  bool get isDarkMode => switch (_themeMode) {
        ThemeMode.dark => true,
        ThemeMode.light => false,
        ThemeMode.system =>
          PlatformDispatcher.instance.platformBrightness == Brightness.dark,
      };

  bool _offlineMode = false;
  bool get offlineMode => _offlineMode;

  bool _wifiOnly = true;
  bool get wifiOnly => _wifiOnly;

  bool _autoRadio = true;
  bool get autoRadio => _autoRadio;

  bool _sponsorBlockEnabled = true;
  bool get sponsorBlockEnabled => _sponsorBlockEnabled;

  AudioQualityTier _qualityTier = AudioQualityTier.medium;
  AudioQualityTier get qualityTier => _qualityTier;

  bool _dynamicAccentEnabled = true;
  bool get dynamicAccentEnabled => _dynamicAccentEnabled;

  double _playbackSpeed = 1.0;
  double get playbackSpeed => _playbackSpeed;

  bool _normalizationEnabled = true;
  bool get normalizationEnabled => _normalizationEnabled;

  bool _equalizerEnabled = false;
  bool get equalizerEnabled => _equalizerEnabled;

  String _equalizerPreset = 'Flat';
  String get equalizerPreset => _equalizerPreset;

  int _crossfadeSeconds = 0;
  int get crossfadeSeconds => _crossfadeSeconds;

  bool _slowedReverb = false;
  bool get slowedReverb => _slowedReverb;

  int _lyricsOffsetMs = 0;
  int get lyricsOffsetMs => _lyricsOffsetMs;

  bool _preferOriginalLyrics = false;
  bool get preferOriginalLyrics => _preferOriginalLyrics;

  Map<String, dynamic> _playStats = {
    'totalSeconds': 0,
    'totalPlays': 0,
    'artistCounts': <String, int>{},
    'trackCounts': <String, dynamic>{},
    'hourBuckets': <String, int>{},
  };
  int get totalListeningSeconds => (_playStats['totalSeconds'] as num?)?.toInt() ?? 0;
  int get totalPlaysCount => (_playStats['totalPlays'] as num?)?.toInt() ?? 0;

  List<({String artist, int count})> get topStatArtists {
    final map = (_playStats['artistCounts'] as Map?) ?? const {};
    final merged = <String, ({String label, int count})>{};
    for (final e in map.entries) {
      final count = (e.value as num?)?.toInt() ?? 0;
      if (count <= 0) continue;
      final label = e.key.toString().trim();
      if (label.isEmpty) continue;
      final key = label.toLowerCase();
      final prev = merged[key];
      if (prev == null) {
        merged[key] = (label: label, count: count);
      } else {
        merged[key] = (label: prev.label, count: prev.count + count);
      }
    }
    final list = merged.values
        .map((v) => (artist: v.label, count: v.count))
        .toList()
      ..sort((a, b) => b.count.compareTo(a.count));
    return list.take(8).toList();
  }

  List<({String trackId, String title, String artist, int count})> get topStatTracks {
    final map = (_playStats['trackCounts'] as Map?) ?? const {};
    final list = map.entries
        .where((e) => e.value is Map)
        .map((e) {
          final m = e.value as Map;
          return (
            trackId: e.key.toString(),
            title: m['title']?.toString() ?? 'Track',
            artist: m['artist']?.toString() ?? 'Artist',
            count: (m['count'] as num?)?.toInt() ?? 0,
          );
        })
        .where((e) => e.count > 0)
        .toList()
      ..sort((a, b) => b.count.compareTo(a.count));
    return list.take(10).toList();
  }

  Map<int, int> get listeningHourBuckets {
    final raw = (_playStats['hourBuckets'] as Map?) ?? const {};
    final result = <int, int>{};
    for (final entry in raw.entries) {
      final h = int.tryParse(entry.key.toString());
      if (h != null) result[h] = (entry.value as num?)?.toInt() ?? 0;
    }
    return result;
  }

  bool _batchDownloadCancelled = false;
  bool _autoDownloadInFlight = false;
  bool _isFlushingPendingLikes = false;
  int _spotifySessionEpoch = 0;
  int _activeDownloads = 0;
  static const int _maxConcurrentDownloads = 2;
  final List<Completer<void>> _downloadWaiters = [];
  final Map<String, Track> _queuedDownloadTrackMap = {};
  final Map<String, AudioQualityTier?> _queuedDownloadTierMap = {};
  final Set<String> _cancelledDownloadIds = <String>{};
  Map<String, Map<String, dynamic>> _spotifyAlbumCache = {};

  bool get hasActiveDownloads => _downloadTasks.values.any(
        (t) => t.status == DownloadStatus.downloading,
      );

  Future<void> _acquireDownloadSlot() async {
    if (_activeDownloads < _maxConcurrentDownloads) {
      _activeDownloads++;
      return;
    }
    final waiter = Completer<void>();
    _downloadWaiters.add(waiter);
    await waiter.future;
  }

  void _releaseDownloadSlot() {
    if (_downloadWaiters.isNotEmpty) {
      final next = _downloadWaiters.removeAt(0);
      next.complete();
    } else if (_activeDownloads > 0) {
      _activeDownloads--;
    }
  }

  String _lastFmApiKey = '';
  String _lastFmApiSecret = '';
  String _lastFmSessionKey = '';
  String _lastFmUsername = '';
  String get lastFmUsername => _lastFmUsername;
  bool get isLastFmConnected =>
      _lastFmApiKey.isNotEmpty &&
      _lastFmApiSecret.isNotEmpty &&
      _lastFmSessionKey.isNotEmpty;

  List<OffbeatPlaylist> _playlists = [];
  List<OffbeatPlaylist> get playlists => List.unmodifiable(_playlists);

  List<SmartPlaylist> _smartPlaylists = [];
  List<SmartPlaylist> get smartPlaylists => List.unmodifiable(_smartPlaylists);

  Set<String> _likedIds = {};
  Set<String> get likedIds => Set.unmodifiable(_likedIds);

  List<Track> _downloadedTracks = [];
  List<Track> get downloadedTracks => List.unmodifiable(_downloadedTracks);
  final Map<String, Track> _downloadedById = {};
  List<Track>? _cachedAllTracks;
  int _pendingListeningSeconds = 0;

  void _rebuildDownloadedIndex() {
    _downloadedById
      ..clear()
      ..addEntries(_downloadedTracks.map((t) => MapEntry(t.id, t)));
    _cachedAllTracks = null;
  }

  void _invalidateTrackCache() {
    _cachedAllTracks = null;
  }

  /// Returns whether [trackId] has a downloaded offline copy indexed locally.
  bool isTrackOffline(String trackId) {
    final d = _downloadedById[trackId];
    return d != null && d.isOfflineReady;
  }

  /// Counts offline-ready tracks in [playlist] using the live downloaded index.
  int offlineCountForPlaylist(OffbeatPlaylist playlist) {
    var count = 0;
    for (final t in playlist.tracks) {
      if (t.isOfflineReady || isTrackOffline(t.id)) {
        count++;
      }
    }
    return count;
  }

  List<Track> _localTracks = [];
  List<Track> get localTracks => List.unmodifiable(_localTracks);

  List<Track> _recentTracks = [];
  List<Track> get recentTracks => List.unmodifiable(_recentTracks);

  Map<String, String> _rematchedSources = {};
  Map<String, String> get rematchedSources => Map.unmodifiable(_rematchedSources);

  final Map<String, DownloadTaskItem> _downloadTasks = {};
  List<DownloadTaskItem> get downloadTasks =>
      _downloadTasks.values.toList(growable: false);

  SyncDeviceState _syncState = const SyncDeviceState();
  SyncDeviceState get syncState => _syncState;

  String _spotifyClientId = '';
  String get spotifyClientId => _spotifyClientId;

  SpotifyWebSession? _spotifySession;
  SpotifyWebSession? get spotifySession => _spotifySession;
  bool get isSpotifyConnected =>
      _spotifySession != null && _spotifySession!.hasSession;
  bool _spotifySessionExpired = false;
  bool get spotifySessionExpired => _spotifySessionExpired;
  bool _isSyncingSpotify = false;
  bool get isSyncingSpotify => _isSyncingSpotify;
  List<Track> _spotifyLikedTracks = [];
  List<Track> get spotifyLikedTracks => List.unmodifiable(_spotifyLikedTracks);
  List<SpotifyPlaylistFolder> _spotifyFolders = [];
  List<SpotifyPlaylistFolder> get spotifyFolders =>
      List.unmodifiable(_spotifyFolders);
  List<SpotifyHomeCardItem> _spotifySavedAlbums = [];
  List<SpotifyHomeCardItem> get spotifySavedAlbums =>
      List.unmodifiable(_spotifySavedAlbums);
  List<SpotifyHomeCardItem> _spotifyFollowedArtists = [];
  List<SpotifyHomeCardItem> get spotifyFollowedArtists =>
      List.unmodifiable(_spotifyFollowedArtists);

  List<SpotifyHomeCardItem> _speedDialPins = [];
  List<SpotifyHomeCardItem> get speedDialPins =>
      List.unmodifiable(_speedDialPins);
  Map<String, String> _playlistSorts = {};
  Map<String, bool> _pendingSpotifyLikes = {};
  int get pendingSpotifyLikesCount => _pendingSpotifyLikes.length;
  bool _autoDownloadLiked = false;
  bool get autoDownloadLiked => _autoDownloadLiked;

  String _discordToken = '';
  String get discordToken => _discordToken;
  bool _discordRpcEnabled = false;
  bool get discordRpcEnabled => _discordRpcEnabled;
  bool get isDiscordConfigured => _discordRpcEnabled && _discordToken.isNotEmpty;

  SpotifyTimeRange _spotifyTopRange = SpotifyTimeRange.mediumTerm;
  SpotifyTimeRange get spotifyTopRange => _spotifyTopRange;
  List<Track> _spotifyTopTracks = const [];
  List<Track> get spotifyTopTracks => List.unmodifiable(_spotifyTopTracks);
  List<SpotifyHomeCardItem> _spotifyTopArtists = const [];
  List<SpotifyHomeCardItem> get spotifyTopArtists =>
      List.unmodifiable(_spotifyTopArtists);
  bool _loadingSpotifyTop = false;
  bool get loadingSpotifyTop => _loadingSpotifyTop;
  String? _spotifyTopError;
  String? get spotifyTopError => _spotifyTopError;

  SpotifyHomeFeedData? _spotifyHomeFeed;
  SpotifyHomeFeedData? get spotifyHomeFeed => _spotifyHomeFeed;
  List<SpotifyHomeCategory> _spotifyHomeCategories = const [];
  List<SpotifyHomeCategory> get spotifyHomeCategories =>
      List.unmodifiable(_spotifyHomeCategories);
  String? _selectedHomeCategoryUri;
  String? get selectedHomeCategoryUri => _selectedHomeCategoryUri;
  bool _loadingSpotifyHome = false;
  bool get loadingSpotifyHome => _loadingSpotifyHome;
  String? _spotifyHomeError;
  String? get spotifyHomeError => _spotifyHomeError;

  String _supabaseUrl = '';
  String get supabaseUrl => _supabaseUrl;

  String _supabaseAnonKey = '';
  String get supabaseAnonKey => _supabaseAnonKey;

  bool _cloudSyncInFlight = false;
  String? _lastAutoHandoffTrackId;
  int _lastAutoHandoffPos = -1;
  DateTime? _lastAutoHandoffSentAt;

  String get localDeviceName =>
      kIsWeb ? 'WEB' : defaultTargetPlatform.name.toUpperCase();

  /// Returns whether local playback state should replace the remote cloud handoff.
  @visibleForTesting
  static bool shouldUseLocalHandoff({
    required Track? localTrack,
    required DateTime? localPlaybackAt,
    required SyncDeviceState? remoteState,
  }) {
    if (localTrack == null) return false;
    if (remoteState == null || !remoteState.hasHandoff) return true;
    if (localPlaybackAt == null) return false;
    final remoteAt = remoteState.lastSyncedAt;
    if (remoteAt == null) return true;
    return localPlaybackAt.toUtc().isAfter(remoteAt.toUtc());
  }

  bool _isBusy = false;
  bool get isBusy => _isBusy;

  String? _statusMessage;
  String? get statusMessage => _statusMessage;

  int get totalDownloadedBytes =>
      _downloadedTracks.fold(0, (sum, t) => sum + t.fileSizeBytes);

  String get formattedStorageUsed {
    final mb = totalDownloadedBytes / (1024 * 1024);
    if (mb >= 1024) {
      return '${(mb / 1024).toStringAsFixed(2)} GB';
    }
    return '${mb.toStringAsFixed(1)} MB';
  }

  /// Combines all known tracks deduplicated by ID and enriched with offline/liked status.
  List<Track> get allTracks {
    final cached = _cachedAllTracks;
    if (cached != null) return cached;
    final map = <String, Track>{};
    for (final p in _playlists) {
      for (final t in p.tracks) {
        map[t.id] = _enrichTrack(t);
      }
    }
    for (final t in _recentTracks) {
      map.putIfAbsent(t.id, () => _enrichTrack(t));
    }
    for (final t in _spotifyLikedTracks) {
      map.putIfAbsent(t.id, () => _enrichTrack(t));
    }
    for (final t in _downloadedTracks) {
      final existing = map[t.id];
      if (existing != null) {
        map[t.id] = _enrichTrack(existing);
      } else {
        map[t.id] = _enrichTrack(t);
      }
    }
    for (final t in _localTracks) {
      map[t.id] = _enrichTrack(t);
    }
    final result = List<Track>.unmodifiable(map.values);
    _cachedAllTracks = result;
    return result;
  }

  List<Track> get likedTracks =>
      allTracks.where((t) => _likedIds.contains(t.id)).toList();

  Future<void> initialize() async {
    _onboardingDone = await _storage.isOnboardingDone();
    final savedThemeMode = await _storage.loadThemeMode();
    _themeMode = switch (savedThemeMode) {
      'dark' => ThemeMode.dark,
      'light' => ThemeMode.light,
      _ => ThemeMode.system,
    };
    _offlineMode = await _storage.loadOfflineMode();
    _wifiOnly = await _storage.loadWifiOnly();
    _autoRadio = await _storage.loadAutoRadio();
    _sponsorBlockEnabled = await _storage.loadSponsorBlock();
    _qualityTier = await _storage.loadQualityTier();
    _dynamicAccentEnabled = await _storage.loadDynamicAccent();
    _playbackSpeed = await _storage.loadPlaybackSpeed();
    _normalizationEnabled = await _storage.loadNormalization();
    _equalizerEnabled = await _storage.loadEqEnabled();
    _equalizerPreset = await _storage.loadEqPreset();
    _crossfadeSeconds = await _storage.loadCrossfadeSeconds();
    _slowedReverb = await _storage.loadSlowedReverb();
    _lyricsOffsetMs = await _storage.loadLyricsOffsetMs();
    _preferOriginalLyrics = await _storage.loadPreferOriginalLyrics();
    _playStats = await _storage.loadPlayStats();
    final lfm = await _storage.loadLastFmConfig();
    _lastFmApiKey = lfm.apiKey;
    _lastFmApiSecret = lfm.apiSecret;
    _lastFmSessionKey = lfm.sessionKey;
    _lastFmUsername = lfm.username;
    _playlists = List<OffbeatPlaylist>.of(await _storage.loadPlaylists());
    _smartPlaylists = List<SmartPlaylist>.of(await _storage.loadSmartPlaylists());
    _likedIds = Set<String>.of(await _storage.loadLikedIds());
    _downloadedTracks = List<Track>.of(await _storage.loadDownloadedTracks());
    _rebuildDownloadedIndex();
    _localTracks = List<Track>.of(await _storage.loadLocalTracks());
    _recentTracks = List<Track>.of(await _storage.loadRecentTracks());
    _rematchedSources = Map<String, String>.of(await _storage.loadRematchedSources());
    _invalidateTrackCache();
    _syncState = await _storage.loadSyncState();
    _spotifyClientId = await _storage.loadSpotifyClientId();
    _spotifySession = await _storage.loadSpotifyWebSession();
    _spotifyLikedTracks =
        List<Track>.of(await _storage.loadSpotifyLikedTracks());
    _spotifyFolders =
        List<SpotifyPlaylistFolder>.of(await _storage.loadSpotifyFolders());
    _spotifySavedAlbums =
        List<SpotifyHomeCardItem>.of(await _storage.loadSpotifySavedAlbums());
    _spotifyAlbumCache =
        Map<String, Map<String, dynamic>>.of(await _storage.loadSpotifyAlbumCache());
    _spotifyFollowedArtists = List<SpotifyHomeCardItem>.of(
      await _storage.loadSpotifyFollowedArtists(),
    );
    _speedDialPins =
        List<SpotifyHomeCardItem>.of(await _storage.loadSpeedDialPins());
    _playlistSorts = Map<String, String>.of(await _storage.loadPlaylistSorts());
    _pendingSpotifyLikes =
        Map<String, bool>.of(await _storage.loadPendingSpotifyLikes());
    _autoDownloadLiked = await _storage.loadAutoDownloadLiked();
    _discordToken = await _storage.loadDiscordToken();
    _discordRpcEnabled = await _storage.loadDiscordRpcEnabled();

    final sb = await _storage.loadSupabaseConfig();
    _supabaseUrl = sb.url;
    _supabaseAnonKey = sb.anonKey;
    if (_supabaseUrl.isNotEmpty && _supabaseAnonKey.isNotEmpty) {
      try {
        await _cloudSync.initialize(
          supabaseUrl: _supabaseUrl,
          anonKey: _supabaseAnonKey,
        );
      } catch (_) {}
    }

    final hadLegacyStarter =
        _playlists.any((p) => p.id == 'offbeat_starter_mix' && p.tracks.every((t) => t.id.startsWith('sp_starter_')));
    if (hadLegacyStarter) {
      _playlists = _playlists
          .where((p) => !(p.id == 'offbeat_starter_mix' && p.tracks.every((t) => t.id.startsWith('sp_starter_'))))
          .toList();
      _invalidateTrackCache();
      await _storage.savePlaylists(_playlists);
    }
    if (_playlists.isNotEmpty) {
      await _sanitizePlaylistTrackArtwork();
    }

    _isInitialized = true;
    notifyListeners();
    if (PlatformFileHelper.supportsLocalFilesystem) {
      unawaited(PlatformFileHelper.cleanupPartialDownloads());
      unawaited(_reconcileDownloadedFilesInBackground());
    }
    if (!_offlineMode) {
      unawaited(_hydrateLibraryArtworkInBackground());
    }
    if (isSpotifyConnected && !_offlineMode) {
      unawaited(syncSpotifyLibrary(silent: true));
      unawaited(loadSpotifyHomeFeed());
    }
    if (_cloudSync.isInitialized && _cloudSync.currentUser != null && !_offlineMode) {
      unawaited(pullCloudSnapshot(silent: true));
    }
  }

  /// Drops ghost offline entries whose files no longer exist on disk.
  Future<void> _reconcileDownloadedFilesInBackground() async {
    if (!PlatformFileHelper.supportsLocalFilesystem || _disposed) return;
    final current = List<Track>.of(_downloadedTracks);
    if (current.isEmpty) return;
    final missingIds = <String>{};
    for (final t in current) {
      if (_disposed) return;
      final path = t.localPath;
      if (path == null || path.isEmpty || !await PlatformFileHelper.fileExists(path)) {
        missingIds.add(t.id);
      }
    }
    if (missingIds.isEmpty || _disposed) return;
    _downloadedTracks.removeWhere((t) => missingIds.contains(t.id));
    _rebuildDownloadedIndex();
    await _storage.saveDownloadedTracks(_downloadedTracks);
    if (!_disposed) notifyListeners();
  }

  /// Removes legacy playlist-cover artwork mistakenly assigned to individual tracks
  /// while preserving `spotifyItemUid` and `addedAtIso`.
  Future<void> _sanitizePlaylistTrackArtwork() async {
    var playlistsChanged = false;
    var recentChanged = false;
    final playlistCovers = _playlists
        .map((p) => p.artworkUrl)
        .whereType<String>()
        .where((u) => u.isNotEmpty)
        .toSet();

    if (playlistCovers.isEmpty) return;

    _playlists = _playlists.map((pl) {
      final cover = pl.artworkUrl;
      if (cover == null || cover.isEmpty || pl.tracks.length < 2) return pl;
      // Only strip if the same cover URL was stamped onto multiple tracks.
      final matchingCount = pl.tracks.where((t) => t.artworkUrl == cover).length;
      if (matchingCount < 2) return pl;
      var plChanged = false;
      final cleaned = pl.tracks.map((t) {
        if (t.artworkUrl == cover) {
          plChanged = true;
          playlistsChanged = true;
          final ytThumb = t.youtubeVideoId != null
              ? 'https://i.ytimg.com/vi/${t.youtubeVideoId}/hqdefault.jpg'
              : null;
          return t.copyWith(
            artworkUrl: ytThumb,
            clearArtworkUrl: ytThumb == null,
          );
        }
        return t;
      }).toList();
      return plChanged ? pl.copyWith(tracks: cleaned) : pl;
    }).toList();

    _recentTracks = _recentTracks.map((t) {
      if (t.artworkUrl != null && playlistCovers.contains(t.artworkUrl)) {
        recentChanged = true;
        final ytThumb = t.youtubeVideoId != null
            ? 'https://i.ytimg.com/vi/${t.youtubeVideoId}/hqdefault.jpg'
            : null;
        return t.copyWith(
          artworkUrl: ytThumb,
          clearArtworkUrl: ytThumb == null,
        );
      }
      return t;
    }).toList();

    if (playlistsChanged || recentChanged) {
      _invalidateTrackCache();
      if (playlistsChanged) await _storage.savePlaylists(_playlists);
      if (recentChanged) await _storage.saveRecentTracks(_recentTracks);
    }
  }

  Future<void> _hydrateLibraryArtworkInBackground() async {
    if (_offlineMode) return;
    try {
      final snapshot = List<OffbeatPlaylist>.of(_playlists);
      final discoveredArt = <String, String>{};
      for (final pl in snapshot) {
        if (_offlineMode) return;
        final hydrated = await _spotify.hydrateTracksArtwork(pl.tracks, maxCount: 25);
        for (var i = 0; i < hydrated.length; i++) {
          final art = hydrated[i].artworkUrl;
          if (art != null && art.isNotEmpty && art != pl.tracks[i].artworkUrl) {
            discoveredArt[hydrated[i].id] = art;
          }
        }
      }
      if (discoveredArt.isEmpty) return;
      // Merge only discovered artwork into the LIVE _playlists so concurrent edits are preserved.
      var anyApplied = false;
      _playlists = _playlists.map((pl) {
        var plChanged = false;
        final nextTracks = pl.tracks.map((t) {
          final newArt = discoveredArt[t.id];
          if (newArt != null && (t.artworkUrl == null || t.artworkUrl!.isEmpty)) {
            plChanged = true;
            anyApplied = true;
            return t.copyWith(artworkUrl: newArt);
          }
          return t;
        }).toList();
        return plChanged ? pl.copyWith(tracks: nextTracks) : pl;
      }).toList();
      if (anyApplied) {
        _invalidateTrackCache();
        await _storage.savePlaylists(_playlists);
        notifyListeners();
      }
    } catch (_) {}
  }

  Track enrichTrack(Track track) => _enrichTrack(track);

  Track _enrichTrack(Track track) {
    final downloaded = _downloadedById[track.id];
    final rematchedId = _rematchedSources[track.id];
    // `_likedIds` is the single source of truth so unliking works even if stale snapshots had isLiked: true.
    final liked = _likedIds.contains(track.id);
    if (downloaded == null && rematchedId == null && track.isLiked == liked) {
      return track;
    }
    return track.copyWith(
      youtubeVideoId: rematchedId ?? downloaded?.youtubeVideoId ?? track.youtubeVideoId,
      localPath: downloaded?.localPath ?? track.localPath,
      sourceType: downloaded != null ? TrackSourceType.offline : track.sourceType,
      codecLabel: downloaded?.codecLabel ?? track.codecLabel,
      bitrateKbps: downloaded?.bitrateKbps ?? track.bitrateKbps,
      fileSizeBytes: downloaded?.fileSizeBytes ?? track.fileSizeBytes,
      cachedLyricsLrc: downloaded?.cachedLyricsLrc ?? track.cachedLyricsLrc,
      isLiked: liked,
    );
  }

  Future<void> completeOnboarding() async {
    _onboardingDone = true;
    await _storage.setOnboardingDone(true);
    notifyListeners();
  }

  Future<void> setThemeMode(ThemeMode mode) async {
    _themeMode = mode;
    final raw = switch (mode) {
      ThemeMode.dark => 'dark',
      ThemeMode.light => 'light',
      ThemeMode.system => 'system',
    };
    await _storage.saveThemeMode(raw);
    if (mode != ThemeMode.system) {
      await _storage.saveDarkMode(mode == ThemeMode.dark);
    }
    notifyListeners();
  }

  Future<void> setDarkMode(bool value) =>
      setThemeMode(value ? ThemeMode.dark : ThemeMode.light);

  Future<void> setOfflineMode(bool value) async {
    final wasOffline = _offlineMode;
    _offlineMode = value;
    if (value) {
      _batchDownloadCancelled = true;
    }
    await _storage.saveOfflineMode(value);
    notifyListeners();
    if (wasOffline && !value) {
      // Trigger automatic recovery when coming back online.
      if (isSpotifyConnected) {
        unawaited(_flushPendingSpotifyLikes());
        unawaited(loadSpotifyHomeFeed());
      }
      unawaited(_hydrateLibraryArtworkInBackground());
      unawaited(_autoDownloadPinnedCollectionsInBackground());
      if (_cloudSync.isInitialized && _cloudSync.currentUser != null) {
        unawaited(pullCloudSnapshot(silent: true));
      }
    }
  }

  Future<void> setWifiOnly(bool value) async {
    _wifiOnly = value;
    await _storage.saveWifiOnly(value);
    notifyListeners();
  }

  Future<void> setAutoRadio(bool value) async {
    _autoRadio = value;
    await _storage.saveAutoRadio(value);
    notifyListeners();
  }

  Future<void> setSponsorBlock(bool value) async {
    _sponsorBlockEnabled = value;
    await _storage.saveSponsorBlock(value);
    notifyListeners();
  }

  Future<void> setQualityTier(AudioQualityTier tier) async {
    _qualityTier = tier;
    await _storage.saveQualityTier(tier);
    notifyListeners();
  }

  Future<void> setDynamicAccent(bool value) async {
    _dynamicAccentEnabled = value;
    await _storage.saveDynamicAccent(value);
    notifyListeners();
  }

  Future<void> setPlaybackSpeed(double speed) async {
    _playbackSpeed = speed.clamp(0.5, 2.0);
    await _storage.savePlaybackSpeed(_playbackSpeed);
    notifyListeners();
  }

  Future<void> setNormalizationEnabled(bool value) async {
    _normalizationEnabled = value;
    await _storage.saveNormalization(value);
    notifyListeners();
  }

  Future<void> setEqualizerEnabled(bool value) async {
    _equalizerEnabled = value;
    await _storage.saveEqEnabled(value);
    notifyListeners();
  }

  Future<void> setEqualizerPreset(String preset) async {
    _equalizerPreset = preset;
    await _storage.saveEqPreset(preset);
    notifyListeners();
  }

  Future<void> setCrossfadeSeconds(int seconds) async {
    _crossfadeSeconds = seconds.clamp(0, 6);
    await _storage.saveCrossfadeSeconds(_crossfadeSeconds);
    notifyListeners();
  }

  Future<void> setSlowedReverb(bool enabled) async {
    _slowedReverb = enabled;
    await _storage.saveSlowedReverb(enabled);
    notifyListeners();
  }

  Future<void> setLyricsOffsetMs(int ms) async {
    _lyricsOffsetMs = ms.clamp(-5000, 5000);
    await _storage.saveLyricsOffsetMs(_lyricsOffsetMs);
    notifyListeners();
  }

  Future<void> setPreferOriginalLyrics(bool value) async {
    _preferOriginalLyrics = value;
    await _storage.savePreferOriginalLyrics(value);
    notifyListeners();
  }

  Future<void> signInLastFm({
    required String apiKey,
    required String apiSecret,
    required String username,
    required String password,
  }) async {
    final res = await _lastFm.signIn(
      apiKey: apiKey,
      apiSecret: apiSecret,
      username: username,
      password: password,
    );
    _lastFmApiKey = apiKey.trim();
    _lastFmApiSecret = apiSecret.trim();
    _lastFmSessionKey = res.sessionKey;
    _lastFmUsername = res.username;
    await _storage.saveLastFmConfig(
      apiKey: _lastFmApiKey,
      apiSecret: _lastFmApiSecret,
      sessionKey: _lastFmSessionKey,
      username: _lastFmUsername,
    );
    notifyListeners();
  }

  Future<void> disconnectLastFm({bool clearCredentials = false}) async {
    if (clearCredentials) {
      _lastFmApiKey = '';
      _lastFmApiSecret = '';
    }
    _lastFmSessionKey = '';
    _lastFmUsername = '';
    await _storage.saveLastFmConfig(
      apiKey: _lastFmApiKey,
      apiSecret: _lastFmApiSecret,
      sessionKey: '',
      username: '',
    );
    notifyListeners();
  }

  Future<void> notifyLastFmNowPlaying(Track track) async {
    if (!isLastFmConnected || _offlineMode) return;
    await _lastFm.updateNowPlaying(
      apiKey: _lastFmApiKey,
      apiSecret: _lastFmApiSecret,
      sessionKey: _lastFmSessionKey,
      track: track,
    );
  }

  Future<void> scrobbleLastFm(Track track, DateTime startedAt) async {
    if (!isLastFmConnected || _offlineMode) return;
    await _lastFm.scrobble(
      apiKey: _lastFmApiKey,
      apiSecret: _lastFmApiSecret,
      sessionKey: _lastFmSessionKey,
      track: track,
      startedAt: startedAt,
    );
  }

  Future<void> toggleLike(Track track) async {
    final nowLiked = !_likedIds.contains(track.id);
    if (nowLiked) {
      _likedIds.add(track.id);
    } else {
      _likedIds.remove(track.id);
    }
    _invalidateTrackCache();
    await _storage.saveLikedIds(_likedIds);

    final spId = track.spotifyTrackId;
    if (spId != null && spId.isNotEmpty && isSpotifyConnected) {
      _pendingSpotifyLikes[spId] = nowLiked;
      await _storage.savePendingSpotifyLikes(_pendingSpotifyLikes);
      if (!_offlineMode) {
        unawaited(_flushPendingSpotifyLikes());
      }
    }
    if (nowLiked &&
        _autoDownloadLiked &&
        !_offlineMode &&
        track.sourceType != TrackSourceType.local &&
        !isTrackOffline(track.id)) {
      unawaited(downloadTrack(track));
    }
    notifyListeners();
  }

  /// Flushes any queued like/unlike actions (`HeldLikes` outbox) to Spotify.
  Future<void> _flushPendingSpotifyLikes() async {
    var session = _spotifySession;
    if (session == null || !session.hasSession || _offlineMode) return;
    if (_pendingSpotifyLikes.isEmpty || _isFlushingPendingLikes) return;

    final epoch = _spotifySessionEpoch;
    _isFlushingPendingLikes = true;
    final pending = Map<String, bool>.of(_pendingSpotifyLikes);
    final toAdd = <String>[];
    final toRemove = <String>[];
    pending.forEach((spId, liked) {
      final uri = 'spotify:track:$spId';
      if (liked) {
        toAdd.add(uri);
      } else {
        toRemove.add(uri);
      }
    });

    try {
      if (toAdd.isNotEmpty) {
        session = await _spotify.addTracksToSpotifyLibrary(session, toAdd);
        if (_spotifySessionEpoch == epoch && _spotifySession != null) {
          _spotifySession = session;
          await _storage.saveSpotifyWebSession(session);
        }
        _pendingSpotifyLikes.removeWhere((k, v) => v == true && pending[k] == true);
        await _storage.savePendingSpotifyLikes(_pendingSpotifyLikes);
      }
      if (toRemove.isNotEmpty) {
        session = await _spotify.removeTracksFromSpotifyLibrary(session, toRemove);
        if (_spotifySessionEpoch == epoch && _spotifySession != null) {
          _spotifySession = session;
          await _storage.saveSpotifyWebSession(session);
        }
        _pendingSpotifyLikes.removeWhere((k, v) => v == false && pending[k] == false);
        await _storage.savePendingSpotifyLikes(_pendingSpotifyLikes);
      }
      notifyListeners();
    } on SpotifySessionExpiredException {
      if (_spotifySessionEpoch == epoch) {
        _spotifySessionExpired = true;
        notifyListeners();
      }
    } catch (_) {
      // Keep remaining outbox entries queued for the next sync or online window.
    } finally {
      _isFlushingPendingLikes = false;
    }
  }

  Future<void> recordRecentPlay(Track track) async {
    _recentTracks.removeWhere((t) => t.id == track.id);
    _recentTracks.insert(0, _enrichTrack(track));
    if (_recentTracks.length > 40) {
      _recentTracks = _recentTracks.sublist(0, 40);
    }
    _invalidateTrackCache();
    await _storage.saveRecentTracks(_recentTracks);

    // Accumulate play stats
    _playStats['totalPlays'] = totalPlaysCount + 1;
    final artists = Map<String, dynamic>.from(
      (_playStats['artistCounts'] as Map?) ?? const {},
    );
    final primaryArtist = track.artist.split(',').first.trim();
    if (primaryArtist.isNotEmpty) {
      artists[primaryArtist] = ((artists[primaryArtist] as num?)?.toInt() ?? 0) + 1;
    }
    _playStats['artistCounts'] = artists;

    final trackCounts = Map<String, dynamic>.from(
      (_playStats['trackCounts'] as Map?) ?? const {},
    );
    final existing = (trackCounts[track.id] as Map?) ?? const {};
    trackCounts[track.id] = {
      'title': track.title,
      'artist': track.artist,
      'count': ((existing['count'] as num?)?.toInt() ?? 0) + 1,
      'lastPlayedMs': DateTime.now().millisecondsSinceEpoch,
    };
    _playStats['trackCounts'] = trackCounts;

    final hours = Map<String, dynamic>.from(
      (_playStats['hourBuckets'] as Map?) ?? const {},
    );
    final hKey = DateTime.now().hour.toString();
    hours[hKey] = ((hours[hKey] as num?)?.toInt() ?? 0) + 1;
    _playStats['hourBuckets'] = hours;
    _pendingListeningSeconds = 0;
    await _storage.savePlayStats(_playStats);

    notifyListeners();
  }

  Future<void> recordListeningSeconds(int seconds) async {
    if (seconds <= 0) return;
    _playStats['totalSeconds'] = totalListeningSeconds + seconds;
    _pendingListeningSeconds += seconds;
    // Batch disk flushes to once per minute so playback doesn't stall the UI thread on Windows.
    if (_pendingListeningSeconds >= 60) {
      _pendingListeningSeconds = 0;
      await _storage.savePlayStats(_playStats);
    }
  }

  int playCountFor(String trackId) {
    final map = (_playStats['trackCounts'] as Map?) ?? const {};
    final entry = map[trackId];
    if (entry is Map) {
      return (entry['count'] as num?)?.toInt() ?? 0;
    }
    return 0;
  }

  DateTime? lastPlayedAt(String trackId) {
    final map = (_playStats['trackCounts'] as Map?) ?? const {};
    final entry = map[trackId];
    if (entry is Map) {
      final ms = (entry['lastPlayedMs'] as num?)?.toInt();
      if (ms != null && ms > 0) {
        return DateTime.fromMillisecondsSinceEpoch(ms);
      }
    }
    return null;
  }

  Map<String, ({int count, DateTime? lastPlayed})> get trackStatsMap {
    final map = (_playStats['trackCounts'] as Map?) ?? const {};
    final out = <String, ({int count, DateTime? lastPlayed})>{};
    for (final entry in map.entries) {
      if (entry.value is Map) {
        final m = entry.value as Map;
        final ms = (m['lastPlayedMs'] as num?)?.toInt();
        out[entry.key.toString()] = (
          count: (m['count'] as num?)?.toInt() ?? 0,
          lastPlayed: (ms != null && ms > 0)
              ? DateTime.fromMillisecondsSinceEpoch(ms)
              : null,
        );
      }
    }
    return out;
  }

  ({String name, SmartPlaylistRules rules}) parseSmartPlaylistPrompt(
    String prompt,
  ) {
    final cleanPrompt = prompt.trim();
    if (cleanPrompt.isEmpty) {
      throw StateError('Describe your Smart Playlist rules first.');
    }
    return SmartPlaylistRules.parseLocally(cleanPrompt);
  }

  /// Evaluates [rules] live against the current library, likes, downloads, and play stats.
  List<Track> evaluateSmartRules(SmartPlaylistRules rules, {DateTime? nowOverride}) {
    final now = nowOverride ?? DateTime.now();
    final artistQ = rules.artistContains?.trim().toLowerCase() ?? '';
    final keywordQ = rules.keyword?.trim().toLowerCase() ?? '';

    final matched = allTracks.where((t) {
      if (rules.likedOnly && !_likedIds.contains(t.id)) {
        return false;
      }
      if (rules.offlineOnly && !t.isOfflineReady && !isTrackOffline(t.id)) {
        return false;
      }
      if (rules.maxDurationSeconds != null && rules.maxDurationSeconds! > 0) {
        if (t.durationSeconds <= 0 || t.durationSeconds > rules.maxDurationSeconds!) {
          return false;
        }
      }
      if (rules.minDurationSeconds != null && rules.minDurationSeconds! > 0) {
        if (t.durationSeconds < rules.minDurationSeconds!) {
          return false;
        }
      }
      if (rules.notPlayedInDays != null && rules.notPlayedInDays! > 0) {
        final last = lastPlayedAt(t.id);
        if (last != null) {
          final daysSince = now.difference(last).inDays;
          if (daysSince < rules.notPlayedInDays!) return false;
        }
      }
      final plays = playCountFor(t.id);
      if (rules.minPlayCount != null && plays < rules.minPlayCount!) {
        return false;
      }
      if (rules.maxPlayCount != null && plays > rules.maxPlayCount!) {
        return false;
      }
      if (artistQ.isNotEmpty && !t.artist.toLowerCase().contains(artistQ)) {
        return false;
      }
      if (keywordQ.isNotEmpty) {
        final hay = '${t.title} ${t.artist} ${t.album}'.toLowerCase();
        if (!hay.contains(keywordQ)) return false;
      }
      return true;
    }).toList();

    switch (rules.sort) {
      case SmartPlaylistSort.leastRecentlyPlayed:
        matched.sort((a, b) {
          final la = lastPlayedAt(a.id);
          final lb = lastPlayedAt(b.id);
          if (la == null && lb == null) return a.title.compareTo(b.title);
          if (la == null) return -1;
          if (lb == null) return 1;
          return la.compareTo(lb);
        });
      case SmartPlaylistSort.mostPlayed:
        matched.sort((a, b) => playCountFor(b.id).compareTo(playCountFor(a.id)));
      case SmartPlaylistSort.shortest:
        matched.sort((a, b) {
          if (a.durationSeconds <= 0 && b.durationSeconds <= 0) return 0;
          if (a.durationSeconds <= 0) return 1;
          if (b.durationSeconds <= 0) return -1;
          return a.durationSeconds.compareTo(b.durationSeconds);
        });
      case SmartPlaylistSort.longest:
        matched.sort((a, b) => b.durationSeconds.compareTo(a.durationSeconds));
      case SmartPlaylistSort.title:
        matched.sort(
          (a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()),
        );
      case SmartPlaylistSort.shuffle:
        matched.shuffle(Random());
    }

    return matched.take(rules.limit).toList();
  }

  List<Track> evaluateSmartPlaylist(SmartPlaylist playlist) =>
      evaluateSmartRules(playlist.rules);

  Future<SmartPlaylist> createSmartPlaylist({
    required String name,
    required SmartPlaylistRules rules,
  }) async {
    final trimmed = name.trim();
    final sp = SmartPlaylist(
      id: 'smart_${DateTime.now().millisecondsSinceEpoch}',
      name: trimmed.isEmpty ? 'Smart Playlist' : trimmed,
      rules: rules,
      createdAt: DateTime.now(),
    );
    _smartPlaylists = [..._smartPlaylists, sp];
    await _storage.saveSmartPlaylists(_smartPlaylists);
    notifyListeners();
    return sp;
  }

  Future<void> updateSmartPlaylist(SmartPlaylist updated) async {
    _smartPlaylists = _smartPlaylists
        .map((p) => p.id == updated.id ? updated : p)
        .toList();
    await _storage.saveSmartPlaylists(_smartPlaylists);
    notifyListeners();
  }

  Future<void> deleteSmartPlaylist(String id) async {
    _smartPlaylists = _smartPlaylists.where((p) => p.id != id).toList();
    _playlistSorts.remove(id);
    _speedDialPins = _speedDialPins.where((p) => p.id != id).toList();
    await _storage.saveSmartPlaylists(_smartPlaylists);
    await _storage.savePlaylistSorts(_playlistSorts);
    await _storage.saveSpeedDialPins(_speedDialPins);
    notifyListeners();
  }

  Future<void> flushPlayStats() async {
    if (_pendingListeningSeconds <= 0) return;
    _pendingListeningSeconds = 0;
    await _storage.savePlayStats(_playStats);
  }

  Future<void> saveRematchedSource(Track track, String newVideoId) async {
    _rematchedSources[track.id] = newVideoId;
    await _storage.saveRematchedSources(_rematchedSources);
    _playlists = _playlists.map((p) {
      return p.copyWith(
        tracks: p.tracks
            .map((t) => t.id == track.id ? t.copyWith(youtubeVideoId: newVideoId) : t)
            .toList(),
      );
    }).toList();
    _invalidateTrackCache();
    await _storage.savePlaylists(_playlists);
    notifyListeners();
  }

  /// Imports any public Spotify playlist URL without requiring API keys.
  Future<OffbeatPlaylist> importSpotifyUrl(
    String urlOrId, {
    bool preserveExistingMetadata = false,
  }) async {
    if (_offlineMode) {
      throw StateError('Offline Mode is on — go online to import playlists.');
    }
    _setBusy(true, 'Importing Spotify playlist...');
    try {
      final imported = await _spotify.importPublicPlaylist(urlOrId);
      final existing = preserveExistingMetadata
          ? _playlists.cast<OffbeatPlaylist?>().firstWhere(
                (p) => p?.id == imported.id,
                orElse: () => null,
              )
          : null;
      final merged = existing != null
          ? imported.copyWith(
              pinOffline: existing.pinOffline,
              folderUri: existing.folderUri,
              folderName: existing.folderName,
              canEditItems: existing.canEditItems,
            )
          : imported;
      _upsertPlaylist(merged);
      await _storage.savePlaylists(_playlists);
      _setBusy(false, 'Imported "${merged.name}" (${merged.tracks.length} tracks)');
      return merged;
    } catch (e) {
      _setBusy(false, e.toString());
      rethrow;
    }
  }

  /// Refreshes an imported Spotify playlist in place without wiping pin/folder metadata.
  Future<void> refreshPlaylist(OffbeatPlaylist playlist) async {
    if (_offlineMode) {
      throw StateError('Offline Mode is on — cannot refresh playlist right now.');
    }
    if (playlist.spotifyUrl == null && playlist.spotifyPlaylistId == null) return;
    if (isSpotifyConnected &&
        playlist.spotifyPlaylistId != null &&
        playlist.spotifyPlaylistId!.isNotEmpty) {
      final fetched = await fetchSpotifyPlaylistById(playlist.spotifyPlaylistId!);
      if (fetched != null && fetched.tracks.isNotEmpty) {
        final merged = fetched.copyWith(
          pinOffline: playlist.pinOffline,
          folderUri: playlist.folderUri,
          folderName: playlist.folderName,
          canEditItems: playlist.canEditItems,
        );
        _upsertPlaylist(merged);
        await _storage.savePlaylists(_playlists);
        notifyListeners();
        return;
      }
    }
    await importSpotifyUrl(
      playlist.spotifyUrl ?? playlist.spotifyPlaylistId!,
      preserveExistingMetadata: true,
    );
  }

  /// Opens native Android Spotify login WebView and syncs all playlists + Liked Songs once authenticated.
  Future<({int playlistsCount, int likedCount})?> connectSpotifyWithNativeLogin() async {
    final creds = await _spotify.launchNativeWebLogin();
    if (creds == null) return null;
    return connectSpotifyWithSpDc(creds.spDc, spT: creds.spT);
  }

  /// Authenticates a Spotify `sp_dc` cookie session and syncs all playlists & Liked Songs.
  Future<({int playlistsCount, int likedCount})> connectSpotifyWithSpDc(
    String spDc, {
    String? spT,
  }) async {
    _setBusy(true, 'Connecting Spotify account...');
    try {
      final session = await _spotify.loginWithSpDc(spDc, spT: spT);
      _spotifySession = session;
      _spotifySessionExpired = false;
      await _storage.saveSpotifyWebSession(session);
      final res = await syncSpotifyLibrary(silent: false);
      unawaited(loadSpotifyHomeFeed(forceRefresh: true));
      return res;
    } catch (e) {
      _setBusy(false, e.toString());
      rethrow;
    }
  }

  /// Syncs all Spotify playlists (including private) and Liked Songs using the saved session.
  Future<({int playlistsCount, int likedCount})> syncSpotifyLibrary({
    bool silent = false,
  }) async {
    final session = _spotifySession;
    if (session == null || !session.hasSession) {
      throw StateError('Connect your Spotify account first.');
    }
    if (_offlineMode) {
      if (!silent) {
        throw StateError('Offline Mode is on — go online to sync Spotify.');
      }
      return (playlistsCount: 0, likedCount: 0);
    }
    if (_isSyncingSpotify) {
      return (playlistsCount: 0, likedCount: 0);
    }
    final epoch = _spotifySessionEpoch;
    _isSyncingSpotify = true;
    if (!silent) {
      _setBusy(true, 'Syncing Spotify playlists & Liked Songs...');
    } else {
      notifyListeners();
    }

    try {
      await _flushPendingSpotifyLikes();
      final activeSession = _spotifySession ?? session;
      final res = await _spotify.syncSessionLibrary(activeSession);
      if (_spotifySessionEpoch != epoch || _spotifySession == null) {
        return (playlistsCount: 0, likedCount: 0);
      }
      _spotifySession = res.session;
      _spotifySessionExpired = false;
      await _storage.saveSpotifyWebSession(res.session);

      for (final pl in res.playlists) {
        final existing = _playlists.cast<OffbeatPlaylist?>().firstWhere(
              (p) => p?.id == pl.id,
              orElse: () => null,
            );
        _upsertPlaylist(
          existing != null ? pl.copyWith(pinOffline: existing.pinOffline) : pl,
        );
      }
      _spotifyFolders = res.folders;
      // Preserve previously synced albums/artists when a transient error returns an empty list.
      if (res.savedAlbums.isNotEmpty || _spotifySavedAlbums.isEmpty) {
        _spotifySavedAlbums = res.savedAlbums;
        await _storage.saveSpotifySavedAlbums(_spotifySavedAlbums);
      }
      if (res.followedArtists.isNotEmpty || _spotifyFollowedArtists.isEmpty) {
        _spotifyFollowedArtists = res.followedArtists;
        await _storage.saveSpotifyFollowedArtists(_spotifyFollowedArtists);
      }
      await _storage.saveSpotifyFolders(_spotifyFolders);

      if (res.likedSongs.isNotEmpty) {
        _spotifyLikedTracks = res.likedSongs;
        for (final t in res.likedSongs) {
          if (_pendingSpotifyLikes.containsKey(t.spotifyTrackId)) continue;
          _likedIds.add(t.id);
        }
        _invalidateTrackCache();
        await _storage.saveSpotifyLikedTracks(_spotifyLikedTracks);
        await _storage.saveLikedIds(_likedIds);
      }
      await _storage.savePlaylists(_playlists);

      final msg =
          'Synced ${res.playlists.length} playlists, ${_spotifySavedAlbums.length} albums & ${res.likedSongs.length} liked songs';
      if (!silent) {
        _setBusy(false, msg);
      } else {
        notifyListeners();
      }
      unawaited(_autoDownloadPinnedCollectionsInBackground());
      return (
        playlistsCount: res.playlists.length,
        likedCount: res.likedSongs.length,
      );
    } on SpotifySessionExpiredException catch (e) {
      if (_spotifySessionEpoch == epoch) {
        _spotifySessionExpired = true;
      }
      if (!silent) {
        _setBusy(false, e.message);
        rethrow;
      }
      notifyListeners();
      return (playlistsCount: 0, likedCount: 0);
    } catch (e) {
      if (!silent) {
        _setBusy(false, e.toString());
        rethrow;
      }
      notifyListeners();
      return (playlistsCount: 0, likedCount: 0);
    } finally {
      _isSyncingSpotify = false;
    }
  }

  /// Loads Meld-style Spotify Home Feed shelves, Music categories, and New Releases.
  Future<void> loadSpotifyHomeFeed({
    String? categoryUri,
    bool clearCategory = false,
    bool forceRefresh = false,
  }) async {
    final session = _spotifySession;
    if (session == null || !session.hasSession || _offlineMode) return;
    final targetCat = clearCategory ? null : (categoryUri ?? _selectedHomeCategoryUri);
    if (!forceRefresh &&
        _spotifyHomeFeed != null &&
        targetCat == _selectedHomeCategoryUri &&
        !clearCategory &&
        categoryUri == null) {
      return;
    }

    _selectedHomeCategoryUri = targetCat;
    _loadingSpotifyHome = true;
    _spotifyHomeError = null;
    notifyListeners();

    try {
      final data = await _spotify.fetchHomeFeed(
        session,
        categoryUri: targetCat,
      );
      _spotifySession = data.session;
      _spotifySessionExpired = false;
      await _storage.saveSpotifyWebSession(data.session);
      _spotifyHomeFeed = data;
      if (data.categories.isNotEmpty) {
        _spotifyHomeCategories = data.categories;
      }
    } on SpotifySessionExpiredException catch (e) {
      _spotifySessionExpired = true;
      _spotifyHomeError = e.message;
    } catch (e) {
      _spotifyHomeError = e.toString();
    } finally {
      _loadingSpotifyHome = false;
      notifyListeners();
    }
  }

  /// Fetches any Spotify Home playlist (Daily Mix, Discover Weekly, etc.) on demand.
  /// Falls back to a locally stored playlist when offline or when network fails.
  Future<OffbeatPlaylist?> fetchSpotifyPlaylistById(String playlistId) async {
    OffbeatPlaylist? localMatch() {
      for (final pl in _playlists) {
        if (pl.spotifyPlaylistId == playlistId || pl.id == 'sppl_$playlistId') {
          return pl;
        }
      }
      return null;
    }

    final session = _spotifySession;
    if (_offlineMode || session == null || !session.hasSession) {
      return localMatch();
    }
    final epoch = _spotifySessionEpoch;
    try {
      final res = await _spotify.fetchPlaylistById(session, playlistId);
      if (_spotifySessionEpoch == epoch && _spotifySession != null) {
        _spotifySession = res.session;
        await _storage.saveSpotifyWebSession(res.session);
      }
      return res.playlist ?? localMatch();
    } catch (_) {
      final cached = localMatch();
      if (cached != null) return cached;
      rethrow;
    }
  }

  ({
    String title,
    String artist,
    String releaseYear,
    String? artworkUrl,
    List<Track> tracks,
  })? _readCachedSpotifyAlbum(String albumId, {String? albumTitleHint}) {
    final cached = _spotifyAlbumCache[albumId];
    if (cached != null) {
      final rawTracks = cached['tracks'];
      final tracks = rawTracks is List
          ? rawTracks
              .whereType<Map>()
              .map((m) => _enrichTrack(Track.fromJson(Map<String, dynamic>.from(m))))
              .toList()
          : <Track>[];
      if (tracks.isNotEmpty) {
        return (
          title: cached['title'] is String ? cached['title'] as String : 'Album',
          artist: cached['artist'] is String ? cached['artist'] as String : 'Artist',
          releaseYear: cached['releaseYear'] is String
              ? cached['releaseYear'] as String
              : '',
          artworkUrl:
              cached['artworkUrl'] is String ? cached['artworkUrl'] as String : null,
          tracks: tracks,
        );
      }
    }

    // Fallback: reconstruct album from already-downloaded / saved library tracks.
    SpotifyHomeCardItem? savedCard;
    for (final card in _spotifySavedAlbums) {
      if (card.id == albumId) {
        savedCard = card;
        break;
      }
    }
    final targetTitle = (albumTitleHint ?? savedCard?.title ?? '').trim().toLowerCase();
    if (targetTitle.isEmpty) return null;
    final matching = allTracks
        .where((t) => t.album.trim().toLowerCase() == targetTitle)
        .toList();
    if (matching.isEmpty) return null;
    return (
      title: savedCard?.title ?? matching.first.album,
      artist: savedCard?.subtitle ?? matching.first.artist,
      releaseYear: '',
      artworkUrl: savedCard?.imageUrl ?? matching.first.artworkUrl,
      tracks: matching,
    );
  }

  /// Fetches a Spotify album by ID on demand for AlbumDetailScreen.
  /// Caches fetched tracklists locally and falls back to cache / downloaded tracks when offline.
  Future<({
    String title,
    String artist,
    String releaseYear,
    String? artworkUrl,
    List<Track> tracks,
  })?> fetchSpotifyAlbumById(String albumId, {String? albumTitleHint}) async {
    final session = _spotifySession;
    if (_offlineMode || session == null || !session.hasSession) {
      return _readCachedSpotifyAlbum(albumId, albumTitleHint: albumTitleHint);
    }
    final epoch = _spotifySessionEpoch;
    try {
      final res = await _spotify.fetchAlbumById(session, albumId);
      if (_spotifySessionEpoch == epoch && _spotifySession != null) {
        _spotifySession = res.session;
        await _storage.saveSpotifyWebSession(res.session);
      }
      if (res.tracks.isNotEmpty) {
        _spotifyAlbumCache[albumId] = {
          'title': res.title,
          'artist': res.artist,
          'releaseYear': res.releaseYear,
          'artworkUrl': res.artworkUrl,
          'tracks': res.tracks.map((t) => t.toJson()).toList(),
        };
        await _storage.saveSpotifyAlbumCache(_spotifyAlbumCache);
        return (
          title: res.title,
          artist: res.artist,
          releaseYear: res.releaseYear,
          artworkUrl: res.artworkUrl,
          tracks: res.tracks.map(_enrichTrack).toList(),
        );
      }
      return _readCachedSpotifyAlbum(albumId, albumTitleHint: albumTitleHint);
    } catch (_) {
      final cached =
          _readCachedSpotifyAlbum(albumId, albumTitleHint: albumTitleHint);
      if (cached != null) return cached;
      rethrow;
    }
  }

  /// Searches Spotify Tracks, Albums, Artists, and Playlists directly via `searchDesktop`.
  Future<SpotifySearchResultData?> searchSpotify(String query) async {
    final session = _spotifySession;
    if (session == null || !session.hasSession || _offlineMode) return null;
    final res = await _spotify.searchSession(session, query);
    _spotifySession = res.session;
    await _storage.saveSpotifyWebSession(res.session);
    return res;
  }

  /// Fetches Spotify artist overview (`queryArtistOverview`) for discovery & related artists.
  Future<SpotifyArtistOverviewData?> fetchSpotifyArtistOverview(
    String artistId,
  ) async {
    final session = _spotifySession;
    if (session == null || !session.hasSession || _offlineMode) return null;
    final res = await _spotify.fetchArtistOverview(session, artistId);
    if (res != null) {
      _spotifySession = res.session;
      await _storage.saveSpotifyWebSession(res.session);
    }
    return res;
  }

  /// Loads official Spotify Top Tracks and Top Artists (`me/top/*`) for Stats screen.
  Future<void> loadSpotifyTopStats({
    SpotifyTimeRange? range,
    bool forceRefresh = false,
  }) async {
    final session = _spotifySession;
    if (session == null || !session.hasSession || _offlineMode) return;
    final nextRange = range ?? _spotifyTopRange;
    if (!forceRefresh &&
        nextRange == _spotifyTopRange &&
        (_spotifyTopTracks.isNotEmpty || _spotifyTopArtists.isNotEmpty)) {
      return;
    }

    _spotifyTopRange = nextRange;
    _loadingSpotifyTop = true;
    _spotifyTopError = null;
    notifyListeners();

    try {
      final tracksRes =
          await _spotify.fetchTopTracks(session, timeRange: nextRange);
      final artistsRes = await _spotify.fetchTopArtists(
        tracksRes.session,
        timeRange: nextRange,
      );
      _spotifySession = artistsRes.session;
      _spotifyTopTracks = tracksRes.tracks;
      _spotifyTopArtists = artistsRes.artists;
      await _storage.saveSpotifyWebSession(artistsRes.session);
    } on SpotifySessionExpiredException catch (e) {
      _spotifySessionExpired = true;
      _spotifyTopError = e.message;
    } catch (e) {
      _spotifyTopError = e.toString();
    } finally {
      _loadingSpotifyTop = false;
      notifyListeners();
    }
  }

  /// Saves a discovered Spotify Home playlist directly into the user's Library.
  Future<void> saveExternalPlaylist(OffbeatPlaylist playlist) async {
    _upsertPlaylist(playlist);
    await _storage.savePlaylists(_playlists);
    notifyListeners();
  }

  /// Imports a public playlist/album URL from Spotify, YouTube Music, Deezer, Apple Music, Tidal, or Amazon Music.
  Future<OffbeatPlaylist> importExternalUrl(String urlOrId) async {
    if (_offlineMode) {
      throw StateError('Offline Mode is on — go online to import links.');
    }
    if (SpotifyImportService.extractPlaylistId(urlOrId) != null) {
      return importSpotifyUrl(urlOrId);
    }
    if (YouTubeMusicService.extractPlaylistId(urlOrId) != null) {
      return importYouTubePlaylistUrl(urlOrId);
    }
    final platform = MultiPlatformImportService.detectSource(urlOrId);
    _setBusy(true, 'Importing from ${platform ?? "external link"}...');
    try {
      final imported = await _multiImporter.importUrl(urlOrId);
      _upsertPlaylist(imported);
      await _storage.savePlaylists(_playlists);
      _setBusy(
        false,
        'Imported "${imported.name}" (${imported.tracks.length} tracks) from ${platform ?? "link"}',
      );
      return imported;
    } catch (e) {
      _setBusy(false, e.toString());
      rethrow;
    }
  }

  /// Pins/unpins any playlist, album, artist, or mix to the Home Speed Dial grid.
  bool isSpeedDialPinned(String id) =>
      _speedDialPins.any((item) => item.id == id);

  Future<void> toggleSpeedDialPin(SpotifyHomeCardItem item) async {
    if (isSpeedDialPinned(item.id)) {
      _speedDialPins = _speedDialPins.where((p) => p.id != item.id).toList();
    } else {
      _speedDialPins = [item, ..._speedDialPins].take(12).toList();
    }
    await _storage.saveSpeedDialPins(_speedDialPins);
    notifyListeners();
  }

  /// Returns or sets persistent track sort order for a playlist ID (`SpotifyTrackSort`).
  PlaylistTrackSort getPlaylistSort(String playlistId) {
    final saved = _playlistSorts[playlistId];
    return PlaylistTrackSort.values.firstWhere(
      (s) => s.name == saved,
      orElse: () => PlaylistTrackSort.defaultOrder,
    );
  }

  Future<void> setPlaylistSort(
    String playlistId,
    PlaylistTrackSort sort,
  ) async {
    if (sort == PlaylistTrackSort.defaultOrder) {
      _playlistSorts.remove(playlistId);
    } else {
      _playlistSorts[playlistId] = sort.name;
    }
    await _storage.savePlaylistSorts(_playlistSorts);
    notifyListeners();
  }

  /// Filters and sorts [tracks] according to [query] and [sort].
  static List<Track> arrangeTracks(
    List<Track> tracks, {
    String query = '',
    PlaylistTrackSort sort = PlaylistTrackSort.defaultOrder,
  }) {
    final trimmed = query.trim().toLowerCase();
    final words = trimmed.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
    var filtered = words.isEmpty
        ? List<Track>.of(tracks)
        : tracks.where((t) {
            final hay = '${t.title} ${t.artist} ${t.album}'.toLowerCase();
            return words.every(hay.contains);
          }).toList();

    switch (sort) {
      case PlaylistTrackSort.defaultOrder:
        return filtered;
      case PlaylistTrackSort.title:
        filtered.sort(
          (a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()),
        );
        return filtered;
      case PlaylistTrackSort.artist:
        filtered.sort(
          (a, b) => a.artist.toLowerCase().compareTo(b.artist.toLowerCase()),
        );
        return filtered;
      case PlaylistTrackSort.album:
        filtered.sort(
          (a, b) => a.album.toLowerCase().compareTo(b.album.toLowerCase()),
        );
        return filtered;
      case PlaylistTrackSort.duration:
        filtered.sort((a, b) => a.durationSeconds.compareTo(b.durationSeconds));
        return filtered;
      case PlaylistTrackSort.dateAdded:
        filtered.sort((a, b) {
          final da = a.addedAtIso ?? '';
          final db = b.addedAtIso ?? '';
          if (da.isEmpty && db.isEmpty) return 0;
          if (da.isEmpty) return 1;
          if (db.isEmpty) return -1;
          return db.compareTo(da);
        });
        return filtered;
    }
  }

  /// Toggles auto-sync offline downloads for a playlist (`pinOffline`).
  Future<void> togglePlaylistAutoDownload(String playlistId) async {
    OffbeatPlaylist? target;
    _playlists = _playlists.map((p) {
      if (p.id != playlistId) return p;
      target = p.copyWith(pinOffline: !p.pinOffline);
      return target!;
    }).toList();
    await _storage.savePlaylists(_playlists);
    notifyListeners();
    if (target != null && target!.pinOffline && !_offlineMode) {
      unawaited(downloadPlaylist(target!));
    }
  }

  Future<void> setAutoDownloadLiked(bool value) async {
    _autoDownloadLiked = value;
    await _storage.saveAutoDownloadLiked(value);
    notifyListeners();
    if (value && !_offlineMode) {
      unawaited(_autoDownloadPinnedCollectionsInBackground());
    }
  }

  Future<void> _autoDownloadPinnedCollectionsInBackground() async {
    if (_offlineMode ||
        !PlatformFileHelper.supportsLocalFilesystem ||
        _autoDownloadInFlight) {
      return;
    }
    _autoDownloadInFlight = true;
    _batchDownloadCancelled = false;
    try {
      final pinned = _playlists.where((p) => p.pinOffline).toList();
      for (final pl in pinned) {
        if (_batchDownloadCancelled || _offlineMode) break;
        await downloadPlaylist(pl, resetCancelFlag: false);
      }
      if (_autoDownloadLiked && !_batchDownloadCancelled && !_offlineMode) {
        for (final track in likedTracks) {
          if (_batchDownloadCancelled || _offlineMode) break;
          final enriched = _enrichTrack(track);
          if (!enriched.isOfflineReady &&
              enriched.sourceType != TrackSourceType.local) {
            await downloadTrack(enriched, respectBatchCancel: true);
          }
        }
      }
    } finally {
      _autoDownloadInFlight = false;
    }
  }

  /// Exports a single offline track to device Music/Offbeat folder.
  Future<String> exportTrackToMusic(Track rawTrack) async {
    final track = _enrichTrack(rawTrack);
    final path = track.localPath;
    if (path == null || path.isEmpty) {
      throw StateError('Download "${track.title}" offline first before exporting.');
    }
    final baseName = path.split(RegExp(r'[\\/]')).last;
    final dot = baseName.lastIndexOf('.');
    final ext = dot > 0 && dot < baseName.length - 1
        ? baseName.substring(dot + 1).toLowerCase()
        : 'ogg';
    final mime = switch (ext) {
      'm4a' || 'mp4' || 'aac' => 'audio/mp4',
      'mp3' => 'audio/mpeg',
      'flac' => 'audio/flac',
      'webm' => 'audio/webm',
      _ => 'audio/ogg',
    };
    final outName = '${track.artist} - ${track.title}.$ext';
    final exported = await PlatformFileHelper.exportAudioToMusic(
      sourcePath: path,
      fileName: outName,
      mimeType: mime,
    );
    _statusMessage = 'Exported to $exported';
    notifyListeners();
    return exported;
  }

  /// Exports all offline tracks in [tracks] to device Music/Offbeat folder.
  Future<int> exportPlaylistToMusic(List<Track> tracks) async {
    var count = 0;
    for (final t in tracks) {
      final enriched = _enrichTrack(t);
      if (!enriched.isOfflineReady) continue;
      try {
        await exportTrackToMusic(enriched);
        count++;
      } catch (_) {}
    }
    _statusMessage = 'Exported $count offline track(s) to Music/Offbeat.';
    notifyListeners();
    return count;
  }

  Future<void> saveDiscordConfig({
    required String token,
    required bool enabled,
  }) async {
    _discordToken = token.trim();
    _discordRpcEnabled = enabled;
    await _storage.saveDiscordToken(_discordToken);
    await _storage.saveDiscordRpcEnabled(_discordRpcEnabled);
    notifyListeners();
  }

  Future<void> disconnectDiscord() async {
    _discordToken = '';
    _discordRpcEnabled = false;
    await _storage.saveDiscordToken('');
    await _storage.saveDiscordRpcEnabled(false);
    notifyListeners();
  }

  /// Signs out of the saved Spotify Web Player session and clears WebView cookies.
  Future<void> disconnectSpotify() async {
    _spotifySessionEpoch++;
    _spotifySession = null;
    _spotifySessionExpired = false;
    _spotifyHomeFeed = null;
    _spotifyHomeCategories = const [];
    _selectedHomeCategoryUri = null;
    _spotifyHomeError = null;
    _spotifyLikedTracks = const [];
    _spotifyFolders = const [];
    _spotifySavedAlbums = const [];
    _spotifyFollowedArtists = const [];
    _spotifyTopTracks = const [];
    _spotifyTopArtists = const [];
    _spotifyTopError = null;
    _loadingSpotifyHome = false;
    _loadingSpotifyTop = false;
    _pendingSpotifyLikes.clear();
    _invalidateTrackCache();
    await _storage.saveSpotifyWebSession(null);
    await _storage.saveSpotifyLikedTracks(const []);
    await _storage.saveSpotifyFolders(const []);
    await _storage.saveSpotifySavedAlbums(const []);
    await _storage.saveSpotifyFollowedArtists(const []);
    await _storage.savePendingSpotifyLikes(const {});
    await _spotify.clearNativeWebSession();
    _statusMessage = 'Disconnected Spotify account.';
    notifyListeners();
  }

  /// Exchanges Spotify OAuth PKCE code and imports all user playlists.
  Future<int> importSpotifyAccountWithToken(String accessToken) async {
    _setBusy(true, 'Syncing Spotify account playlists...');
    try {
      final fetched = await _spotify.fetchUserPlaylists(accessToken);
      for (final pl in fetched) {
        _upsertPlaylist(pl);
      }
      await _storage.savePlaylists(_playlists);
      _setBusy(false, 'Synced ${fetched.length} Spotify playlists');
      return fetched.length;
    } catch (e) {
      _setBusy(false, e.toString());
      rethrow;
    }
  }

  Future<OffbeatPlaylist> createCustomPlaylist(
    String name, {
    bool syncToSpotify = false,
  }) async {
    final trimmed = name.trim();
    final finalName = trimmed.isEmpty ? 'Untitled Playlist' : trimmed;
    var pl = OffbeatPlaylist(
      id: 'custom_${DateTime.now().millisecondsSinceEpoch}',
      name: finalName,
      origin: PlaylistOrigin.custom,
      lastSyncedAt: DateTime.now(),
    );

    if (syncToSpotify && isSpotifyConnected && !_offlineMode) {
      try {
        final created = await _spotify.createSpotifyPlaylist(
          _spotifySession!,
          finalName,
        );
        _spotifySession = created.session;
        await _storage.saveSpotifyWebSession(_spotifySession);
        pl = OffbeatPlaylist(
          id: 'sp_pl_${created.playlistId}',
          name: finalName,
          origin: PlaylistOrigin.spotify,
          spotifyPlaylistId: created.playlistId,
          spotifyUrl: 'https://open.spotify.com/playlist/${created.playlistId}',
          lastSyncedAt: DateTime.now(),
          canEditItems: true,
        );
      } catch (_) {}
    }

    _playlists = [..._playlists, pl];
    _invalidateTrackCache();
    await _storage.savePlaylists(_playlists);
    notifyListeners();
    return pl;
  }

  Future<void> addTrackToPlaylist(String playlistId, Track track) async {
    OffbeatPlaylist? target;
    _playlists = _playlists.map((p) {
      if (p.id != playlistId) return p;
      if (p.tracks.any((t) => t.id == track.id)) return p;
      target = p.copyWith(tracks: [...p.tracks, track]);
      return target!;
    }).toList();
    _invalidateTrackCache();
    await _storage.savePlaylists(_playlists);

    final spPlId = target?.spotifyPlaylistId;
    final spTrackId = track.spotifyTrackId;
    if (spPlId != null &&
        spPlId.isNotEmpty &&
        spTrackId != null &&
        spTrackId.isNotEmpty &&
        isSpotifyConnected &&
        !_offlineMode) {
      unawaited(_syncAddToSpotifyPlaylist(spPlId, spTrackId));
    }
    notifyListeners();
  }

  Future<void> _syncAddToSpotifyPlaylist(String playlistId, String trackId) async {
    final session = _spotifySession;
    if (session == null || !session.hasSession) return;
    try {
      final updated = await _spotify.addTracksToSpotifyPlaylist(
        session,
        playlistId,
        ['spotify:track:$trackId'],
      );
      _spotifySession = updated;
      await _storage.saveSpotifyWebSession(updated);
    } catch (_) {}
  }

  Future<void> removeTrackFromPlaylist(String playlistId, String trackId) async {
    if (playlistId == '_sys_liked') {
      final existing = allTracks.cast<Track?>().firstWhere(
            (t) => t?.id == trackId,
            orElse: () => null,
          );
      _likedIds.remove(trackId);
      _invalidateTrackCache();
      await _storage.saveLikedIds(_likedIds);
      final spId = existing?.spotifyTrackId;
      if (spId != null && spId.isNotEmpty && isSpotifyConnected) {
        _pendingSpotifyLikes[spId] = false;
        await _storage.savePendingSpotifyLikes(_pendingSpotifyLikes);
        if (!_offlineMode) unawaited(_flushPendingSpotifyLikes());
      }
      notifyListeners();
      return;
    }

    String? spPlId;
    String? spItemUid;
    _playlists = _playlists.map((p) {
      if (p.id != playlistId) return p;
      spPlId = p.spotifyPlaylistId;
      for (final t in p.tracks) {
        if (t.id == trackId) {
          spItemUid = t.spotifyItemUid;
          break;
        }
      }
      return p.copyWith(
        tracks: p.tracks.where((t) => t.id != trackId).toList(),
      );
    }).toList();
    _invalidateTrackCache();
    await _storage.savePlaylists(_playlists);

    if (spPlId != null &&
        spPlId!.isNotEmpty &&
        spItemUid != null &&
        spItemUid!.isNotEmpty &&
        isSpotifyConnected &&
        !_offlineMode) {
      unawaited(_syncRemoveFromSpotifyPlaylist(spPlId!, spItemUid!));
    }
    notifyListeners();
  }

  Future<void> _syncRemoveFromSpotifyPlaylist(
    String playlistId,
    String uid,
  ) async {
    final session = _spotifySession;
    if (session == null || !session.hasSession) return;
    try {
      final updated = await _spotify.removeTracksFromSpotifyPlaylist(
        session,
        playlistId,
        [uid],
      );
      _spotifySession = updated;
      await _storage.saveSpotifyWebSession(updated);
    } catch (_) {}
  }

  Future<void> reorderPlaylistTracks(
    String playlistId,
    int oldIndex,
    int newIndex,
  ) async {
    if (oldIndex < newIndex) newIndex--;
    String? spPlId;
    String? movedUid;
    String? beforeUid;
    var skipRemoteMove = false;

    _playlists = _playlists.map((p) {
      if (p.id != playlistId) return p;
      final list = List<Track>.of(p.tracks);
      if (oldIndex < 0 ||
          oldIndex >= list.length ||
          newIndex < 0 ||
          newIndex >= list.length) {
        return p;
      }
      final moved = list.removeAt(oldIndex);
      movedUid = moved.spotifyItemUid;
      if (newIndex < list.length) {
        final neighborUid = list[newIndex].spotifyItemUid;
        if (neighborUid != null && neighborUid.isNotEmpty) {
          beforeUid = neighborUid;
        } else {
          // Avoid sending null (which Spotify interprets as BOTTOM_OF_PLAYLIST).
          skipRemoteMove = true;
        }
      }
      list.insert(newIndex, moved);
      spPlId = p.spotifyPlaylistId;
      return p.copyWith(tracks: list);
    }).toList();
    _invalidateTrackCache();
    await _storage.savePlaylists(_playlists);

    if (!skipRemoteMove &&
        spPlId != null &&
        spPlId!.isNotEmpty &&
        movedUid != null &&
        movedUid!.isNotEmpty &&
        isSpotifyConnected &&
        !_offlineMode) {
      unawaited(
        _syncMoveInSpotifyPlaylist(spPlId!, movedUid!, beforeUid: beforeUid),
      );
    }
    notifyListeners();
  }

  Future<void> _syncMoveInSpotifyPlaylist(
    String playlistId,
    String uid, {
    String? beforeUid,
  }) async {
    final session = _spotifySession;
    if (session == null || !session.hasSession) return;
    try {
      final updated = await _spotify.moveItemsInSpotifyPlaylist(
        session,
        playlistId,
        [uid],
        beforeUid: beforeUid,
      );
      _spotifySession = updated;
      await _storage.saveSpotifyWebSession(updated);
    } catch (_) {}
  }

  Future<void> renamePlaylist(String playlistId, String newName) async {
    final trimmed = newName.trim();
    if (trimmed.isEmpty) return;
    String? spPlId;
    _playlists = _playlists.map((p) {
      if (p.id != playlistId) return p;
      spPlId = p.spotifyPlaylistId;
      return p.copyWith(name: trimmed);
    }).toList();
    await _storage.savePlaylists(_playlists);
    if (spPlId != null &&
        spPlId!.isNotEmpty &&
        isSpotifyConnected &&
        !_offlineMode) {
      unawaited(_syncRenameSpotifyPlaylist(spPlId!, trimmed));
    }
    notifyListeners();
  }

  Future<void> _syncRenameSpotifyPlaylist(String playlistId, String name) async {
    final session = _spotifySession;
    if (session == null || !session.hasSession) return;
    try {
      final updated = await _spotify.renameSpotifyPlaylist(
        session,
        playlistId,
        name,
      );
      _spotifySession = updated;
      await _storage.saveSpotifyWebSession(updated);
    } catch (_) {}
  }

  Future<void> deletePlaylist(String playlistId) async {
    String? spPlId;
    for (final p in _playlists) {
      if (p.id == playlistId) {
        spPlId = p.spotifyPlaylistId;
        break;
      }
    }
    _playlists = _playlists.where((p) => p.id != playlistId).toList();
    _playlistSorts.remove(playlistId);
    _speedDialPins = _speedDialPins.where((p) => p.id != playlistId).toList();
    _invalidateTrackCache();
    await _storage.savePlaylists(_playlists);
    await _storage.savePlaylistSorts(_playlistSorts);
    await _storage.saveSpeedDialPins(_speedDialPins);
    final targetSpPlId = spPlId;
    if (targetSpPlId != null &&
        targetSpPlId.isNotEmpty &&
        isSpotifyConnected &&
        !_offlineMode) {
      unawaited(_syncDeleteSpotifyPlaylist(targetSpPlId));
    }
    notifyListeners();
  }

  Future<void> _syncDeleteSpotifyPlaylist(String playlistId) async {
    final session = _spotifySession;
    if (session == null || !session.hasSession) return;
    try {
      final updated = await _spotify.deleteSpotifyPlaylist(session, playlistId);
      _spotifySession = updated;
      await _storage.saveSpotifyWebSession(updated);
    } catch (_) {}
  }

  static String _safeDownloadFileStem(String trackId) {
    final cleaned = trackId.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
    final digest = sha1.convert(utf8.encode(trackId)).toString().substring(0, 8);
    final trimmed = cleaned.length > 48 ? cleaned.substring(0, 48) : cleaned;
    return '${trimmed.isEmpty ? 'trk' : trimmed}_$digest';
  }

  /// Downloads a single track's audio stream with bounded concurrency,
  /// throttled progress updates, exponential retry backoff, alternate-source fallback,
  /// and background lyrics caching.
  Future<void> downloadTrack(
    Track rawTrack, {
    AudioQualityTier? qualityTierOverride,
    bool respectBatchCancel = false,
  }) async {
    if (!PlatformFileHelper.supportsLocalFilesystem) {
      _statusMessage = 'Offline file downloads work on Android & Windows desktop.';
      notifyListeners();
      return;
    }
    if (rawTrack.sourceType == TrackSourceType.local) {
      _statusMessage = '"${rawTrack.title}" is already a local audio file.';
      notifyListeners();
      return;
    }
    if (_offlineMode) {
      _statusMessage = 'Offline Mode is on — go online to download tracks.';
      notifyListeners();
      return;
    }

    final track = _enrichTrack(rawTrack);
    if (track.sourceType == TrackSourceType.local) {
      return;
    }
    if (_downloadTasks[track.id]?.status == DownloadStatus.downloading) return;
    _cancelledDownloadIds.remove(track.id);
    _queuedDownloadTrackMap[track.id] = track;
    _queuedDownloadTierMap[track.id] = qualityTierOverride;

    _downloadTasks[track.id] = DownloadTaskItem(
      trackId: track.id,
      title: track.title,
      artist: track.artist,
      status: DownloadStatus.queued,
    );
    notifyListeners();

    bool isCancelled() =>
        _offlineMode ||
        _cancelledDownloadIds.contains(track.id) ||
        (respectBatchCancel && _batchDownloadCancelled);

    void updateTask(
      DownloadTaskItem Function(DownloadTaskItem current) updater,
    ) {
      final current = _downloadTasks[track.id];
      if (current == null || _cancelledDownloadIds.contains(track.id)) return;
      _downloadTasks[track.id] = updater(current);
    }

    await _acquireDownloadSlot();
    try {
      if (isCancelled()) {
        if (!_cancelledDownloadIds.contains(track.id)) {
          updateTask(
            (c) => c.copyWith(
              status: DownloadStatus.failed,
              errorMessage: 'Download cancelled.',
            ),
          );
          notifyListeners();
        }
        return;
      }

      updateTask(
        (c) => c.copyWith(
          status: DownloadStatus.downloading,
          progress: 0.0,
          clearError: true,
        ),
      );
      notifyListeners();

      final tier = qualityTierOverride ?? _qualityTier;
      const maxAttempts = 3;
      Object? lastOverallError;

      for (var pass = 0; pass < maxAttempts; pass++) {
        try {
          if (pass > 0) {
            updateTask(
              (c) => c.copyWith(
                progress: 0.0,
                status: DownloadStatus.downloading,
                clearError: true,
              ),
            );
            notifyListeners();
            // Refresh YouTube visitorData before retry passes so a stale/flagged token cannot repeat.
            _youtube.invalidateVisitorData();
            final backoffMs = pass == 1 ? 1200 : 2600;
            await Future<void>.delayed(Duration(milliseconds: backoffMs));
            if (isCancelled()) {
              throw StateError('Download cancelled.');
            }
          }

          final resolvedTrack = await _youtube.resolveBestMatch(track);
          final primaryVideoId = resolvedTrack.youtubeVideoId;
          if (primaryVideoId == null || primaryVideoId.isEmpty) {
            throw StateError('No playable YouTube source found for "${track.title}".');
          }
          final dirPath = await PlatformFileHelper.getDownloadsDirectoryPath();
          final safeId = _safeDownloadFileStem(track.id);
          final previousPath = _downloadedById[track.id]?.localPath;

          ResolvedAudioStream? winningStream;
          String winningVideoId = primaryVideoId;
          String targetPath = '';
          var bytesWritten = 0;
          Object? lastDownloadError;
          var lastReportedProgress = -1.0;
          var lastReportedAt = DateTime.fromMillisecondsSinceEpoch(0);

          void reportProgress(double progress) {
            final now = DateTime.now();
            final delta = (progress - lastReportedProgress).abs();
            final elapsedMs = now.difference(lastReportedAt).inMilliseconds;
            if (progress < 1.0 && delta < 0.02 && elapsedMs < 200) {
              return;
            }
            lastReportedProgress = progress;
            lastReportedAt = now;
            final current = _downloadTasks[track.id];
            if (current == null ||
                _cancelledDownloadIds.contains(track.id) ||
                current.status != DownloadStatus.downloading) {
              return;
            }
            _downloadTasks[track.id] = current.copyWith(
              progress: progress,
              status: DownloadStatus.downloading,
            );
            notifyListeners();
          }

          Future<bool> tryVideoId(String vid) async {
            try {
              final candidates = await _youtube.getAudioStreamCandidates(
                vid,
                qualityTier: tier,
              );
              for (final streamData in candidates) {
                if (isCancelled()) return false;
                final ext = streamData.fileExtension;
                final sep = dirPath.contains('\\') ? '\\' : '/';
                final candidatePath = '$dirPath$sep$safeId.$ext';
                try {
                  bytesWritten = await PlatformFileHelper.writeStreamToFile(
                    byteStream: _youtube.openDirectByteStream(streamData),
                    targetPath: candidatePath,
                    totalBytes: streamData.totalBytes,
                    onProgress: reportProgress,
                    isCancelled: isCancelled,
                  );
                  winningStream = streamData;
                  winningVideoId = vid;
                  targetPath = candidatePath;
                  return true;
                } catch (e) {
                  lastDownloadError = e;
                }
              }
            } catch (e) {
              lastDownloadError = e;
            }
            return false;
          }

          // Try the primary match first; only search alternatives if it fails (avoids YT throttling).
          final primaryOk = await tryVideoId(primaryVideoId);
          if (!primaryOk && !isCancelled()) {
            final triedIds = <String>{primaryVideoId};
            final cleanTitle = track.displayTitle.trim().isNotEmpty
                ? track.displayTitle.trim()
                : track.title.trim();
            final fallbackQueries = <String>{
              '$cleanTitle ${track.artist} audio'.trim(),
              '$cleanTitle ${track.artist}'.trim(),
              cleanTitle,
            };
            var triedAltCount = 0;
            const maxAltVideos = 8;
            for (final query in fallbackQueries) {
              if (winningStream != null ||
                  isCancelled() ||
                  triedAltCount >= maxAltVideos) {
                break;
              }
              try {
                final alts = await _youtube.searchCandidates(
                  query,
                  expectedTitle: cleanTitle,
                  expectedArtist: track.artist,
                  expectedDurationSeconds: track.durationSeconds,
                  limit: 8,
                );
                for (final alt in alts) {
                  if (isCancelled() || triedAltCount >= maxAltVideos) break;
                  if (!triedIds.add(alt.videoId)) continue;
                  triedAltCount++;
                  if (await tryVideoId(alt.videoId)) break;
                }
              } catch (_) {}
            }
          }

          if (_cancelledDownloadIds.contains(track.id)) {
            if (targetPath.isNotEmpty) {
              try {
                await PlatformFileHelper.deleteFile(targetPath);
              } catch (_) {}
            }
            return;
          }

          if (winningStream == null) {
            throw lastDownloadError ??
                StateError('Unable to download audio stream for "${track.title}".');
          }

          // Only delete a prior downloaded copy inside Offbeat downloads (never a local library file).
          if (previousPath != null &&
              previousPath.isNotEmpty &&
              previousPath.replaceAll('\\', '/').toLowerCase() !=
                  targetPath.replaceAll('\\', '/').toLowerCase()) {
            try {
              await PlatformFileHelper.deleteFile(previousPath);
            } catch (_) {}
          }

          if (winningVideoId != primaryVideoId) {
            unawaited(saveRematchedSource(track, winningVideoId));
          }

          final offlineTrack = resolvedTrack.copyWith(
            youtubeVideoId: winningVideoId,
            localPath: targetPath,
            sourceType: TrackSourceType.offline,
            codecLabel: winningStream!.codecLabel,
            bitrateKbps: winningStream!.bitrateKbps,
            fileSizeBytes: bytesWritten,
          );

          _downloadedTracks.removeWhere((d) => d.id == offlineTrack.id);
          _downloadedTracks.insert(0, offlineTrack);
          _rebuildDownloadedIndex();
          _queuedDownloadTrackMap.remove(track.id);
          _queuedDownloadTierMap.remove(track.id);
          updateTask(
            (c) => c.copyWith(
              progress: 1.0,
              status: DownloadStatus.completed,
              clearError: true,
            ),
          );
          await _storage.saveDownloadedTracks(_downloadedTracks);
          notifyListeners();

          // Fetch synced lyrics in the background after marking Done so 100% never hangs.
          if (!_offlineMode) {
            unawaited(_cacheOfflineLyricsInBackground(offlineTrack));
          }
          return;
        } catch (e) {
          lastOverallError = e;
          if (isCancelled()) break;
        }
      }

      if (_cancelledDownloadIds.contains(track.id)) return;
      final cleanErr = YouTubeMusicService.formatUserFriendlyError(
        lastOverallError ?? 'Download failed',
        fallback: 'Download failed. Tap Retry to try again.',
      );
      updateTask(
        (c) => c.copyWith(
          status: DownloadStatus.failed,
          errorMessage: cleanErr,
        ),
      );
      _statusMessage = 'Download failed: $cleanErr';
      notifyListeners();
    } finally {
      _cancelledDownloadIds.remove(track.id);
      _releaseDownloadSlot();
    }
  }

  Future<void> _cacheOfflineLyricsInBackground(Track offlineTrack) async {
    if (_offlineMode) return;
    try {
      final lyricRes = await _lyrics.fetchLyrics(offlineTrack);
      final lrc = lyricRes.rawLrc;
      if (lrc == null || lrc.isEmpty) return;
      final idx = _downloadedTracks.indexWhere((d) => d.id == offlineTrack.id);
      if (idx < 0) return;
      _downloadedTracks[idx] = _downloadedTracks[idx].copyWith(
        cachedLyricsLrc: lrc,
      );
      _rebuildDownloadedIndex();
      await _storage.saveDownloadedTracks(_downloadedTracks);
    } catch (_) {}
  }

  bool _isUpgradingAac = false;
  bool get isUpgradingAac => _isUpgradingAac;

  static bool _isUpgradableToOpus(Track t) {
    final codec = t.codecLabel.toUpperCase();
    final path = (t.localPath ?? '').toLowerCase();
    return codec == 'AAC' ||
        codec == 'M4A' ||
        (codec != 'OPUS' && (path.endsWith('.mp4') || path.endsWith('.m4a')));
  }

  int get upgradableAacCount =>
      _downloadedTracks.where(_isUpgradableToOpus).length;

  /// Re-downloads any offline AAC/M4A tracks using High (Opus 48kHz) quality.
  Future<int> upgradeAacDownloadsToOpus() async {
    if (_isUpgradingAac) return 0;
    final targets =
        _downloadedTracks.where(_isUpgradableToOpus).toList(growable: false);
    if (targets.isEmpty) return 0;

    _isUpgradingAac = true;
    _batchDownloadCancelled = false;
    notifyListeners();

    var upgraded = 0;
    try {
      for (final track in targets) {
        if (_batchDownloadCancelled) break;
        await downloadTrack(
          track,
          qualityTierOverride: AudioQualityTier.high,
          respectBatchCancel: true,
        );
        final latest = _downloadedTracks.cast<Track?>().firstWhere(
              (d) => d?.id == track.id,
              orElse: () => null,
            );
        if (latest != null && latest.codecLabel.toUpperCase() == 'OPUS') {
          upgraded++;
        }
      }
      return upgraded;
    } finally {
      _isUpgradingAac = false;
      notifyListeners();
    }
  }

  /// Queues every non-downloaded track in a playlist for offline saving with light pacing
  /// to reduce YouTube rate-limit bursts.
  Future<void> downloadPlaylist(
    OffbeatPlaylist playlist, {
    bool resetCancelFlag = true,
  }) async {
    if (_offlineMode) return;
    if (resetCancelFlag) {
      _batchDownloadCancelled = false;
    }
    var startedAny = false;
    for (final track in playlist.tracks) {
      if (_batchDownloadCancelled || _offlineMode) break;
      final enriched = _enrichTrack(track);
      if (!enriched.isOfflineReady &&
          enriched.sourceType != TrackSourceType.local) {
        if (startedAny) {
          await Future<void>.delayed(const Duration(milliseconds: 350));
          if (_batchDownloadCancelled || _offlineMode) break;
        }
        startedAny = true;
        await downloadTrack(enriched, respectBatchCancel: true);
      }
    }
  }

  void cancelBatchDownloads() {
    _batchDownloadCancelled = true;
    notifyListeners();
  }

  Future<void> retryDownload(String trackId) async {
    final track = _queuedDownloadTrackMap[trackId] ??
        allTracks.cast<Track?>().firstWhere(
              (t) => t?.id == trackId,
              orElse: () => null,
            );
    if (track != null) {
      _batchDownloadCancelled = false;
      await downloadTrack(
        track,
        qualityTierOverride: _queuedDownloadTierMap[trackId],
      );
    }
  }

  Future<void> retryAllFailedDownloads() async {
    final failedIds = _downloadTasks.values
        .where((t) => t.status == DownloadStatus.failed)
        .map((t) => t.trackId)
        .toList(growable: false);
    if (failedIds.isEmpty) return;
    _batchDownloadCancelled = false;
    for (var i = 0; i < failedIds.length; i++) {
      if (_batchDownloadCancelled) break;
      if (i > 0) {
        await Future<void>.delayed(const Duration(milliseconds: 500));
        if (_batchDownloadCancelled) break;
      }
      await retryDownload(failedIds[i]);
    }
  }

  void clearCompletedDownloads() {
    final removedIds = _downloadTasks.entries
        .where((e) => e.value.status == DownloadStatus.completed)
        .map((e) => e.key)
        .toList();
    for (final id in removedIds) {
      _downloadTasks.remove(id);
      _queuedDownloadTrackMap.remove(id);
      _queuedDownloadTierMap.remove(id);
    }
    notifyListeners();
  }

  Future<void> deleteDownloadedTrack(Track track) async {
    if (track.sourceType == TrackSourceType.local) return;
    _cancelledDownloadIds.add(track.id);
    final storedPath = _downloadedById[track.id]?.localPath ?? track.localPath;
    if (storedPath != null && storedPath.isNotEmpty) {
      try {
        await PlatformFileHelper.deleteFile(storedPath);
      } catch (_) {}
    }
    _downloadedTracks.removeWhere((t) => t.id == track.id);
    _rebuildDownloadedIndex();
    _downloadTasks.remove(track.id);
    _queuedDownloadTrackMap.remove(track.id);
    _queuedDownloadTierMap.remove(track.id);
    await _storage.saveDownloadedTracks(_downloadedTracks);
    notifyListeners();
  }

  /// Scans a local folder on Android/Windows for audio files using deterministic IDs
  /// and merges with previously scanned folders.
  Future<int> scanLocalMusicFolder(String folderPath) async {
    if (!PlatformFileHelper.supportsLocalFilesystem) return 0;
    _setBusy(true, 'Scanning local audio folder...');
    try {
      final entries = await PlatformFileHelper.scanDirectoryForAudio(folderPath);
      final mapped = entries.map((e) {
        final parts = e.fileName.split(' - ');
        final artist = parts.length >= 2 ? parts.first.trim() : 'Local Library';
        final title =
            parts.length >= 2 ? parts.sublist(1).join(' - ').trim() : e.fileName;
        final normalizedPath = e.path.replaceAll('\\', '/').toLowerCase();
        final digest =
            sha1.convert(utf8.encode(normalizedPath)).toString().substring(0, 16);
        return Track(
          id: 'local_$digest',
          title: title,
          artist: artist,
          localPath: e.path,
          sourceType: TrackSourceType.local,
          codecLabel: e.extension,
          fileSizeBytes: e.sizeBytes,
        );
      }).toList();

      if (mapped.isNotEmpty) {
        final byId = <String, Track>{
          for (final existing in _localTracks) existing.id: existing,
        };
        for (final t in mapped) {
          byId[t.id] = t;
        }
        _localTracks = byId.values.toList();
        _invalidateTrackCache();
        await _storage.saveLocalTracks(_localTracks);
      }
      _setBusy(false, 'Found ${mapped.length} local audio files');
      return mapped.length;
    } catch (e) {
      _setBusy(false, e.toString());
      return 0;
    }
  }

  Future<void> saveSpotifyClientId(String clientId) async {
    _spotifyClientId = clientId.trim();
    await _storage.saveSpotifyClientId(_spotifyClientId);
    notifyListeners();
  }

  Future<void> configureCloudSync({
    required String supabaseUrl,
    required String anonKey,
  }) async {
    final trimmedUrl = supabaseUrl.trim();
    final trimmedKey = anonKey.trim();
    await _cloudSync.initialize(supabaseUrl: trimmedUrl, anonKey: trimmedKey);
    _supabaseUrl = trimmedUrl;
    _supabaseAnonKey = trimmedKey;
    await _storage.saveSupabaseConfig(url: _supabaseUrl, anonKey: _supabaseAnonKey);
    notifyListeners();
  }

  Future<void> signInCloud({
    required String email,
    required String password,
  }) async {
    _setBusy(true, 'Connecting offBeat Cloud account...');
    try {
      final signedEmail = await _cloudSync.signInOrSignUp(
        email: email,
        password: password,
      );
      _syncState = _syncState.copyWith(
        accountEmail: signedEmail,
        isConnected: true,
        lastSyncedAt: DateTime.now(),
      );
      await _storage.saveSyncState(_syncState);
      _setBusy(false, 'Signed in as $signedEmail');
    } catch (e) {
      _setBusy(false, e.toString());
      rethrow;
    }
  }

  Future<void> pullCloudSnapshot({bool silent = true}) async {
    if (!_cloudSync.isInitialized ||
        _cloudSync.currentUser == null ||
        _offlineMode ||
        _cloudSyncInFlight) {
      return;
    }
    _cloudSyncInFlight = true;
    if (!silent) {
      _setBusy(true, 'Checking cloud handoff...');
    }
    try {
      final remote = await _cloudSync.pullSnapshot();
      if (remote != null) {
        for (final pl in remote.playlists) {
          final existing = _playlists.cast<OffbeatPlaylist?>().firstWhere(
                (p) => p?.id == pl.id,
                orElse: () => null,
              );
          _upsertPlaylist(
            existing != null
                ? pl.copyWith(pinOffline: existing.pinOffline)
                : pl,
          );
        }
        _likedIds.addAll(remote.likedIds);
        _rematchedSources.addAll(remote.rematchedSources);
        _invalidateTrackCache();
        _syncState = remote.syncState;
        await _storage.savePlaylists(_playlists);
        await _storage.saveLikedIds(_likedIds);
        await _storage.saveRematchedSources(_rematchedSources);
        await _storage.saveSyncState(_syncState);
        notifyListeners();
      }
      if (!silent) {
        _setBusy(false, 'Synced across devices');
      }
    } catch (e) {
      if (!silent) {
        _setBusy(false, e.toString());
        rethrow;
      }
    } finally {
      _cloudSyncInFlight = false;
    }
  }

  Future<void> pushHandoffInBackground({
    required Track? currentTrack,
    required int currentPositionSeconds,
  }) async {
    if (currentTrack == null ||
        !_cloudSync.isInitialized ||
        _cloudSync.currentUser == null ||
        _offlineMode ||
        _cloudSyncInFlight) {
      return;
    }
    final now = DateTime.now().toUtc();
    if (_lastAutoHandoffTrackId == currentTrack.id &&
        (_lastAutoHandoffPos - currentPositionSeconds).abs() < 2 &&
        _lastAutoHandoffSentAt != null &&
        now.difference(_lastAutoHandoffSentAt!) < const Duration(seconds: 5)) {
      return;
    }

    _cloudSyncInFlight = true;
    try {
      final device = localDeviceName;
      final updated = await _cloudSync.updateHandoff(
        handoffTrack: currentTrack,
        handoffPositionSeconds: currentPositionSeconds,
        deviceName: device,
        updatedAt: now,
      );
      if (!updated) {
        await _cloudSync.pushSnapshot(
          playlists: _playlists,
          likedIds: _likedIds,
          rematchedSources: _rematchedSources,
          handoffTrack: currentTrack,
          handoffPositionSeconds: currentPositionSeconds,
          deviceName: device,
          updatedAt: now,
        );
      }
      _lastAutoHandoffTrackId = currentTrack.id;
      _lastAutoHandoffPos = currentPositionSeconds;
      _lastAutoHandoffSentAt = now;
      _syncState = _syncState.copyWith(
        accountEmail: _cloudSync.currentUser?.email ?? _syncState.accountEmail,
        isConnected: true,
        lastSyncedAt: now,
        handoffTrackId: currentTrack.id,
        handoffTrackTitle: currentTrack.title,
        handoffPositionSeconds: currentPositionSeconds,
        handoffDeviceName: device,
      );
      await _storage.saveSyncState(_syncState);
      notifyListeners();
    } catch (_) {
      // Background auto-handoff should never interrupt playback.
    } finally {
      _cloudSyncInFlight = false;
    }
  }

  Future<void> syncWithCloud({
    Track? currentTrack,
    int currentPositionSeconds = 0,
    DateTime? localPlaybackAt,
  }) async {
    if (_offlineMode) {
      throw StateError('Offline Mode is on — go online to sync.');
    }
    if (!_cloudSync.isInitialized || _cloudSync.currentUser == null) {
      throw StateError('Sign in to Cloud Sync first.');
    }
    if (_cloudSyncInFlight) return;
    _setBusy(true, 'Syncing Mobile & Laptop state...');
    _cloudSyncInFlight = true;
    try {
      // 1. Pull remote FIRST so an idle device never overwrites a newer handoff.
      final remote = await _cloudSync.pullSnapshot();
      if (remote != null) {
        for (final pl in remote.playlists) {
          final existing = _playlists.cast<OffbeatPlaylist?>().firstWhere(
                (p) => p?.id == pl.id,
                orElse: () => null,
              );
          _upsertPlaylist(
            existing != null
                ? pl.copyWith(pinOffline: existing.pinOffline)
                : pl,
          );
        }
        _likedIds.addAll(remote.likedIds);
        _rematchedSources.addAll(remote.rematchedSources);
        _invalidateTrackCache();
      }

      final useLocalHandoff = shouldUseLocalHandoff(
        localTrack: currentTrack,
        localPlaybackAt: localPlaybackAt,
        remoteState: remote?.syncState,
      );

      final now = DateTime.now().toUtc();
      final device = localDeviceName;
      final winningTrackId =
          useLocalHandoff ? currentTrack?.id : remote?.syncState.handoffTrackId;
      final winningTrackTitle = useLocalHandoff
          ? currentTrack?.title
          : remote?.syncState.handoffTrackTitle;
      final winningPos = useLocalHandoff
          ? currentPositionSeconds
          : (remote?.syncState.handoffPositionSeconds ?? 0);
      final winningDevice = useLocalHandoff
          ? device
          : (remote?.syncState.handoffDeviceName ?? device);
      final winningUpdatedAt = useLocalHandoff
          ? now
          : (remote?.syncState.lastSyncedAt ?? now);

      // 2. Push merged library while preserving the winning handoff snapshot.
      await _cloudSync.pushSnapshot(
        playlists: _playlists,
        likedIds: _likedIds,
        rematchedSources: _rematchedSources,
        handoffTrack: useLocalHandoff ? currentTrack : null,
        handoffPositionSeconds: winningPos,
        deviceName: winningDevice,
        handoffTrackIdOverride: winningTrackId,
        handoffTrackTitleOverride: winningTrackTitle,
        handoffDeviceNameOverride: winningDevice,
        updatedAt: winningUpdatedAt,
      );

      _syncState = SyncDeviceState(
        accountEmail: _cloudSync.currentUser?.email ??
            remote?.syncState.accountEmail ??
            _syncState.accountEmail,
        isConnected: true,
        lastSyncedAt: winningUpdatedAt,
        connectedDevices: {
          'This Device',
          if (winningDevice.isNotEmpty) winningDevice,
        }.toList(),
        handoffTrackId: winningTrackId,
        handoffTrackTitle: winningTrackTitle,
        handoffPositionSeconds: winningPos,
        handoffDeviceName: winningDevice,
      );
      if (useLocalHandoff && currentTrack != null) {
        _lastAutoHandoffTrackId = currentTrack.id;
        _lastAutoHandoffPos = currentPositionSeconds;
        _lastAutoHandoffSentAt = winningUpdatedAt;
      }

      await _storage.savePlaylists(_playlists);
      await _storage.saveLikedIds(_likedIds);
      await _storage.saveRematchedSources(_rematchedSources);
      await _storage.saveSyncState(_syncState);
      _setBusy(false, 'Synced across devices');
    } catch (e) {
      _setBusy(false, e.toString());
      rethrow;
    } finally {
      _cloudSyncInFlight = false;
    }
  }

  Future<String> exportBackupJson({bool includeSpotifySession = false}) =>
      _storage.exportLibraryJson(includeSpotifySession: includeSpotifySession);

  /// Imports and merges a public YouTube or YT Music playlist link.
  Future<OffbeatPlaylist> importYouTubePlaylistUrl(String urlOrId) async {
    if (_offlineMode) {
      throw StateError('Offline Mode is on — go online to import YouTube playlists.');
    }
    _setBusy(true, 'Importing YouTube Music playlist...');
    try {
      final data = await _youtube.importYouTubePlaylist(urlOrId);
      final plId =
          'ytpl_${YouTubeMusicService.extractPlaylistId(urlOrId) ?? DateTime.now().millisecondsSinceEpoch}';
      final imported = OffbeatPlaylist(
        id: plId,
        name: data.title,
        artworkUrl: data.artworkUrl,
        origin: PlaylistOrigin.custom,
        lastSyncedAt: DateTime.now(),
        tracks: data.tracks,
      );
      _upsertPlaylist(imported);
      await _storage.savePlaylists(_playlists);
      _setBusy(
        false,
        'Imported "${imported.name}" (${imported.tracks.length} tracks) from YT Music',
      );
      return imported;
    } catch (e) {
      _setBusy(false, e.toString());
      rethrow;
    }
  }

  /// Imports an `.m3u` / `.m3u8` playlist file into the library.
  Future<OffbeatPlaylist> importM3uPlaylist(String name, String content) async {
    final tracks = YouTubeMusicService.parseM3uContent(content);
    if (tracks.isEmpty) {
      throw StateError('No playable tracks found inside M3U file.');
    }
    final imported = OffbeatPlaylist(
      id: 'm3upl_${DateTime.now().millisecondsSinceEpoch}',
      name: name.replaceAll(RegExp(r'\.m3u8?$', caseSensitive: false), ''),
      origin: PlaylistOrigin.custom,
      lastSyncedAt: DateTime.now(),
      tracks: tracks,
    );
    _upsertPlaylist(imported);
    await _storage.savePlaylists(_playlists);
    _statusMessage = 'Imported "${imported.name}" (${tracks.length} tracks)';
    notifyListeners();
    return imported;
  }

  /// Restores playlists, liked IDs, Spotify session state, pins, and rematched sources from a JSON backup string.
  Future<({int playlistsCount, int likedCount})> restoreBackupJson(
    String rawJson,
  ) async {
    final parsed = await _storage.parseBackupJson(rawJson);
    for (final pl in parsed.playlists) {
      _upsertPlaylist(pl);
    }
    _likedIds.addAll(parsed.likedIds);
    _rematchedSources.addAll(parsed.rematchedSources);
    _invalidateTrackCache();
    for (final t in parsed.recentTracks.reversed) {
      _recentTracks.removeWhere((r) => r.id == t.id);
      _recentTracks.insert(0, t);
    }
    if (_recentTracks.length > 40) {
      _recentTracks = _recentTracks.sublist(0, 40);
    }

    if (parsed.spotifySession != null && parsed.spotifySession!.hasSession) {
      _spotifySession = parsed.spotifySession;
      _spotifySessionExpired = false;
      await _storage.saveSpotifyWebSession(_spotifySession);
    }
    if (parsed.spotifyLikedTracks.isNotEmpty) {
      _spotifyLikedTracks = parsed.spotifyLikedTracks;
      await _storage.saveSpotifyLikedTracks(_spotifyLikedTracks);
    }
    if (parsed.spotifyFolders.isNotEmpty) {
      _spotifyFolders = parsed.spotifyFolders;
      await _storage.saveSpotifyFolders(_spotifyFolders);
    }
    if (parsed.spotifySavedAlbums.isNotEmpty) {
      _spotifySavedAlbums = parsed.spotifySavedAlbums;
      await _storage.saveSpotifySavedAlbums(_spotifySavedAlbums);
    }
    if (parsed.spotifyFollowedArtists.isNotEmpty) {
      _spotifyFollowedArtists = parsed.spotifyFollowedArtists;
      await _storage.saveSpotifyFollowedArtists(_spotifyFollowedArtists);
    }
    if (parsed.speedDialPins.isNotEmpty) {
      final merged = <SpotifyHomeCardItem>[...parsed.speedDialPins];
      for (final existing in _speedDialPins) {
        if (!merged.any((p) => p.id == existing.id)) {
          merged.add(existing);
        }
      }
      _speedDialPins = merged.take(12).toList();
      await _storage.saveSpeedDialPins(_speedDialPins);
    }
    if (parsed.playlistSorts.isNotEmpty) {
      _playlistSorts.addAll(parsed.playlistSorts);
      await _storage.savePlaylistSorts(_playlistSorts);
    }
    if (parsed.smartPlaylists.isNotEmpty) {
      final byId = <String, SmartPlaylist>{
        for (final sp in _smartPlaylists) sp.id: sp,
      };
      for (final sp in parsed.smartPlaylists) {
        byId[sp.id] = sp;
      }
      _smartPlaylists = byId.values.toList();
      await _storage.saveSmartPlaylists(_smartPlaylists);
    }
    if (parsed.playStats != null) {
      _playStats = parsed.playStats!;
      await _storage.savePlayStats(_playStats);
    }
    if (parsed.pendingSpotifyLikes.isNotEmpty) {
      _pendingSpotifyLikes.addAll(parsed.pendingSpotifyLikes);
      await _storage.savePendingSpotifyLikes(_pendingSpotifyLikes);
    }
    if (parsed.autoDownloadLiked != null) {
      _autoDownloadLiked = parsed.autoDownloadLiked!;
      await _storage.saveAutoDownloadLiked(_autoDownloadLiked);
    }

    await _storage.savePlaylists(_playlists);
    await _storage.saveLikedIds(_likedIds);
    await _storage.saveRematchedSources(_rematchedSources);
    await _storage.saveRecentTracks(_recentTracks);
    final sessionNote = parsed.spotifySession != null ? ' & Spotify session' : '';
    _statusMessage =
        'Restored ${parsed.playlists.length} playlists, ${parsed.likedIds.length} likes$sessionNote.';
    notifyListeners();
    return (
      playlistsCount: parsed.playlists.length,
      likedCount: parsed.likedIds.length,
    );
  }

  void _upsertPlaylist(OffbeatPlaylist incoming) {
    final idx = _playlists.indexWhere((p) => p.id == incoming.id);
    if (idx >= 0) {
      final updated = [..._playlists];
      updated[idx] = incoming;
      _playlists = updated;
    } else {
      _playlists = [..._playlists, incoming];
    }
    _invalidateTrackCache();
  }

  void _setBusy(bool busy, [String? msg]) {
    _isBusy = busy;
    _statusMessage = msg;
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
