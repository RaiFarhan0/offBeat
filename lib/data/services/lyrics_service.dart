import 'dart:convert';

import 'package:http/http.dart' as http;

import '../../domain/models/lyric_line.dart';
import '../../domain/models/track.dart';
import 'devanagari_transliterator.dart';
import 'web_cors_client.dart';

typedef LyricsFetchResult = ({
  String? rawLrc,
  List<LyricLine> lines,
  List<LyricLine> originalLines,
  bool hasAlternateScript,
});

/// Fetches timestamped & plain lyrics via LRCLIB, preferring Roman/English script while preserving original script.
class LyricsService {
  LyricsService({http.Client? client})
      : _client = client ?? createOffbeatHttpClient();

  final http.Client _client;
  static const String _baseUrl = 'https://lrclib.net/api';

  Future<LyricsFetchResult> fetchLyrics(Track track) async {
    if (track.cachedLyricsLrc != null && track.cachedLyricsLrc!.trim().isNotEmpty) {
      final parsed = LyricLine.parseLrc(track.cachedLyricsLrc!);
      if (parsed.isNotEmpty) {
        final romanized = _ensureReadableScript(parsed);
        final hasAlt = parsed.any((l) => DevanagariTransliterator.containsDevanagari(l.text));
        return (
          rawLrc: track.cachedLyricsLrc,
          lines: romanized,
          originalLines: parsed,
          hasAlternateScript: hasAlt,
        );
      }
    }

    final cleanTitle = Track.cleanTitleForDisplay(track.title, track.artist);
    final cleanArtist = _cleanMetadata(track.artist);

    try {
      // 1. Search LRCLIB first so we can inspect all script variants (Roman vs Devanagari).
      final searchUri = Uri.parse('$_baseUrl/search').replace(
        queryParameters: {'q': '$cleanTitle $cleanArtist'.trim()},
      );
      final searchRes = await _client
          .get(searchUri, headers: const {'User-Agent': 'OffbeatMusicPlayer/1.0'})
          .timeout(const Duration(seconds: 10));

      if (searchRes.statusCode == 200) {
        final decoded = jsonDecode(utf8.decode(searchRes.bodyBytes));
        final rawList = decoded is List
            ? decoded.whereType<Map>().map((m) => Map<String, dynamic>.from(m)).toList()
            : const <Map<String, dynamic>>[];

        final expTitle = cleanTitle.toLowerCase();
        final expArtist = cleanArtist.toLowerCase();
        final matchingList = rawList.where((item) {
          final t = (item['trackName'] ?? item['name'] ?? '').toString().toLowerCase();
          final a = (item['artistName'] ?? '').toString().toLowerCase();
          final d = (item['duration'] as num?)?.toInt() ?? 0;
          final titleOk = expTitle.isEmpty ||
              t.contains(expTitle) ||
              expTitle.contains(t);
          final artistOk = expArtist.isEmpty ||
              a.contains(expArtist) ||
              expArtist.contains(a);
          final durOk = track.durationSeconds <= 0 ||
              d <= 0 ||
              (d - track.durationSeconds).abs() <= 25;
          final hasText =
              ((item['syncedLyrics'] as String?)?.trim().isNotEmpty ?? false) ||
              ((item['plainLyrics'] as String?)?.trim().isNotEmpty ?? false);
          return hasText && titleOk && (artistOk || durOk);
        }).toList();

        if (matchingList.isNotEmpty) {
          // Prefer a candidate that has syncedLyrics AND is NOT in Devanagari Hindi.
          final originalDevanagari =
              matchingList.cast<Map<String, dynamic>?>().firstWhere(
                    (item) {
                      final s = (item?['syncedLyrics'] ?? item?['plainLyrics'])
                          as String?;
                      return s != null &&
                          DevanagariTransliterator.containsDevanagari(s);
                    },
                    orElse: () => null,
                  );
          final altOriginal = originalDevanagari != null
              ? _extractRawLines(originalDevanagari, track.durationSeconds)
              : null;

          final romanSynced =
              matchingList.cast<Map<String, dynamic>?>().firstWhere(
                    (item) {
                      final s = item?['syncedLyrics'] as String?;
                      return s != null &&
                          s.trim().isNotEmpty &&
                          !DevanagariTransliterator.containsDevanagari(s);
                    },
                    orElse: () => null,
                  );
          if (romanSynced != null) {
            return _extractFromPayload(
              romanSynced,
              track.durationSeconds,
              alternateOriginal: altOriginal,
            );
          }

          // Next prefer plain Romanized/English lyrics over Devanagari.
          final romanPlain =
              matchingList.cast<Map<String, dynamic>?>().firstWhere(
                    (item) {
                      final pl = item?['plainLyrics'] as String?;
                      return pl != null &&
                          pl.trim().isNotEmpty &&
                          !DevanagariTransliterator.containsDevanagari(pl);
                    },
                    orElse: () => null,
                  );
          if (romanPlain != null) {
            return _extractFromPayload(
              romanPlain,
              track.durationSeconds,
              alternateOriginal: altOriginal,
            );
          }

          // Fallback: take first matching result and transliterate Devanagari -> Roman.
          return _extractFromPayload(matchingList.first, track.durationSeconds);
        }
      }

      // 2. Exact /get fallback if /search returned empty or non-matching hits.
      final uri = Uri.parse('$_baseUrl/get').replace(
        queryParameters: {
          'track_name': cleanTitle,
          'artist_name': cleanArtist,
          if (track.album.isNotEmpty) 'album_name': track.album,
          if (track.durationSeconds > 0)
            'duration': track.durationSeconds.toString(),
        },
      );
      final response = await _client
          .get(uri, headers: const {'User-Agent': 'OffbeatMusicPlayer/1.0'})
          .timeout(const Duration(seconds: 10));
      if (response.statusCode == 200) {
        final decoded = jsonDecode(utf8.decode(response.bodyBytes));
        if (decoded is Map) {
          return _extractFromPayload(
            Map<String, dynamic>.from(decoded),
            track.durationSeconds,
          );
        }
      }
    } catch (_) {
      // Fail silently on network errors so offline playback is unaffected.
    }

    return (
      rawLrc: null,
      lines: const <LyricLine>[],
      originalLines: const <LyricLine>[],
      hasAlternateScript: false,
    );
  }

  void dispose() => _client.close();

  List<LyricLine> _extractRawLines(Map<String, dynamic> data, int durationSeconds) {
    final synced = data['syncedLyrics'] as String?;
    if (synced != null && synced.trim().isNotEmpty) {
      final parsed = LyricLine.parseLrc(synced);
      if (parsed.isNotEmpty) return parsed;
    }
    final plain = data['plainLyrics'] as String?;
    if (plain != null && plain.trim().isNotEmpty) {
      return LyricLine.fromPlainText(plain, durationSeconds);
    }
    return const <LyricLine>[];
  }

  LyricsFetchResult _extractFromPayload(
    Map<String, dynamic> data,
    int durationSeconds, {
    List<LyricLine>? alternateOriginal,
  }) {
    final synced = data['syncedLyrics'] as String?;
    if (synced != null && synced.trim().isNotEmpty) {
      final parsed = LyricLine.parseLrc(synced);
      if (parsed.isNotEmpty) {
        final romanized = _ensureReadableScript(parsed);
        final hasDevanagari =
            parsed.any((l) => DevanagariTransliterator.containsDevanagari(l.text));
        final orig = hasDevanagari ? parsed : (alternateOriginal ?? parsed);
        return (
          rawLrc: synced,
          lines: romanized,
          originalLines: orig,
          hasAlternateScript:
              hasDevanagari || (alternateOriginal?.isNotEmpty ?? false),
        );
      }
    }

    final plain = data['plainLyrics'] as String?;
    if (plain != null && plain.trim().isNotEmpty) {
      final parsed = LyricLine.fromPlainText(plain, durationSeconds);
      final romanized = _ensureReadableScript(parsed);
      final hasDevanagari =
          parsed.any((l) => DevanagariTransliterator.containsDevanagari(l.text));
      final orig = hasDevanagari ? parsed : (alternateOriginal ?? parsed);
      return (
        rawLrc: null,
        lines: romanized,
        originalLines: orig,
        hasAlternateScript:
            hasDevanagari || (alternateOriginal?.isNotEmpty ?? false),
      );
    }

    return (
      rawLrc: null,
      lines: const <LyricLine>[],
      originalLines: const <LyricLine>[],
      hasAlternateScript: false,
    );
  }

  List<LyricLine> _ensureReadableScript(List<LyricLine> lines) {
    return lines.map((l) {
      if (!DevanagariTransliterator.containsDevanagari(l.text)) return l;
      return LyricLine(
        timestamp: l.timestamp,
        text: DevanagariTransliterator.toRoman(l.text),
      );
    }).toList();
  }

  String _cleanMetadata(String input) {
    var cleaned = input
        .replaceAll(RegExp(r'\s*\((?:Official|Lyric|Audio|Video|Prod\.?).*?\)', caseSensitive: false), '')
        .replaceAll(RegExp(r'\s*\[.*?\]'), '')
        .replaceAll(RegExp(r'\s*\|\s*.*$'), '')
        .replaceAll(RegExp(r'\s*-\s*Topic$', caseSensitive: false), '')
        .trim();
    return cleaned;
  }
}
