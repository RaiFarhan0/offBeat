/// Source origin for how a track is played or stored.
enum TrackSourceType {
  ytStream,
  offline,
  local,
}

/// Repeat mode for active playback queue.
enum OffbeatRepeatMode { off, all, one }

/// Audio quality preference for streaming and offline downloads.
enum AudioQualityTier {
  low(kbps: 64, label: '64k Data Saver'),
  medium(kbps: 128, label: '128k Balanced'),
  high(kbps: 160, label: 'High (Opus 48kHz)');

  const AudioQualityTier({required this.kbps, required this.label});

  final int kbps;
  final String label;
}

/// Candidate YouTube Music match shown in the "Switch Source" sheet.
class TrackSourceCandidate {
  const TrackSourceCandidate({
    required this.videoId,
    required this.title,
    required this.channelName,
    required this.durationSeconds,
    this.thumbnailUrl,
    this.isOfficialAudio = false,
    this.matchScore = 0,
  });

  final String videoId;
  final String title;
  final String channelName;
  final int durationSeconds;
  final String? thumbnailUrl;
  final bool isOfficialAudio;
  final int matchScore;

  String get formattedDuration {
    final m = durationSeconds ~/ 60;
    final s = durationSeconds % 60;
    return '${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
  }
}

/// Core immutable track entity shared across Spotify imports, YT streams, and local files.
class Track {
  const Track({
    required this.id,
    required this.title,
    required this.artist,
    this.album = '',
    this.durationSeconds = 0,
    this.artworkUrl,
    this.youtubeVideoId,
    this.spotifyTrackId,
    this.localPath,
    this.sourceType = TrackSourceType.ytStream,
    this.codecLabel = 'OPUS',
    this.bitrateKbps = 128,
    this.fileSizeBytes = 0,
    this.isLiked = false,
    this.cachedLyricsLrc,
    this.spotifyItemUid,
    this.addedAtIso,
  });

  final String id;
  final String title;
  final String artist;
  final String album;
  final int durationSeconds;
  final String? artworkUrl;
  final String? youtubeVideoId;
  final String? spotifyTrackId;
  final String? localPath;
  final TrackSourceType sourceType;
  final String codecLabel;
  final int bitrateKbps;
  final int fileSizeBytes;
  final bool isLiked;
  final String? cachedLyricsLrc;
  final String? spotifyItemUid;
  final String? addedAtIso;

  bool get isOfflineReady =>
      (sourceType == TrackSourceType.offline ||
          sourceType == TrackSourceType.local) &&
      localPath != null &&
      localPath!.isNotEmpty;

  String get formattedDuration {
    if (durationSeconds <= 0) return '00:00';
    final m = durationSeconds ~/ 60;
    final s = durationSeconds % 60;
    return '${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
  }

  String get sourceBadgeLabel {
    if (sourceType == TrackSourceType.offline) {
      return isOfflineReady ? 'Offline ✓' : 'YT ${bitrateKbps}k';
    }
    return switch (sourceType) {
      TrackSourceType.offline => 'Offline ✓',
      TrackSourceType.local => 'Local $codecLabel',
      TrackSourceType.ytStream => 'YT ${bitrateKbps}k',
    };
  }

  String get displayTitle => cleanTitleForDisplay(title, artist);

  /// Cleans noise tags (e.g. `(Official Audio)`, `[Lyrics]`) and a leading
  /// `Artist - ` prefix only when it matches [artist], without altering stored metadata.
  static String cleanTitleForDisplay(String rawTitle, String artist) {
    var cleaned = rawTitle
        .replaceAll(
          RegExp(
            r'\s*[\(\[]\s*(?:official(?:\s+(?:music|lyric|lyrics|hd|4k|full))?(?:\s+(?:audio|video|visualizer|visualiser|m/?v)(?:\s*/\s*(?:audio|video))?)?|lyric(?:s)?(?:\s+video)?|audio(?:\s+only)?|music\s+video|video|visualizer|visualiser|full\s+(?:song|audio|video)|prod\.?\b[^\)\]]*|m/?v|hd|hq|4k|8k|1080p|remastered(?:\s+\d{4})?)\s*[\)\]]',
            caseSensitive: false,
          ),
          '',
        )
        .replaceAll(RegExp(r'\s*\|\s*.*$'), '')
        .replaceAll(RegExp(r'\s{2,}'), ' ')
        .trim();

    final sepMatch = RegExp(r'\s+[-–—]\s+').firstMatch(cleaned);
    if (sepMatch != null && sepMatch.start > 0) {
      final prefix = cleaned.substring(0, sepMatch.start).trim();
      final remainder = cleaned.substring(sepMatch.end).trim();
      if (remainder.isNotEmpty && _prefixMatchesArtist(prefix, artist)) {
        cleaned = remainder;
      }
    }

    return cleaned.isNotEmpty ? cleaned : rawTitle.trim();
  }

  static bool _prefixMatchesArtist(String prefix, String artist) {
    final pNorm = _normalizeArtistText(prefix);
    final aNorm = _normalizeArtistText(artist);
    if (pNorm.isEmpty || aNorm.isEmpty) return false;
    if (pNorm == aNorm) return true;

    final pTokens = _splitArtistTokens(prefix);
    final aTokens = _splitArtistTokens(artist);
    if (pTokens.isEmpty || aTokens.isEmpty) return false;
    if (aTokens.length == 1) return pTokens.first == aTokens.first;
    return pTokens.every(aTokens.contains);
  }

  static String _normalizeArtistText(String input) {
    return input
        .toLowerCase()
        .replaceAll(RegExp(r'[^\p{L}\p{N}\s]', unicode: true), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }

  static Set<String> _splitArtistTokens(String input) {
    return input
        .split(RegExp(r'\s*(?:,|&|/|\bx\b|\band\b|\bfeat\.?\b|\bft\.?\b)\s*', caseSensitive: false))
        .map(_normalizeArtistText)
        .where((t) => t.isNotEmpty)
        .toSet();
  }

  String get initials {
    final parts = title.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
    if (parts.isEmpty) return 'OB';
    String firstChar(String s) {
      final it = s.runes.iterator;
      return it.moveNext() ? String.fromCharCode(it.current) : '';
    }
    if (parts.length == 1) {
      final runes = parts.first.runes.take(2).toList();
      return String.fromCharCodes(runes).toUpperCase();
    }
    return (firstChar(parts[0]) + firstChar(parts[1])).toUpperCase();
  }

  Track copyWith({
    String? id,
    String? title,
    String? artist,
    String? album,
    int? durationSeconds,
    String? artworkUrl,
    bool clearArtworkUrl = false,
    String? youtubeVideoId,
    bool clearYoutubeVideoId = false,
    String? spotifyTrackId,
    bool clearSpotifyTrackId = false,
    String? localPath,
    TrackSourceType? sourceType,
    String? codecLabel,
    int? bitrateKbps,
    int? fileSizeBytes,
    bool? isLiked,
    String? cachedLyricsLrc,
    bool clearCachedLyricsLrc = false,
    String? spotifyItemUid,
    bool clearSpotifyItemUid = false,
    String? addedAtIso,
    bool clearAddedAtIso = false,
    bool clearLocalPath = false,
  }) {
    return Track(
      id: id ?? this.id,
      title: title ?? this.title,
      artist: artist ?? this.artist,
      album: album ?? this.album,
      durationSeconds: durationSeconds ?? this.durationSeconds,
      artworkUrl: clearArtworkUrl ? null : (artworkUrl ?? this.artworkUrl),
      youtubeVideoId:
          clearYoutubeVideoId ? null : (youtubeVideoId ?? this.youtubeVideoId),
      spotifyTrackId:
          clearSpotifyTrackId ? null : (spotifyTrackId ?? this.spotifyTrackId),
      localPath: clearLocalPath ? null : (localPath ?? this.localPath),
      sourceType: sourceType ?? this.sourceType,
      codecLabel: codecLabel ?? this.codecLabel,
      bitrateKbps: bitrateKbps ?? this.bitrateKbps,
      fileSizeBytes: fileSizeBytes ?? this.fileSizeBytes,
      isLiked: isLiked ?? this.isLiked,
      cachedLyricsLrc:
          clearCachedLyricsLrc ? null : (cachedLyricsLrc ?? this.cachedLyricsLrc),
      spotifyItemUid:
          clearSpotifyItemUid ? null : (spotifyItemUid ?? this.spotifyItemUid),
      addedAtIso: clearAddedAtIso ? null : (addedAtIso ?? this.addedAtIso),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'title': title,
      'artist': artist,
      'album': album,
      'durationSeconds': durationSeconds,
      'artworkUrl': artworkUrl,
      'youtubeVideoId': youtubeVideoId,
      'spotifyTrackId': spotifyTrackId,
      'localPath': localPath,
      'sourceType': sourceType.name,
      'codecLabel': codecLabel,
      'bitrateKbps': bitrateKbps,
      'fileSizeBytes': fileSizeBytes,
      'isLiked': isLiked,
      'cachedLyricsLrc': cachedLyricsLrc,
      'spotifyItemUid': spotifyItemUid,
      'addedAtIso': addedAtIso,
    };
  }

  factory Track.fromJson(Map<String, dynamic> json) {
    final sourceStr = json['sourceType'] is String
        ? json['sourceType'] as String
        : TrackSourceType.ytStream.name;
    final parsedSource = TrackSourceType.values.firstWhere(
      (e) => e.name == sourceStr,
      orElse: () => TrackSourceType.ytStream,
    );
    String? strOrNull(Object? v) => v is String ? v : null;
    int intOrDefault(Object? v, int fallback) => v is num ? v.toInt() : fallback;
    return Track(
      id: strOrNull(json['id']) ?? '',
      title: strOrNull(json['title']) ?? 'Unknown Track',
      artist: strOrNull(json['artist']) ?? 'Unknown Artist',
      album: strOrNull(json['album']) ?? '',
      durationSeconds: intOrDefault(json['durationSeconds'], 0).clamp(0, 86400 * 7),
      artworkUrl: strOrNull(json['artworkUrl']),
      youtubeVideoId: strOrNull(json['youtubeVideoId']),
      spotifyTrackId: strOrNull(json['spotifyTrackId']),
      localPath: strOrNull(json['localPath']),
      sourceType: parsedSource,
      codecLabel: strOrNull(json['codecLabel']) ?? 'OPUS',
      bitrateKbps: intOrDefault(json['bitrateKbps'], 128).clamp(0, 10000),
      fileSizeBytes: intOrDefault(json['fileSizeBytes'], 0).clamp(0, 1 << 40),
      isLiked: json['isLiked'] == true,
      cachedLyricsLrc: strOrNull(json['cachedLyricsLrc']),
      spotifyItemUid: strOrNull(json['spotifyItemUid']),
      addedAtIso: strOrNull(json['addedAtIso']),
    );
  }
}
