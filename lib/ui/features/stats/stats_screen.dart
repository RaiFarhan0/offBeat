import 'package:flutter/material.dart';

import '../../../data/services/spotify_import_service.dart';
import '../../../domain/models/track.dart';
import '../../core/motion_widgets.dart';
import '../../core/offbeat_theme.dart';
import '../../view_models/library_viewmodel.dart';

/// "Offbeat Wrapped" Listening Stats screen showing local history & Spotify Top Tracks/Artists.
class StatsScreen extends StatefulWidget {
  const StatsScreen({
    super.key,
    required this.library,
    this.isDesktopShell = false,
  });

  final LibraryViewModel library;
  final bool isDesktopShell;

  @override
  State<StatsScreen> createState() => _StatsScreenState();
}

class _StatsScreenState extends State<StatsScreen> {
  bool _showSpotifyTop = false;

  String _formatTotalTime(int seconds) {
    final mins = seconds ~/ 60;
    final hrs = mins ~/ 60;
    final remMins = mins % 60;
    if (hrs > 0) return '${hrs}h ${remMins}m';
    return '${mins}m';
  }

  String _peakTimeLabel(Map<int, int> buckets) {
    if (buckets.isEmpty) return 'No data yet';
    var bestHour = 0;
    var bestVal = -1;
    buckets.forEach((h, v) {
      if (v > bestVal) {
        bestVal = v;
        bestHour = h;
      }
    });
    if (bestHour >= 5 && bestHour < 12) return 'Morning Listener';
    if (bestHour >= 12 && bestHour < 17) return 'Afternoon Listener';
    if (bestHour >= 17 && bestHour < 22) return 'Evening Listener';
    return 'Late Night Owl';
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final library = widget.library;
    final isDesktopShell = widget.isDesktopShell;

    return Scaffold(
      backgroundColor: p.canvas,
      body: SafeArea(
        child: AnimatedBuilder(
          animation: library,
          builder: (context, _) {
            final topArtists = library.topStatArtists;
            final topTracks = library.topStatTracks;
            final buckets = library.listeningHourBuckets;
            final peakLabel = _peakTimeLabel(buckets);
            final maxArtistCount =
                topArtists.isNotEmpty ? topArtists.first.count : 1;

            return CustomScrollView(
              physics: OffbeatMotion.scrollPhysics(context, isDesktop: isDesktopShell),
              slivers: [
                SliverPadding(
                  padding: EdgeInsets.fromLTRB(
                    isDesktopShell ? 28 : 16,
                    isDesktopShell ? 24 : 10,
                    isDesktopShell ? 28 : 16,
                    8,
                  ),
                  sliver: SliverToBoxAdapter(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            if (!isDesktopShell) ...[
                              IconButton.filledTonal(
                                tooltip: 'Back',
                                onPressed: () => Navigator.of(context).pop(),
                                style: IconButton.styleFrom(
                                  backgroundColor: p.secondary,
                                  foregroundColor: p.ink,
                                  minimumSize: const Size(48, 48),
                                ),
                                icon: const Icon(Icons.chevron_left_rounded),
                              ),
                              const SizedBox(width: 12),
                            ],
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'offBeat WRAPPED',
                                  style: TextStyle(
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w700,
                                    letterSpacing: 1.0,
                                    color: p.mutedInk,
                                  ),
                                ),
                                Text(
                                  'Listening Stats',
                                  style: TextStyle(
                                    fontSize: 20,
                                    fontWeight: FontWeight.w800,
                                    letterSpacing: -0.4,
                                    color: p.ink,
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            _StatsPillButton(
                              label: 'offBeat History',
                              selected: !_showSpotifyTop,
                              onTap: () => setState(() => _showSpotifyTop = false),
                            ),
                            const SizedBox(width: 8),
                            _StatsPillButton(
                              label: 'Spotify Top',
                              selected: _showSpotifyTop,
                              onTap: () {
                                setState(() => _showSpotifyTop = true);
                                if (library.isSpotifyConnected) {
                                  library.loadSpotifyTopStats();
                                }
                              },
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
                if (_showSpotifyTop)
                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
                    sliver: SliverToBoxAdapter(
                      child: _buildSpotifyTopBody(p, library),
                    ),
                  )
                else
                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(20, 10, 20, 16),
                  sliver: SliverToBoxAdapter(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: _StatTile(
                                label: 'TIME LISTENED',
                                value: _formatTotalTime(library.totalListeningSeconds),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: _StatTile(
                                label: 'TOTAL PLAYS',
                                value: '${library.totalPlaysCount}',
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            Expanded(
                              child: _StatTile(
                                label: 'LISTENING VIBE',
                                value: peakLabel,
                                smallValue: true,
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: _StatTile(
                                label: 'OFFLINE SAVED',
                                value: '${library.downloadedTracks.length} songs',
                                smallValue: true,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 18),
                        Text(
                          'ACTIVITY BY HOUR',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.9,
                            color: p.mutedInk,
                          ),
                        ),
                        const SizedBox(height: 10),
                        Container(
                          padding: const EdgeInsets.all(16),
                          decoration: BoxDecoration(
                            color: p.card,
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(color: p.border),
                          ),
                          child: _HourlyBarChart(buckets: buckets),
                        ),
                        const SizedBox(height: 20),
                        Text(
                          'TOP ARTISTS',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.9,
                            color: p.mutedInk,
                          ),
                        ),
                        const SizedBox(height: 10),
                        if (topArtists.isEmpty)
                          _EmptyStatsCard(
                            text: 'Play a few tracks to build your artist ranking.',
                          )
                        else
                          Container(
                            padding: const EdgeInsets.all(16),
                            decoration: BoxDecoration(
                              color: p.card,
                              borderRadius: BorderRadius.circular(20),
                              border: Border.all(color: p.border),
                            ),
                            child: Column(
                              children: topArtists.map((entry) {
                                final safeMax =
                                    maxArtistCount > 0 ? maxArtistCount : 1;
                                final ratio =
                                    (entry.count / safeMax).clamp(0.08, 1.0);
                                return Padding(
                                  padding: const EdgeInsets.only(bottom: 10),
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        mainAxisAlignment:
                                            MainAxisAlignment.spaceBetween,
                                        children: [
                                          Expanded(
                                            child: Text(
                                              entry.artist,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                color: p.ink,
                                                fontSize: 13,
                                                fontWeight: FontWeight.w600,
                                              ),
                                            ),
                                          ),
                                          Text(
                                            '${entry.count} plays',
                                            style: TextStyle(
                                              color: p.mutedInk,
                                              fontSize: 11.5,
                                            ),
                                          ),
                                        ],
                                      ),
                                      const SizedBox(height: 5),
                                      ClipRRect(
                                        borderRadius: BorderRadius.circular(OffbeatDesign.radiusPill),
                                        child: TweenAnimationBuilder<double>(
                                          tween: Tween<double>(begin: 0, end: ratio),
                                          duration: (MediaQuery.maybeDisableAnimationsOf(context) ?? false)
                                              ? Duration.zero
                                              : OffbeatMotion.transition,
                                          curve: OffbeatMotion.curve,
                                          builder: (context, animatedRatio, _) {
                                            return LinearProgressIndicator(
                                              value: animatedRatio,
                                              minHeight: 6,
                                              backgroundColor: p.secondary,
                                              valueColor:
                                                  AlwaysStoppedAnimation(p.accent),
                                              stopIndicatorColor: Colors.transparent,
                                              stopIndicatorRadius: 0,
                                            );
                                          },
                                        ),
                                      ),
                                    ],
                                  ),
                                );
                              }).toList(),
                            ),
                          ),
                        const SizedBox(height: 20),
                        Text(
                          'TOP TRACKS',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.9,
                            color: p.mutedInk,
                          ),
                        ),
                        const SizedBox(height: 10),
                        if (topTracks.isEmpty)
                          _EmptyStatsCard(
                            text: 'Your most-played tracks will show up here.',
                          )
                        else
                          ...topTracks.asMap().entries.map((e) {
                            final idx = e.key + 1;
                            final item = e.value;
                            return Container(
                              margin: const EdgeInsets.only(bottom: 8),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 12,
                              ),
                              decoration: BoxDecoration(
                                color: p.card,
                                borderRadius: BorderRadius.circular(18),
                                border: Border.all(color: p.border),
                              ),
                              child: Row(
                                children: [
                                  SizedBox(
                                    width: 24,
                                    child: Text(
                                      '#$idx',
                                      style: TextStyle(
                                        color: p.accent,
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w800,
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
                                          Track.cleanTitleForDisplay(
                                            item.title,
                                            item.artist,
                                          ),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            color: p.ink,
                                            fontSize: 13.5,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                        Text(
                                          item.artist,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            color: p.mutedInk,
                                            fontSize: 11.5,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  Text(
                                    '${item.count}×',
                                    style: TextStyle(
                                      color: p.mutedInk,
                                      fontSize: 12,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ],
                              ),
                            );
                          }),
                      ],
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _buildSpotifyTopBody(OffbeatPalette p, LibraryViewModel library) {
    if (!library.isSpotifyConnected) {
      return const _EmptyStatsCard(
        text: 'Connect your Spotify account in Library or Settings to load Spotify Top Tracks & Artists.',
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: SpotifyTimeRange.values.map((range) {
            return _StatsPillButton(
              label: range.label,
              selected: library.spotifyTopRange == range,
              onTap: () => library.loadSpotifyTopStats(
                range: range,
                forceRefresh: true,
              ),
            );
          }).toList(),
        ),
        const SizedBox(height: 14),
        if (library.offlineMode)
          const _EmptyStatsCard(
            text: 'Offline Mode is on — go online to load Spotify Top stats.',
          )
        else if (library.loadingSpotifyTop)
          const OffbeatSkeletonList(itemCount: 5)
        else if (library.spotifyTopError != null)
          Column(
            children: [
              _EmptyStatsCard(text: library.spotifyTopError!),
              const SizedBox(height: 8),
              FilledButton.tonalIcon(
                onPressed: () => library.loadSpotifyTopStats(
                  range: library.spotifyTopRange,
                  forceRefresh: true,
                ),
                icon: const Icon(Icons.refresh_rounded, size: 18),
                label: const Text('Retry'),
              ),
            ],
          )
        else ...[
          Text(
            'SPOTIFY TOP ARTISTS',
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.9,
              color: p.mutedInk,
            ),
          ),
          const SizedBox(height: 10),
          if (library.spotifyTopArtists.isEmpty)
            const _EmptyStatsCard(text: 'No top Spotify artists returned for this period.')
          else
            SizedBox(
              height: 118,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: library.spotifyTopArtists.length,
                separatorBuilder: (_, _) => const SizedBox(width: 12),
                itemBuilder: (_, idx) {
                  final artist = library.spotifyTopArtists[idx];
                  return SizedBox(
                    width: 82,
                    child: Column(
                      children: [
                        Container(
                          width: 72,
                          height: 72,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: p.card,
                            border: Border.all(color: p.border),
                          ),
                          child: ClipOval(
                            child: artist.imageUrl != null &&
                                    artist.imageUrl!.isNotEmpty
                                ? Image.network(
                                    artist.imageUrl!,
                                    fit: BoxFit.cover,
                                    cacheWidth: 144,
                                    cacheHeight: 144,
                                    errorBuilder: (_, _, _) => Icon(
                                      Icons.person_rounded,
                                      color: p.mutedInk,
                                    ),
                                  )
                                : Icon(Icons.person_rounded, color: p.mutedInk),
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          '${idx + 1}. ${artist.title}',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: p.ink,
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
          const SizedBox(height: 18),
          Text(
            'SPOTIFY TOP TRACKS',
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.9,
              color: p.mutedInk,
            ),
          ),
          const SizedBox(height: 10),
          if (library.spotifyTopTracks.isEmpty)
            const _EmptyStatsCard(text: 'No top Spotify tracks returned for this period.')
          else
            ...library.spotifyTopTracks.asMap().entries.map((e) {
              final idx = e.key + 1;
              final track = e.value;
              return Container(
                margin: const EdgeInsets.only(bottom: 8),
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                decoration: BoxDecoration(
                  color: p.card,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: p.border),
                ),
                child: Row(
                  children: [
                    SizedBox(
                      width: 26,
                      child: Text(
                        '#$idx',
                        style: TextStyle(
                          color: p.accent,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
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
                              color: p.ink,
                              fontSize: 13.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          Text(
                            track.artist,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(color: p.mutedInk, fontSize: 11.5),
                          ),
                        ],
                      ),
                    ),
                    Text(
                      track.formattedDuration,
                      style: TextStyle(
                        color: p.mutedInk,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              );
            }),
        ],
      ],
    );
  }
}

class _StatsPillButton extends StatelessWidget {
  const _StatsPillButton({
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
      onSelected: (_) => onTap(),
    );
  }
}

class _StatTile extends StatelessWidget {
  const _StatTile({
    required this.label,
    required this.value,
    this.smallValue = false,
  });

  final String label;
  final String value;
  final bool smallValue;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: p.card,
        borderRadius: BorderRadius.circular(24),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: TextStyle(
              color: p.mutedInk,
              fontSize: 10.5,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.8,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: p.ink,
              fontSize: smallValue ? 15.5 : 22,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.4,
            ),
          ),
        ],
      ),
    );
  }
}

class _HourlyBarChart extends StatelessWidget {
  const _HourlyBarChart({required this.buckets});

  final Map<int, int> buckets;

  String _formatHour(int hour) {
    final suffix = hour < 12 ? 'AM' : 'PM';
    final h12 = hour % 12 == 0 ? 12 : hour % 12;
    return '$h12 $suffix';
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    var maxVal = 1;
    for (final v in buckets.values) {
      if (v > maxVal) maxVal = v;
    }

    final reduce = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    return RepaintBoundary(
      child: TweenAnimationBuilder<double>(
        tween: Tween<double>(begin: reduce ? 1.0 : 0.0, end: 1.0),
        duration: reduce ? Duration.zero : OffbeatMotion.transition,
        curve: OffbeatMotion.curve,
        builder: (context, anim, _) {
          return Column(
            children: [
              SizedBox(
                height: 88,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: List.generate(24, (hour) {
                    final count = buckets[hour] ?? 0;
                    final hFrac = ((count / maxVal).clamp(0.06, 1.0)) * anim;
                    final label =
                        '${_formatHour(hour)}: $count ${count == 1 ? 'play' : 'plays'}';
                    return Expanded(
                      child: Tooltip(
                        message: label,
                        triggerMode: TooltipTriggerMode.tap,
                        preferBelow: false,
                        child: MouseRegion(
                          cursor: SystemMouseCursors.click,
                          child: SizedBox(
                            height: double.infinity,
                            child: Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 1.5),
                              child: FractionallySizedBox(
                                heightFactor: count == 0
                                    ? 0.06
                                    : hFrac.clamp(0.04, 1.0),
                                alignment: Alignment.bottomCenter,
                                child: Container(
                                  decoration: BoxDecoration(
                                    color: count > 0 ? p.accent : p.secondary,
                                    borderRadius: BorderRadius.circular(4),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    );
                  }),
                ),
              ),
        const SizedBox(height: 6),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text('12 AM', style: TextStyle(color: p.mutedInk, fontSize: 10)),
            Text('6 AM', style: TextStyle(color: p.mutedInk, fontSize: 10)),
            Text('12 PM', style: TextStyle(color: p.mutedInk, fontSize: 10)),
            Text('6 PM', style: TextStyle(color: p.mutedInk, fontSize: 10)),
            Text('11 PM', style: TextStyle(color: p.mutedInk, fontSize: 10)),
          ],
        ),
      ],
    );
        },
      ),
    );
  }
}

class _EmptyStatsCard extends StatelessWidget {
  const _EmptyStatsCard({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: p.card,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: p.border),
      ),
      child: Text(
        text,
        style: TextStyle(color: p.mutedInk, fontSize: 12.5),
      ),
    );
  }
}
