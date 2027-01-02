import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/rendering.dart';

import '../../../data/services/music_metadata_service.dart';
import '../../../data/services/youtube_music_service.dart';
import '../../../domain/models/sync_state.dart';
import '../../../domain/models/track.dart';
import '../../core/motion_widgets.dart';
import '../../core/offbeat_theme.dart';
import '../../view_models/audio_player_viewmodel.dart';
import '../../view_models/library_viewmodel.dart';
import '../discovery/album_detail_screen.dart';
import '../discovery/artist_profile_screen.dart';
import '../discovery/share_card_sheet.dart';
import '../library/add_to_playlist_sheet.dart';

/// Full-screen mobile Now Playing deck with spring swipe-down dismiss and ambient gradient.
class NowPlayingScreen extends StatefulWidget {
  const NowPlayingScreen({
    super.key,
    required this.player,
    required this.library,
    this.metadata,
  });

  final AudioPlayerViewModel player;
  final LibraryViewModel library;
  final MusicMetadataService? metadata;

  @override
  State<NowPlayingScreen> createState() => _NowPlayingScreenState();
}

class _NowPlayingScreenState extends State<NowPlayingScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _dragCtrl;
  bool _dismissing = false;

  @override
  void initState() {
    super.initState();
    _dragCtrl = AnimationController.unbounded(vsync: this, value: 0.0);
  }

  @override
  void dispose() {
    _dragCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final grad = widget.player.dynamicGradientColors;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final screenH = MediaQuery.sizeOf(context).height;

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: GestureDetector(
        onVerticalDragStart: (_) {
          if (!_dismissing) _dragCtrl.stop();
        },
        onVerticalDragUpdate: (details) {
          if (_dismissing) return;
          final next = (_dragCtrl.value + details.delta.dy).clamp(0.0, screenH);
          _dragCtrl.value = next;
        },
        onVerticalDragEnd: (details) {
          if (_dismissing) return;
          final vy = details.primaryVelocity ?? 0.0;
          if (_dragCtrl.value > 96 || vy > 650) {
            _dismissing = true;
            OffbeatMotion.animateSpring(
              _dragCtrl,
              target: screenH,
              velocity: vy,
              spring: OffbeatMotion.sheetSpring,
              reduceMotion: OffbeatMotion.reduceMotion(context),
            ).whenComplete(() {
              if (mounted && ModalRoute.of(context)?.isCurrent == true) {
                Navigator.of(context).pop();
              }
            });
            return;
          }
          OffbeatMotion.animateSpring(
            _dragCtrl,
            target: 0.0,
            velocity: vy,
            spring: OffbeatMotion.sheetSpring,
            reduceMotion: OffbeatMotion.reduceMotion(context),
          );
        },
        onVerticalDragCancel: () {
          if (_dismissing) return;
          OffbeatMotion.animateSpring(
            _dragCtrl,
            target: 0.0,
            spring: OffbeatMotion.sheetSpring,
            reduceMotion: OffbeatMotion.reduceMotion(context),
          );
        },
        child: AnimatedBuilder(
          animation: _dragCtrl,
          builder: (context, child) {
            final dy = _dragCtrl.value.clamp(0.0, screenH);
            return Transform.translate(
              offset: Offset(0, dy),
              child: child,
            );
          },
          child: ClipRRect(
            borderRadius: BorderRadius.circular(24),
            child: Stack(
              fit: StackFit.expand,
              children: [
                OffbeatAmbientGradient(
                  primary: grad?.primary ?? p.accent,
                  secondary: grad?.secondary ?? p.tertiary,
                  baseSurface: p.canvas,
                  isDark: isDark,
                ),
                SafeArea(
                  child: NowPlayingPanel(
                    player: widget.player,
                    library: widget.library,
                    metadata: widget.metadata,
                    isDesktopPane: false,
                    showAmbientBackground: false,
                    onBack: () => Navigator.of(context).pop(),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Reusable Current Track deck shared between Mobile NowPlayingScreen and Desktop Right Pane.
class NowPlayingPanel extends StatelessWidget {
  const NowPlayingPanel({
    super.key,
    required this.player,
    required this.library,
    required this.isDesktopPane,
    this.metadata,
    this.onBack,
    this.artworkOpacity = 1.0,
    this.showAmbientBackground = true,
  });

  final AudioPlayerViewModel player;
  final LibraryViewModel library;
  final bool isDesktopPane;
  final MusicMetadataService? metadata;
  final VoidCallback? onBack;
  final double artworkOpacity;
  final bool showAmbientBackground;

  String _fmt(Duration d) {
    final totalSec = d.inSeconds.clamp(0, 86400);
    final m = totalSec ~/ 60;
    final s = totalSec % 60;
    return '${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final track = player.currentTrack;

    if (track == null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 88,
                height: 88,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: p.card,
                  border: Border.all(color: p.border),
                ),
                child: Icon(Icons.graphic_eq_rounded, size: 34, color: p.mutedInk),
              ),
              const SizedBox(height: 16),
              Text(
                'No Track Playing',
                style: TextStyle(color: p.ink, fontSize: 16, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 6),
              Text(
                'Pick any track from your crate or search YouTube Music.',
                textAlign: TextAlign.center,
                style: TextStyle(color: p.mutedInk, fontSize: 12.5),
              ),
            ],
          ),
        ),
      );
    }

    final downloadTask = library.downloadTasks
        .cast<DownloadTaskItem?>()
        .firstWhere((d) => d?.trackId == track.id, orElse: () => null);
    final isDownloading = downloadTask?.status == DownloadStatus.downloading;
    final lyrics = player.lyrics;
    final badgeText = switch (track.sourceType) {
      TrackSourceType.offline =>
        'Offline ✓ • ${track.codecLabel} • ${track.bitrateKbps}k',
      TrackSourceType.local =>
        'Local • ${track.codecLabel} • ${track.bitrateKbps}k',
      TrackSourceType.ytStream =>
        'YT • ${track.codecLabel} • ${track.bitrateKbps}k',
    };

    return LayoutBuilder(
      builder: (context, constraints) {
        final compactDesktop = isDesktopPane && constraints.maxHeight < 760;
        final hPad = isDesktopPane
            ? OffbeatDesign.space24
            : (constraints.maxWidth * 0.075).clamp(20.0, 36.0);
        final vPad = compactDesktop ? OffbeatDesign.space8 : OffbeatDesign.space16;
        final contentWidth = (constraints.maxWidth - hPad * 2).clamp(120.0, 420.0);
        final artSize = !isDesktopPane
            ? (constraints.maxHeight < 740
                ? (constraints.maxHeight * 0.30).clamp(160.0, contentWidth)
                : contentWidth)
            : (constraints.maxHeight - 448.0)
                .clamp(132.0, 280.0)
                .clamp(120.0, contentWidth);
        final artRadius = isDesktopPane ? 16.0 : 20.0;
        final minHeight =
            (constraints.maxHeight - (vPad * 2)).clamp(0.0, double.infinity);

        final dspLabel = (player.equalizerEnabled || player.playbackSpeed != 1.0)
            ? 'DSP ${player.playbackSpeed.toStringAsFixed(2).replaceFirst(RegExp(r'\.?0+$'), '')}x'
            : 'DSP (EQ & Speed)';
        final sleepRemaining = player.sleepRemaining;
        final sleepLabel = player.sleepAfterCurrentTrack
            ? 'Sleep (End Track)'
            : (sleepRemaining != null
                ? (sleepRemaining.inSeconds < 60
                    ? 'Sleep (${sleepRemaining.inSeconds.clamp(1, 59)}s)'
                    : 'Sleep (${sleepRemaining.inMinutes}m)')
                : 'Sleep Timer');

        final grad = player.dynamicGradientColors;
        final isDark = Theme.of(context).brightness == Brightness.dark;
        final scrollContent = SingleChildScrollView(
          physics: OffbeatMotion.scrollPhysics(context, isDesktop: isDesktopPane),
          padding: EdgeInsets.symmetric(horizontal: hPad, vertical: vPad),
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: minHeight),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                // Top Header Bar (+ mobile timestamp)
                Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      mainAxisAlignment: isDesktopPane
                          ? MainAxisAlignment.end
                          : MainAxisAlignment.spaceBetween,
                      children: [
                        if (!isDesktopPane) ...[
                          IconButton.filledTonal(
                            tooltip: 'Back',
                            onPressed: onBack,
                            style: IconButton.styleFrom(
                              backgroundColor: p.secondary,
                              foregroundColor: p.ink,
                              minimumSize: const Size(48, 48),
                            ),
                            icon: const Icon(Icons.chevron_left_rounded),
                          ),
                          Text(
                            'Now Playing',
                            style: TextStyle(
                              color: p.ink,
                              fontSize: 13.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                        if (!isDesktopPane)
                          const SizedBox(width: 48)
                        else
                          PopupMenuButton<String>(
                            tooltip: 'More options',
                            icon: Icon(
                              Icons.more_horiz_rounded,
                              color: p.ink,
                            ),
                            style: IconButton.styleFrom(
                              backgroundColor: p.secondary,
                              foregroundColor: p.ink,
                            ),
                            onSelected: (value) {
                              switch (value) {
                                case 'switch_source':
                                  _openSwitchSourceSheet(context, track);
                                case 'dsp':
                                  _openDspSheet(context);
                                case 'album':
                                  _openAlbumView(context, track);
                                case 'share':
                                  showShareCardSheet(
                                    context,
                                    title: track.title,
                                    subtitle: track.artist,
                                    artworkUrl: track.artworkUrl,
                                    track: track,
                                    tagLabel: 'NOW PLAYING',
                                  );
                                case 'sleep':
                                  _openSleepTimerSheet(context);
                              }
                            },
                            itemBuilder: (_) => [
                              PopupMenuItem<String>(
                                enabled: false,
                                height: 36,
                                child: Text(
                                  player.isUsbDacConnected
                                      ? '$badgeText • USB DAC'
                                      : badgeText,
                                  style: TextStyle(
                                    color: p.mutedInk,
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                              const PopupMenuDivider(height: 8),
                              PopupMenuItem<String>(
                                value: 'switch_source',
                                child: Row(
                                  children: [
                                    Icon(Icons.swap_horiz_rounded, size: 18, color: p.ink),
                                    const SizedBox(width: 12),
                                    Text('Switch Source', style: TextStyle(color: p.ink, fontSize: 13)),
                                  ],
                                ),
                              ),
                              PopupMenuItem<String>(
                                value: 'dsp',
                                child: Row(
                                  children: [
                                    Icon(Icons.graphic_eq_rounded, size: 18, color: p.ink),
                                    const SizedBox(width: 12),
                                    Text(dspLabel, style: TextStyle(color: p.ink, fontSize: 13)),
                                  ],
                                ),
                              ),
                              PopupMenuItem<String>(
                                value: 'album',
                                child: Row(
                                  children: [
                                    Icon(Icons.album_outlined, size: 18, color: p.ink),
                                    const SizedBox(width: 12),
                                    Text('Album', style: TextStyle(color: p.ink, fontSize: 13)),
                                  ],
                                ),
                              ),
                              PopupMenuItem<String>(
                                value: 'share',
                                child: Row(
                                  children: [
                                    Icon(Icons.ios_share_rounded, size: 18, color: p.ink),
                                    const SizedBox(width: 12),
                                    Text('Share', style: TextStyle(color: p.ink, fontSize: 13)),
                                  ],
                                ),
                              ),
                              PopupMenuItem<String>(
                                value: 'sleep',
                                child: Row(
                                  children: [
                                    Icon(Icons.bedtime_outlined, size: 18, color: p.ink),
                                    const SizedBox(width: 12),
                                    Text(sleepLabel, style: TextStyle(color: p.ink, fontSize: 13)),
                                  ],
                                ),
                              ),
                            ],
                          ),
                      ],
                    ),

                    if (player.playbackError != null) ...[
                      const SizedBox(height: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                        decoration: BoxDecoration(
                          color: p.secondary,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: p.accent.withValues(alpha: 0.25),
                          ),
                        ),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              player.playbackError!,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              textAlign: TextAlign.center,
                              style: TextStyle(color: p.ink, fontSize: 11.5),
                            ),
                            const SizedBox(height: 6),
                            Wrap(
                              spacing: 8,
                              runSpacing: 4,
                              alignment: WrapAlignment.center,
                              children: [
                                InkWell(
                                  borderRadius: BorderRadius.circular(999),
                                  onTap: () => player.retryCurrentTrack(),
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                      vertical: 4,
                                    ),
                                    child: Text(
                                      'Retry',
                                      style: TextStyle(
                                        color: p.accent,
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                ),
                                InkWell(
                                  borderRadius: BorderRadius.circular(999),
                                  onTap: () => _openSwitchSourceSheet(context, track),
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                      vertical: 4,
                                    ),
                                    child: Text(
                                      'Switch Source',
                                      style: TextStyle(
                                        color: p.mutedInk,
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ],
                  ],
                ),

          SizedBox(height: compactDesktop ? 8 : 16),

          // Large Rounded-Square Artwork (scales 1.0 playing -> 0.85 paused via spring)
          Opacity(
            opacity: artworkOpacity.clamp(0.0, 1.0),
            child: _ScaledArtworkCard(
              size: artSize,
              borderRadius: artRadius,
              isPlaying: player.isPlaying,
              child: AnimatedSwitcher(
                duration: OffbeatMotion.reduceMotion(context)
                    ? Duration.zero
                    : OffbeatMotion.transition,
                switchInCurve: OffbeatMotion.curve,
                switchOutCurve: OffbeatMotion.curve,
                child: Stack(
                  key: ValueKey('np_art_${track.id}'),
                  fit: StackFit.expand,
                  children: [
                    OffbeatArtwork(
                      track: track,
                      size: artSize,
                      borderRadius: artRadius,
                    ),
                    if (player.isLoadingTrack)
                      Container(
                        color: p.card.withValues(alpha: 0.65),
                        alignment: Alignment.center,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: p.ink,
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),

          SizedBox(height: compactDesktop ? 10 : 20),

          // Title / Artist + Like Row, Seek Bar, Transport Controls & Desktop Volume
          Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
          // Title & Artist (left) + Heart Like button (right)
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                child: AnimatedSwitcher(
                  duration: OffbeatMotion.reduceMotion(context)
                      ? Duration.zero
                      : OffbeatMotion.transition,
                  switchInCurve: OffbeatMotion.curve,
                  switchOutCurve: OffbeatMotion.curve,
                  child: SizedBox(
                    key: ValueKey('np_meta_${track.id}'),
                    width: double.infinity,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          track.displayTitle.toUpperCase(),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.left,
                          style: TextStyle(
                            color: p.ink,
                            fontSize: compactDesktop ? 16.5 : 20,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -0.3,
                            height: 1.15,
                          ),
                        ),
                        const SizedBox(height: 4),
                        GestureDetector(
                          onTap: () => _openArtistProfile(context, track.artist),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Flexible(
                                child: Text(
                                  track.artist,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: p.accent,
                                    fontSize: compactDesktop ? 12.5 : 14,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 2),
                              Icon(Icons.chevron_right_rounded, size: 16, color: p.accent),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              OffbeatHeartPopButton(
                isLiked: track.isLiked,
                onPressed: () => library.toggleLike(track),
                backgroundColor:
                    track.isLiked ? p.primaryContainer : Colors.transparent,
                foregroundColor: track.isLiked ? p.onPrimaryContainer : p.ink,
                size: 22,
              ),
            ],
          ),

          SizedBox(height: compactDesktop ? 8 : 16),

          // Horizontal Scrub Seek Bar + Elapsed / Total Time
          _PlayerSeekBar(
            player: player,
            formatDuration: _fmt,
            accentColor: p.accent,
            trackColor:
                Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.25),
            inkColor: p.ink,
            mutedColor: p.mutedInk,
          ),

          SizedBox(height: compactDesktop ? 6 : 12),

          // Tactile Transport Controls
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                IconButton(
                  onPressed: player.cycleRepeatMode,
                  tooltip: 'Repeat: ${player.repeatMode.name}',
                  visualDensity: isDesktopPane ? VisualDensity.compact : VisualDensity.standard,
                  icon: Icon(
                    player.repeatMode == OffbeatRepeatMode.one
                        ? Icons.repeat_one_rounded
                        : Icons.repeat_rounded,
                    size: 20,
                    color: player.repeatMode == OffbeatRepeatMode.off ? p.mutedInk : p.ink,
                  ),
                ),
                const SizedBox(width: 8),
                IconButton(
                  tooltip: 'Previous track',
                  onPressed: player.skipPrevious,
                  visualDensity: isDesktopPane ? VisualDensity.compact : VisualDensity.standard,
                  icon: Icon(Icons.skip_previous_rounded, size: 28, color: p.ink),
                ),
                const SizedBox(width: 8),
                Semantics(
                  button: true,
                  label: player.isPlaying ? 'Pause' : 'Play',
                  child: OffbeatTapScale(
                    onTap: player.togglePlayPause,
                    child: Container(
                      width: compactDesktop ? 56 : 64,
                      height: compactDesktop ? 56 : 64,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(
                          player.isPlaying ? 20 : 32,
                        ),
                        color: p.accent,
                      ),
                      child: Center(
                        child: OffbeatPlayPauseIcon(
                          isPlaying: player.isPlaying,
                          color: p.onAccent,
                          size: compactDesktop ? 28 : 32,
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                IconButton(
                  tooltip: 'Next track',
                  onPressed: player.skipNext,
                  visualDensity: isDesktopPane ? VisualDensity.compact : VisualDensity.standard,
                  icon: Icon(Icons.skip_next_rounded, size: 28, color: p.ink),
                ),
                const SizedBox(width: 8),
                IconButton(
                  onPressed: player.toggleShuffle,
                  tooltip: 'Shuffle',
                  visualDensity: isDesktopPane ? VisualDensity.compact : VisualDensity.standard,
                  icon: Icon(
                    Icons.shuffle_rounded,
                    size: 20,
                    color: player.shuffle ? p.ink : p.mutedInk,
                  ),
                ),
              ],
            ),
          ),

          if (isDesktopPane) ...[
            const SizedBox(height: 2),
            Row(
              children: [
                IconButton(
                  onPressed: player.toggleMute,
                  tooltip: 'Mute (M)',
                  visualDensity: VisualDensity.compact,
                  icon: Icon(
                    player.isMuted || player.volume == 0
                        ? Icons.volume_off_rounded
                        : Icons.volume_up_rounded,
                    size: 18,
                    color: player.isMuted ? p.accent : p.mutedInk,
                  ),
                ),
                Expanded(
                  child: SliderTheme(
                    data: SliderTheme.of(context).copyWith(
                      trackHeight: 2.5,
                      thumbShape: const RoundSliderThumbShape(
                        enabledThumbRadius: 5.5,
                      ),
                    ),
                    child: Slider(
                      value: player.isMuted ? 0.0 : player.volume,
                      min: 0.0,
                      max: 1.0,
                      activeColor: p.accent,
                      inactiveColor: p.secondary,
                      onChanged: player.setVolume,
                    ),
                  ),
                ),
                SizedBox(
                  width: 34,
                  child: Text(
                    '${((player.isMuted ? 0 : player.volume) * 100).round()}%',
                    textAlign: TextAlign.end,
                    style: TextStyle(color: p.mutedInk, fontSize: 10.5),
                  ),
                ),
              ],
            ),
          ],
            ],
          ),

          SizedBox(height: compactDesktop ? 8 : 14),

          // Musicaholic Utility Pills + Inline Lyrics Preview
          Column(
            mainAxisSize: MainAxisSize.min,
            children: [

          // Utility Pills
          if (isDesktopPane)
            Wrap(
              spacing: 8,
              runSpacing: 8,
              alignment: WrapAlignment.center,
              children: [
                _UtilityPill(
                  label: 'Queue (${player.queue.length})',
                  onTap: () => _openQueueSheet(context),
                ),
                _UtilityPill(
                  label: 'Add to Playlist',
                  onTap: () => showAddToPlaylistSheet(
                    context,
                    library: library,
                    track: track,
                  ),
                ),
                _UtilityPill(
                  label: track.isOfflineReady
                      ? 'Saved ✓'
                      : (isDownloading
                          ? '${(downloadTask!.progress * 100).round()}%'
                          : 'Save Offline'),
                  filled: track.isOfflineReady,
                  onTap: track.isOfflineReady || isDownloading
                      ? null
                      : () => library.downloadTrack(track),
                ),
              ],
            )
          else
            Row(
              children: [
                Expanded(
                  child: _UtilityPill(
                    label: 'Queue',
                    expand: true,
                    onTap: () => _openQueueSheet(context),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _UtilityPill(
                    label: '+ Playlist',
                    expand: true,
                    onTap: () => showAddToPlaylistSheet(
                      context,
                      library: library,
                      track: track,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _UtilityPill(
                    label: track.isOfflineReady
                        ? 'Saved'
                        : (isDownloading
                            ? '${(downloadTask!.progress * 100).round()}%'
                            : 'Save'),
                    filled: track.isOfflineReady,
                    expand: true,
                    onTap: track.isOfflineReady || isDownloading
                        ? null
                        : () => library.downloadTrack(track),
                  ),
                ),
                const SizedBox(width: 8),
                Material(
                  color: p.secondary,
                  shape: const StadiumBorder(),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: () => _openMobileMoreSheet(
                      context,
                      track,
                      dspLabel: dspLabel,
                      sleepLabel: sleepLabel,
                    ),
                    child: Semantics(
                      button: true,
                      label: 'More options',
                      child: Tooltip(
                        message: 'More options',
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 6,
                          ),
                          child: Icon(
                            Icons.more_horiz_rounded,
                            size: 18,
                            color: p.ink,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),

          SizedBox(height: compactDesktop ? 8 : 16),

          // Inline Lyrics Preview + Expand Button (M3 Tonal Surface Card)
          Material(
            color: p.card,
            borderRadius: BorderRadius.circular(20),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: lyrics.isEmpty ? null : () => _openFullLyricsSheet(context),
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          'Lyrics',
                          style: TextStyle(
                            color: p.ink,
                            fontSize: 13.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        if (lyrics.isNotEmpty)
                          Icon(Icons.open_in_full_rounded, size: 15, color: p.mutedInk),
                      ],
                    ),
                    const SizedBox(height: 8),
                    if (lyrics.isEmpty)
                      Center(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 8),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.lyrics_outlined,
                                size: 22,
                                color: p.mutedInk,
                              ),
                              const SizedBox(height: 8),
                              Text(
                                'No lyrics found',
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  color: p.mutedInk,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ],
                          ),
                        ),
                      )
                    else
                      RepaintBoundary(
                        child: ValueListenableBuilder<int>(
                          valueListenable: player.activeLyricIndexNotifier,
                          builder: (context, activeIdx, _) {
                            final safeActive = activeIdx.clamp(0, lyrics.length - 1);
                            final start = (safeActive - 1).clamp(
                              0,
                              (lyrics.length - 4).clamp(0, lyrics.length),
                            );
                            final end = (start + 4).clamp(0, lyrics.length);
                            final reduce = OffbeatMotion.reduceMotion(context);
                            final dur = reduce ? Duration.zero : OffbeatMotion.transition;
                            return Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                for (var i = start; i < end; i++)
                                  Padding(
                                    padding: const EdgeInsets.only(bottom: OffbeatDesign.space4),
                                    child: AnimatedOpacity(
                                      duration: dur,
                                      curve: OffbeatMotion.curve,
                                      opacity: i == safeActive ? 1.0 : 0.36,
                                      child: AnimatedScale(
                                        duration: dur,
                                        curve: OffbeatMotion.curve,
                                        alignment: Alignment.centerLeft,
                                        scale: i == safeActive ? 1.0 : 0.94,
                                        child: Text(
                                          lyrics[i].text,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            color: i == safeActive ? p.ink : p.mutedInk,
                                            fontSize: 13,
                                            height: 1.35,
                                            fontWeight: i == safeActive
                                                ? FontWeight.w700
                                                : FontWeight.w500,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                              ],
                            );
                          },
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
            ],
          ),
              ],
            ),
          ),
        );
        if (!showAmbientBackground) return scrollContent;
        return Stack(
          fit: StackFit.expand,
          children: [
            OffbeatAmbientGradient(
              primary: grad?.primary ?? p.accent,
              secondary: grad?.secondary ?? p.tertiary,
              baseSurface: isDark ? Theme.of(context).colorScheme.surfaceContainerLow : p.canvas,
              isDark: isDark,
            ),
            scrollContent,
          ],
        );
      },
    );
  }

  void _openMobileMoreSheet(
    BuildContext context,
    Track track, {
    required String dspLabel,
    required String sleepLabel,
  }) {
    final p = context.palette;
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: p.canvas,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                ListTile(
                  leading: Icon(Icons.swap_horiz_rounded, color: p.ink),
                  title: Text('Switch Source', style: TextStyle(color: p.ink, fontWeight: FontWeight.w600)),
                  onTap: () {
                    Navigator.of(ctx).pop();
                    _openSwitchSourceSheet(context, track);
                  },
                ),
                ListTile(
                  leading: Icon(Icons.graphic_eq_rounded, color: p.ink),
                  title: Text(dspLabel, style: TextStyle(color: p.ink, fontWeight: FontWeight.w600)),
                  onTap: () {
                    Navigator.of(ctx).pop();
                    _openDspSheet(context);
                  },
                ),
                ListTile(
                  leading: Icon(Icons.album_outlined, color: p.ink),
                  title: Text('Album', style: TextStyle(color: p.ink, fontWeight: FontWeight.w600)),
                  onTap: () {
                    Navigator.of(ctx).pop();
                    _openAlbumView(context, track);
                  },
                ),
                ListTile(
                  leading: Icon(Icons.ios_share_rounded, color: p.ink),
                  title: Text('Share', style: TextStyle(color: p.ink, fontWeight: FontWeight.w600)),
                  onTap: () {
                    Navigator.of(ctx).pop();
                    showShareCardSheet(
                      context,
                      title: track.title,
                      subtitle: track.artist,
                      artworkUrl: track.artworkUrl,
                      track: track,
                      tagLabel: 'NOW PLAYING',
                    );
                  },
                ),
                ListTile(
                  leading: Icon(Icons.bedtime_outlined, color: p.ink),
                  title: Text(sleepLabel, style: TextStyle(color: p.ink, fontWeight: FontWeight.w600)),
                  onTap: () {
                    Navigator.of(ctx).pop();
                    _openSleepTimerSheet(context);
                  },
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _openSwitchSourceSheet(BuildContext context, Track track) async {
    final p = context.palette;
    if (library.offlineMode) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Offline Mode is on. Go online to switch audio sources.'),
        ),
      );
      return;
    }
    final candidatesFuture = player.fetchSourceCandidates(track);
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: p.canvas,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) {
        return SafeArea(
          child: FutureBuilder<List<TrackSourceCandidate>>(
            future: candidatesFuture,
            builder: (ctx, snap) {
              return Padding(
                padding: const EdgeInsets.all(20),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Switch Audio Source (YT Music)',
                      style: TextStyle(
                        color: p.ink,
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Pick the exact official audio version for "${track.title}".',
                      style: TextStyle(color: p.mutedInk, fontSize: 12),
                    ),
                    const SizedBox(height: 14),
                    if (snap.connectionState == ConnectionState.waiting)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 28),
                        child: Center(
                          child: CircularProgressIndicator(strokeWidth: 2, color: p.ink),
                        ),
                      )
                    else if (snap.hasError || !snap.hasData || snap.data!.isEmpty)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 20),
                        child: Text(
                          snap.hasError
                              ? 'Could not load matches: ${YouTubeMusicService.formatUserFriendlyError(snap.error!)}'
                              : 'Could not load alternative YouTube Music matches.',
                          style: TextStyle(color: p.mutedInk, fontSize: 12.5),
                        ),
                      )
                    else
                      Flexible(
                        child: SingleChildScrollView(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: snap.data!.map((cand) {
                              final isSelected = track.youtubeVideoId == cand.videoId;
                              return Padding(
                                padding: const EdgeInsets.only(bottom: 8),
                                child: OffbeatTapScale(
                                  onTap: () {
                                    Navigator.of(ctx).pop();
                                    player.switchTrackSource(track, cand);
                                  },
                                  child: Container(
                                    padding: const EdgeInsets.all(12),
                                    decoration: BoxDecoration(
                                      color: p.card,
                                      borderRadius: BorderRadius.circular(16),
                                      border: Border.all(
                                        color: isSelected ? p.ink : p.border,
                                        width: isSelected ? 1.5 : 1.0,
                                      ),
                                    ),
                                    child: Row(
                                      children: [
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment: CrossAxisAlignment.start,
                                            children: [
                                              Text(
                                                cand.title,
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: TextStyle(
                                                  color: p.ink,
                                                  fontSize: 13,
                                                  fontWeight: FontWeight.w700,
                                                ),
                                              ),
                                              const SizedBox(height: 2),
                                              Text(
                                                '${cand.channelName} • ${cand.formattedDuration}',
                                                style: TextStyle(color: p.mutedInk, fontSize: 11.5),
                                              ),
                                            ],
                                          ),
                                        ),
                                        if (cand.isOfficialAudio)
                                          Container(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 8,
                                              vertical: 3,
                                            ),
                                            decoration: BoxDecoration(
                                              color: p.ink,
                                              borderRadius: BorderRadius.circular(999),
                                            ),
                                            child: Text(
                                              'OFFICIAL',
                                              style: TextStyle(
                                                color: p.onInk,
                                                fontSize: 9.5,
                                                fontWeight: FontWeight.w700,
                                              ),
                                            ),
                                          ),
                                      ],
                                    ),
                                  ),
                                ),
                              );
                            }).toList(),
                          ),
                        ),
                      ),
                  ],
                ),
              );
            },
          ),
        );
      },
    );
  }

  void _openQueueSheet(BuildContext context) {
    final p = context.palette;
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: p.canvas,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) {
        return SafeArea(
          child: AnimatedBuilder(
            animation: player,
            builder: (_, _) {
              return Padding(
                padding: const EdgeInsets.all(20),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Up Next Queue (${player.queue.length})',
                      style: TextStyle(
                        color: p.ink,
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 12),
                    if (player.queue.isEmpty)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 24),
                        child: Center(
                          child: Text(
                            'Your queue is empty.',
                            style: TextStyle(color: p.mutedInk, fontSize: 13),
                          ),
                        ),
                      )
                    else
                      Flexible(
                        child: ReorderableListView.builder(
                          shrinkWrap: true,
                          itemCount: player.queue.length,
                          onReorder: player.reorderQueue,
                          itemBuilder: (_, idx) {
                            final item = player.queue[idx];
                            final active = idx == player.currentIndex;
                            return ListTile(
                              key: ValueKey('${item.id}_$idx'),
                              dense: true,
                              contentPadding: const EdgeInsets.symmetric(horizontal: 6),
                              leading: OffbeatArtwork(track: item, size: 38, borderRadius: 10),
                              title: Text(
                                item.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: p.ink,
                                  fontWeight: active ? FontWeight.w800 : FontWeight.w600,
                                  fontSize: 13,
                                ),
                              ),
                              subtitle: Text(
                                item.artist,
                                style: TextStyle(color: p.mutedInk, fontSize: 11.5),
                              ),
                              trailing: active
                                  ? OffbeatPlayingBars(isPlaying: player.isPlaying)
                                  : IconButton(
                                      tooltip: 'Remove from queue',
                                      icon: Icon(Icons.close_rounded, size: 17, color: p.mutedInk),
                                      onPressed: () => player.removeFromQueue(idx),
                                    ),
                              onTap: () => player.playTrack(item, queueContext: player.queue),
                            );
                          },
                        ),
                      ),
                  ],
                ),
              );
            },
          ),
        );
      },
    );
  }

  void _openFullLyricsSheet(BuildContext context) {
    final p = context.palette;
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: p.canvas,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) {
        return DraggableScrollableSheet(
          expand: false,
          initialChildSize: 0.7,
          maxChildSize: 0.92,
          builder: (_, scrollCtrl) {
            return _FullLyricsSheetBody(
              player: player,
              scrollController: scrollCtrl,
            );
          },
        );
      },
    );
  }

  void _openSleepTimerSheet(BuildContext context) {
    final p = context.palette;
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: p.canvas,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) {
        final options = [
          (null, 'Off'),
          (const Duration(minutes: 15), '15 minutes'),
          (const Duration(minutes: 30), '30 minutes'),
          (const Duration(minutes: 45), '45 minutes'),
          (const Duration(minutes: 60), '60 minutes'),
        ];
        final activeRemaining = player.sleepRemaining;
        return SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Sleep Timer',
                  style: TextStyle(color: p.ink, fontSize: 16, fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 10),
                ListTile(
                  title: Text(
                    'End of current track',
                    style: TextStyle(
                      color: player.sleepAfterCurrentTrack ? p.accent : p.ink,
                      fontSize: 14,
                      fontWeight: player.sleepAfterCurrentTrack
                          ? FontWeight.w700
                          : FontWeight.w500,
                    ),
                  ),
                  trailing: player.sleepAfterCurrentTrack
                      ? Icon(Icons.check_rounded, color: p.accent, size: 18)
                      : null,
                  onTap: () {
                    player.setSleepAfterCurrentTrack(true);
                    Navigator.of(ctx).pop();
                  },
                ),
                ...options.map((opt) {
                  final dur = opt.$1;
                  final isSelected = dur == null
                      ? (!player.sleepAfterCurrentTrack && activeRemaining == null)
                      : (!player.sleepAfterCurrentTrack &&
                          activeRemaining != null &&
                          activeRemaining <= dur &&
                          activeRemaining > dur - const Duration(minutes: 15));
                  return ListTile(
                    title: Text(
                      opt.$2,
                      style: TextStyle(
                        color: isSelected ? p.accent : p.ink,
                        fontSize: 14,
                        fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                      ),
                    ),
                    trailing: isSelected
                        ? Icon(Icons.check_rounded, color: p.accent, size: 18)
                        : null,
                    onTap: () {
                      player.setSleepTimer(dur);
                      Navigator.of(ctx).pop();
                    },
                  );
                }),
              ],
            ),
          ),
        );
      },
    );
  }

  void _openArtistProfile(BuildContext context, String artistName) {
    final svc = metadata ?? MusicMetadataService();
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ArtistProfileScreen(
          artistName: artistName,
          metadata: svc,
          library: library,
          player: player,
        ),
      ),
    );
  }

  Future<void> _openAlbumView(BuildContext context, Track track) async {
    if (library.offlineMode) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Offline Mode is on. Turn it off to load album details.'),
        ),
      );
      return;
    }
    final svc = metadata ?? MusicMetadataService();
    var spinnerOpen = true;
    void closeSpinner() {
      if (spinnerOpen && context.mounted) {
        spinnerOpen = false;
        Navigator.of(context, rootNavigator: true).pop();
      }
    }

    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => const PopScope(
        canPop: false,
        child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
      ),
    );
    try {
      final detail = await svc.findAlbumForTrack(track);
      closeSpinner();
      if (!context.mounted) return;
      if (detail == null) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Album details unavailable for this track.')),
        );
        return;
      }
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => AlbumDetailScreen(
            album: detail.album,
            initialDetail: detail,
            metadata: svc,
            library: library,
            player: player,
          ),
        ),
      );
    } catch (e) {
      closeSpinner();
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Could not open album: ${YouTubeMusicService.formatUserFriendlyError(e)}',
          ),
        ),
      );
    }
  }

  void _openDspSheet(BuildContext context) {
    final p = context.palette;
    const speeds = [0.5, 0.75, 1.0, 1.25, 1.5, 2.0];
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: p.canvas,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) {
        return AnimatedBuilder(
          animation: Listenable.merge([player, library]),
          builder: (_, _) {
            final bands = player.eqBands;
            return SafeArea(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 20, 20, 24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Audiophile DSP & Speed',
                      style: TextStyle(
                        color: p.ink,
                        fontSize: 17,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 14),
                    Text(
                      'PLAYBACK SPEED (${player.playbackSpeed.toStringAsFixed(2)}x)',
                      style: TextStyle(
                        color: p.mutedInk,
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.8,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: speeds.map((s) {
                        final active = (player.playbackSpeed - s).abs() < 0.01;
                        return ChoiceChip(
                          label: Text('${s}x'),
                          selected: active,
                          selectedColor: p.accent,
                          labelStyle: TextStyle(
                            color: active ? p.onAccent : p.ink,
                            fontWeight: FontWeight.w600,
                            fontSize: 12,
                          ),
                          onSelected: (_) => player.setPlaybackSpeed(s),
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: 12),
                    SwitchListTile.adaptive(
                      contentPadding: EdgeInsets.zero,
                      value: player.slowedReverb,
                      onChanged: player.setSlowedReverb,
                      title: Text(
                        'Slowed + Reverb Mode',
                        style: TextStyle(
                          color: p.ink,
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      subtitle: Text(
                        '0.85x tempo with studio hall PresetReverb DSP',
                        style: TextStyle(color: p.mutedInk, fontSize: 11.5),
                      ),
                    ),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          'Crossfade Transition',
                          style: TextStyle(
                            color: p.ink,
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        Text(
                          player.crossfadeSeconds == 0
                              ? 'Off (Gapless)'
                              : '${player.crossfadeSeconds}s fade',
                          style: TextStyle(
                            color: p.accent,
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                    Slider(
                      value: player.crossfadeSeconds.toDouble(),
                      min: 0,
                      max: 6,
                      divisions: 6,
                      activeColor: p.accent,
                      onChanged: (val) =>
                          player.setCrossfadeSeconds(val.round()),
                    ),
                    SwitchListTile.adaptive(
                      contentPadding: EdgeInsets.zero,
                      value: player.normalizationEnabled &&
                          !player.isNormalizationBypassedForUsbDac,
                      onChanged: player.setNormalizationEnabled,
                      title: Text(
                        'Volume Normalization',
                        style: TextStyle(
                          color: p.ink,
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      subtitle: Text(
                        player.isNormalizationBypassedForUsbDac
                            ? 'Bypassed automatically for bit-perfect USB DAC output'
                            : 'Balances loudness across YouTube & Spotify streams',
                        style: TextStyle(color: p.mutedInk, fontSize: 11.5),
                      ),
                    ),
                    SwitchListTile.adaptive(
                      contentPadding: EdgeInsets.zero,
                      value: player.equalizerEnabled,
                      onChanged: player.setEqualizerEnabled,
                      title: Text(
                        'Hardware Equalizer',
                        style: TextStyle(
                          color: p.ink,
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      subtitle: Text(
                        player.isAndroidDspSupported
                            ? 'Active on Android audio pipeline'
                            : 'Band DSP applies on Android hardware',
                        style: TextStyle(color: p.mutedInk, fontSize: 11.5),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'EQ PRESETS',
                      style: TextStyle(
                        color: p.mutedInk,
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.8,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: AudioPlayerViewModel.eqPresets.keys.map((name) {
                        final selected = player.equalizerPreset == name;
                        return ChoiceChip(
                          label: Text(name),
                          selected: selected,
                          selectedColor: p.accent,
                          labelStyle: TextStyle(
                            color: selected ? p.onAccent : p.ink,
                            fontWeight: FontWeight.w600,
                            fontSize: 12,
                          ),
                          onSelected: (_) => player.applyEqPreset(name),
                        );
                      }).toList(),
                    ),
                    if (bands.isNotEmpty) ...[
                      const SizedBox(height: 16),
                      Text(
                        'FREQUENCY BANDS',
                        style: TextStyle(
                          color: p.mutedInk,
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.8,
                        ),
                      ),
                      const SizedBox(height: 8),
                      ...bands.map((band) {
                        final hz = band.centerFrequency.round();
                        final label = hz >= 1000
                            ? '${(hz / 1000).toStringAsFixed(1)} kHz'
                            : '$hz Hz';
                        return Row(
                          children: [
                            SizedBox(
                              width: 58,
                              child: Text(
                                label,
                                style: TextStyle(
                                  color: p.mutedInk,
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                            Expanded(
                              child: Slider(
                                value: band.gain.clamp(
                                  player.eqMinDb,
                                  player.eqMaxDb,
                                ),
                                min: player.eqMinDb,
                                max: player.eqMaxDb,
                                activeColor: p.accent,
                                onChanged: player.equalizerEnabled
                                    ? (val) => player.setEqBandGain(band.index, val)
                                    : null,
                              ),
                            ),
                            SizedBox(
                              width: 44,
                              child: Text(
                                '${band.gain >= 0 ? '+' : ''}${band.gain.toStringAsFixed(1)}',
                                textAlign: TextAlign.end,
                                style: TextStyle(
                                  color: p.ink,
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ],
                        );
                      }),
                    ],
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }
}

class _FullLyricsSheetBody extends StatefulWidget {
  const _FullLyricsSheetBody({
    required this.player,
    required this.scrollController,
  });

  final AudioPlayerViewModel player;
  final ScrollController scrollController;

  @override
  State<_FullLyricsSheetBody> createState() => _FullLyricsSheetBodyState();
}

class _FullLyricsSheetBodyState extends State<_FullLyricsSheetBody>
    with SingleTickerProviderStateMixin {
  static const double _estimatedRowHeight = 52.0;
  late final AnimationController _scrollSpringCtrl;
  bool _userDragging = false;

  @override
  void initState() {
    super.initState();
    _scrollSpringCtrl = AnimationController.unbounded(vsync: this, value: 0.0)
      ..addListener(_applySpringScroll);
    widget.player.activeLyricIndexNotifier.addListener(_onActiveIndexChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) => _scrollToActive(jump: true));
  }

  @override
  void dispose() {
    widget.player.activeLyricIndexNotifier.removeListener(_onActiveIndexChanged);
    _scrollSpringCtrl.dispose();
    super.dispose();
  }

  void _applySpringScroll() {
    if (_userDragging ||
        !widget.scrollController.hasClients ||
        widget.scrollController.positions.length != 1) {
      return;
    }
    final maxScroll = widget.scrollController.position.maxScrollExtent;
    final next = _scrollSpringCtrl.value.clamp(0.0, maxScroll);
    widget.scrollController.jumpTo(next);
  }

  void _onActiveIndexChanged() {
    if (_userDragging) return;
    _scrollToActive(jump: false);
  }

  void _scrollToActive({required bool jump}) {
    if (!mounted) return;
    final ctrl = widget.scrollController;
    if (!ctrl.hasClients || ctrl.positions.length != 1) return;
    final idx = widget.player.activeLyricIndexNotifier.value;
    if (idx < 0) return;
    final viewport = ctrl.position.viewportDimension;
    final maxScroll = ctrl.position.maxScrollExtent;
    final target =
        (idx * _estimatedRowHeight - viewport * 0.32).clamp(0.0, maxScroll);
    if (jump || OffbeatMotion.reduceMotion(context)) {
      _scrollSpringCtrl.stop();
      _scrollSpringCtrl.value = target;
      ctrl.jumpTo(target);
    } else {
      final currentOffset = ctrl.offset;
      _scrollSpringCtrl.value = currentOffset;
      final sim = SpringSimulation(
        OffbeatMotion.lyricsSpring,
        currentOffset,
        target,
        _scrollSpringCtrl.velocity,
      );
      _scrollSpringCtrl.animateWith(sim);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final player = widget.player;
    return AnimatedBuilder(
      animation: player,
      builder: (_, _) {
        final lines = player.lyrics;
        final track = player.currentTrack;
        final offsetSec = (player.lyricsOffsetMs / 1000.0);
        return Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'Synced Lyrics',
                    style: TextStyle(
                      color: p.ink,
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  if (player.hasAlternateScript)
                    ChoiceChip(
                      label: Text(
                        player.preferOriginalLyrics ? 'Original' : 'Romanized',
                      ),
                      selected: player.preferOriginalLyrics,
                      selectedColor: p.accent,
                      labelStyle: TextStyle(
                        color: player.preferOriginalLyrics ? p.onAccent : p.ink,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                      ),
                      onSelected: player.setPreferOriginalLyrics,
                    ),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Text(
                    'Sync ${offsetSec >= 0 ? '+' : ''}${offsetSec.toStringAsFixed(1)}s',
                    style: TextStyle(
                      color: p.mutedInk,
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const Spacer(),
                  TextButton(
                    onPressed: () => player.nudgeLyricsOffset(-500),
                    child: const Text('-0.5s'),
                  ),
                  TextButton(
                    onPressed: player.resetLyricsOffset,
                    child: const Text('Reset'),
                  ),
                  TextButton(
                    onPressed: () => player.nudgeLyricsOffset(500),
                    child: const Text('+0.5s'),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Expanded(
                child: lines.isEmpty
                    ? Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.lyrics_outlined,
                              size: 28,
                              color: p.mutedInk,
                            ),
                            const SizedBox(height: 8),
                            Text(
                              'No lyrics found',
                              style: TextStyle(color: p.mutedInk, fontSize: 13),
                            ),
                          ],
                        ),
                      )
                    : RepaintBoundary(
                        child: NotificationListener<UserScrollNotification>(
                          onNotification: (n) {
                            if (n.direction != ScrollDirection.idle) {
                              _userDragging = true;
                              _scrollSpringCtrl.stop();
                            } else {
                              _userDragging = false;
                            }
                            return false;
                          },
                          child: ValueListenableBuilder<int>(
                            valueListenable: player.activeLyricIndexNotifier,
                            builder: (_, activeIdx, _) {
                              final reduce = OffbeatMotion.reduceMotion(context);
                              final dur = reduce ? Duration.zero : OffbeatMotion.transition;
                              return ListView.builder(
                                controller: widget.scrollController,
                                physics: OffbeatMotion.scrollPhysics(context),
                                itemCount: lines.length,
                                itemBuilder: (_, i) {
                                  final isCurrent = i == activeIdx;
                                  final dist = (i - activeIdx).abs();
                                  final dimOpacity = isCurrent
                                      ? 1.0
                                      : (dist == 1 ? 0.50 : 0.32);
                                  return GestureDetector(
                                    onTap: () {
                                      _userDragging = false;
                                      player.seekTo(lines[i].timestamp);
                                    },
                                    onLongPress: track == null
                                        ? null
                                        : () => showShareCardSheet(
                                              context,
                                              title: track.title,
                                              subtitle: track.artist,
                                              quote: lines[i].text,
                                              artworkUrl: track.artworkUrl,
                                              track: track,
                                              tagLabel: 'LYRIC QUOTE',
                                            ),
                                    child: Padding(
                                      padding: const EdgeInsets.symmetric(vertical: 8),
                                      child: Row(
                                        children: [
                                          Expanded(
                                            child: AnimatedOpacity(
                                              duration: dur,
                                              curve: OffbeatMotion.curve,
                                              opacity: dimOpacity,
                                              child: AnimatedScale(
                                                duration: dur,
                                                curve: OffbeatMotion.curve,
                                                alignment: Alignment.centerLeft,
                                                scale: isCurrent ? 1.0 : 0.94,
                                                child: Text(
                                                  lines[i].text,
                                                  style: TextStyle(
                                                    color: isCurrent ? p.ink : p.mutedInk,
                                                    fontSize: 19,
                                                    fontWeight: isCurrent
                                                        ? FontWeight.w800
                                                        : FontWeight.w600,
                                                    height: 1.38,
                                                  ),
                                                ),
                                              ),
                                            ),
                                          ),
                                          if (isCurrent && track != null)
                                            IconButton(
                                              icon: Icon(
                                                Icons.ios_share_rounded,
                                                size: 16,
                                                color: p.accent,
                                              ),
                                              tooltip: 'Share Lyric Card',
                                              onPressed: () => showShareCardSheet(
                                                context,
                                                title: track.title,
                                                subtitle: track.artist,
                                                quote: lines[i].text,
                                                artworkUrl: track.artworkUrl,
                                                track: track,
                                                tagLabel: 'LYRIC QUOTE',
                                              ),
                                            ),
                                        ],
                                      ),
                                    ),
                                  );
                                },
                              );
                            },
                          ),
                        ),
                      ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _ScaledArtworkCard extends StatefulWidget {
  const _ScaledArtworkCard({
    required this.size,
    required this.borderRadius,
    required this.isPlaying,
    required this.child,
  });

  final double size;
  final double borderRadius;
  final bool isPlaying;
  final Widget child;

  @override
  State<_ScaledArtworkCard> createState() => _ScaledArtworkCardState();
}

class _ScaledArtworkCardState extends State<_ScaledArtworkCard>
    with SingleTickerProviderStateMixin {
  late final AnimationController _scaleCtrl;

  @override
  void initState() {
    super.initState();
    _scaleCtrl = AnimationController.unbounded(
      vsync: this,
      value: widget.isPlaying ? 1.0 : 0.85,
    );
  }

  @override
  void didUpdateWidget(covariant _ScaledArtworkCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.isPlaying != widget.isPlaying) {
      OffbeatMotion.animateSpring(
        _scaleCtrl,
        target: widget.isPlaying ? 1.0 : 0.85,
        velocity: _scaleCtrl.velocity,
        spring: OffbeatMotion.defaultSpring,
        reduceMotion: OffbeatMotion.reduceMotion(context),
      );
    }
  }

  @override
  void dispose() {
    _scaleCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reduce = OffbeatMotion.reduceMotion(context);
    return RepaintBoundary(
      child: SizedBox(
        width: widget.size,
        height: widget.size,
        child: AnimatedBuilder(
          animation: _scaleCtrl,
          builder: (context, child) {
            final scale = reduce
                ? (widget.isPlaying ? 1.0 : 0.85)
                : _scaleCtrl.value.clamp(0.78, 1.05);
            final shadowOpacity = widget.isPlaying ? 0.24 : 0.12;
            return Transform.scale(
              scale: scale,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(widget.borderRadius),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: shadowOpacity),
                      blurRadius: widget.isPlaying ? 28 : 14,
                      offset: Offset(0, widget.isPlaying ? 14 : 6),
                    ),
                  ],
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(widget.borderRadius),
                  child: child,
                ),
              ),
            );
          },
          child: widget.child,
        ),
      ),
    );
  }
}

class _PlayerSeekBar extends StatefulWidget {
  const _PlayerSeekBar({
    required this.player,
    required this.formatDuration,
    required this.accentColor,
    required this.trackColor,
    required this.inkColor,
    required this.mutedColor,
  });

  final AudioPlayerViewModel player;
  final String Function(Duration) formatDuration;
  final Color accentColor;
  final Color trackColor;
  final Color inkColor;
  final Color mutedColor;

  @override
  State<_PlayerSeekBar> createState() => _PlayerSeekBarState();
}

class _PlayerSeekBarState extends State<_PlayerSeekBar> {
  double? _dragFraction;
  String? _lastTrackId;

  @override
  void initState() {
    super.initState();
    _lastTrackId = widget.player.currentTrack?.id;
  }

  @override
  void didUpdateWidget(covariant _PlayerSeekBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    final currentId = widget.player.currentTrack?.id;
    if (currentId != _lastTrackId) {
      _lastTrackId = currentId;
      _dragFraction = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: ValueListenableBuilder<Duration>(
        valueListenable: widget.player.positionNotifier,
        builder: (context, pos, _) {
          final total = widget.player.duration;
          final liveFraction =
              widget.player.progressFractionFor(pos).clamp(0.0, 1.0);
          final value = (_dragFraction ?? liveFraction).clamp(0.0, 1.0);
          final shownPos = _dragFraction != null && total.inMilliseconds > 0
              ? Duration(
                  milliseconds:
                      (total.inMilliseconds * _dragFraction!).round(),
                )
              : pos;

          return Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SliderTheme(
                data: SliderTheme.of(context).copyWith(
                  padding: EdgeInsets.zero,
                  trackHeight: 4,
                  activeTrackColor: widget.accentColor,
                  inactiveTrackColor: widget.trackColor,
                  thumbColor: widget.accentColor,
                  overlayColor: widget.accentColor.withValues(alpha: 0.16),
                  thumbShape: RoundSliderThumbShape(
                    enabledThumbRadius: _dragFraction != null ? 8.0 : 6.0,
                  ),
                  overlayShape:
                      const RoundSliderOverlayShape(overlayRadius: 12),
                  trackShape: const _FullWidthSliderTrackShape(),
                ),
                child: SizedBox(
                  height: 28,
                  child: Slider(
                    value: value,
                    onChangeStart: (v) => setState(() => _dragFraction = v),
                    onChanged: (v) => setState(() => _dragFraction = v),
                    onChangeEnd: (v) {
                      setState(() => _dragFraction = null);
                      widget.player.seekToFraction(v);
                    },
                  ),
                ),
              ),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    widget.formatDuration(shownPos),
                    style: TextStyle(
                      color: widget.inkColor,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                  Text(
                    widget.formatDuration(total),
                    style: TextStyle(
                      color: widget.mutedColor,
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
            ],
          );
        },
      ),
    );
  }
}

class _FullWidthSliderTrackShape extends RoundedRectSliderTrackShape {
  const _FullWidthSliderTrackShape();

  @override
  Rect getPreferredRect({
    required RenderBox parentBox,
    Offset offset = Offset.zero,
    required SliderThemeData sliderTheme,
    bool isEnabled = false,
    bool isDiscrete = false,
  }) {
    final trackHeight = sliderTheme.trackHeight ?? 4.0;
    final trackLeft = offset.dx;
    final trackTop = offset.dy + (parentBox.size.height - trackHeight) / 2;
    final trackWidth = parentBox.size.width;
    return Rect.fromLTWH(trackLeft, trackTop, trackWidth, trackHeight);
  }
}

class _UtilityPill extends StatelessWidget {
  const _UtilityPill({
    required this.label,
    required this.onTap,
    this.filled = false,
    this.expand = false,
  });

  final String label;
  final VoidCallback? onTap;
  final bool filled;
  final bool expand;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Material(
      color: filled ? p.secondaryContainer : p.secondary,
      shape: const StadiumBorder(),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: EdgeInsets.symmetric(
            horizontal: expand ? 8 : 13,
            vertical: 7,
          ),
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: expand ? TextAlign.center : TextAlign.start,
            style: TextStyle(
              color: filled ? p.onSecondaryContainer : p.ink,
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ),
    );
  }
}
