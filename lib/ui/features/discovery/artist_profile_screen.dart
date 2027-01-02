import 'package:flutter/material.dart';

import '../../../data/services/music_metadata_service.dart';
import '../../../domain/models/track.dart';
import '../../core/motion_widgets.dart';
import '../../core/offbeat_theme.dart';
import '../../view_models/audio_player_viewmodel.dart';
import '../../view_models/library_viewmodel.dart';
import '../library/add_to_playlist_sheet.dart';
import 'album_detail_screen.dart';

/// Nuclear-style Full Artist Profile with bio, top tracks, discography albums, and similar artists.
class ArtistProfileScreen extends StatefulWidget {
  const ArtistProfileScreen({
    super.key,
    required this.artistName,
    required this.metadata,
    required this.library,
    required this.player,
  });

  final String artistName;
  final MusicMetadataService metadata;
  final LibraryViewModel library;
  final AudioPlayerViewModel player;

  @override
  State<ArtistProfileScreen> createState() => _ArtistProfileScreenState();
}

class _ArtistProfileScreenState extends State<ArtistProfileScreen> {
  ArtistProfileData? _profile;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (widget.library.offlineMode) {
      setState(() {
        _error = 'Offline Mode is on — showing locally saved tracks only.';
        _loading = false;
      });
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final data = await widget.metadata.fetchArtistProfile(widget.artistName);
      if (!mounted) return;
      setState(() {
        _profile = data;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _error = 'Could not load artist profile online.';
        _loading = false;
      });
    }
  }

  List<Track> _fallbackLocalTracks() {
    final lower = widget.artistName.split(',').first.trim().toLowerCase();
    if (lower.isEmpty) return const [];
    return widget.library.allTracks
        .where((t) => t.artist.toLowerCase().contains(lower))
        .toList();
  }

  String _formatFans(int fans) {
    if (fans >= 1000000) {
      return '${(fans / 1000000).toStringAsFixed(1)}M listeners';
    }
    if (fans >= 1000) {
      return '${(fans / 1000).toStringAsFixed(1)}K listeners';
    }
    return '$fans listeners';
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final profile = _profile;
    final localFallback = _fallbackLocalTracks();
    final topTracks =
        (profile?.topTracks.isNotEmpty ?? false) ? profile!.topTracks : localFallback;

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
                        IconButton.filledTonal(
                          tooltip: 'Back',
                          onPressed: () => Navigator.of(context).pop(),
                          style: IconButton.styleFrom(
                            backgroundColor: p.secondary,
                            foregroundColor: p.ink,
                          ),
                          icon: const Icon(Icons.chevron_left_rounded),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            'ARTIST PROFILE',
                            style: TextStyle(
                              fontSize: 11,
                              letterSpacing: 1.0,
                              fontWeight: FontWeight.w700,
                              color: p.mutedInk,
                            ),
                          ),
                        ),
                        if (_error != null)
                          IconButton(
                            tooltip: 'Retry',
                            icon: Icon(Icons.refresh_rounded, color: p.ink),
                            onPressed: _load,
                          ),
                      ],
                    ),
                  ),
                ),
                if (_error != null)
                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
                    sliver: SliverToBoxAdapter(
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 10,
                        ),
                        decoration: BoxDecoration(
                          color: p.secondary,
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Text(
                          _error!,
                          style: TextStyle(color: p.mutedInk, fontSize: 12),
                        ),
                      ),
                    ),
                  ),
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(20, 16, 20, 12),
                  sliver: SliverToBoxAdapter(
                    child: Column(
                      children: [
                        Container(
                          width: 132,
                          height: 132,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: p.secondary,
                            border: Border.all(color: p.border, width: 2),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withValues(alpha: 0.08),
                                blurRadius: 20,
                                offset: const Offset(0, 8),
                              ),
                            ],
                          ),
                          child: ClipOval(
                            child: profile?.artist.imageUrl != null &&
                                    profile!.artist.imageUrl!.isNotEmpty
                                ? Image.network(
                                    profile.artist.imageUrl!,
                                    fit: BoxFit.cover,
                                    errorBuilder: (_, _, _) => Icon(
                                      Icons.person_rounded,
                                      size: 48,
                                      color: p.mutedInk,
                                    ),
                                  )
                                : Icon(
                                    Icons.person_rounded,
                                    size: 48,
                                    color: p.mutedInk,
                                  ),
                          ),
                        ),
                        const SizedBox(height: 14),
                        Text(
                          profile?.artist.name ?? widget.artistName,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 24,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -0.6,
                            color: p.ink,
                          ),
                        ),
                        if ((profile?.artist.fansCount ?? 0) > 0) ...[
                          const SizedBox(height: 4),
                          Text(
                            _formatFans(profile!.artist.fansCount),
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w500,
                              color: p.mutedInk,
                            ),
                          ),
                        ],
                        if (topTracks.isNotEmpty) ...[
                          const SizedBox(height: 14),
                          FilledButton.icon(
                            onPressed: () => widget.player.playTrack(
                              topTracks.first,
                              queueContext: topTracks,
                            ),
                            icon: const Icon(Icons.play_arrow_rounded, size: 18),
                            label: const Text('Play Top Tracks'),
                          ),
                        ],
                        if ((profile?.bio ?? '').isNotEmpty) ...[
                          const SizedBox(height: 16),
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.all(14),
                            decoration: BoxDecoration(
                              color: p.card,
                              borderRadius: BorderRadius.circular(18),
                              border: Border.all(color: p.border),
                            ),
                            child: Text(
                              profile!.bio,
                              maxLines: 4,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12.5,
                                height: 1.45,
                                color: p.mutedInk,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
                if (_loading)
                  const SliverToBoxAdapter(
                    child: Padding(
                      padding: EdgeInsets.all(28),
                      child: Center(
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                    ),
                  ),
                if (topTracks.isNotEmpty) ...[
                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(20, 8, 20, 8),
                    sliver: SliverToBoxAdapter(
                      child: Text(
                        'TOP TRACKS',
                        style: TextStyle(
                          fontSize: 11,
                          letterSpacing: 1.0,
                          fontWeight: FontWeight.w700,
                          color: p.mutedInk,
                        ),
                      ),
                    ),
                  ),
                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
                    sliver: SliverList.separated(
                      itemCount: topTracks.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 8),
                      itemBuilder: (context, index) {
                        final track = widget.library.enrichTrack(topTracks[index]);
                        final isCurrent =
                            widget.player.currentTrack?.id == track.id;
                        return OffbeatTapScale(
                          onTap: () => widget.player.playTrack(
                            track,
                            queueContext: topTracks,
                          ),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 10,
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
                                  width: 22,
                                  child: Text(
                                    '${index + 1}',
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w700,
                                      color: isCurrent ? p.accent : p.mutedInk,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                ClipRRect(
                                  borderRadius: BorderRadius.circular(10),
                                  child: Container(
                                    width: 44,
                                    height: 44,
                                    color: p.secondary,
                                    child: track.artworkUrl != null &&
                                            track.artworkUrl!.isNotEmpty
                                        ? Image.network(
                                            track.artworkUrl!,
                                            fit: BoxFit.cover,
                                            errorBuilder: (_, _, _) => Icon(
                                              Icons.music_note_rounded,
                                              size: 18,
                                              color: p.mutedInk,
                                            ),
                                          )
                                        : Icon(
                                            Icons.music_note_rounded,
                                            size: 18,
                                            color: p.mutedInk,
                                          ),
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        track.title,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 13.5,
                                          fontWeight: FontWeight.w600,
                                          color: isCurrent ? p.accent : p.ink,
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        track.album.isNotEmpty
                                            ? '${track.album} • ${track.formattedDuration}'
                                            : track.formattedDuration,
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
                if (profile != null && profile.albums.isNotEmpty) ...[
                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(20, 6, 20, 10),
                    sliver: SliverToBoxAdapter(
                      child: Text(
                        'ALBUMS & SINGLES',
                        style: TextStyle(
                          fontSize: 11,
                          letterSpacing: 1.0,
                          fontWeight: FontWeight.w700,
                          color: p.mutedInk,
                        ),
                      ),
                    ),
                  ),
                  SliverToBoxAdapter(
                    child: SizedBox(
                      height: 196,
                      child: ListView.separated(
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        scrollDirection: Axis.horizontal,
                        itemCount: profile.albums.length,
                        separatorBuilder: (_, _) => const SizedBox(width: 12),
                        itemBuilder: (context, index) {
                          final album = profile.albums[index];
                          return OffbeatTapScale(
                            onTap: () {
                              Navigator.of(context).push(
                                MaterialPageRoute<void>(
                                  builder: (_) => AlbumDetailScreen(
                                    album: album,
                                    metadata: widget.metadata,
                                    library: widget.library,
                                    player: widget.player,
                                  ),
                                ),
                              );
                            },
                            child: SizedBox(
                              width: 136,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Container(
                                    width: 136,
                                    height: 136,
                                    decoration: BoxDecoration(
                                      color: p.secondary,
                                      borderRadius: BorderRadius.circular(18),
                                      border: Border.all(color: p.border),
                                    ),
                                    child: ClipRRect(
                                      borderRadius: BorderRadius.circular(17),
                                      child: album.coverUrl != null &&
                                              album.coverUrl!.isNotEmpty
                                          ? Image.network(
                                              album.coverUrl!,
                                              fit: BoxFit.cover,
                                              errorBuilder: (_, _, _) => Icon(
                                                Icons.album_rounded,
                                                color: p.mutedInk,
                                              ),
                                            )
                                          : Icon(
                                              Icons.album_rounded,
                                              color: p.mutedInk,
                                            ),
                                    ),
                                  ),
                                  const SizedBox(height: 8),
                                  Text(
                                    album.title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w600,
                                      color: p.ink,
                                    ),
                                  ),
                                  Text(
                                    album.releaseYear.isNotEmpty
                                        ? '${album.recordType} • ${album.releaseYear}'
                                        : album.recordType,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 11,
                                      color: p.mutedInk,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                  ),
                ],
                if (profile != null && profile.similarArtists.isNotEmpty) ...[
                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(20, 14, 20, 10),
                    sliver: SliverToBoxAdapter(
                      child: Text(
                        'SIMILAR ARTISTS',
                        style: TextStyle(
                          fontSize: 11,
                          letterSpacing: 1.0,
                          fontWeight: FontWeight.w700,
                          color: p.mutedInk,
                        ),
                      ),
                    ),
                  ),
                  SliverToBoxAdapter(
                    child: SizedBox(
                      height: 122,
                      child: ListView.separated(
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        scrollDirection: Axis.horizontal,
                        itemCount: profile.similarArtists.length,
                        separatorBuilder: (_, _) => const SizedBox(width: 14),
                        itemBuilder: (context, index) {
                          final sim = profile.similarArtists[index];
                          return OffbeatTapScale(
                            onTap: () {
                              Navigator.of(context).push(
                                MaterialPageRoute<void>(
                                  builder: (_) => ArtistProfileScreen(
                                    artistName: sim.name,
                                    metadata: widget.metadata,
                                    library: widget.library,
                                    player: widget.player,
                                  ),
                                ),
                              );
                            },
                            child: SizedBox(
                              width: 82,
                              child: Column(
                                children: [
                                  Container(
                                    width: 72,
                                    height: 72,
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      color: p.secondary,
                                      border: Border.all(color: p.border),
                                    ),
                                    child: ClipOval(
                                      child: sim.imageUrl != null &&
                                              sim.imageUrl!.isNotEmpty
                                          ? Image.network(
                                              sim.imageUrl!,
                                              fit: BoxFit.cover,
                                              errorBuilder: (_, _, _) => Icon(
                                                Icons.person_rounded,
                                                color: p.mutedInk,
                                              ),
                                            )
                                          : Icon(
                                              Icons.person_rounded,
                                              color: p.mutedInk,
                                            ),
                                    ),
                                  ),
                                  const SizedBox(height: 8),
                                  Text(
                                    sim.name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w600,
                                      color: p.ink,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                  ),
                ],
                const SliverToBoxAdapter(child: SizedBox(height: 36)),
              ],
            );
          },
        ),
      ),
    );
  }
}
