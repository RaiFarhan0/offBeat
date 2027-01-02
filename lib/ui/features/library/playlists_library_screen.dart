import 'dart:async';
import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../data/services/music_metadata_service.dart';
import '../../../data/services/spotify_import_service.dart';
import '../../../data/services/youtube_music_service.dart';
import '../../../domain/models/playlist.dart';
import '../../../domain/models/smart_playlist.dart';
import '../../../domain/models/sync_state.dart';
import '../../../domain/models/track.dart';
import '../../core/motion_widgets.dart';
import '../../core/offbeat_theme.dart';
import '../../view_models/audio_player_viewmodel.dart';
import '../../view_models/library_viewmodel.dart';
import '../discovery/album_detail_screen.dart';
import '../discovery/artist_profile_screen.dart';
import '../discovery/share_card_sheet.dart';
import '../home/home_screen.dart';
import 'add_to_playlist_sheet.dart';
import 'smart_playlist_dialog.dart';

enum _LibraryTab { playlists, folders, albums, artists }

/// Playlists-only Library screen (Liked Songs, Offline Downloads, Local Files, and Spotify/Custom Playlists).
class PlaylistsLibraryScreen extends StatefulWidget {
  const PlaylistsLibraryScreen({
    super.key,
    required this.library,
    required this.player,
    required this.onOpenNowPlaying,
    this.youtube,
    this.metadata,
    this.isDesktopShell = false,
    this.selectedPlaylistId,
    this.onSelectPlaylist,
  });

  final LibraryViewModel library;
  final AudioPlayerViewModel player;
  final VoidCallback onOpenNowPlaying;
  final YouTubeMusicService? youtube;
  final MusicMetadataService? metadata;
  final bool isDesktopShell;
  final String? selectedPlaylistId;
  final ValueChanged<String?>? onSelectPlaylist;

  @override
  State<PlaylistsLibraryScreen> createState() => _PlaylistsLibraryScreenState();
}

class _PlaylistsLibraryScreenState extends State<PlaylistsLibraryScreen> {
  String? _localPlaylistId;
  bool _editOrderMode = false;
  _LibraryTab _tab = _LibraryTab.playlists;
  String? _selectedFolderUri;
  final TextEditingController _filterCtrl = TextEditingController();

  @override
  void dispose() {
    _filterCtrl.dispose();
    super.dispose();
  }

  String? get _activeId =>
      widget.onSelectPlaylist != null ? widget.selectedPlaylistId : _localPlaylistId;

  void _openPlaylist(String? id) {
    widget.onSelectPlaylist?.call(id);
    _filterCtrl.clear();
    setState(() {
      _localPlaylistId = id;
      _editOrderMode = false;
    });
  }

  List<OffbeatPlaylist> _buildAllPlaylists() {
    final lib = widget.library;
    final systemPlaylists = <OffbeatPlaylist>[
      OffbeatPlaylist(
        id: '_sys_liked',
        name: 'Liked Songs',
        origin: PlaylistOrigin.liked,
        tracks: lib.likedTracks,
      ),
      OffbeatPlaylist(
        id: '_sys_offline',
        name: 'Offline Downloads',
        origin: PlaylistOrigin.custom,
        tracks: lib.downloadedTracks,
      ),
      if (lib.localTracks.isNotEmpty)
        OffbeatPlaylist(
          id: '_sys_local',
          name: 'Local Device Music',
          origin: PlaylistOrigin.custom,
          tracks: lib.localTracks,
        ),
    ];
    final smartAsPlaylists = lib.smartPlaylists.map((sp) {
      return OffbeatPlaylist(
        id: sp.id,
        name: sp.name,
        origin: PlaylistOrigin.custom,
        tracks: lib.evaluateSmartPlaylist(sp),
      );
    }).toList();
    return [...systemPlaylists, ...smartAsPlaylists, ...lib.playlists];
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final allPlaylists = _buildAllPlaylists();
    final activePlaylist = _activeId == null
        ? null
        : allPlaylists.cast<OffbeatPlaylist?>().firstWhere(
              (pl) => pl?.id == _activeId,
              orElse: () => null,
            );

    if (activePlaylist != null) {
      return _buildPlaylistDetail(p, activePlaylist);
    }

    final hPad = widget.isDesktopShell ? 28.0 : 20.0;
    return CustomScrollView(
      physics: OffbeatMotion.scrollPhysics(
        context,
        isDesktop: widget.isDesktopShell,
      ),
      slivers: [
        OffbeatLargeTitleSliver(
          title: 'Library',
          subtitle: 'Playlists, folders, albums, artists & offline downloads.',
          isDesktop: widget.isDesktopShell,
          horizontalPadding: hPad,
        ),
        SliverPadding(
          padding: EdgeInsets.fromLTRB(
            hPad,
            4,
            hPad,
            widget.isDesktopShell ? 32 : 146,
          ),
          sliver: SliverList.list(
            children: [
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  FilledButton.tonal(
                    onPressed: () => showSmartPlaylistEditor(
                      context,
                      library: widget.library,
                    ),
                    style: FilledButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                      minimumSize: Size.zero,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    child: const Text('+ Smart', style: TextStyle(fontSize: 12)),
                  ),
                  FilledButton.tonal(
                    onPressed: () => _openCreatePlaylistDialog(context),
                    style: FilledButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                      minimumSize: Size.zero,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    child: const Text('+ New', style: TextStyle(fontSize: 12)),
                  ),
                  FilledButton(
                    onPressed: () => _openImportSpotifyLinkDialog(context),
                    style: FilledButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                      minimumSize: Size.zero,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    child: const Text('Import Link / M3U', style: TextStyle(fontSize: 12)),
                  ),
                ],
              ),
              const SizedBox(height: 12),
        _buildSpotifySyncBanner(context, p),
        const SizedBox(height: 12),
        _buildLibraryTabBar(p),
        const SizedBox(height: 14),

        if (_tab == _LibraryTab.folders)
          ..._buildFoldersSection(p)
        else if (_tab == _LibraryTab.albums)
          ..._buildCardCollectionSection(
            p,
            items: widget.library.spotifySavedAlbums,
            emptyText: widget.library.isSpotifyConnected
                ? 'No saved Spotify albums synced yet. Tap the Spotify banner above to sync.'
                : 'Connect your Spotify account to view your Saved Albums.',
          )
        else if (_tab == _LibraryTab.artists)
          ..._buildCardCollectionSection(
            p,
            items: widget.library.spotifyFollowedArtists,
            emptyText: widget.library.isSpotifyConnected
                ? 'No followed Spotify artists synced yet. Tap the Spotify banner above to sync.'
                : 'Connect your Spotify account to view your Followed Artists.',
          )
        else
          ...List.generate(allPlaylists.length, (i) {
          final pl = allPlaylists[i];
          final smartItem = pl.id.startsWith('smart_')
              ? widget.library.smartPlaylists.cast<SmartPlaylist?>().firstWhere(
                    (sp) => sp?.id == pl.id,
                    orElse: () => null,
                  )
              : null;
          return OffbeatFadeSlide(
            index: i,
            child: Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Material(
                color: p.card,
                borderRadius: BorderRadius.circular(22),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: () => _openPlaylist(pl.id),
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Row(
                      children: [
                        ClipRRect(
                          borderRadius: BorderRadius.circular(16),
                          child: Container(
                            width: 54,
                            height: 54,
                            color: p.primaryContainer,
                            alignment: Alignment.center,
                            child: pl.artworkUrl != null && pl.artworkUrl!.isNotEmpty
                                ? Image.network(
                                    pl.artworkUrl!,
                                    width: 54,
                                    height: 54,
                                    fit: BoxFit.cover,
                                    cacheWidth: 162,
                                    cacheHeight: 162,
                                    errorBuilder: (_, _, _) => Icon(
                                      pl.id == '_sys_liked'
                                          ? Icons.favorite_rounded
                                          : (pl.id == '_sys_offline'
                                              ? Icons.offline_pin_rounded
                                              : (smartItem != null
                                                  ? Icons.auto_awesome_rounded
                                                  : Icons.queue_music_rounded)),
                                      color: p.onPrimaryContainer,
                                      size: 22,
                                    ),
                                  )
                                : Icon(
                                    pl.id == '_sys_liked'
                                        ? Icons.favorite_rounded
                                        : (pl.id == '_sys_offline'
                                            ? Icons.offline_pin_rounded
                                            : (smartItem != null
                                                ? Icons.auto_awesome_rounded
                                                : Icons.queue_music_rounded)),
                                    color: p.onPrimaryContainer,
                                    size: 22,
                                  ),
                          ),
                        ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              pl.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: p.ink,
                                fontSize: 14,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 3),
                            Text(
                              smartItem != null
                                  ? '${pl.tracks.length} tracks • ${smartItem.rules.humanSummary()}'
                                  : '${pl.tracks.length} tracks • ${widget.library.offlineCountForPlaylist(pl)} offline',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(color: p.mutedInk, fontSize: 12),
                            ),
                          ],
                        ),
                      ),
                      if (smartItem != null)
                        Container(
                          margin: const EdgeInsets.only(right: 6),
                          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                          decoration: BoxDecoration(
                            color: p.primaryContainer,
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            'Smart',
                            style: TextStyle(
                              color: p.onPrimaryContainer,
                              fontSize: 10.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      if (pl.folderName != null && pl.folderName!.isNotEmpty)
                        Container(
                          margin: const EdgeInsets.only(right: 6),
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                          decoration: BoxDecoration(
                            color: p.secondary,
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            pl.folderName!,
                            style: TextStyle(
                              color: p.mutedInk,
                              fontSize: 10,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      if (pl.origin == PlaylistOrigin.spotify)
                        Container(
                          margin: const EdgeInsets.only(right: 6),
                          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                          decoration: BoxDecoration(
                            color: p.secondary,
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            'Spotify',
                            style: TextStyle(
                              color: p.ink,
                              fontSize: 10.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      if (!pl.id.startsWith('_sys_') && smartItem != null)
                        PopupMenuButton<String>(
                          icon: Icon(Icons.more_vert_rounded, size: 19, color: p.mutedInk),
                          color: p.card,
                          onSelected: (action) async {
                            if (action == 'edit_smart') {
                              await showSmartPlaylistEditor(
                                context,
                                library: widget.library,
                                existing: smartItem,
                              );
                            } else if (action == 'delete_smart') {
                              await widget.library.deleteSmartPlaylist(smartItem.id);
                              if (!mounted) return;
                              if (_activeId == smartItem.id) _openPlaylist(null);
                            }
                          },
                          itemBuilder: (_) => [
                            PopupMenuItem(
                              value: 'edit_smart',
                              child: Text('Edit Rules', style: TextStyle(color: p.ink, fontSize: 13)),
                            ),
                            const PopupMenuItem(
                              value: 'delete_smart',
                              child: Text('Delete Smart Playlist', style: TextStyle(color: Color(0xFFB3261E), fontSize: 13)),
                            ),
                          ],
                        ),
                      if (!pl.id.startsWith('_sys_') && smartItem == null)
                        PopupMenuButton<String>(
                          icon: Icon(Icons.more_vert_rounded, size: 19, color: p.mutedInk),
                          color: p.card,
                          onSelected: (action) {
                            if (action == 'add') {
                              _openAddSongsToPlaylistSheet(context, pl);
                            } else if (action == 'pin') {
                              widget.library.toggleSpeedDialPin(
                                SpotifyHomeCardItem(
                                  kind: SpotifyHomeItemKind.playlist,
                                  id: pl.id,
                                  uri: pl.spotifyUrl ?? pl.id,
                                  title: pl.name,
                                  subtitle: '${pl.tracks.length} tracks',
                                  imageUrl: pl.artworkUrl,
                                ),
                              );
                            } else if (action == 'auto') {
                              widget.library.togglePlaylistAutoDownload(pl.id);
                            } else if (action == 'rename') {
                              _openRenamePlaylistDialog(context, pl);
                            } else if (action == 'delete') {
                              _confirmDeletePlaylist(context, pl);
                            }
                          },
                          itemBuilder: (_) => [
                            PopupMenuItem(
                              value: 'add',
                              child: Text('Add Songs', style: TextStyle(color: p.ink, fontSize: 13)),
                            ),
                            PopupMenuItem(
                              value: 'pin',
                              child: Text(
                                widget.library.isSpeedDialPinned(pl.id)
                                    ? 'Unpin from Home'
                                    : 'Pin to Speed Dial',
                                style: TextStyle(color: p.ink, fontSize: 13),
                              ),
                            ),
                            PopupMenuItem(
                              value: 'auto',
                              child: Text(
                                pl.pinOffline
                                    ? 'Disable Auto-Download'
                                    : 'Auto-Download Playlist',
                                style: TextStyle(color: p.ink, fontSize: 13),
                              ),
                            ),
                            PopupMenuItem(
                              value: 'rename',
                              child: Text('Rename Playlist', style: TextStyle(color: p.ink, fontSize: 13)),
                            ),
                            const PopupMenuItem(
                              value: 'delete',
                              child: Text('Delete Playlist', style: TextStyle(color: Color(0xFFB3261E), fontSize: 13)),
                            ),
                          ],
                        ),
                      Icon(Icons.chevron_right_rounded, color: p.mutedInk),
                    ],
                  ),
                ),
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

  Widget _buildSpotifySyncBanner(BuildContext context, OffbeatPalette p) {
    final lib = widget.library;
    final connected = lib.isSpotifyConnected;
    final expired = lib.spotifySessionExpired;
    final syncing = lib.isSyncingSpotify;

    return OffbeatTapScale(
      onTap: syncing
          ? null
          : () async {
              try {
                if (!connected || (expired && SpotifyImportService.supportsNativeWebLogin)) {
                  if (SpotifyImportService.supportsNativeWebLogin) {
                    final res = await lib.connectSpotifyWithNativeLogin();
                    if (!context.mounted || res == null) return;
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(
                          'Synced ${res.playlistsCount} playlists & ${res.likedCount} liked songs from Spotify!',
                        ),
                      ),
                    );
                  } else {
                    _openSpotifyCookieImportDialog(context);
                  }
                } else {
                  final res = await lib.syncSpotifyLibrary();
                  if (!context.mounted) return;
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(
                        'Synced ${res.playlistsCount} playlists & ${res.likedCount} liked songs.',
                      ),
                    ),
                  );
                }
              } catch (e) {
                if (!context.mounted) return;
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text(e.toString())),
                );
              }
            },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
        decoration: BoxDecoration(
          color: p.card,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: p.border),
        ),
        child: Row(
          children: [
            Icon(
              connected && !expired ? Icons.sync_rounded : Icons.login_rounded,
              size: 18,
              color: connected ? p.accent : p.ink,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    syncing
                        ? 'Syncing Spotify Library...'
                        : (connected
                            ? (expired
                                ? 'Reconnect Spotify Account'
                                : 'Spotify: ${lib.spotifySession!.displayName}')
                            : 'Connect Spotify (Auto-Sync Playlists)'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: p.ink,
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  Text(
                    connected
                        ? (expired
                            ? 'Session expired — tap to sign in again'
                            : 'Tap to refresh playlists & Liked Songs')
                        : 'Log in once — no Client ID needed',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: p.mutedInk, fontSize: 11),
                  ),
                ],
              ),
            ),
            if (syncing)
              SizedBox(
                width: 15,
                height: 15,
                child: CircularProgressIndicator(strokeWidth: 1.8, color: p.ink),
              )
            else
              Icon(Icons.chevron_right_rounded, size: 18, color: p.mutedInk),
          ],
        ),
      ),
    );
  }

  void _openSpotifyCookieImportDialog(BuildContext context) {
    final p = context.palette;
    final ctrl = TextEditingController();
    showDialog<void>(
      context: context,
      builder: (ctx) {
        return AlertDialog(
          backgroundColor: p.canvas,
          title: Text(
            'Spotify Session Sync',
            style: TextStyle(color: p.ink, fontWeight: FontWeight.w800),
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Open open.spotify.com in your browser and paste your `sp_dc` cookie (or restore a JSON backup from mobile in Settings).',
                style: TextStyle(color: p.mutedInk, fontSize: 12),
              ),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: () => launchUrl(
                  Uri.parse('https://open.spotify.com'),
                  mode: LaunchMode.externalApplication,
                ),
                icon: const Icon(Icons.open_in_new_rounded, size: 16),
                label: const Text('Open open.spotify.com'),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: ctrl,
                autofocus: true,
                decoration: const InputDecoration(
                  hintText: 'sp_dc cookie value',
                  border: OutlineInputBorder(),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () async {
                final val = ctrl.text.trim();
                if (val.isEmpty) return;
                Navigator.of(ctx).pop();
                try {
                  final res = await widget.library.connectSpotifyWithSpDc(val);
                  if (!context.mounted) return;
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(
                        'Synced ${res.playlistsCount} playlists & ${res.likedCount} liked songs.',
                      ),
                    ),
                  );
                } catch (e) {
                  if (!context.mounted) return;
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text(e.toString())),
                  );
                }
              },
              child: const Text('Connect & Sync'),
            ),
          ],
        );
      },
    ).whenComplete(ctrl.dispose);
  }

  Widget _buildLibraryTabBar(OffbeatPalette p) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: _LibraryTab.values.map((t) {
          final selected = _tab == t;
          final label = switch (t) {
            _LibraryTab.playlists => 'Playlists',
            _LibraryTab.folders =>
              'Folders (${widget.library.spotifyFolders.length})',
            _LibraryTab.albums =>
              'Albums (${widget.library.spotifySavedAlbums.length})',
            _LibraryTab.artists =>
              'Artists (${widget.library.spotifyFollowedArtists.length})',
          };
          return Padding(
            padding: const EdgeInsets.only(right: 8),
            child: ChoiceChip(
              label: Text(label),
              selected: selected,
              onSelected: (_) => setState(() {
                _tab = t;
                if (t != _LibraryTab.folders) _selectedFolderUri = null;
              }),
            ),
          );
        }).toList(),
      ),
    );
  }

  List<Widget> _buildFoldersSection(OffbeatPalette p) {
    final folders = widget.library.spotifyFolders;
    if (folders.isEmpty) {
      return [
        Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: p.card,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: p.border),
          ),
          child: Text(
            widget.library.isSpotifyConnected
                ? 'No Spotify playlist folders found in your library.'
                : 'Connect your Spotify account to view your Spotify playlist folders.',
            style: TextStyle(color: p.mutedInk, fontSize: 12.5),
          ),
        ),
      ];
    }

    if (_selectedFolderUri != null) {
      final folder = folders.firstWhere(
        (f) => f.uri == _selectedFolderUri,
        orElse: () => folders.first,
      );
      final inFolder = widget.library.playlists
          .where((pl) => pl.folderUri == folder.uri)
          .toList();
      return [
        Row(
          children: [
            OffbeatTapScale(
              onTap: () => setState(() => _selectedFolderUri = null),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                decoration: BoxDecoration(
                  color: p.card,
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(color: p.border),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.arrow_back_ios_new_rounded, size: 12, color: p.ink),
                    const SizedBox(width: 5),
                    Text(
                      folder.name,
                      style: TextStyle(color: p.ink, fontSize: 12, fontWeight: FontWeight.w700),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        if (inFolder.isEmpty)
          Text(
            'No playlists inside this folder.',
            style: TextStyle(color: p.mutedInk, fontSize: 12.5),
          )
        else
          ...inFolder.map((pl) {
            return Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: OffbeatTapScale(
                onTap: () => _openPlaylist(pl.id),
                child: Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: p.card,
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(color: p.border),
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.queue_music_rounded, color: p.ink),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          pl.name,
                          style: TextStyle(color: p.ink, fontWeight: FontWeight.w700),
                        ),
                      ),
                      Text(
                        '${pl.tracks.length} tracks',
                        style: TextStyle(color: p.mutedInk, fontSize: 11.5),
                      ),
                      const SizedBox(width: 4),
                      Icon(Icons.chevron_right_rounded, color: p.mutedInk),
                    ],
                  ),
                ),
              ),
            );
          }),
      ];
    }

    return folders.map((f) {
      final count = widget.library.playlists
          .where((pl) => pl.folderUri == f.uri)
          .length;
      return Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: OffbeatTapScale(
          onTap: () => setState(() => _selectedFolderUri = f.uri),
          child: Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: p.card,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: p.border),
            ),
            child: Row(
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: p.secondary,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(Icons.folder_rounded, color: p.ink),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        f.name,
                        style: TextStyle(
                          color: p.ink,
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Text(
                        '$count playlists',
                        style: TextStyle(color: p.mutedInk, fontSize: 11.5),
                      ),
                    ],
                  ),
                ),
                Icon(Icons.chevron_right_rounded, color: p.mutedInk),
              ],
            ),
          ),
        ),
      );
    }).toList();
  }

  List<Widget> _buildCardCollectionSection(
    OffbeatPalette p, {
    required List<SpotifyHomeCardItem> items,
    required String emptyText,
  }) {
    if (items.isEmpty) {
      return [
        Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: p.card,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: p.border),
          ),
          child: Text(
            emptyText,
            style: TextStyle(color: p.mutedInk, fontSize: 12.5),
          ),
        ),
      ];
    }

    return items.map((item) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: OffbeatTapScale(
          onTap: () => _openCardItem(item),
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
                                  : Icons.album_rounded,
                              color: p.ink,
                            ),
                          )
                        : Icon(
                            item.kind == SpotifyHomeItemKind.artist
                                ? Icons.person_rounded
                                : Icons.album_rounded,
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
                      : 'Pin to Speed Dial',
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

  Future<void> _openCardItem(SpotifyHomeCardItem item) async {
    final svc = widget.metadata ?? MusicMetadataService();
    if (item.kind == SpotifyHomeItemKind.artist) {
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => ArtistProfileScreen(
            artistName: item.title,
            metadata: svc,
            library: widget.library,
            player: widget.player,
          ),
        ),
      );
      return;
    }

    if (item.kind == SpotifyHomeItemKind.album) {
      var spinnerOpen = true;
      void closeSpinner() {
        if (spinnerOpen && mounted) {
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
        final albumData = await widget.library.fetchSpotifyAlbumById(
          item.id,
          albumTitleHint: item.title,
        );
        closeSpinner();
        if (!mounted) return;
        if (albumData == null || albumData.tracks.isEmpty) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                widget.library.offlineMode
                    ? 'Album is not cached for offline viewing yet.'
                    : 'Could not load album tracks.',
              ),
            ),
          );
          return;
        }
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
      } catch (e) {
        closeSpinner();
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Failed to open album: ${YouTubeMusicService.formatUserFriendlyError(e)}',
            ),
          ),
        );
      }
    }
  }

  Widget _buildPlaylistDetail(OffbeatPalette p, OffbeatPlaylist playlist) {
    final baseTracks = playlist.tracks.map(widget.library.enrichTrack).toList();
    final offlineCount = baseTracks.where((t) => t.isOfflineReady).length;
    final sort = widget.library.getPlaylistSort(playlist.id);
    final filterQuery = _filterCtrl.text.trim();
    final arrangedTracks = LibraryViewModel.arrangeTracks(
      baseTracks,
      query: filterQuery,
      sort: sort,
    );
    final smartItem = playlist.id.startsWith('smart_')
        ? widget.library.smartPlaylists.cast<SmartPlaylist?>().firstWhere(
              (sp) => sp?.id == playlist.id,
              orElse: () => null,
            )
        : null;
    final isEditablePlaylist = !playlist.id.startsWith('_sys_') && smartItem == null;
    final canReorder =
        isEditablePlaylist && sort == PlaylistTrackSort.defaultOrder && filterQuery.isEmpty;
    final canRemoveTrack = isEditablePlaylist || playlist.id == '_sys_liked';
    final isPinnedSpeedDial = widget.library.isSpeedDialPinned(playlist.id);
    final padLeftRight = widget.isDesktopShell ? 28.0 : 20.0;
    final padTop = widget.isDesktopShell ? 24.0 : 16.0;
    final padBottom = widget.isDesktopShell ? 32.0 : 146.0;
    final downloadTaskById = <String, DownloadTaskItem>{
      for (final d in widget.library.downloadTasks) d.trackId: d,
    };

    return CustomScrollView(
      physics: OffbeatMotion.scrollPhysics(
        context,
        isDesktop: widget.isDesktopShell,
      ),
      slivers: [
        SliverPadding(
          padding: EdgeInsets.fromLTRB(padLeftRight, padTop, padLeftRight, 0),
          sliver: SliverToBoxAdapter(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 8,
          runSpacing: 8,
          children: [
            ActionChip(
              avatar: Icon(Icons.arrow_back_ios_new_rounded, size: 13, color: p.ink),
              label: const Text('All Playlists'),
              onPressed: () => _openPlaylist(null),
            ),
            if (isEditablePlaylist)
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  FilterChip(
                    selected: _editOrderMode,
                    label: Text(_editOrderMode ? 'Done' : 'Edit Order'),
                    onSelected: (_) {
                      if (canReorder) {
                        setState(() => _editOrderMode = !_editOrderMode);
                      } else {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text(
                              'Switch Sort back to Default and clear filter to reorder tracks.',
                            ),
                          ),
                        );
                      }
                    },
                  ),
                  PopupMenuButton<String>(
                    icon: Icon(Icons.more_horiz_rounded, color: p.ink),
                    color: p.card,
                    onSelected: (action) {
                      if (action == 'rename') {
                        _openRenamePlaylistDialog(context, playlist);
                      } else if (action == 'delete') {
                        _confirmDeletePlaylist(context, playlist);
                      }
                    },
                    itemBuilder: (_) => [
                      PopupMenuItem(
                        value: 'rename',
                        child: Text('Rename Playlist', style: TextStyle(color: p.ink, fontSize: 13)),
                      ),
                      const PopupMenuItem(
                        value: 'delete',
                        child: Text('Delete Playlist', style: TextStyle(color: Color(0xFFB3261E), fontSize: 13)),
                      ),
                    ],
                  ),
                ],
              ),
          ],
        ),
        const SizedBox(height: 14),

        // Playlist Hero Card (M3 Expressive Tonal Container)
        Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: p.card,
            borderRadius: BorderRadius.circular(28),
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      smartItem != null
                          ? 'SMART PLAYLIST'
                          : (playlist.origin == PlaylistOrigin.spotify
                              ? 'SPOTIFY PLAYLIST'
                              : 'PLAYLIST'),
                      style: TextStyle(
                        color: p.mutedInk,
                        fontSize: 10.5,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.9,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      playlist.name,
                      style: TextStyle(
                        color: p.ink,
                        fontSize: 22,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.5,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      smartItem != null
                          ? '${baseTracks.length} tracks • $offlineCount offline • ${smartItem.rules.humanSummary()}'
                          : '${baseTracks.length} tracks • $offlineCount offline',
                      style: TextStyle(color: p.mutedInk, fontSize: 12.5),
                    ),
                    const SizedBox(height: OffbeatDesign.space16),
                    Wrap(
                      spacing: OffbeatDesign.space8,
                      runSpacing: OffbeatDesign.space8,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        SizedBox(
                          height: OffbeatDesign.buttonHeight,
                          child: FilledButton.icon(
                            onPressed: arrangedTracks.isEmpty
                                ? null
                                : () {
                                    unawaited(
                                      widget.player.playTrack(
                                        arrangedTracks.first,
                                        queueContext: arrangedTracks,
                                      ),
                                    );
                                    if (!widget.isDesktopShell) {
                                      widget.onOpenNowPlaying();
                                    }
                                  },
                            icon: const Icon(Icons.play_arrow_rounded, size: 18),
                            label: const Text('Play All', style: TextStyle(fontSize: 12.5)),
                            style: FilledButton.styleFrom(
                              padding: const EdgeInsets.symmetric(horizontal: OffbeatDesign.space16),
                              minimumSize: const Size(0, OffbeatDesign.buttonHeight),
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            ),
                          ),
                        ),
                        SizedBox(
                          height: OffbeatDesign.buttonHeight,
                          child: FilledButton.tonalIcon(
                            onPressed: (baseTracks.isEmpty ||
                                    offlineCount == baseTracks.length)
                                ? null
                                : () => widget.library.downloadPlaylist(playlist),
                            icon: Icon(
                              (baseTracks.isNotEmpty &&
                                      offlineCount == baseTracks.length)
                                  ? Icons.download_done_rounded
                                  : Icons.download_rounded,
                              size: 16,
                            ),
                            label: Text(
                              (baseTracks.isNotEmpty &&
                                      offlineCount == baseTracks.length)
                                  ? 'Downloaded'
                                  : 'Download',
                              style: const TextStyle(fontSize: 12.5),
                            ),
                            style: FilledButton.styleFrom(
                              padding: const EdgeInsets.symmetric(horizontal: OffbeatDesign.space16),
                              minimumSize: const Size(0, OffbeatDesign.buttonHeight),
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            ),
                          ),
                        ),
                        if (isEditablePlaylist)
                          SizedBox(
                            height: OffbeatDesign.buttonHeight,
                            child: FilledButton.tonalIcon(
                              onPressed: () =>
                                  _openAddSongsToPlaylistSheet(context, playlist),
                              icon: const Icon(Icons.add_rounded, size: 17),
                              label: const Text('Add Songs', style: TextStyle(fontSize: 12.5)),
                              style: FilledButton.styleFrom(
                                padding: const EdgeInsets.symmetric(horizontal: OffbeatDesign.space16),
                                minimumSize: const Size(0, OffbeatDesign.buttonHeight),
                                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                              ),
                            ),
                          ),
                        PopupMenuButton<String>(
                          tooltip: 'Playlist options',
                          icon: Icon(Icons.more_horiz_rounded, color: p.ink),
                          style: IconButton.styleFrom(
                            backgroundColor: p.secondary,
                            foregroundColor: p.ink,
                            minimumSize: const Size(
                              OffbeatDesign.buttonHeight,
                              OffbeatDesign.buttonHeight,
                            ),
                          ),
                          onSelected: (action) async {
                            switch (action) {
                              case 'edit_rules':
                                if (smartItem != null) {
                                  await showSmartPlaylistEditor(
                                    context,
                                    library: widget.library,
                                    existing: smartItem,
                                  );
                                }
                              case 'auto_sync':
                                await widget.library
                                    .togglePlaylistAutoDownload(playlist.id);
                              case 'pin_home':
                                await widget.library.toggleSpeedDialPin(
                                  SpotifyHomeCardItem(
                                    kind: SpotifyHomeItemKind.playlist,
                                    id: playlist.id,
                                    uri: playlist.spotifyUrl ?? playlist.id,
                                    title: playlist.name,
                                    subtitle: '${baseTracks.length} tracks',
                                    imageUrl: playlist.artworkUrl,
                                  ),
                                );
                              case 'export':
                                final messenger = ScaffoldMessenger.of(context);
                                final count = await widget.library
                                    .exportPlaylistToMusic(baseTracks);
                                if (!mounted) return;
                                messenger.showSnackBar(
                                  SnackBar(
                                    content: Text(
                                      'Exported $count track(s) to Music/Offbeat.',
                                    ),
                                  ),
                                );
                              case 'refresh':
                                final messenger = ScaffoldMessenger.of(context);
                                try {
                                  await widget.library.refreshPlaylist(playlist);
                                } catch (e) {
                                  if (!mounted) return;
                                  messenger.showSnackBar(
                                    SnackBar(
                                      content: Text(
                                        'Refresh failed: ${YouTubeMusicService.formatUserFriendlyError(e)}',
                                      ),
                                    ),
                                  );
                                }
                              case 'share':
                                showShareCardSheet(
                                  context,
                                  title: playlist.name,
                                  subtitle:
                                      '${baseTracks.length} tracks • offBeat Playlist',
                                  artworkUrl: playlist.artworkUrl,
                                  track: baseTracks.isNotEmpty
                                      ? baseTracks.first
                                      : null,
                                  tagLabel: 'PLAYLIST',
                                );
                            }
                          },
                          itemBuilder: (_) => [
                            if (smartItem != null)
                              PopupMenuItem<String>(
                                value: 'edit_rules',
                                child: Row(
                                  children: [
                                    Icon(Icons.tune_rounded, size: 18, color: p.ink),
                                    const SizedBox(width: 12),
                                    Text('Edit Rules', style: TextStyle(color: p.ink, fontSize: 13)),
                                  ],
                                ),
                              ),
                            if (isEditablePlaylist)
                              PopupMenuItem<String>(
                                value: 'auto_sync',
                                child: Row(
                                  children: [
                                    Icon(
                                      playlist.pinOffline
                                          ? Icons.sync_rounded
                                          : Icons.sync_disabled_rounded,
                                      size: 18,
                                      color: playlist.pinOffline ? p.accent : p.mutedInk,
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Text(
                                        'Auto-Sync',
                                        style: TextStyle(color: p.ink, fontSize: 13),
                                      ),
                                    ),
                                    Text(
                                      playlist.pinOffline ? 'On' : 'Off',
                                      style: TextStyle(
                                        color: playlist.pinOffline ? p.accent : p.mutedInk,
                                        fontSize: 12,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            PopupMenuItem<String>(
                              value: 'pin_home',
                              child: Row(
                                children: [
                                  Icon(
                                    isPinnedSpeedDial
                                        ? Icons.push_pin_rounded
                                        : Icons.push_pin_outlined,
                                    size: 18,
                                    color: isPinnedSpeedDial ? p.accent : p.mutedInk,
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Text(
                                      'Pin Home',
                                      style: TextStyle(color: p.ink, fontSize: 13),
                                    ),
                                  ),
                                  Text(
                                    isPinnedSpeedDial ? 'On' : 'Off',
                                    style: TextStyle(
                                      color: isPinnedSpeedDial ? p.accent : p.mutedInk,
                                      fontSize: 12,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            if (offlineCount > 0)
                              PopupMenuItem<String>(
                                value: 'export',
                                child: Row(
                                  children: [
                                    Icon(Icons.folder_copy_outlined, size: 18, color: p.ink),
                                    const SizedBox(width: 12),
                                    Text('Export Music', style: TextStyle(color: p.ink, fontSize: 13)),
                                  ],
                                ),
                              ),
                            if (playlist.spotifyPlaylistId != null)
                              PopupMenuItem<String>(
                                value: 'refresh',
                                child: Row(
                                  children: [
                                    Icon(Icons.refresh_rounded, size: 18, color: p.ink),
                                    const SizedBox(width: 12),
                                    Text('Refresh', style: TextStyle(color: p.ink, fontSize: 13)),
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
                          ],
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),

        // Filter & Sort Bar (M3 Search Pill + ChoiceChips)
        if (baseTracks.isNotEmpty) ...[
          Material(
            color: Theme.of(context).colorScheme.surfaceContainerHigh,
            shape: const StadiumBorder(),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 2),
              child: Row(
                children: [
                  Icon(Icons.filter_list_rounded, size: 18, color: p.mutedInk),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      controller: _filterCtrl,
                      onChanged: (_) => setState(() => _editOrderMode = false),
                      style: TextStyle(color: p.ink, fontSize: 13),
                      decoration: InputDecoration(
                        filled: false,
                        border: InputBorder.none,
                        enabledBorder: InputBorder.none,
                        focusedBorder: InputBorder.none,
                        hintText: 'Filter songs in ${playlist.name}...',
                        hintStyle: TextStyle(color: p.mutedInk, fontSize: 12.5),
                        isDense: true,
                      ),
                    ),
                  ),
                  if (filterQuery.isNotEmpty)
                    IconButton(
                      tooltip: 'Clear filter',
                      icon: Icon(Icons.close_rounded, size: 16, color: p.mutedInk),
                      onPressed: () {
                        _filterCtrl.clear();
                        setState(() {});
                      },
                      visualDensity: VisualDensity.compact,
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 10),
          SizedBox(
            height: 40,
            child: ListView(
              scrollDirection: Axis.horizontal,
              children: PlaylistTrackSort.values.map((mode) {
                final selected = sort == mode;
                return Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    label: Text(mode.label),
                    selected: selected,
                    onSelected: (_) {
                      setState(() => _editOrderMode = false);
                      widget.library.setPlaylistSort(playlist.id, mode);
                    },
                  ),
                );
              }).toList(),
            ),
          ),
          const SizedBox(height: 12),
        ],

              ],
            ),
          ),
        ),
        if (arrangedTracks.isEmpty)
          SliverPadding(
            padding: EdgeInsets.fromLTRB(padLeftRight, 0, padLeftRight, padBottom),
            sliver: SliverToBoxAdapter(
              child: Container(
                padding: const EdgeInsets.all(24),
                decoration: BoxDecoration(
                  color: p.card,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: p.border),
                ),
                child: Text(
                  filterQuery.isNotEmpty
                      ? 'No tracks match "$filterQuery".'
                      : 'No tracks in this playlist yet.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: p.mutedInk, fontSize: 12.5),
                ),
              ),
            ),
          )
        else if (_editOrderMode && canReorder)
          SliverPadding(
            padding: EdgeInsets.fromLTRB(padLeftRight, 0, padLeftRight, padBottom),
            sliver: SliverToBoxAdapter(
              child: ReorderableListView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                itemCount: baseTracks.length,
                onReorder: (oldIndex, newIndex) => widget.library.reorderPlaylistTracks(
                  playlist.id,
                  oldIndex,
                  newIndex,
                ),
                itemBuilder: (_, i) {
                  final t = baseTracks[i];
                  return Container(
                    key: ValueKey('reord_${playlist.id}_${t.id}_$i'),
                    margin: const EdgeInsets.only(bottom: 8),
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                    decoration: BoxDecoration(
                      color: p.card,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: p.border),
                    ),
                    child: Row(
                      children: [
                        Icon(Icons.drag_handle_rounded, color: p.mutedInk),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                t.displayTitle,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(color: p.ink, fontSize: 13, fontWeight: FontWeight.w700),
                              ),
                              Text(
                                t.artist,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(color: p.mutedInk, fontSize: 11.5),
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          icon: const Icon(
                            Icons.remove_circle_outline_rounded,
                            size: 20,
                            color: Color(0xFFB3261E),
                          ),
                          tooltip: 'Remove from Playlist',
                          onPressed: () {
                            widget.library.removeTrackFromPlaylist(playlist.id, t.id);
                          },
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
          )
        else
          SliverPadding(
            padding: EdgeInsets.fromLTRB(padLeftRight, 0, padLeftRight, padBottom),
            sliver: SliverList.builder(
              itemCount: arrangedTracks.length,
              itemBuilder: (context, i) {
                final t = arrangedTracks[i];
                return Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: TrackRowCard(
                    track: t,
                    isActive: widget.player.currentTrack?.id == t.id,
                    isPlaying: widget.player.isPlaying,
                    downloadTask: downloadTaskById[t.id],
                    onTap: () {
                      unawaited(
                        widget.player.playTrack(t, queueContext: arrangedTracks),
                      );
                      if (!widget.isDesktopShell) widget.onOpenNowPlaying();
                    },
                    onDownloadTap: () => widget.library.downloadTrack(t),
                    onQueueTap: () => widget.player.addToQueue(t),
                    onAddToPlaylistTap: () => showAddToPlaylistSheet(
                      context,
                      library: widget.library,
                      track: t,
                    ),
                    onRemoveTap: canRemoveTrack
                        ? () {
                            widget.library.removeTrackFromPlaylist(playlist.id, t.id);
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text('Removed "${t.title}" from ${playlist.name}'),
                              ),
                            );
                          }
                        : null,
                  ),
                );
              },
            ),
          ),
      ],
    );
  }

  void _openCreatePlaylistDialog(BuildContext context) {
    final p = context.palette;
    final ctrl = TextEditingController();
    var syncSpotify = widget.library.isSpotifyConnected;
    showDialog<void>(
      context: context,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setDialogState) {
            return AlertDialog(
              backgroundColor: p.canvas,
              title: Text('New Playlist', style: TextStyle(color: p.ink, fontWeight: FontWeight.w800)),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: ctrl,
                    autofocus: true,
                    decoration: const InputDecoration(
                      hintText: 'Playlist name...',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  if (widget.library.isSpotifyConnected) ...[
                    const SizedBox(height: 8),
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      value: syncSpotify,
                      onChanged: (v) =>
                          setDialogState(() => syncSpotify = v ?? false),
                      title: Text(
                        'Also create on Spotify account',
                        style: TextStyle(color: p.ink, fontSize: 12.5),
                      ),
                    ),
                  ],
                ],
              ),
              actions: [
                TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('Cancel')),
                FilledButton(
                  onPressed: () async {
                    await widget.library.createCustomPlaylist(
                      ctrl.text,
                      syncToSpotify: syncSpotify,
                    );
                    if (ctx.mounted) Navigator.of(ctx).pop();
                  },
                  child: const Text('Create'),
                ),
              ],
            );
          },
        );
      },
    ).whenComplete(ctrl.dispose);
  }

  void _openImportSpotifyLinkDialog(BuildContext context) {
    final p = context.palette;
    final ctrl = TextEditingController();
    showDialog<void>(
      context: context,
      builder: (ctx) {
        return AlertDialog(
          backgroundColor: p.canvas,
          title: Text(
            'Import Playlist',
            style: TextStyle(color: p.ink, fontWeight: FontWeight.w800),
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Paste any Spotify, YouTube Music, Deezer, Apple Music, Tidal, or Amazon Music URL, or pick an .m3u file.',
                style: TextStyle(color: p.mutedInk, fontSize: 12),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: ctrl,
                autofocus: true,
                decoration: const InputDecoration(
                  hintText: 'Playlist or album URL',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 10),
              OutlinedButton.icon(
                onPressed: () async {
                  final picked = await FilePicker.platform.pickFiles(
                    type: FileType.custom,
                    allowedExtensions: const ['m3u', 'm3u8'],
                    withData: true,
                  );
                  if (picked == null || picked.files.isEmpty) return;
                  final f = picked.files.first;
                  final bytes = f.bytes;
                  if (bytes == null) {
                    if (!context.mounted) return;
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('Could not read file bytes.')),
                    );
                    return;
                  }
                  final content = utf8.decode(bytes, allowMalformed: true);
                  if (ctx.mounted) Navigator.of(ctx).pop();
                  try {
                    final pl = await widget.library.importM3uPlaylist(
                      f.name,
                      content,
                    );
                    if (!context.mounted) return;
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(
                          'Imported "${pl.name}" (${pl.tracks.length} tracks)',
                        ),
                      ),
                    );
                  } catch (e) {
                    if (!context.mounted) return;
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(content: Text(e.toString())),
                    );
                  }
                },
                icon: const Icon(Icons.playlist_add_check_rounded, size: 18),
                label: const Text('Pick .M3U / .M3U8 File'),
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('Cancel')),
            FilledButton(
              onPressed: () async {
                final url = ctrl.text.trim();
                if (url.isEmpty) return;
                Navigator.of(ctx).pop();
                try {
                  final pl = await widget.library.importExternalUrl(url);
                  if (!context.mounted) return;
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text('Imported "${pl.name}" (${pl.tracks.length} tracks)')),
                  );
                } catch (e) {
                  if (!context.mounted) return;
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text(e.toString())),
                  );
                }
              },
              child: const Text('Import'),
            ),
          ],
        );
      },
    ).whenComplete(ctrl.dispose);
  }

  void _openRenamePlaylistDialog(
    BuildContext context,
    OffbeatPlaylist playlist,
  ) {
    final p = context.palette;
    final ctrl = TextEditingController(text: playlist.name);
    showDialog<void>(
      context: context,
      builder: (ctx) {
        return AlertDialog(
          backgroundColor: p.card,
          title: Text(
            'Rename Playlist',
            style: TextStyle(color: p.ink, fontWeight: FontWeight.w800),
          ),
          content: TextField(
            controller: ctrl,
            autofocus: true,
            decoration: const InputDecoration(border: OutlineInputBorder()),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () async {
                await widget.library.renamePlaylist(playlist.id, ctrl.text);
                if (ctx.mounted) Navigator.of(ctx).pop();
              },
              child: const Text('Save'),
            ),
          ],
        );
      },
    ).whenComplete(ctrl.dispose);
  }

  void _confirmDeletePlaylist(
    BuildContext context,
    OffbeatPlaylist playlist,
  ) {
    final p = context.palette;
    showDialog<void>(
      context: context,
      builder: (ctx) {
        return AlertDialog(
          backgroundColor: p.card,
          title: Text(
            'Delete "${playlist.name}"?',
            style: TextStyle(color: p.ink, fontWeight: FontWeight.w800),
          ),
          content: Text(
            'This removes the playlist from your library. Offline song files stay safe.',
            style: TextStyle(color: p.mutedInk, fontSize: 12.5),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Cancel'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFFB3261E),
                foregroundColor: Colors.white,
              ),
              onPressed: () async {
                await widget.library.deletePlaylist(playlist.id);
                if (!mounted) return;
                if (_activeId == playlist.id) _openPlaylist(null);
                if (ctx.mounted) Navigator.of(ctx).pop();
              },
              child: const Text('Delete'),
            ),
          ],
        );
      },
    );
  }

  void _openAddSongsToPlaylistSheet(
    BuildContext context,
    OffbeatPlaylist playlist,
  ) {
    final p = context.palette;
    final queryCtrl = TextEditingController();
    final yt = widget.youtube ?? YouTubeMusicService();
    List<Track> remoteResults = const [];
    bool searchingYt = false;

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: p.canvas,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setSheetState) {
            return AnimatedBuilder(
              animation: widget.library,
              builder: (_, _) {
                final latestPlaylist = widget.library.playlists.firstWhere(
                  (pl) => pl.id == playlist.id,
                  orElse: () => playlist,
                );
                final q = queryCtrl.text.trim().toLowerCase();
                final libraryPool = widget.library.allTracks.where((t) {
                  if (q.isEmpty) return true;
                  return t.title.toLowerCase().contains(q) ||
                      t.artist.toLowerCase().contains(q);
                }).toList();
                final combined = <Track>[
                  ...remoteResults,
                  ...libraryPool.where(
                    (l) => !remoteResults.any((r) => r.id == l.id),
                  ),
                ];

                return DraggableScrollableSheet(
                  expand: false,
                  initialChildSize: 0.78,
                  maxChildSize: 0.94,
                  builder: (_, scrollCtrl) {
                    return Padding(
                      padding: EdgeInsets.fromLTRB(
                        20,
                        20,
                        20,
                        24 + MediaQuery.viewInsetsOf(ctx).bottom,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Add Songs to "${latestPlaylist.name}"',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: p.ink,
                              fontSize: 17,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          const SizedBox(height: 12),
                          Row(
                            children: [
                              Expanded(
                                child: TextField(
                                  controller: queryCtrl,
                                  onChanged: (_) => setSheetState(() {}),
                                  decoration: const InputDecoration(
                                    hintText: 'Filter library or search YT Music...',
                                    border: OutlineInputBorder(),
                                    isDense: true,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              FilledButton(
                                onPressed: searchingYt
                                    ? null
                                    : () async {
                                        final text = queryCtrl.text.trim();
                                        if (text.isEmpty) return;
                                        if (widget.library.offlineMode) {
                                          ScaffoldMessenger.of(context).showSnackBar(
                                            const SnackBar(
                                              content: Text(
                                                'Offline Mode is on. Turn it off to search YT Music.',
                                              ),
                                            ),
                                          );
                                          return;
                                        }
                                        setSheetState(() => searchingYt = true);
                                        try {
                                          final res = await yt.searchTracks(
                                            text,
                                            limit: 12,
                                          );
                                          if (ctx.mounted) {
                                            setSheetState(() => remoteResults = res);
                                          }
                                        } catch (e) {
                                          if (context.mounted) {
                                            ScaffoldMessenger.of(context).showSnackBar(
                                              SnackBar(
                                                content: Text(
                                                  'Search failed: ${YouTubeMusicService.formatUserFriendlyError(e)}',
                                                ),
                                              ),
                                            );
                                          }
                                        }
                                        if (ctx.mounted) {
                                          setSheetState(() => searchingYt = false);
                                        }
                                      },
                                child: searchingYt
                                    ? const SizedBox(
                                        width: 14,
                                        height: 14,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2,
                                        ),
                                      )
                                    : const Text('YT'),
                              ),
                            ],
                          ),
                          const SizedBox(height: 12),
                          Expanded(
                            child: combined.isEmpty
                                ? Center(
                                    child: Text(
                                      'No matching songs. Tap YT to search online.',
                                      style: TextStyle(color: p.mutedInk),
                                    ),
                                  )
                                : ListView.separated(
                                    controller: scrollCtrl,
                                    itemCount: combined.length,
                                    separatorBuilder: (_, _) =>
                                        const SizedBox(height: 8),
                                    itemBuilder: (_, idx) {
                                      final t = combined[idx];
                                      final added = latestPlaylist.tracks
                                          .any((x) => x.id == t.id);
                                      return Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 12,
                                          vertical: 9,
                                        ),
                                        decoration: BoxDecoration(
                                          color: added ? p.secondary : p.card,
                                          borderRadius:
                                              BorderRadius.circular(16),
                                          border: Border.all(
                                            color: added ? p.accent : p.border,
                                          ),
                                        ),
                                        child: Row(
                                          children: [
                                            OffbeatArtwork(
                                              track: t,
                                              size: 40,
                                              borderRadius: 10,
                                            ),
                                            const SizedBox(width: 10),
                                            Expanded(
                                              child: Column(
                                                crossAxisAlignment:
                                                    CrossAxisAlignment.start,
                                                children: [
                                                  Text(
                                                    t.title,
                                                    maxLines: 1,
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                    style: TextStyle(
                                                      color: p.ink,
                                                      fontSize: 13,
                                                      fontWeight:
                                                          FontWeight.w700,
                                                    ),
                                                  ),
                                                  Text(
                                                    t.artist,
                                                    maxLines: 1,
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                    style: TextStyle(
                                                      color: p.mutedInk,
                                                      fontSize: 11.5,
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            ),
                                            IconButton(
                                              tooltip: added
                                                  ? 'Remove from playlist'
                                                  : 'Add to playlist',
                                              icon: Icon(
                                                added
                                                    ? Icons.check_circle_rounded
                                                    : Icons
                                                        .add_circle_outline_rounded,
                                                color: added
                                                    ? p.accent
                                                    : p.ink,
                                              ),
                                              onPressed: () {
                                                if (added) {
                                                  widget.library
                                                      .removeTrackFromPlaylist(
                                                    latestPlaylist.id,
                                                    t.id,
                                                  );
                                                } else {
                                                  widget.library
                                                      .addTrackToPlaylist(
                                                    latestPlaylist.id,
                                                    t,
                                                  );
                                                }
                                              },
                                            ),
                                          ],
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
          },
        );
      },
    ).whenComplete(queryCtrl.dispose);
  }
}
