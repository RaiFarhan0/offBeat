import 'package:flutter/material.dart';

import '../../../data/services/music_metadata_service.dart';
import '../../../domain/models/track.dart';
import '../../core/motion_widgets.dart';
import '../../core/offbeat_theme.dart';
import '../../view_models/audio_player_viewmodel.dart';
import '../../view_models/library_viewmodel.dart';
import '../library/add_to_playlist_sheet.dart';
import 'artist_profile_screen.dart';

/// Nuclear-style Album View displaying cover art, release metadata, and full tracklist.
class AlbumDetailScreen extends StatefulWidget {
  const AlbumDetailScreen({
    super.key,
    required this.album,
    required this.metadata,
    required this.library,
    required this.player,
    this.initialDetail,
  });

  final AlbumSummary album;
  final MusicMetadataService metadata;
  final LibraryViewModel library;
  final AudioPlayerViewModel player;
  final AlbumDetailData? initialDetail;

  @override
  State<AlbumDetailScreen> createState() => _AlbumDetailScreenState();
}

class _AlbumDetailScreenState extends State<AlbumDetailScreen> {
  AlbumDetailData? _detail;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    if (widget.initialDetail != null) {
      _detail = widget.initialDetail;
      _loading = false;
    } else {
      _loadAlbum();
    }
  }

  Future<void> _loadAlbum() async {
    if (widget.library.offlineMode) {
      setState(() {
        _error = 'Offline Mode is on — connect to the internet to load this album.';
        _loading = false;
      });
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final fetched = await widget.metadata.fetchAlbumDetail(widget.album);
      if (!mounted) return;
      setState(() {
        _detail = fetched;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = 'Could not connect to load album tracks.';
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final album = _detail?.album ?? widget.album;
    final tracks = _detail?.tracks ?? const <Track>[];

    return Scaffold(
      backgroundColor: p.canvas,
      body: SafeArea(
        child: AnimatedBuilder(
          animation: Listenable.merge([widget.library, widget.player]),
          builder: (context, _) {
            return CustomScrollView(
              physics: OffbeatMotion.scrollPhysics(context),
              slivers: [
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
                  sliver: SliverToBoxAdapter(
                    child: Row(
                      children: [
                        _BackCircleButton(
                          onTap: () => Navigator.of(context).pop(),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            album.recordType.toUpperCase(),
                            style: TextStyle(
                              fontSize: 11,
                              letterSpacing: 1.0,
                              fontWeight: FontWeight.w700,
                              color: p.mutedInk,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(20, 18, 20, 12),
                  sliver: SliverToBoxAdapter(
                    child: Column(
                      children: [
                        Container(
                          width: 196,
                          height: 196,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(24),
                            color: p.secondary,
                            border: Border.all(color: p.border),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withValues(alpha: 0.08),
                                blurRadius: 24,
                                offset: const Offset(0, 10),
                              ),
                            ],
                          ),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(23),
                            child: album.coverUrl != null &&
                                    album.coverUrl!.isNotEmpty
                                ? Image.network(
                                    album.coverUrl!,
                                    fit: BoxFit.cover,
                                    errorBuilder: (_, _, _) => Icon(
                                      Icons.album_rounded,
                                      size: 56,
                                      color: p.mutedInk,
                                    ),
                                  )
                                : Icon(
                                    Icons.album_rounded,
                                    size: 56,
                                    color: p.mutedInk,
                                  ),
                          ),
                        ),
                        const SizedBox(height: 16),
                        Text(
                          album.title,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 22,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -0.5,
                            color: p.ink,
                          ),
                        ),
                        const SizedBox(height: 6),
                        GestureDetector(
                          onTap: () {
                            Navigator.of(context).push(
                              MaterialPageRoute<void>(
                                builder: (_) => ArtistProfileScreen(
                                  artistName: album.artistName,
                                  metadata: widget.metadata,
                                  library: widget.library,
                                  player: widget.player,
                                ),
                              ),
                            );
                          },
                          child: Text(
                            album.releaseYear.isNotEmpty
                                ? '${album.artistName} • ${album.releaseYear}'
                                : album.artistName,
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w600,
                              color: p.accent,
                            ),
                          ),
                        ),
                        const SizedBox(height: 16),
                        if (tracks.isNotEmpty)
                          Builder(
                            builder: (_) {
                              final enrichedTracks = tracks
                                  .map(widget.library.enrichTrack)
                                  .toList(growable: false);
                              final allOffline = enrichedTracks.every(
                                (t) =>
                                    t.isOfflineReady ||
                                    t.sourceType == TrackSourceType.local,
                              );
                              final pendingCount = enrichedTracks
                                  .where(
                                    (t) =>
                                        !t.isOfflineReady &&
                                        t.sourceType != TrackSourceType.local,
                                  )
                                  .length;
                              return Wrap(
                                alignment: WrapAlignment.center,
                                spacing: 10,
                                runSpacing: 10,
                                children: [
                                  FilledButton.icon(
                                    onPressed: () => widget.player.playTrack(
                                      enrichedTracks.first,
                                      queueContext: enrichedTracks,
                                    ),
                                    icon: const Icon(Icons.play_arrow_rounded, size: 18),
                                    label: const Text('Play Album'),
                                  ),
                                  FilledButton.tonalIcon(
                                    onPressed: allOffline
                                        ? null
                                        : () {
                                            if (widget.library.offlineMode) {
                                              ScaffoldMessenger.of(context)
                                                  .showSnackBar(
                                                const SnackBar(
                                                  content: Text(
                                                    'Offline Mode is on — go online to save tracks.',
                                                  ),
                                                ),
                                              );
                                              return;
                                            }
                                            for (final t in enrichedTracks) {
                                              if (!t.isOfflineReady &&
                                                  t.sourceType !=
                                                      TrackSourceType.local) {
                                                widget.library.downloadTrack(t);
                                              }
                                            }
                                            ScaffoldMessenger.of(context)
                                                .showSnackBar(
                                              SnackBar(
                                                content: Text(
                                                  'Downloading $pendingCount track(s)...',
                                                ),
                                              ),
                                            );
                                          },
                                    icon: Icon(
                                      allOffline
                                          ? Icons.offline_pin_rounded
                                          : Icons.download_rounded,
                                      size: 18,
                                    ),
                                    label: Text(
                                      allOffline ? 'Saved Offline' : 'Save Offline',
                                    ),
                                  ),
                                ],
                              );
                            },
                          ),
                      ],
                    ),
                  ),
                ),
                if (_loading)
                  const SliverFillRemaining(
                    hasScrollBody: false,
                    child: Center(
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                  )
                else if (_error != null)
                  SliverFillRemaining(
                    hasScrollBody: false,
                    child: Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              _error!,
                              textAlign: TextAlign.center,
                              style: TextStyle(color: p.mutedInk),
                            ),
                            const SizedBox(height: 12),
                            FilledButton.tonalIcon(
                              onPressed: _loadAlbum,
                              icon: const Icon(Icons.refresh_rounded, size: 18),
                              label: const Text('Retry'),
                            ),
                          ],
                        ),
                      ),
                    ),
                  )
                else if (tracks.isEmpty)
                  SliverFillRemaining(
                    hasScrollBody: false,
                    child: Center(
                      child: Text(
                        'No tracks available for this release.',
                        style: TextStyle(color: p.mutedInk),
                      ),
                    ),
                  )
                else
                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 36),
                    sliver: SliverList.separated(
                      itemCount: tracks.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 8),
                      itemBuilder: (context, index) {
                        final raw = tracks[index];
                        final track = widget.library.enrichTrack(raw);
                        final isCurrent =
                            widget.player.currentTrack?.id == track.id;
                        return OffbeatTapScale(
                          onTap: () => widget.player.playTrack(
                            track,
                            queueContext: tracks,
                          ),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 11,
                            ),
                            decoration: BoxDecoration(
                              color: isCurrent ? p.secondary : p.card,
                              borderRadius: BorderRadius.circular(18),
                              border: Border.all(
                                color: isCurrent ? p.accent : p.border,
                              ),
                            ),
                            child: Row(
                              children: [
                                SizedBox(
                                  width: 24,
                                  child: Text(
                                    '${index + 1}',
                                    style: TextStyle(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w700,
                                      color: isCurrent ? p.accent : p.mutedInk,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        track.displayTitle,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 14,
                                          fontWeight: FontWeight.w600,
                                          color: isCurrent ? p.accent : p.ink,
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        '${track.artist} • ${track.formattedDuration}',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 11.5,
                                          color: p.mutedInk,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                IconButton(
                                  icon: Icon(
                                    Icons.playlist_add_rounded,
                                    size: 20,
                                    color: p.mutedInk,
                                  ),
                                  tooltip: 'Add to Playlist',
                                  onPressed: () => showAddToPlaylistSheet(
                                    context,
                                    library: widget.library,
                                    track: track,
                                  ),
                                ),
                                IconButton(
                                  tooltip: track.isOfflineReady
                                      ? 'Saved offline'
                                      : 'Save offline',
                                  icon: Icon(
                                    track.isOfflineReady
                                        ? Icons.offline_pin_rounded
                                        : Icons.download_for_offline_outlined,
                                    size: 20,
                                    color: track.isOfflineReady
                                        ? p.accent
                                        : p.mutedInk,
                                  ),
                                  onPressed: track.isOfflineReady
                                      ? null
                                      : () =>
                                          widget.library.downloadTrack(track),
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _BackCircleButton extends StatelessWidget {
  const _BackCircleButton({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return IconButton.filledTonal(
      tooltip: 'Back',
      onPressed: onTap,
      style: IconButton.styleFrom(
        backgroundColor: p.secondary,
        foregroundColor: p.ink,
      ),
      icon: const Icon(Icons.chevron_left_rounded),
    );
  }
}
