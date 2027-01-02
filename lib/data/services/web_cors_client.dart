import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

/// Returns an `http.Client` that routes external Web API requests through the
/// local `/proxy?url=...` endpoint on Laptop to avoid browser CORS blocks.
http.Client createOffbeatHttpClient() {
  if (!kIsWeb) return http.Client();
  return _WebCorsProxyClient();
}

bool _isSameOrigin(Uri target, Uri base) {
  return target.scheme == base.scheme &&
      target.host == base.host &&
      target.port == base.port;
}

/// Rewrites an external audio stream URL to stream cleanly via `/proxy` on Web.
String rewriteWebAudioUrl(String streamUrl, Map<String, String> headers) {
  if (!kIsWeb) return streamUrl;
  final uri = Uri.tryParse(streamUrl);
  if (uri == null || (!uri.isScheme('http') && !uri.isScheme('https'))) {
    return streamUrl;
  }
  if (_isSameOrigin(uri, Uri.base)) return streamUrl;
  final ua = headers['User-Agent'] ?? headers['user-agent'];
  return Uri.base.resolve('/proxy').replace(
    queryParameters: {
      'url': streamUrl,
      if (ua != null && ua.isNotEmpty) 'ua': ua,
    },
  ).toString();
}

class _WebCorsProxyClient extends http.BaseClient {
  _WebCorsProxyClient() : _inner = http.Client();

  final http.Client _inner;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final target = request.url;
    final needsProxy = (target.isScheme('http') || target.isScheme('https')) &&
        !_isSameOrigin(target, Uri.base);

    if (!needsProxy) {
      return _inner.send(request);
    }

    final proxiedUri = Uri.base.resolve('/proxy').replace(
      queryParameters: {'url': target.toString()},
    );

    final forwarded = http.Request(request.method, proxiedUri)
      ..followRedirects = request.followRedirects
      ..maxRedirects = request.maxRedirects
      ..persistentConnection = request.persistentConnection;
    request.headers.forEach((k, v) {
      final lower = k.toLowerCase();
      if (lower == 'user-agent') {
        forwarded.headers['X-Offbeat-UA'] = v;
      } else if (lower != 'host') {
        forwarded.headers[k] = v;
      }
    });

    if (request is http.Request) {
      forwarded.bodyBytes = request.bodyBytes;
    } else {
      forwarded.bodyBytes = await request.finalize().toBytes();
    }

    return _inner.send(forwarded);
  }

  @override
  void close() {
    _inner.close();
    super.close();
  }
}
