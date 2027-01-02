import 'package:audio_service/audio_service.dart';
import 'package:just_audio/just_audio.dart';

import '../../domain/models/track.dart';

/// Shared singleton initialized in `main()` on Android/iOS for lock-screen & notification controls.
OffbeatAudioHandler? offbeatAudioHandler;

/// Custom `BaseAudioHandler` exposing Play/Pause, Next, Previous, Seek, and Stop directly to OS MediaSession.
class OffbeatAudioHandler extends BaseAudioHandler with SeekHandler, QueueHandler {
  Future<void> Function()? onPlayRequested;
  Future<void> Function()? onPauseRequested;
  Future<void> Function()? onSkipNextRequested;
  Future<void> Function()? onSkipPreviousRequested;
  Future<void> Function(Duration position)? onSeekRequested;
  Future<void> Function()? onStopRequested;
  Future<void> Function()? onTaskRemovedRequested;
  Future<List<MediaItem>> Function(String parentMediaId)?
      onGetChildrenRequested;
  Future<void> Function(String mediaId)? onPlayFromMediaIdRequested;
  Future<List<MediaItem>> Function(String query)? onSearchRequested;

  MediaItem toBrowseMediaItem(Track track, {String? collectionId}) {
    final prefix = collectionId != null && collectionId.isNotEmpty
        ? 'auto:track:$collectionId:'
        : 'auto:track:all:';
    return _toMediaItem(track).copyWith(
      id: '$prefix${track.id}',
      playable: true,
    );
  }

  void updateNowPlayingTrack({
    required Track? track,
    required Duration duration,
    required List<Track> queueTracks,
  }) {
    if (track == null) {
      mediaItem.add(null);
      queue.add(const <MediaItem>[]);
      return;
    }
    mediaItem.add(_toMediaItem(track, durationOverride: duration));
    if (queueTracks.isNotEmpty) {
      queue.add(queueTracks.take(40).map(_toMediaItem).toList());
    }
  }

  void updatePlayback({
    required bool playing,
    required ProcessingState processingState,
    required Duration position,
    required Duration bufferedPosition,
    required double speed,
    required int queueIndex,
    required bool hasQueue,
  }) {
    final controls = <MediaControl>[
      MediaControl.skipToPrevious,
      playing ? MediaControl.pause : MediaControl.play,
      MediaControl.skipToNext,
      MediaControl.stop,
    ];
    final maxQueueIdx = queue.value.isNotEmpty ? queue.value.length - 1 : 0;
    final clampedQueueIndex =
        hasQueue && queueIndex >= 0 ? queueIndex.clamp(0, maxQueueIdx) : null;
    playbackState.add(
      playbackState.value.copyWith(
        controls: controls,
        systemActions: const {
          MediaAction.seek,
          MediaAction.seekForward,
          MediaAction.seekBackward,
          MediaAction.skipToNext,
          MediaAction.skipToPrevious,
          MediaAction.playPause,
        },
        androidCompactActionIndices: const [0, 1, 2],
        processingState: switch (processingState) {
          ProcessingState.idle => AudioProcessingState.idle,
          ProcessingState.loading => AudioProcessingState.loading,
          ProcessingState.buffering => AudioProcessingState.buffering,
          ProcessingState.ready => AudioProcessingState.ready,
          ProcessingState.completed => AudioProcessingState.completed,
        },
        playing: playing,
        updatePosition: position,
        bufferedPosition: bufferedPosition,
        speed: speed,
        queueIndex: clampedQueueIndex,
      ),
    );
  }

  MediaItem _toMediaItem(Track track, {Duration? durationOverride}) {
    final art = track.artworkUrl;
    final dur = (durationOverride != null && durationOverride > Duration.zero)
        ? durationOverride
        : (track.durationSeconds > 0
            ? Duration(seconds: track.durationSeconds)
            : null);
    return MediaItem(
      id: track.id,
      title: track.displayTitle,
      artist: track.artist,
      album: track.album.isNotEmpty ? track.album : 'offBeat',
      duration: dur,
      artUri: (art != null && art.startsWith('http')) ? Uri.tryParse(art) : null,
    );
  }

  @override
  Future<void> play() => onPlayRequested?.call() ?? Future.value();

  @override
  Future<void> pause() => onPauseRequested?.call() ?? Future.value();

  @override
  Future<void> skipToNext() => onSkipNextRequested?.call() ?? Future.value();

  @override
  Future<void> skipToPrevious() => onSkipPreviousRequested?.call() ?? Future.value();

  @override
  Future<void> seek(Duration position) => onSeekRequested?.call(position) ?? Future.value();

  @override
  Future<void> stop() async {
    await onStopRequested?.call();
    await super.stop();
  }

  @override
  Future<List<MediaItem>> getChildren(
    String parentMediaId, [
    Map<String, dynamic>? options,
  ]) async {
    final cb = onGetChildrenRequested;
    if (cb == null) return const <MediaItem>[];
    return cb(parentMediaId);
  }

  @override
  Future<void> playFromMediaId(
    String mediaId, [
    Map<String, dynamic>? extras,
  ]) async {
    await onPlayFromMediaIdRequested?.call(mediaId);
  }

  @override
  Future<List<MediaItem>> search(
    String query, [
    Map<String, dynamic>? extras,
  ]) async {
    final cb = onSearchRequested;
    if (cb == null) return const <MediaItem>[];
    return cb(query);
  }

  @override
  Future<void> onTaskRemoved() async {
    await onTaskRemovedRequested?.call();
    await super.onTaskRemoved();
  }
}
