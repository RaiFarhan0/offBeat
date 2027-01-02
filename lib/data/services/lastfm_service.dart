import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;

import '../../domain/models/track.dart';
import 'web_cors_client.dart';

/// Pure-Dart Last.fm Web Services 2.0 client for Now Playing and Scrobbling.
class LastFmService {
  LastFmService({http.Client? client})
      : _client = client ?? createOffbeatHttpClient();

  final http.Client _client;
  static const String _endpoint = 'https://ws.audioscrobbler.com/2.0/';

  /// Authenticates via Last.fm mobile session API using user's free API key & secret.
  Future<({String sessionKey, String username})> signIn({
    required String apiKey,
    required String apiSecret,
    required String username,
    required String password,
  }) async {
    final params = <String, String>{
      'method': 'auth.getMobileSession',
      'username': username.trim(),
      'password': password,
      'api_key': apiKey.trim(),
    };
    final sig = _sign(params, apiSecret.trim());
    final res = await _client
        .post(
          Uri.parse(_endpoint),
          body: {...params, 'api_sig': sig, 'format': 'json'},
        )
        .timeout(const Duration(seconds: 12));

    final raw = utf8.decode(res.bodyBytes);
    Map<String, dynamic>? data;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map) {
        data = Map<String, dynamic>.from(decoded);
      }
    } catch (_) {}
    if (res.statusCode != 200 || data == null || data.containsKey('error')) {
      throw StateError(
        (data?['message'] as String?) ??
            'Last.fm authentication failed (HTTP ${res.statusCode}).',
      );
    }
    final session = data['session'] as Map<String, dynamic>?;
    final key = session?['key'] as String? ?? '';
    final name = session?['name'] as String? ?? username;
    if (key.isEmpty) {
      throw StateError('Last.fm session key missing from response.');
    }
    return (sessionKey: key, username: name);
  }

  Future<void> updateNowPlaying({
    required String apiKey,
    required String apiSecret,
    required String sessionKey,
    required Track track,
  }) async {
    if (apiKey.isEmpty || apiSecret.isEmpty || sessionKey.isEmpty) return;
    final params = <String, String>{
      'method': 'track.updateNowPlaying',
      'artist': track.artist.split(',').first.trim(),
      'track': track.displayTitle,
      if (track.album.isNotEmpty) 'album': track.album,
      if (track.durationSeconds > 0) 'duration': track.durationSeconds.toString(),
      'api_key': apiKey,
      'sk': sessionKey,
    };
    final sig = _sign(params, apiSecret);
    try {
      await _client
          .post(
            Uri.parse(_endpoint),
            body: {...params, 'api_sig': sig, 'format': 'json'},
          )
          .timeout(const Duration(seconds: 8));
    } catch (_) {}
  }

  Future<void> scrobble({
    required String apiKey,
    required String apiSecret,
    required String sessionKey,
    required Track track,
    required DateTime startedAt,
  }) async {
    if (apiKey.isEmpty || apiSecret.isEmpty || sessionKey.isEmpty) return;
    final ts = (startedAt.millisecondsSinceEpoch ~/ 1000).toString();
    final params = <String, String>{
      'method': 'track.scrobble',
      'artist[0]': track.artist.split(',').first.trim(),
      'track[0]': track.displayTitle,
      'timestamp[0]': ts,
      if (track.album.isNotEmpty) 'album[0]': track.album,
      if (track.durationSeconds > 0)
        'duration[0]': track.durationSeconds.toString(),
      'api_key': apiKey,
      'sk': sessionKey,
    };
    final sig = _sign(params, apiSecret);
    try {
      await _client
          .post(
            Uri.parse(_endpoint),
            body: {...params, 'api_sig': sig, 'format': 'json'},
          )
          .timeout(const Duration(seconds: 8));
    } catch (_) {}
  }

  String _sign(Map<String, String> params, String secret) =>
      signParams(params, secret);

  /// Computes standard Last.fm Web Services 2.0 MD5 `api_sig` over sorted params + secret.
  static String signParams(Map<String, String> params, String secret) {
    final sortedKeys = params.keys.toList()..sort();
    final buf = StringBuffer();
    for (final k in sortedKeys) {
      buf.write(k);
      buf.write(params[k]);
    }
    buf.write(secret);
    return md5.convert(utf8.encode(buf.toString())).toString();
  }

  void dispose() => _client.close();
}
