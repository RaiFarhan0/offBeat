import 'dart:async';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../data/services/multi_platform_import_service.dart';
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
import '../home/home_screen.dart';
import '../library/add_to_playlist_sheet.dart';

enum _SearchSource { youtube, spotify }

enum _SpotifyResultTab { tracks, albums, artists, playlists }

/// Unified search across YouTube Music tracks and direct Spotify Playlist URL import.
class SearchScreen extends StatefulWidget {
  const SearchScreen({
    super.key,
    required this.library,
    required this.player,
    required this.youtube,
    required this.onOpenNowPlaying,
    this.metadata,
    this.isDesktopShell = false,
  });

  final LibraryViewModel library;
  final AudioPlayerViewModel player;
  final YouTubeMusicService youtube;
  final VoidCallback onOpenNowPlaying;
  final MusicMetadataService? metadata;
  final bool isDesktopShell;

  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  static const String _kRecentSearchesKey = 'offbeat_recent_searches';

  final TextEditingController _controller = TextEditingController();
  Timer? _debounceTimer;
  int _suggestionRequestId = 0;
  int _submitRequestId = 0;
  List<String> _suggestions = const [];
  List<String> _recentSearches = const [];
  bool _showSuggestions = false;
  bool _isLoadingSuggestions = false;
  List<Track> _results = const [];
  SpotifySearchResultData? _spotifyResults;
  _SearchSource _source = _SearchSource.youtube;
  _SpotifyResultTab _spotifyTab = _SpotifyResultTab.tracks;
  bool _isSearching = false;
  String? _error;
  String? _successBanner;

  @override
  void initState() {
    super.initState();
    unawaited(_loadRecentSearches());
  }

  Future<void> _loadRecentSearches() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getStringList(_kRecentSearchesKey) ?? const [];
      if (!mounted) return;
      setState(() => _recentSearches = saved);
    } catch (_) {}
  }

  Future<void> _recordRecentSearch(String query) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty ||
        SpotifyImportService.extractPlaylistId(trimmed) != null ||
        YouTubeMusicService.extractPlaylistId(trimmed) != null ||
        MultiPlatformImportService.canHandle(trimmed)) {
      return;
    }
    final next = [
      trimmed,
      ..._recentSearches.where((q) => q.toLowerCase() != trimmed.toLowerCase()),
    ].take(10).toList();
    setState(() => _recentSearches = next);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(_kRecentSearchesKey, next);
    } catch (_) {}
  }

  Future<void> _clearRecentSearches() async {
    setState(() => _recentSearches = const []);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_kRecentSearchesKey);
    } catch (_) {}
  }

  @override
  void dispose() {
    _debounceTimer?.cancel();
    _controller.dispose();
    super.dispose();
  }

  void _handleQueryChanged(String raw) {
    _debounceTimer?.cancel();
    final trimmed = raw.trim();

    if (trimmed.isEmpty ||
        SpotifyImportService.extractPlaylistId(trimmed) != null ||
        YouTubeMusicService.extractPlaylistId(trimmed) != null ||
        MultiPlatformImportService.canHandle(trimmed)) {
      _suggestionRequestId++;
      setState(() {
        _suggestions = const [];
        _showSuggestions = false;
        _isLoadingSuggestions = false;
      });
      return;
    }

    setState(() {
      _showSuggestions = true;
      _isLoadingSuggestions = true;
    });

    _debounceTimer = Timer(const Duration(milliseconds: 260), () {
      _fetchSuggestions(trimmed);
    });
  }

  Future<void> _fetchSuggestions(String query) async {
    if (widget.library.offlineMode) {
      if (mounted) {
        setState(() => _isLoadingSuggestions = false);
      }
      return;
    }
    final reqId = ++_suggestionRequestId;
    try {
      final list = await widget.youtube.fetchSearchSuggestions(query, limit: 7);
      if (!mounted || reqId != _suggestionRequestId || !_showSuggestions) return;
      setState(() {
        _suggestions = list;
        _isLoadingSuggestions = false;
      });
    } catch (_) {
      if (!mounted || reqId != _suggestionRequestId) return;
      setState(() {
        _isLoadingSuggestions = false;
      });
    }
  }

  void _applySuggestionToInput(String suggestion) {
    _controller.value = TextEditingValue(
      text: suggestion,
      selection: TextSelection.collapsed(offset: suggestion.length),
    );
    _handleQueryChanged(suggestion);
  }

  Future<void> _handleSubmit(String raw) async {
    final input = raw.trim();
    if (input.isEmpty) return;

    _debounceTimer?.cancel();
    _suggestionRequestId++;
    FocusScope.of(context).unfocus();
    unawaited(_recordRecentSearch(input));

    setState(() {
      _showSuggestions = false;
      _suggestions = const [];
      _isLoadingSuggestions = false;
      _isSearching = true;
      _error = null;
      _successBanner = null;
    });

    final submitId = ++_submitRequestId;
    try {
      if (SpotifyImportService.extractPlaylistId(input) != null ||
          YouTubeMusicService.extractPlaylistId(input) != null ||
          MultiPlatformImportService.canHandle(input)) {
        final imported = await widget.library.importExternalUrl(input);
        if (!mounted || submitId != _submitRequestId) return;
        setState(() {
          _spotifyResults = null;
          _results = imported.tracks;
          _successBanner =
              'Imported "${imported.name}" (${imported.tracks.length} tracks)!';
        });
      } else if (widget.library.offlineMode) {
        setState(() {
          _spotifyResults = null;
          _results = const [];
          _error = 'Offline Mode is on — go online to search.';
        });
      } else if (_source == _SearchSource.spotify &&
          widget.library.isSpotifyConnected) {
        final res = await widget.library.searchSpotify(input);
        if (!mounted || submitId != _submitRequestId) return;
        setState(() {
          _spotifyResults = res;
          _results = res?.tracks ?? const [];
        });
      } else {
        final tracks = await widget.youtube.searchTracks(input, limit: 15);
        if (!mounted || submitId != _submitRequestId) return;
        setState(() {
          _spotifyResults = null;
          _results = tracks;
        });
      }
    } catch (e) {
      if (!mounted || submitId != _submitRequestId) return;
      setState(() => _error = YouTubeMusicService.formatUserFriendlyError(e));
    } finally {
      if (mounted && submitId == _submitRequestId) {
        setState(() => _isSearching = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final hPad = widget.isDesktopShell ? 28.0 : 20.0;

    return CustomScrollView(
      physics: OffbeatMotion.scrollPhysics(
        context,
        isDesktop: widget.isDesktopShell,
      ),
      slivers: [
        OffbeatLargeTitleSliver(
          title: 'Search & Import',
          subtitle: 'Search YouTube Music or Spotify, or paste a playlist URL.',
          isDesktop: widget.isDesktopShell,
          horizontalPadding: hPad,
        ),
        SliverPadding(
          padding: EdgeInsets.fromLTRB(
            hPad,
            4,
            hPad,
            widget.isDesktopShell ? 32 : 136,
          ),
          sliver: SliverList.list(
            children: [

        // Source switcher (YT Music vs Spotify)
        Wrap(
          spacing: OffbeatDesign.space8,
          runSpacing: OffbeatDesign.space8,
          children: [
            _SearchSourcePill(
              label: 'YouTube Music',
              selected: _source == _SearchSource.youtube,
              onTap: () {
                if (_source == _SearchSource.youtube) return;
                setState(() => _source = _SearchSource.youtube);
                if (_controller.text.trim().isNotEmpty) {
                  _handleSubmit(_controller.text);
                }
              },
            ),
            _SearchSourcePill(
              label: widget.library.isSpotifyConnected
                  ? 'Spotify'
                  : 'Spotify (Sign In)',
              selected: _source == _SearchSource.spotify,
              onTap: () {
                if (!widget.library.isSpotifyConnected) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text(
                        'Connect your Spotify account in Library or Settings to search Spotify catalog.',
                      ),
                    ),
                  );
                  return;
                }
                setState(() => _source = _SearchSource.spotify);
                if (_controller.text.trim().isNotEmpty) {
                  _handleSubmit(_controller.text);
                }
              },
            ),
          ],
        ),
        const SizedBox(height: 12),

        // Pill Search Field (M3 Surface Container High SearchBar style)
        Material(
          color: Theme.of(context).colorScheme.surfaceContainerHigh,
          shape: const StadiumBorder(),
          clipBehavior: Clip.antiAlias,
          child: SizedBox(
            height: 48,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(OffbeatDesign.space16, 0, OffbeatDesign.space4, 0),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Icon(Icons.search_rounded, size: 20, color: p.mutedInk),
                  const SizedBox(width: OffbeatDesign.space8),
                  Expanded(
                    child: TextField(
                      controller: _controller,
                      onChanged: _handleQueryChanged,
                      onSubmitted: _handleSubmit,
                      style: TextStyle(color: p.ink, fontSize: 14),
                      decoration: InputDecoration(
                        filled: false,
                        isDense: true,
                        contentPadding: const EdgeInsets.symmetric(vertical: 12),
                        border: InputBorder.none,
                        enabledBorder: InputBorder.none,
                        focusedBorder: InputBorder.none,
                        hintText: 'Song name, artist, or Spotify playlist URL...',
                        hintStyle: TextStyle(color: p.mutedInk, fontSize: 13.5),
                      ),
                    ),
                  ),
                  if (_controller.text.isNotEmpty)
                    IconButton(
                      tooltip: 'Clear search',
                      onPressed: () {
                        _debounceTimer?.cancel();
                        _suggestionRequestId++;
                        _controller.clear();
                        setState(() {
                          _results = const [];
                          _spotifyResults = null;
                          _suggestions = const [];
                          _showSuggestions = false;
                          _isLoadingSuggestions = false;
                          _error = null;
                          _successBanner = null;
                        });
                      },
                      icon: Icon(Icons.close_rounded, size: 18, color: p.mutedInk),
                    ),
                  SizedBox(
                    height: OffbeatDesign.buttonHeight,
                    child: FilledButton(
                      onPressed: () => _handleSubmit(_controller.text),
                      style: FilledButton.styleFrom(
                        padding: const EdgeInsets.symmetric(horizontal: OffbeatDesign.space16),
                        minimumSize: const Size(0, OffbeatDesign.buttonHeight),
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      child: const Text('Go'),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: 12),

        if (_showSuggestions &&
            _controller.text.trim().isNotEmpty &&
            !_isSearching &&
            (_suggestions.isNotEmpty || _isLoadingSuggestions))
          Material(
            color: Theme.of(context).colorScheme.surfaceContainerHigh,
            borderRadius: BorderRadius.circular(24),
            clipBehavior: Clip.antiAlias,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (_isLoadingSuggestions && _suggestions.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                      child: Row(
                        children: [
                          SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(
                              strokeWidth: 1.8,
                              color: p.mutedInk,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Text(
                            'Finding suggestions...',
                            style: TextStyle(color: p.mutedInk, fontSize: 12.5),
                          ),
                        ],
                      ),
                    ),
                  for (var i = 0; i < _suggestions.length; i++) ...[
                    if (i > 0)
                      Divider(height: 1, thickness: 1, color: p.border),
                    InkWell(
                      onTap: () {
                        final selected = _suggestions[i];
                        _controller.value = TextEditingValue(
                          text: selected,
                          selection: TextSelection.collapsed(offset: selected.length),
                        );
                        _handleSubmit(selected);
                      },
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(16, 10, 8, 10),
                        child: Row(
                          children: [
                            Icon(Icons.search_rounded, size: 17, color: p.mutedInk),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Text(
                                _suggestions[i],
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: p.ink,
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ),
                            IconButton(
                              visualDensity: VisualDensity.compact,
                              tooltip: 'Fill search box',
                              onPressed: () =>
                                  _applySuggestionToInput(_suggestions[i]),
                              icon: Icon(
                                Icons.north_west_rounded,
                                size: 16,
                                color: p.mutedInk,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),

        const SizedBox(height: 6),

        if (_isSearching)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: OffbeatDesign.space8),
            child: OffbeatSkeletonList(itemCount: 5),
          ),

        if (_error != null)
          Container(
            margin: const EdgeInsets.only(bottom: 14),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.errorContainer,
              borderRadius: BorderRadius.circular(18),
            ),
            child: Text(
              _error!,
              style: TextStyle(
                color: Theme.of(context).colorScheme.onErrorContainer,
                fontSize: 12.5,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),

        if (_successBanner != null)
          Container(
            margin: const EdgeInsets.only(bottom: 14),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: p.primaryContainer,
              borderRadius: BorderRadius.circular(18),
            ),
            child: Text(
              _successBanner!,
              style: TextStyle(
                color: p.onPrimaryContainer,
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),

        if (!_isSearching && _spotifyResults != null) ...[
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: _SpotifyResultTab.values.map((tab) {
                final count = switch (tab) {
                  _SpotifyResultTab.tracks => _spotifyResults!.tracks.length,
                  _SpotifyResultTab.albums => _spotifyResults!.albums.length,
                  _SpotifyResultTab.artists => _spotifyResults!.artists.length,
                  _SpotifyResultTab.playlists =>
                    _spotifyResults!.playlists.length,
                };
                final label = switch (tab) {
                  _SpotifyResultTab.tracks => 'Tracks ($count)',
                  _SpotifyResultTab.albums => 'Albums ($count)',
                  _SpotifyResultTab.artists => 'Artists ($count)',
                  _SpotifyResultTab.playlists => 'Playlists ($count)',
                };
                return Padding(
                  padding: const EdgeInsets.only(right: 8, bottom: 12),
                  child: _SearchSourcePill(
                    label: label,
                    selected: _spotifyTab == tab,
                    onTap: () => setState(() => _spotifyTab = tab),
                  ),
                );
              }).toList(),
            ),
          ),
        ],

        if (_spotifyResults != null &&
            _spotifyTab != _SpotifyResultTab.tracks &&
            !_isSearching)
          ..._buildSpotifyEntityResults(p)
        else if (!_isSearching && _results.isEmpty && _spotifyResults == null) ...[
          if (_recentSearches.isNotEmpty) ...[
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  'RECENT SEARCHES',
                  style: TextStyle(
                    color: p.mutedInk,
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.9,
                  ),
                ),
                TextButton(
                  onPressed: _clearRecentSearches,
                  style: TextButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: OffbeatDesign.space8),
                    minimumSize: const Size(0, 32),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  child: Text(
                    'Clear',
                    style: TextStyle(
                      color: p.mutedInk,
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: OffbeatDesign.space8),
            Wrap(
              spacing: OffbeatDesign.space8,
              runSpacing: OffbeatDesign.space8,
              children: _recentSearches.map((q) {
                return ActionChip(
                  avatar: Icon(Icons.history_rounded, size: 15, color: p.mutedInk),
                  label: Text(q),
                  onPressed: () {
                    _controller.text = q;
                    _handleSubmit(q);
                  },
                );
              }).toList(),
            ),
            const SizedBox(height: OffbeatDesign.space16),
          ],
          Text(
            'QUICK SEARCHES',
            style: TextStyle(
              color: p.mutedInk,
              fontSize: 11,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.9,
            ),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: const [
              'A Tribe Called Quest',
              'Massive Attack Teardrop',
              'M83 Midnight City',
              'Nusrat Fateh Ali Khan',
              'Tame Impala',
              'Lo-Fi Beats Audio',
            ].map((q) {
              return ActionChip(
                label: Text(q),
                onPressed: () {
                  _controller.text = q;
                  _handleSubmit(q);
                },
              );
            }).toList(),
          ),
        ],

        if (_results.isNotEmpty)
          ...List.generate(_results.length, (i) {
            final track = widget.library.enrichTrack(_results[i]);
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
                      widget.player.playTrack(track, queueContext: _results),
                    );
                    if (!widget.isDesktopShell) widget.onOpenNowPlaying();
                  },
                  onDownloadTap: () => widget.library.downloadTrack(track),
                  onQueueTap: () => widget.player.addToQueue(track),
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
    );
  }

  List<Widget> _buildSpotifyEntityResults(OffbeatPalette p) {
    final res = _spotifyResults;
    if (res == null) return const [];
    final list = switch (_spotifyTab) {
      _SpotifyResultTab.albums => res.albums,
      _SpotifyResultTab.artists => res.artists,
      _SpotifyResultTab.playlists => res.playlists,
      _SpotifyResultTab.tracks => const <SpotifyHomeCardItem>[],
    };
    if (list.isEmpty) {
      return [
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 20),
          child: Center(
            child: Text(
              'No Spotify ${_spotifyTab.name} found for that query.',
              style: TextStyle(color: p.mutedInk, fontSize: 12.5),
            ),
          ),
        ),
      ];
    }

    return list.map((item) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: OffbeatTapScale(
          onTap: () => _openSpotifyEntity(item),
          child: Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: p.card,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: p.border),
            ),
            child: Row(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(
                    item.kind == SpotifyHomeItemKind.artist ? 26 : 12,
                  ),
                  child: Container(
                    width: 48,
                    height: 48,
                    color: p.secondary,
                    child: item.imageUrl != null && item.imageUrl!.isNotEmpty
                        ? Image.network(
                            item.imageUrl!,
                            fit: BoxFit.cover,
                            cacheWidth: 144,
                            cacheHeight: 144,
                            errorBuilder: (_, _, _) => Icon(
                              item.kind == SpotifyHomeItemKind.artist
                                  ? Icons.person_rounded
                                  : (item.kind == SpotifyHomeItemKind.album
                                      ? Icons.album_rounded
                                      : Icons.queue_music_rounded),
                              color: p.ink,
                            ),
                          )
                        : Icon(
                            item.kind == SpotifyHomeItemKind.artist
                                ? Icons.person_rounded
                                : (item.kind == SpotifyHomeItemKind.album
                                    ? Icons.album_rounded
                                    : Icons.queue_music_rounded),
                            color: p.ink,
                          ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        item.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: p.ink,
                          fontSize: 13.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        item.subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: p.mutedInk, fontSize: 11.5),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: widget.library.isSpeedDialPinned(item.id)
                      ? 'Unpin from Home'
                      : 'Pin to Home Speed Dial',
                  icon: Icon(
                    widget.library.isSpeedDialPinned(item.id)
                        ? Icons.push_pin_rounded
                        : Icons.push_pin_outlined,
                    size: 18,
                    color: widget.library.isSpeedDialPinned(item.id)
                        ? p.accent
                        : p.mutedInk,
                  ),
                  onPressed: () => widget.library.toggleSpeedDialPin(item),
                ),
                Icon(Icons.chevron_right_rounded, color: p.mutedInk),
              ],
            ),
          ),
        ),
      );
    }).toList();
  }

  Future<void> _openSpotifyEntity(SpotifyHomeCardItem item) async {
    if (item.kind == SpotifyHomeItemKind.artist) {
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => ArtistProfileScreen(
            artistName: item.title,
            metadata: MusicMetadataService(),
            library: widget.library,
            player: widget.player,
          ),
        ),
      );
      return;
    }

    var spinnerOpen = true;
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => const PopScope(
        canPop: false,
        child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
      ),
    ).whenComplete(() => spinnerOpen = false);

    void closeSpinner() {
      if (spinnerOpen && mounted) {
        spinnerOpen = false;
        Navigator.of(context, rootNavigator: true).pop();
      }
    }

    try {
      if (item.kind == SpotifyHomeItemKind.album) {
        final data = await widget.library.fetchSpotifyAlbumById(
          item.id,
          albumTitleHint: item.title,
        );
        if (!mounted) return;
        closeSpinner();
        if (data == null || data.tracks.isEmpty) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Could not load Spotify album tracks.')),
          );
          return;
        }
        final summary = AlbumSummary(
          id: item.id,
          title: data.title,
          artistName: data.artist,
          coverUrl: data.artworkUrl ?? item.imageUrl,
          releaseYear: data.releaseYear,
        );
        await Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => AlbumDetailScreen(
              album: summary,
              initialDetail: AlbumDetailData(
                album: summary,
                tracks: data.tracks,
              ),
              metadata: widget.metadata ?? MusicMetadataService(),
              library: widget.library,
              player: widget.player,
            ),
          ),
        );
      } else {
        final pl = await widget.library.fetchSpotifyPlaylistById(item.id);
        if (!mounted) return;
        closeSpinner();
        if (pl == null || pl.tracks.isEmpty) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Could not load Spotify playlist tracks.')),
          );
          return;
        }
        await _showPlaylistPreviewDialog(pl);
      }
    } catch (e) {
      if (!mounted) return;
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

  Future<void> _showPlaylistPreviewDialog(OffbeatPlaylist pl) async {
    final p = context.palette;
    await showModalBottomSheet<void>(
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
          maxChildSize: 0.9,
          builder: (_, scrollCtrl) {
            return Padding(
              padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    pl.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: p.ink,
                      fontSize: 17,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  Text(
                    '${pl.tracks.length} tracks • Spotify',
                    style: TextStyle(color: p.mutedInk, fontSize: 12),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      FilledButton(
                        onPressed: pl.tracks.isEmpty
                            ? null
                            : () {
                                Navigator.of(ctx).pop();
                                unawaited(
                                  widget.player.playTrack(
                                    pl.tracks.first,
                                    queueContext: pl.tracks,
                                  ),
                                );
                                if (!widget.isDesktopShell) {
                                  widget.onOpenNowPlaying();
                                }
                              },
                        child: const Text('Play All'),
                      ),
                      const SizedBox(width: 8),
                      OutlinedButton(
                        onPressed: () async {
                          await widget.library.saveExternalPlaylist(pl);
                          if (!ctx.mounted) return;
                          Navigator.of(ctx).pop();
                          if (!mounted) return;
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(content: Text('Saved "${pl.name}" to Library')),
                          );
                        },
                        child: const Text('Save to Library'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Expanded(
                    child: ListView.separated(
                      controller: scrollCtrl,
                      itemCount: pl.tracks.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 8),
                      itemBuilder: (_, idx) {
                        final t = widget.library.enrichTrack(pl.tracks[idx]);
                        return TrackRowCard(
                          track: t,
                          isActive: widget.player.currentTrack?.id == t.id,
                          isPlaying: widget.player.isPlaying,
                          onTap: () {
                            Navigator.of(ctx).pop();
                            unawaited(
                              widget.player.playTrack(t, queueContext: pl.tracks),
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
}

class _SearchSourcePill extends StatelessWidget {
  const _SearchSourcePill({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return ChoiceChip(
      label: Text(label),
      selected: selected,
      showCheckmark: true,
      onSelected: (_) => onTap(),
    );
  }
}
