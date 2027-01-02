import 'dart:convert';

import 'package:http/http.dart' as http;

import '../../domain/models/track.dart';
import 'web_cors_client.dart';

class ArtistSummary {
  const ArtistSummary({
    required this.id,
    required this.name,
    this.imageUrl,
    this.fansCount = 0,
  });

  final String id;
  final String name;
  final String? imageUrl;
  final int fansCount;
}

class AlbumSummary {
  const AlbumSummary({
    required this.id,
    required this.title,
    required this.artistName,
    this.coverUrl,
    this.releaseYear = '',
    this.recordType = 'Album',
  });

  final String id;
  final String title;
  final String artistName;
  final String? coverUrl;
  final String releaseYear;
  final String recordType;
}

class ArtistProfileData {
  const ArtistProfileData({
    required this.artist,
    required this.bio,
    required this.topTracks,
    required this.albums,
    required this.similarArtists,
  });

  final ArtistSummary artist;
  final String bio;
  final List<Track> topTracks;
  final List<AlbumSummary> albums;
  final List<ArtistSummary> similarArtists;
}

class AlbumDetailData {
  const AlbumDetailData({
    required this.album,
    required this.tracks,
  });

  final AlbumSummary album;
  final List<Track> tracks;
}

/// Fetches rich artist discography, similar artists, bio, and album tracklists via free public APIs.
class MusicMetadataService {
  MusicMetadataService({http.Client? client})
      : _client = client ?? createOffbeatHttpClient();

  final http.Client _client;
  static const _deezerBase = 'https://api.deezer.com';

  Future<ArtistProfileData> fetchArtistProfile(String artistName) async {
    final query = artistName.split(',').first.trim();
    if (query.isEmpty) {
      return ArtistProfileData(
        artist: const ArtistSummary(id: '', name: 'Artist'),
        bio: 'Explore top songs, albums, and related artists on offBeat.',
        topTracks: const [],
        albums: const [],
        similarArtists: const [],
      );
    }

    ArtistSummary artist = ArtistSummary(id: '', name: query);
    try {
      final searchRes = await _client
          .get(Uri.parse('$_deezerBase/search/artist?q=${Uri.encodeQueryComponent(query)}&limit=1'))
          .timeout(const Duration(seconds: 10));

      if (searchRes.statusCode == 200) {
        final decoded = jsonDecode(utf8.decode(searchRes.bodyBytes));
        final list = (decoded is Map ? decoded['data'] : null);
        if (list is List && list.isNotEmpty && list.first is Map) {
          final a = Map<String, dynamic>.from(list.first as Map);
          final rawId = a['id']?.toString() ?? '';
          if (rawId.isNotEmpty && rawId != 'null') {
            artist = ArtistSummary(
              id: rawId,
              name: a['name'] is String ? a['name'] as String : query,
              imageUrl: (a['picture_xl'] ?? a['picture_big'] ?? a['picture_medium']) as String?,
              fansCount: (a['nb_fan'] as num?)?.toInt() ?? 0,
            );
          }
        }
      }
    } catch (_) {}

    if (artist.id.isEmpty) {
      final bio = await _fetchWikiBio(query);
      return ArtistProfileData(
        artist: artist,
        bio: bio,
        topTracks: const [],
        albums: const [],
        similarArtists: const [],
      );
    }

    final results = await Future.wait([
      _fetchWikiBio(artist.name),
      _fetchArtistTopTracks(artist.id, artist.name),
      _fetchArtistAlbums(artist.id, artist.name),
      _fetchSimilarArtists(artist.id),
    ]);

    return ArtistProfileData(
      artist: artist,
      bio: results[0] as String,
      topTracks: results[1] as List<Track>,
      albums: results[2] as List<AlbumSummary>,
      similarArtists: results[3] as List<ArtistSummary>,
    );
  }

  Future<AlbumDetailData> fetchAlbumDetail(AlbumSummary summary) async {
    if (summary.id.isEmpty || summary.id == 'null') {
      return AlbumDetailData(album: summary, tracks: const []);
    }
    try {
      final res = await _client
          .get(Uri.parse('$_deezerBase/album/${Uri.encodeComponent(summary.id)}'))
          .timeout(const Duration(seconds: 10));
      if (res.statusCode != 200) {
        return AlbumDetailData(album: summary, tracks: const []);
      }

      final decoded = jsonDecode(utf8.decode(res.bodyBytes));
      if (decoded is! Map) {
        return AlbumDetailData(album: summary, tracks: const []);
      }
      final data = Map<String, dynamic>.from(decoded);
      if (data.containsKey('error')) {
        return AlbumDetailData(album: summary, tracks: const []);
      }
      final cover = (data['cover_xl'] ?? data['cover_big'] ?? summary.coverUrl) as String?;
      final releaseDate = data['release_date'] as String? ?? summary.releaseYear;
      final year = releaseDate.length >= 4 ? releaseDate.substring(0, 4) : releaseDate;
      final artistName =
          (data['artist'] is Map ? (data['artist'] as Map)['name'] : null) as String? ??
              summary.artistName;

      final tracksNode = data['tracks'];
      final rawTracks = (tracksNode is Map && tracksNode['data'] is List)
          ? (tracksNode['data'] as List)
          : const [];
      final tracks = rawTracks.whereType<Map>().map((raw) {
        final t = Map<String, dynamic>.from(raw);
        final artistObj = t['artist'] is Map ? t['artist'] as Map : null;
        return Track(
          id: 'dz_${t['id']}',
          title: t['title'] is String ? t['title'] as String : 'Unknown Track',
          artist: artistObj?['name'] is String
              ? artistObj!['name'] as String
              : artistName,
          album: data['title'] is String ? data['title'] as String : summary.title,
          durationSeconds: (t['duration'] as num?)?.toInt() ?? 0,
          artworkUrl: cover,
          sourceType: TrackSourceType.ytStream,
          codecLabel: 'AAC',
        );
      }).toList();

      return AlbumDetailData(
        album: AlbumSummary(
          id: summary.id,
          title: data['title'] is String ? data['title'] as String : summary.title,
          artistName: artistName,
          coverUrl: cover,
          releaseYear: year,
          recordType: summary.recordType,
        ),
        tracks: tracks,
      );
    } catch (_) {
      return AlbumDetailData(album: summary, tracks: const []);
    }
  }

  Future<List<AlbumSummary>> searchAlbums(String query, {int limit = 8}) async {
    if (query.trim().isEmpty) return const [];
    try {
      final res = await _client
          .get(Uri.parse('$_deezerBase/search/album?q=${Uri.encodeQueryComponent(query)}&limit=$limit'))
          .timeout(const Duration(seconds: 8));
      if (res.statusCode != 200) return const [];
      final decoded = jsonDecode(utf8.decode(res.bodyBytes));
      final list = (decoded is Map ? decoded['data'] : null);
      if (list is! List) return const [];
      return list.whereType<Map>().map((raw) {
        final a = Map<String, dynamic>.from(raw);
        final rawId = a['id']?.toString() ?? '';
        if (rawId.isEmpty || rawId == 'null') return null;
        final artistObj = a['artist'] is Map ? a['artist'] as Map : null;
        return AlbumSummary(
          id: rawId,
          title: a['title'] is String ? a['title'] as String : 'Album',
          artistName: artistObj?['name'] is String ? artistObj!['name'] as String : '',
          coverUrl: (a['cover_big'] ?? a['cover_medium']) as String?,
          recordType: ((a['record_type'] as String?) ?? 'album').toUpperCase(),
        );
      }).whereType<AlbumSummary>().toList();
    } catch (_) {
      return const [];
    }
  }

  Future<AlbumDetailData?> findAlbumForTrack(Track track) async {
    final query = track.album.isNotEmpty
        ? '${track.album} ${track.artist.split(',').first}'
        : '${track.title} ${track.artist.split(',').first}';
    final albums = await searchAlbums(query, limit: 1);
    if (albums.isEmpty) return null;
    return fetchAlbumDetail(albums.first);
  }

  Future<List<Track>> _fetchArtistTopTracks(String artistId, String artistName) async {
    try {
      final res = await _client
          .get(Uri.parse('$_deezerBase/artist/${Uri.encodeComponent(artistId)}/top?limit=15'))
          .timeout(const Duration(seconds: 8));
      if (res.statusCode != 200) return const [];
      final decoded = jsonDecode(utf8.decode(res.bodyBytes));
      final list = (decoded is Map ? decoded['data'] : null);
      if (list is! List) return const [];
      return list.whereType<Map>().map((raw) {
        final t = Map<String, dynamic>.from(raw);
        final albumObj = t['album'] is Map ? t['album'] as Map : null;
        final artistObj = t['artist'] is Map ? t['artist'] as Map : null;
        return Track(
          id: 'dz_${t['id']}',
          title: t['title'] is String ? t['title'] as String : 'Track',
          artist: artistObj?['name'] is String ? artistObj!['name'] as String : artistName,
          album: albumObj?['title'] is String ? albumObj!['title'] as String : '',
          durationSeconds: (t['duration'] as num?)?.toInt() ?? 0,
          artworkUrl: (albumObj?['cover_big'] ?? albumObj?['cover_medium']) as String?,
          sourceType: TrackSourceType.ytStream,
          codecLabel: 'AAC',
        );
      }).toList();
    } catch (_) {
      return const [];
    }
  }

  Future<List<AlbumSummary>> _fetchArtistAlbums(String artistId, String artistName) async {
    try {
      final res = await _client
          .get(Uri.parse('$_deezerBase/artist/${Uri.encodeComponent(artistId)}/albums?limit=20'))
          .timeout(const Duration(seconds: 8));
      if (res.statusCode != 200) return const [];
      final decoded = jsonDecode(utf8.decode(res.bodyBytes));
      final list = (decoded is Map ? decoded['data'] : null);
      if (list is! List) return const [];
      return list.whereType<Map>().map((raw) {
        final a = Map<String, dynamic>.from(raw);
        final rawId = a['id']?.toString() ?? '';
        if (rawId.isEmpty || rawId == 'null') return null;
        final date = a['release_date'] is String ? a['release_date'] as String : '';
        final year = date.length >= 4 ? date.substring(0, 4) : '';
        return AlbumSummary(
          id: rawId,
          title: a['title'] is String ? a['title'] as String : 'Album',
          artistName: artistName,
          coverUrl: (a['cover_big'] ?? a['cover_medium']) as String?,
          releaseYear: year,
          recordType: ((a['record_type'] as String?) ?? 'album').toUpperCase(),
        );
      }).whereType<AlbumSummary>().toList();
    } catch (_) {
      return const [];
    }
  }

  Future<List<ArtistSummary>> _fetchSimilarArtists(String artistId) async {
    try {
      final res = await _client
          .get(Uri.parse('$_deezerBase/artist/${Uri.encodeComponent(artistId)}/related?limit=10'))
          .timeout(const Duration(seconds: 8));
      if (res.statusCode != 200) return const [];
      final decoded = jsonDecode(utf8.decode(res.bodyBytes));
      final list = (decoded is Map ? decoded['data'] : null);
      if (list is! List) return const [];
      return list.whereType<Map>().map((raw) {
        final a = Map<String, dynamic>.from(raw);
        final rawId = a['id']?.toString() ?? '';
        if (rawId.isEmpty || rawId == 'null') return null;
        return ArtistSummary(
          id: rawId,
          name: a['name'] is String ? a['name'] as String : 'Artist',
          imageUrl: (a['picture_big'] ?? a['picture_medium']) as String?,
          fansCount: (a['nb_fan'] as num?)?.toInt() ?? 0,
        );
      }).whereType<ArtistSummary>().toList();
    } catch (_) {
      return const [];
    }
  }

  Future<String> _fetchWikiBio(String artistName) async {
    try {
      final slug = Uri.encodeComponent(artistName.trim().replaceAll(' ', '_'));
      final res = await _client
          .get(
            Uri.parse('https://en.wikipedia.org/api/rest_v1/page/summary/$slug'),
            headers: const {'User-Agent': 'OffbeatMusicPlayer/1.0'},
          )
          .timeout(const Duration(seconds: 6));
      if (res.statusCode == 200) {
        final decoded = jsonDecode(utf8.decode(res.bodyBytes));
        if (decoded is Map && decoded['type'] != 'disambiguation') {
          final extract = decoded['extract'] as String?;
          if (extract != null && extract.trim().isNotEmpty) {
            return extract.trim();
          }
        }
      }
    } catch (_) {}
    return 'Explore top songs, albums, and related artists on offBeat.';
  }

  void dispose() => _client.close();
}
