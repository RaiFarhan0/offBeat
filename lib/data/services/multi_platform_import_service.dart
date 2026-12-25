import 'dart:convert';

import 'package:http/http.dart' as http;

import '../../domain/models/playlist.dart';
import '../../domain/models/track.dart';
import 'web_cors_client.dart';

/// Imports public playlists & albums from Deezer, Apple Music, Tidal, and Amazon Music.
class MultiPlatformImportService {
  MultiPlatformImportService({http.Client? client})
      : _client = client ?? createOffbeatHttpClient();

  final http.Client _client;

  static const String _ua =
      'Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36';

  String? _cachedAppleDevToken;
  int _appleTokenExpirySec = 0;

  /// Returns the detected source platform name (`Deezer`, `Apple Music`, `Tidal`, `Amazon Music`), or `null`.
  static String? detectSource(String input) {
    final lower = input.toLowerCase().trim();
    if (lower.contains('deezer.com') || lower.contains('deezer.page.link')) {
      return 'Deezer';
    }
    if (lower.contains('music.apple.com') || lower.startsWith('pl.')) {
      return 'Apple Music';
    }
    if (lower.contains('tidal.com')) {
      return 'Tidal';
    }
    if (lower.contains('music.amazon.') ||
        RegExp(r'^B0[A-Z0-9]{8}$').hasMatch(input.trim())) {
      return 'Amazon Music';
    }
    return null;
  }

  static bool canHandle(String input) => detectSource(input) != null;

  /// Imports a playlist or album from any supported external music URL.
  Future<OffbeatPlaylist> importUrl(String input) async {
    final source = detectSource(input);
    switch (source) {
      case 'Deezer':
        return _importDeezer(input);
      case 'Apple Music':
        return _importAppleMusic(input);
      case 'Tidal':
        return _importTidal(input);
      case 'Amazon Music':
        return _importAmazonMusic(input);
      default:
        throw const FormatException(
          'Unsupported URL. Supports Spotify, YouTube Music, Deezer, Apple Music, Tidal, or Amazon Music.',
        );
    }
  }

  Future<OffbeatPlaylist> _importDeezer(String input) async {
    var trimmed = input.trim();
    if (trimmed.contains('deezer.page.link')) {
      final res = await _client
          .get(Uri.parse(trimmed), headers: const {'User-Agent': _ua})
          .timeout(const Duration(seconds: 12));
      trimmed = res.request?.url.toString() ?? trimmed;
    }

    final plMatch = RegExp(
      r'deezer\.com(?:/[a-z]{2})?/playlist/(\d+)',
      caseSensitive: false,
    ).firstMatch(trimmed);
    final alMatch = RegExp(
      r'deezer\.com(?:/[a-z]{2})?/album/(\d+)',
      caseSensitive: false,
    ).firstMatch(trimmed);

    final isAlbum = plMatch == null && alMatch != null;
    final id = plMatch?.group(1) ?? alMatch?.group(1);
    if (id == null) {
      throw const FormatException('Invalid Deezer playlist or album link.');
    }

    final url = isAlbum
        ? 'https://api.deezer.com/album/$id'
        : 'https://api.deezer.com/playlist/$id';
    final res = await _client
        .get(Uri.parse(url), headers: const {'User-Agent': _ua})
        .timeout(const Duration(seconds: 15));
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw StateError('Deezer request failed (HTTP ${res.statusCode}).');
    }

    final root = jsonDecode(res.body) as Map<String, dynamic>;
    if (root.containsKey('error')) {
      throw StateError('Deezer item not found or private.');
    }

    final title = (root['title'] as String?)?.trim().isNotEmpty == true
        ? (root['title'] as String).trim()
        : 'Deezer Import';
    final cover = (root['cover_xl'] as String?) ??
        (root['cover_big'] as String?) ??
        (root['picture_xl'] as String?) ??
        (root['picture_medium'] as String?);
    final albumArtist =
        (root['artist'] as Map<String, dynamic>?)?['name'] as String?;

    final tracks = <Track>[];
    var nextUrl = isAlbum
        ? 'https://api.deezer.com/album/$id/tracks?limit=100'
        : 'https://api.deezer.com/playlist/$id/tracks?limit=100';

    while (nextUrl.isNotEmpty && tracks.length < 500) {
      final tRes = await _client
          .get(Uri.parse(nextUrl), headers: const {'User-Agent': _ua})
          .timeout(const Duration(seconds: 15));
      if (tRes.statusCode < 200 || tRes.statusCode >= 300) break;
      final tMap = jsonDecode(tRes.body) as Map<String, dynamic>;
      final data = (tMap['data'] as List<dynamic>?) ?? const [];
      for (final raw in data.whereType<Map<String, dynamic>>()) {
        final tTitle = (raw['title'] as String? ?? '').trim();
        if (tTitle.isEmpty) continue;
        final tArtist =
            (raw['artist'] as Map<String, dynamic>?)?['name'] as String? ??
                albumArtist ??
                'Unknown Artist';
        final tAlbum =
            (raw['album'] as Map<String, dynamic>?)?['title'] as String? ??
                (isAlbum ? title : '');
        final tCover =
            (raw['album'] as Map<String, dynamic>?)?['cover_medium'] as String? ??
                cover;
        final dur = (raw['duration'] as num?)?.toInt() ?? 0;
        final tid = raw['id']?.toString() ?? '${tracks.length}';
        tracks.add(
          Track(
            id: 'dz_$tid',
            title: tTitle,
            artist: tArtist,
            album: tAlbum,
            durationSeconds: dur,
            artworkUrl: tCover,
            sourceType: TrackSourceType.ytStream,
          ),
        );
      }
      nextUrl = (tMap['next'] as String?) ?? '';
    }

    if (tracks.isEmpty) {
      throw StateError('No tracks found in this Deezer collection.');
    }

    return OffbeatPlaylist(
      id: 'dz_${isAlbum ? 'al' : 'pl'}_$id',
      name: title,
      origin: PlaylistOrigin.custom,
      artworkUrl: cover,
      tracks: tracks,
      lastSyncedAt: DateTime.now(),
    );
  }

  Future<OffbeatPlaylist> _importAppleMusic(String input) async {
    final trimmed = input.trim();
    String? storefront;
    String? id;
    var isAlbum = false;

    final plMatch = RegExp(
      r'music\.apple\.com(?:/([a-z]{2}))?/playlist/(?:[^/]+/)?(pl\.[a-zA-Z0-9_-]+)',
      caseSensitive: false,
    ).firstMatch(trimmed);
    final alMatch = RegExp(
      r'music\.apple\.com(?:/([a-z]{2}))?/album/(?:[^/]+/)?(\d+)',
      caseSensitive: false,
    ).firstMatch(trimmed);

    if (trimmed.startsWith('pl.')) {
      id = trimmed;
    } else if (plMatch != null) {
      storefront = plMatch.group(1)?.toLowerCase();
      id = plMatch.group(2);
    } else if (alMatch != null) {
      storefront = alMatch.group(1)?.toLowerCase();
      id = alMatch.group(2);
      isAlbum = true;
    }

    if (id == null || id.isEmpty) {
      throw const FormatException('Invalid Apple Music playlist or album URL.');
    }
    storefront ??= 'us';

    final token = await _getAppleDevToken();
    if (token == null) {
      throw StateError('Could not obtain Apple Music storefront token.');
    }

    final metaUrl = isAlbum
        ? 'https://api.music.apple.com/v1/catalog/$storefront/albums/$id'
        : 'https://api.music.apple.com/v1/catalog/$storefront/playlists/$id';
    final metaRes = await _client
        .get(
          Uri.parse(metaUrl),
          headers: {
            'Authorization': 'Bearer $token',
            'Origin': 'https://music.apple.com',
            'User-Agent': _ua,
          },
        )
        .timeout(const Duration(seconds: 15));

    if (metaRes.statusCode < 200 || metaRes.statusCode >= 300) {
      throw StateError(
        'Apple Music collection not found (HTTP ${metaRes.statusCode}).',
      );
    }

    final metaRoot = jsonDecode(metaRes.body) as Map<String, dynamic>;
    final dataList = (metaRoot['data'] as List<dynamic>?) ?? const [];
    if (dataList.isEmpty || dataList.first is! Map<String, dynamic>) {
      throw StateError('Apple Music collection is empty.');
    }
    final entry = dataList.first as Map<String, dynamic>;
    final attrs = (entry['attributes'] as Map<String, dynamic>?) ?? const {};
    final title = (attrs['name'] as String?)?.trim().isNotEmpty == true
        ? (attrs['name'] as String).trim()
        : 'Apple Music Import';
    final artRaw = (attrs['artwork'] as Map<String, dynamic>?)?['url'] as String?;
    final coverUrl =
        artRaw?.replaceAll('{w}', '600').replaceAll('{h}', '600');

    final tracks = <Track>[];
    String? nextUrl = isAlbum
        ? null
        : 'https://api.music.apple.com/v1/catalog/$storefront/playlists/$id/tracks?limit=100';

    if (isAlbum) {
      var page = ((entry['relationships'] as Map<String, dynamic>?)?['tracks']
              as Map<String, dynamic>?) ??
          const {};
      while (true) {
        final items = (page['data'] as List<dynamic>?) ?? const [];
        for (final item in items.whereType<Map<String, dynamic>>()) {
          final parsed = _parseAppleTrack(item, defaultCover: coverUrl, album: title);
          if (parsed != null) tracks.add(parsed);
        }
        final next = page['next'] as String?;
        if (next == null || next.isEmpty || tracks.length >= 500) break;
        final full = next.startsWith('/')
            ? 'https://api.music.apple.com$next'
            : next;
        final nRes = await _client
            .get(
              Uri.parse(full),
              headers: {
                'Authorization': 'Bearer $token',
                'Origin': 'https://music.apple.com',
                'User-Agent': _ua,
              },
            )
            .timeout(const Duration(seconds: 15));
        if (nRes.statusCode < 200 || nRes.statusCode >= 300) break;
        page = jsonDecode(nRes.body) as Map<String, dynamic>;
      }
    } else {
      while (nextUrl != null && nextUrl.isNotEmpty && tracks.length < 500) {
        final full = nextUrl.startsWith('/')
            ? 'https://api.music.apple.com$nextUrl'
            : nextUrl;
        final res = await _client
            .get(
              Uri.parse(full),
              headers: {
                'Authorization': 'Bearer $token',
                'Origin': 'https://music.apple.com',
                'User-Agent': _ua,
              },
            )
            .timeout(const Duration(seconds: 15));
        if (res.statusCode < 200 || res.statusCode >= 300) break;
        final body = jsonDecode(res.body) as Map<String, dynamic>;
        final items = (body['data'] as List<dynamic>?) ?? const [];
        for (final item in items.whereType<Map<String, dynamic>>()) {
          final parsed = _parseAppleTrack(item, defaultCover: coverUrl);
          if (parsed != null) tracks.add(parsed);
        }
        nextUrl = body['next'] as String?;
      }
    }

    if (tracks.isEmpty) {
      throw StateError('No tracks found in this Apple Music collection.');
    }

    return OffbeatPlaylist(
      id: 'am_${isAlbum ? 'al' : 'pl'}_${id.replaceAll('.', '_')}',
      name: title,
      origin: PlaylistOrigin.custom,
      artworkUrl: coverUrl,
      tracks: tracks,
      lastSyncedAt: DateTime.now(),
    );
  }

  static Track? _parseAppleTrack(
    Map<String, dynamic> item, {
    String? defaultCover,
    String? album,
  }) {
    final attrs = item['attributes'] as Map<String, dynamic>?;
    if (attrs == null) return null;
    final title = (attrs['name'] as String? ?? '').trim();
    if (title.isEmpty) return null;
    final artist = (attrs['artistName'] as String? ?? 'Unknown Artist').trim();
    final albumName =
        album ?? (attrs['albumName'] as String? ?? '').trim();
    final durMs = (attrs['durationInMillis'] as num?)?.toInt() ?? 0;
    final artRaw = (attrs['artwork'] as Map<String, dynamic>?)?['url'] as String?;
    final cover =
        artRaw?.replaceAll('{w}', '400').replaceAll('{h}', '400') ??
            defaultCover;
    final id = (item['id'] as String?) ?? '${title.hashCode.abs()}';
    return Track(
      id: 'am_$id',
      title: title,
      artist: artist,
      album: albumName,
      durationSeconds: durMs ~/ 1000,
      artworkUrl: cover,
      sourceType: TrackSourceType.ytStream,
    );
  }

  Future<String?> _getAppleDevToken() async {
    final nowSec = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    if (_cachedAppleDevToken != null && _appleTokenExpirySec - nowSec > 300) {
      return _cachedAppleDevToken;
    }

    try {
      final browseRes = await _client
          .get(
            Uri.parse('https://music.apple.com/browse'),
            headers: const {'User-Agent': _ua, 'Accept': 'text/html'},
          )
          .timeout(const Duration(seconds: 12));
      if (browseRes.statusCode < 200 || browseRes.statusCode >= 300) return null;
      final bundlePath =
          RegExp(r'''/assets/index[^"'\s]*\.js''').firstMatch(browseRes.body)?.group(0);
      if (bundlePath == null) return null;

      final jsRes = await _client
          .get(
            Uri.parse('https://music.apple.com$bundlePath'),
            headers: const {'User-Agent': _ua},
          )
          .timeout(const Duration(seconds: 15));
      if (jsRes.statusCode < 200 || jsRes.statusCode >= 300) return null;

      final jwt = RegExp(
        r'eyJ[A-Za-z0-9_-]{20,}\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+',
      ).firstMatch(jsRes.body)?.group(0);
      if (jwt == null) return null;

      _cachedAppleDevToken = jwt;
      _appleTokenExpirySec = nowSec + 3600;
      return jwt;
    } catch (_) {
      return null;
    }
  }

  Future<OffbeatPlaylist> _importTidal(String input) async {
    final trimmed = input.trim();
    final plMatch = RegExp(
      r'tidal\.com(?:/browse)?/playlist/([a-f0-9-]+)',
      caseSensitive: false,
    ).firstMatch(trimmed);
    final alMatch = RegExp(
      r'tidal\.com(?:/browse)?/album/(\d+)',
      caseSensitive: false,
    ).firstMatch(trimmed);

    final isAlbum = plMatch == null && alMatch != null;
    final id = plMatch?.group(1) ?? alMatch?.group(1);
    if (id == null) {
      throw const FormatException('Invalid Tidal playlist or album URL.');
    }

    final embedUrl = isAlbum
        ? 'https://embed.tidal.com/albums/$id'
        : 'https://embed.tidal.com/playlists/$id';
    final res = await _client
        .get(Uri.parse(embedUrl), headers: const {'User-Agent': _ua})
        .timeout(const Duration(seconds: 15));
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw StateError('Tidal collection not found (HTTP ${res.statusCode}).');
    }

    final html = res.body;
    final ogTitle = RegExp(
      r'<meta\s+property="og:title"\s+content="([^"]+)"',
      caseSensitive: false,
    ).firstMatch(html)?.group(1)?.trim();
    final ogImage = RegExp(
      r'<meta\s+property="og:image"\s+content="([^"]+)"',
      caseSensitive: false,
    ).firstMatch(html)?.group(1)?.trim();

    final tracks = _extractTidalTracksFromHtml(html, defaultCover: ogImage);
    if (tracks.isEmpty) {
      throw StateError('No playable tracks found in this Tidal embed page.');
    }

    return OffbeatPlaylist(
      id: 'td_${isAlbum ? 'al' : 'pl'}_$id',
      name: (ogTitle != null && ogTitle.isNotEmpty) ? ogTitle : 'Tidal Import',
      origin: PlaylistOrigin.custom,
      artworkUrl: ogImage,
      tracks: tracks,
      lastSyncedAt: DateTime.now(),
    );
  }

  static List<Track> _extractTidalTracksFromHtml(
    String html, {
    String? defaultCover,
  }) {
    final tracks = <Track>[];
    final seen = <String>{};

    // Match JSON track payloads inside Tidal embed script tags (`__NEXT_DATA__` or hydrated script JSON).
    final nextMatch = RegExp(
      r'<script[^>]*>(\{.*?"tracks".*?\})</script>',
      dotAll: true,
    ).allMatches(html);

    for (final m in nextMatch) {
      try {
        final raw = m.group(1);
        if (raw == null) continue;
        final decoded = jsonDecode(raw);
        _collectTrackObjectsRecursive(decoded, tracks, seen, defaultCover);
      } catch (_) {}
    }

    if (tracks.isEmpty) {
      // Fallback: extract schema/HTML rows if script JSON failed.
      final titleMatches = RegExp(
        r'"title"\s*:\s*"([^"]{2,120})".{0,260}?"artist(?:s|Name)"\s*:\s*(?:"([^"]{2,80})"|\[\s*\{\s*"name"\s*:\s*"([^"]{2,80})")',
        dotAll: true,
      ).allMatches(html);
      for (final m in titleMatches) {
        final t = (m.group(1) ?? '').trim();
        final a = ((m.group(2) ?? m.group(3)) ?? 'Unknown Artist').trim();
        if (t.isNotEmpty && seen.add('$t|$a')) {
          tracks.add(
            Track(
              id: 'td_${('$t|$a').hashCode.abs()}',
              title: t,
              artist: a,
              artworkUrl: defaultCover,
              sourceType: TrackSourceType.ytStream,
            ),
          );
        }
      }
    }

    return tracks;
  }

  static void _collectTrackObjectsRecursive(
    dynamic node,
    List<Track> out,
    Set<String> seen,
    String? defaultCover,
  ) {
    if (out.length >= 200) return;
    if (node is List) {
      for (final item in node) {
        _collectTrackObjectsRecursive(item, out, seen, defaultCover);
      }
      return;
    }
    if (node is! Map<String, dynamic>) return;

    final title = (node['title'] as String?)?.trim();
    final dur = (node['duration'] as num?)?.toInt() ?? 0;
    final artistObj = node['artist'] as Map<String, dynamic>?;
    final artistsArr = node['artists'] as List<dynamic>?;
    String? artistName = artistObj?['name'] as String?;
    if ((artistName == null || artistName.isEmpty) &&
        artistsArr != null &&
        artistsArr.isNotEmpty) {
      artistName = artistsArr
          .whereType<Map<String, dynamic>>()
          .map((a) => a['name'] as String? ?? '')
          .where((n) => n.trim().isNotEmpty)
          .join(', ');
    }

    if (title != null &&
        title.isNotEmpty &&
        artistName != null &&
        artistName.trim().isNotEmpty &&
        node.containsKey('id')) {
      final tid = node['id'].toString();
      if (seen.add(tid)) {
        out.add(
          Track(
            id: 'td_$tid',
            title: title,
            artist: artistName.trim(),
            durationSeconds: dur,
            artworkUrl: defaultCover,
            sourceType: TrackSourceType.ytStream,
          ),
        );
      }
    }

    for (final v in node.values) {
      if (v is Map || v is List) {
        _collectTrackObjectsRecursive(v, out, seen, defaultCover);
      }
    }
  }

  Future<OffbeatPlaylist> _importAmazonMusic(String input) async {
    var trimmed = input.trim();
    if (RegExp(r'^B0[A-Z0-9]{8}$').hasMatch(trimmed)) {
      trimmed = 'https://music.amazon.com/albums/$trimmed';
    } else if (trimmed.toLowerCase().startsWith('music.amazon.')) {
      trimmed = 'https://$trimmed';
    }

    final uri = Uri.tryParse(trimmed);
    if (uri == null || !uri.host.toLowerCase().contains('music.amazon.')) {
      throw const FormatException('Invalid Amazon Music playlist or album URL.');
    }

    final res = await _client
        .get(uri, headers: const {'User-Agent': _ua})
        .timeout(const Duration(seconds: 15));
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw StateError('Amazon Music page failed (HTTP ${res.statusCode}).');
    }

    final match = RegExp(
      r'<script type="application/ld\+json">(.*?)</script>',
      dotAll: true,
    ).firstMatch(res.body);
    if (match == null) {
      throw StateError(
        'Amazon Music tracks could not be extracted from this page.',
      );
    }

    final root = jsonDecode(match.group(1)!) as Map<String, dynamic>;
    final title = (root['name'] as String?)?.trim().isNotEmpty == true
        ? (root['name'] as String).trim()
        : 'Amazon Music Import';
    String? cover;
    final img = root['image'];
    if (img is String) {
      cover = img;
    } else if (img is List && img.isNotEmpty) {
      cover = img.first?.toString();
    } else if (img is Map<String, dynamic>) {
      cover = img['url'] as String?;
    }

    final albumArtist =
        (root['byArtist'] as Map<String, dynamic>?)?['name'] as String? ?? '';
    final list = (root['trackList'] as List<dynamic>?) ??
        (root['tracks'] as List<dynamic>?) ??
        (root['itemListElement'] as List<dynamic>?) ??
        const [];

    final tracks = <Track>[];
    for (final raw in list.whereType<Map<String, dynamic>>()) {
      final tTitle = (raw['name'] as String? ?? '').trim();
      if (tTitle.isEmpty) continue;
      final tArtist =
          ((raw['byArtist'] as Map<String, dynamic>?)?['name'] as String? ??
                  (raw['artist'] as String?) ??
                  albumArtist)
              .trim();
      tracks.add(
        Track(
          id: 'az_${('$tTitle|$tArtist').hashCode.abs()}',
          title: tTitle,
          artist: tArtist.isNotEmpty ? tArtist : 'Amazon Music',
          artworkUrl: cover,
          sourceType: TrackSourceType.ytStream,
        ),
      );
    }

    if (tracks.isEmpty) {
      throw StateError('No tracks found in this Amazon Music collection.');
    }

    return OffbeatPlaylist(
      id: 'az_${uri.path.hashCode.abs()}',
      name: title,
      origin: PlaylistOrigin.custom,
      artworkUrl: cover,
      tracks: tracks,
      lastSyncedAt: DateTime.now(),
    );
  }
}
