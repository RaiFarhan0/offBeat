import 'dart:convert';

import 'package:http/http.dart' as http;

import 'web_cors_client.dart';

/// Time segment (in seconds) marked as non-music intro/outro by SponsorBlock.
class SkipSegment {
  const SkipSegment({required this.startSec, required this.endSec});

  final double startSec;
  final double endSec;
}

/// Queries the public SponsorBlock API for non-music segments on YouTube tracks.
class SponsorBlockService {
  SponsorBlockService({http.Client? client})
      : _client = client ?? createOffbeatHttpClient();

  final http.Client _client;

  Future<List<SkipSegment>> fetchMusicSkipSegments(String videoId) async {
    final cleanId = videoId.trim();
    if (!RegExp(r'^[A-Za-z0-9_-]{11}$').hasMatch(cleanId)) return const [];

    final uri = Uri.parse(
      'https://sponsor.ajay.app/api/skipSegments',
    ).replace(
      queryParameters: {
        'videoID': cleanId,
        'categories': '["music_offtopic","intro","outro"]',
      },
    );

    try {
      final res = await _client.get(uri).timeout(const Duration(seconds: 8));
      if (res.statusCode != 200) return const [];
      final decoded = jsonDecode(utf8.decode(res.bodyBytes));
      if (decoded is! List) return const [];

      final out = <SkipSegment>[];
      for (final item in decoded) {
        if (item is! Map) continue;
        final segment = item['segment'];
        if (segment is! List || segment.length < 2) continue;
        final start = segment[0];
        final end = segment[1];
        if (start is! num || end is! num) continue;
        final s = start.toDouble();
        final e = end.toDouble();
        if (!s.isFinite || !e.isFinite || s < 0 || e <= s) continue;
        out.add(SkipSegment(startSec: s, endSec: e));
      }
      return out;
    } catch (_) {
      return const [];
    }
  }

  void dispose() => _client.close();
}
