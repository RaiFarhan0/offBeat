import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../domain/models/playlist.dart';
import '../../domain/models/smart_playlist.dart';
import '../../domain/models/sync_state.dart';
import '../../domain/models/track.dart';
import 'spotify_web_session_client.dart';

String _encodeJsonPayload(Object value) => jsonEncode(value);

/// Persists playlists, liked/downloaded tracks, rematched sources, and preferences locally.
class LocalStorageService {
  static const _kOnboardingDone = 'offbeat_onboarding_done';
  static const _kPlaylists = 'offbeat_playlists';
  static const _kLikedIds = 'offbeat_liked_ids';
  static const _kDownloads = 'offbeat_downloaded_tracks';
  static const _kLocalTracks = 'offbeat_local_tracks';
  static const _kRecentTracks = 'offbeat_recent_tracks';
  static const _kRematchedSources = 'offbeat_rematched_sources';
  static const _kSyncState = 'offbeat_sync_state';
  static const _kQualityTier = 'offbeat_quality_tier';
  static const _kWifiOnly = 'offbeat_wifi_only';
  static const _kOfflineMode = 'offbeat_offline_mode';
  static const _kAutoRadio = 'offbeat_auto_radio';
  static const _kSponsorBlock = 'offbeat_sponsorblock';
  static const _kDarkMode = 'offbeat_dark_mode';
  static const _kThemeMode = 'offbeat_theme_mode';
  static const _kDynamicAccent = 'offbeat_dynamic_accent';
  static const _kPlaybackSpeed = 'offbeat_playback_speed';
  static const _kNormalization = 'offbeat_normalization';
  static const _kEqEnabled = 'offbeat_eq_enabled';
  static const _kEqPreset = 'offbeat_eq_preset';
  static const _kLastFmConfig = 'offbeat_lastfm_config';
  static const _kCrossfadeSec = 'offbeat_crossfade_sec';
  static const _kSlowedReverb = 'offbeat_slowed_reverb';
  static const _kLyricsOffsetMs = 'offbeat_lyrics_offset_ms';
  static const _kPreferOriginalLyrics = 'offbeat_prefer_original_lyrics';
  static const _kPlayStats = 'offbeat_play_stats';
  static const _kSpotifyClientId = 'offbeat_spotify_client_id';
  static const _kSpotifyWebSession = 'offbeat_spotify_web_session';
  static const _kSpotifyLikedTracks = 'offbeat_spotify_liked_tracks';
  static const _kSpotifyFolders = 'offbeat_spotify_folders';
  static const _kSpotifySavedAlbums = 'offbeat_spotify_saved_albums';
  static const _kSpotifyAlbumCache = 'offbeat_spotify_album_cache';
  static const _kSpotifyFollowedArtists = 'offbeat_spotify_followed_artists';
  static const _kSpeedDialPins = 'offbeat_speed_dial_pins';
  static const _kPlaylistSorts = 'offbeat_playlist_sorts';
  static const _kPendingSpotifyLikes = 'offbeat_pending_spotify_likes';
  static const _kAutoDownloadLiked = 'offbeat_auto_download_liked';
  static const _kDiscordToken = 'offbeat_discord_token';
  static const _kDiscordRpcEnabled = 'offbeat_discord_rpc_enabled';
  static const _kSupabaseUrl = 'offbeat_supabase_url';
  static const _kSupabaseAnonKey = 'offbeat_supabase_anon_key';
  static const _kSavedQueue = 'offbeat_saved_queue';
  static const _kSavedIndex = 'offbeat_saved_index';
  static const _kSavedPositionMs = 'offbeat_saved_position_ms';
  static const _kSavedShuffle = 'offbeat_saved_shuffle';
  static const _kSavedRepeat = 'offbeat_saved_repeat';
  static const _kSmartPlaylists = 'offbeat_smart_playlists';

  SharedPreferences? _cachedPrefs;
  final Map<String, int> _writeSeq = <String, int>{};

  Future<SharedPreferences> get _prefs async =>
      _cachedPrefs ??= await SharedPreferences.getInstance();

  int _nextWriteSeq(String key) {
    final next = (_writeSeq[key] ?? 0) + 1;
    _writeSeq[key] = next;
    return next;
  }

  Future<String> _encodeMaybeInBackground(Object value, {required int itemCount}) {
    if (!kIsWeb && itemCount >= 40) {
      return compute(_encodeJsonPayload, value);
    }
    return Future<String>.value(jsonEncode(value));
  }

  Future<void> _setStringSerialized(
    String key,
    Object value, {
    int itemCount = 0,
  }) async {
    final seq = _nextWriteSeq(key);
    final encoded = await _encodeMaybeInBackground(value, itemCount: itemCount);
    if (_writeSeq[key] != seq) return;
    await (await _prefs).setString(key, encoded);
  }

  Future<bool> isOnboardingDone() async =>
      (await _prefs).getBool(_kOnboardingDone) ?? false;

  Future<void> setOnboardingDone(bool value) async =>
      (await _prefs).setBool(_kOnboardingDone, value);

  Future<List<OffbeatPlaylist>> loadPlaylists() async {
    final raw = (await _prefs).getString(_kPlaylists);
    if (raw == null || raw.isEmpty) return <OffbeatPlaylist>[];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return <OffbeatPlaylist>[];
      return decoded
          .whereType<Map>()
          .map((m) => OffbeatPlaylist.fromJson(Map<String, dynamic>.from(m)))
          .toList();
    } catch (_) {
      return <OffbeatPlaylist>[];
    }
  }

  Future<void> savePlaylists(List<OffbeatPlaylist> playlists) async {
    final rawList = playlists.map((p) => p.toJson()).toList(growable: false);
    final totalTracks = playlists.fold<int>(0, (sum, p) => sum + p.tracks.length);
    await _setStringSerialized(_kPlaylists, rawList, itemCount: totalTracks);
  }

  Future<Set<String>> loadLikedIds() async {
    try {
      final list = (await _prefs).getStringList(_kLikedIds) ?? const [];
      return list.toSet();
    } catch (_) {
      return <String>{};
    }
  }

  Future<void> saveLikedIds(Set<String> ids) async {
    await (await _prefs).setStringList(_kLikedIds, ids.toList());
  }

  Future<List<Track>> loadDownloadedTracks() => _loadTrackList(_kDownloads);
  Future<void> saveDownloadedTracks(List<Track> tracks) =>
      _saveTrackList(_kDownloads, tracks);

  Future<List<Track>> loadLocalTracks() => _loadTrackList(_kLocalTracks);
  Future<void> saveLocalTracks(List<Track> tracks) =>
      _saveTrackList(_kLocalTracks, tracks);

  Future<List<Track>> loadRecentTracks() => _loadTrackList(_kRecentTracks);
  Future<void> saveRecentTracks(List<Track> tracks) =>
      _saveTrackList(_kRecentTracks, tracks);

  Future<Map<String, String>> loadRematchedSources() async {
    final raw = (await _prefs).getString(_kRematchedSources);
    if (raw == null || raw.isEmpty) return {};
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return {};
      return decoded.map((k, v) => MapEntry(k.toString(), v.toString()));
    } catch (_) {
      return {};
    }
  }

  Future<void> saveRematchedSources(Map<String, String> mapping) async {
    await (await _prefs).setString(_kRematchedSources, jsonEncode(mapping));
  }

  Future<SyncDeviceState> loadSyncState() async {
    final raw = (await _prefs).getString(_kSyncState);
    if (raw == null || raw.isEmpty) return const SyncDeviceState();
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return const SyncDeviceState();
      return SyncDeviceState.fromJson(Map<String, dynamic>.from(decoded));
    } catch (_) {
      return const SyncDeviceState();
    }
  }

  Future<void> saveSyncState(SyncDeviceState state) async {
    await (await _prefs).setString(_kSyncState, jsonEncode(state.toJson()));
  }

  Future<AudioQualityTier> loadQualityTier() async {
    final name = (await _prefs).getString(_kQualityTier);
    return AudioQualityTier.values.firstWhere(
      (q) => q.name == name,
      orElse: () => AudioQualityTier.medium,
    );
  }

  Future<void> saveQualityTier(AudioQualityTier tier) async =>
      (await _prefs).setString(_kQualityTier, tier.name);

  Future<bool> loadWifiOnly() async =>
      (await _prefs).getBool(_kWifiOnly) ?? true;
  Future<void> saveWifiOnly(bool value) async =>
      (await _prefs).setBool(_kWifiOnly, value);

  Future<bool> loadOfflineMode() async =>
      (await _prefs).getBool(_kOfflineMode) ?? false;
  Future<void> saveOfflineMode(bool value) async =>
      (await _prefs).setBool(_kOfflineMode, value);

  Future<bool> loadAutoRadio() async =>
      (await _prefs).getBool(_kAutoRadio) ?? true;
  Future<void> saveAutoRadio(bool value) async =>
      (await _prefs).setBool(_kAutoRadio, value);

  Future<bool> loadSponsorBlock() async =>
      (await _prefs).getBool(_kSponsorBlock) ?? true;
  Future<void> saveSponsorBlock(bool value) async =>
      (await _prefs).setBool(_kSponsorBlock, value);

  Future<bool> loadDarkMode() async =>
      (await _prefs).getBool(_kDarkMode) ?? false;
  Future<void> saveDarkMode(bool value) async =>
      (await _prefs).setBool(_kDarkMode, value);

  Future<String> loadThemeMode() async =>
      (await _prefs).getString(_kThemeMode) ?? 'system';
  Future<void> saveThemeMode(String value) async =>
      (await _prefs).setString(_kThemeMode, value);

  Future<bool> loadDynamicAccent() async =>
      (await _prefs).getBool(_kDynamicAccent) ?? true;
  Future<void> saveDynamicAccent(bool value) async =>
      (await _prefs).setBool(_kDynamicAccent, value);

  Future<double> loadPlaybackSpeed() async =>
      (await _prefs).getDouble(_kPlaybackSpeed) ?? 1.0;
  Future<void> savePlaybackSpeed(double value) async =>
      (await _prefs).setDouble(_kPlaybackSpeed, value);

  Future<bool> loadNormalization() async =>
      (await _prefs).getBool(_kNormalization) ?? true;
  Future<void> saveNormalization(bool value) async =>
      (await _prefs).setBool(_kNormalization, value);

  Future<bool> loadEqEnabled() async =>
      (await _prefs).getBool(_kEqEnabled) ?? false;
  Future<void> saveEqEnabled(bool value) async =>
      (await _prefs).setBool(_kEqEnabled, value);

  Future<String> loadEqPreset() async =>
      (await _prefs).getString(_kEqPreset) ?? 'Flat';
  Future<void> saveEqPreset(String value) async =>
      (await _prefs).setString(_kEqPreset, value);

  Future<int> loadCrossfadeSeconds() async =>
      (await _prefs).getInt(_kCrossfadeSec) ?? 0;
  Future<void> saveCrossfadeSeconds(int value) async =>
      (await _prefs).setInt(_kCrossfadeSec, value.clamp(0, 6));

  Future<bool> loadSlowedReverb() async =>
      (await _prefs).getBool(_kSlowedReverb) ?? false;
  Future<void> saveSlowedReverb(bool value) async =>
      (await _prefs).setBool(_kSlowedReverb, value);

  Future<int> loadLyricsOffsetMs() async =>
      (await _prefs).getInt(_kLyricsOffsetMs) ?? 0;
  Future<void> saveLyricsOffsetMs(int value) async =>
      (await _prefs).setInt(_kLyricsOffsetMs, value.clamp(-5000, 5000));

  Future<bool> loadPreferOriginalLyrics() async =>
      (await _prefs).getBool(_kPreferOriginalLyrics) ?? false;
  Future<void> savePreferOriginalLyrics(bool value) async =>
      (await _prefs).setBool(_kPreferOriginalLyrics, value);

  Future<Map<String, dynamic>> loadPlayStats() async {
    final raw = (await _prefs).getString(_kPlayStats);
    if (raw == null || raw.isEmpty) {
      return {
        'totalSeconds': 0,
        'totalPlays': 0,
        'artistCounts': <String, int>{},
        'trackCounts': <String, dynamic>{},
        'hourBuckets': <String, int>{},
      };
    }
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map) {
        return Map<String, dynamic>.from(decoded);
      }
    } catch (_) {}
    return {
      'totalSeconds': 0,
      'totalPlays': 0,
      'artistCounts': <String, int>{},
      'trackCounts': <String, dynamic>{},
      'hourBuckets': <String, int>{},
    };
  }

  Future<void> savePlayStats(Map<String, dynamic> stats) async {
    final trackCount =
        (stats['trackCounts'] is Map) ? (stats['trackCounts'] as Map).length : 0;
    await _setStringSerialized(_kPlayStats, stats, itemCount: trackCount);
  }

  Future<({String apiKey, String apiSecret, String sessionKey, String username})>
      loadLastFmConfig() async {
    final raw = (await _prefs).getString(_kLastFmConfig);
    if (raw == null || raw.isEmpty) {
      return (apiKey: '', apiSecret: '', sessionKey: '', username: '');
    }
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) {
        return (apiKey: '', apiSecret: '', sessionKey: '', username: '');
      }
      return (
        apiKey: decoded['apiKey'] is String ? decoded['apiKey'] as String : '',
        apiSecret:
            decoded['apiSecret'] is String ? decoded['apiSecret'] as String : '',
        sessionKey:
            decoded['sessionKey'] is String ? decoded['sessionKey'] as String : '',
        username:
            decoded['username'] is String ? decoded['username'] as String : '',
      );
    } catch (_) {
      return (apiKey: '', apiSecret: '', sessionKey: '', username: '');
    }
  }

  Future<void> saveLastFmConfig({
    required String apiKey,
    required String apiSecret,
    required String sessionKey,
    required String username,
  }) async {
    await (await _prefs).setString(
      _kLastFmConfig,
      jsonEncode({
        'apiKey': apiKey.trim(),
        'apiSecret': apiSecret.trim(),
        'sessionKey': sessionKey,
        'username': username,
      }),
    );
  }

  Future<String> loadSpotifyClientId() async =>
      (await _prefs).getString(_kSpotifyClientId) ?? '';
  Future<void> saveSpotifyClientId(String value) async =>
      (await _prefs).setString(_kSpotifyClientId, value.trim());

  Future<SpotifyWebSession?> loadSpotifyWebSession() async {
    final raw = (await _prefs).getString(_kSpotifyWebSession);
    if (raw == null || raw.isEmpty) return null;
    try {
      final map = jsonDecode(raw) as Map<String, dynamic>;
      final session = SpotifyWebSession.fromJson(map);
      return session.hasSession ? session : null;
    } catch (_) {
      return null;
    }
  }

  Future<void> saveSpotifyWebSession(SpotifyWebSession? session) async {
    final p = await _prefs;
    if (session == null || !session.hasSession) {
      await p.remove(_kSpotifyWebSession);
      return;
    }
    await p.setString(_kSpotifyWebSession, jsonEncode(session.toJson()));
  }

  Future<List<Track>> loadSpotifyLikedTracks() =>
      _loadTrackList(_kSpotifyLikedTracks);

  Future<void> saveSpotifyLikedTracks(List<Track> tracks) =>
      _saveTrackList(_kSpotifyLikedTracks, tracks);

  Future<List<SpotifyPlaylistFolder>> loadSpotifyFolders() async {
    final raw = (await _prefs).getString(_kSpotifyFolders);
    if (raw == null || raw.isEmpty) return const [];
    try {
      return (jsonDecode(raw) as List<dynamic>)
          .whereType<Map<String, dynamic>>()
          .map(SpotifyPlaylistFolder.fromJson)
          .toList();
    } catch (_) {
      return const [];
    }
  }

  Future<void> saveSpotifyFolders(List<SpotifyPlaylistFolder> folders) async {
    await (await _prefs).setString(
      _kSpotifyFolders,
      jsonEncode(folders.map((f) => f.toJson()).toList()),
    );
  }

  Future<List<SpotifyHomeCardItem>> loadSpotifySavedAlbums() =>
      _loadCardList(_kSpotifySavedAlbums);

  Future<void> saveSpotifySavedAlbums(List<SpotifyHomeCardItem> albums) =>
      _saveCardList(_kSpotifySavedAlbums, albums);

  Future<Map<String, Map<String, dynamic>>> loadSpotifyAlbumCache() async {
    final raw = (await _prefs).getString(_kSpotifyAlbumCache);
    if (raw == null || raw.isEmpty) return {};
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return {};
      final out = <String, Map<String, dynamic>>{};
      for (final entry in decoded.entries) {
        if (entry.value is Map) {
          out[entry.key.toString()] = Map<String, dynamic>.from(entry.value as Map);
        }
      }
      return out;
    } catch (_) {
      return {};
    }
  }

  Future<void> saveSpotifyAlbumCache(
    Map<String, Map<String, dynamic>> cache,
  ) async {
    await _setStringSerialized(_kSpotifyAlbumCache, cache, itemCount: cache.length);
  }

  Future<List<SpotifyHomeCardItem>> loadSpotifyFollowedArtists() =>
      _loadCardList(_kSpotifyFollowedArtists);

  Future<void> saveSpotifyFollowedArtists(List<SpotifyHomeCardItem> artists) =>
      _saveCardList(_kSpotifyFollowedArtists, artists);

  Future<List<SpotifyHomeCardItem>> loadSpeedDialPins() =>
      _loadCardList(_kSpeedDialPins);

  Future<void> saveSpeedDialPins(List<SpotifyHomeCardItem> pins) =>
      _saveCardList(_kSpeedDialPins, pins);

  Future<Map<String, String>> loadPlaylistSorts() async {
    final raw = (await _prefs).getString(_kPlaylistSorts);
    if (raw == null || raw.isEmpty) return {};
    try {
      final decoded = jsonDecode(raw) as Map<String, dynamic>;
      return decoded.map((k, v) => MapEntry(k, v.toString()));
    } catch (_) {
      return {};
    }
  }

  Future<void> savePlaylistSorts(Map<String, String> sorts) async {
    await (await _prefs).setString(_kPlaylistSorts, jsonEncode(sorts));
  }

  Future<Map<String, bool>> loadPendingSpotifyLikes() async {
    final raw = (await _prefs).getString(_kPendingSpotifyLikes);
    if (raw == null || raw.isEmpty) return {};
    try {
      final decoded = jsonDecode(raw) as Map<String, dynamic>;
      return decoded.map((k, v) => MapEntry(k, v == true));
    } catch (_) {
      return {};
    }
  }

  Future<void> savePendingSpotifyLikes(Map<String, bool> pending) async {
    await (await _prefs).setString(_kPendingSpotifyLikes, jsonEncode(pending));
  }

  Future<bool> loadAutoDownloadLiked() async =>
      (await _prefs).getBool(_kAutoDownloadLiked) ?? false;

  Future<void> saveAutoDownloadLiked(bool value) async =>
      (await _prefs).setBool(_kAutoDownloadLiked, value);

  Future<String> loadDiscordToken() async =>
      (await _prefs).getString(_kDiscordToken) ?? '';

  Future<void> saveDiscordToken(String value) async =>
      (await _prefs).setString(_kDiscordToken, value.trim());

  Future<bool> loadDiscordRpcEnabled() async =>
      (await _prefs).getBool(_kDiscordRpcEnabled) ?? false;

  Future<void> saveDiscordRpcEnabled(bool value) async =>
      (await _prefs).setBool(_kDiscordRpcEnabled, value);

  Future<List<SpotifyHomeCardItem>> _loadCardList(String key) async {
    final raw = (await _prefs).getString(key);
    if (raw == null || raw.isEmpty) return const [];
    try {
      return (jsonDecode(raw) as List<dynamic>)
          .whereType<Map<String, dynamic>>()
          .map(SpotifyHomeCardItem.fromJson)
          .toList();
    } catch (_) {
      return const [];
    }
  }

  Future<void> _saveCardList(
    String key,
    List<SpotifyHomeCardItem> items,
  ) async {
    await (await _prefs).setString(
      key,
      jsonEncode(items.map((i) => i.toJson()).toList()),
    );
  }

  Future<({String url, String anonKey})> loadSupabaseConfig() async {
    final p = await _prefs;
    return (
      url: p.getString(_kSupabaseUrl) ?? '',
      anonKey: p.getString(_kSupabaseAnonKey) ?? '',
    );
  }

  Future<void> saveSupabaseConfig({
    required String url,
    required String anonKey,
  }) async {
    final p = await _prefs;
    await p.setString(_kSupabaseUrl, url.trim());
    await p.setString(_kSupabaseAnonKey, anonKey.trim());
  }

  Future<List<SmartPlaylist>> loadSmartPlaylists() async {
    final raw = (await _prefs).getString(_kSmartPlaylists);
    if (raw == null || raw.isEmpty) return <SmartPlaylist>[];
    try {
      final list = jsonDecode(raw) as List<dynamic>;
      return list
          .whereType<Map<String, dynamic>>()
          .map(SmartPlaylist.fromJson)
          .toList();
    } catch (_) {
      return <SmartPlaylist>[];
    }
  }

  Future<void> saveSmartPlaylists(List<SmartPlaylist> playlists) async {
    final rawList = playlists.map((p) => p.toJson()).toList(growable: false);
    await (await _prefs).setString(_kSmartPlaylists, jsonEncode(rawList));
  }

  /// Persists the active playback queue, index, position, shuffle, and repeat mode.
  Future<void> savePlaybackSession(
    List<Track> queue,
    int currentIndex,
    int positionMs,
    bool shuffle,
    OffbeatRepeatMode repeat,
  ) async {
    final p = await _prefs;
    if (queue.isEmpty || currentIndex < 0 || currentIndex >= queue.length) {
      _nextWriteSeq(_kSavedQueue);
      await p.remove(_kSavedQueue);
      await p.remove(_kSavedIndex);
      await p.remove(_kSavedPositionMs);
      await p.setBool(_kSavedShuffle, shuffle);
      await p.setString(_kSavedRepeat, repeat.name);
      return;
    }
    final seq = _nextWriteSeq(_kSavedQueue);
    final rawQueue = queue.map((t) => t.toJson()).toList(growable: false);
    final encoded = await _encodeMaybeInBackground(rawQueue, itemCount: rawQueue.length);
    if (_writeSeq[_kSavedQueue] != seq) return;
    await p.setString(_kSavedQueue, encoded);
    await p.setInt(_kSavedIndex, currentIndex);
    await p.setInt(_kSavedPositionMs, positionMs < 0 ? 0 : positionMs);
    await p.setBool(_kSavedShuffle, shuffle);
    await p.setString(_kSavedRepeat, repeat.name);
  }

  /// Loads the previously persisted playback queue, index, position, shuffle, and repeat mode.
  Future<({
    List<Track> queue,
    int currentIndex,
    int positionMs,
    bool shuffle,
    OffbeatRepeatMode repeat,
  })> loadPlaybackSession() async {
    final p = await _prefs;
    final rawQueue = p.getString(_kSavedQueue);
    final savedIndex = p.getInt(_kSavedIndex) ?? -1;
    final savedPosMs = p.getInt(_kSavedPositionMs) ?? 0;
    final shuffle = p.getBool(_kSavedShuffle) ?? false;
    final repeatStr = p.getString(_kSavedRepeat);
    final repeat = OffbeatRepeatMode.values.firstWhere(
      (r) => r.name == repeatStr,
      orElse: () => OffbeatRepeatMode.off,
    );

    if (rawQueue == null || rawQueue.isEmpty) {
      return (
        queue: const <Track>[],
        currentIndex: -1,
        positionMs: 0,
        shuffle: shuffle,
        repeat: repeat,
      );
    }

    try {
      final decoded = jsonDecode(rawQueue) as List<dynamic>;
      final queue = decoded
          .whereType<Map<String, dynamic>>()
          .map(Track.fromJson)
          .toList();
      final validIndex =
          (savedIndex >= 0 && savedIndex < queue.length) ? savedIndex : -1;
      return (
        queue: queue,
        currentIndex: validIndex,
        positionMs: savedPosMs < 0 ? 0 : savedPosMs,
        shuffle: shuffle,
        repeat: repeat,
      );
    } catch (_) {
      return (
        queue: const <Track>[],
        currentIndex: -1,
        positionMs: 0,
        shuffle: shuffle,
        repeat: repeat,
      );
    }
  }

  /// Serializes the user library for 1-click JSON backup or transfer.
  /// Excludes plaintext Spotify session cookies by default unless [includeSpotifySession] is true.
  Future<String> exportLibraryJson({bool includeSpotifySession = false}) async {
    final playlists = await loadPlaylists();
    final likedIds = await loadLikedIds();
    final rematches = await loadRematchedSources();
    final recent = await loadRecentTracks();
    final spotifySession =
        includeSpotifySession ? await loadSpotifyWebSession() : null;
    final spotifyLiked = await loadSpotifyLikedTracks();
    final spotifyFolders = await loadSpotifyFolders();
    final spotifySavedAlbums = await loadSpotifySavedAlbums();
    final spotifyFollowedArtists = await loadSpotifyFollowedArtists();
    final speedDialPins = await loadSpeedDialPins();
    final playlistSorts = await loadPlaylistSorts();
    final smartPlaylists = await loadSmartPlaylists();
    final playStats = await loadPlayStats();
    final pendingSpotifyLikes = await loadPendingSpotifyLikes();
    final autoDownloadLiked = await loadAutoDownloadLiked();
    return const JsonEncoder.withIndent('  ').convert({
      'app': 'Offbeat',
      'version': 3,
      'exportedAt': DateTime.now().toIso8601String(),
      'playlists': playlists.map((p) => p.toJson()).toList(),
      'likedIds': likedIds.toList(),
      'rematchedSources': rematches,
      'recentTracks': recent.map((t) => t.toJson()).toList(),
      if (includeSpotifySession &&
          spotifySession != null &&
          spotifySession.hasSession)
        'spotifySession': spotifySession.toJson(),
      if (spotifyLiked.isNotEmpty)
        'spotifyLikedTracks': spotifyLiked.map((t) => t.toJson()).toList(),
      if (spotifyFolders.isNotEmpty)
        'spotifyFolders': spotifyFolders.map((f) => f.toJson()).toList(),
      if (spotifySavedAlbums.isNotEmpty)
        'spotifySavedAlbums': spotifySavedAlbums.map((a) => a.toJson()).toList(),
      if (spotifyFollowedArtists.isNotEmpty)
        'spotifyFollowedArtists':
            spotifyFollowedArtists.map((a) => a.toJson()).toList(),
      if (speedDialPins.isNotEmpty)
        'speedDialPins': speedDialPins.map((p) => p.toJson()).toList(),
      if (playlistSorts.isNotEmpty) 'playlistSorts': playlistSorts,
      if (smartPlaylists.isNotEmpty)
        'smartPlaylists': smartPlaylists.map((s) => s.toJson()).toList(),
      'playStats': playStats,
      if (pendingSpotifyLikes.isNotEmpty)
        'pendingSpotifyLikes': pendingSpotifyLikes,
      'autoDownloadLiked': autoDownloadLiked,
    });
  }

  /// Imports and validates a JSON library backup exported from Offbeat.
  Future<({
    List<OffbeatPlaylist> playlists,
    Set<String> likedIds,
    Map<String, String> rematchedSources,
    List<Track> recentTracks,
    SpotifyWebSession? spotifySession,
    List<Track> spotifyLikedTracks,
    List<SpotifyPlaylistFolder> spotifyFolders,
    List<SpotifyHomeCardItem> spotifySavedAlbums,
    List<SpotifyHomeCardItem> spotifyFollowedArtists,
    List<SpotifyHomeCardItem> speedDialPins,
    Map<String, String> playlistSorts,
    List<SmartPlaylist> smartPlaylists,
    Map<String, dynamic>? playStats,
    Map<String, bool> pendingSpotifyLikes,
    bool? autoDownloadLiked,
  })> parseBackupJson(String raw) async {
    final decodedRoot = jsonDecode(raw);
    if (decodedRoot is! Map) {
      throw const FormatException('Backup JSON must be an object.');
    }
    final decoded = Map<String, dynamic>.from(decodedRoot);

    List<T> parseObjList<T>(
      String key,
      T Function(Map<String, dynamic>) fromJson,
    ) {
      final rawList = decoded[key];
      if (rawList is! List) return <T>[];
      final out = <T>[];
      for (final item in rawList) {
        if (item is Map) {
          try {
            out.add(fromJson(Map<String, dynamic>.from(item)));
          } catch (_) {}
        }
      }
      return out;
    }

    final playlists = parseObjList('playlists', OffbeatPlaylist.fromJson);
    final rawLiked = decoded['likedIds'];
    final likedIds = rawLiked is List
        ? rawLiked.whereType<String>().toSet()
        : <String>{};
    final rematches = <String, String>{};
    final rawRematches = decoded['rematchedSources'];
    if (rawRematches is Map) {
      for (final entry in rawRematches.entries) {
        rematches[entry.key.toString()] = entry.value.toString();
      }
    }
    final recent = parseObjList('recentTracks', Track.fromJson);

    SpotifyWebSession? spotifySession;
    final rawSession = decoded['spotifySession'];
    if (rawSession is Map) {
      try {
        final parsedSession =
            SpotifyWebSession.fromJson(Map<String, dynamic>.from(rawSession));
        if (parsedSession.hasSession) {
          spotifySession = parsedSession;
        }
      } catch (_) {
        spotifySession = null;
      }
    }

    final spotifyLikedTracks = parseObjList('spotifyLikedTracks', Track.fromJson);
    final spotifyFolders =
        parseObjList('spotifyFolders', SpotifyPlaylistFolder.fromJson);
    final spotifySavedAlbums =
        parseObjList('spotifySavedAlbums', SpotifyHomeCardItem.fromJson);
    final spotifyFollowedArtists =
        parseObjList('spotifyFollowedArtists', SpotifyHomeCardItem.fromJson);
    final speedDialPins =
        parseObjList('speedDialPins', SpotifyHomeCardItem.fromJson);
    final playlistSorts = <String, String>{};
    final rawSorts = decoded['playlistSorts'];
    if (rawSorts is Map) {
      for (final entry in rawSorts.entries) {
        playlistSorts[entry.key.toString()] = entry.value.toString();
      }
    }
    final smartPlaylists = parseObjList('smartPlaylists', SmartPlaylist.fromJson);
    final rawStats = decoded['playStats'];
    final playStats =
        rawStats is Map ? Map<String, dynamic>.from(rawStats) : null;
    final pendingSpotifyLikes = <String, bool>{};
    final rawPendingLikes = decoded['pendingSpotifyLikes'];
    if (rawPendingLikes is Map) {
      for (final entry in rawPendingLikes.entries) {
        pendingSpotifyLikes[entry.key.toString()] = entry.value == true;
      }
    }
    final autoDownloadLiked = decoded['autoDownloadLiked'] is bool
        ? decoded['autoDownloadLiked'] as bool
        : null;

    return (
      playlists: playlists,
      likedIds: likedIds,
      rematchedSources: rematches,
      recentTracks: recent,
      spotifySession: spotifySession,
      spotifyLikedTracks: spotifyLikedTracks,
      spotifyFolders: spotifyFolders,
      spotifySavedAlbums: spotifySavedAlbums,
      spotifyFollowedArtists: spotifyFollowedArtists,
      speedDialPins: speedDialPins,
      playlistSorts: playlistSorts,
      smartPlaylists: smartPlaylists,
      playStats: playStats,
      pendingSpotifyLikes: pendingSpotifyLikes,
      autoDownloadLiked: autoDownloadLiked,
    );
  }

  Future<List<Track>> _loadTrackList(String key) async {
    final raw = (await _prefs).getString(key);
    if (raw == null || raw.isEmpty) return <Track>[];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return <Track>[];
      return decoded
          .whereType<Map>()
          .map((m) => Track.fromJson(Map<String, dynamic>.from(m)))
          .toList();
    } catch (_) {
      return <Track>[];
    }
  }

  Future<void> _saveTrackList(String key, List<Track> tracks) async {
    final rawList = tracks.map((t) => t.toJson()).toList(growable: false);
    await _setStringSerialized(key, rawList, itemCount: rawList.length);
  }
}
