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
    final uri = Uri.parse(
      'https://sponsor.ajay.app/api/skipSegments',
    ).replace(
      queryParameters: {
        'videoID': videoId,
        'categories': '["music_offtopic","intro","outro"]',
      },
    );

    try {
      final res = await _client.get(uri);
      if (res.statusCode != 200) return const [];
      final decoded = jsonDecode(res.body);
      if (decoded is! List) return const [];

      return decoded
          .whereType<Map<String, dynamic>>()
          .map((item) {
            final segment = item['segment'] as List<dynamic>?;
            if (segment == null || segment.length < 2) return null;
            return SkipSegment(
              startSec: (segment[0] as num).toDouble(),
              endSec: (segment[1] as num).toDouble(),
            );
          })
          .whereType<SkipSegment>()
          .toList();
    } catch (_) {
      return const [];
    }
  }
}
