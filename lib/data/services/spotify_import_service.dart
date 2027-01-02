import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;

import '../../domain/models/playlist.dart';
import '../../domain/models/track.dart';
import 'spotify_web_session_client.dart';
import 'web_cors_client.dart';

export 'spotify_web_session_client.dart'
    show
        SpotifyArtistOverviewData,
        SpotifyHomeCardItem,
        SpotifyHomeCategory,
        SpotifyHomeFeedData,
        SpotifyHomeItemKind,
        SpotifyHomeShelf,
        SpotifyPlaylistFolder,
        SpotifySearchResultData,
        SpotifySessionExpiredException,
        SpotifyTimeRange,
        SpotifyTotp,
        SpotifyWebSession;

/// Imports Spotify playlists via public link, 1-tap WebView cookie session (no API key), or OAuth PKCE.
class SpotifyImportService {
  SpotifyImportService({http.Client? client})
      : _client = client ?? createOffbeatHttpClient() {
    _webClient = SpotifyWebSessionClient(client: _client);
  }

  final http.Client _client;
  late final SpotifyWebSessionClient _webClient;
  static const MethodChannel _spotifyAuthChannel =
      MethodChannel('com.offbeat.offbeat/spotify_auth');
  static const String defaultRedirectUri = 'offbeat://spotify-callback';

  static bool get supportsNativeWebLogin =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  /// Opens the native Android Spotify login WebView and returns captured `sp_dc` / `sp_t` cookies.
  Future<({String spDc, String? spT})?> launchNativeWebLogin() async {
    if (!supportsNativeWebLogin) return null;
    final res = await _spotifyAuthChannel.invokeMapMethod<String, dynamic>(
      'loginSpotify',
    );
    if (res == null) return null;
    final spDc = (res['spDc'] as String?)?.trim() ?? '';
    if (spDc.isEmpty) return null;
    final spT = (res['spT'] as String?)?.trim();
    return (spDc: spDc, spT: (spT != null && spT.isNotEmpty) ? spT : null);
  }

  /// Clears Spotify cookies from Android WebView so the user can switch accounts cleanly.
  Future<void> clearNativeWebSession() async {
    if (!supportsNativeWebLogin) return;
    try {
      await _spotifyAuthChannel.invokeMethod<bool>('clearSpotifySession');
    } catch (_) {}
  }

  /// Authenticates a captured `sp_dc` cookie and fetches account profile metadata.
  Future<SpotifyWebSession> loginWithSpDc(String spDc, {String? spT}) =>
      _webClient.loginWithSpDc(spDc, spT: spT);

  /// Pulls all user playlists (including folders), Liked Songs, Saved Albums & Followed Artists.
  Future<({
    SpotifyWebSession session,
    List<OffbeatPlaylist> playlists,
    List<SpotifyPlaylistFolder> folders,
    List<Track> likedSongs,
    List<SpotifyHomeCardItem> savedAlbums,
    List<SpotifyHomeCardItem> followedArtists,
  })> syncSessionLibrary(SpotifyWebSession session) =>
      _webClient.syncLibrary(session);

  /// Searches Spotify Tracks, Albums, Artists, and Playlists via Pathfinder `searchDesktop`.
  Future<SpotifySearchResultData> searchSession(
    SpotifyWebSession session,
    String query, {
    int offset = 0,
    int limit = 20,
  }) =>
      _webClient.search(session, query, offset: offset, limit: limit);

  /// Fetches Spotify artist overview (`queryArtistOverview`).
  Future<SpotifyArtistOverviewData?> fetchArtistOverview(
    SpotifyWebSession session,
    String artistId,
  ) =>
      _webClient.fetchArtistOverview(session, artistId);

  /// Fetches user's top Spotify tracks via REST `me/top/tracks`.
  Future<({SpotifyWebSession session, List<Track> tracks})> fetchTopTracks(
    SpotifyWebSession session, {
    SpotifyTimeRange timeRange = SpotifyTimeRange.mediumTerm,
  }) =>
      _webClient.fetchTopTracks(session, timeRange: timeRange);

  /// Fetches user's top Spotify artists via REST `me/top/artists`.
  Future<({SpotifyWebSession session, List<SpotifyHomeCardItem> artists})>
      fetchTopArtists(
    SpotifyWebSession session, {
    SpotifyTimeRange timeRange = SpotifyTimeRange.mediumTerm,
  }) =>
      _webClient.fetchTopArtists(session, timeRange: timeRange);

  Future<SpotifyWebSession> addTracksToSpotifyLibrary(
    SpotifyWebSession session,
    List<String> trackUris,
  ) =>
      _webClient.addToLibrary(session, trackUris);

  Future<SpotifyWebSession> removeTracksFromSpotifyLibrary(
    SpotifyWebSession session,
    List<String> trackUris,
  ) =>
      _webClient.removeFromLibrary(session, trackUris);

  Future<SpotifyWebSession> addTracksToSpotifyPlaylist(
    SpotifyWebSession session,
    String playlistId,
    List<String> trackUris,
  ) =>
      _webClient.addToPlaylist(session, playlistId, trackUris);

  Future<SpotifyWebSession> removeTracksFromSpotifyPlaylist(
    SpotifyWebSession session,
    String playlistId,
    List<String> itemUids,
  ) =>
      _webClient.removeFromPlaylist(session, playlistId, itemUids);

  Future<SpotifyWebSession> moveItemsInSpotifyPlaylist(
    SpotifyWebSession session,
    String playlistId,
    List<String> itemUids, {
    String? beforeUid,
  }) =>
      _webClient.moveItemsInPlaylist(session, playlistId, itemUids, beforeUid: beforeUid);

  Future<({SpotifyWebSession session, String playlistId})> createSpotifyPlaylist(
    SpotifyWebSession session,
    String name,
  ) =>
      _webClient.createPlaylist(session, name);

  Future<SpotifyWebSession> renameSpotifyPlaylist(
    SpotifyWebSession session,
    String playlistId,
    String newName,
  ) =>
      _webClient.renamePlaylist(session, playlistId, newName);

  Future<SpotifyWebSession> deleteSpotifyPlaylist(
    SpotifyWebSession session,
    String playlistId,
  ) =>
      _webClient.deletePlaylist(session, playlistId);

  /// Fetches Spotify's personalized Home feed (or category page), Music category chips, and New Releases.
  Future<SpotifyHomeFeedData> fetchHomeFeed(
    SpotifyWebSession session, {
    String? categoryUri,
  }) =>
      _webClient.fetchHomeFeed(session, categoryUri: categoryUri);

  /// Fetches any Spotify playlist (such as Daily Mix / Discover Weekly) by ID.
  Future<({SpotifyWebSession session, OffbeatPlaylist? playlist})>
      fetchPlaylistById(SpotifyWebSession session, String playlistId) =>
          _webClient.fetchPlaylistById(session, playlistId);

  /// Fetches a full Spotify album by ID via Pathfinder `getAlbum`.
  Future<({
    SpotifyWebSession session,
    String title,
    String artist,
    String releaseYear,
    String? artworkUrl,
    List<Track> tracks,
  })> fetchAlbumById(SpotifyWebSession session, String albumId) =>
      _webClient.fetchAlbumById(session, albumId);

  static final RegExp _playlistIdRegex = RegExp(
    r'open\.spotify\.com/(?:intl-[a-zA-Z-]+/)?(?:embed/)?(?:user/[^/]+/)?playlist/([a-zA-Z0-9]+)',
    caseSensitive: false,
  );
  static final RegExp _playlistUriRegex = RegExp(r'^spotify:playlist:([a-zA-Z0-9]+)$');

  /// Extracts playlist ID from a Spotify URL, URI, or raw 22-char ID string.
  static String? extractPlaylistId(String input) {
    final trimmed = input.trim();
    final uriMatch = _playlistUriRegex.firstMatch(trimmed);
    if (uriMatch != null) return uriMatch.group(1);
    final match = _playlistIdRegex.firstMatch(trimmed);
    if (match != null) return match.group(1);
    if (RegExp(r'^[a-zA-Z0-9]{22}$').hasMatch(trimmed)) return trimmed;
    return null;
  }

  /// Imports any public Spotify playlist URL without requiring user login or API keys.
  Future<OffbeatPlaylist> importPublicPlaylist(String playlistUrlOrId) async {
    final playlistId = extractPlaylistId(playlistUrlOrId);
    if (playlistId == null) {
      throw FormatException('Invalid Spotify playlist link or ID.');
    }

    final embedUri = Uri.parse('https://open.spotify.com/embed/playlist/$playlistId');
    final response = await _client.get(
      embedUri,
      headers: const {
        'User-Agent':
            'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36',
      },
    ).timeout(const Duration(seconds: 15));

    if (response.statusCode != 200) {
      throw StateError(
        'Could not fetch public Spotify playlist (HTTP ${response.statusCode}).',
      );
    }

    final html = response.body;
    final nextDataMatch = RegExp(
      r'<script id="__NEXT_DATA__" type="application/json">(.*?)</script>',
      dotAll: true,
    ).firstMatch(html);

    if (nextDataMatch == null) {
      throw StateError('Unable to parse Spotify playlist metadata from page.');
    }

    final decoded = jsonDecode(nextDataMatch.group(1)!);
    final jsonMap = decoded is Map ? Map<String, dynamic>.from(decoded) : const <String, dynamic>{};
    final props = jsonMap['props'];
    final pageProps = props is Map ? props['pageProps'] : null;
    final state = pageProps is Map ? pageProps['state'] : null;
    final data = state is Map ? state['data'] : null;
    final entityRaw = data is Map ? data['entity'] : null;
    final entity = entityRaw is Map ? Map<String, dynamic>.from(entityRaw) : null;

    if (entity == null) {
      throw StateError('Spotify playlist appears empty or private.');
    }

    final playlistName = entity['name'] is String
        ? entity['name'] as String
        : 'Spotify Import';
    final coverArt = entity['coverArt'];
    final coverImages = coverArt is Map ? coverArt['sources'] : null;
    final coverUrl = (coverImages is List &&
            coverImages.isNotEmpty &&
            coverImages.first is Map)
        ? (coverImages.first as Map)['url'] as String?
        : null;

    final trackListRaw = entity['trackList'] as List<dynamic>? ?? const [];
    final tracks = <Track>[];

    for (var i = 0; i < trackListRaw.length; i++) {
      final item = trackListRaw[i];
      if (item is! Map<String, dynamic>) continue;
      final title = (item['title'] as String? ?? '').trim();
      final artist = (item['subtitle'] as String? ?? 'Unknown Artist')
          .replaceAll('\u00A0', ' ')
          .trim();
      final durationMs = (item['duration'] as num?)?.toInt() ?? 0;
      final uri = item['uri'] as String? ?? '';
      final spId = uri.startsWith('spotify:track:')
          ? uri.replaceFirst('spotify:track:', '')
          : '';
      final trackId = spId.isNotEmpty ? 'sp_$spId' : 'sp_${playlistId}_$i';

      if (title.isEmpty) continue;
      tracks.add(
        Track(
          id: trackId,
          title: title,
          artist: artist,
          durationSeconds: durationMs ~/ 1000,
          artworkUrl: null,
          spotifyTrackId: spId.isNotEmpty ? spId : null,
          sourceType: TrackSourceType.ytStream,
        ),
      );
    }

    // Hydrate individual track covers for the first 12 tracks cleanly in batches.
    final hydrated = await hydrateTracksArtwork(tracks, maxCount: 12);

    return OffbeatPlaylist(
      id: 'sp_pl_$playlistId',
      name: playlistName,
      origin: PlaylistOrigin.spotify,
      spotifyPlaylistId: playlistId,
      spotifyUrl: 'https://open.spotify.com/playlist/$playlistId',
      artworkUrl: coverUrl,
      tracks: hydrated,
      lastSyncedAt: DateTime.now(),
    );
  }

  /// Fetches an individual song's real Spotify album cover via Spotify's free oEmbed endpoint.
  Future<String?> fetchTrackArtwork(String spotifyTrackId) async {
    if (spotifyTrackId.isEmpty) return null;
    try {
      final uri = Uri.https('open.spotify.com', '/oembed', {
        'url': 'https://open.spotify.com/track/${Uri.encodeComponent(spotifyTrackId)}',
      });
      final res = await _client.get(uri).timeout(const Duration(seconds: 6));
      if (res.statusCode != 200) return null;
      final decoded = jsonDecode(utf8.decode(res.bodyBytes));
      return decoded is Map ? decoded['thumbnail_url'] as String? : null;
    } catch (_) {
      return null;
    }
  }

  /// Resolves missing per-track artwork for up to [maxCount] Spotify tracks in small parallel batches.
  Future<List<Track>> hydrateTracksArtwork(
    List<Track> tracks, {
    int maxCount = 20,
  }) async {
    final result = List<Track>.of(tracks);
    final pendingIndices = <int>[];
    for (var i = 0; i < result.length && pendingIndices.length < maxCount; i++) {
      final t = result[i];
      if ((t.artworkUrl == null || t.artworkUrl!.isEmpty) &&
          t.spotifyTrackId != null &&
          t.spotifyTrackId!.isNotEmpty) {
        pendingIndices.add(i);
      }
    }

    for (var start = 0; start < pendingIndices.length; start += 5) {
      final batch = pendingIndices.skip(start).take(5).toList();
      final urls = await Future.wait(
        batch.map((idx) => fetchTrackArtwork(result[idx].spotifyTrackId!)),
      );
      for (var j = 0; j < batch.length; j++) {
        final art = urls[j];
        if (art != null && art.isNotEmpty) {
          result[batch[j]] = result[batch[j]].copyWith(artworkUrl: art);
        }
      }
    }
    return result;
  }

  /// Generates a PKCE verifier, CSRF state, and authorization URL for full Spotify account login.
  ({String codeVerifier, Uri authorizeUri}) createPkceAuthRequest({
    required String clientId,
    String redirectUri = defaultRedirectUri,
  }) {
    final verifier = _generateRandomVerifier();
    final state = _generateRandomVerifier().substring(0, 24);
    final challengeBytes = sha256.convert(utf8.encode(verifier)).bytes;
    final challenge = base64UrlEncode(challengeBytes).replaceAll('=', '');

    final authorizeUri = Uri.https('accounts.spotify.com', '/authorize', {
      'response_type': 'code',
      'client_id': clientId,
      'scope': 'user-library-read playlist-read-private playlist-read-collaborative',
      'code_challenge_method': 'S256',
      'code_challenge': challenge,
      'state': state,
      'redirect_uri': redirectUri,
    });

    return (codeVerifier: verifier, authorizeUri: authorizeUri);
  }

  /// Exchanges an OAuth PKCE authorization code for a Spotify access token.
  Future<String> exchangeCodeForToken({
    required String clientId,
    required String code,
    required String codeVerifier,
    String redirectUri = defaultRedirectUri,
  }) async {
    final res = await _client.post(
      Uri.https('accounts.spotify.com', '/api/token'),
      headers: const {'Content-Type': 'application/x-www-form-urlencoded'},
      body: {
        'client_id': clientId,
        'grant_type': 'authorization_code',
        'code': code,
        'redirect_uri': redirectUri,
        'code_verifier': codeVerifier,
      },
    ).timeout(const Duration(seconds: 15));
    if (res.statusCode != 200) {
      throw StateError('Spotify token exchange failed (${res.statusCode}).');
    }
    final decoded = jsonDecode(utf8.decode(res.bodyBytes));
    final token = decoded is Map ? decoded['access_token'] as String? : null;
    if (token == null || token.isEmpty) {
      throw StateError('Spotify access token missing from response.');
    }
    return token;
  }

  /// Fetches user's Spotify playlists and tracks using a valid OAuth access token.
  Future<List<OffbeatPlaylist>> fetchUserPlaylists(String accessToken) async {
    final res = await _client.get(
      Uri.https('api.spotify.com', '/v1/me/playlists', {'limit': '25'}),
      headers: {'Authorization': 'Bearer $accessToken'},
    ).timeout(const Duration(seconds: 15));
    if (res.statusCode != 200) {
      throw StateError('Failed to load Spotify playlists (${res.statusCode}).');
    }
    final decoded = jsonDecode(utf8.decode(res.bodyBytes));
    final items = (decoded is Map && decoded['items'] is List)
        ? decoded['items'] as List
        : const [];

    final playlists = <OffbeatPlaylist>[];
    for (final raw in items) {
      if (raw is! Map) continue;
      final id = raw['id'] is String ? raw['id'] as String : '';
      if (id.isEmpty) continue;
      final name = raw['name'] is String ? raw['name'] as String : 'Spotify Playlist';
      final images = raw['images'];
      final art = (images is List && images.isNotEmpty && images.first is Map)
          ? (images.first as Map)['url'] as String?
          : null;
      final tracks = await _fetchPlaylistTracks(accessToken, id);
      playlists.add(
        OffbeatPlaylist(
          id: 'sp_pl_$id',
          name: name,
          origin: PlaylistOrigin.spotify,
          spotifyPlaylistId: id,
          spotifyUrl: 'https://open.spotify.com/playlist/$id',
          artworkUrl: art,
          tracks: tracks,
          lastSyncedAt: DateTime.now(),
        ),
      );
    }
    return playlists;
  }

  Future<List<Track>> _fetchPlaylistTracks(
    String accessToken,
    String playlistId,
  ) async {
    final res = await _client.get(
      Uri.https(
        'api.spotify.com',
        '/v1/playlists/${Uri.encodeComponent(playlistId)}/tracks',
        {'limit': '100'},
      ),
      headers: {'Authorization': 'Bearer $accessToken'},
    ).timeout(const Duration(seconds: 15));
    if (res.statusCode != 200) {
      throw StateError(
        'Failed to load tracks for Spotify playlist (HTTP ${res.statusCode}).',
      );
    }
    final decoded = jsonDecode(utf8.decode(res.bodyBytes));
    final items = (decoded is Map && decoded['items'] is List)
        ? decoded['items'] as List
        : const [];
    final tracks = <Track>[];

    for (final entry in items) {
      if (entry is! Map) continue;
      final t = entry['track'];
      if (t is! Map) continue;
      final id = t['id'] as String?;
      final title = t['name'] as String?;
      if (id == null || title == null) continue;
      final artists = (t['artists'] is List ? t['artists'] as List : const [])
          .whereType<Map>()
          .map((a) => a['name'] is String ? a['name'] as String : '')
          .where((n) => n.isNotEmpty)
          .join(', ');
      final albumObj = t['album'];
      final album = (albumObj is Map && albumObj['name'] is String)
          ? albumObj['name'] as String
          : '';
      final images = albumObj is Map ? albumObj['images'] : null;
      final art = (images is List && images.isNotEmpty && images.first is Map)
          ? (images.first as Map)['url'] as String?
          : null;
      tracks.add(
        Track(
          id: 'sp_$id',
          title: title,
          artist: artists.isEmpty ? 'Unknown Artist' : artists,
          album: album,
          durationSeconds: ((t['duration_ms'] as num?)?.toInt() ?? 0) ~/ 1000,
          artworkUrl: art,
          spotifyTrackId: id,
          sourceType: TrackSourceType.ytStream,
        ),
      );
    }
    return tracks;
  }

  String _generateRandomVerifier() {
    const chars =
        'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~';
    final rand = Random.secure();
    return List.generate(64, (_) => chars[rand.nextInt(chars.length)]).join();
  }
}
