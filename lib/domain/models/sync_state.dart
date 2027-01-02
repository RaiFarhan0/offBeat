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
      progress: (progress ?? this.progress).clamp(0.0, 1.0),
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
      handoffTrackTitle != null &&
      handoffTrackTitle!.trim().isNotEmpty;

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
    final rawDevices = json['connectedDevices'];
    final devices = rawDevices is List
        ? rawDevices
            .whereType<String>()
            .where((e) => e.trim().isNotEmpty)
            .toList()
        : const <String>['This Device'];
    final rawLast = json['lastSyncedAt'];
    return SyncDeviceState(
      accountEmail:
          json['accountEmail'] is String ? json['accountEmail'] as String : null,
      isConnected: json['isConnected'] == true,
      lastSyncedAt: rawLast is String ? DateTime.tryParse(rawLast) : null,
      connectedDevices: devices.isEmpty ? const ['This Device'] : devices,
      handoffTrackId: json['handoffTrackId'] is String
          ? json['handoffTrackId'] as String
          : null,
      handoffTrackTitle: json['handoffTrackTitle'] is String
          ? json['handoffTrackTitle'] as String
          : null,
      handoffPositionSeconds: json['handoffPositionSeconds'] is num
          ? (json['handoffPositionSeconds'] as num).toInt().clamp(0, 86400)
          : 0,
      handoffDeviceName: json['handoffDeviceName'] is String
          ? json['handoffDeviceName'] as String
          : null,
    );
  }
}
