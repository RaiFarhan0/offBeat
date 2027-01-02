import 'dart:async';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../data/services/music_metadata_service.dart';
import '../../../data/services/spotify_import_service.dart';
import '../../../data/services/youtube_music_service.dart';
import '../../../domain/models/playlist.dart';
import '../../../domain/models/sync_state.dart';
import '../../../domain/models/track.dart';
import '../../core/motion_widgets.dart';
import '../../core/offbeat_theme.dart';
import '../../view_models/audio_player_viewmodel.dart';
import '../../view_models/library_viewmodel.dart';
import '../discovery/album_detail_screen.dart';
import '../discovery/artist_profile_screen.dart';
import '../library/add_to_playlist_sheet.dart';
import '../stats/stats_screen.dart';

/// Redesigned Home discovery screen with Favorite Artists, Recently Played, and Recommended Songs.
class HomeScreen extends StatefulWidget {
  const HomeScreen({
    super.key,
    required this.library,
    required this.player,
    required this.youtube,
    required this.onOpenNowPlaying,
    required this.onOpenLibraryPlaylist,
    this.metadata,
    this.isDesktopShell = false,
  });

  final LibraryViewModel library;
  final AudioPlayerViewModel player;
  final YouTubeMusicService youtube;
  final MusicMetadataService? metadata;
  final VoidCallback onOpenNowPlaying;
  final ValueChanged<OffbeatPlaylist> onOpenLibraryPlaylist;
  final bool isDesktopShell;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  static const String _kUnpinHintSeenKey = 'offbeat_unpin_hint_seen';

  List<Track> _liveRecommended = const [];
  bool _loadingRecs = false;
  bool _fetchedInitialRecs = false;
  String? _similarSubject;
  List<SpotifyHomeCardItem> _similarArtists = const [];
  bool _loadingSimilar = false;
  bool _unpinHintLoaded = false;
  bool _showUnpinHint = false;
  bool _unpinHintPersisted = false;

  @override
  void initState() {
    super.initState();
    unawaited(_loadUnpinHintState());
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _refreshRecommendations(silent: true);
      if (widget.library.isSpotifyConnected && !widget.library.offlineMode) {
        unawaited(widget.library.loadSpotifyHomeFeed());
        unawaited(_refreshSimilarArtists());
      }
    });
  }

  Future<void> _loadUnpinHintState() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final seen = prefs.getBool(_kUnpinHintSeenKey) ?? false;
      if (!mounted) return;
      setState(() {
        _unpinHintLoaded = true;
        _showUnpinHint = !seen;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _unpinHintLoaded = true;
        _showUnpinHint = false;
      });
    }
  }

  Future<void> _markUnpinHintSeen() async {
    if (_unpinHintPersisted) return;
    _unpinHintPersisted = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_kUnpinHintSeenKey, true);
    } catch (_) {}
  }

  String _greeting() {
    final spGreeting = widget.library.spotifyHomeFeed?.greeting;
    if (widget.library.isSpotifyConnected &&
        !widget.library.offlineMode &&
        spGreeting != null &&
        spGreeting.trim().isNotEmpty) {
      return spGreeting.trim();
    }
    final h = DateTime.now().hour;
    if (h < 12) return 'Good morning';
    if (h < 17) return 'Good afternoon';
    return 'Good evening';
  }

  List<({String title, String subtitle, String? artworkUrl, List<Track> tracks})>
      _buildListeningMixes() {
    final mixes =
        <({String title, String subtitle, String? artworkUrl, List<Track> tracks})>[];
    final recentIds = widget.library.recentTracks.map((t) => t.id).toSet();

    // 1. Liked on Spotify, not played here (Meld's unplayedLikes mix).
    final unplayedLikes = widget.library.spotifyLikedTracks
        .where((t) => !recentIds.contains(t.id))
        .map(widget.library.enrichTrack)
        .take(40)
        .toList();
    if (unplayedLikes.length >= 3) {
      mixes.add((
        title: 'Liked on Spotify, Not Played',
        subtitle: '${unplayedLikes.length} tracks • From your Spotify likes',
        artworkUrl: unplayedLikes
            .map((t) => t.artworkUrl)
            .firstWhere((u) => u != null && u.isNotEmpty, orElse: () => null),
        tracks: unplayedLikes,
      ));
    }

    // 2. Artist Mixes from top played/favorite artists.
    final all = widget.library.allTracks;
    for (final artist in _favoriteArtists().take(4)) {
      final lower = artist.name.toLowerCase();
      final artistTracks = all
          .where((t) => t.artist.toLowerCase().contains(lower))
          .take(25)
          .toList();
      if (artistTracks.length >= 2) {
        mixes.add((
          title: '${artist.name} Mix',
          subtitle: '${artistTracks.length} tracks • Made from your listening',
          artworkUrl: artist.sampleTrack.artworkUrl,
          tracks: artistTracks,
        ));
      }
    }
    return mixes;
  }

  List<Track> _buildForgottenFavorites() {
    final recentIds = widget.library.recentTracks.take(8).map((t) => t.id).toSet();
    final seen = <String>{};
    final out = <Track>[];
    for (final t in [...widget.library.likedTracks, ...widget.library.allTracks]) {
      if (recentIds.contains(t.id)) continue;
      if (widget.library.offlineMode && !t.isOfflineReady) continue;
      if (seen.add(t.id)) out.add(t);
      if (out.length >= 12) break;
    }
    return out;
  }

  Future<void> _refreshSimilarArtists() async {
    if (_loadingSimilar ||
        !widget.library.isSpotifyConnected ||
        widget.library.offlineMode) {
      return;
    }
    final favs = _favoriteArtists();
    if (favs.isEmpty) return;
    final subject = favs.first.name;
    if (_similarSubject == subject && _similarArtists.isNotEmpty) return;
    _loadingSimilar = true;
    try {
      final res = await widget.library.searchSpotify(subject);
      if (res == null || res.artists.isEmpty) return;
      final overview = await widget.library.fetchSpotifyArtistOverview(
        res.artists.first.id,
      );
      if (overview == null) return;
      final heard = favs.map((f) => f.name.toLowerCase()).toSet();
      final filtered = overview.relatedArtists
          .where((a) => !heard.contains(a.title.toLowerCase()))
          .take(10)
          .toList();
      if (mounted && filtered.length >= 2) {
        setState(() {
          _similarSubject = subject;
          _similarArtists = filtered;
        });
      }
    } catch (_) {
    } finally {
      _loadingSimilar = false;
    }
  }

  List<({String title, String artist, String? artworkUrl, List<Track> tracks})>
      _buildFinishTheseAlbums() {
    if (widget.library.recentTracks.isEmpty) return const [];
    final byAlbum = <String, List<Track>>{};
    final seenTrackIds = <String>{};
    for (final t in widget.library.recentTracks) {
      if (!seenTrackIds.add(t.id)) continue;
      final alb = t.album.trim();
      if (alb.isEmpty || alb.toLowerCase() == 'single') continue;
      final key = '${t.artist.split(',').first.trim().toLowerCase()}::$alb';
      byAlbum.putIfAbsent(key, () => <Track>[]).add(t);
    }

    final out = <({
      String title,
      String artist,
      String? artworkUrl,
      List<Track> tracks,
    })>[];
    for (final entry in byAlbum.entries) {
      final list = entry.value;
      if (list.isNotEmpty && list.length <= 3) {
        final sample = list.first;
        out.add((
          title: sample.album,
          artist: sample.artist,
          artworkUrl: sample.artworkUrl,
          tracks: list,
        ));
      }
      if (out.length >= 8) break;
    }
    return out;
  }

  /// Extracts ranked favorite artists from recent plays, liked songs, and playlists.
  List<({String name, Track sampleTrack, int count})> _favoriteArtists() {
    final counts = <String, int>{};
    final samples = <String, Track>{};

    void addTrack(Track t, int weight) {
      final raw = t.artist.split(',').first.trim();
      if (raw.isEmpty || raw == 'Unknown Artist' || raw == 'Local Library') return;
      counts[raw] = (counts[raw] ?? 0) + weight;
      samples.putIfAbsent(raw, () => t);
    }

    for (final t in widget.library.recentTracks) {
      addTrack(t, 4);
    }
    for (final t in widget.library.likedTracks) {
      addTrack(t, 3);
    }
    for (final t in widget.library.allTracks) {
      addTrack(t, 1);
    }

    final list = counts.entries
        .map((e) => (name: e.key, sampleTrack: samples[e.key]!, count: e.value))
        .toList()
      ..sort((a, b) => b.count.compareTo(a.count));

    return list.take(10).toList();
  }

  List<Track> _buildRecommendedTracks() {
    final seenIds = <String>{};
    final result = <Track>[];

    for (final t in _liveRecommended) {
      if (seenIds.add(t.id)) result.add(widget.library.enrichTrack(t));
    }
    for (final t in widget.library.allTracks.reversed) {
      if (seenIds.add(t.id)) result.add(t);
    }
    if (widget.library.offlineMode) {
      return result.where((t) => t.isOfflineReady).take(12).toList();
    }
    return result.take(12).toList();
  }

  Future<void> _refreshRecommendations({bool silent = false}) async {
    if (_loadingRecs || widget.library.offlineMode) return;
    if (silent && _fetchedInitialRecs) return;
    _fetchedInitialRecs = true;

    final seedTracks = widget.library.recentTracks.isNotEmpty
        ? widget.library.recentTracks
        : widget.library.allTracks;
    if (seedTracks.isEmpty) return;

    if (mounted) setState(() => _loadingRecs = true);
    try {
      final seed = seedTracks.first;
      final vid = seed.youtubeVideoId;
      List<Track> recs;
      if (vid != null && vid.isNotEmpty) {
        recs = await widget.youtube.fetchRelatedTracks(vid, limit: 8);
      } else {
        recs = await widget.youtube.searchTracks('${seed.artist} top songs', limit: 6);
      }
      if (mounted && recs.isNotEmpty) {
        setState(() => _liveRecommended = recs);
      }
    } catch (_) {
      // Fall back gracefully to library tracks when offline.
    } finally {
      if (mounted) setState(() => _loadingRecs = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final artists = _favoriteArtists();
    final recent = widget.library.recentTracks.take(8).toList();
    final forgotten = _buildForgottenFavorites();
    final mixes = _buildListeningMixes();
    final finishAlbums = _buildFinishTheseAlbums();
    final recommended = _buildRecommendedTracks();
    final playlists = widget.library.playlists;
    final pins = widget.library.speedDialPins;
    final spFeed = widget.library.spotifyHomeFeed;
    final showSpotifyHome =
        widget.library.isSpotifyConnected && !widget.library.offlineMode;
    final categories = widget.library.spotifyHomeCategories;

    return RefreshIndicator(
      color: p.ink,
      backgroundColor: p.card,
      onRefresh: () async {
        await Future.wait([
          _refreshRecommendations(),
          if (showSpotifyHome)
            widget.library.loadSpotifyHomeFeed(forceRefresh: true),
          if (showSpotifyHome) _refreshSimilarArtists(),
        ]);
      },
      child: CustomScrollView(
        physics: OffbeatMotion.scrollPhysics(
          context,
          isDesktop: widget.isDesktopShell,
        ),
        slivers: [
          if (!widget.isDesktopShell)
            OffbeatLargeTitleSliver(
              title: 'offBeat',
              subtitle: _greeting(),
              isDesktop: false,
              horizontalPadding: 16,
              trailing: _buildHeaderActionChips(p),
            ),
          SliverPadding(
            padding: EdgeInsets.fromLTRB(
              widget.isDesktopShell ? 24 : 16,
              widget.isDesktopShell ? 24 : 8,
              widget.isDesktopShell ? 24 : 16,
              widget.isDesktopShell ? 32 : 144,
            ),
            sliver: SliverList.list(
              children: [
                if (widget.isDesktopShell) ...[
                  _buildHeader(p),
                  const SizedBox(height: 16),
                ],

          if (widget.library.offlineMode) _buildOfflineBanner(p),
          if (_shouldShowHandoffBanner()) _buildHandoffBanner(p),

          // 0. Spotify Music Category Chips (Meld Browse Hub)
          if (showSpotifyHome && categories.isNotEmpty) ...[
            _buildCategoryChips(p, categories),
            const SizedBox(height: 16),
          ],

          if (showSpotifyHome && widget.library.loadingSpotifyHome && spFeed == null)
            Padding(
              padding: const EdgeInsets.only(bottom: 16),
              child: LinearProgressIndicator(
                minHeight: 2,
                backgroundColor: p.secondary,
                valueColor: AlwaysStoppedAnimation(p.accent),
              ),
            ),

          // 1. Uniform Speed Dial Grid (pinned + recent/quick mixes together)
          ..._buildSpeedDialSection(
            p: p,
            pins: pins,
            playlists: playlists,
            compactShelf: (showSpotifyHome &&
                    spFeed != null &&
                    spFeed.shelves.any((s) => s.isCompact))
                ? spFeed.shelves.firstWhere((s) => s.isCompact)
                : null,
          ),

          // 1b. Made For You (Listening Mixes from Offbeat History & Spotify Likes)
          if (mixes.isNotEmpty) ...[
            const _SectionHeader(title: 'MADE FOR YOUR LISTENING'),
            const SizedBox(height: 8),
            _buildListeningMixesShelf(p, mixes),
            const SizedBox(height: 24),
          ],

          // 1b-2. Artists Like Top Artist (Meld SpotifyFromListening LIKE_LISTENED)
          if (showSpotifyHome &&
              _similarSubject != null &&
              _similarArtists.isNotEmpty) ...[
            _SectionHeader(
              title: 'ARTISTS LIKE ${_similarSubject!.toUpperCase()}',
            ),
            const SizedBox(height: 10),
            _buildSpotifyCardShelf(p, _similarArtists),
            const SizedBox(height: 22),
          ],

          // 1b-3. Finish These Albums (Meld SpotifyFromListening FINISH_ALBUMS)
          if (finishAlbums.length >= 2) ...[
            const _SectionHeader(title: 'FINISH THESE ALBUMS'),
            const SizedBox(height: 10),
            _buildFinishAlbumsShelf(p, finishAlbums),
            const SizedBox(height: 22),
          ],

          // 1c. Spotify New Releases (from followed artists)
          if (showSpotifyHome &&
              spFeed != null &&
              spFeed.newReleases.isNotEmpty &&
              widget.library.selectedHomeCategoryUri == null) ...[
            const _SectionHeader(title: 'NEW RELEASES FOR YOU'),
            const SizedBox(height: 10),
            _buildSpotifyCardShelf(p, spFeed.newReleases),
            const SizedBox(height: 22),
          ],

          // 1d. Personalized Spotify Home / Category Shelves
          if (showSpotifyHome && spFeed != null)
            ...spFeed.shelves.where((s) => !s.isCompact).map((shelf) {
              return Padding(
                padding: const EdgeInsets.only(bottom: 22),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _SectionHeader(title: shelf.title.toUpperCase()),
                    const SizedBox(height: 10),
                    _buildSpotifyCardShelf(p, shelf.items),
                  ],
                ),
              );
            }),

          // 2. Favorite Artists Carousel
          if (artists.isNotEmpty) ...[
            _SectionHeader(
              title: 'FAVORITE ARTISTS',
              trailing: '${artists.length} artists',
            ),
            const SizedBox(height: 12),
            SizedBox(
              height: 124,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: artists.length,
                separatorBuilder: (_, _) => const SizedBox(width: 14),
                itemBuilder: (_, idx) {
                  final artist = artists[idx];
                  return OffbeatTapScale(
                    onTap: () => _openArtistSheet(context, artist.name),
                    child: SizedBox(
                      width: 86,
                      child: Column(
                        children: [
                          Container(
                            width: 82,
                            height: 82,
                            padding: const EdgeInsets.all(4),
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: p.card,
                              border: Border.all(color: p.border),
                            ),
                            child: OffbeatArtwork(
                              track: artist.sampleTrack,
                              size: 74,
                              circular: true,
                            ),
                          ),
                          const SizedBox(height: 7),
                          Text(
                            artist.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: p.ink,
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
            const SizedBox(height: 20),
          ],

          // 3. Recently Played Strip (when available)
          if (recent.isNotEmpty) ...[
            const _SectionHeader(title: 'JUMP BACK IN'),
            const SizedBox(height: 10),
            SizedBox(
              height: 142,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: recent.length,
                separatorBuilder: (_, _) => const SizedBox(width: 12),
                itemBuilder: (_, idx) {
                  final t = recent[idx];
                  return OffbeatTapScale(
                    onTap: () {
                      unawaited(widget.player.playTrack(t, queueContext: recent));
                      if (!widget.isDesktopShell) widget.onOpenNowPlaying();
                    },
                    child: Container(
                      width: 116,
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: p.card,
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(color: p.border),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          OffbeatArtwork(track: t, size: 72, borderRadius: 12),
                          const SizedBox(height: 8),
                          Text(
                            t.displayTitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: p.ink,
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          Text(
                            t.artist,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(color: p.mutedInk, fontSize: 10.5),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
            const SizedBox(height: 22),
          ],

          // 3b. Forgotten Favorites (Library/Liked tracks not played recently)
          if (forgotten.length >= 3) ...[
            const _SectionHeader(title: 'FORGOTTEN FAVORITES'),
            const SizedBox(height: 10),
            SizedBox(
              height: 142,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: forgotten.length,
                separatorBuilder: (_, _) => const SizedBox(width: 12),
                itemBuilder: (_, idx) {
                  final t = forgotten[idx];
                  return OffbeatTapScale(
                    onTap: () {
                      unawaited(widget.player.playTrack(t, queueContext: forgotten));
                      if (!widget.isDesktopShell) widget.onOpenNowPlaying();
                    },
                    child: Container(
                      width: 116,
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: p.card,
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(color: p.border),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          OffbeatArtwork(track: t, size: 72, borderRadius: 12),
                          const SizedBox(height: 8),
                          Text(
                            t.displayTitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: p.ink,
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          Text(
                            t.artist,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(color: p.mutedInk, fontSize: 10.5),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
            const SizedBox(height: 22),
          ],

          // 4. Recommended Songs Feed
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Text(
                  'RECOMMENDED FOR YOU',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: p.mutedInk,
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.9,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              OffbeatTapScale(
                onTap: () => _refreshRecommendations(),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (_loadingRecs)
                      SizedBox(
                        width: 12,
                        height: 12,
                        child: CircularProgressIndicator(strokeWidth: 1.5, color: p.ink),
                      )
                    else
                      Icon(Icons.refresh_rounded, size: 14, color: p.ink),
                    const SizedBox(width: 4),
                    Text(
                      'Refresh',
                      style: TextStyle(
                        color: p.ink,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),

          if (recommended.isEmpty)
            Container(
              padding: const EdgeInsets.all(22),
              decoration: BoxDecoration(
                color: p.card,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: p.border),
              ),
              child: Text(
                'Play or import a few songs to unlock tailored recommendations.',
                textAlign: TextAlign.center,
                style: TextStyle(color: p.mutedInk, fontSize: 12.5),
              ),
            )
          else
            ...List.generate(recommended.length, (i) {
              final track = recommended[i];
              return OffbeatFadeSlide(
                index: i,
                child: Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: TrackRowCard(
                    track: track,
                    isActive: widget.player.currentTrack?.id == track.id,
                    isPlaying: widget.player.isPlaying,
                    downloadTask: widget.library.downloadTasks
                        .cast<DownloadTaskItem?>()
                        .firstWhere((d) => d?.trackId == track.id, orElse: () => null),
                    onTap: () {
                      unawaited(
                        widget.player.playTrack(track, queueContext: recommended),
                      );
                      if (!widget.isDesktopShell) widget.onOpenNowPlaying();
                    },
                    onDownloadTap: () => widget.library.downloadTrack(track),
                    onQueueTap: () {
                      widget.player.addToQueue(track);
                    },
                    onAddToPlaylistTap: () => showAddToPlaylistSheet(
                      context,
                      library: widget.library,
                      track: track,
                    ),
                  ),
                ),
              );
            }),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildHeaderActionChips(OffbeatPalette p) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        ActionChip(
          visualDensity: VisualDensity.compact,
          padding: const EdgeInsets.symmetric(horizontal: 4),
          avatar: Icon(Icons.bar_chart_rounded, size: 15, color: p.accent),
          label: const Text('Stats', style: TextStyle(fontSize: 12)),
          onPressed: () {
            Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => StatsScreen(library: widget.library),
              ),
            );
          },
        ),
        const SizedBox(width: 8),
        FilterChip(
          visualDensity: VisualDensity.compact,
          padding: const EdgeInsets.symmetric(horizontal: 4),
          selected: widget.library.offlineMode,
          label: Text(
            widget.library.offlineMode
                ? 'Offline'
                : '${widget.library.downloadedTracks.length} Offline',
            style: const TextStyle(fontSize: 12),
          ),
          onSelected: (_) =>
              widget.library.setOfflineMode(!widget.library.offlineMode),
        ),
      ],
    );
  }

  Widget _buildHeader(OffbeatPalette p) {
    final titleBlock = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (!widget.isDesktopShell)
          Text(
            'offBeat',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: p.ink,
              fontSize: 22,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.6,
            ),
          ),
        Text(
          _greeting(),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: widget.isDesktopShell ? p.ink : p.mutedInk,
            fontSize: widget.isDesktopShell ? 24 : 12.5,
            fontWeight:
                widget.isDesktopShell ? FontWeight.w800 : FontWeight.w600,
          ),
        ),
      ],
    );
    final actionChips = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        ActionChip(
          visualDensity: VisualDensity.compact,
          padding: const EdgeInsets.symmetric(horizontal: 4),
          avatar: Icon(Icons.bar_chart_rounded, size: 15, color: p.accent),
          label: const Text('Stats', style: TextStyle(fontSize: 12)),
          onPressed: () {
            Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => StatsScreen(library: widget.library),
              ),
            );
          },
        ),
        const SizedBox(width: 8),
        FilterChip(
          visualDensity: VisualDensity.compact,
          padding: const EdgeInsets.symmetric(horizontal: 4),
          selected: widget.library.offlineMode,
          label: Text(
            widget.library.offlineMode
                ? 'Offline'
                : '${widget.library.downloadedTracks.length} Offline',
            style: const TextStyle(fontSize: 12),
          ),
          onSelected: (_) =>
              widget.library.setOfflineMode(!widget.library.offlineMode),
        ),
      ],
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth < 300) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              titleBlock,
              const SizedBox(height: 8),
              Wrap(spacing: 8, runSpacing: 8, children: [actionChips]),
            ],
          );
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Expanded(child: titleBlock),
            const SizedBox(width: 8),
            actionChips,
          ],
        );
      },
    );
  }

  List<Widget> _buildSpeedDialSection({
    required OffbeatPalette p,
    required List<SpotifyHomeCardItem> pins,
    required List<OffbeatPlaylist> playlists,
    required SpotifyHomeShelf? compactShelf,
  }) {
    final entries = <_SpeedDialEntry>[];
    final seenIds = <String>{};

    for (final pin in pins.take(6)) {
      if (!seenIds.add(pin.id)) continue;
      entries.add(
        _SpeedDialEntry(
          title: pin.title,
          subtitle: pin.subtitle,
          imageUrl: pin.imageUrl,
          circular: pin.kind == SpotifyHomeItemKind.artist,
          isPinned: true,
          onTap: () {
            if (pin.kind == SpotifyHomeItemKind.playlist) {
              final local = widget.library.playlists
                  .cast<OffbeatPlaylist?>()
                  .firstWhere((pl) => pl?.id == pin.id, orElse: () => null);
              if (local != null) {
                widget.onOpenLibraryPlaylist(local);
                return;
              }
            }
            _handleSpotifyCardTap(context, pin);
          },
          onLongPress: () => _togglePinWithToast(pin),
        ),
      );
    }

    if (compactShelf != null) {
      for (final item in compactShelf.items) {
        if (entries.length >= 8) break;
        if (!seenIds.add(item.id)) continue;
        entries.add(
          _SpeedDialEntry(
            title: item.title,
            subtitle: item.subtitle,
            imageUrl: item.imageUrl,
            circular: item.kind == SpotifyHomeItemKind.artist,
            isPinned: false,
            onTap: () => _handleSpotifyCardTap(context, item),
            onLongPress: () => _togglePinWithToast(item),
          ),
        );
      }
    } else {
      for (final pl in playlists) {
        if (entries.length >= 8) break;
        if (!seenIds.add(pl.id)) continue;
        entries.add(
          _SpeedDialEntry(
            title: pl.name,
            subtitle: '${pl.tracks.length} tracks',
            imageUrl: pl.artworkUrl,
            circular: false,
            isPinned: false,
            fallbackIcon: Icons.queue_music_rounded,
            onTap: () => widget.onOpenLibraryPlaylist(pl),
          ),
        );
      }
    }

    if (entries.isEmpty) return const [];

    final showHint = pins.isNotEmpty && _unpinHintLoaded && _showUnpinHint;
    if (showHint) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        unawaited(_markUnpinHintSeen());
      });
    }

    return [
      _SectionHeader(
        title: 'SPEED DIAL',
        trailing: showHint ? 'Long-press to unpin' : null,
      ),
      const SizedBox(height: 8),
      LayoutBuilder(
        builder: (context, constraints) {
          final width = constraints.maxWidth;
          final cols = pickSpeedDialColumns(
            itemCount: entries.length,
            width: width,
            isDesktop: widget.isDesktopShell,
          );
          const spacing = 8.0;
          final itemWidth =
              ((width - spacing * (cols - 1)) / cols).clamp(0.0, double.infinity);

          return Wrap(
            spacing: spacing,
            runSpacing: spacing,
            children: entries.map((entry) {
              return SizedBox(
                width: itemWidth,
                height: 64,
                child: GestureDetector(
                  onLongPress: entry.onLongPress,
                  child: OffbeatTapScale(
                    onTap: entry.onTap,
                    child: Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: p.card,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(
                          color: entry.isPinned
                              ? p.accent.withValues(alpha: 0.42)
                              : p.border,
                        ),
                      ),
                      child: Row(
                        children: [
                          if (entry.imageUrl != null && entry.imageUrl!.isNotEmpty)
                            _SpotifyCardThumb(
                              imageUrl: entry.imageUrl,
                              title: entry.title,
                              size: 44,
                              circular: entry.circular,
                              borderRadius: 10,
                            )
                          else if (entry.fallbackIcon != null)
                            Container(
                              width: 44,
                              height: 44,
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(10),
                                color: p.secondaryContainer,
                              ),
                              alignment: Alignment.center,
                              child: Icon(
                                entry.fallbackIcon,
                                color: p.onSecondaryContainer,
                                size: 20,
                              ),
                            )
                          else
                            _SpotifyCardThumb(
                              imageUrl: null,
                              title: entry.title,
                              size: 44,
                              circular: entry.circular,
                              borderRadius: 10,
                            ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  entry.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: p.ink,
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  entry.subtitle,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: p.mutedInk,
                                    fontSize: 10.5,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          if (entry.isPinned) ...[
                            const SizedBox(width: 4),
                            Icon(Icons.push_pin_rounded, size: 13, color: p.accent),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
              );
            }).toList(),
          );
        },
      ),
      const SizedBox(height: 24),
    ];
  }

  Widget _buildFinishAlbumsShelf(
    OffbeatPalette p,
    List<({String title, String artist, String? artworkUrl, List<Track> tracks})>
        albums,
  ) {
    return SizedBox(
      height: 176,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: albums.length,
        separatorBuilder: (_, _) => const SizedBox(width: 8),
        itemBuilder: (_, idx) {
          final alb = albums[idx];
          return OffbeatTapScale(
            onTap: () => _openTracksCollectionSheet(
              context,
              title: alb.title,
              subtitle: '${alb.artist} • ${alb.tracks.length} heard',
              artworkUrl: alb.artworkUrl,
              tracks: alb.tracks,
            ),
            child: Container(
              width: 136,
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: p.card,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: p.border),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _SpotifyCardThumb(
                    imageUrl: alb.artworkUrl,
                    title: alb.title,
                    size: 96,
                    borderRadius: 12,
                  ),
                  const SizedBox(height: 8),
                  Expanded(
                    child: Text(
                      alb.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: p.ink,
                        fontSize: 12,
                        height: 1.2,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  Text(
                    alb.artist,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: p.mutedInk, fontSize: 10.5),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Future<void> _togglePinWithToast(SpotifyHomeCardItem item) async {
    final wasPinned = widget.library.isSpeedDialPinned(item.id);
    await widget.library.toggleSpeedDialPin(item);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          wasPinned
              ? 'Removed "${item.title}" from Speed Dial'
              : 'Pinned "${item.title}" to Speed Dial',
        ),
      ),
    );
  }

  Widget _buildOfflineBanner(OffbeatPalette p) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
      decoration: BoxDecoration(
        color: p.tertiaryContainer,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        children: [
          Icon(Icons.offline_pin_rounded, size: 18, color: p.onTertiaryContainer),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              'Offline Mode active — showing downloaded & local tracks only.',
              style: TextStyle(
                color: p.onTertiaryContainer,
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }

  bool _shouldShowHandoffBanner() {
    final s = widget.library.syncState;
    if (!s.hasHandoff) return false;
    final current = widget.player.currentTrack;
    if (current != null && current.id == s.handoffTrackId) {
      if (widget.player.isPlaying) return false;
      final localDevice = widget.library.localDeviceName;
      if (s.handoffDeviceName == localDevice) return false;
    }
    return true;
  }

  Widget _buildHandoffBanner(OffbeatPalette p) {
    final s = widget.library.syncState;
    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: p.primaryContainer.withValues(alpha: 0.72),
        borderRadius: BorderRadius.circular(22),
      ),
      child: Row(
        children: [
          Icon(Icons.devices_rounded, size: 19, color: p.onPrimaryContainer),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              'Resume "${s.handoffTrackTitle}" from ${s.handoffDeviceName ?? "other device"} (${s.formattedHandoffTime})',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: p.onPrimaryContainer,
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          const SizedBox(width: 8),
          FilledButton(
            onPressed: () {
              final match = widget.library.allTracks
                  .cast<Track?>()
                  .firstWhere((t) => t?.id == s.handoffTrackId, orElse: () => null);
              if (match != null) {
                widget.player.playTrack(
                  match,
                  startAt: Duration(seconds: s.handoffPositionSeconds),
                );
              } else {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(
                      '"${s.handoffTrackTitle}" is not in your synced library yet.',
                    ),
                  ),
                );
              }
            },
            style: FilledButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              minimumSize: Size.zero,
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            child: const Text('Resume', style: TextStyle(fontSize: 11.5)),
          ),
        ],
      ),
    );
  }

  Widget _buildCategoryChips(
    OffbeatPalette p,
    List<SpotifyHomeCategory> categories,
  ) {
    final selectedUri = widget.library.selectedHomeCategoryUri;
    return SizedBox(
      height: 44,
      child: ListView(
        scrollDirection: Axis.horizontal,
        children: [
          _CategoryChip(
            label: 'All',
            selected: selectedUri == null,
            onTap: () => widget.library.loadSpotifyHomeFeed(clearCategory: true),
          ),
          const SizedBox(width: 8),
          ...categories.map((cat) {
            return Padding(
              padding: const EdgeInsets.only(right: 8),
              child: _CategoryChip(
                label: cat.title,
                selected: selectedUri == cat.uri,
                onTap: () => widget.library.loadSpotifyHomeFeed(
                  categoryUri: selectedUri == cat.uri ? null : cat.uri,
                  clearCategory: selectedUri == cat.uri,
                ),
              ),
            );
          }),
        ],
      ),
    );
  }

  Widget _buildListeningMixesShelf(
    OffbeatPalette p,
    List<({String title, String subtitle, String? artworkUrl, List<Track> tracks})>
        mixes,
  ) {
    return SizedBox(
      height: 176,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: mixes.length,
        separatorBuilder: (_, _) => const SizedBox(width: 8),
        itemBuilder: (_, idx) {
          final mix = mixes[idx];
          return OffbeatTapScale(
            onTap: () => _openTracksCollectionSheet(
              context,
              title: mix.title,
              subtitle: mix.subtitle,
              artworkUrl: mix.artworkUrl,
              tracks: mix.tracks,
            ),
            child: Container(
              width: 136,
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: p.card,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: p.border),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _SpotifyCardThumb(
                    imageUrl: mix.artworkUrl,
                    title: mix.title,
                    size: 96,
                    borderRadius: 12,
                  ),
                  const SizedBox(height: 8),
                  Expanded(
                    child: Text(
                      mix.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: p.ink,
                        fontSize: 12,
                        height: 1.2,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  Text(
                    mix.subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: p.mutedInk, fontSize: 10.5),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildSpotifyCardShelf(
    OffbeatPalette p,
    List<SpotifyHomeCardItem> items,
  ) {
    return SizedBox(
      height: 176,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: items.length,
        separatorBuilder: (_, _) => const SizedBox(width: 8),
        itemBuilder: (_, idx) {
          final item = items[idx];
          final isArtist = item.kind == SpotifyHomeItemKind.artist;
          return GestureDetector(
            onLongPress: () => _togglePinWithToast(item),
            child: OffbeatTapScale(
              onTap: () => _handleSpotifyCardTap(context, item),
              child: Container(
                width: 136,
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: p.card,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: p.border),
                ),
                child: Column(
                  crossAxisAlignment:
                      isArtist ? CrossAxisAlignment.center : CrossAxisAlignment.start,
                  children: [
                    _SpotifyCardThumb(
                      imageUrl: item.imageUrl,
                      title: item.title,
                      size: 96,
                      circular: isArtist,
                      borderRadius: 12,
                    ),
                    const SizedBox(height: 8),
                    Expanded(
                      child: Text(
                        item.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        textAlign: isArtist ? TextAlign.center : TextAlign.start,
                        style: TextStyle(
                          color: p.ink,
                          fontSize: 12,
                          height: 1.2,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    Text(
                      item.subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: isArtist ? TextAlign.center : TextAlign.start,
                      style: TextStyle(color: p.mutedInk, fontSize: 10.5),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Future<void> _handleSpotifyCardTap(
    BuildContext context,
    SpotifyHomeCardItem item,
  ) async {
    if (item.kind == SpotifyHomeItemKind.artist) {
      _openArtistSheet(context, item.title);
      return;
    }

    if (item.kind == SpotifyHomeItemKind.playlist) {
      final existing = widget.library.playlists.cast<OffbeatPlaylist?>().firstWhere(
            (pl) => pl?.spotifyPlaylistId == item.id,
            orElse: () => null,
          );
      if (existing != null && existing.tracks.isNotEmpty) {
        widget.onOpenLibraryPlaylist(existing);
        return;
      }
    }

    var spinnerOpen = true;
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => const PopScope(
        canPop: false,
        child: Center(
          child: CircularProgressIndicator(strokeWidth: 2),
        ),
      ),
    ).whenComplete(() => spinnerOpen = false);

    void closeSpinner() {
      if (spinnerOpen && context.mounted) {
        spinnerOpen = false;
        Navigator.of(context, rootNavigator: true).pop();
      }
    }

    try {
      if (item.kind == SpotifyHomeItemKind.playlist) {
        final pl = await widget.library.fetchSpotifyPlaylistById(item.id);
        if (!context.mounted) return;
        closeSpinner();
        if (pl == null || pl.tracks.isEmpty) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Could not load playlist tracks.')),
          );
          return;
        }
        _openTracksCollectionSheet(
          context,
          title: pl.name,
          subtitle: '${pl.tracks.length} tracks • Spotify',
          artworkUrl: pl.artworkUrl ?? item.imageUrl,
          tracks: pl.tracks,
          savablePlaylist: pl,
        );
      } else {
        final albumData = await widget.library.fetchSpotifyAlbumById(
          item.id,
          albumTitleHint: item.title,
        );
        if (!context.mounted) return;
        closeSpinner();
        if (albumData == null || albumData.tracks.isEmpty) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Could not load album tracks offline or online.'),
            ),
          );
          return;
        }
        final svc = widget.metadata ?? MusicMetadataService();
        final summary = AlbumSummary(
          id: item.id,
          title: albumData.title,
          artistName: albumData.artist,
          coverUrl: albumData.artworkUrl ?? item.imageUrl,
          releaseYear: albumData.releaseYear,
        );
        await Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => AlbumDetailScreen(
              album: summary,
              initialDetail: AlbumDetailData(
                album: summary,
                tracks: albumData.tracks,
              ),
              metadata: svc,
              library: widget.library,
              player: widget.player,
            ),
          ),
        );
      }
    } catch (e) {
      if (!context.mounted) return;
      closeSpinner();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Failed to load: ${YouTubeMusicService.formatUserFriendlyError(e)}',
          ),
        ),
      );
    }
  }

  void _openTracksCollectionSheet(
    BuildContext context, {
    required String title,
    required String subtitle,
    required List<Track> tracks,
    String? artworkUrl,
    OffbeatPlaylist? savablePlaylist,
  }) {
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
          initialChildSize: 0.72,
          maxChildSize: 0.92,
          builder: (_, scrollCtrl) {
            return Padding(
              padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      _SpotifyCardThumb(
                        imageUrl: artworkUrl,
                        title: title,
                        size: 56,
                        borderRadius: 14,
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              title,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: p.ink,
                                fontSize: 16,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              subtitle,
                              style: TextStyle(color: p.mutedInk, fontSize: 12),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      FilledButton.icon(
                        onPressed: tracks.isEmpty
                            ? null
                            : () {
                                Navigator.of(ctx).pop();
                                unawaited(
                                  widget.player.playTrack(
                                    tracks.first,
                                    queueContext: tracks,
                                  ),
                                );
                                if (!widget.isDesktopShell) {
                                  widget.onOpenNowPlaying();
                                }
                              },
                        icon: const Icon(Icons.play_arrow_rounded, size: 18),
                        label: const Text('Play All'),
                      ),
                      if (savablePlaylist != null) ...[
                        const SizedBox(width: 8),
                        FilledButton.tonal(
                          onPressed: () async {
                            await widget.library
                                .saveExternalPlaylist(savablePlaylist);
                            if (!ctx.mounted) return;
                            Navigator.of(ctx).pop();
                            widget.onOpenLibraryPlaylist(savablePlaylist);
                          },
                          child: const Text('Save to Library'),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 14),
                  Expanded(
                    child: ListView.separated(
                      controller: scrollCtrl,
                      itemCount: tracks.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 8),
                      itemBuilder: (_, idx) {
                        final t = widget.library.enrichTrack(tracks[idx]);
                        return TrackRowCard(
                          track: t,
                          isActive: widget.player.currentTrack?.id == t.id,
                          isPlaying: widget.player.isPlaying,
                          onTap: () {
                            Navigator.of(ctx).pop();
                            unawaited(
                              widget.player.playTrack(t, queueContext: tracks),
                            );
                            if (!widget.isDesktopShell) {
                              widget.onOpenNowPlaying();
                            }
                          },
                          onDownloadTap: () => widget.library.downloadTrack(t),
                          onQueueTap: () => widget.player.addToQueue(t),
                          onAddToPlaylistTap: () => showAddToPlaylistSheet(
                            context,
                            library: widget.library,
                            track: t,
                          ),
                        );
                      },
                    ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  void _openArtistSheet(BuildContext context, String artistName) {
    final svc = widget.metadata ?? MusicMetadataService();
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ArtistProfileScreen(
          artistName: artistName,
          metadata: svc,
          library: widget.library,
          player: widget.player,
        ),
      ),
    );
  }
}

/// Chooses a Speed Dial column count so desktop grids avoid a single orphan card on the last row.
int pickSpeedDialColumns({
  required int itemCount,
  required double width,
  required bool isDesktop,
}) {
  if (!isDesktop) return 2;
  final maxCols = width >= 760 ? 4 : (width >= 480 ? 3 : 2);
  if (itemCount <= 1) return 1;
  final cap = itemCount < maxCols ? itemCount : maxCols;
  for (var cols = cap; cols >= 2; cols--) {
    if (itemCount % cols != 1) {
      return cols;
    }
  }
  return cap;
}

class _SpeedDialEntry {
  const _SpeedDialEntry({
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.imageUrl,
    this.circular = false,
    this.isPinned = false,
    this.fallbackIcon,
    this.onLongPress,
  });

  final String title;
  final String subtitle;
  final String? imageUrl;
  final bool circular;
  final bool isPinned;
  final IconData? fallbackIcon;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({required this.title, this.trailing});

  final String title;
  final String? trailing;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Expanded(
          child: Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: p.mutedInk,
              fontSize: 11,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.9,
            ),
          ),
        ),
        if (trailing != null) ...[
          const SizedBox(width: 8),
          Flexible(
            child: Text(
              trailing!,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.end,
              style: TextStyle(
                color: p.mutedInk,
                fontSize: 11,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ],
    );
  }
}

/// Reusable crisp track row card shared across Home, Search, and Playlist screens.
class TrackRowCard extends StatelessWidget {
  const TrackRowCard({
    super.key,
    required this.track,
    required this.isActive,
    required this.isPlaying,
    required this.onTap,
    this.downloadTask,
    this.onDownloadTap,
    this.onQueueTap,
    this.onAddToPlaylistTap,
    this.onRemoveTap,
  });

  final Track track;
  final bool isActive;
  final bool isPlaying;
  final VoidCallback onTap;
  final DownloadTaskItem? downloadTask;
  final VoidCallback? onDownloadTap;
  final VoidCallback? onQueueTap;
  final VoidCallback? onAddToPlaylistTap;
  final VoidCallback? onRemoveTap;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final isDownloading = downloadTask?.status == DownloadStatus.downloading;

    final card = Material(
      color: isActive ? p.secondaryContainer.withValues(alpha: 0.65) : p.card,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(
          color: isActive ? p.accent.withValues(alpha: 0.65) : p.border.withValues(alpha: 0.45),
          width: isActive ? 1.4 : 0.8,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final hasMenu = onAddToPlaylistTap != null || onRemoveTap != null;
              final showInlineDownload = constraints.maxWidth >= 340 &&
                  onDownloadTap != null &&
                  !track.isOfflineReady &&
                  !isDownloading;
              final showBadge = constraints.maxWidth >= 250;
              final showDuration = constraints.maxWidth >= 285;
              return Row(
                children: [
                  Stack(
                    alignment: Alignment.center,
                    children: [
                      OffbeatArtwork(track: track, size: 44, borderRadius: 12),
                      if (isActive)
                        Container(
                          width: 44,
                          height: 44,
                          decoration: BoxDecoration(
                            color: p.card.withValues(alpha: 0.82),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          alignment: Alignment.center,
                          child: OffbeatPlayingBars(isPlaying: isPlaying),
                        ),
                    ],
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          track.displayTitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: isActive ? p.onSecondaryContainer : p.ink,
                            fontSize: 13.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          track.artist,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: p.mutedInk, fontSize: 11.5),
                        ),
                        if (isDownloading) ...[
                          const SizedBox(height: 6),
                          LinearProgressIndicator(
                            value: downloadTask!.progress > 0
                                ? downloadTask!.progress
                                : null,
                            minHeight: 3,
                            backgroundColor: p.secondary,
                            valueColor: AlwaysStoppedAnimation(p.accent),
                            borderRadius: BorderRadius.circular(99),
                          ),
                        ],
                      ],
                    ),
                  ),
                  if (showBadge) ...[
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: track.isOfflineReady
                            ? p.primaryContainer
                            : p.secondary,
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        track.sourceBadgeLabel,
                        style: TextStyle(
                          color: track.isOfflineReady
                              ? p.onPrimaryContainer
                              : p.mutedInk,
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                  if (showInlineDownload)
                    IconButton(
                      onPressed: onDownloadTap,
                      tooltip: 'Save Offline',
                      icon: Icon(
                        Icons.arrow_circle_down_rounded,
                        size: 19,
                        color: p.mutedInk,
                      ),
                      visualDensity: VisualDensity.compact,
                    ),
                  if (onQueueTap != null && !hasMenu && constraints.maxWidth >= 320)
                    IconButton(
                      onPressed: onQueueTap,
                      tooltip: 'Add to Queue',
                      icon: Icon(
                        Icons.playlist_add_rounded,
                        size: 19,
                        color: p.mutedInk,
                      ),
                      visualDensity: VisualDensity.compact,
                    ),
                  if (showDuration) ...[
                    const SizedBox(width: 8),
                    Text(
                      track.formattedDuration,
                      style: TextStyle(
                        color: p.mutedInk,
                        fontSize: 11.5,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                  if (hasMenu)
                    PopupMenuButton<String>(
                      icon: Icon(
                        Icons.more_vert_rounded,
                        size: 18,
                        color: p.mutedInk,
                      ),
                      padding: EdgeInsets.zero,
                      color: p.card,
                      onSelected: (action) {
                        switch (action) {
                          case 'playlist':
                            onAddToPlaylistTap?.call();
                          case 'queue':
                            onQueueTap?.call();
                          case 'download':
                            onDownloadTap?.call();
                          case 'remove':
                            onRemoveTap?.call();
                        }
                      },
                      itemBuilder: (_) => [
                        if (onAddToPlaylistTap != null)
                          PopupMenuItem(
                            value: 'playlist',
                            child: Row(
                              children: [
                                Icon(Icons.playlist_add_rounded, size: 18, color: p.ink),
                                const SizedBox(width: 10),
                                Text('Add to Playlist', style: TextStyle(color: p.ink, fontSize: 13)),
                              ],
                            ),
                          ),
                        if (onQueueTap != null)
                          PopupMenuItem(
                            value: 'queue',
                            child: Row(
                              children: [
                                Icon(Icons.queue_music_rounded, size: 18, color: p.ink),
                                const SizedBox(width: 10),
                                Text('Add to Queue', style: TextStyle(color: p.ink, fontSize: 13)),
                              ],
                            ),
                          ),
                        if (onDownloadTap != null && !track.isOfflineReady && !isDownloading)
                          PopupMenuItem(
                            value: 'download',
                            child: Row(
                              children: [
                                Icon(Icons.download_rounded, size: 18, color: p.ink),
                                const SizedBox(width: 10),
                                Text('Save Offline', style: TextStyle(color: p.ink, fontSize: 13)),
                              ],
                            ),
                          ),
                        if (onRemoveTap != null)
                          const PopupMenuItem(
                            value: 'remove',
                            child: Row(
                              children: [
                                Icon(Icons.remove_circle_outline_rounded, size: 18, color: Color(0xFFB3261E)),
                                SizedBox(width: 10),
                                Text('Remove from Playlist', style: TextStyle(color: Color(0xFFB3261E), fontSize: 13)),
                              ],
                            ),
                          ),
                      ],
                    ),
                ],
              );
            },
          ),
        ),
      ),
    );

    if (onQueueTap == null && onDownloadTap == null) return card;

    final canDownload = onDownloadTap != null && !track.isOfflineReady;
    return Dismissible(
      key: UniqueKey(),
      direction: (onQueueTap != null && canDownload)
          ? DismissDirection.horizontal
          : (onQueueTap != null
              ? DismissDirection.startToEnd
              : DismissDirection.endToStart),
      confirmDismiss: (dir) async {
        if (dir == DismissDirection.startToEnd && onQueueTap != null) {
          onQueueTap!();
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Added "${track.title}" to queue')),
          );
        } else if (dir == DismissDirection.endToStart && canDownload) {
          onDownloadTap!();
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Saving "${track.title}" offline')),
          );
        }
        return false;
      },
      background: Container(
        alignment: Alignment.centerLeft,
        padding: const EdgeInsets.only(left: 16),
        decoration: BoxDecoration(
          color: p.accent.withValues(alpha: 0.14),
          borderRadius: BorderRadius.circular(18),
        ),
        child: Row(
          children: [
            Icon(Icons.playlist_add_rounded, color: p.accent, size: 20),
            const SizedBox(width: 6),
            Text('Queue', style: TextStyle(color: p.accent, fontWeight: FontWeight.w700, fontSize: 12)),
          ],
        ),
      ),
      secondaryBackground: Container(
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: 16),
        decoration: BoxDecoration(
          color: p.secondary,
          borderRadius: BorderRadius.circular(18),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.end,
          children: [
            Text('Save Offline', style: TextStyle(color: p.ink, fontWeight: FontWeight.w700, fontSize: 12)),
            const SizedBox(width: 6),
            Icon(Icons.download_rounded, color: p.ink, size: 19),
          ],
        ),
      ),
      child: card,
    );
  }
}

class _CategoryChip extends StatelessWidget {
  const _CategoryChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return FilterChip(
      label: Text(label),
      selected: selected,
      onSelected: (_) => onTap(),
    );
  }
}

class _SpotifyCardThumb extends StatelessWidget {
  const _SpotifyCardThumb({
    required this.imageUrl,
    required this.title,
    required this.size,
    this.circular = false,
    this.borderRadius = 12,
  });

  final String? imageUrl;
  final String title;
  final double size;
  final bool circular;
  final double borderRadius;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final radius = BorderRadius.circular(circular ? size / 2 : borderRadius);
    final initials = title.trim().isEmpty
        ? 'OB'
        : title
            .trim()
            .split(RegExp(r'\s+'))
            .take(2)
            .map((w) => w.isEmpty ? '' : w[0].toUpperCase())
            .join();
    final fallback = Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        borderRadius: radius,
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [p.primaryContainer, p.tertiaryContainer],
        ),
      ),
      alignment: Alignment.center,
      child: Text(
        initials.isEmpty ? 'OB' : initials,
        style: TextStyle(
          color: p.onPrimaryContainer,
          fontSize: size * 0.28,
          fontWeight: FontWeight.w800,
        ),
      ),
    );

    if (imageUrl == null || imageUrl!.isEmpty) return fallback;
    final decodePx =
        (size * MediaQuery.devicePixelRatioOf(context)).round().clamp(120, 600);
    return ClipRRect(
      borderRadius: radius,
      child: SizedBox(
        width: size,
        height: size,
        child: Image.network(
          imageUrl!,
          fit: BoxFit.cover,
          cacheWidth: decodePx,
          cacheHeight: decodePx,
          errorBuilder: (_, _, _) => fallback,
          loadingBuilder: (_, child, progress) =>
              progress == null ? child : fallback,
        ),
      ),
    );
  }
}
