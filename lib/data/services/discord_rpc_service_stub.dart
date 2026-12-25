import '../../domain/models/track.dart';

/// Web stub for Discord Rich Presence.
class DiscordRpcService {
  bool get isConnected => false;
  String? get lastError => null;

  void updateConfig({
    required bool enabled,
    required String token,
  }) {}

  void updatePresence({
    required Track? track,
    required bool isPlaying,
    required Duration position,
    required Duration duration,
  }) {}

  void dispose() {}
}
