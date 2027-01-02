/// Stub loopback OAuth server for Web builds.
class SpotifyLoopbackServer {
  static const int port = 43821;
  static const String callbackPath = '/spotify-callback';
  static const String desktopRedirectUri =
      'http://127.0.0.1:43821/spotify-callback';

  static bool get isSupported => false;

  Future<void> start({String? expectedState}) async {
    throw UnsupportedError('Loopback OAuth server is only available on desktop.');
  }

  Future<String?> waitForCode({
    Duration timeout = const Duration(minutes: 3),
  }) async =>
      null;

  Future<void> dispose() async {}
}
