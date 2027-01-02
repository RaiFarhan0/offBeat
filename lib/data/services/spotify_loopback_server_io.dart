import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// Local HTTP loopback server capturing Spotify OAuth PKCE redirects on Desktop.
class SpotifyLoopbackServer {
  static const int port = 43821;
  static const String callbackPath = '/spotify-callback';
  static const String desktopRedirectUri =
      'http://127.0.0.1:43821/spotify-callback';

  static bool get isSupported =>
      Platform.isWindows || Platform.isLinux || Platform.isMacOS;

  HttpServer? _server;
  StreamSubscription<HttpRequest>? _subscription;
  Completer<String?>? _codeCompleter;
  bool _disposing = false;

  Future<void> start({String? expectedState}) async {
    await dispose();
    final completer = Completer<String?>();
    _codeCompleter = completer;
    HttpServer server;
    try {
      server = await HttpServer.bind(
        InternetAddress.loopbackIPv4,
        port,
        shared: false,
      );
    } catch (_) {
      _codeCompleter = null;
      rethrow;
    }
    if (!identical(_codeCompleter, completer)) {
      await server.close(force: true);
      return;
    }
    _server = server;
    _subscription = server.listen((request) async {
      final path = request.uri.path;
      if (path != callbackPath) {
        request.response
          ..statusCode = HttpStatus.notFound
          ..write('Not Found');
        try {
          await request.response.close();
        } catch (_) {}
        return;
      }

      final error = request.uri.queryParameters['error'];
      final code = request.uri.queryParameters['code']?.trim();
      final state = request.uri.queryParameters['state'];
      final stateOk = expectedState == null ||
          expectedState.isEmpty ||
          state == expectedState;
      final ok = stateOk &&
          code != null &&
          code.isNotEmpty &&
          (error == null || error.isEmpty);
      final displayError = !stateOk
          ? 'invalid OAuth state'
          : (error ?? 'missing code');

      request.response
        ..statusCode = ok ? HttpStatus.ok : HttpStatus.badRequest
        ..headers.contentType = ContentType.html
        ..headers.set('X-Content-Type-Options', 'nosniff')
        ..headers.set('Content-Security-Policy', "default-src 'none'; style-src 'unsafe-inline'")
        ..write(_buildCallbackHtml(ok: ok, error: ok ? null : displayError));
      try {
        await request.response.close();
      } catch (_) {}

      final activeCompleter = _codeCompleter;
      if (activeCompleter != null && !activeCompleter.isCompleted) {
        if (ok) {
          activeCompleter.complete(code);
        } else {
          activeCompleter.completeError(
            StateError('Spotify authorization failed: $displayError'),
          );
        }
      }
      await dispose();
    });
  }

  Future<String?> waitForCode({
    Duration timeout = const Duration(minutes: 3),
  }) async {
    final completer = _codeCompleter;
    if (completer == null) return null;
    try {
      return await completer.future.timeout(
        timeout,
        onTimeout: () {
          unawaited(dispose());
          return null;
        },
      );
    } finally {
      await dispose();
    }
  }

  Future<void> dispose() async {
    if (_disposing) return;
    _disposing = true;
    try {
      final completer = _codeCompleter;
      final sub = _subscription;
      final server = _server;
      _codeCompleter = null;
      _subscription = null;
      _server = null;
      if (completer != null && !completer.isCompleted) {
        completer.complete(null);
      }
      await sub?.cancel();
      await server?.close(force: true);
    } finally {
      _disposing = false;
    }
  }

  String _buildCallbackHtml({required bool ok, String? error}) {
    final title = ok ? 'Spotify Connected' : 'Authorization Failed';
    final safeError = const HtmlEscape().convert(error ?? 'missing code');
    final msg = ok
        ? 'Authorization captured successfully. You can close this tab and return to offBeat.'
        : 'Spotify returned an error ($safeError). Return to offBeat and try again.';
    final accent = ok ? '#1DB954' : '#EF4444';
    return '''
<!doctype html>
<html>
<head>
  <meta charset="utf-8" />
  <title>$title — offBeat</title>
  <style>
    body { margin:0; font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", sans-serif;
           background:#0D0F12; color:#F5F7FA; display:flex; min-height:100vh;
           align-items:center; justify-content:center; }
    .card { max-width:440px; padding:28px; border-radius:18px;
            background:#161A20; border:1px solid #262C36; text-align:center; }
    .dot { width:14px; height:14px; border-radius:50%; background:$accent; margin:0 auto 14px; }
    h1 { font-size:20px; margin:0 0 10px; }
    p { font-size:14px; color:#A8B2C1; line-height:1.5; margin:0; }
  </style>
</head>
<body>
  <div class="card">
    <div class="dot"></div>
    <h1>$title</h1>
    <p>$msg</p>
  </div>
</body>
</html>
''';
  }
}
