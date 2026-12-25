/// Status of an offline download job.
enum DownloadStatus {
  queued,
  downloading,
  paused,
  completed,
  failed,
}

/// Active or completed download task item.
class DownloadTaskItem {
  const DownloadTaskItem({
    required this.trackId,
    required this.title,
    required this.artist,
    this.progress = 0.0,
    this.status = DownloadStatus.queued,
    this.errorMessage,
  });

  final String trackId;
  final String title;
  final String artist;
  final double progress;
  final DownloadStatus status;
  final String? errorMessage;

  DownloadTaskItem copyWith({
    double? progress,
    DownloadStatus? status,
    String? errorMessage,
    bool clearError = false,
  }) {
    return DownloadTaskItem(
      trackId: trackId,
      title: title,
      artist: artist,
      progress: progress ?? this.progress,
      status: status ?? this.status,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
    );
  }
}

/// Cross-device playback handoff & account sync snapshot.
class SyncDeviceState {
  const SyncDeviceState({
    this.accountEmail,
    this.isConnected = false,
    this.lastSyncedAt,
    this.connectedDevices = const ['This Device'],
    this.handoffTrackId,
    this.handoffTrackTitle,
    this.handoffPositionSeconds = 0,
    this.handoffDeviceName,
  });

  final String? accountEmail;
  final bool isConnected;
  final DateTime? lastSyncedAt;
  final List<String> connectedDevices;
  final String? handoffTrackId;
  final String? handoffTrackTitle;
  final int handoffPositionSeconds;
  final String? handoffDeviceName;

  bool get hasHandoff =>
      handoffTrackId != null &&
      handoffTrackId!.isNotEmpty &&
      handoffTrackTitle != null;

  String get formattedHandoffTime {
    final m = handoffPositionSeconds ~/ 60;
    final s = handoffPositionSeconds % 60;
    return '${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
  }

  SyncDeviceState copyWith({
    String? accountEmail,
    bool? isConnected,
    DateTime? lastSyncedAt,
    List<String>? connectedDevices,
    String? handoffTrackId,
    String? handoffTrackTitle,
    int? handoffPositionSeconds,
    String? handoffDeviceName,
  }) {
    return SyncDeviceState(
      accountEmail: accountEmail ?? this.accountEmail,
      isConnected: isConnected ?? this.isConnected,
      lastSyncedAt: lastSyncedAt ?? this.lastSyncedAt,
      connectedDevices: connectedDevices ?? this.connectedDevices,
      handoffTrackId: handoffTrackId ?? this.handoffTrackId,
      handoffTrackTitle: handoffTrackTitle ?? this.handoffTrackTitle,
      handoffPositionSeconds:
          handoffPositionSeconds ?? this.handoffPositionSeconds,
      handoffDeviceName: handoffDeviceName ?? this.handoffDeviceName,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'accountEmail': accountEmail,
      'isConnected': isConnected,
      'lastSyncedAt': lastSyncedAt?.toIso8601String(),
      'connectedDevices': connectedDevices,
      'handoffTrackId': handoffTrackId,
      'handoffTrackTitle': handoffTrackTitle,
      'handoffPositionSeconds': handoffPositionSeconds,
      'handoffDeviceName': handoffDeviceName,
    };
  }

  factory SyncDeviceState.fromJson(Map<String, dynamic> json) {
    return SyncDeviceState(
      accountEmail: json['accountEmail'] as String?,
      isConnected: json['isConnected'] as bool? ?? false,
      lastSyncedAt: json['lastSyncedAt'] != null
          ? DateTime.tryParse(json['lastSyncedAt'] as String)
          : null,
      connectedDevices: (json['connectedDevices'] as List<dynamic>?)
              ?.map((e) => e.toString())
              .toList() ??
          const ['This Device'],
      handoffTrackId: json['handoffTrackId'] as String?,
      handoffTrackTitle: json['handoffTrackTitle'] as String?,
      handoffPositionSeconds:
          (json['handoffPositionSeconds'] as num?)?.toInt() ?? 0,
      handoffDeviceName: json['handoffDeviceName'] as String?,
    );
  }
}
