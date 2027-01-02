import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;

import '../../domain/models/playlist.dart';
import '../../domain/models/track.dart';

/// Spotify Music browse category chip shown on the Home screen.
class SpotifyHomeCategory {
  const SpotifyHomeCategory({required this.uri, required this.title});

  final String uri;
  final String title;
}

/// Kind of card displayed in a Spotify Home shelf.
enum SpotifyHomeItemKind { playlist, album, artist }

/// Card item inside a Spotify Home, Library, or Browse shelf.
class SpotifyHomeCardItem {
  const SpotifyHomeCardItem({
    required this.kind,
    required this.id,
    required this.uri,
    required this.title,
    required this.subtitle,
    this.imageUrl,
  });

  final SpotifyHomeItemKind kind;
  final String id;
  final String uri;
  final String title;
  final String subtitle;
  final String? imageUrl;

  Map<String, dynamic> toJson() {
    return {
      'kind': kind.name,
      'id': id,
      'uri': uri,
      'title': title,
      'subtitle': subtitle,
      'imageUrl': imageUrl,
    };
  }

  factory SpotifyHomeCardItem.fromJson(Map<String, dynamic> json) {
    final kindStr = json['kind'] as String? ?? SpotifyHomeItemKind.playlist.name;
    final parsedKind = SpotifyHomeItemKind.values.firstWhere(
      (k) => k.name == kindStr,
      orElse: () => SpotifyHomeItemKind.playlist,
    );
    return SpotifyHomeCardItem(
      kind: parsedKind,
      id: json['id'] as String? ?? '',
      uri: json['uri'] as String? ?? '',
      title: json['title'] as String? ?? '',
      subtitle: json['subtitle'] as String? ?? '',
      imageUrl: json['imageUrl'] as String?,
    );
  }
}

/// Spotify playlist folder discovered in `libraryV3`.
class SpotifyPlaylistFolder {
  const SpotifyPlaylistFolder({
    required this.uri,
    required this.name,
    this.childCount = 0,
  });

  final String uri;
  final String name;
  final int childCount;

  Map<String, dynamic> toJson() => {
        'uri': uri,
        'name': name,
        'childCount': childCount,
      };

  factory SpotifyPlaylistFolder.fromJson(Map<String, dynamic> json) {
    return SpotifyPlaylistFolder(
      uri: json['uri'] as String? ?? '',
      name: json['name'] as String? ?? 'Folder',
      childCount: (json['childCount'] as num?)?.toInt() ?? 0,
    );
  }
}

/// Time range parameter for Spotify `me/top/tracks` and `me/top/artists`.
enum SpotifyTimeRange {
  shortTerm('short_term', '4 Weeks'),
  mediumTerm('medium_term', '6 Months'),
  longTerm('long_term', 'All Time');

  const SpotifyTimeRange(this.apiValue, this.label);
  final String apiValue;
  final String label;
}

/// Results returned from Spotify Pathfinder `searchDesktop`.
class SpotifySearchResultData {
  const SpotifySearchResultData({
    required this.session,
    this.tracks = const [],
    this.albums = const [],
    this.artists = const [],
    this.playlists = const [],
  });

  final SpotifyWebSession session;
  final List<Track> tracks;
  final List<SpotifyHomeCardItem> albums;
  final List<SpotifyHomeCardItem> artists;
  final List<SpotifyHomeCardItem> playlists;
}

/// Rich Spotify artist overview parsed from `queryArtistOverview`.
class SpotifyArtistOverviewData {
  const SpotifyArtistOverviewData({
    required this.session,
    required this.id,
    required this.name,
    this.imageUrl,
    this.topTracks = const [],
    this.relatedArtists = const [],
    this.albums = const [],
  });

  final SpotifyWebSession session;
  final String id;
  final String name;
  final String? imageUrl;
  final List<Track> topTracks;
  final List<SpotifyHomeCardItem> relatedArtists;
  final List<SpotifyHomeCardItem> albums;
}

/// One horizontal or compact-grid shelf on the Home screen.
class SpotifyHomeShelf {
  const SpotifyHomeShelf({
    required this.key,
    required this.title,
    required this.items,
    this.isCompact = false,
  });

  final String key;
  final String title;
  final List<SpotifyHomeCardItem> items;
  final bool isCompact;
}

/// Combined Spotify Home feed (greeting, Music categories, shelves, and New Releases).
class SpotifyHomeFeedData {
  const SpotifyHomeFeedData({
    required this.session,
    this.greeting,
    this.categories = const [],
    this.shelves = const [],
    this.newReleases = const [],
  });

  final SpotifyWebSession session;
  final String? greeting;
  final List<SpotifyHomeCategory> categories;
  final List<SpotifyHomeShelf> shelves;
  final List<SpotifyHomeCardItem> newReleases;
}

/// Persisted Spotify Web Player session backed by the `sp_dc` login cookie.
class SpotifyWebSession {
  const SpotifyWebSession({
    required this.spDc,
    this.spT,
    this.accessToken,
    this.accessTokenExpiresAtMs,
    this.clientToken,
    this.clientTokenFetchedAtMs,
    this.accountName,
    this.accountUsername,
    this.lastSyncedAt,
  });

  final String spDc;
  final String? spT;
  final String? accessToken;
  final int? accessTokenExpiresAtMs;
  final String? clientToken;
  final int? clientTokenFetchedAtMs;
  final String? accountName;
  final String? accountUsername;
  final DateTime? lastSyncedAt;

  bool get hasSession => spDc.trim().isNotEmpty;

  String get displayName {
    if (accountName != null && accountName!.trim().isNotEmpty) {
      return accountName!.trim();
    }
    if (accountUsername != null && accountUsername!.trim().isNotEmpty) {
      return accountUsername!.trim();
    }
    return 'Spotify Account';
  }

  SpotifyWebSession copyWith({
    String? spDc,
    String? spT,
    String? accessToken,
    int? accessTokenExpiresAtMs,
    String? clientToken,
    int? clientTokenFetchedAtMs,
    String? accountName,
    String? accountUsername,
    DateTime? lastSyncedAt,
    bool clearTokens = false,
  }) {
    return SpotifyWebSession(
      spDc: spDc ?? this.spDc,
      spT: spT ?? this.spT,
      accessToken: clearTokens ? null : (accessToken ?? this.accessToken),
      accessTokenExpiresAtMs: clearTokens
          ? null
          : (accessTokenExpiresAtMs ?? this.accessTokenExpiresAtMs),
      clientToken: clearTokens ? null : (clientToken ?? this.clientToken),
      clientTokenFetchedAtMs: clearTokens
          ? null
          : (clientTokenFetchedAtMs ?? this.clientTokenFetchedAtMs),
      accountName: accountName ?? this.accountName,
      accountUsername: accountUsername ?? this.accountUsername,
      lastSyncedAt: lastSyncedAt ?? this.lastSyncedAt,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'spDc': spDc,
      'spT': spT,
      'accessToken': accessToken,
      'accessTokenExpiresAtMs': accessTokenExpiresAtMs,
      'clientToken': clientToken,
      'clientTokenFetchedAtMs': clientTokenFetchedAtMs,
      'accountName': accountName,
      'accountUsername': accountUsername,
      'lastSyncedAt': lastSyncedAt?.toIso8601String(),
    };
  }

  factory SpotifyWebSession.fromJson(Map<String, dynamic> json) {
    return SpotifyWebSession(
      spDc: json['spDc'] as String? ?? '',
      spT: json['spT'] as String?,
      accessToken: json['accessToken'] as String?,
      accessTokenExpiresAtMs: (json['accessTokenExpiresAtMs'] as num?)?.toInt(),
      clientToken: json['clientToken'] as String?,
      clientTokenFetchedAtMs: (json['clientTokenFetchedAtMs'] as num?)?.toInt(),
      accountName: json['accountName'] as String?,
      accountUsername: json['accountUsername'] as String?,
      lastSyncedAt: json['lastSyncedAt'] != null
          ? DateTime.tryParse(json['lastSyncedAt'] as String)
          : null,
    );
  }
}

/// Thrown when Spotify rejects the saved `sp_dc` cookie and the user must sign in again.
class SpotifySessionExpiredException implements Exception {
  SpotifySessionExpiredException(this.message);
  final String message;

  @override
  String toString() => message;
}

/// Generates Spotify Web Player TOTP codes matching Meld's `SpotifyTotp` protocol.
class SpotifyTotp {
  static const String _secret = ',7/*F("rLJ2oxaKL^f+E1xvP@N';
  static const int version = 61;
  static const int _periodSeconds = 30;

  static final List<int> _keyBytes = utf8.encode(
    List<String>.generate(
      _secret.length,
      (i) => (_secret.codeUnitAt(i) ^ (i % 33 + 9)).toString(),
    ).join(),
  );

  static String code([int? nowEpochMillis]) {
    final ms = nowEpochMillis ?? DateTime.now().millisecondsSinceEpoch;
    final counter = (ms ~/ 1000) ~/ _periodSeconds;
    return _hotp(_keyBytes, counter);
  }

  static String _hotp(List<int> key, int counter) {
    final msg = List<int>.filled(8, 0);
    var c = counter;
    for (var i = 7; i >= 0; i--) {
      msg[i] = c & 0xFF;
      c = c >> 8;
    }
    final digest = Hmac(sha1, key).convert(msg).bytes;
    final offset = digest.last & 0x0F;
    final binary = ((digest[offset] & 0x7F) << 24) |
        ((digest[offset + 1] & 0xFF) << 16) |
        ((digest[offset + 2] & 0xFF) << 8) |
        (digest[offset + 3] & 0xFF);
    return (binary % 1000000).toString().padLeft(6, '0');
  }
}

/// Persisted-query GraphQL client for Spotify Web Player (no Developer Client ID required).
class SpotifyWebSessionClient {
  SpotifyWebSessionClient({
    required http.Client client,
    int Function()? clockMs,
  })  : _client = client,
        _clockMs = clockMs ?? (() => DateTime.now().millisecondsSinceEpoch);

  final http.Client _client;
  final int Function() _clockMs;

  static const String _appVersion = '1.2.96.390.gd46a85db';
  static const String _webClientId = 'd8a5ed958d274c2e8ee717e6a4b0971d';
  static const String _userAgent =
      'Mozilla/5.0 (X11; Linux x86_64; rv:153.0) Gecko/20100101 Firefox/153.0';
  static const String _pathfinderUrl =
      'https://api-partner.spotify.com/pathfinder/v2/query';
  static const String _tokenUrl = 'https://open.spotify.com/api/token';
  static const String _serverTimeUrl = 'https://open.spotify.com/api/server-time';
  static const String _clientTokenUrl =
      'https://clienttoken.spotify.com/v1/clienttoken';
  static const String _remoteHashesUrl =
      'https://francescograzioso.github.io/Meld/spotify-gql-hashes-v2.json';

  static const int _expiryMarginMs = 60000;
  static const int _clientTokenTtlMs = 13 * 24 * 3600 * 1000;

  static const String _playlistServiceBaseUrl =
      'https://spclient.wg.spotify.com/playlist/v2';
  static const String _restBaseUrl = 'https://api.spotify.com/v1';

  static const String _musicHubUri = 'spotify:page:0JQ5DAqbMKFSi39LMRT0Cy';

  static const Map<String, List<String>> _bundledHashes = {
    'profileAttributes': [
      '08ffb4730af3746e04a8301396f20875dbbce10c75243803091a9274eacc8ac0',
      'b197b5adb4b761690f76ad9d9fb278c14c14e7331f357c04a56e7001af7106e0',
    ],
    'libraryV3': [
      '83c39c86ce0bd2f045ba068154ef1bf7a75483951fa1c7f1bf28a77b9540f38c',
      '390c78e5b951029bad359785e69b07b536a509c581cbcd0aded5e5067f187455',
    ],
    'fetchPlaylist': [
      '9d10e82a075b6d371a5a8161fc8b1b802ca55971d52bb79d127a0251a432c57e',
      '21ea11a6ac75a5f3e01fd365d29c18e0a4a8b7dc09f89bbb5d73910190c6acaf',
    ],
    'fetchLibraryTracks': [
      '087278b20b743578a6262c2b0b4bcd20d879c503cc359a2285baf083ef944240',
    ],
    'searchDesktop': [
      'dd4baf2c2759133c5422531bda654eadd8363589991778e0496abb8b9d9a40bc',
      'eef7cc54888d91bdd6802623477873caa3948ae173a0c34fd86827b267e94c03',
    ],
    'queryArtistOverview': [
      'eafb1620d783ece118e72fbfede2b0064483e029d3c1aafafa1c2de0e25a89e7',
      '9f8134ef565e78621f1e1793555bd6633c5ac144ae0f89604ed3ae3f80b3c8e6',
    ],
    'addToPlaylist': [
      'b907ad6b088d5bf7680fa81198996d58398c2d55dfcdf59fcc959e0be98a418a',
      '47b2a1234b17748d332dd0431534f22450e9ecbb3d5ddcdacbd83368636a0990',
    ],
    'removeFromPlaylist': [
      'b907ad6b088d5bf7680fa81198996d58398c2d55dfcdf59fcc959e0be98a418a',
      '47b2a1234b17748d332dd0431534f22450e9ecbb3d5ddcdacbd83368636a0990',
    ],
    'moveItemsInPlaylist': [
      'b907ad6b088d5bf7680fa81198996d58398c2d55dfcdf59fcc959e0be98a418a',
      '47b2a1234b17748d332dd0431534f22450e9ecbb3d5ddcdacbd83368636a0990',
    ],
    'editablePlaylists': [
      'd5c4b8096437dcc2ac9528c91dfcd299e35b747cda2f8f75d28f41f49c5092ba',
    ],
    'addToLibrary': [
      '896ebcb47815681340860d121cb5d494e157e2a78d3950385cd54e0393c67148',
      '1ad0d40b3c09660d818b9e770eb1e84745dfbe941df159a64f8772b6fa2bfc3a',
    ],
    'removeFromLibrary': [
      '896ebcb47815681340860d121cb5d494e157e2a78d3950385cd54e0393c67148',
      '1ad0d40b3c09660d818b9e770eb1e84745dfbe941df159a64f8772b6fa2bfc3a',
    ],
    'home': [
      'b15801631eddd11480e2ffff75f2e7e68678c3f2fa4e9893829ee6b7dff1ff0b',
      'e8cedfc1aa7cc8bad7a83a3f39456164fbca7eb92dd626640a5910991ec898c0',
    ],
    'browsePage': [
      '6725ed9af4252225fb94a93debf333e019889f1e2ee732642a3285d0f342ed2d',
      'f5c4e6d668f5716464a231c1cc8b22c1cbf6ad68b09929fd7de813a30581298b',
    ],
    'queryWhatsNewFeed': [
      'd889c8c936ab192af8ced595427f5ba2acdf63478fdc0a181c8d477f8322630e',
      '3b53dede3c6054e8b7c962dd280eb6761c5d1c82b06b039f4110d76a62b4966b',
    ],
    'getAlbum': [
      '0b6ce3511e1b02e4a40fa95440f992acbe85080eb308af9194322d708fc1914f',
      '11c9cad9cb24c4f9e25ef9456f68621cfd6006a90f679e729c1d2f2fd70dfe16',
    ],
  };

  final Map<String, List<String>> _remoteHashes = {};
  final Map<String, String> _acceptedHashes = {};
  int? _lastHashesRefreshMs;

  /// Exchanges an `sp_dc` cookie for usable web tokens and loads the user's profile.
  Future<SpotifyWebSession> loginWithSpDc(String spDc, {String? spT}) async {
    final trimmed = spDc.trim();
    if (trimmed.isEmpty) {
      throw ArgumentError('Spotify session cookie is empty.');
    }
    var session = SpotifyWebSession(
      spDc: trimmed,
      spT: spT?.trim().isNotEmpty == true ? spT!.trim() : null,
    );
    session = await ensureValidSession(session, forceRefresh: true);
    try {
      final profileRes = await _gql(session, 'profileAttributes', const {});
      session = profileRes.session;
      final profile =
          (profileRes.data['me'] as Map<String, dynamic>?)?['profile']
              as Map<String, dynamic>?;
      if (profile != null) {
        session = session.copyWith(
          accountName: profile['name'] as String?,
          accountUsername: profile['username'] as String?,
        );
      }
    } catch (_) {
      // Profile name is non-fatal if tokens succeeded.
    }
    return session;
  }

  /// Ensures [session] holds fresh access & client tokens, refreshing from `sp_dc` when needed.
  Future<SpotifyWebSession> ensureValidSession(
    SpotifyWebSession session, {
    bool forceRefresh = false,
  }) async {
    if (!session.hasSession) {
      throw SpotifySessionExpiredException('Not signed in to Spotify.');
    }
    final now = _clockMs();
    var current = session;

    final accessValid = !forceRefresh &&
        current.accessToken != null &&
        current.accessToken!.isNotEmpty &&
        current.accessTokenExpiresAtMs != null &&
        now < current.accessTokenExpiresAtMs! - _expiryMarginMs;

    if (!accessValid) {
      final token = await _fetchAccessToken(current);
      current = current.copyWith(
        accessToken: token.accessToken,
        accessTokenExpiresAtMs: token.expiresAtMs,
      );
    }

    final clientValid = !forceRefresh &&
        current.clientToken != null &&
        current.clientToken!.isNotEmpty &&
        current.clientTokenFetchedAtMs != null &&
        now - current.clientTokenFetchedAtMs! < _clientTokenTtlMs;

    if (!clientValid) {
      final clientToken = await _fetchClientToken(current);
      current = current.copyWith(
        clientToken: clientToken,
        clientTokenFetchedAtMs: now,
      );
    }

    return current;
  }

  /// Syncs playlists (with folders), Liked Songs, Saved Albums, and Followed Artists.
  Future<({
    SpotifyWebSession session,
    List<OffbeatPlaylist> playlists,
    List<SpotifyPlaylistFolder> folders,
    List<Track> likedSongs,
    List<SpotifyHomeCardItem> savedAlbums,
    List<SpotifyHomeCardItem> followedArtists,
  })> syncLibrary(SpotifyWebSession session) async {
    var active = await ensureValidSession(session);

    // Refresh profile name/username if missing.
    if (active.accountName == null && active.accountUsername == null) {
      try {
        final prof = await _gql(active, 'profileAttributes', const {});
        active = prof.session;
        final profile =
            (prof.data['me'] as Map<String, dynamic>?)?['profile']
                as Map<String, dynamic>?;
        if (profile != null) {
          active = active.copyWith(
            accountName: profile['name'] as String?,
            accountUsername: profile['username'] as String?,
          );
        }
      } catch (_) {}
    }

    // 1. Collect all playlist IDs from root and any folders via libraryV3.
    final playlistEntries =
        <({String id, String? folderUri, String? folderName})>[];
    final folders = <SpotifyPlaylistFolder>[];
    final seenPlaylistIds = <String>{};
    final visitedFolders = <String>{};

    Future<void> collectFolder(String? folderUri, String? folderName) async {
      var offset = 0;
      const limit = 50;
      while (true) {
        final vars = <String, dynamic>{
          'filters': const ['Playlists'],
          'order': null,
          'textFilter': '',
          'features': const [
            'LIKED_SONGS',
            'YOUR_EPISODES_V2',
            'PRERELEASES',
            'EVENTS',
          ],
          'limit': limit,
          'offset': offset,
          'flatten': false,
          'expandedFolders': const <String>[],
          'folderUri': folderUri,
          'includeFoldersWhenFlattening': true,
        };
        final res = await _gql(active, 'libraryV3', vars);
        active = res.session;
        final library =
            (res.data['me'] as Map<String, dynamic>?)?['libraryV3']
                as Map<String, dynamic>?;
        final items = (library?['items'] as List<dynamic>?) ?? const [];
        final totalCount = (library?['totalCount'] as num?)?.toInt();

        for (final rawEntry in items) {
          if (rawEntry is! Map<String, dynamic>) continue;
          final wrapper = rawEntry['item'] as Map<String, dynamic>?;
          if (wrapper == null) continue;
          final typename = (wrapper['__typename'] as String? ?? '').toLowerCase();
          final data = wrapper['data'] as Map<String, dynamic>?;
          final uri =
              (wrapper['_uri'] as String?) ?? (data?['uri'] as String?) ?? '';

          if (typename.contains('folder') && uri.isNotEmpty) {
            if (visitedFolders.add(uri)) {
              final fName = ((data?['name'] as String?) ??
                      (wrapper['name'] as String?) ??
                      'Folder')
                  .trim();
              final fCount = (data?['playlistCount'] as num?)?.toInt() ??
                  (data?['totalLength'] as num?)?.toInt() ??
                  (data?['numberOfItems'] as num?)?.toInt() ??
                  0;
              folders.add(
                SpotifyPlaylistFolder(
                  uri: uri,
                  name: fName.isNotEmpty ? fName : 'Folder',
                  childCount: fCount,
                ),
              );
              await collectFolder(uri, fName.isNotEmpty ? fName : 'Folder');
            }
          } else if (typename.contains('playlist') &&
              uri.startsWith('spotify:playlist:')) {
            final pid = uri.split(':').last;
            if (pid.isNotEmpty && seenPlaylistIds.add(pid)) {
              playlistEntries.add((
                id: pid,
                folderUri: folderUri,
                folderName: folderName,
              ));
            }
          }
        }

        offset += items.length;
        if (items.isEmpty ||
            (totalCount != null && offset >= totalCount) ||
            items.length < limit) {
          break;
        }
      }
    }

    await collectFolder(null, null);

    // 2. Fetch full tracks & metadata for every playlist.
    final playlists = <OffbeatPlaylist>[];
    for (final entry in playlistEntries) {
      try {
        final fetched = await _fetchFullPlaylist(
          active,
          entry.id,
          folderUri: entry.folderUri,
          folderName: entry.folderName,
        );
        active = fetched.session;
        if (fetched.playlist != null) {
          playlists.add(fetched.playlist!);
        }
      } catch (e) {
        if (e is SpotifySessionExpiredException) rethrow;
      }
    }

    // 3. Fetch Liked Songs (up to 500 most recent).
    final liked = await _fetchLikedSongs(active, maxTracks: 500);
    active = liked.session;

    // 4. Fetch Saved Albums & Followed Artists (best-effort).
    var savedAlbums = const <SpotifyHomeCardItem>[];
    try {
      final albumsRes = await _fetchLibraryAlbums(active);
      active = albumsRes.session;
      savedAlbums = albumsRes.albums;
    } catch (e) {
      if (e is SpotifySessionExpiredException) rethrow;
    }

    var followedArtists = const <SpotifyHomeCardItem>[];
    try {
      final artistsRes = await _fetchLibraryArtists(active);
      active = artistsRes.session;
      followedArtists = artistsRes.artists;
    } catch (e) {
      if (e is SpotifySessionExpiredException) rethrow;
    }

    active = active.copyWith(lastSyncedAt: DateTime.now());

    return (
      session: active,
      playlists: playlists,
      folders: folders,
      likedSongs: liked.tracks,
      savedAlbums: savedAlbums,
      followedArtists: followedArtists,
    );
  }

  Future<({SpotifyWebSession session, List<SpotifyHomeCardItem> albums})>
      _fetchLibraryAlbums(SpotifyWebSession session, {int maxItems = 100}) async {
    var active = session;
    var offset = 0;
    const limit = 50;
    final out = <SpotifyHomeCardItem>[];
    final seen = <String>{};
    while (out.length < maxItems) {
      final res = await _gql(active, 'libraryV3', {
        'filters': const ['Albums'],
        'order': null,
        'textFilter': '',
        'features': const ['LIKED_SONGS', 'YOUR_EPISODES_V2', 'PRERELEASES', 'EVENTS'],
        'limit': limit,
        'offset': offset,
        'flatten': false,
        'expandedFolders': const <String>[],
        'folderUri': null,
        'includeFoldersWhenFlattening': true,
      });
      active = res.session;
      final lib =
          (res.data['me'] as Map<String, dynamic>?)?['libraryV3']
              as Map<String, dynamic>?;
      final items = (lib?['items'] as List<dynamic>?) ?? const [];
      final total = (lib?['totalCount'] as num?)?.toInt();
      for (final entry in items.whereType<Map<String, dynamic>>()) {
        final wrapper = entry['item'] as Map<String, dynamic>?;
        final data = wrapper?['data'] as Map<String, dynamic>?;
        if (wrapper == null || data == null) continue;
        final uri = (wrapper['_uri'] as String?) ?? (data['uri'] as String?) ?? '';
        if (!uri.startsWith('spotify:album:')) continue;
        final id = uri.split(':').last;
        final card = _parseAlbumDataToCard(data, id: id, uri: uri);
        if (card != null && seen.add(card.id)) {
          out.add(card);
          if (out.length >= maxItems) break;
        }
      }
      offset += items.length;
      if (items.isEmpty ||
          (total != null && offset >= total) ||
          items.length < limit) {
        break;
      }
    }
    return (session: active, albums: out);
  }

  Future<({SpotifyWebSession session, List<SpotifyHomeCardItem> artists})>
      _fetchLibraryArtists(SpotifyWebSession session, {int maxItems = 100}) async {
    var active = session;
    var offset = 0;
    const limit = 50;
    final out = <SpotifyHomeCardItem>[];
    final seen = <String>{};
    while (out.length < maxItems) {
      final res = await _gql(active, 'libraryV3', {
        'filters': const ['Artists'],
        'order': null,
        'textFilter': '',
        'features': const ['LIKED_SONGS', 'YOUR_EPISODES_V2', 'PRERELEASES', 'EVENTS'],
        'limit': limit,
        'offset': offset,
        'flatten': false,
        'expandedFolders': const <String>[],
        'folderUri': null,
        'includeFoldersWhenFlattening': true,
      });
      active = res.session;
      final lib =
          (res.data['me'] as Map<String, dynamic>?)?['libraryV3']
              as Map<String, dynamic>?;
      final items = (lib?['items'] as List<dynamic>?) ?? const [];
      final total = (lib?['totalCount'] as num?)?.toInt();
      for (final entry in items.whereType<Map<String, dynamic>>()) {
        final wrapper = entry['item'] as Map<String, dynamic>?;
        final data = wrapper?['data'] as Map<String, dynamic>?;
        if (wrapper == null || data == null) continue;
        final uri = (wrapper['_uri'] as String?) ?? (data['uri'] as String?) ?? '';
        if (!uri.startsWith('spotify:artist:')) continue;
        final id = uri.split(':').last;
        final card = _parseArtistDataToCard(data, id: id, uri: uri);
        if (card != null && seen.add(card.id)) {
          out.add(card);
          if (out.length >= maxItems) break;
        }
      }
      offset += items.length;
      if (items.isEmpty ||
          (total != null && offset >= total) ||
          items.length < limit) {
        break;
      }
    }
    return (session: active, artists: out);
  }

  Future<({SpotifyWebSession session, OffbeatPlaylist? playlist})>
      _fetchFullPlaylist(
    SpotifyWebSession session,
    String playlistId, {
    String? folderUri,
    String? folderName,
  }) async {
    var active = session;
    final uri = 'spotify:playlist:$playlistId';
    const limit = 100;
    var offset = 0;

    String name = 'Spotify Playlist';
    String? coverUrl;
    bool canEditItems = false;
    final tracks = <Track>[];
    final seenTrackIds = <String>{};

    while (true) {
      final res = await _gql(active, 'fetchPlaylist', {
        'uri': uri,
        'offset': offset,
        'limit': limit,
        'enableWatchFeedEntrypoint': false,
      });
      active = res.session;
      final root = res.data['playlistV2'] as Map<String, dynamic>?;
      if (root == null) break;

      if (offset == 0) {
        name = (root['name'] as String?)?.trim().isNotEmpty == true
            ? (root['name'] as String).trim()
            : 'Spotify Playlist';
        coverUrl = _extractPlaylistCover(root['images']);
        final caps = root['currentUserCapabilities'] as Map<String, dynamic>?;
        canEditItems = (caps?['canEditItems'] as bool? ?? false) &&
            root['basePermission'] != 'CONTRIBUTOR';
      }

      final content = root['content'] as Map<String, dynamic>?;
      final items = (content?['items'] as List<dynamic>?) ?? const [];
      final totalCount = (content?['totalCount'] as num?)?.toInt();

      for (final raw in items) {
        if (raw is! Map<String, dynamic>) continue;
        final wrapper = raw['itemV2'] as Map<String, dynamic>?;
        final uid = (raw['uid'] as String?) ?? (wrapper?['uid'] as String?);
        final addedAtIso =
            (raw['addedAt'] as Map<String, dynamic>?)?['isoString'] as String?;
        final parsed = _parseTrackFromWrapper(
          wrapper,
          uid: uid,
          addedAtIso: addedAtIso,
        );
        if (parsed != null && seenTrackIds.add(parsed.id)) {
          tracks.add(parsed);
        }
      }

      offset += items.length;
      if (items.isEmpty ||
          (totalCount != null && offset >= totalCount) ||
          items.length < limit) {
        break;
      }
    }

    return (
      session: active,
      playlist: OffbeatPlaylist(
        id: 'sp_pl_$playlistId',
        name: name,
        origin: PlaylistOrigin.spotify,
        spotifyPlaylistId: playlistId,
        spotifyUrl: 'https://open.spotify.com/playlist/$playlistId',
        artworkUrl: coverUrl,
        tracks: tracks,
        lastSyncedAt: DateTime.now(),
        folderUri: folderUri,
        folderName: folderName,
        canEditItems: canEditItems,
      ),
    );
  }

  Future<({SpotifyWebSession session, List<Track> tracks})> _fetchLikedSongs(
    SpotifyWebSession session, {
    int maxTracks = 500,
  }) async {
    var active = session;
    const limit = 50;
    var offset = 0;
    final tracks = <Track>[];
    final seenIds = <String>{};

    while (tracks.length < maxTracks) {
      final res = await _gql(active, 'fetchLibraryTracks', {
        'offset': offset,
        'limit': limit,
      });
      active = res.session;
      final tracksObj =
          ((res.data['me'] as Map<String, dynamic>?)?['library']
                  as Map<String, dynamic>?)?['tracks']
              as Map<String, dynamic>?;
      if (tracksObj == null) break;

      final items = (tracksObj['items'] as List<dynamic>?) ?? const [];
      final totalCount = (tracksObj['totalCount'] as num?)?.toInt();

      for (final raw in items) {
        if (raw is! Map<String, dynamic>) continue;
        final wrapper = raw['track'] as Map<String, dynamic>?;
        final addedAtIso =
            (raw['addedAt'] as Map<String, dynamic>?)?['isoString'] as String?;
        final parsed = _parseTrackFromWrapper(
          wrapper,
          isLiked: true,
          addedAtIso: addedAtIso,
        );
        if (parsed != null && seenIds.add(parsed.id)) {
          tracks.add(parsed);
          if (tracks.length >= maxTracks) break;
        }
      }

      offset += items.length;
      if (items.isEmpty ||
          (totalCount != null && offset >= totalCount) ||
          items.length < limit) {
        break;
      }
    }

    return (session: active, tracks: tracks);
  }

  Future<({String accessToken, int? expiresAtMs})> _fetchAccessToken(
    SpotifyWebSession session,
  ) async {
    Future<http.Response> requestWithTimestamp(int ms) {
      final code = SpotifyTotp.code(ms);
      final uri = Uri.parse(_tokenUrl).replace(
        queryParameters: {
          'reason': 'init',
          'productType': 'web-player',
          'totp': code,
          'totpServer': code,
          'totpVer': SpotifyTotp.version.toString(),
        },
      );
      return _client
          .get(
            uri,
            headers: {
              'Accept': '*/*',
              'Referer': 'https://open.spotify.com/',
              'User-Agent': _userAgent,
              'Cookie': _cookieHeader(session),
            },
          )
          .timeout(const Duration(seconds: 12));
    }

    var res = await requestWithTimestamp(_clockMs());
    if (res.statusCode == 400) {
      // Retry once using Spotify server time in case local device clock is skewed.
      final serverMs = await _fetchServerTimeMs();
      if (serverMs != null) {
        res = await requestWithTimestamp(serverMs);
      }
    }

    if (res.statusCode == 401 || res.statusCode == 403) {
      throw SpotifySessionExpiredException(
        'Spotify session expired (HTTP ${res.statusCode}). Please sign in again.',
      );
    }
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw StateError('Spotify token exchange failed (HTTP ${res.statusCode}).');
    }

    final map = jsonDecode(res.body) as Map<String, dynamic>;
    final isAnonymous = map['isAnonymous'] as bool? ?? true;
    final token = map['accessToken'] as String?;
    final expiresAt = (map['accessTokenExpirationTimestampMs'] as num?)?.toInt();

    if (isAnonymous) {
      throw SpotifySessionExpiredException(
        'Spotify session is no longer signed in. Please sign in again.',
      );
    }
    if (token == null || token.isEmpty) {
      throw StateError('Spotify token response did not include an accessToken.');
    }
    return (accessToken: token, expiresAtMs: expiresAt);
  }

  Future<int?> _fetchServerTimeMs() async {
    try {
      final res = await _client
          .get(
            Uri.parse(_serverTimeUrl),
            headers: const {'User-Agent': _userAgent},
          )
          .timeout(const Duration(seconds: 6));
      if (res.statusCode == 200) {
        final decoded = jsonDecode(res.body) as Map<String, dynamic>;
        final sec = (decoded['serverTime'] as num?)?.toInt();
        if (sec != null && sec > 0) return sec * 1000;
      }
    } catch (_) {}
    return null;
  }

  Future<String> _fetchClientToken(SpotifyWebSession session) async {
    final deviceId = (session.spT != null && session.spT!.isNotEmpty)
        ? session.spT!
        : _randomHex(16);
    final res = await _client
        .post(
          Uri.parse(_clientTokenUrl),
          headers: const {
            'Accept': 'application/json',
            'Content-Type': 'application/json',
            'Origin': 'https://open.spotify.com',
            'Referer': 'https://open.spotify.com/',
            'User-Agent': _userAgent,
          },
          body: jsonEncode({
            'client_data': {
              'client_version': _appVersion,
              'client_id': _webClientId,
              'js_sdk_data': {
                'device_brand': 'unknown',
                'device_model': 'unknown',
                'os': 'android',
                'os_version': 'unknown',
                'device_id': deviceId,
                'device_type': 'computer',
              },
            },
          }),
        )
        .timeout(const Duration(seconds: 12));

    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw StateError('Spotify client token failed (HTTP ${res.statusCode}).');
    }
    final map = jsonDecode(res.body) as Map<String, dynamic>;
    final token =
        (map['granted_token'] as Map<String, dynamic>?)?['token'] as String?;
    if (token == null || token.isEmpty) {
      throw StateError('Spotify clienttoken response missing token.');
    }
    return token;
  }

  Future<({SpotifyWebSession session, Map<String, dynamic> data})> _gql(
    SpotifyWebSession session,
    String operation,
    Map<String, dynamic> variables,
  ) async {
    var active = session;
    var candidates = _candidateHashes(operation);
    var triedHashRefresh = false;

    for (var i = 0; i < candidates.length; i++) {
      final hash = candidates[i];
      final res = await _postGqlWithAuthRetry(active, operation, hash, variables);
      active = res.session;
      final body = res.body;

      final errors = (body['errors'] as List<dynamic>?) ?? const [];
      final isPersistedNotFound = errors.any((e) {
        final msg = e.toString().toLowerCase();
        return msg.contains('persistedquerynotfound') ||
            msg.contains('persisted_query_not_found') ||
            msg.contains('persisted query not found');
      });

      if (isPersistedNotFound) {
        if (_acceptedHashes[operation] == hash) {
          _acceptedHashes.remove(operation);
        }
        if (!triedHashRefresh) {
          triedHashRefresh = true;
          await _refreshRemoteHashesIfNeeded();
          final updated = _candidateHashes(operation);
          for (final h in updated) {
            if (!candidates.contains(h)) candidates.add(h);
          }
        }
        continue;
      }

      final data = body['data'];
      if (data is Map<String, dynamic>) {
        _acceptedHashes[operation] = hash;
        return (session: active, data: data);
      }

      if (errors.isNotEmpty) {
        throw StateError('Spotify $operation error: ${errors.first}');
      }
    }

    throw StateError('Spotify GraphQL operation "$operation" failed.');
  }

  Future<({SpotifyWebSession session, Map<String, dynamic> body})>
      _postGqlWithAuthRetry(
    SpotifyWebSession session,
    String operation,
    String hash,
    Map<String, dynamic> variables,
  ) async {
    var active = session;
    var refreshedAuth = false;
    var rateLimitRetries = 0;
    const maxRateLimitRetries = 3;

    while (true) {
      active = await ensureValidSession(active);
      final res = await _client
          .post(
            Uri.parse(_pathfinderUrl),
            headers: {
              'Accept': 'application/json',
              'Content-Type': 'application/json;charset=UTF-8',
              'Origin': 'https://open.spotify.com',
              'Referer': 'https://open.spotify.com/',
              'app-platform': 'WebPlayer',
              'spotify-app-version': _appVersion,
              'User-Agent': _userAgent,
              'Authorization': 'Bearer ${active.accessToken}',
              'client-token': active.clientToken ?? '',
            },
            body: jsonEncode({
              'variables': variables,
              'operationName': operation,
              'extensions': {
                'persistedQuery': {
                  'version': 1,
                  'sha256Hash': hash,
                },
              },
            }),
          )
          .timeout(const Duration(seconds: 15));

      if (res.statusCode == 401 && !refreshedAuth) {
        refreshedAuth = true;
        active = await ensureValidSession(
          active.copyWith(clearTokens: true),
          forceRefresh: true,
        );
        continue;
      }
      if (res.statusCode == 401) {
        throw SpotifySessionExpiredException(
          'Spotify session expired. Please sign in again.',
        );
      }
      if (res.statusCode == 403) {
        throw SpotifySessionExpiredException(
          'Spotify rejected session (HTTP 403). Please sign in again.',
        );
      }
      if (res.statusCode == 429) {
        if (rateLimitRetries >= maxRateLimitRetries) {
          throw StateError('Spotify rate limit reached (HTTP 429). Try again shortly.');
        }
        rateLimitRetries++;
        final retryAfterSec =
            int.tryParse(res.headers['retry-after'] ?? '') ?? 2;
        await Future<void>.delayed(
          Duration(seconds: retryAfterSec.clamp(1, 5)),
        );
        continue;
      }
      if (res.statusCode < 200 || res.statusCode >= 300) {
        throw StateError('Spotify $operation failed (HTTP ${res.statusCode}).');
      }

      final decoded = jsonDecode(res.body);
      if (decoded is! Map<String, dynamic>) {
        throw StateError('Unexpected Spotify response for $operation.');
      }
      return (session: active, body: decoded);
    }
  }

  List<String> _candidateHashes(String operation) {
    final result = <String>[];
    void addAllUnique(Iterable<String>? list) {
      if (list == null) return;
      for (final h in list) {
        if (h.isNotEmpty && !result.contains(h)) result.add(h);
      }
    }

    final accepted = _acceptedHashes[operation];
    if (accepted != null) result.add(accepted);
    addAllUnique(_remoteHashes[operation]);
    addAllUnique(_bundledHashes[operation]);
    return result;
  }

  Future<void> _refreshRemoteHashesIfNeeded() async {
    final now = _clockMs();
    if (_lastHashesRefreshMs != null &&
        now >= _lastHashesRefreshMs! &&
        now - _lastHashesRefreshMs! < 10 * 60 * 1000) {
      return;
    }
    try {
      final res = await _client
          .get(
            Uri.parse(_remoteHashesUrl),
            headers: const {'User-Agent': _userAgent},
          )
          .timeout(const Duration(seconds: 8));
      if (res.statusCode != 200) return;
      final decoded = jsonDecode(res.body);
      if (decoded is! Map<String, dynamic>) return;
      final ops = decoded['operations'];
      if (ops is! Map<String, dynamic>) return;
      final hex64 = RegExp(r'^[0-9a-fA-F]{64}$');
      for (final entry in ops.entries) {
        final val = entry.value;
        if (val is! Map<String, dynamic>) continue;
        if (val['status'] == 'not_in_bundle') continue;
        final list = <String>[];
        final h = val['hash'] as String?;
        final prev = val['previous_hash'] as String?;
        if (h != null && hex64.hasMatch(h)) list.add(h);
        if (prev != null && hex64.hasMatch(prev) && prev != h) list.add(prev);
        if (list.isNotEmpty) {
          _remoteHashes[entry.key] = list;
        }
      }
      _lastHashesRefreshMs = _clockMs();
    } catch (_) {}
  }

  String _cookieHeader(SpotifyWebSession session) {
    String cleanCookie(String v) =>
        v.replaceAll(RegExp(r'[\r\n;\s]+'), '').trim();
    final parts = <String>['sp_dc=${cleanCookie(session.spDc)}'];
    if (session.spT != null && session.spT!.isNotEmpty) {
      final cleanedT = cleanCookie(session.spT!);
      if (cleanedT.isNotEmpty) {
        parts.add('sp_t=$cleanedT');
      }
    }
    return parts.join('; ');
  }

  /// Fetches Spotify's personalized Home feed (or a category browse page), Music category chips, and New Releases.
  Future<SpotifyHomeFeedData> fetchHomeFeed(
    SpotifyWebSession session, {
    String? categoryUri,
  }) async {
    var active = await ensureValidSession(session);
    String? greeting;
    final shelves = <SpotifyHomeShelf>[];
    var categories = <SpotifyHomeCategory>[];
    var newReleases = <SpotifyHomeCardItem>[];

    if (categoryUri == null) {
      final homeRes = await _gql(active, 'home', {
        'homeEndUserIntegration': 'INTEGRATION_WEB_PLAYER',
        'timeZone': 'UTC',
        'sp_t': active.spT ?? '',
        'facet': '',
        'sectionItemsLimit': 12,
        'includeEpisodeContentRatingsV2': false,
      });
      active = homeRes.session;
      final homeNode = homeRes.data['home'] as Map<String, dynamic>?;
      greeting =
          (homeNode?['greeting'] as Map<String, dynamic>?)?['transformedLabel']
              as String?;
      final rawSections =
          ((homeNode?['sectionContainer'] as Map<String, dynamic>?)?['sections']
                  as Map<String, dynamic>?)?['items']
              as List<dynamic>? ??
              const [];
      for (var i = 0; i < rawSections.length; i++) {
        final s = _parseHomeSection(
          rawSections[i],
          index: i,
          isCompactFirst: i == 0,
        );
        if (s != null) shelves.add(s);
      }

      // Music hub categories (best-effort; home feed works even if hub fails).
      try {
        final hubRes = await _gql(active, 'browsePage', {
          'pagePagination': {'offset': 0, 'limit': 10},
          'sectionPagination': {'offset': 0, 'limit': 99},
          'uri': _musicHubUri,
          'browseEndUserIntegration': 'INTEGRATION_WEB_PLAYER',
          'includeEpisodeContentRatingsV2': false,
        });
        active = hubRes.session;
        categories = _parseBrowseCategories(hubRes.data).take(20).toList();
      } catch (e) {
        if (e is SpotifySessionExpiredException) rethrow;
      }

      // New Releases from followed artists (best-effort).
      try {
        final nrRes = await _gql(active, 'queryWhatsNewFeed', {
          'offset': 0,
          'limit': 16,
          'onlyUnPlayedItems': false,
          'includedContentTypes': const ['ALBUM'],
        });
        active = nrRes.session;
        newReleases = _parseNewReleases(nrRes.data);
      } catch (e) {
        if (e is SpotifySessionExpiredException) rethrow;
      }
    } else {
      final browseRes = await _gql(active, 'browsePage', {
        'pagePagination': {'offset': 0, 'limit': 10},
        'sectionPagination': {'offset': 0, 'limit': 12},
        'uri': categoryUri,
        'browseEndUserIntegration': 'INTEGRATION_WEB_PLAYER',
        'includeEpisodeContentRatingsV2': false,
      });
      active = browseRes.session;
      final browseNode = browseRes.data['browse'] as Map<String, dynamic>?;
      greeting = ((browseNode?['header'] as Map<String, dynamic>?)?['title']
              as Map<String, dynamic>?)?['transformedLabel']
          as String?;
      final rawSections =
          (browseNode?['sections'] as Map<String, dynamic>?)?['items']
              as List<dynamic>? ??
              const [];
      for (var i = 0; i < rawSections.length; i++) {
        final s = _parseHomeSection(rawSections[i], index: i);
        if (s != null) shelves.add(s);
      }
    }

    return SpotifyHomeFeedData(
      session: active,
      greeting: greeting,
      categories: categories,
      shelves: shelves,
      newReleases: newReleases,
    );
  }

  /// Fetches any Spotify playlist (including Mixes / Daily Mix / Discover Weekly) by ID.
  Future<({SpotifyWebSession session, OffbeatPlaylist? playlist})>
      fetchPlaylistById(SpotifyWebSession session, String playlistId) async {
    final active = await ensureValidSession(session);
    return _fetchFullPlaylist(active, playlistId);
  }

  /// Fetches full Spotify album metadata and tracks via `getAlbum`.
  Future<({
    SpotifyWebSession session,
    String title,
    String artist,
    String releaseYear,
    String? artworkUrl,
    List<Track> tracks,
  })> fetchAlbumById(SpotifyWebSession session, String albumId) async {
    var active = await ensureValidSession(session);
    final uri = 'spotify:album:$albumId';
    const limit = 50;
    var offset = 0;

    String title = 'Album';
    String artist = 'Artist';
    String releaseYear = '';
    String? artworkUrl;
    final tracks = <Track>[];
    final seenIds = <String>{};

    while (true) {
      final res = await _gql(active, 'getAlbum', {
        'uri': uri,
        'locale': '',
        'offset': offset,
        'limit': limit,
      });
      active = res.session;
      final root = res.data['albumUnion'] as Map<String, dynamic>?;
      if (root == null) break;

      if (offset == 0) {
        title = (root['name'] as String?)?.trim().isNotEmpty == true
            ? (root['name'] as String).trim()
            : 'Album';
        final artistItems =
            (root['artists'] as Map<String, dynamic>?)?['items'] as List<dynamic>? ??
                const [];
        final names = artistItems
            .whereType<Map<String, dynamic>>()
            .map((a) => (a['profile'] as Map<String, dynamic>?)?['name'] as String? ?? '')
            .where((n) => n.trim().isNotEmpty)
            .toList();
        if (names.isNotEmpty) artist = names.join(', ');
        final dateObj = root['date'] as Map<String, dynamic>?;
        final iso = dateObj?['isoString'] as String?;
        final yr = (dateObj?['year'] as num?)?.toInt();
        releaseYear = iso != null && iso.length >= 4
            ? iso.substring(0, 4)
            : (yr?.toString() ?? '');
        artworkUrl = _firstImageUrl(
          (root['coverArt'] as Map<String, dynamic>?)?['sources'],
        );
      }

      final tracksNode = root['tracksV2'] as Map<String, dynamic>?;
      final items = (tracksNode?['items'] as List<dynamic>?) ?? const [];
      final totalCount = (tracksNode?['totalCount'] as num?)?.toInt();

      for (final raw in items) {
        if (raw is! Map<String, dynamic>) continue;
        final trackObj = raw['track'] as Map<String, dynamic>?;
        if (trackObj == null) continue;
        final tUri = trackObj['uri'] as String? ?? '';
        if (!tUri.startsWith('spotify:track:')) continue;
        final spId = tUri.split(':').last;
        final tName = (trackObj['name'] as String? ?? '').trim();
        if (spId.isEmpty || tName.isEmpty) continue;
        final tArtistItems =
            (trackObj['artists'] as Map<String, dynamic>?)?['items']
                as List<dynamic>? ??
                const [];
        final tArtists = tArtistItems
            .whereType<Map<String, dynamic>>()
            .map((a) => (a['profile'] as Map<String, dynamic>?)?['name'] as String? ?? '')
            .where((n) => n.trim().isNotEmpty)
            .toList();
        final durMs = ((trackObj['duration']
                    as Map<String, dynamic>?)?['totalMilliseconds'] as num?)
                ?.toInt() ??
            0;
        final t = Track(
          id: 'sp_$spId',
          title: tName,
          artist: tArtists.isNotEmpty ? tArtists.join(', ') : artist,
          album: title,
          durationSeconds: durMs ~/ 1000,
          artworkUrl: artworkUrl,
          spotifyTrackId: spId,
          sourceType: TrackSourceType.ytStream,
        );
        if (seenIds.add(t.id)) tracks.add(t);
      }

      offset += items.length;
      if (items.isEmpty ||
          (totalCount != null && offset >= totalCount) ||
          items.length < limit) {
        break;
      }
    }

    return (
      session: active,
      title: title,
      artist: artist,
      releaseYear: releaseYear,
      artworkUrl: artworkUrl,
      tracks: tracks,
    );
  }

  /// Searches Spotify Tracks, Albums, Artists, and Playlists via Pathfinder `searchDesktop`.
  Future<SpotifySearchResultData> search(
    SpotifyWebSession session,
    String query, {
    int offset = 0,
    int limit = 20,
  }) async {
    final active = await ensureValidSession(session);
    final res = await _gql(active, 'searchDesktop', {
      'searchTerm': query,
      'offset': offset,
      'limit': limit,
      'numberOfTopResults': 5,
      'includeAudiobooks': false,
      'includeArtistHasConcertsField': false,
      'includePreReleases': false,
      'includeLocalConcertsField': false,
      'includeAuthors': false,
      'includeAlbumPreReleases': false,
      'includeEpisodeContentRatingsV2': false,
      'isPrefix': null,
      'sectionFilters': const ['GENERIC'],
    });

    final root = res.data['searchV2'] as Map<String, dynamic>?;
    final tracks = <Track>[];
    final albums = <SpotifyHomeCardItem>[];
    final artists = <SpotifyHomeCardItem>[];
    final playlists = <SpotifyHomeCardItem>[];

    final trackItems = ((root?['tracksV2'] as Map<String, dynamic>?)?['items']
            as List<dynamic>?) ??
        const [];
    for (final entry in trackItems.whereType<Map<String, dynamic>>()) {
      final wrapper = entry['item'] as Map<String, dynamic>?;
      final parsed = _parseTrackFromWrapper(wrapper);
      if (parsed != null) tracks.add(parsed);
    }

    final albumItems = ((root?['albumsV2'] as Map<String, dynamic>?)?['items']
            as List<dynamic>?) ??
        const [];
    for (final entry in albumItems.whereType<Map<String, dynamic>>()) {
      final card = _parseHomeItem(entry);
      if (card != null && card.kind == SpotifyHomeItemKind.album) {
        albums.add(card);
      }
    }

    final artistItems = ((root?['artists'] as Map<String, dynamic>?)?['items']
            as List<dynamic>?) ??
        const [];
    for (final entry in artistItems.whereType<Map<String, dynamic>>()) {
      final card = _parseHomeItem(entry);
      if (card != null && card.kind == SpotifyHomeItemKind.artist) {
        artists.add(card);
      }
    }

    final playlistItems =
        ((root?['playlists'] as Map<String, dynamic>?)?['items']
                as List<dynamic>?) ??
            const [];
    for (final entry in playlistItems.whereType<Map<String, dynamic>>()) {
      final card = _parseHomeItem(entry);
      if (card != null && card.kind == SpotifyHomeItemKind.playlist) {
        playlists.add(card);
      }
    }

    return SpotifySearchResultData(
      session: res.session,
      tracks: tracks,
      albums: albums,
      artists: artists,
      playlists: playlists,
    );
  }

  /// Fetches artist overview (`queryArtistOverview`: topTracks, relatedArtists, albums).
  Future<SpotifyArtistOverviewData?> fetchArtistOverview(
    SpotifyWebSession session,
    String artistId,
  ) async {
    final active = await ensureValidSession(session);
    final uri = artistId.startsWith('spotify:artist:')
        ? artistId
        : 'spotify:artist:$artistId';
    final cleanId = uri.split(':').last;
    final res = await _gql(active, 'queryArtistOverview', {
      'uri': uri,
      'locale': '',
    });

    final root = res.data['artistUnion'] as Map<String, dynamic>?;
    if (root == null) return null;

    final artistCard = _parseArtistDataToCard(root, id: cleanId, uri: uri);
    final discography = root['discography'] as Map<String, dynamic>?;

    final topTracks = <Track>[];
    final rawTop = ((discography?['topTracks'] as Map<String, dynamic>?)?['items']
            as List<dynamic>?) ??
        const [];
    for (final entry in rawTop.whereType<Map<String, dynamic>>()) {
      final trackObj = entry['track'] as Map<String, dynamic>?;
      if (trackObj != null) {
        final t = _parseDirectTrack(trackObj);
        if (t != null) topTracks.add(t);
      }
    }

    final relatedArtists = <SpotifyHomeCardItem>[];
    final rawRelated =
        (((root['relatedContent'] as Map<String, dynamic>?)?['relatedArtists']
                    as Map<String, dynamic>?)?['items'] as List<dynamic>?) ??
            const [];
    for (final raw in rawRelated.whereType<Map<String, dynamic>>()) {
      final rUri = raw['uri'] as String? ?? '';
      if (!rUri.startsWith('spotify:artist:')) continue;
      final card = _parseArtistDataToCard(
        raw,
        id: rUri.split(':').last,
        uri: rUri,
      );
      if (card != null) relatedArtists.add(card);
    }

    final albums = <SpotifyHomeCardItem>[];
    final seenAlbums = <String>{};
    final groups = ((discography?['albums'] as Map<String, dynamic>?)?['items']
            as List<dynamic>?) ??
        const [];
    for (final group in groups.whereType<Map<String, dynamic>>()) {
      final releases =
          ((group['releases'] as Map<String, dynamic>?)?['items']
                  as List<dynamic>?) ??
              const [];
      for (final rel in releases.whereType<Map<String, dynamic>>()) {
        final aUri = rel['uri'] as String? ?? '';
        if (!aUri.startsWith('spotify:album:')) continue;
        final aid = aUri.split(':').last;
        final card = _parseAlbumDataToCard(rel, id: aid, uri: aUri);
        if (card != null && seenAlbums.add(card.id)) albums.add(card);
      }
    }

    return SpotifyArtistOverviewData(
      session: res.session,
      id: cleanId,
      name: artistCard?.title ?? 'Artist',
      imageUrl: artistCard?.imageUrl,
      topTracks: topTracks,
      relatedArtists: relatedArtists,
      albums: albums,
    );
  }

  /// Fetches user's top Spotify tracks via REST `me/top/tracks`.
  Future<({SpotifyWebSession session, List<Track> tracks})> fetchTopTracks(
    SpotifyWebSession session, {
    SpotifyTimeRange timeRange = SpotifyTimeRange.mediumTerm,
    int limit = 25,
  }) async {
    final res = await _getRestJson(
      session,
      'me/top/tracks',
      {'time_range': timeRange.apiValue, 'limit': '$limit', 'offset': '0'},
    );
    final items = (res.data['items'] as List<dynamic>?) ?? const [];
    final tracks = items
        .whereType<Map<String, dynamic>>()
        .map(_parseRestTrack)
        .whereType<Track>()
        .toList();
    return (session: res.session, tracks: tracks);
  }

  /// Fetches user's top Spotify artists via REST `me/top/artists`.
  Future<({SpotifyWebSession session, List<SpotifyHomeCardItem> artists})>
      fetchTopArtists(
    SpotifyWebSession session, {
    SpotifyTimeRange timeRange = SpotifyTimeRange.mediumTerm,
    int limit = 20,
  }) async {
    final res = await _getRestJson(
      session,
      'me/top/artists',
      {'time_range': timeRange.apiValue, 'limit': '$limit', 'offset': '0'},
    );
    final items = (res.data['items'] as List<dynamic>?) ?? const [];
    final artists = items.whereType<Map<String, dynamic>>().map((a) {
      final id = a['id'] as String? ?? '';
      final uri = a['uri'] as String? ?? 'spotify:artist:$id';
      final name = (a['name'] as String? ?? '').trim();
      final imgs = a['images'] as List<dynamic>? ?? const [];
      final img = imgs.isNotEmpty && imgs.first is Map<String, dynamic>
          ? (imgs.first as Map<String, dynamic>)['url'] as String?
          : null;
      return SpotifyHomeCardItem(
        kind: SpotifyHomeItemKind.artist,
        id: id,
        uri: uri,
        title: name.isNotEmpty ? name : 'Artist',
        subtitle: 'Top Artist',
        imageUrl: img,
      );
    }).where((a) => a.id.isNotEmpty).toList();
    return (session: res.session, artists: artists);
  }

  /// Likes tracks on the connected Spotify account via `addToLibrary`.
  Future<SpotifyWebSession> addToLibrary(
    SpotifyWebSession session,
    List<String> trackUris,
  ) async {
    if (trackUris.isEmpty) return session;
    final res = await _gql(session, 'addToLibrary', {
      'libraryItemUris': trackUris,
    });
    return res.session;
  }

  /// Unlikes tracks on the connected Spotify account via `removeFromLibrary`.
  Future<SpotifyWebSession> removeFromLibrary(
    SpotifyWebSession session,
    List<String> trackUris,
  ) async {
    if (trackUris.isEmpty) return session;
    final res = await _gql(session, 'removeFromLibrary', {
      'libraryItemUris': trackUris,
    });
    return res.session;
  }

  /// Appends tracks to a Spotify playlist via `addToPlaylist`.
  Future<SpotifyWebSession> addToPlaylist(
    SpotifyWebSession session,
    String playlistId,
    List<String> trackUris,
  ) async {
    if (trackUris.isEmpty) return session;
    final res = await _gql(session, 'addToPlaylist', {
      'playlistUri': 'spotify:playlist:$playlistId',
      'playlistItemUris': trackUris,
      'newPosition': {
        'moveType': 'BOTTOM_OF_PLAYLIST',
        'fromUid': null,
      },
    });
    return res.session;
  }

  /// Removes playlist item UIDs from a Spotify playlist via `removeFromPlaylist`.
  Future<SpotifyWebSession> removeFromPlaylist(
    SpotifyWebSession session,
    String playlistId,
    List<String> itemUids,
  ) async {
    if (itemUids.isEmpty) return session;
    final res = await _gql(session, 'removeFromPlaylist', {
      'playlistUri': 'spotify:playlist:$playlistId',
      'uids': itemUids,
    });
    return res.session;
  }

  /// Reorders playlist item UIDs in Spotify via `moveItemsInPlaylist`.
  Future<SpotifyWebSession> moveItemsInPlaylist(
    SpotifyWebSession session,
    String playlistId,
    List<String> itemUids, {
    String? beforeUid,
  }) async {
    if (itemUids.isEmpty) return session;
    final res = await _gql(session, 'moveItemsInPlaylist', {
      'playlistUri': 'spotify:playlist:$playlistId',
      'uids': itemUids,
      'newPosition': {
        'moveType': beforeUid != null ? 'BEFORE_UID' : 'BOTTOM_OF_PLAYLIST',
        'fromUid': beforeUid,
      },
    });
    return res.session;
  }

  /// Creates a playlist on the connected Spotify account and adds it to rootlist.
  Future<({SpotifyWebSession session, String playlistId})> createPlaylist(
    SpotifyWebSession session,
    String name,
  ) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty) {
      throw ArgumentError('Playlist name cannot be empty.');
    }
    var active = await ensureValidSession(session);
    final username = await _resolveUsername(active);
    active = username.session;

    final created = await _postPlaylistV2(active, 'playlist', {
      'ops': [
        {
          'kind': 'UPDATE_LIST_ATTRIBUTES',
          'updateListAttributes': {
            'newAttributes': {
              'values': {'name': trimmed},
            },
          },
        },
      ],
    });
    active = created.session;
    final uri = created.data?['uri'] as String? ?? '';
    if (!uri.startsWith('spotify:playlist:')) {
      throw StateError('Spotify createPlaylist returned no playlist URI.');
    }
    active = await _addToRootlist(active, username.username, uri);
    return (session: active, playlistId: uri.split(':').last);
  }

  /// Renames a Spotify playlist via `playlist/v2`.
  Future<SpotifyWebSession> renamePlaylist(
    SpotifyWebSession session,
    String playlistId,
    String newName,
  ) async {
    final trimmed = newName.trim();
    if (trimmed.isEmpty) return session;
    final res = await _postPlaylistV2(session, 'playlist/$playlistId/changes', {
      'deltas': [
        {
          'ops': [
            {
              'kind': 'UPDATE_LIST_ATTRIBUTES',
              'updateListAttributes': {
                'newAttributes': {
                  'values': {'name': trimmed},
                },
              },
            },
          ],
          'info': {
            'source': {'client': 'WEBPLAYER'},
          },
        },
      ],
    });
    return res.session;
  }

  /// Removes a Spotify playlist from the user's rootlist (Delete / Unfollow).
  Future<SpotifyWebSession> deletePlaylist(
    SpotifyWebSession session,
    String playlistId,
  ) async {
    final userRes = await _resolveUsername(session);
    final encodedUser = Uri.encodeComponent(userRes.username);
    final res = await _postPlaylistV2(
      userRes.session,
      'user/$encodedUser/rootlist/changes',
      {
        'deltas': [
          {
            'ops': [
              {
                'kind': 'REM',
                'rem': {
                  'items': [
                    {'uri': 'spotify:playlist:$playlistId'},
                  ],
                  'itemsAsKey': true,
                },
              },
            ],
            'info': {
              'source': {'client': 'WEBPLAYER'},
            },
          },
        ],
      },
    );
    return res.session;
  }

  Future<({SpotifyWebSession session, String username})> _resolveUsername(
    SpotifyWebSession session,
  ) async {
    var active = await ensureValidSession(session);
    if (active.accountUsername != null && active.accountUsername!.isNotEmpty) {
      return (session: active, username: active.accountUsername!);
    }
    final prof = await _gql(active, 'profileAttributes', const {});
    active = prof.session;
    final profile =
        (prof.data['me'] as Map<String, dynamic>?)?['profile']
            as Map<String, dynamic>?;
    final username = (profile?['username'] as String?) ??
        (profile?['uri'] as String?)?.split(':').last ??
        '';
    if (username.isEmpty) {
      throw StateError('Unable to determine Spotify username.');
    }
    active = active.copyWith(
      accountName: profile?['name'] as String?,
      accountUsername: username,
    );
    return (session: active, username: username);
  }

  Future<SpotifyWebSession> _addToRootlist(
    SpotifyWebSession session,
    String username,
    String uri,
  ) async {
    final encodedUser = Uri.encodeComponent(username);
    final res = await _postPlaylistV2(
      session,
      'user/$encodedUser/rootlist/changes',
      {
        'deltas': [
          {
            'ops': [
              {
                'kind': 'ADD',
                'add': {
                  'items': [
                    {
                      'uri': uri,
                      'attributes': {'timestamp': _clockMs().toString()},
                    },
                  ],
                  'addFirst': true,
                },
              },
            ],
            'info': {
              'source': {'client': 'WEBPLAYER'},
            },
          },
        ],
      },
    );
    return res.session;
  }

  Future<({SpotifyWebSession session, Map<String, dynamic>? data})>
      _postPlaylistV2(
    SpotifyWebSession session,
    String path,
    Map<String, dynamic> body,
  ) async {
    var active = session;
    var refreshed = false;
    while (true) {
      active = await ensureValidSession(active);
      final res = await _client
          .post(
            Uri.parse('$_playlistServiceBaseUrl/$path'),
            headers: {
              'Accept': 'application/json',
              'Content-Type': 'application/json;charset=UTF-8',
              'Origin': 'https://open.spotify.com',
              'Referer': 'https://open.spotify.com/',
              'app-platform': 'WebPlayer',
              'spotify-app-version': _appVersion,
              'User-Agent': _userAgent,
              'Authorization': 'Bearer ${active.accessToken}',
              'client-token': active.clientToken ?? '',
            },
            body: jsonEncode(body),
          )
          .timeout(const Duration(seconds: 15));

      if (res.statusCode == 401 && !refreshed) {
        refreshed = true;
        active = await ensureValidSession(
          active.copyWith(clearTokens: true),
          forceRefresh: true,
        );
        continue;
      }
      if (res.statusCode == 401 || res.statusCode == 403) {
        throw SpotifySessionExpiredException(
          'Spotify session expired (HTTP ${res.statusCode}).',
        );
      }
      if (res.statusCode < 200 || res.statusCode >= 300) {
        throw StateError('Spotify playlist action failed (HTTP ${res.statusCode}).');
      }
      Map<String, dynamic>? decoded;
      if (res.body.trim().isNotEmpty) {
        final raw = jsonDecode(res.body);
        if (raw is Map<String, dynamic>) decoded = raw;
      }
      return (session: active, data: decoded);
    }
  }

  Future<({SpotifyWebSession session, Map<String, dynamic> data})> _getRestJson(
    SpotifyWebSession session,
    String path,
    Map<String, String> queryParams,
  ) async {
    var active = session;
    var refreshed = false;
    final uri = Uri.parse('$_restBaseUrl/$path').replace(
      queryParameters: queryParams,
    );
    while (true) {
      active = await ensureValidSession(active);
      final res = await _client
          .get(
            uri,
            headers: {
              'Accept': 'application/json',
              'Origin': 'https://open.spotify.com',
              'Referer': 'https://open.spotify.com/',
              'app-platform': 'WebPlayer',
              'User-Agent': _userAgent,
              'Authorization': 'Bearer ${active.accessToken}',
            },
          )
          .timeout(const Duration(seconds: 12));

      if (res.statusCode == 401 && !refreshed) {
        refreshed = true;
        active = await ensureValidSession(
          active.copyWith(clearTokens: true),
          forceRefresh: true,
        );
        continue;
      }
      if (res.statusCode == 401 || res.statusCode == 403) {
        throw SpotifySessionExpiredException(
          'Spotify session expired (HTTP ${res.statusCode}). Please sign in again.',
        );
      }
      if (res.statusCode == 429) {
        throw StateError('Spotify rate limit reached. Try again shortly.');
      }
      if (res.statusCode < 200 || res.statusCode >= 300) {
        throw StateError('Spotify $path failed (HTTP ${res.statusCode}).');
      }
      final decoded = jsonDecode(utf8.decode(res.bodyBytes));
      if (decoded is! Map) {
        throw StateError('Unexpected Spotify response for $path.');
      }
      return (
        session: active,
        data: Map<String, dynamic>.from(decoded),
      );
    }
  }

  static SpotifyHomeShelf? _parseHomeSection(
    dynamic rawSection, {
    required int index,
    bool isCompactFirst = false,
  }) {
    if (rawSection is! Map<String, dynamic>) return null;
    final data = rawSection['data'] as Map<String, dynamic>?;
    final typename = data?['__typename'] as String? ?? '';
    final titleObj = data?['title'] as Map<String, dynamic>?;
    final rawTitle = (titleObj?['transformedLabel'] as String?) ??
        (titleObj?['translatedBaseText'] as String?) ??
        (titleObj?['text'] as String?) ??
        '';

    final sectionItems =
        (rawSection['sectionItems'] as Map<String, dynamic>?)?['items']
            as List<dynamic>? ??
            const [];
    final cards = <SpotifyHomeCardItem>[];
    for (final entry in sectionItems) {
      if (entry is! Map<String, dynamic>) continue;
      final content = entry['content'] as Map<String, dynamic>?;
      final card = _parseHomeItem(content);
      if (card != null) cards.add(card);
    }
    if (cards.isEmpty) return null;

    final isCompact = isCompactFirst ||
        typename.toLowerCase().contains('shortcut') ||
        rawTitle.isEmpty && index == 0;
    return SpotifyHomeShelf(
      key: (rawSection['uri'] as String?) ?? 'sp_section_$index',
      title: rawTitle.trim().isNotEmpty
          ? rawTitle.trim()
          : (isCompact ? 'Quick Picks' : 'Spotify Picks'),
      items: cards,
      isCompact: isCompact,
    );
  }

  static SpotifyHomeCardItem? _parseHomeItem(Map<String, dynamic>? content) {
    if (content == null) return null;
    final wrapperType = content['__typename'] as String? ?? '';
    final data = content['data'] as Map<String, dynamic>?;
    if (data == null) return null;

    if (wrapperType == 'PlaylistResponseWrapper') {
      final uri = data['uri'] as String? ?? '';
      if (!uri.startsWith('spotify:playlist:')) return null;
      final id = uri.split(':').last;
      final title = (data['name'] as String? ?? '').trim();
      if (title.isEmpty) return null;
      final owner = ((data['ownerV2'] as Map<String, dynamic>?)?['data']
              as Map<String, dynamic>?)?['name']
          as String?;
      final img = _extractPlaylistCover(data['images']);
      return SpotifyHomeCardItem(
        kind: SpotifyHomeItemKind.playlist,
        id: id,
        uri: uri,
        title: title,
        subtitle: (owner != null && owner.trim().isNotEmpty) ? owner.trim() : 'Playlist',
        imageUrl: img,
      );
    }

    if (wrapperType == 'AlbumResponseWrapper') {
      final uri = data['uri'] as String? ?? '';
      if (!uri.startsWith('spotify:album:')) return null;
      final id = uri.split(':').last;
      final title = (data['name'] as String? ?? '').trim();
      if (title.isEmpty) return null;
      final artistItems =
          (data['artists'] as Map<String, dynamic>?)?['items'] as List<dynamic>? ??
              const [];
      final artists = artistItems
          .whereType<Map<String, dynamic>>()
          .map((a) => (a['profile'] as Map<String, dynamic>?)?['name'] as String? ?? '')
          .where((n) => n.trim().isNotEmpty)
          .toList();
      final img = _firstImageUrl(
        (data['coverArt'] as Map<String, dynamic>?)?['sources'],
      );
      return SpotifyHomeCardItem(
        kind: SpotifyHomeItemKind.album,
        id: id,
        uri: uri,
        title: title,
        subtitle: artists.isNotEmpty ? artists.join(', ') : 'Album',
        imageUrl: img,
      );
    }

    if (wrapperType == 'ArtistResponseWrapper') {
      final uri = data['uri'] as String? ?? '';
      if (!uri.startsWith('spotify:artist:')) return null;
      final id = uri.split(':').last;
      final name = ((data['profile'] as Map<String, dynamic>?)?['name'] as String?) ??
          (data['name'] as String?) ??
          '';
      if (name.trim().isEmpty) return null;
      final img = _firstImageUrl(
        ((data['visuals'] as Map<String, dynamic>?)?['avatarImage']
            as Map<String, dynamic>?)?['sources'],
      );
      return SpotifyHomeCardItem(
        kind: SpotifyHomeItemKind.artist,
        id: id,
        uri: uri,
        title: name.trim(),
        subtitle: 'Artist',
        imageUrl: img,
      );
    }

    return null;
  }

  static List<SpotifyHomeCategory> _parseBrowseCategories(
    Map<String, dynamic> data,
  ) {
    final browse = data['browse'];
    final sectionsObj = browse is Map ? browse['sections'] : null;
    final sections = (sectionsObj is Map && sectionsObj['items'] is List)
        ? sectionsObj['items'] as List
        : const [];
    final out = <SpotifyHomeCategory>[];
    final seen = <String>{};
    for (final sec in sections.whereType<Map<String, dynamic>>()) {
      final secType = (sec['data'] as Map<String, dynamic>?)?['__typename'];
      if (secType != 'BrowseGridSectionData') continue;
      final items =
          (sec['sectionItems'] as Map<String, dynamic>?)?['items']
              as List<dynamic>? ??
              const [];
      for (final item in items.whereType<Map<String, dynamic>>()) {
        final uri = item['uri'] as String?;
        if (uri == null || !uri.startsWith('spotify:page:')) continue;
        final titleMap = ((((item['content'] as Map<String, dynamic>?)?['data']
                        as Map<String, dynamic>?)?['data']
                    as Map<String, dynamic>?)?['cardRepresentation']
                as Map<String, dynamic>?)?['title']
            as Map<String, dynamic>?;
        final label = (titleMap?['transformedLabel'] as String?) ??
            (titleMap?['translatedBaseText'] as String?);
        if (label != null && label.trim().isNotEmpty && seen.add(uri)) {
          out.add(SpotifyHomeCategory(uri: uri, title: label.trim()));
        }
      }
    }
    return out;
  }

  static List<SpotifyHomeCardItem> _parseNewReleases(
    Map<String, dynamic> data,
  ) {
    final items =
        (data['whatsNewFeedItems'] as Map<String, dynamic>?)?['items']
            as List<dynamic>? ??
            const [];
    final out = <SpotifyHomeCardItem>[];
    final seen = <String>{};
    for (final entry in items.whereType<Map<String, dynamic>>()) {
      final content = entry['content'] as Map<String, dynamic>?;
      final card = _parseHomeItem(content);
      if (card != null &&
          card.kind == SpotifyHomeItemKind.album &&
          seen.add(card.id)) {
        out.add(card);
      }
    }
    return out;
  }

  static String? _firstImageUrl(dynamic sourcesObj) {
    if (sourcesObj is! List || sourcesObj.isEmpty) return null;
    final first = sourcesObj.first;
    if (first is Map<String, dynamic>) {
      final url = first['url'] as String?;
      if (url != null && url.isNotEmpty) return url;
    }
    return null;
  }

  static String? _extractPlaylistCover(dynamic imagesObj) {
    if (imagesObj is! Map<String, dynamic>) return null;
    final items = imagesObj['items'] as List<dynamic>?;
    if (items == null || items.isEmpty) return null;
    for (final item in items) {
      if (item is! Map<String, dynamic>) continue;
      final sources = item['sources'] as List<dynamic>?;
      if (sources is List && sources.isNotEmpty && sources.first is Map) {
        final url = (sources.first as Map)['url'] as String?;
        if (url != null && url.isNotEmpty) return url;
      }
    }
    return null;
  }

  static SpotifyHomeCardItem? _parseAlbumDataToCard(
    Map<String, dynamic> data, {
    required String id,
    required String uri,
  }) {
    final title = (data['name'] as String? ?? '').trim();
    if (title.isEmpty) return null;
    final artistItems =
        (data['artists'] as Map<String, dynamic>?)?['items'] as List<dynamic>? ??
            const [];
    final artists = artistItems
        .whereType<Map<String, dynamic>>()
        .map((a) => (a['profile'] as Map<String, dynamic>?)?['name'] as String? ?? '')
        .where((n) => n.trim().isNotEmpty)
        .toList();
    final img = _firstImageUrl(
      (data['coverArt'] as Map<String, dynamic>?)?['sources'],
    );
    return SpotifyHomeCardItem(
      kind: SpotifyHomeItemKind.album,
      id: id,
      uri: uri,
      title: title,
      subtitle: artists.isNotEmpty ? artists.join(', ') : 'Album',
      imageUrl: img,
    );
  }

  static SpotifyHomeCardItem? _parseArtistDataToCard(
    Map<String, dynamic> data, {
    required String id,
    required String uri,
  }) {
    final name = ((data['profile'] as Map<String, dynamic>?)?['name'] as String?) ??
        (data['name'] as String?) ??
        '';
    if (name.trim().isEmpty) return null;
    final img = _firstImageUrl(
      ((data['visuals'] as Map<String, dynamic>?)?['avatarImage']
          as Map<String, dynamic>?)?['sources'],
    );
    return SpotifyHomeCardItem(
      kind: SpotifyHomeItemKind.artist,
      id: id,
      uri: uri,
      title: name.trim(),
      subtitle: 'Artist',
      imageUrl: img,
    );
  }

  static Track? _parseRestTrack(Map<String, dynamic> track) {
    final id = track['id'] as String?;
    final name = (track['name'] as String? ?? '').trim();
    if (id == null || id.isEmpty || name.isEmpty) return null;
    final artists = (track['artists'] as List<dynamic>? ?? const [])
        .whereType<Map<String, dynamic>>()
        .map((a) => a['name'] as String? ?? '')
        .where((n) => n.trim().isNotEmpty)
        .toList();
    final albumObj = track['album'] as Map<String, dynamic>?;
    final imgs = albumObj?['images'] as List<dynamic>? ?? const [];
    final art = imgs.isNotEmpty && imgs.first is Map<String, dynamic>
        ? (imgs.first as Map<String, dynamic>)['url'] as String?
        : null;
    final durMs = (track['duration_ms'] as num?)?.toInt() ?? 0;
    return Track(
      id: 'sp_$id',
      title: name,
      artist: artists.isNotEmpty ? artists.join(', ') : 'Unknown Artist',
      album: (albumObj?['name'] as String? ?? '').trim(),
      durationSeconds: durMs ~/ 1000,
      artworkUrl: art,
      spotifyTrackId: id,
      sourceType: TrackSourceType.ytStream,
    );
  }

  static Track? _parseTrackFromWrapper(
    Map<String, dynamic>? wrapper, {
    bool isLiked = false,
    String? uid,
    String? addedAtIso,
  }) {
    if (wrapper == null) return null;
    final data = wrapper['data'] as Map<String, dynamic>?;
    if (data == null) return null;
    return _parseDirectTrack(
      data,
      wrapperUri: (wrapper['_uri'] as String?) ?? (wrapper['uri'] as String?),
      isLiked: isLiked,
      uid: uid,
      addedAtIso: addedAtIso,
    );
  }

  static Track? _parseDirectTrack(
    Map<String, dynamic> data, {
    String? wrapperUri,
    bool isLiked = false,
    String? uid,
    String? addedAtIso,
  }) {
    final typename = data['__typename'] as String?;
    if (typename != null && typename != 'Track') return null;

    final uri = wrapperUri ?? (data['uri'] as String?) ?? '';
    if (!uri.startsWith('spotify:track:')) return null;
    final spId = uri.split(':').last;
    final title = (data['name'] as String? ?? '').trim();
    if (spId.isEmpty || title.isEmpty) return null;

    final artistsItems =
        (data['artists'] as Map<String, dynamic>?)?['items'] as List<dynamic>? ??
            const [];
    final artistNames = artistsItems
        .whereType<Map<String, dynamic>>()
        .map((a) => (a['profile'] as Map<String, dynamic>?)?['name'] as String? ?? '')
        .where((n) => n.trim().isNotEmpty)
        .toList();
    final artist = artistNames.isNotEmpty ? artistNames.join(', ') : 'Unknown Artist';

    final albumObj = data['albumOfTrack'] as Map<String, dynamic>?;
    final albumName = (albumObj?['name'] as String? ?? '').trim();
    final coverSources =
        (albumObj?['coverArt'] as Map<String, dynamic>?)?['sources']
            as List<dynamic>?;
    String? artUrl;
    if (coverSources != null && coverSources.isNotEmpty) {
      final first = coverSources.first;
      if (first is Map<String, dynamic>) {
        artUrl = first['url'] as String?;
      }
    }

    final durationMs = ((data['duration']
                as Map<String, dynamic>?)?['totalMilliseconds'] as num?)
            ?.toInt() ??
        ((data['trackDuration'] as Map<String, dynamic>?)?['totalMilliseconds']
                as num?)
            ?.toInt() ??
        (data['durationMs'] as num?)?.toInt() ??
        0;

    return Track(
      id: 'sp_$spId',
      title: title,
      artist: artist,
      album: albumName,
      durationSeconds: durationMs ~/ 1000,
      artworkUrl: artUrl,
      spotifyTrackId: spId,
      sourceType: TrackSourceType.ytStream,
      isLiked: isLiked,
      spotifyItemUid: uid,
      addedAtIso: addedAtIso,
    );
  }

  static String _randomHex(int bytes) {
    final rng = Random.secure();
    return List<String>.generate(
      bytes,
      (_) => rng.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
  }
}
