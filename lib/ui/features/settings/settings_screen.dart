import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../data/services/spotify_import_service.dart';
import '../../../data/services/spotify_loopback_server.dart';
import '../../../data/services/youtube_music_service.dart';
import '../../../domain/models/sync_state.dart';
import '../../../domain/models/track.dart';
import '../../core/motion_widgets.dart';
import '../../core/offbeat_theme.dart';
import '../../view_models/audio_player_viewmodel.dart';
import '../../view_models/library_viewmodel.dart';

/// Settings screen housing Cross-Device Sync, Spotify Account, Storage/Downloads, and Preferences.
class SettingsScreen extends StatelessWidget {
  const SettingsScreen({
    super.key,
    required this.library,
    required this.player,
    required this.spotify,
    this.isDesktopShell = false,
  });

  final LibraryViewModel library;
  final AudioPlayerViewModel player;
  final SpotifyImportService spotify;
  final bool isDesktopShell;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final activeTasks = library.downloadTasks
        .where((t) => t.status == DownloadStatus.downloading)
        .toList();

    return LayoutBuilder(
      builder: (context, constraints) {
        final baseHPad = isDesktopShell ? OffbeatDesign.space24 : OffbeatDesign.space16;
        final extraHPad = ((constraints.maxWidth - OffbeatDesign.settingsMaxWidth) / 2)
            .clamp(0.0, double.infinity);
        final hPad = baseHPad + extraHPad;
        return CustomScrollView(
          cacheExtent: 600,
          physics: OffbeatMotion.scrollPhysics(
            context,
            isDesktop: isDesktopShell,
          ),
          slivers: [
            OffbeatLargeTitleSliver(
              title: 'Settings & Sync',
              subtitle:
                  'Cross-device sync, offline storage, Spotify account, and playback controls.',
              isDesktop: isDesktopShell,
              horizontalPadding: hPad,
            ),
            SliverPadding(
              padding: EdgeInsets.fromLTRB(
                hPad,
                OffbeatDesign.space8,
                hPad,
                isDesktopShell ? OffbeatDesign.space32 : 144,
              ),
              sliver: SliverList.list(
                children: [

        if (library.statusMessage != null)
          Container(
            margin: const EdgeInsets.only(bottom: OffbeatDesign.space16),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
            decoration: BoxDecoration(
              color: p.primaryContainer,
              borderRadius: BorderRadius.circular(OffbeatDesign.radiusContainer),
            ),
            child: Text(
              library.statusMessage!,
              style: TextStyle(
                color: p.onPrimaryContainer,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),

        const _SettingsSectionHeading(label: 'ACCOUNT & SYNC'),
        const SizedBox(height: OffbeatDesign.space8),

        // 1. Cross-Device Account Sync Card (Mobile <-> Laptop)
        _SettingsCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: OffbeatDesign.space8,
                runSpacing: OffbeatDesign.space4,
                children: [
                  Text(
                    'Cross-Device Sync',
                    style: TextStyle(color: p.ink, fontSize: 14, fontWeight: FontWeight.w800),
                  ),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 7,
                        height: 7,
                        decoration: BoxDecoration(shape: BoxShape.circle, color: p.ink),
                      ),
                      const SizedBox(width: 6),
                      Text(
                        library.syncState.isConnected ? 'Active' : 'Local Only',
                        style: TextStyle(color: p.ink, fontSize: 11.5, fontWeight: FontWeight.w600),
                      ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                library.syncState.isConnected
                    ? 'Account: ${library.syncState.accountEmail} • Devices: ${library.syncState.connectedDevices.join(", ")}'
                    : 'Connect your free Supabase account to sync playlists, likes, rematches & playback handoff between Mobile and Laptop.',
                style: TextStyle(color: p.mutedInk, fontSize: 12, height: 1.4),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: FilledButton(
                      onPressed: () => _openCloudSyncDialog(context),
                      style: FilledButton.styleFrom(
                        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 12),
                        minimumSize: const Size(0, 38),
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      child: Text(
                        library.syncState.isConnected ? 'Sync Now' : 'Setup Free Cloud Sync',
                        style: const TextStyle(fontSize: 12),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: FilledButton.tonal(
                      onPressed: () async {
                        try {
                          final json = await library.exportBackupJson();
                          await Clipboard.setData(ClipboardData(text: json));
                          if (!context.mounted) return;
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text(
                                'Library JSON backup copied to clipboard.',
                              ),
                            ),
                          );
                        } catch (e) {
                          if (!context.mounted) return;
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text(
                                'Export failed: ${YouTubeMusicService.formatUserFriendlyError(e)}',
                              ),
                            ),
                          );
                        }
                      },
                      style: FilledButton.styleFrom(
                        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 12),
                        minimumSize: const Size(0, 38),
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      child: const Text('Export JSON', style: TextStyle(fontSize: 12)),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: OffbeatDesign.space8),
              SizedBox(
                width: double.infinity,
                height: OffbeatDesign.buttonHeight,
                child: OutlinedButton(
                  onPressed: () => _openRestoreBackupDialog(context),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(0, OffbeatDesign.buttonHeight),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  child: const Text('Restore JSON Backup', style: TextStyle(fontSize: 12.5)),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: OffbeatDesign.space8),

        // 2. Spotify Account Connection (1-Tap WebView Auto-Sync + Fallback)
        _SettingsCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: OffbeatDesign.space8,
                runSpacing: OffbeatDesign.space4,
                children: [
                  Text(
                    'Spotify Account Sync',
                    style: TextStyle(color: p.ink, fontSize: 14, fontWeight: FontWeight.w800),
                  ),
                  Text(
                    library.isSpotifyConnected
                        ? (library.spotifySessionExpired
                            ? '● Re-login Needed'
                            : '● ${library.spotifySession!.displayName}')
                        : '● Disconnected',
                    style: TextStyle(
                      color: library.isSpotifyConnected && !library.spotifySessionExpired
                          ? p.accent
                          : p.mutedInk,
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                library.isSpotifyConnected
                    ? 'Signed in once — your public, private, and Liked Songs sync automatically on startup.'
                    : 'Sign in once with your Spotify account (no API key needed) to automatically pull all your playlists & Liked Songs.',
                style: TextStyle(color: p.mutedInk, fontSize: 12, height: 1.4),
              ),
              const SizedBox(height: 12),
              if (library.isSpotifyConnected) ...[
                Row(
                  children: [
                    Expanded(
                      child: FilledButton(
                        onPressed: library.isSyncingSpotify
                            ? null
                            : () async {
                                try {
                                  if (library.spotifySessionExpired &&
                                      SpotifyImportService.supportsNativeWebLogin) {
                                    await _handleNativeSpotifyConnect(context);
                                    return;
                                  }
                                  final res = await library.syncSpotifyLibrary();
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
                        style: FilledButton.styleFrom(
                          padding: const EdgeInsets.symmetric(vertical: 11),
                        ),
                        child: Text(
                          library.isSyncingSpotify
                              ? 'Syncing Spotify...'
                              : (library.spotifySessionExpired
                                  ? 'Reconnect Spotify'
                                  : 'Sync Playlists Now'),
                          style: const TextStyle(fontSize: 12),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    FilledButton.tonal(
                      onPressed: () async {
                        await library.disconnectSpotify();
                        if (!context.mounted) return;
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text('Disconnected Spotify account.')),
                        );
                      },
                      style: FilledButton.styleFrom(
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                      ),
                      child: const Text('Sign Out', style: TextStyle(fontSize: 12)),
                    ),
                  ],
                ),
              ] else ...[
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    onPressed: () => _handleNativeSpotifyConnect(context),
                    style: FilledButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 14),
                      minimumSize: const Size(0, 38),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    child: Text(
                      SpotifyImportService.supportsNativeWebLogin
                          ? 'Connect Spotify Account (1-Tap Login)'
                          : 'Connect Spotify via Session Cookie',
                      style: const TextStyle(fontSize: 12),
                    ),
                  ),
                ),
                const SizedBox(height: 4),
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton(
                    onPressed: () => _openSpotifyOAuthDialog(context),
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                      minimumSize: Size.zero,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    child: Text(
                      'Advanced: Paste Cookie / OAuth PKCE',
                      style: TextStyle(color: p.mutedInk, fontSize: 11.5),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: OffbeatDesign.space24),
        const _SettingsSectionHeading(label: 'STORAGE & DOWNLOADS'),
        const SizedBox(height: OffbeatDesign.space8),

        // 3. Offline Storage & Download Quality
        _SettingsCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: OffbeatDesign.space8,
                runSpacing: OffbeatDesign.space4,
                children: [
                  Text(
                    'Offline Storage & Quality',
                    style: TextStyle(color: p.ink, fontSize: 14, fontWeight: FontWeight.w800),
                  ),
                  Text(
                    '${library.formattedStorageUsed} • ${library.downloadedTracks.length} songs',
                    style: TextStyle(
                      color: p.mutedInk,
                      fontSize: 11.5,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              ClipRRect(
                borderRadius: BorderRadius.circular(OffbeatDesign.radiusPill),
                child: LinearProgressIndicator(
                  value: (library.totalDownloadedBytes / (1024 * 1024 * 2048)).clamp(0.04, 1.0),
                  minHeight: 6,
                  backgroundColor: p.surfaceHighest,
                  valueColor: AlwaysStoppedAnimation(p.accent),
                  stopIndicatorColor: Colors.transparent,
                  stopIndicatorRadius: 0,
                ),
              ),
              const SizedBox(height: 14),
              Text(
                'Download & Stream Bitrate',
                style: TextStyle(color: p.mutedInk, fontSize: 11.5, fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: AudioQualityTier.values.map((tier) {
                  final selected = library.qualityTier == tier;
                  return ChoiceChip(
                    label: Text(tier.label),
                    selected: selected,
                    onSelected: (_) => library.setQualityTier(tier),
                  );
                }).toList(),
              ),
              const SizedBox(height: 10),
              SwitchListTile.adaptive(
                contentPadding: EdgeInsets.zero,
                value: library.offlineMode,
                onChanged: library.setOfflineMode,
                title: Text(
                  'Offline Mode',
                  style: TextStyle(color: p.ink, fontSize: 13, fontWeight: FontWeight.w600),
                ),
                subtitle: Text(
                  'Use downloaded songs, local files, and cached albums only',
                  style: TextStyle(color: p.mutedInk, fontSize: 11),
                ),
              ),
              SwitchListTile.adaptive(
                contentPadding: EdgeInsets.zero,
                value: library.wifiOnly,
                onChanged: library.setWifiOnly,
                title: Text(
                  'Wi-Fi Only Downloads',
                  style: TextStyle(color: p.ink, fontSize: 13, fontWeight: FontWeight.w600),
                ),
              ),
              SwitchListTile.adaptive(
                contentPadding: EdgeInsets.zero,
                value: library.autoDownloadLiked,
                onChanged: library.setAutoDownloadLiked,
                title: Text(
                  'Auto-Download Liked Songs',
                  style: TextStyle(color: p.ink, fontSize: 13, fontWeight: FontWeight.w600),
                ),
                subtitle: Text(
                  'Keep liked songs downloaded automatically for offline listening',
                  style: TextStyle(color: p.mutedInk, fontSize: 11),
                ),
              ),
              if (library.downloadedTracks.isNotEmpty) ...[
                const SizedBox(height: 8),
                OffbeatTapScale(
                  onTap: () async {
                    final count = await library.exportPlaylistToMusic(
                      library.downloadedTracks,
                    );
                    if (!context.mounted) return;
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(
                          'Exported $count track(s) to Music/Offbeat.',
                        ),
                      ),
                    );
                  },
                  child: Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 11,
                    ),
                    decoration: BoxDecoration(
                      color: p.secondary,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    alignment: Alignment.center,
                    child: Text(
                      'Export Offline Songs to Music/Offbeat (${library.downloadedTracks.length})',
                      style: TextStyle(
                        color: p.ink,
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
              ],
              if (library.upgradableAacCount > 0 || library.isUpgradingAac) ...[
                const SizedBox(height: 8),
                OffbeatTapScale(
                  onTap: library.isUpgradingAac
                      ? null
                      : () async {
                          final upgraded =
                              await library.upgradeAacDownloadsToOpus();
                          if (!context.mounted) return;
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text(
                                upgraded > 0
                                    ? 'Upgraded $upgraded AAC download(s) to Opus.'
                                    : 'No AAC downloads could be upgraded.',
                              ),
                            ),
                          );
                        },
                  child: Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 11,
                    ),
                    decoration: BoxDecoration(
                      color: p.secondary,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    alignment: Alignment.center,
                    child: Text(
                      library.isUpgradingAac
                          ? 'Upgrading AAC Downloads to Opus...'
                          : 'Upgrade AAC Downloads to Opus (${library.upgradableAacCount})',
                      style: TextStyle(
                        color: p.ink,
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
              ],
              if (library.downloadTasks.isNotEmpty) ...[
                Divider(color: p.border),
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 8,
                  runSpacing: 2,
                  children: [
                    Text(
                      'Download Queue (${library.downloadTasks.length})',
                      style: TextStyle(
                        color: p.ink,
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Wrap(
                      spacing: 2,
                      runSpacing: 2,
                      children: [
                        if (activeTasks.isNotEmpty)
                          TextButton(
                            onPressed: library.cancelBatchDownloads,
                            style: TextButton.styleFrom(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                              minimumSize: Size.zero,
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            ),
                            child: const Text('Stop Batch', style: TextStyle(fontSize: 12)),
                          ),
                        if (library.downloadTasks
                            .any((t) => t.status == DownloadStatus.failed))
                          TextButton(
                            onPressed: library.retryAllFailedDownloads,
                            style: TextButton.styleFrom(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                              minimumSize: Size.zero,
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            ),
                            child: const Text('Retry Failed', style: TextStyle(fontSize: 12)),
                          ),
                        TextButton(
                          onPressed: library.clearCompletedDownloads,
                          style: TextButton.styleFrom(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                            minimumSize: Size.zero,
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          ),
                          child: const Text('Clear Done', style: TextStyle(fontSize: 12)),
                        ),
                      ],
                    ),
                  ],
                ),
                ...library.downloadTasks.map((task) {
                  return Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    task.title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(color: p.ink, fontSize: 12, fontWeight: FontWeight.w600),
                                  ),
                                  if (task.status == DownloadStatus.failed &&
                                      task.errorMessage != null &&
                                      task.errorMessage!.isNotEmpty)
                                    Text(
                                      task.errorMessage!,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        color: Theme.of(context).colorScheme.error,
                                        fontSize: 10.5,
                                      ),
                                    ),
                                ],
                              ),
                            ),
                            if (task.status == DownloadStatus.failed)
                              TextButton(
                                onPressed: () => library.retryDownload(task.trackId),
                                child: const Text('Retry'),
                              )
                            else
                              Text(
                                task.status == DownloadStatus.completed
                                    ? 'Done'
                                    : '${(task.progress * 100).round()}%',
                                style: TextStyle(color: p.mutedInk, fontSize: 11.5),
                              ),
                          ],
                        ),
                        if (task.status == DownloadStatus.downloading) ...[
                          const SizedBox(height: 5),
                          LinearProgressIndicator(
                            value: task.progress > 0 ? task.progress : null,
                            minHeight: 4,
                            backgroundColor: p.secondary,
                            valueColor: AlwaysStoppedAnimation(p.ink),
                            borderRadius: BorderRadius.circular(99),
                          ),
                        ],
                      ],
                    ),
                  );
                }),
              ],
              if (library.downloadedTracks.isNotEmpty) ...[
                Divider(color: p.border),
                _DownloadedTracksPreviewList(
                  library: library,
                  player: player,
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: OffbeatDesign.space24),
        const _SettingsSectionHeading(label: 'PLAYBACK & AUDIO'),
        const SizedBox(height: OffbeatDesign.space8),

        // 4. Local Music Folder & Playback Preferences
        _SettingsCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: OffbeatDesign.space8,
                runSpacing: OffbeatDesign.space4,
                children: [
                  Text(
                    'Local Music & Preferences',
                    style: TextStyle(color: p.ink, fontSize: 14, fontWeight: FontWeight.w800),
                  ),
                  Text(
                    '${library.localTracks.length} local files',
                    style: TextStyle(color: p.mutedInk, fontSize: 11.5),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              SizedBox(
                width: double.infinity,
                child: FilledButton.tonalIcon(
                  onPressed: () async {
                    final dirPath = await FilePicker.platform.getDirectoryPath();
                    if (dirPath == null) return;
                    final count = await library.scanLocalMusicFolder(dirPath);
                    if (!context.mounted) return;
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(content: Text('Scanned $count local audio tracks.')),
                    );
                  },
                  icon: const Icon(Icons.folder_open_rounded, size: 17),
                  label: const Text(
                    'Scan Local Music Folder (.mp3 / .m4a / .flac)',
                    style: TextStyle(fontSize: 12),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              SwitchListTile.adaptive(
                contentPadding: EdgeInsets.zero,
                value: library.sponsorBlockEnabled,
                onChanged: library.setSponsorBlock,
                title: Text(
                  'SponsorBlock Auto-Skip',
                  style: TextStyle(color: p.ink, fontSize: 13, fontWeight: FontWeight.w600),
                ),
                subtitle: Text(
                  'Skip non-music video intros and outros automatically',
                  style: TextStyle(color: p.mutedInk, fontSize: 11.5),
                ),
              ),
              SwitchListTile.adaptive(
                contentPadding: EdgeInsets.zero,
                value: library.normalizationEnabled &&
                    !player.isNormalizationBypassedForUsbDac,
                onChanged: player.setNormalizationEnabled,
                title: Text(
                  'Volume Normalization (Loudness)',
                  style: TextStyle(color: p.ink, fontSize: 13, fontWeight: FontWeight.w600),
                ),
                subtitle: Text(
                  player.isNormalizationBypassedForUsbDac
                      ? 'Bypassed automatically while USB DAC is connected'
                      : 'Consistent audio volume across different songs',
                  style: TextStyle(color: p.mutedInk, fontSize: 11.5),
                ),
              ),
              SwitchListTile.adaptive(
                contentPadding: EdgeInsets.zero,
                value: player.slowedReverb,
                onChanged: player.setSlowedReverb,
                title: Text(
                  'Slowed + Reverb DSP',
                  style: TextStyle(color: p.ink, fontSize: 13, fontWeight: FontWeight.w600),
                ),
                subtitle: Text(
                  '0.85x speed with Android hall reverb',
                  style: TextStyle(color: p.mutedInk, fontSize: 11.5),
                ),
              ),
              const SizedBox(height: OffbeatDesign.space8),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'Crossfade',
                    style: TextStyle(color: p.ink, fontSize: 13, fontWeight: FontWeight.w600),
                  ),
                  Text(
                    player.crossfadeSeconds == 0 ? 'Off' : '${player.crossfadeSeconds}s',
                    style: TextStyle(
                      color: p.accent,
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
              SizedBox(
                width: double.infinity,
                child: Slider(
                  value: player.crossfadeSeconds.toDouble(),
                  min: 0,
                  max: 6,
                  divisions: 6,
                  activeColor: p.accent,
                  onChanged: (v) => player.setCrossfadeSeconds(v.round()),
                ),
              ),
              SwitchListTile.adaptive(
                contentPadding: EdgeInsets.zero,
                value: library.autoRadio,
                onChanged: library.setAutoRadio,
                title: Text(
                  'Auto-Radio Infinite Queue',
                  style: TextStyle(color: p.ink, fontSize: 13, fontWeight: FontWeight.w600),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: OffbeatDesign.space24),
        const _SettingsSectionHeading(label: 'APPEARANCE'),
        const SizedBox(height: OffbeatDesign.space8),
        _SettingsCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SwitchListTile.adaptive(
                contentPadding: EdgeInsets.zero,
                value: library.dynamicAccentEnabled,
                onChanged: (v) async {
                  await library.setDynamicAccent(v);
                  player.syncThemeToWidget();
                },
                title: Text(
                  'Dynamic Cover Accent Theme',
                  style: TextStyle(color: p.ink, fontSize: 13, fontWeight: FontWeight.w600),
                ),
                subtitle: Text(
                  'Adapts player accents & home widget from track artwork',
                  style: TextStyle(color: p.mutedInk, fontSize: 11.5),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'Appearance',
                style: TextStyle(color: p.ink, fontSize: 13, fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 2),
              Text(
                'Matches your phone or laptop theme when set to System',
                style: TextStyle(color: p.mutedInk, fontSize: 11.5),
              ),
              const SizedBox(height: 10),
              SizedBox(
                width: double.infinity,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: SegmentedButton<ThemeMode>(
                    showSelectedIcon: false,
                    segments: const [
                      ButtonSegment<ThemeMode>(
                        value: ThemeMode.system,
                        label: Text('System', style: TextStyle(fontSize: 12)),
                        icon: Icon(Icons.brightness_auto_rounded, size: 16),
                      ),
                      ButtonSegment<ThemeMode>(
                        value: ThemeMode.light,
                        label: Text('Light', style: TextStyle(fontSize: 12)),
                        icon: Icon(Icons.light_mode_rounded, size: 16),
                      ),
                      ButtonSegment<ThemeMode>(
                        value: ThemeMode.dark,
                        label: Text('Dark', style: TextStyle(fontSize: 12)),
                        icon: Icon(Icons.dark_mode_rounded, size: 16),
                      ),
                    ],
                    selected: {library.themeMode},
                    onSelectionChanged: (selection) async {
                      if (selection.isEmpty) return;
                      await library.setThemeMode(selection.first);
                      player.syncThemeToWidget();
                    },
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: OffbeatDesign.space24),
        const _SettingsSectionHeading(label: 'INTEGRATIONS'),
        const SizedBox(height: OffbeatDesign.space8),

        // 5. Discord Rich Presence & Android Auto
        _SettingsCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: OffbeatDesign.space8,
                runSpacing: OffbeatDesign.space4,
                children: [
                  Text(
                    'Discord Rich Presence',
                    style: TextStyle(color: p.ink, fontSize: 14, fontWeight: FontWeight.w800),
                  ),
                  Text(
                    player.isDiscordConnected
                        ? '● Live'
                        : (library.isDiscordConfigured ? '● Ready' : '● Off'),
                    style: TextStyle(
                      color: player.isDiscordConnected ? p.accent : p.mutedInk,
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                'Displays "Listening to <Track>" on Discord Gateway + Android Auto MediaBrowser enabled for car head units.',
                style: TextStyle(color: p.mutedInk, fontSize: 12),
              ),
              const SizedBox(height: 8),
              SwitchListTile.adaptive(
                contentPadding: EdgeInsets.zero,
                value: library.discordRpcEnabled,
                onChanged: (enabled) async {
                  if (enabled && library.discordToken.isEmpty) {
                    _openDiscordDialog(context);
                    return;
                  }
                  await library.saveDiscordConfig(
                    token: library.discordToken,
                    enabled: enabled,
                  );
                },
                title: Text(
                  'Enable Discord Listening Status',
                  style: TextStyle(color: p.ink, fontSize: 13, fontWeight: FontWeight.w600),
                ),
              ),
              Row(
                children: [
                  Expanded(
                    child: library.discordToken.isNotEmpty
                        ? FilledButton.tonal(
                            onPressed: () => _openDiscordDialog(context),
                            child: const Text('Update Discord Token', style: TextStyle(fontSize: 12)),
                          )
                        : FilledButton(
                            onPressed: () => _openDiscordDialog(context),
                            child: const Text('Connect Discord', style: TextStyle(fontSize: 12)),
                          ),
                  ),
                  if (library.discordToken.isNotEmpty) ...[
                    const SizedBox(width: 8),
                    OutlinedButton(
                      onPressed: library.disconnectDiscord,
                      child: const Text('Disconnect', style: TextStyle(fontSize: 12)),
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),

        // 6. Last.fm Scrobbling
        _SettingsCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: OffbeatDesign.space8,
                runSpacing: OffbeatDesign.space4,
                children: [
                  Text(
                    'Last.fm Scrobbling',
                    style: TextStyle(color: p.ink, fontSize: 14, fontWeight: FontWeight.w800),
                  ),
                  Text(
                    library.isLastFmConnected
                        ? '● @${library.lastFmUsername}'
                        : '● Disconnected',
                    style: TextStyle(
                      color: library.isLastFmConnected ? p.accent : p.mutedInk,
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                'Automatically logs Now Playing & scrobbles after 50% playback to your Last.fm profile.',
                style: TextStyle(color: p.mutedInk, fontSize: 12),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: library.isLastFmConnected
                        ? FilledButton.tonal(
                            onPressed: () => _openLastFmDialog(context),
                            child: const Text('Update Last.fm Account', style: TextStyle(fontSize: 12)),
                          )
                        : FilledButton(
                            onPressed: () => _openLastFmDialog(context),
                            child: const Text('Connect Last.fm', style: TextStyle(fontSize: 12)),
                          ),
                  ),
                  if (library.isLastFmConnected) ...[
                    const SizedBox(width: 8),
                    OutlinedButton(
                      onPressed: library.disconnectLastFm,
                      child: const Text('Sign Out', style: TextStyle(fontSize: 12)),
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }

  void _openDiscordDialog(BuildContext context) {
    final p = context.palette;
    final tokenCtrl = TextEditingController(text: library.discordToken);
    showDialog<void>(
      context: context,
      builder: (ctx) {
        return AlertDialog(
          backgroundColor: p.card,
          title: Text('Discord Rich Presence', style: TextStyle(color: p.ink)),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Paste your Discord Gateway authorization token to show live "Listening to offBeat" status on Discord.',
                style: TextStyle(color: p.mutedInk, fontSize: 12),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: tokenCtrl,
                obscureText: true,
                decoration: const InputDecoration(
                  labelText: 'Discord Token',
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
                final val = tokenCtrl.text.trim();
                if (val.isEmpty) return;
                await library.saveDiscordConfig(token: val, enabled: true);
                if (ctx.mounted) Navigator.of(ctx).pop();
              },
              child: const Text('Save & Connect'),
            ),
          ],
        );
      },
    ).whenComplete(tokenCtrl.dispose);
  }

  void _openLastFmDialog(BuildContext context) {
    final p = context.palette;
    final keyCtrl = TextEditingController();
    final secretCtrl = TextEditingController();
    final userCtrl = TextEditingController(text: library.lastFmUsername);
    final passCtrl = TextEditingController();

    showDialog<void>(
      context: context,
      builder: (ctx) {
        return AlertDialog(
          backgroundColor: p.card,
          title: Text('Last.fm Scrobbling', style: TextStyle(color: p.ink)),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'Create a free API account at last.fm/api/account/create to get your API Key & Secret.',
                  style: TextStyle(color: p.mutedInk, fontSize: 11.5),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: keyCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Last.fm API Key',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: secretCtrl,
                  obscureText: true,
                  decoration: const InputDecoration(
                    labelText: 'Last.fm Shared Secret',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: userCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Username',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: passCtrl,
                  obscureText: true,
                  decoration: const InputDecoration(
                    labelText: 'Password',
                    border: OutlineInputBorder(),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () async {
                try {
                  await library.signInLastFm(
                    apiKey: keyCtrl.text,
                    apiSecret: secretCtrl.text,
                    username: userCtrl.text,
                    password: passCtrl.text,
                  );
                  if (ctx.mounted) Navigator.of(ctx).pop();
                } catch (e) {
                  if (!context.mounted) return;
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text(e.toString())),
                  );
                }
              },
              child: const Text('Connect'),
            ),
          ],
        );
      },
    ).whenComplete(() {
      keyCtrl.dispose();
      secretCtrl.dispose();
      userCtrl.dispose();
      passCtrl.dispose();
    });
  }

  void _openRestoreBackupDialog(BuildContext context) {
    final p = context.palette;
    final jsonCtrl = TextEditingController();
    showDialog<void>(
      context: context,
      builder: (ctx) {
        return AlertDialog(
          backgroundColor: p.card,
          title: Text('Restore JSON Backup', style: TextStyle(color: p.ink)),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Pick an offBeat backup .json file or paste exported JSON below.',
                style: TextStyle(color: p.mutedInk, fontSize: 12),
              ),
              const SizedBox(height: 10),
              OutlinedButton.icon(
                onPressed: () async {
                  final picked = await FilePicker.platform.pickFiles(
                    type: FileType.custom,
                    allowedExtensions: const ['json'],
                    withData: true,
                  );
                  if (picked == null || picked.files.isEmpty) return;
                  final bytes = picked.files.first.bytes;
                  if (bytes == null) return;
                  jsonCtrl.text = utf8.decode(bytes, allowMalformed: true);
                },
                icon: const Icon(Icons.upload_file_rounded, size: 18),
                label: const Text('Pick .JSON File'),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: jsonCtrl,
                maxLines: 4,
                decoration: const InputDecoration(
                  hintText: '{"app": "Offbeat", ...}',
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
                final raw = jsonCtrl.text.trim();
                if (raw.isEmpty) return;
                try {
                  final res = await library.restoreBackupJson(raw);
                  if (ctx.mounted) Navigator.of(ctx).pop();
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(
                          'Restored ${res.playlistsCount} playlists & ${res.likedCount} likes.',
                        ),
                      ),
                    );
                  }
                } catch (e) {
                  if (!context.mounted) return;
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text('Invalid backup JSON: $e')),
                  );
                }
              },
              child: const Text('Restore'),
            ),
          ],
        );
      },
    ).whenComplete(jsonCtrl.dispose);
  }

  Future<void> _handleNativeSpotifyConnect(BuildContext context) async {
    if (!SpotifyImportService.supportsNativeWebLogin) {
      _openSpotifyCookieDialog(context);
      return;
    }
    try {
      final res = await library.connectSpotifyWithNativeLogin();
      if (!context.mounted) return;
      if (res == null) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Connected! Synced ${res.playlistsCount} playlists & ${res.likedCount} liked songs.',
          ),
        ),
      );
    } catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Spotify login failed: $e')),
      );
    }
  }

  void _openSpotifyCookieDialog(BuildContext context) {
    final p = context.palette;
    final cookieCtrl = TextEditingController();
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
                'Open open.spotify.com in your browser, copy your `sp_dc` cookie (DevTools -> Application -> Cookies), or restore an offBeat JSON backup from your phone.',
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
              const SizedBox(height: 12),
              TextField(
                controller: cookieCtrl,
                decoration: const InputDecoration(
                  labelText: 'sp_dc cookie value',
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
                final val = cookieCtrl.text.trim();
                if (val.isEmpty) return;
                Navigator.of(ctx).pop();
                try {
                  final res = await library.connectSpotifyWithSpDc(val);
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
    ).whenComplete(cookieCtrl.dispose);
  }

  void _openSpotifyOAuthDialog(BuildContext context) {
    final p = context.palette;
    final spDcCtrl = TextEditingController();
    final clientIdCtrl = TextEditingController(text: library.spotifyClientId);
    final codeCtrl = TextEditingController();
    String? activeVerifier;
    String? oauthStatus;
    var waitingBrowser = false;
    final desktopLoopback = SpotifyLoopbackServer.isSupported;
    final loopbackServer = desktopLoopback ? SpotifyLoopbackServer() : null;

    showDialog<void>(
      context: context,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setDialogState) {
            return AlertDialog(
              backgroundColor: p.canvas,
              title: Text(
                'Spotify Advanced Auth',
                style: TextStyle(color: p.ink, fontWeight: FontWeight.w800),
              ),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Option A: Paste `sp_dc` session cookie directly (no Client ID required).',
                      style: TextStyle(color: p.mutedInk, fontSize: 12),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: spDcCtrl,
                      decoration: const InputDecoration(
                        labelText: 'sp_dc cookie (optional)',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 14),
                    Divider(color: p.border),
                    const SizedBox(height: 8),
                    Text(
                      desktopLoopback
                          ? 'Option B: 1-Click Browser OAuth PKCE.\nRedirect URI: ${SpotifyLoopbackServer.desktopRedirectUri}'
                          : 'Option B: OAuth PKCE with your Spotify Developer Client ID.',
                      style: TextStyle(color: p.mutedInk, fontSize: 12),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: clientIdCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Spotify Client ID',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: codeCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Authorization Code (auto-filled on desktop)',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    if (oauthStatus != null) ...[
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          if (waitingBrowser) ...[
                            SizedBox(
                              width: 14,
                              height: 14,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: p.accent,
                              ),
                            ),
                            const SizedBox(width: 8),
                          ],
                          Expanded(
                            child: Text(
                              oauthStatus!,
                              style: TextStyle(color: p.accent, fontSize: 12),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(ctx).pop(),
                  child: const Text('Cancel'),
                ),
                TextButton(
                  onPressed: waitingBrowser
                      ? null
                      : () async {
                          final id = clientIdCtrl.text.trim();
                          if (id.isEmpty) {
                            setDialogState(() {
                              oauthStatus = 'Enter your Spotify Client ID first.';
                            });
                            return;
                          }
                          await library.saveSpotifyClientId(id);
                          final redirectUri = desktopLoopback
                              ? SpotifyLoopbackServer.desktopRedirectUri
                              : SpotifyImportService.defaultRedirectUri;
                          final req = spotify.createPkceAuthRequest(
                            clientId: id,
                            redirectUri: redirectUri,
                          );
                          activeVerifier = req.codeVerifier;

                          if (!desktopLoopback || loopbackServer == null) {
                            try {
                              await launchUrl(
                                req.authorizeUri,
                                mode: LaunchMode.externalApplication,
                              );
                            } catch (e) {
                              if (ctx.mounted) {
                                setDialogState(() {
                                  oauthStatus =
                                      'Could not open browser: ${YouTubeMusicService.formatUserFriendlyError(e)}';
                                });
                              }
                            }
                            return;
                          }

                          setDialogState(() {
                            waitingBrowser = true;
                            oauthStatus =
                                'Waiting for Spotify authorization in browser...';
                          });
                          try {
                            await loopbackServer.start();
                            await launchUrl(
                              req.authorizeUri,
                              mode: LaunchMode.externalApplication,
                            );
                            final code = await loopbackServer.waitForCode();
                            if (code == null || code.isEmpty) {
                              if (ctx.mounted) {
                                setDialogState(() {
                                  waitingBrowser = false;
                                  oauthStatus =
                                      'Timed out waiting for browser redirect.';
                                });
                              }
                              return;
                            }
                            codeCtrl.text = code;
                            if (ctx.mounted) {
                              setDialogState(() {
                                oauthStatus = 'Exchanging code & syncing playlists...';
                              });
                            }
                            final token = await spotify.exchangeCodeForToken(
                              clientId: id,
                              code: code,
                              codeVerifier: activeVerifier!,
                              redirectUri: redirectUri,
                            );
                            await library.importSpotifyAccountWithToken(token);
                            if (ctx.mounted) Navigator.of(ctx).pop();
                            if (context.mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(
                                  content: Text(
                                    'Spotify OAuth connected & playlists synced!',
                                  ),
                                ),
                              );
                            }
                          } catch (e) {
                            if (ctx.mounted) {
                              setDialogState(() {
                                waitingBrowser = false;
                                oauthStatus = e.toString();
                              });
                            }
                          }
                        },
                  child: const Text('Open OAuth'),
                ),
                FilledButton(
                  onPressed: waitingBrowser
                      ? null
                      : () async {
                          final spDc = spDcCtrl.text.trim();
                          if (spDc.isNotEmpty) {
                            Navigator.of(ctx).pop();
                            try {
                              final res = await library.connectSpotifyWithSpDc(spDc);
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
                            return;
                          }
                          final id = clientIdCtrl.text.trim();
                          final code = codeCtrl.text.trim();
                          if (id.isEmpty || code.isEmpty || activeVerifier == null) {
                            return;
                          }
                          final redirectUri = desktopLoopback
                              ? SpotifyLoopbackServer.desktopRedirectUri
                              : SpotifyImportService.defaultRedirectUri;
                          setDialogState(() {
                            waitingBrowser = true;
                            oauthStatus = 'Exchanging code & syncing playlists...';
                          });
                          try {
                            final token = await spotify.exchangeCodeForToken(
                              clientId: id,
                              code: code,
                              codeVerifier: activeVerifier!,
                              redirectUri: redirectUri,
                            );
                            await library.importSpotifyAccountWithToken(token);
                            if (ctx.mounted) Navigator.of(ctx).pop();
                          } catch (e) {
                            if (ctx.mounted) {
                              setDialogState(() {
                                waitingBrowser = false;
                                oauthStatus =
                                    YouTubeMusicService.formatUserFriendlyError(e);
                              });
                            }
                          }
                        },
                  child: const Text('Connect & Sync'),
                ),
              ],
            );
          },
        );
      },
    ).whenComplete(() {
      loopbackServer?.dispose();
      spDcCtrl.dispose();
      clientIdCtrl.dispose();
      codeCtrl.dispose();
    });
  }

  void _openCloudSyncDialog(BuildContext context) {
    final p = context.palette;
    final urlCtrl = TextEditingController(text: library.supabaseUrl);
    final keyCtrl = TextEditingController(text: library.supabaseAnonKey);
    final emailCtrl = TextEditingController(text: library.syncState.accountEmail ?? '');
    final passCtrl = TextEditingController();
    var busy = false;
    String? inlineError;

    showDialog<void>(
      context: context,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setDialogState) {
            return AlertDialog(
              backgroundColor: p.canvas,
              title: Text(
                'offBeat Cloud Sync (Supabase Free)',
                style: TextStyle(color: p.ink, fontWeight: FontWeight.w800),
              ),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    TextField(
                      controller: urlCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Supabase Project URL',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: keyCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Supabase Publishable / Anon Key',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: emailCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Account Email',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: passCtrl,
                      obscureText: true,
                      decoration: const InputDecoration(
                        labelText: 'Password',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    if (inlineError != null) ...[
                      const SizedBox(height: 10),
                      Text(
                        inlineError!,
                        style: TextStyle(
                          color: Theme.of(ctx).colorScheme.error,
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: busy ? null : () => Navigator.of(ctx).pop(),
                  child: const Text('Cancel'),
                ),
                if (library.syncState.isConnected)
                  TextButton(
                    onPressed: busy
                        ? null
                        : () async {
                            setDialogState(() {
                              busy = true;
                              inlineError = null;
                            });
                            try {
                              await library.syncWithCloud(
                                currentTrack: player.currentTrack,
                                currentPositionSeconds: player.position.inSeconds,
                                localPlaybackAt: player.lastLocalPlaybackAt,
                              );
                              if (ctx.mounted) Navigator.of(ctx).pop();
                            } catch (e) {
                              if (ctx.mounted) {
                                setDialogState(() {
                                  busy = false;
                                  inlineError =
                                      YouTubeMusicService.formatUserFriendlyError(e);
                                });
                              }
                            }
                          },
                    child: const Text('Sync Now'),
                  ),
                FilledButton(
                  onPressed: busy
                      ? null
                      : () async {
                          setDialogState(() {
                            busy = true;
                            inlineError = null;
                          });
                          try {
                            await library.configureCloudSync(
                              supabaseUrl: urlCtrl.text,
                              anonKey: keyCtrl.text,
                            );
                            if (emailCtrl.text.trim().isNotEmpty &&
                                passCtrl.text.isNotEmpty) {
                              await library.signInCloud(
                                email: emailCtrl.text.trim(),
                                password: passCtrl.text,
                              );
                            }
                            await library.syncWithCloud(
                              currentTrack: player.currentTrack,
                              currentPositionSeconds: player.position.inSeconds,
                              localPlaybackAt: player.lastLocalPlaybackAt,
                            );
                            if (ctx.mounted) Navigator.of(ctx).pop();
                          } catch (e) {
                            if (ctx.mounted) {
                              setDialogState(() {
                                busy = false;
                                inlineError =
                                    YouTubeMusicService.formatUserFriendlyError(e);
                              });
                            }
                          }
                        },
                  child: busy
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Text('Connect & Sync'),
                ),
              ],
            );
          },
        );
      },
    ).whenComplete(() {
      urlCtrl.dispose();
      keyCtrl.dispose();
      emailCtrl.dispose();
      passCtrl.dispose();
    });
  }
}

class _DownloadedTracksPreviewList extends StatefulWidget {
  const _DownloadedTracksPreviewList({
    required this.library,
    required this.player,
  });

  final LibraryViewModel library;
  final AudioPlayerViewModel player;

  @override
  State<_DownloadedTracksPreviewList> createState() =>
      _DownloadedTracksPreviewListState();
}

class _DownloadedTracksPreviewListState
    extends State<_DownloadedTracksPreviewList> {
  static const int _initialLimit = 10;
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final tracks = widget.library.downloadedTracks;
    final visibleCount = _expanded || tracks.length <= _initialLimit
        ? tracks.length
        : _initialLimit;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < visibleCount; i++)
          ListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            title: Text(
              tracks[i].title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: p.ink,
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
              ),
            ),
            subtitle: Text(
              '${tracks[i].artist} • ${tracks[i].codecLabel} ${tracks[i].bitrateKbps}k',
              style: TextStyle(color: p.mutedInk, fontSize: 11),
            ),
            trailing: IconButton(
              tooltip: 'Delete offline download',
              icon: Icon(
                Icons.delete_outline_rounded,
                size: 18,
                color: p.mutedInk,
              ),
              onPressed: () => widget.library.deleteDownloadedTrack(tracks[i]),
            ),
            onTap: () => widget.player.playTrack(
              tracks[i],
              queueContext: tracks,
            ),
          ),
        if (tracks.length > _initialLimit)
          Align(
            alignment: Alignment.center,
            child: TextButton(
              onPressed: () => setState(() => _expanded = !_expanded),
              child: Text(
                _expanded
                    ? 'Show Less'
                    : 'Show All ${tracks.length} Offline Songs',
              ),
            ),
          ),
      ],
    );
  }
}

class _SettingsSectionHeading extends StatelessWidget {
  const _SettingsSectionHeading({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Padding(
      padding: const EdgeInsets.only(left: OffbeatDesign.space4),
      child: Text(
        label,
        style: TextStyle(
          color: p.mutedInk,
          fontSize: 11,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.9,
        ),
      ),
    );
  }
}

class _SettingsCard extends StatelessWidget {
  const _SettingsCard({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Material(
      color: p.card,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(OffbeatDesign.radiusContainer),
        side: BorderSide(color: p.border.withValues(alpha: 0.45)),
      ),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.all(OffbeatDesign.space16),
        child: child,
      ),
    );
  }
}
