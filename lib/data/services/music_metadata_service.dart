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
    final searchRes = await _client
        .get(Uri.parse('$_deezerBase/search/artist?q=${Uri.encodeQueryComponent(query)}&limit=1'))
        .timeout(const Duration(seconds: 10));

    ArtistSummary artist = ArtistSummary(id: '', name: query);
    if (searchRes.statusCode == 200) {
      final list = (jsonDecode(searchRes.body)['data'] as List?) ?? const [];
      if (list.isNotEmpty && list.first is Map<String, dynamic>) {
        final a = list.first as Map<String, dynamic>;
        artist = ArtistSummary(
          id: a['id'].toString(),
          name: a['name'] as String? ?? query,
          imageUrl: (a['picture_xl'] ?? a['picture_big'] ?? a['picture_medium']) as String?,
          fansCount: (a['nb_fan'] as num?)?.toInt() ?? 0,
        );
      }
    }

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
    if (summary.id.isEmpty) {
      return AlbumDetailData(album: summary, tracks: const []);
    }
    final res = await _client
        .get(Uri.parse('$_deezerBase/album/${summary.id}'))
        .timeout(const Duration(seconds: 10));
    if (res.statusCode != 200) {
      return AlbumDetailData(album: summary, tracks: const []);
    }

    final data = jsonDecode(res.body) as Map<String, dynamic>;
    final cover = (data['cover_xl'] ?? data['cover_big'] ?? summary.coverUrl) as String?;
    final releaseDate = data['release_date'] as String? ?? summary.releaseYear;
    final year = releaseDate.length >= 4 ? releaseDate.substring(0, 4) : releaseDate;
    final artistName =
        (data['artist'] as Map<String, dynamic>?)?['name'] as String? ??
            summary.artistName;

    final rawTracks = ((data['tracks'] as Map<String, dynamic>?)?['data'] as List?) ?? const [];
    final tracks = rawTracks.whereType<Map<String, dynamic>>().map((t) {
      final artistObj = t['artist'] as Map<String, dynamic>?;
      return Track(
        id: 'dz_${t['id']}',
        title: t['title'] as String? ?? 'Unknown Track',
        artist: artistObj?['name'] as String? ?? artistName,
        album: data['title'] as String? ?? summary.title,
        durationSeconds: (t['duration'] as num?)?.toInt() ?? 0,
        artworkUrl: cover,
        sourceType: TrackSourceType.ytStream,
        codecLabel: 'AAC',
      );
    }).toList();

    return AlbumDetailData(
      album: AlbumSummary(
        id: summary.id,
        title: data['title'] as String? ?? summary.title,
        artistName: artistName,
        coverUrl: cover,
        releaseYear: year,
        recordType: summary.recordType,
      ),
      tracks: tracks,
    );
  }

  Future<List<AlbumSummary>> searchAlbums(String query, {int limit = 8}) async {
    try {
      final res = await _client
          .get(Uri.parse('$_deezerBase/search/album?q=${Uri.encodeQueryComponent(query)}&limit=$limit'))
          .timeout(const Duration(seconds: 8));
      if (res.statusCode != 200) return const [];
      final list = (jsonDecode(res.body)['data'] as List?) ?? const [];
      return list.whereType<Map<String, dynamic>>().map((a) {
        final artistObj = a['artist'] as Map<String, dynamic>?;
        return AlbumSummary(
          id: a['id'].toString(),
          title: a['title'] as String? ?? 'Album',
          artistName: artistObj?['name'] as String? ?? '',
          coverUrl: (a['cover_big'] ?? a['cover_medium']) as String?,
          recordType: (a['record_type'] as String? ?? 'album').toUpperCase(),
        );
      }).toList();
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
          .get(Uri.parse('$_deezerBase/artist/$artistId/top?limit=15'))
          .timeout(const Duration(seconds: 8));
      if (res.statusCode != 200) return const [];
      final list = (jsonDecode(res.body)['data'] as List?) ?? const [];
      return list.whereType<Map<String, dynamic>>().map((t) {
        final albumObj = t['album'] as Map<String, dynamic>?;
        return Track(
          id: 'dz_${t['id']}',
          title: t['title'] as String? ?? 'Track',
          artist: (t['artist'] as Map<String, dynamic>?)?['name'] as String? ?? artistName,
          album: albumObj?['title'] as String? ?? '',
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
          .get(Uri.parse('$_deezerBase/artist/$artistId/albums?limit=20'))
          .timeout(const Duration(seconds: 8));
      if (res.statusCode != 200) return const [];
      final list = (jsonDecode(res.body)['data'] as List?) ?? const [];
      return list.whereType<Map<String, dynamic>>().map((a) {
        final date = a['release_date'] as String? ?? '';
        final year = date.length >= 4 ? date.substring(0, 4) : '';
        return AlbumSummary(
          id: a['id'].toString(),
          title: a['title'] as String? ?? 'Album',
          artistName: artistName,
          coverUrl: (a['cover_big'] ?? a['cover_medium']) as String?,
          releaseYear: year,
          recordType: (a['record_type'] as String? ?? 'album').toUpperCase(),
        );
      }).toList();
    } catch (_) {
      return const [];
    }
  }

  Future<List<ArtistSummary>> _fetchSimilarArtists(String artistId) async {
    try {
      final res = await _client
          .get(Uri.parse('$_deezerBase/artist/$artistId/related?limit=10'))
          .timeout(const Duration(seconds: 8));
      if (res.statusCode != 200) return const [];
      final list = (jsonDecode(res.body)['data'] as List?) ?? const [];
      return list.whereType<Map<String, dynamic>>().map((a) {
        return ArtistSummary(
          id: a['id'].toString(),
          name: a['name'] as String? ?? 'Artist',
          imageUrl: (a['picture_big'] ?? a['picture_medium']) as String?,
          fansCount: (a['nb_fan'] as num?)?.toInt() ?? 0,
        );
      }).toList();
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
        final data = jsonDecode(res.body) as Map<String, dynamic>;
        final extract = data['extract'] as String?;
        if (extract != null && extract.trim().isNotEmpty) {
          return extract.trim();
        }
      }
    } catch (_) {}
    return 'Explore top songs, albums, and related artists on offBeat.';
  }

  void dispose() => _client.close();
}
