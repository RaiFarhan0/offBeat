import 'track.dart';

/// Origin type of a playlist in Offbeat.
enum PlaylistOrigin {
  spotify,
  custom,
  liked,
}

/// Playlist entity holding ordered track references and Spotify sync metadata.
class OffbeatPlaylist {
  const OffbeatPlaylist({
    required this.id,
    required this.name,
    this.origin = PlaylistOrigin.custom,
    this.spotifyPlaylistId,
    this.spotifyUrl,
    this.artworkUrl,
    this.tracks = const [],
    this.lastSyncedAt,
    this.pinOffline = false,
    this.folderUri,
    this.folderName,
    this.canEditItems = false,
  });

  final String id;
  final String name;
  final PlaylistOrigin origin;
  final String? spotifyPlaylistId;
  final String? spotifyUrl;
  final String? artworkUrl;
  final List<Track> tracks;
  final DateTime? lastSyncedAt;
  final bool pinOffline;
  final String? folderUri;
  final String? folderName;
  final bool canEditItems;

  int get offlineCount => tracks.where((t) => t.isOfflineReady).length;

  OffbeatPlaylist copyWith({
    String? id,
    String? name,
    PlaylistOrigin? origin,
    String? spotifyPlaylistId,
    String? spotifyUrl,
    String? artworkUrl,
    List<Track>? tracks,
    DateTime? lastSyncedAt,
    bool? pinOffline,
    String? folderUri,
    String? folderName,
    bool? canEditItems,
  }) {
    return OffbeatPlaylist(
      id: id ?? this.id,
      name: name ?? this.name,
      origin: origin ?? this.origin,
      spotifyPlaylistId: spotifyPlaylistId ?? this.spotifyPlaylistId,
      spotifyUrl: spotifyUrl ?? this.spotifyUrl,
      artworkUrl: artworkUrl ?? this.artworkUrl,
      tracks: tracks ?? this.tracks,
      lastSyncedAt: lastSyncedAt ?? this.lastSyncedAt,
      pinOffline: pinOffline ?? this.pinOffline,
      folderUri: folderUri ?? this.folderUri,
      folderName: folderName ?? this.folderName,
      canEditItems: canEditItems ?? this.canEditItems,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'name': name,
      'origin': origin.name,
      'spotifyPlaylistId': spotifyPlaylistId,
      'spotifyUrl': spotifyUrl,
      'artworkUrl': artworkUrl,
      'tracks': tracks.map((t) => t.toJson()).toList(),
      'lastSyncedAt': lastSyncedAt?.toIso8601String(),
      'pinOffline': pinOffline,
      'folderUri': folderUri,
      'folderName': folderName,
      'canEditItems': canEditItems,
    };
  }

  factory OffbeatPlaylist.fromJson(Map<String, dynamic> json) {
    final originStr = json['origin'] as String? ?? PlaylistOrigin.custom.name;
    final parsedOrigin = PlaylistOrigin.values.firstWhere(
      (e) => e.name == originStr,
      orElse: () => PlaylistOrigin.custom,
    );
    final rawTracks = json['tracks'] as List<dynamic>? ?? const [];
    return OffbeatPlaylist(
      id: json['id'] as String? ?? '',
      name: json['name'] as String? ?? 'Untitled Playlist',
      origin: parsedOrigin,
      spotifyPlaylistId: json['spotifyPlaylistId'] as String?,
      spotifyUrl: json['spotifyUrl'] as String?,
      artworkUrl: json['artworkUrl'] as String?,
      tracks: rawTracks
          .whereType<Map<String, dynamic>>()
          .map(Track.fromJson)
          .toList(),
      lastSyncedAt: json['lastSyncedAt'] != null
          ? DateTime.tryParse(json['lastSyncedAt'] as String)
          : null,
      pinOffline: json['pinOffline'] as bool? ?? false,
      folderUri: json['folderUri'] as String?,
      folderName: json['folderName'] as String?,
      canEditItems: json['canEditItems'] as bool? ?? false,
    );
  }
}
