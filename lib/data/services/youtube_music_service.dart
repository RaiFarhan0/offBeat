import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:youtube_explode_dart/youtube_explode_dart.dart';

import '../../domain/models/track.dart';
import 'web_cors_client.dart';

/// Resolved stream URL + metadata ready for playback or offline download.
class ResolvedAudioStream {
  const ResolvedAudioStream({
    required this.videoId,
    required this.streamUrl,
    required this.codecLabel,
    required this.fileExtension,
    required this.bitrateKbps,
    required this.totalBytes,
    required this.streamInfo,
    this.headers = const {},
  });

  final String videoId;
  final String streamUrl;
  final String codecLabel;
  final String fileExtension;
  final int bitrateKbps;
  final int totalBytes;
  final StreamInfo streamInfo;
  final Map<String, String> headers;
}

/// Pure-Dart YouTube Music / YouTube search, matching, and stream extractor.
class YouTubeMusicService {
  factory YouTubeMusicService({YoutubeExplode? yt, http.Client? client}) {
    final ownsInnerClient = yt == null && client == null;
    final rawClient = client ?? createOffbeatHttpClient();
    final httpClient = _YouTubeStreamFixHttpClient(
      rawClient,
      closeInnerOnClose: ownsInnerClient,
    );
    return YouTubeMusicService._(
      yt: yt ?? YoutubeExplode(httpClient: YoutubeHttpClient(httpClient)),
      httpClient: httpClient,
      ownsYt: yt == null,
      ownsWrapperClient: yt != null,
      ownsInnerWhenYtProvided: yt != null && client == null,
      rawInnerClient: rawClient,
    );
  }

  YouTubeMusicService._({
    required this._yt,
    required this._httpClient,
    required this._ownsYt,
    required this._ownsWrapperClient,
    required this._ownsInnerWhenYtProvided,
    required this._rawInnerClient,
  });

  final YoutubeExplode _yt;
  final http.Client _httpClient;
  final bool _ownsYt;
  final bool _ownsWrapperClient;
  final bool _ownsInnerWhenYtProvided;
  final http.Client _rawInnerClient;

  String? _cachedVisitorData;
  DateTime? _visitorDataFetchedAt;
  Future<String?>? _inFlightVisitorData;

  /// Tracks the most recently verified client and temporary cooldowns for failing clients
  /// so playback and downloads stick to healthy extractors and avoid repeated 403 stalls.
  String? _lastWinningClient;
  final Map<String, DateTime> _clientCooldownUntil = {};
  final Map<String, int> _clientFailureStreak = {};
  static const Duration _clientCooldownDuration = Duration(minutes: 3);
  static const int _clientFailureThreshold = 2;

  static const Map<String, String> androidClientHeaders = {
    'User-Agent':
        'com.google.android.youtube/20.10.38 (Linux; U; Android 11) gzip',
  };

  static const Map<String, String> iosClientHeaders = {
    'User-Agent':
        'com.google.ios.youtube/20.10.4 (iPhone16,2; U; CPU iOS 18_3_2 like Mac OS X;)',
  };

  static const Map<String, String> androidVrClientHeaders = {
    'User-Agent':
        'com.google.android.apps.youtube.vr.oculus/1.56.21 (Linux; U; Android 12; Quest 3 Build/SQ3A.220605.009.A1) gzip',
  };

  static const Map<String, String> visionOsClientHeaders = {
    'User-Agent':
        'Mozilla/5.0 (Macintosh; Intel Mac OS X 15_7_3) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/26.0 Safari/605.1.15',
  };

  static YoutubeApiClient buildVisionOsClient([String? visitorData]) {
    final clientCtx = <String, dynamic>{
      'clientName': 'VISIONOS',
      'clientVersion': '1.02',
      'deviceMake': 'Apple',
      'deviceModel': 'RealityDevice17,1',
      'osName': 'visionOS',
      'osVersion': '26.5.23O471',
      'userAgent':
          'Mozilla/5.0 (Macintosh; Intel Mac OS X 15_7_3) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/26.0 Safari/605.1.15',
      'hl': 'en',
      'gl': 'US',
      'timeZone': 'UTC',
      'utcOffsetMinutes': 0,
      if (visitorData != null && visitorData.isNotEmpty)
        'visitorData': visitorData,
    };
    return YoutubeApiClient(
      {
        'context': {'client': clientCtx},
      },
      'https://www.youtube.com/youtubei/v1/player?prettyPrint=false',
      headers: {
        'User-Agent':
            'Mozilla/5.0 (Macintosh; Intel Mac OS X 15_7_3) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/26.0 Safari/605.1.15',
        'X-YouTube-Client-Name': '101',
        'X-YouTube-Client-Version': '1.02',
        if (visitorData != null && visitorData.isNotEmpty)
          'X-Goog-Visitor-Id': visitorData,
      },
    );
  }

  static YoutubeApiClient buildAndroidVrClient([String? visitorData]) {
    return YoutubeApiClient(
      {
        'context': {
          'client': {
            'clientName': 'ANDROID_VR',
            'clientVersion': '1.56.21',
            'deviceModel': 'Quest 3',
            'osVersion': '12',
            'osName': 'Android',
            'androidSdkVersion': '32',
            'hl': 'en',
            'timeZone': 'UTC',
            'utcOffsetMinutes': 0,
            if (visitorData != null && visitorData.isNotEmpty)
              'visitorData': visitorData,
          },
        },
      },
      'https://www.youtube.com/youtubei/v1/player?prettyPrint=false',
      headers: {
        'User-Agent': androidVrClientHeaders['User-Agent']!,
        if (visitorData != null && visitorData.isNotEmpty)
          'X-Goog-Visitor-Id': visitorData,
      },
    );
  }

  static YoutubeApiClient buildAndroidSdklessClient([String? visitorData]) {
    return YoutubeApiClient(
      {
        'context': {
          'client': {
            'clientName': 'ANDROID',
            'clientVersion': '20.10.38',
            'userAgent': androidClientHeaders['User-Agent']!,
            'hl': 'en',
            'timeZone': 'UTC',
            'utcOffsetMinutes': 0,
            'osName': 'Android',
            'osVersion': '11',
            if (visitorData != null && visitorData.isNotEmpty)
              'visitorData': visitorData,
          },
        },
      },
      'https://www.youtube.com/youtubei/v1/player?prettyPrint=false',
      headers: {
        'User-Agent': androidClientHeaders['User-Agent']!,
        if (visitorData != null && visitorData.isNotEmpty)
          'X-Goog-Visitor-Id': visitorData,
      },
    );
  }

  /// Clears cached `visitorData` so the next request obtains a fresh session token.
  void invalidateVisitorData() {
    _cachedVisitorData = null;
    _visitorDataFetchedAt = null;
  }

  void _recordClientSuccess(String label) {
    final baseLabel = label.replaceFirst('_refreshed', '');
    _lastWinningClient = baseLabel;
    _clientFailureStreak.remove(baseLabel);
    _clientCooldownUntil.remove(baseLabel);
  }

  void _recordClientFailure(String label) {
    final baseLabel = label.replaceFirst('_refreshed', '');
    final streak = (_clientFailureStreak[baseLabel] ?? 0) + 1;
    _clientFailureStreak[baseLabel] = streak;
    if (streak >= _clientFailureThreshold) {
      _clientCooldownUntil[baseLabel] =
          DateTime.now().add(_clientCooldownDuration);
    }
  }

  /// Converts raw YouTube / network / player exceptions into clear, user-friendly messages.
  static String formatUserFriendlyError(
    Object error, {
    String fallback = 'Could not play this track right now. Please try again.',
  }) {
    final raw = error
        .toString()
        .replaceFirst('Bad state: ', '')
        .replaceAll(RegExp(r',?\s*uri=https?://\S+'), '')
        .trim();
    final lower = raw.toLowerCase();

    if (lower.contains('offline mode is on')) {
      return raw;
    }
    if (lower.contains('sign in to confirm') ||
        lower.contains('not a bot') ||
        lower.contains('login_required')) {
      return 'YouTube temporarily blocked this stream. Tap Retry or Switch Source.';
    }
    if (lower.contains('videounplayableexception') ||
        lower.contains('is unplayable') ||
        lower.contains('streams are not available') ||
        lower.contains('videounavailableexception') ||
        lower.contains('no playable streams')) {
      return 'This YouTube source is unavailable. Tap Retry or Switch Source.';
    }
    if (lower.contains('timeout') || lower.contains('timed out')) {
      return 'Connection timed out. Check your internet and tap Retry.';
    }
    if (lower.contains('socketexception') ||
        lower.contains('failed host lookup') ||
        lower.contains('network is unreachable') ||
        lower.contains('connection refused') ||
        lower.contains('connection reset')) {
      return 'Network interrupted. Check your connection and tap Retry.';
    }
    if (lower.contains('http 429') || lower.contains('too many requests')) {
      return 'YouTube is rate-limiting requests. Wait a moment and tap Retry.';
    }
    if (lower.contains('http 403') || lower.contains('forbidden')) {
      return 'YouTube rejected this stream link. Tap Retry or Switch Source.';
    }
    if (lower.contains('incomplete download')) {
      return 'Download ended early due to a network drop. Tap Retry.';
    }
    if (raw.isEmpty) return fallback;
    return raw.length > 140 ? '${raw.substring(0, 137)}...' : raw;
  }

  static const YoutubeApiClient visionOsClient = YoutubeApiClient(
    {
      'context': {
        'client': {
          'clientName': 'VISIONOS',
          'clientVersion': '1.02',
          'deviceMake': 'Apple',
          'deviceModel': 'RealityDevice17,1',
          'osName': 'visionOS',
          'osVersion': '26.5.23O471',
          'userAgent':
              'Mozilla/5.0 (Macintosh; Intel Mac OS X 15_7_3) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/26.0 Safari/605.1.15',
          'hl': 'en',
          'gl': 'US',
          'timeZone': 'UTC',
          'utcOffsetMinutes': 0,
        },
      },
    },
    'https://www.youtube.com/youtubei/v1/player?prettyPrint=false',
    headers: {
      'X-YouTube-Client-Name': '101',
      'X-YouTube-Client-Version': '1.02',
    },
  );

  /// Fetches and caches YouTube `visitorData` so `VISIONOS` passes bot/PO-token checks.
  Future<String?> _getVisitorData({bool forceRefresh = false}) async {
    final now = DateTime.now();
    if (!forceRefresh &&
        _cachedVisitorData != null &&
        _visitorDataFetchedAt != null &&
        now.difference(_visitorDataFetchedAt!).inMinutes < 20) {
      return _cachedVisitorData;
    }
    if (!forceRefresh && _inFlightVisitorData != null) {
      return _inFlightVisitorData;
    }

    Future<String?> fetch() async {
      try {
        final res = await _httpClient
            .post(
              Uri.parse(
                'https://www.youtube.com/youtubei/v1/visitor_id?prettyPrint=false',
              ),
              headers: {
                'Content-Type': 'application/json',
                ...visionOsClientHeaders,
              },
              body: jsonEncode({
                'context': const {
                  'client': {
                    'clientName': 'VISIONOS',
                    'clientVersion': '1.02',
                    'hl': 'en',
                    'gl': 'US',
                  },
                },
              }),
            )
            .timeout(const Duration(seconds: 6));
        if (res.statusCode == 200) {
          final decoded = jsonDecode(res.body);
          if (decoded is Map<String, dynamic>) {
            final rc = decoded['responseContext'];
            if (rc is Map<String, dynamic>) {
              final vd = rc['visitorData']?.toString();
              if (vd != null && vd.isNotEmpty) {
                _cachedVisitorData = vd;
                _visitorDataFetchedAt = DateTime.now();
                return vd;
              }
            }
          }
        }
      } catch (_) {}

      // Fallback 2: extract visitorData from sw.js_data (lightweight JSON array).
      try {
        final res = await _httpClient
            .get(
              Uri.parse('https://www.youtube.com/sw.js_data'),
              headers: const {
                'User-Agent':
                    'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36',
                'Accept-Language': 'en-US,en;q=0.9',
              },
            )
            .timeout(const Duration(seconds: 6));
        if (res.statusCode == 200) {
          var body = res.body;
          if (body.startsWith(")]}'")) {
            body = body.substring(4);
          }
          final data = jsonDecode(body);
          if (data is List && data.isNotEmpty) {
            final nested = data[0]?[2]?[0]?[0];
            if (nested is List && nested.length > 13) {
              final vd = nested[13]?.toString();
              if (vd != null && vd.isNotEmpty) {
                _cachedVisitorData = vd;
                _visitorDataFetchedAt = DateTime.now();
                return vd;
              }
            }
          }
        }
      } catch (_) {}

      // Fallback 3: extract visitorData from YouTube home page if visitor_id fails.
      try {
        final res = await _httpClient
            .get(
              Uri.parse('https://www.youtube.com/'),
              headers: const {
                'User-Agent':
                    'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36',
                'Accept-Language': 'en-US,en;q=0.9',
              },
            )
            .timeout(const Duration(seconds: 8));
        if (res.statusCode == 200) {
          final match = RegExp(r'"visitorData"\s*:\s*"([^"]+)"').firstMatch(res.body);
          final raw = match?.group(1);
          if (raw != null && raw.isNotEmpty) {
            final unescaped = raw
                .replaceAll(r'\u003d', '=')
                .replaceAll(r'\u0026', '&')
                .replaceAll(r'\/', '/');
            String decoded = unescaped;
            try {
              decoded = Uri.decodeComponent(unescaped);
            } catch (_) {}
            _cachedVisitorData = decoded;
            _visitorDataFetchedAt = DateTime.now();
            return decoded;
          }
        }
      } catch (_) {}
      return forceRefresh ? null : _cachedVisitorData;
    }

    late final Future<String?> pending;
    pending = fetch().whenComplete(() {
      if (identical(_inFlightVisitorData, pending)) {
        _inFlightVisitorData = null;
      }
    });
    _inFlightVisitorData = pending;
    return pending;
  }

  /// Fetches live autocomplete search suggestions from YouTube Music with Google YT fallback.
  Future<List<String>> fetchSearchSuggestions(
    String query, {
    int limit = 8,
  }) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty ||
        trimmed.startsWith('http://') ||
        trimmed.startsWith('https://')) {
      return const [];
    }

    try {
      final res = await _httpClient
          .post(
            Uri.parse(
              'https://music.youtube.com/youtubei/v1/music/get_search_suggestions?prettyPrint=false',
            ),
            headers: const {'Content-Type': 'application/json'},
            body: jsonEncode({
              'context': const {
                'client': {
                  'clientName': 'WEB_REMIX',
                  'clientVersion': '1.20250312.01.00',
                  'hl': 'en',
                  'gl': 'US',
                },
              },
              'input': trimmed,
            }),
          )
          .timeout(const Duration(seconds: 5));
      if (res.statusCode == 200) {
        final parsed = parseMusicSuggestionsResponse(res.body, limit: limit);
        if (parsed.isNotEmpty) return parsed;
      }
    } catch (_) {}

    try {
      final fallbackUri = Uri.https(
        'suggestqueries.google.com',
        '/complete/search',
        {
          'client': 'firefox',
          'ds': 'yt',
          'q': trimmed,
        },
      );
      final res = await _httpClient
          .get(fallbackUri)
          .timeout(const Duration(seconds: 5));
      if (res.statusCode == 200) {
        return parseGoogleSuggestionsResponse(res.body, limit: limit);
      }
    } catch (_) {}

    return const [];
  }

  /// Parses YouTube Music `get_search_suggestions` JSON into unique query strings.
  @visibleForTesting
  static List<String> parseMusicSuggestionsResponse(
    String body, {
    int limit = 8,
  }) {
    final decoded = jsonDecode(body);
    if (decoded is! Map<String, dynamic>) return const [];
    final contents = decoded['contents'];
    if (contents is! List) return const [];

    final results = <String>[];
    final seen = <String>{};

    void addSuggestion(String raw) {
      final cleaned = raw.trim();
      if (cleaned.isEmpty) return;
      if (seen.add(cleaned.toLowerCase())) {
        results.add(cleaned);
      }
    }

    for (final section in contents.whereType<Map<String, dynamic>>()) {
      final renderer = section['searchSuggestionsSectionRenderer'];
      if (renderer is! Map<String, dynamic>) continue;
      final items = renderer['contents'];
      if (items is! List) continue;

      for (final item in items.whereType<Map<String, dynamic>>()) {
        if (results.length >= limit) break;

        final textRenderer = item['searchSuggestionRenderer'];
        if (textRenderer is Map<String, dynamic>) {
          final runs =
              (textRenderer['suggestion'] as Map<String, dynamic>?)?['runs'];
          if (runs is List) {
            final text = runs
                .whereType<Map<String, dynamic>>()
                .map((r) => r['text']?.toString() ?? '')
                .join();
            addSuggestion(text);
          }
          continue;
        }

        final musicItem = item['musicResponsiveListItemRenderer'];
        if (musicItem is Map<String, dynamic>) {
          final flexCols = musicItem['flexColumns'];
          if (flexCols is List && flexCols.isNotEmpty) {
            final firstCol = flexCols.first;
            if (firstCol is Map<String, dynamic>) {
              final runs = ((firstCol['musicResponsiveListItemFlexColumnRenderer']
                          as Map<String, dynamic>?)?['text']
                      as Map<String, dynamic>?)?['runs'];
              if (runs is List) {
                final title = runs
                    .whereType<Map<String, dynamic>>()
                    .map((r) => r['text']?.toString() ?? '')
                    .join();
                addSuggestion(title);
              }
            }
          }
        }
      }
    }
    return results.take(limit).toList();
  }

  /// Parses Google suggest `client=firefox&ds=yt` JSON array into query strings.
  @visibleForTesting
  static List<String> parseGoogleSuggestionsResponse(
    String body, {
    int limit = 8,
  }) {
    final decoded = jsonDecode(body);
    if (decoded is! List || decoded.length < 2 || decoded[1] is! List) {
      return const [];
    }
    final results = <String>[];
    final seen = <String>{};
    for (final item in decoded[1] as List) {
      final text = item.toString().trim();
      if (text.isEmpty) continue;
      if (seen.add(text.toLowerCase())) {
        results.add(text);
        if (results.length >= limit) break;
      }
    }
    return results;
  }

  /// Searches YouTube for tracks and scores candidates when [expectedTitle] / [expectedArtist] are given.
  /// Retries once on transient failures and falls back to YouTube Music `WEB_REMIX` search when needed.
  Future<List<TrackSourceCandidate>> searchCandidates(
    String query, {
    String? expectedTitle,
    String? expectedArtist,
    int expectedDurationSeconds = 0,
    int limit = 8,
  }) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) return const [];

    List<TrackSourceCandidate> candidates = const [];
    Object? primaryErr;

    for (var attempt = 0; attempt < 2; attempt++) {
      try {
        final searchList = await _yt.search
            .search(trimmed)
            .timeout(const Duration(seconds: 12));
        final parsed = <TrackSourceCandidate>[];
        for (final video in searchList) {
          final durationSec = video.duration?.inSeconds ?? 0;
          if (durationSec > 0 && durationSec < 30) continue;

          final lowerTitle = video.title.toLowerCase();
          final lowerAuthor = video.author.toLowerCase();
          final isTopicOrOfficial = lowerAuthor.endsWith('- topic') ||
              lowerTitle.contains('official audio') ||
              lowerTitle.contains('provided to youtube');

          final score = _scoreCandidate(
            candidateTitle: lowerTitle,
            candidateAuthor: lowerAuthor,
            candidateDuration: durationSec,
            expectedTitle: expectedTitle?.toLowerCase() ?? trimmed.toLowerCase(),
            expectedArtist: expectedArtist?.toLowerCase() ?? '',
            expectedDuration: expectedDurationSeconds,
            isOfficial: isTopicOrOfficial,
          );

          parsed.add(
            TrackSourceCandidate(
              videoId: video.id.value,
              title: video.title,
              channelName: video.author,
              durationSeconds: durationSec,
              thumbnailUrl: video.thumbnails.highResUrl,
              isOfficialAudio: isTopicOrOfficial,
              matchScore: score,
            ),
          );
          if (parsed.length >= math.max(limit * 2, 16)) break;
        }
        candidates = parsed;
        if (candidates.isNotEmpty) break;
      } catch (e) {
        primaryErr = e;
        if (attempt == 0) {
          await Future<void>.delayed(const Duration(milliseconds: 400));
        }
      }
    }

    if (candidates.isEmpty) {
      try {
        candidates = await _searchViaYouTubeMusicApi(
          trimmed,
          expectedTitle: expectedTitle,
          expectedArtist: expectedArtist,
          expectedDurationSeconds: expectedDurationSeconds,
          limit: limit,
        );
      } catch (e) {
        if (primaryErr != null) {
          debugPrint('[OffbeatYT] YT Music fallback search failed: $e');
        }
      }
    }

    if (candidates.isEmpty && primaryErr != null) {
      throw primaryErr;
    }

    final sorted = List<TrackSourceCandidate>.of(candidates)
      ..sort((a, b) => b.matchScore.compareTo(a.matchScore));
    return sorted.take(limit).toList();
  }

  Future<List<TrackSourceCandidate>> _searchViaYouTubeMusicApi(
    String query, {
    String? expectedTitle,
    String? expectedArtist,
    int expectedDurationSeconds = 0,
    int limit = 8,
  }) async {
    final res = await _httpClient
        .post(
          Uri.parse(
            'https://music.youtube.com/youtubei/v1/search?prettyPrint=false',
          ),
          headers: const {
            'Content-Type': 'application/json',
            'Origin': 'https://music.youtube.com',
          },
          body: jsonEncode({
            'context': const {
              'client': {
                'clientName': 'WEB_REMIX',
                'clientVersion': '1.20250312.01.00',
                'hl': 'en',
                'gl': 'US',
              },
            },
            'query': query,
          }),
        )
        .timeout(const Duration(seconds: 12));

    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw StateError('YT Music search failed (HTTP ${res.statusCode})');
    }
    final decoded = jsonDecode(res.body);
    if (decoded is! Map<String, dynamic>) return const [];
    final tracks = parseYouTubeMusicSearchResponse(decoded, limit: limit * 2);
    final candidates = <TrackSourceCandidate>[];
    for (final t in tracks) {
      final vid = t.youtubeVideoId;
      if (vid == null || vid.isEmpty) continue;
      if (t.durationSeconds > 0 && t.durationSeconds < 30) continue;
      final isOfficial = t.artist.toLowerCase().contains('topic') ||
          t.title.toLowerCase().contains('official');
      final score = _scoreCandidate(
        candidateTitle: t.title.toLowerCase(),
        candidateAuthor: t.artist.toLowerCase(),
        candidateDuration: t.durationSeconds,
        expectedTitle: expectedTitle?.toLowerCase() ?? query.toLowerCase(),
        expectedArtist: expectedArtist?.toLowerCase() ?? '',
        expectedDuration: expectedDurationSeconds,
        isOfficial: isOfficial,
      );
      candidates.add(
        TrackSourceCandidate(
          videoId: vid,
          title: t.title,
          channelName: t.artist,
          durationSeconds: t.durationSeconds,
          thumbnailUrl: t.artworkUrl ?? 'https://i.ytimg.com/vi/$vid/hqdefault.jpg',
          isOfficialAudio: isOfficial,
          matchScore: score,
        ),
      );
      if (candidates.length >= math.max(limit * 2, 16)) break;
    }
    return candidates;
  }

  /// Parses YouTube Music `WEB_REMIX` search response into playable [Track] items.
  @visibleForTesting
  static List<Track> parseYouTubeMusicSearchResponse(
    Map<String, dynamic> root, {
    int limit = 12,
  }) {
    final results = <Track>[];
    final seen = <String>{};

    void scan(dynamic node) {
      if (results.length >= limit) return;
      if (node is Map<String, dynamic>) {
        final item = node['musicResponsiveListItemRenderer'];
        if (item is Map<String, dynamic>) {
          final parsed = _parseYouTubeMusicListItem(item);
          if (parsed != null &&
              parsed.youtubeVideoId != null &&
              seen.add(parsed.youtubeVideoId!)) {
            results.add(parsed);
          }
          return;
        }
        for (final value in node.values) {
          if (results.length >= limit) return;
          scan(value);
        }
      } else if (node is List) {
        for (final entry in node) {
          if (results.length >= limit) return;
          scan(entry);
        }
      }
    }

    scan(root['contents']);
    return results;
  }

  /// Searches and returns direct [Track] items for discovery & search screens.
  Future<List<Track>> searchTracks(String query, {int limit = 15}) async {
    final candidates = await searchCandidates(query, limit: limit);
    return candidates.map((c) {
      final cleanedAuthor = c.channelName.replaceAll(' - Topic', '').trim();
      return Track(
        id: 'yt_${c.videoId}',
        title: c.title,
        artist: cleanedAuthor,
        durationSeconds: c.durationSeconds,
        artworkUrl: c.thumbnailUrl,
        youtubeVideoId: c.videoId,
        sourceType: TrackSourceType.ytStream,
        codecLabel: 'AAC',
        bitrateKbps: 128,
      );
    }).toList();
  }

  /// Finds the best matching YouTube video ID for a Spotify-imported [Track].
  Future<Track> resolveBestMatch(Track track) async {
    if (track.youtubeVideoId != null && track.youtubeVideoId!.isNotEmpty) {
      return track;
    }
    final cleanTitle = track.displayTitle.trim().isNotEmpty
        ? track.displayTitle.trim()
        : track.title.trim();
    final queries = <String>[
      '$cleanTitle ${track.artist} audio'.trim(),
      '$cleanTitle ${track.artist}'.trim(),
    ];
    List<TrackSourceCandidate> candidates = const [];
    Object? lastErr;
    for (final query in queries.toSet()) {
      try {
        final found = await searchCandidates(
          query,
          expectedTitle: cleanTitle,
          expectedArtist: track.artist,
          expectedDurationSeconds: track.durationSeconds,
          limit: 8,
        );
        if (found.isNotEmpty) {
          candidates = found;
          break;
        }
      } catch (e) {
        lastErr = e;
      }
    }
    if (candidates.isEmpty) {
      if (lastErr != null) throw lastErr;
      throw StateError('No YouTube Music match found for "${track.title}".');
    }
    final best = candidates.first;
    final existingArt = (track.artworkUrl != null && track.artworkUrl!.isNotEmpty)
        ? track.artworkUrl
        : null;
    return track.copyWith(
      youtubeVideoId: best.videoId,
      artworkUrl: existingArt ?? best.thumbnailUrl,
      durationSeconds:
          track.durationSeconds > 0 ? track.durationSeconds : best.durationSeconds,
    );
  }

  /// Extracts a playable audio stream URL, prioritizing adaptive `audioOnly` streams (Opus 251 / M4A 140)
  /// across multiple YouTube clients and only falling back to `muxed` when no `audioOnly` streams are available.
  Future<ResolvedAudioStream> getAudioStream(
    String videoId, {
    AudioQualityTier qualityTier = AudioQualityTier.medium,
  }) async {
    final candidates = await getAudioStreamCandidates(
      videoId,
      qualityTier: qualityTier,
    );
    return candidates.first;
  }

  /// Returns ordered stream candidates across YouTube API clients so downloads and playback
  /// can automatically fall back if one client lacks Opus 251, returns `LOGIN_REQUIRED`, or hits HTTP 403.
  Future<List<ResolvedAudioStream>> getAudioStreamCandidates(
    String videoId, {
    AudioQualityTier qualityTier = AudioQualityTier.medium,
  }) async {
    var visitorData = await _getVisitorData();
    var refreshedVisitorData = false;
    final now = DateTime.now();

    final baseOrder = <String>['visionOs', 'androidVr', 'androidSdkless', 'ios'];
    final orderedLabels = <String>[
      if (_lastWinningClient != null && baseOrder.contains(_lastWinningClient))
        _lastWinningClient!,
      ...baseOrder.where((l) => l != _lastWinningClient),
    ];
    // Move temporarily cooled-down clients to the end while keeping them as last resort.
    final healthyLabels = orderedLabels.where((l) {
      final until = _clientCooldownUntil[l];
      return until == null || now.isAfter(until);
    }).toList();
    final cooledLabels = orderedLabels.where((l) {
      final until = _clientCooldownUntil[l];
      return until != null && !now.isAfter(until);
    }).toList();
    final finalOrder = [...healthyLabels, ...cooledLabels];

    ({
      String label,
      List<YoutubeApiClient> clients,
      bool requireWatchPage,
      Map<String, String> headers,
    }) buildAttempt(String label, String? vd) {
      switch (label) {
        case 'visionOs':
          return (
            label: 'visionOs',
            clients: [buildVisionOsClient(vd)],
            requireWatchPage: false,
            headers: visionOsClientHeaders,
          );
        case 'androidVr':
          return (
            label: 'androidVr',
            clients: [buildAndroidVrClient(vd)],
            requireWatchPage: false,
            headers: androidVrClientHeaders,
          );
        case 'androidSdkless':
          return (
            label: 'androidSdkless',
            clients: [buildAndroidSdklessClient(vd)],
            requireWatchPage: false,
            headers: androidClientHeaders,
          );
        default:
          return (
            label: 'ios',
            clients: [YoutubeApiClient.ios],
            requireWatchPage: false,
            headers: iosClientHeaders,
          );
      }
    }

    final verifiedOpus = <ResolvedAudioStream>[];
    final verifiedAudio = <ResolvedAudioStream>[];
    final unverifiedAudio = <ResolvedAudioStream>[];
    final blockedAudio = <ResolvedAudioStream>[];
    final muxedCandidates = <ResolvedAudioStream>[];
    Object? lastError;

    Future<({bool stopEarly, bool allForbidden})> evaluateClient(
      String label,
      List<YoutubeApiClient>? clients,
      bool requireWatchPage,
      Map<String, String> headers,
    ) async {
      final candidateManifest = await _yt.videos.streamsClient
          .getManifest(
            videoId,
            ytClients: clients,
            requireWatchPage: requireWatchPage,
          )
          .timeout(const Duration(seconds: 12));
      if (candidateManifest.audioOnly.isEmpty &&
          candidateManifest.muxed.isEmpty) {
        return (stopEarly: false, allForbidden: false);
      }

      if (candidateManifest.audioOnly.isNotEmpty) {
        final primary = selectStreamFromManifest(
          videoId,
          candidateManifest,
          qualityTier: qualityTier,
          headers: headers,
        );
        final candidatesToProbe = <ResolvedAudioStream>[primary];

        // Keep an alternate-codec fallback (OPUS <-> AAC) from the same manifest
        // so players/devices that reject or 403 one codec switch immediately.
        final altTier = primary.codecLabel == 'OPUS'
            ? AudioQualityTier.medium
            : AudioQualityTier.high;
        final altFallback = selectStreamFromManifest(
          videoId,
          candidateManifest,
          qualityTier: altTier,
          headers: headers,
        );
        if (altFallback.streamUrl != primary.streamUrl) {
          candidatesToProbe.add(altFallback);
        }

        var foundVerifiedOpus = false;
        var foundVerifiedAac = false;
        var forbiddenCount = 0;
        for (final resolved in candidatesToProbe) {
          final probeStatus = await _probeFullStreamAccess(resolved);
          debugPrint(
            '[OffbeatYT] $videoId client=$label codec=${resolved.codecLabel} '
            'bytes=${resolved.totalBytes} probe=$probeStatus',
          );
          if (probeStatus == _StreamProbeResult.forbidden) {
            forbiddenCount++;
            blockedAudio.add(resolved);
            continue;
          }
          if (probeStatus == _StreamProbeResult.verified) {
            if (resolved.codecLabel == 'OPUS') {
              verifiedOpus.add(resolved);
              foundVerifiedOpus = true;
            } else {
              verifiedAudio.add(resolved);
              foundVerifiedAac = true;
            }
          } else {
            unverifiedAudio.add(resolved);
          }
        }
        final hasVerified = foundVerifiedOpus || foundVerifiedAac;
        if (hasVerified) {
          _recordClientSuccess(label);
        } else if (forbiddenCount == candidatesToProbe.length) {
          _recordClientFailure(label);
        }
        if (foundVerifiedOpus ||
            (qualityTier != AudioQualityTier.high && foundVerifiedAac)) {
          return (stopEarly: true, allForbidden: false);
        }
        return (
          stopEarly: false,
          allForbidden: forbiddenCount == candidatesToProbe.length,
        );
      }

      final muxed = selectStreamFromManifest(
        videoId,
        candidateManifest,
        qualityTier: qualityTier,
        headers: headers,
      );
      muxedCandidates.add(muxed);
      return (stopEarly: false, allForbidden: false);
    }

    for (final label in finalOrder) {
      final attempt = buildAttempt(label, visitorData);
      try {
        final result = await evaluateClient(
          attempt.label,
          attempt.clients,
          attempt.requireWatchPage,
          attempt.headers,
        );
        if (result.stopEarly) break;
        // If visionOs returned only 403-blocked streams, refresh visitorData once and retry.
        if (result.allForbidden &&
            attempt.label == 'visionOs' &&
            !refreshedVisitorData) {
          refreshedVisitorData = true;
          final freshVd = await _getVisitorData(forceRefresh: true);
          if (freshVd != null && freshVd.isNotEmpty && freshVd != visitorData) {
            visitorData = freshVd;
            try {
              final retryResult = await evaluateClient(
                'visionOs_refreshed',
                [buildVisionOsClient(freshVd)],
                false,
                visionOsClientHeaders,
              );
              if (retryResult.stopEarly) break;
            } catch (retryErr) {
              debugPrint(
                '[OffbeatYT] $videoId client=visionOs_refreshed error=$retryErr',
              );
              lastError = retryErr;
            }
          }
        }
      } catch (e) {
        debugPrint('[OffbeatYT] $videoId client=${attempt.label} error=$e');
        lastError = e;
        _recordClientFailure(attempt.label);

        final errLower = e.toString().toLowerCase();
        final looksBotOrUnplayable = errLower.contains('unplayable') ||
            errLower.contains('login_required') ||
            errLower.contains('not a bot') ||
            errLower.contains('403');
        if (looksBotOrUnplayable && !refreshedVisitorData) {
          refreshedVisitorData = true;
          final freshVd = await _getVisitorData(forceRefresh: true);
          if (freshVd != null && freshVd.isNotEmpty && freshVd != visitorData) {
            visitorData = freshVd;
            try {
              final refreshedAttempt = buildAttempt(attempt.label, freshVd);
              final retryResult = await evaluateClient(
                '${attempt.label}_refreshed',
                refreshedAttempt.clients,
                refreshedAttempt.requireWatchPage,
                refreshedAttempt.headers,
              );
              if (retryResult.stopEarly) break;
            } catch (retryErr) {
              debugPrint(
                '[OffbeatYT] $videoId client=${attempt.label}_refreshed error=$retryErr',
              );
              lastError = retryErr;
            }
          }
        }
      }
    }

    final combined = qualityTier == AudioQualityTier.high
        ? <ResolvedAudioStream>[
            ...verifiedOpus,
            ...verifiedAudio,
            ...unverifiedAudio,
            ...muxedCandidates,
            ...blockedAudio,
          ]
        : <ResolvedAudioStream>[
            ...verifiedAudio,
            ...verifiedOpus,
            ...unverifiedAudio,
            ...muxedCandidates,
            ...blockedAudio,
          ];
    if (combined.isEmpty) {
      // Clear visitorData so the next song starts with a fresh session token.
      invalidateVisitorData();
      throw lastError ??
          StateError('No playable streams available for video $videoId');
    }
    return combined;
  }

  /// Probes past the 1 MB PO-token cutoff (`1,200,000` bytes) with a 1-byte Range request
  /// so clients that get HTTP 403 mid-stream are skipped immediately before ExoPlayer fails.
  Future<_StreamProbeResult> _probeFullStreamAccess(
    ResolvedAudioStream stream,
  ) async {
    try {
      final probeOffset = stream.totalBytes > 1250000 ? 1200000 : 0;
      final uri = Uri.parse(stream.streamUrl);
      final req = http.Request('GET', uri);
      req.headers.addAll(stream.headers);
      req.headers['Range'] = 'bytes=$probeOffset-$probeOffset';
      final res = await _httpClient.send(req).timeout(const Duration(seconds: 6));
      final contentType = (res.headers['content-type'] ?? '').toLowerCase();
      final sub = res.stream.listen((_) {}, onError: (_) {}, cancelOnError: true);
      await sub.cancel();
      if ((res.statusCode == 206 || res.statusCode == 200) &&
          !contentType.startsWith('text/html')) {
        return _StreamProbeResult.verified;
      }
      if (res.statusCode == 403 ||
          res.statusCode == 404 ||
          res.statusCode == 410 ||
          contentType.startsWith('text/html')) {
        return _StreamProbeResult.forbidden;
      }
      return _StreamProbeResult.unknown;
    } catch (_) {
      return _StreamProbeResult.unknown;
    }
  }

  /// Selects the best stream from [manifest] for [qualityTier], prioritizing adaptive `audioOnly`
  /// streams (Opus 251 / M4A 140) and using `muxed` only when `audioOnly` is empty.
  @visibleForTesting
  ResolvedAudioStream selectStreamFromManifest(
    String videoId,
    StreamManifest manifest, {
    AudioQualityTier qualityTier = AudioQualityTier.medium,
    Map<String, String> headers = const {},
  }) {
    if (manifest.audioOnly.isNotEmpty) {
      final audioStreams = manifest.audioOnly.toList()
        ..sort(
          (a, b) => b.bitrate.bitsPerSecond.compareTo(a.bitrate.bitsPerSecond),
        );

      final selected = _selectAudioStreamForTier(audioStreams, qualityTier);
      final isOpus = _isOpusStream(selected);
      final kbps = selected.bitrate.kiloBitsPerSecond.round().clamp(1, 9999);

      return ResolvedAudioStream(
        videoId: videoId,
        streamUrl: selected.url.toString(),
        codecLabel: isOpus ? 'OPUS' : 'AAC',
        fileExtension: isOpus ? 'webm' : 'm4a',
        bitrateKbps: kbps,
        totalBytes: selected.size.totalBytes,
        streamInfo: selected,
        headers: headers,
      );
    }

    // Last-resort fallback only when audioOnly is completely empty.
    if (manifest.muxed.isNotEmpty) {
      final muxed = manifest.muxed.toList()
        ..sort(
          (a, b) => b.bitrate.bitsPerSecond.compareTo(a.bitrate.bitsPerSecond),
        );
      final selected = muxed.first;
      final kbps = selected.bitrate.kiloBitsPerSecond.round();
      return ResolvedAudioStream(
        videoId: videoId,
        streamUrl: selected.url.toString(),
        codecLabel: 'AAC',
        fileExtension: 'mp4',
        bitrateKbps: kbps > 0 ? kbps : 128,
        totalBytes: selected.size.totalBytes,
        streamInfo: selected,
        headers: headers,
      );
    }

    throw StateError('No playable audio streams available for video $videoId');
  }

  static bool _isOpusStream(AudioOnlyStreamInfo s) =>
      s.tag == 251 ||
      s.tag == 250 ||
      s.tag == 249 ||
      s.audioCodec.toLowerCase().contains('opus') ||
      s.codec.subtype.toLowerCase() == 'opus';

  static bool _isAacStream(AudioOnlyStreamInfo s) =>
      s.tag == 140 ||
      s.tag == 139 ||
      s.audioCodec.toLowerCase().contains('mp4a') ||
      s.codec.subtype.toLowerCase() == 'mp4';

  /// Expects [descendingStreams] sorted by `bitrate.bitsPerSecond` descending.
  static AudioOnlyStreamInfo _selectAudioStreamForTier(
    List<AudioOnlyStreamInfo> descendingStreams,
    AudioQualityTier qualityTier,
  ) {
    AudioOnlyStreamInfo? firstWhereOrNull(
      Iterable<AudioOnlyStreamInfo> list,
      bool Function(AudioOnlyStreamInfo) test,
    ) {
      for (final item in list) {
        if (test(item)) return item;
      }
      return null;
    }

    switch (qualityTier) {
      case AudioQualityTier.high:
        return firstWhereOrNull(descendingStreams, (s) => s.tag == 251) ??
            firstWhereOrNull(descendingStreams, _isOpusStream) ??
            firstWhereOrNull(descendingStreams, (s) => s.tag == 140) ??
            firstWhereOrNull(descendingStreams, _isAacStream) ??
            descendingStreams.first;
      case AudioQualityTier.medium:
        final opusStreams =
            descendingStreams.where(_isOpusStream).toList(growable: false);
        return firstWhereOrNull(descendingStreams, (s) => s.tag == 140) ??
            firstWhereOrNull(descendingStreams, (s) => s.tag == 250) ??
            (opusStreams.isNotEmpty
                ? opusStreams[opusStreams.length ~/ 2]
                : descendingStreams[descendingStreams.length ~/ 2]);
      case AudioQualityTier.low:
        final ascending = descendingStreams.reversed;
        return firstWhereOrNull(ascending, (s) => s.tag == 249) ??
            firstWhereOrNull(ascending, (s) => s.tag == 250) ??
            firstWhereOrNull(ascending, _isOpusStream) ??
            descendingStreams.last;
    }
  }

  /// Streams raw bytes in resilient Range chunks with retry, backoff, and integrity checks
  /// to prevent socket drops, silent corruption, and transient YouTube 403/429 failures.
  Stream<List<int>> openDirectByteStream(ResolvedAudioStream stream) async* {
    const chunkSize = 2 * 1024 * 1024;
    const smallChunkSize = 1024 * 1024;
    final uri = Uri.parse(stream.streamUrl);
    final clientParam = (uri.queryParameters['c'] ?? '').toUpperCase();
    final preferRangeHeader = clientParam == 'ANDROID' ||
        clientParam == 'ANDROID_VR' ||
        clientParam == 'ANDROID_MUSIC' ||
        clientParam == 'IOS';

    if (stream.totalBytes <= 0) {
      Object? lastErr;
      for (var attempt = 0; attempt < 2; attempt++) {
        var yieldedAny = false;
        try {
          final req = http.Request('GET', uri)..headers.addAll(stream.headers);
          final response =
              await _httpClient.send(req).timeout(const Duration(seconds: 30));
          if (response.statusCode != 200 && response.statusCode != 206) {
            final sub = response.stream
                .listen((_) {}, onError: (_) {}, cancelOnError: true);
            await sub.cancel();
            throw StateError('Download failed (HTTP ${response.statusCode})');
          }
          await for (final chunk
              in response.stream.timeout(const Duration(seconds: 25))) {
            yieldedAny = true;
            yield chunk;
          }
          return;
        } catch (e) {
          lastErr = e;
          // Do not restart from byte 0 if partial bytes were already emitted to caller.
          if (yieldedAny) break;
          if (attempt == 0) {
            await Future<void>.delayed(const Duration(milliseconds: 600));
          }
        }
      }
      throw lastErr ?? StateError('Download failed.');
    }

    var offset = 0;
    var activeChunkSize = chunkSize;
    while (offset < stream.totalBytes) {
      final end = (offset + activeChunkSize - 1) < stream.totalBytes
          ? (offset + activeChunkSize - 1)
          : (stream.totalBytes - 1);
      final expectedLen = end - offset + 1;

      List<int>? chunkBytes;
      Object? lastErr;
      var terminalStatus = false;
      for (var attempt = 0; attempt < 3; attempt++) {
        try {
          // Alternate between HTTP `Range` header and query `range=` on retry if blocked.
          final useRangeHeader =
              attempt == 0 ? preferRangeHeader : !preferRangeHeader;
          final Uri requestUri;
          final Map<String, String> requestHeaders;
          if (useRangeHeader) {
            requestUri = uri;
            requestHeaders = {
              ...stream.headers,
              'Range': 'bytes=$offset-$end',
            };
          } else {
            requestUri = uri.replace(
              queryParameters: {
                ...uri.queryParameters,
                'range': '$offset-$end',
              },
            );
            requestHeaders = stream.headers;
          }

          final req = http.Request('GET', requestUri)
            ..headers.addAll(requestHeaders);
          final res =
              await _httpClient.send(req).timeout(const Duration(seconds: 25));
          if (res.statusCode == 206) {
            final cr = res.headers['content-range'];
            if (cr != null && cr.isNotEmpty) {
              final m = RegExp(r'bytes\s+(\d+)-(\d+)/(\d+|\*)',
                      caseSensitive: false)
                  .firstMatch(cr);
              if (m != null) {
                final crStart = int.tryParse(m.group(1)!) ?? -1;
                if (crStart != offset) {
                  final sub = res.stream
                      .listen((_) {}, onError: (_) {}, cancelOnError: true);
                  await sub.cancel();
                  lastErr = StateError(
                    'Mismatched Content-Range start ($crStart != $offset).',
                  );
                  continue;
                }
              }
            }
            final buf = <int>[];
            await for (final c
                in res.stream.timeout(const Duration(seconds: 25))) {
              buf.addAll(c);
              if (buf.length > expectedLen && offset + buf.length > stream.totalBytes) {
                throw StateError('Chunk exceeded expected total stream length.');
              }
            }
            if (buf.isNotEmpty) {
              chunkBytes = buf;
              break;
            }
            lastErr = StateError('Empty audio chunk received.');
          } else if (res.statusCode == 200 && offset == 0) {
            // Stream directly instead of buffering full 200 OK body in RAM.
            var fallbackReceived = 0;
            await for (final chunk
                in res.stream.timeout(const Duration(seconds: 25))) {
              if (fallbackReceived + chunk.length > stream.totalBytes) {
                throw StateError(
                  'Response exceeded expected size (${fallbackReceived + chunk.length} / ${stream.totalBytes} bytes).',
                );
              }
              fallbackReceived += chunk.length;
              yield chunk;
            }
            if (fallbackReceived == stream.totalBytes) {
              return;
            }
            if (fallbackReceived > 0) {
              offset = fallbackReceived;
              chunkBytes = const [];
              break;
            }
            lastErr = StateError('Empty audio response received.');
          } else if (res.statusCode == 200 && offset > 0) {
            final sub = res.stream
                .listen((_) {}, onError: (_) {}, cancelOnError: true);
            await sub.cancel();
            // Proxy/CDN ignored Range and returned the full file from byte 0; never corrupt the output.
            lastErr = StateError('Server ignored byte range at offset $offset.');
          } else if (res.statusCode == 416) {
            final sub = res.stream
                .listen((_) {}, onError: (_) {}, cancelOnError: true);
            await sub.cancel();
            lastErr = StateError('Download range error (HTTP 416)');
            terminalStatus = true;
            break;
          } else {
            final sub = res.stream
                .listen((_) {}, onError: (_) {}, cancelOnError: true);
            await sub.cancel();
            lastErr = StateError('Download failed (HTTP ${res.statusCode})');
            if (res.statusCode == 404 || res.statusCode == 410) {
              terminalStatus = true;
              break;
            }
          }
          if (attempt < 2) {
            await Future<void>.delayed(
              Duration(milliseconds: 500 * (attempt + 1)),
            );
          }
        } catch (e) {
          lastErr = e;
          // Drop down to 1MB chunks on timeout or transport reset for shaky connections.
          activeChunkSize = smallChunkSize;
          if (attempt < 2) {
            await Future<void>.delayed(
              Duration(milliseconds: 500 * (attempt + 1)),
            );
          }
        }
      }

      if (chunkBytes != null && chunkBytes.isEmpty) {
        continue;
      }

      if (chunkBytes == null || chunkBytes.isEmpty) {
        if (offset == 0 && !terminalStatus) {
          final req = http.Request('GET', uri)..headers.addAll(stream.headers);
          final response =
              await _httpClient.send(req).timeout(const Duration(seconds: 30));
          if (response.statusCode == 200 || response.statusCode == 206) {
            var fallbackReceived = 0;
            await for (final chunk
                in response.stream.timeout(const Duration(seconds: 25))) {
              if (fallbackReceived + chunk.length > stream.totalBytes) {
                throw StateError(
                  'Response exceeded expected size (${fallbackReceived + chunk.length} / ${stream.totalBytes} bytes).',
                );
              }
              fallbackReceived += chunk.length;
              yield chunk;
            }
            if (fallbackReceived < stream.totalBytes) {
              throw StateError(
                'Incomplete download ($fallbackReceived / ${stream.totalBytes} bytes).',
              );
            }
            return;
          }
          final sub = response.stream
              .listen((_) {}, onError: (_) {}, cancelOnError: true);
          await sub.cancel();
          lastErr = StateError('Download failed (HTTP ${response.statusCode})');
        }
        throw lastErr ?? StateError('Connection interrupted while downloading.');
      }

      yield chunkBytes;
      offset += chunkBytes.length;
    }
  }

  /// Fetches related "Up Next / Auto-Radio" tracks for infinite queue.
  Future<List<Track>> fetchRelatedTracks(String videoId, {int limit = 8}) async {
    final video = await _yt.videos.get(videoId).timeout(const Duration(seconds: 12));
    final related =
        await _yt.videos.getRelatedVideos(video).timeout(const Duration(seconds: 12));
    if (related == null) return const [];

    return related
        .where((v) => (v.duration?.inSeconds ?? 0) >= 60 && (v.duration?.inSeconds ?? 0) <= 600)
        .take(limit)
        .map((v) {
      return Track(
        id: 'yt_${v.id.value}',
        title: v.title,
        artist: v.author.replaceAll(' - Topic', '').trim(),
        durationSeconds: v.duration?.inSeconds ?? 0,
        artworkUrl: v.thumbnails.highResUrl,
        youtubeVideoId: v.id.value,
        sourceType: TrackSourceType.ytStream,
        codecLabel: 'AAC',
        bitrateKbps: 128,
      );
    }).toList();
  }

  /// Extracts a YouTube / YT Music playlist ID from a URL (e.g. `?list=PL...`).
  static String? extractPlaylistId(String input) {
    final trimmed = input.trim();
    if (trimmed.isEmpty) return null;
    final lower = trimmed.toLowerCase();
    final isYtUrl = lower.contains('youtube.com') || lower.contains('youtu.be');
    final rawIdRegex =
        RegExp(r'^(?:VL)?((?:PL|OLAK|RD|UU|FL)[A-Za-z0-9_-]{8,})$');

    final uriCheck = Uri.tryParse(
      isYtUrl && !lower.startsWith('http://') && !lower.startsWith('https://')
          ? 'https://$trimmed'
          : trimmed,
    );
    final host = uriCheck?.host.toLowerCase() ?? '';
    final validYtHost = host == 'youtube.com' ||
        host.endsWith('.youtube.com') ||
        host == 'youtu.be';
    if (!validYtHost && !rawIdRegex.hasMatch(trimmed)) {
      return null;
    }

    final normalizedUrl =
        isYtUrl && !lower.startsWith('http://') && !lower.startsWith('https://')
            ? 'https://$trimmed'
            : trimmed;
    final uri = Uri.tryParse(normalizedUrl);
    final listParam = uri?.queryParameters['list']?.trim();
    if (listParam != null && listParam.isNotEmpty) {
      return listParam.startsWith('VL') && listParam.length > 4
          ? listParam.substring(2)
          : listParam;
    }

    if (uri != null && uri.pathSegments.length >= 2) {
      final browseIdx = uri.pathSegments.indexOf('browse');
      if (browseIdx >= 0 && browseIdx + 1 < uri.pathSegments.length) {
        final seg = uri.pathSegments[browseIdx + 1].trim();
        final match = rawIdRegex.firstMatch(seg);
        if (match != null) return match.group(1);
      }
    }

    final rawMatch = rawIdRegex.firstMatch(trimmed);
    if (rawMatch != null) {
      return rawMatch.group(1);
    }
    return null;
  }

  /// Imports tracks from a public YouTube or YouTube Music playlist URL/ID.
  ///
  /// Uses YouTube Music's `WEB_REMIX` `browse` endpoint first (for clean song
  /// titles, artists, and `RDCLAK` / `PL` / `OLAK` playlists), falls back to
  /// `www.youtube.com/playlist` (`lockupViewModel` & `playlistVideoRenderer`),
  /// and finally `youtube_explode_dart`. Throws if no tracks can be loaded.
  Future<({String title, String? artworkUrl, List<Track> tracks})>
      importYouTubePlaylist(String urlOrId, {int limit = 200}) async {
    final pid = extractPlaylistId(urlOrId) ?? urlOrId.trim();
    if (pid.isEmpty) {
      throw const FormatException('Invalid YouTube or YouTube Music playlist URL.');
    }

    String title = 'YouTube Music Playlist';
    String? artworkUrl;
    var tracks = <Track>[];

    try {
      final ytm = await _importViaYouTubeMusicBrowse(pid, limit: limit);
      if (ytm.title.isNotEmpty) title = ytm.title;
      artworkUrl = ytm.artworkUrl;
      tracks = ytm.tracks;
    } catch (_) {}

    if (tracks.isEmpty) {
      try {
        final web = await _importViaYouTubeWebPlaylist(pid, limit: limit);
        if (web.title != null && web.title!.isNotEmpty) title = web.title!;
        artworkUrl ??= web.artworkUrl;
        tracks = web.tracks;
      } catch (_) {}
    }

    if (tracks.isEmpty) {
      try {
        final playlist =
            await _yt.playlists.get(pid).timeout(const Duration(seconds: 15));
        if (playlist.title.trim().isNotEmpty) {
          title = playlist.title.trim();
        }
        await for (final v in _yt.playlists
            .getVideos(playlist.id)
            .take(limit)
            .timeout(const Duration(seconds: 25))) {
          tracks.add(
            Track(
              id: 'yt_${v.id.value}',
              title: v.title,
              artist: v.author.replaceAll(' - Topic', '').trim(),
              durationSeconds: v.duration?.inSeconds ?? 0,
              artworkUrl: v.thumbnails.highResUrl,
              youtubeVideoId: v.id.value,
              sourceType: TrackSourceType.ytStream,
              codecLabel: 'AAC',
              bitrateKbps: 128,
            ),
          );
        }
      } catch (_) {}
    }

    if (tracks.isEmpty) {
      throw StateError(
        'No tracks found in this YouTube / YouTube Music playlist. It may be private, empty, or unavailable.',
      );
    }

    return (
      title: title,
      artworkUrl: artworkUrl ?? tracks.first.artworkUrl,
      tracks: tracks,
    );
  }

  Future<({String title, String? artworkUrl, List<Track> tracks})>
      _importViaYouTubeMusicBrowse(String pid, {required int limit}) async {
    final browseId = pid.startsWith('VL') ? pid : 'VL$pid';
    final uri = Uri.parse(
      'https://music.youtube.com/youtubei/v1/browse?prettyPrint=false',
    );
    const clientCtx = {
      'client': {
        'clientName': 'WEB_REMIX',
        'clientVersion': '1.20250312.01.00',
        'hl': 'en',
        'gl': 'US',
      },
    };

    final res = await _httpClient
        .post(
          uri,
          headers: const {
            'Content-Type': 'application/json',
            'Origin': 'https://music.youtube.com',
          },
          body: jsonEncode({'context': clientCtx, 'browseId': browseId}),
        )
        .timeout(const Duration(seconds: 15));

    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw StateError('YouTube Music browse failed (HTTP ${res.statusCode}).');
    }

    final root = jsonDecode(res.body);
    if (root is! Map<String, dynamic>) {
      throw const FormatException('Invalid YouTube Music browse payload.');
    }

    var page = parseYouTubeMusicBrowsePage(root);
    final tracks = <Track>[...page.tracks];
    final seenIds = tracks.map((t) => t.youtubeVideoId ?? t.id).toSet();
    var continuation = page.continuationToken;
    var pageCount = 0;

    while (continuation != null &&
        continuation.isNotEmpty &&
        tracks.length < limit &&
        pageCount < 10) {
      pageCount++;
      final cRes = await _httpClient
          .post(
            uri,
            headers: const {
              'Content-Type': 'application/json',
              'Origin': 'https://music.youtube.com',
            },
            body: jsonEncode({'context': clientCtx, 'continuation': continuation}),
          )
          .timeout(const Duration(seconds: 15));
      if (cRes.statusCode < 200 || cRes.statusCode >= 300) break;
      final cRoot = jsonDecode(cRes.body);
      if (cRoot is! Map<String, dynamic>) break;

      final next = parseYouTubeMusicBrowsePage(cRoot);
      var added = 0;
      for (final t in next.tracks) {
        if (tracks.length >= limit) break;
        final key = t.youtubeVideoId ?? t.id;
        if (seenIds.add(key)) {
          tracks.add(t);
          added++;
        }
      }
      if (added == 0 || next.continuationToken == continuation) break;
      continuation = next.continuationToken;
    }

    return (
      title: page.title,
      artworkUrl: page.artworkUrl,
      tracks: tracks.take(limit).toList(),
    );
  }

  Future<({String? title, String? artworkUrl, List<Track> tracks})>
      _importViaYouTubeWebPlaylist(String pid, {required int limit}) async {
    final cleanId = pid.startsWith('VL') ? pid.substring(2) : pid;
    final pageUrl =
        Uri.parse('https://www.youtube.com/playlist?list=$cleanId&hl=en&persist_hl=1');
    final res = await _httpClient
        .get(
          pageUrl,
          headers: const {
            'User-Agent':
                'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36',
            'Cookie': 'CONSENT=YES+cb',
            'Accept-Language': 'en-US,en;q=0.9',
          },
        )
        .timeout(const Duration(seconds: 15));

    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw StateError('YouTube playlist page failed (HTTP ${res.statusCode}).');
    }

    final initialData = extractYtInitialDataJson(res.body);
    if (initialData == null) {
      throw const FormatException('Could not extract ytInitialData.');
    }

    final first = parseYouTubeWebPlaylistPayload(initialData);
    final tracks = <Track>[...first.tracks];
    final seenIds = tracks.map((t) => t.youtubeVideoId ?? t.id).toSet();
    var continuation = first.continuationToken;
    var pageCount = 0;

    final browseUri = Uri.parse(
      'https://www.youtube.com/youtubei/v1/browse?prettyPrint=false',
    );
    while (continuation != null &&
        continuation.isNotEmpty &&
        tracks.length < limit &&
        pageCount < 10) {
      pageCount++;
      final cRes = await _httpClient
          .post(
            browseUri,
            headers: const {'Content-Type': 'application/json'},
            body: jsonEncode({
              'context': const {
                'client': {
                  'clientName': 'WEB',
                  'clientVersion': '2.20250312.01.00',
                  'hl': 'en',
                  'gl': 'US',
                },
              },
              'continuation': continuation,
            }),
          )
          .timeout(const Duration(seconds: 15));
      if (cRes.statusCode < 200 || cRes.statusCode >= 300) break;
      final cRoot = jsonDecode(cRes.body);
      if (cRoot is! Map<String, dynamic>) break;

      final next = parseYouTubeWebPlaylistPayload(cRoot);
      var added = 0;
      for (final t in next.tracks) {
        if (tracks.length >= limit) break;
        final key = t.youtubeVideoId ?? t.id;
        if (seenIds.add(key)) {
          tracks.add(t);
          added++;
        }
      }
      if (added == 0 || next.continuationToken == continuation) break;
      continuation = next.continuationToken;
    }

    return (
      title: first.title,
      artworkUrl: first.artworkUrl ??
          (tracks.isNotEmpty ? tracks.first.artworkUrl : null),
      tracks: tracks.take(limit).toList(),
    );
  }

  /// Parses a YouTube Music `WEB_REMIX` `browse` playlist/continuation payload.
  @visibleForTesting
  static ({
    String title,
    String? artworkUrl,
    List<Track> tracks,
    String? continuationToken,
  }) parseYouTubeMusicBrowsePage(Map<String, dynamic> root) {
    final contents = root['contents'] as Map<String, dynamic>?;
    final twoCol = contents?['twoColumnBrowseResultsRenderer'] as Map<String, dynamic>?;
    final singleCol =
        contents?['singleColumnBrowseResultsRenderer'] as Map<String, dynamic>?;

    Map<String, dynamic>? headerRenderer;
    final tabSections =
        (((twoCol?['tabs'] as List<dynamic>?)?.firstOrNull
                    as Map<String, dynamic>?)?['tabRenderer']
                as Map<String, dynamic>?)?['content']?['sectionListRenderer']
            ?['contents'] as List<dynamic>?;
    if (tabSections != null && tabSections.isNotEmpty) {
      final firstSec = tabSections.first;
      if (firstSec is Map<String, dynamic>) {
        headerRenderer =
            (firstSec['musicResponsiveHeaderRenderer'] as Map<String, dynamic>?) ??
                (firstSec['musicEditablePlaylistDetailHeaderRenderer']
                        ?['header']?['musicResponsiveHeaderRenderer']
                    as Map<String, dynamic>?) ??
                (firstSec['musicDetailHeaderRenderer'] as Map<String, dynamic>?);
      }
    }

    final topHeader = root['header'] as Map<String, dynamic>?;
    headerRenderer ??=
        (topHeader?['musicResponsiveHeaderRenderer'] as Map<String, dynamic>?) ??
            (topHeader?['musicDetailHeaderRenderer'] as Map<String, dynamic>?) ??
            (topHeader?['musicEditablePlaylistDetailHeaderRenderer']?['header']
                ?['musicResponsiveHeaderRenderer'] as Map<String, dynamic>?) ??
            (topHeader?['musicEditablePlaylistDetailHeaderRenderer']?['header']
                ?['musicDetailHeaderRenderer'] as Map<String, dynamic>?);

    final microTitle =
        (root['microformat']?['microformatDataRenderer']?['title'] as String?)
            ?.trim();
    final headerTitle = _extractRunsText(headerRenderer?['title']).trim();
    final title = headerTitle.isNotEmpty
        ? headerTitle
        : (microTitle != null && microTitle.isNotEmpty
            ? microTitle.replaceAll(RegExp(r'\s*-\s*YouTube Music$'), '').trim()
            : '');

    final artworkUrl = _lastThumbnailUrl(
      headerRenderer?['thumbnail']?['musicThumbnailRenderer']?['thumbnail']
          ?['thumbnails'],
    );

    final rawItems = <dynamic>[];
    String? continuationToken;

    void collectShelf(Map<String, dynamic>? section) {
      if (section == null) return;
      final shelf =
          (section['musicPlaylistShelfRenderer'] as Map<String, dynamic>?) ??
              (section['musicShelfRenderer'] as Map<String, dynamic>?);
      if (shelf == null) return;
      final items = shelf['contents'] as List<dynamic>?;
      if (items != null) rawItems.addAll(items);
      continuationToken ??= _extractNextContinuationData(shelf['continuations']);
    }

    final secContents = twoCol?['secondaryContents']?['sectionListRenderer']
        ?['contents'] as List<dynamic>?;
    if (secContents != null) {
      for (final s in secContents.whereType<Map<String, dynamic>>()) {
        collectShelf(s);
      }
    }

    final singleTabSections =
        (((singleCol?['tabs'] as List<dynamic>?)?.firstOrNull
                    as Map<String, dynamic>?)?['tabRenderer']
                as Map<String, dynamic>?)?['content']?['sectionListRenderer']
            ?['contents'] as List<dynamic>?;
    if (singleTabSections != null) {
      for (final s in singleTabSections.whereType<Map<String, dynamic>>()) {
        collectShelf(s);
      }
    }

    final actions = (root['onResponseReceivedActions'] as List<dynamic>?) ??
        (root['onResponseReceivedCommands'] as List<dynamic>?);
    if (actions != null) {
      for (final a in actions.whereType<Map<String, dynamic>>()) {
        final cont = (a['appendContinuationItemsAction']?['continuationItems']
                as List<dynamic>?) ??
            (a['reloadContinuationItemsCommand']?['continuationItems']
                as List<dynamic>?);
        if (cont != null) rawItems.addAll(cont);
      }
    }

    final contShelf = root['continuationContents']
        ?['musicPlaylistShelfContinuation'] as Map<String, dynamic>?;
    if (contShelf != null) {
      final contItems = contShelf['contents'] as List<dynamic>?;
      if (contItems != null) rawItems.addAll(contItems);
      continuationToken ??=
          _extractNextContinuationData(contShelf['continuations']);
    }

    final tracks = <Track>[];
    final seen = <String>{};
    for (final raw in rawItems.whereType<Map<String, dynamic>>()) {
      continuationToken ??= _extractContinuationItemToken(raw);
      final renderer =
          raw['musicResponsiveListItemRenderer'] as Map<String, dynamic>?;
      if (renderer == null) continue;
      final track = _parseYouTubeMusicListItem(renderer);
      if (track != null && seen.add(track.youtubeVideoId ?? track.id)) {
        tracks.add(track);
      }
    }

    return (
      title: title,
      artworkUrl: artworkUrl,
      tracks: tracks,
      continuationToken: continuationToken,
    );
  }

  static Track? _parseYouTubeMusicListItem(Map<String, dynamic> item) {
    final flexCols = item['flexColumns'] as List<dynamic>? ?? const [];
    String colText(int index) {
      if (index >= flexCols.length) return '';
      final col = flexCols[index];
      if (col is! Map<String, dynamic>) return '';
      final textNode =
          col['musicResponsiveListItemFlexColumnRenderer']?['text'];
      return _extractRunsText(textNode).trim();
    }

    final col0WatchId = (((((flexCols.firstOrNull as Map<String, dynamic>?)?[
                    'musicResponsiveListItemFlexColumnRenderer']?['text']
                ?['runs'] as List<dynamic>?)
            ?.firstOrNull as Map<String, dynamic>?)?['navigationEndpoint']
        ?['watchEndpoint']?['videoId']) as String?)
        ?.trim();

    final videoId = ((item['playlistItemData']?['videoId'] as String?) ??
            (item['overlay']?['musicItemThumbnailOverlayRenderer']?['content']
                    ?['musicPlayButtonRenderer']?['playNavigationEndpoint']
                ?['watchEndpoint']?['videoId'] as String?) ??
            col0WatchId)
        ?.trim();
    if (videoId == null || videoId.isEmpty) return null;

    final title = colText(0);
    if (title.isEmpty) return null;

    var artist = colText(1).replaceAll(' - Topic', '').trim();
    if (artist.contains(' • ')) {
      final parts = artist
          .split(' • ')
          .map((p) => p.trim())
          .where((p) => p.isNotEmpty)
          .toList();
      final mediaTypes = {'song', 'video', 'episode', 'single', 'album'};
      artist = parts.firstWhere(
        (p) => !mediaTypes.contains(p.toLowerCase()),
        orElse: () => parts.first,
      );
    }
    if (artist.isEmpty) artist = 'YouTube Music';

    final album = colText(2);
    final fixedCols = item['fixedColumns'] as List<dynamic>? ?? const [];
    var durationSeconds = 0;
    if (fixedCols.isNotEmpty && fixedCols.first is Map<String, dynamic>) {
      final durText = _extractRunsText(
        (fixedCols.first
                as Map<String, dynamic>)['musicResponsiveListItemFixedColumnRenderer']
            ?['text'],
      );
      durationSeconds = _parseDurationLabel(durText);
    }

    final thumbUrl = _lastThumbnailUrl(
          item['thumbnail']?['musicThumbnailRenderer']?['thumbnail']
              ?['thumbnails'],
        ) ??
        'https://i.ytimg.com/vi/$videoId/hqdefault.jpg';

    return Track(
      id: 'yt_$videoId',
      title: title,
      artist: artist,
      album: album,
      durationSeconds: durationSeconds,
      artworkUrl: thumbUrl,
      youtubeVideoId: videoId,
      sourceType: TrackSourceType.ytStream,
      codecLabel: 'AAC',
      bitrateKbps: 128,
    );
  }

  /// Extracts the `ytInitialData` JSON object from a YouTube playlist HTML page.
  @visibleForTesting
  static Map<String, dynamic>? extractYtInitialDataJson(String html) {
    final markerMatch = RegExp(
      r'(?:var\s+ytInitialData|window\["ytInitialData"\]|ytInitialData)\s*=\s*',
    ).firstMatch(html);
    if (markerMatch == null) return null;

    final start = html.indexOf('{', markerMatch.end);
    if (start < 0) return null;

    var depth = 0;
    var inString = false;
    var escaped = false;
    for (var i = start; i < html.length; i++) {
      final ch = html.codeUnitAt(i);
      if (inString) {
        if (escaped) {
          escaped = false;
        } else if (ch == 0x5C) {
          escaped = true;
        } else if (ch == 0x22) {
          inString = false;
        }
        continue;
      }
      if (ch == 0x22) {
        inString = true;
      } else if (ch == 0x7B) {
        depth++;
      } else if (ch == 0x7D) {
        depth--;
        if (depth == 0) {
          final jsonStr = html.substring(start, i + 1);
          final decoded = jsonDecode(jsonStr);
          return decoded is Map<String, dynamic> ? decoded : null;
        }
      }
    }
    return null;
  }

  /// Parses `www.youtube.com/playlist` `ytInitialData` or `browse` continuation payloads.
  /// Handles both modern `lockupViewModel` items and legacy `playlistVideoRenderer` items.
  @visibleForTesting
  static ({
    String? title,
    String? artworkUrl,
    List<Track> tracks,
    String? continuationToken,
  }) parseYouTubeWebPlaylistPayload(Map<String, dynamic> root) {
    final title = (root['metadata']?['playlistMetadataRenderer']?['title']
            as String?)
        ?.trim();

    final rawItems = <dynamic>[];
    final actions = (root['onResponseReceivedActions'] as List<dynamic>?) ??
        (root['onResponseReceivedCommands'] as List<dynamic>?);
    if (actions != null) {
      for (final action in actions.whereType<Map<String, dynamic>>()) {
        final cont =
            (action['appendContinuationItemsAction']?['continuationItems']
                    as List<dynamic>?) ??
                (action['reloadContinuationItemsCommand']?['continuationItems']
                    as List<dynamic>?);
        if (cont != null) rawItems.addAll(cont);
      }
    }

    final tabs = root['contents']?['twoColumnBrowseResultsRenderer']?['tabs']
        as List<dynamic>?;
    if (tabs != null) {
      for (final tab in tabs.whereType<Map<String, dynamic>>()) {
        final sections = tab['tabRenderer']?['content']?['sectionListRenderer']
            ?['contents'] as List<dynamic>?;
        if (sections == null) continue;
        for (final section in sections.whereType<Map<String, dynamic>>()) {
          final itemContents =
              section['itemSectionRenderer']?['contents'] as List<dynamic>?;
          if (itemContents == null) continue;
          for (final item in itemContents.whereType<Map<String, dynamic>>()) {
            final pvlr =
                item['playlistVideoListRenderer']?['contents'] as List<dynamic>?;
            if (pvlr != null) {
              rawItems.addAll(pvlr);
            } else {
              rawItems.add(item);
            }
          }
        }
      }
    }

    final tracks = <Track>[];
    final seen = <String>{};
    String? continuationToken;

    for (final raw in rawItems.whereType<Map<String, dynamic>>()) {
      continuationToken ??= _extractContinuationItemToken(raw);

      final lockup = raw['lockupViewModel'] as Map<String, dynamic>?;
      if (lockup != null) {
        final track = _parseLockupPlaylistVideo(lockup);
        if (track != null && seen.add(track.youtubeVideoId ?? track.id)) {
          tracks.add(track);
        }
        continue;
      }

      final pvr = (raw['playlistVideoRenderer'] as Map<String, dynamic>?) ??
          (raw['richItemRenderer']?['content']?['playlistVideoRenderer']
              as Map<String, dynamic>?);
      if (pvr != null) {
        final videoId = (pvr['videoId'] as String?)?.trim();
        final vTitle = _extractRunsText(pvr['title']).trim();
        if (videoId != null && videoId.isNotEmpty && vTitle.isNotEmpty) {
          final author = _extractRunsText(
            pvr['shortBylineText'] ?? pvr['ownerText'],
          ).replaceAll(' - Topic', '').trim();
          final dur = _parseDurationLabel(
            pvr['lengthText']?['simpleText'] as String?,
          );
          final art = _lastThumbnailUrl(pvr['thumbnail']?['thumbnails']) ??
              'https://i.ytimg.com/vi/$videoId/hqdefault.jpg';
          if (seen.add(videoId)) {
            tracks.add(
              Track(
                id: 'yt_$videoId',
                title: vTitle,
                artist: author.isNotEmpty ? author : 'YouTube',
                durationSeconds: dur,
                artworkUrl: art,
                youtubeVideoId: videoId,
                sourceType: TrackSourceType.ytStream,
                codecLabel: 'AAC',
                bitrateKbps: 128,
              ),
            );
          }
        }
      }
    }

    return (
      title: title,
      artworkUrl: tracks.isNotEmpty ? tracks.first.artworkUrl : null,
      tracks: tracks,
      continuationToken: continuationToken,
    );
  }

  static Track? _parseLockupPlaylistVideo(Map<String, dynamic> lockup) {
    final watchId = (lockup['rendererContext']?['commandContext']?['onTap']
            ?['innertubeCommand']?['watchEndpoint']?['videoId'] as String?)
        ?.trim();
    final videoId =
        ((lockup['contentId'] as String?)?.trim().isNotEmpty == true
                ? (lockup['contentId'] as String).trim()
                : watchId);
    if (videoId == null || videoId.isEmpty) return null;

    final meta = lockup['metadata']?['lockupMetadataViewModel']
        as Map<String, dynamic>?;
    final title = (meta?['title']?['content'] as String?)?.trim() ?? '';
    if (title.isEmpty) return null;

    final rows = meta?['metadata']?['contentMetadataViewModel']
        ?['metadataRows'] as List<dynamic>?;
    var artist = '';
    if (rows != null && rows.isNotEmpty && rows.first is Map<String, dynamic>) {
      final parts =
          (rows.first as Map<String, dynamic>)['metadataParts'] as List<dynamic>?;
      if (parts != null && parts.isNotEmpty) {
        artist = parts
            .whereType<Map<String, dynamic>>()
            .map((p) => (p['text']?['content'] as String?) ?? '')
            .where((s) => s.trim().isNotEmpty)
            .join(', ')
            .replaceAll(' - Topic', '')
            .trim();
      }
    }

    var durationSeconds = 0;
    final overlays = lockup['contentImage']?['thumbnailViewModel']?['overlays']
        as List<dynamic>?;
    if (overlays != null) {
      for (final ov in overlays.whereType<Map<String, dynamic>>()) {
        final badges =
            ov['thumbnailBottomOverlayViewModel']?['badges'] as List<dynamic>?;
        if (badges != null && badges.isNotEmpty) {
          final text = (badges.first
                  as Map<String, dynamic>?)?['thumbnailBadgeViewModel']?['text']
              as String?;
          final parsed = _parseDurationLabel(text);
          if (parsed > 0) {
            durationSeconds = parsed;
            break;
          }
        }
      }
    }

    final art = _lastThumbnailUrl(
          lockup['contentImage']?['thumbnailViewModel']?['image']?['sources'],
        ) ??
        'https://i.ytimg.com/vi/$videoId/hqdefault.jpg';

    return Track(
      id: 'yt_$videoId',
      title: title,
      artist: artist.isNotEmpty ? artist : 'YouTube',
      durationSeconds: durationSeconds,
      artworkUrl: art,
      youtubeVideoId: videoId,
      sourceType: TrackSourceType.ytStream,
      codecLabel: 'AAC',
      bitrateKbps: 128,
    );
  }

  static String? _extractNextContinuationData(dynamic continuations) {
    if (continuations is! List) return null;
    for (final c in continuations.whereType<Map<String, dynamic>>()) {
      final token = c['nextContinuationData']?['continuation'] as String?;
      if (token != null && token.isNotEmpty) return token;
    }
    return null;
  }

  static String? _extractContinuationItemToken(Map<String, dynamic> raw) {
    final cir = raw['continuationItemRenderer'] as Map<String, dynamic>?;
    if (cir != null) {
      final ep = cir['continuationEndpoint'] as Map<String, dynamic>?;
      final direct = ep?['continuationCommand']?['token'] as String?;
      if (direct != null && direct.isNotEmpty) return direct;
      final cmds = ep?['commandExecutorCommand']?['commands'] as List<dynamic>?;
      if (cmds != null) {
        for (final cmd in cmds.whereType<Map<String, dynamic>>()) {
          final t = cmd['continuationCommand']?['token'] as String?;
          if (t != null && t.isNotEmpty) return t;
        }
      }
    }

    final civm = raw['continuationItemViewModel'] as Map<String, dynamic>?;
    if (civm != null) {
      final token = civm['continuationCommand']?['innertubeCommand']
          ?['continuationCommand']?['token'] as String?;
      if (token != null && token.isNotEmpty) return token;
    }
    return null;
  }

  static String _extractRunsText(dynamic node) {
    if (node is! Map<String, dynamic>) return '';
    final runs = node['runs'];
    if (runs is List) {
      return runs
          .whereType<Map<String, dynamic>>()
          .map((r) => r['text']?.toString() ?? '')
          .join();
    }
    final simple = node['simpleText'];
    if (simple is String) return simple;
    final content = node['content'];
    if (content is String) return content;
    return '';
  }

  static String? _lastThumbnailUrl(dynamic list) {
    if (list is! List || list.isEmpty) return null;
    for (var i = list.length - 1; i >= 0; i--) {
      final item = list[i];
      if (item is Map<String, dynamic>) {
        final url = (item['url'] as String?)?.trim();
        if (url != null && url.isNotEmpty) return url;
      }
    }
    return null;
  }

  static int _parseDurationLabel(String? text) {
    if (text == null) return 0;
    final trimmed = text.trim();
    if (trimmed.isEmpty) return 0;
    final parts = trimmed.split(':').map(int.tryParse).toList();
    if (parts.any((p) => p == null || p < 0)) return 0;
    if (parts.length == 2) {
      return parts[0]! * 60 + parts[1]!;
    }
    if (parts.length == 3) {
      return parts[0]! * 3600 + parts[1]! * 60 + parts[2]!;
    }
    return 0;
  }

  /// Parses an `.m3u` / `.m3u8` playlist file into playable tracks.
  static List<Track> parseM3uContent(String content) {
    final lines = content
        .split(RegExp(r'\r?\n'))
        .map((l) => l.trim())
        .where((l) => l.isNotEmpty)
        .toList();
    final tracks = <Track>[];
    int pendingDuration = 0;
    String? pendingTitle;
    String? pendingArtist;

    for (final line in lines) {
      if (line.startsWith('#EXTM3U')) continue;
      if (line.startsWith('#EXTINF:')) {
        final afterColon = line.substring('#EXTINF:'.length);
        final commaIdx = afterColon.indexOf(',');
        if (commaIdx >= 0) {
          pendingDuration =
              int.tryParse(afterColon.substring(0, commaIdx).trim()) ?? 0;
          final meta = afterColon.substring(commaIdx + 1).trim();
          final dashIdx = meta.indexOf(' - ');
          if (dashIdx > 0) {
            pendingArtist = meta.substring(0, dashIdx).trim();
            pendingTitle = meta.substring(dashIdx + 3).trim();
          } else {
            pendingTitle = meta;
            pendingArtist = 'Unknown Artist';
          }
        }
        continue;
      }
      if (line.startsWith('#')) continue;

      final isHttp = line.startsWith('http://') || line.startsWith('https://');
      final fileName = line.split(RegExp(r'[/\\]')).last.replaceAll(
            RegExp(r'\.[^.]+$'),
            '',
          );
      final title = pendingTitle?.isNotEmpty == true ? pendingTitle! : fileName;
      final artist =
          pendingArtist?.isNotEmpty == true ? pendingArtist! : 'M3U Playlist';
      final idSeed = '$title|$artist|$line'.hashCode.abs();

      tracks.add(
        Track(
          id: 'm3u_$idSeed',
          title: title,
          artist: artist,
          durationSeconds: pendingDuration.clamp(0, 86400),
          localPath: !isHttp ? line : null,
          sourceType: !isHttp ? TrackSourceType.local : TrackSourceType.ytStream,
        ),
      );

      pendingDuration = 0;
      pendingTitle = null;
      pendingArtist = null;
    }
    return tracks;
  }

  static final RegExp _bracketsRegex = RegExp(r'[(\[【]([^()\[\]【】]*)[)\]】]');
  static final RegExp _featRegex = RegExp(
    r'\s+(?:feat\.?|ft\.?|featuring)\s+(.+)$',
    caseSensitive: false,
  );
  static final RegExp _noiseRegex = RegExp(
    r'\b(?:official|audio|video|videoclip|lyrics?|visuali[sz]er|hd|hq|4k|mv|bonus|deluxe|explicit|clean|original mix|original version|topic)\b',
    caseSensitive: false,
  );
  static const Map<String, int> _markerPenalties = {
    'remaster': 3,
    'live': 25,
    'unplugged': 25,
    'remix': 25,
    'rmx': 25,
    'mashup': 25,
    'acoustic': 25,
    'demo': 25,
    'instrumental': 40,
    'karaoke': 40,
    'cover': 40,
    'tribute': 40,
    'sped up': 40,
    'sped-up': 40,
    'speed up': 40,
    'speed-up': 40,
    'nightcore': 40,
    'slowed': 40,
    'reverb': 30,
    '8d': 40,
  };

  @visibleForTesting
  static String normalizeMatchText(String raw) {
    final cleaned = raw
        .toLowerCase()
        .replaceAll(_bracketsRegex, ' ')
        .replaceAll(_featRegex, '')
        .replaceAll(_noiseRegex, ' ')
        .replaceAll(RegExp(r'[^\p{L}\p{N}\s]+', unicode: true), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    return cleaned;
  }

  static double _tokenDiceSimilarity(String a, String b) {
    if (a.isEmpty || b.isEmpty) return 0.0;
    if (a == b) return 1.0;
    if (a.contains(b) || b.contains(a)) {
      final ratio = math.min(a.length, b.length) / math.max(a.length, b.length);
      return math.max(0.82, ratio);
    }
    final ta = a.split(' ').where((w) => w.isNotEmpty).toSet();
    final tb = b.split(' ').where((w) => w.isNotEmpty).toSet();
    if (ta.isEmpty || tb.isEmpty) return 0.0;
    final intersection = ta.intersection(tb).length;
    return (2.0 * intersection) / (ta.length + tb.length);
  }

  int _scoreCandidate({
    required String candidateTitle,
    required String candidateAuthor,
    required int candidateDuration,
    required String expectedTitle,
    required String expectedArtist,
    required int expectedDuration,
    required bool isOfficial,
  }) {
    final normCandTitle = normalizeMatchText(candidateTitle);
    final normExpTitle = normalizeMatchText(expectedTitle);
    final normCandAuthor = candidateAuthor
        .toLowerCase()
        .replaceAll(RegExp(r'\s*-\s*topic$'), '')
        .replaceAll(RegExp(r'\s+official$'), '')
        .replaceAll(RegExp(r'vevo$'), '')
        .trim();
    final normExpArtists = expectedArtist
        .toLowerCase()
        .split(RegExp(r'\s*[,&+/]\s*|\s+(?:feat\.?|ft\.?|with|x)\s+'))
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .toList();

    // Strip leading artist prefix in candidate title when matching ("Artist - Song").
    var strippedCandTitle = normCandTitle;
    for (final a in normExpArtists) {
      if (strippedCandTitle.startsWith('$a ')) {
        strippedCandTitle = strippedCandTitle.substring(a.length).trim();
      }
    }

    final titleSim = math.max(
      _tokenDiceSimilarity(normExpTitle, normCandTitle),
      _tokenDiceSimilarity(normExpTitle, strippedCandTitle),
    );

    var artistSim = 0.0;
    if (normExpArtists.isNotEmpty) {
      var matched = 0;
      for (final a in normExpArtists) {
        final pattern = RegExp(r'(?:^|\b)' + RegExp.escape(a) + r'(?:\b|$)');
        if (pattern.hasMatch(normCandAuthor) ||
            pattern.hasMatch(candidateTitle.toLowerCase()) ||
            _tokenDiceSimilarity(normCandAuthor, a) >= 0.85) {
          matched++;
        }
      }
      artistSim = matched / normExpArtists.length;
    }

    var durationScore = 4.0;
    if (expectedDuration > 0 && candidateDuration > 0) {
      final diff = (expectedDuration - candidateDuration).abs();
      durationScore = 25.0 * math.exp(-math.pow(diff / 12.0, 2));
      if (diff > 35) durationScore -= 30.0;
    }

    var penalty = 0;
    final lowCand = '$candidateTitle $candidateAuthor'.toLowerCase();
    final lowExp = expectedTitle.toLowerCase();
    _markerPenalties.forEach((marker, cost) {
      final inCand = RegExp(r'(?:^|\b)' + RegExp.escape(marker) + r'(?:\b|$)')
          .hasMatch(lowCand);
      final inExp = RegExp(r'(?:^|\b)' + RegExp.escape(marker) + r'(?:\b|$)')
          .hasMatch(lowExp);
      if (inCand != inExp) penalty += cost;
    });

    final total = (titleSim * 48.0) +
        (artistSim * 28.0) +
        durationScore +
        (isOfficial ? 18.0 : 0.0) -
        penalty;
    return total.round();
  }

  void dispose() {
    if (_ownsYt) {
      _yt.close();
    }
    if (_ownsWrapperClient) {
      _httpClient.close();
    }
    if (_ownsInnerWhenYtProvided) {
      _rawInnerClient.close();
    }
  }
}

/// Converts GoogleVideo `HEAD` probes into 1-byte `GET` range requests so `youtube_explode_dart`'s
/// manifest validation does not trigger HTTP 403 retry loops and timeouts.
class _YouTubeStreamFixHttpClient extends http.BaseClient {
  _YouTubeStreamFixHttpClient(this._inner, {this.closeInnerOnClose = true});

  final http.Client _inner;
  final bool closeInnerOnClose;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final host = request.url.host.toLowerCase();
    final isGoogleVideo =
        host == 'googlevideo.com' || host.endsWith('.googlevideo.com');
    if (request.method.toUpperCase() == 'HEAD' && isGoogleVideo) {
      final hasRangeQuery = request.url.queryParameters.containsKey('range');
      final probeUri = hasRangeQuery
          ? request.url.replace(
              queryParameters: {
                ...request.url.queryParameters,
                'range': '0-0',
              },
            )
          : request.url;

      final rangeReq = http.Request('GET', probeUri);
      rangeReq.headers.addAll(request.headers);
      if (!hasRangeQuery) {
        rangeReq.headers['Range'] = 'bytes=0-0';
      } else {
        rangeReq.headers.remove('Range');
        rangeReq.headers.remove('range');
      }

      final res = await _inner.send(rangeReq).timeout(const Duration(seconds: 10));
      final sub = res.stream.listen((_) {}, onError: (_) {}, cancelOnError: true);
      await sub.cancel();

      final outHeaders = Map<String, String>.from(res.headers);
      final contentRange = outHeaders['content-range'];
      if (contentRange != null) {
        final slashIdx = contentRange.lastIndexOf('/');
        if (slashIdx != -1) {
          final total = int.tryParse(contentRange.substring(slashIdx + 1).trim());
          if (total != null && total > 0) {
            outHeaders['content-length'] = total.toString();
          }
        }
      }

      final status = res.statusCode == 206 ? 200 : res.statusCode;
      if (res.statusCode == 403) {
        outHeaders['x-offbeat-probe-status'] = '403';
      }
      return http.StreamedResponse(
        const Stream<List<int>>.empty(),
        status,
        contentLength: int.tryParse(outHeaders['content-length'] ?? ''),
        request: request,
        headers: outHeaders,
        isRedirect: res.isRedirect,
        persistentConnection: res.persistentConnection,
        reasonPhrase: res.reasonPhrase,
      );
    }
    return _inner.send(request);
  }

  @override
  void close() {
    if (closeInnerOnClose) {
      _inner.close();
    }
    super.close();
  }
}

enum _StreamProbeResult { verified, forbidden, unknown }
