import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../data/services/music_metadata_service.dart';
import '../../../data/services/spotify_import_service.dart';
import '../../../data/services/youtube_music_service.dart';
import '../../core/motion_widgets.dart';
import '../../core/offbeat_theme.dart';
import '../../view_models/audio_player_viewmodel.dart';
import '../../view_models/library_viewmodel.dart';
import '../home/home_screen.dart';
import '../library/playlists_library_screen.dart';
import '../player/now_playing_screen.dart';
import '../search/search_screen.dart';
import '../settings/settings_screen.dart';
import '../stats/stats_screen.dart';

/// Adaptive shell rendering a 3-zone Desktop layout on wide screens and 4-tab bottom nav + mini-player on mobile.
class AppShell extends StatefulWidget {
  const AppShell({
    super.key,
    required this.library,
    required this.player,
    required this.youtube,
    required this.spotify,
    this.metadata,
    this.initialTabIndex = 0,
  });

  final LibraryViewModel library;
  final AudioPlayerViewModel player;
  final YouTubeMusicService youtube;
  final SpotifyImportService spotify;
  final MusicMetadataService? metadata;
  final int initialTabIndex;

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell>
    with SingleTickerProviderStateMixin {
  late int _tabIndex = widget.initialTabIndex;
  String? _selectedPlaylistId;
  late final AnimationController _playerSheetCtrl;
  bool _sheetOpenTarget = false;
  MusicMetadataService? _ownedMetadata;

  MusicMetadataService get _metadata =>
      widget.metadata ?? (_ownedMetadata ??= MusicMetadataService());

  @override
  void initState() {
    super.initState();
    _playerSheetCtrl = AnimationController.unbounded(vsync: this, value: 0.0);
    HardwareKeyboard.instance.addHandler(_handleGlobalKeyEvent);
  }

  @override
  void didUpdateWidget(covariant AppShell oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialTabIndex != widget.initialTabIndex) {
      _tabIndex = widget.initialTabIndex;
    }
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_handleGlobalKeyEvent);
    _playerSheetCtrl.dispose();
    _ownedMetadata?.dispose();
    super.dispose();
  }

  void _animatePlayerSheet({required bool open, double velocity = 0.0}) {
    if (_sheetOpenTarget != open && mounted) {
      setState(() => _sheetOpenTarget = open);
    } else {
      _sheetOpenTarget = open;
    }
    OffbeatMotion.animateSpring(
      _playerSheetCtrl,
      target: open ? 1.0 : 0.0,
      velocity: velocity,
      spring: OffbeatMotion.sheetSpring,
      reduceMotion: OffbeatMotion.reduceMotion(context),
    );
  }

  void _openMobileNowPlaying() {
    _animatePlayerSheet(open: true, velocity: _playerSheetCtrl.velocity);
  }

  void _closeMobileNowPlaying() {
    _animatePlayerSheet(open: false, velocity: _playerSheetCtrl.velocity);
  }

  void _openPlaylistInLibrary(String playlistId) {
    setState(() {
      _selectedPlaylistId = playlistId;
      _tabIndex = 2;
    });
  }

  bool _isTextInputFocused() {
    final focus = FocusManager.instance.primaryFocus;
    final ctx = focus?.context;
    if (ctx == null) return false;
    if (ctx.widget is EditableText) return true;
    return ctx.findAncestorWidgetOfExactType<EditableText>() != null ||
        ctx.findAncestorStateOfType<EditableTextState>() != null;
  }

  bool _handleGlobalKeyEvent(KeyEvent event) {
    if (!mounted || event is! KeyDownEvent) return false;
    final route = ModalRoute.of(context);
    if (route != null && !route.isCurrent) return false;

    final kb = HardwareKeyboard.instance;
    final key = event.logicalKey;

    if (key == LogicalKeyboardKey.keyK &&
        kb.isControlPressed &&
        !kb.isAltPressed &&
        !kb.isShiftPressed) {
      setState(() => _tabIndex = 1);
      return true;
    }

    if (kb.isAltPressed && !kb.isControlPressed && !kb.isMetaPressed) {
      if (key == LogicalKeyboardKey.arrowRight) {
        widget.player.skipNext();
        return true;
      }
      if (key == LogicalKeyboardKey.arrowLeft) {
        widget.player.skipPrevious();
        return true;
      }
      if (key == LogicalKeyboardKey.arrowUp) {
        widget.player.setVolume(widget.player.volume + 0.1);
        return true;
      }
      if (key == LogicalKeyboardKey.arrowDown) {
        widget.player.setVolume(widget.player.volume - 0.1);
        return true;
      }
    }

    if (kb.isControlPressed || kb.isAltPressed || kb.isMetaPressed) {
      return false;
    }

    // Never hijack Space/M/L while user is typing in Search, filter bars, or dialogs.
    if (_isTextInputFocused()) {
      return false;
    }

    if (key == LogicalKeyboardKey.space) {
      widget.player.togglePlayPause();
      return true;
    }
    if (key == LogicalKeyboardKey.keyM) {
      widget.player.toggleMute();
      return true;
    }
    if (key == LogicalKeyboardKey.keyL) {
      final current = widget.player.currentTrack;
      if (current != null) widget.library.toggleLike(current);
      return true;
    }

    return false;
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final isDesktop = constraints.maxWidth >= 900;
        if (!isDesktop && _tabIndex >= 4) {
          _tabIndex = 0;
        }
        if (isDesktop) {
          return _buildDesktopShell(context);
        }
        return _buildMobileShell(context);
      },
    );
  }

  Widget _buildDesktopShell(BuildContext context) {
    final p = context.palette;
    final cs = Theme.of(context).colorScheme;
    final nonEmptyPlaylists =
        widget.library.playlists.where((pl) => pl.tracks.isNotEmpty).toList();
    final emptyPlaylists =
        widget.library.playlists.where((pl) => pl.tracks.isEmpty).toList();
    final orderedPlaylists = [...nonEmptyPlaylists, ...emptyPlaylists];

    return Scaffold(
      backgroundColor: cs.surface,
      body: Row(
        children: [
          // Left Material 3 Navigation Drawer Sidebar
          Container(
            width: 248,
            decoration: BoxDecoration(
              color: cs.surfaceContainer,
              border: Border(right: BorderSide(color: p.border.withValues(alpha: 0.6))),
            ),
            padding: const EdgeInsets.fromLTRB(16, 24, 16, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: Row(
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(10),
                        child: Image.asset(
                          'assets/brand/offbeat_logo.png',
                          width: 34,
                          height: 34,
                          fit: BoxFit.cover,
                          filterQuality: FilterQuality.high,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'offBeat',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: cs.onSurface,
                            fontSize: 22,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -0.7,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 24),

                _SidebarNavTile(
                  label: 'Home',
                  icon: Icons.home_outlined,
                  selectedIcon: Icons.home_rounded,
                  selected: _tabIndex == 0,
                  onTap: () => setState(() => _tabIndex = 0),
                ),
                _SidebarNavTile(
                  label: 'Search',
                  trailing: 'Ctrl+K',
                  icon: Icons.search_rounded,
                  selectedIcon: Icons.search_rounded,
                  selected: _tabIndex == 1,
                  onTap: () => setState(() => _tabIndex = 1),
                ),
                _SidebarNavTile(
                  label: 'Library',
                  trailing: '${widget.library.playlists.length}',
                  icon: Icons.library_music_outlined,
                  selectedIcon: Icons.library_music_rounded,
                  selected: _tabIndex == 2 && _selectedPlaylistId == null,
                  onTap: () => setState(() {
                    _tabIndex = 2;
                    _selectedPlaylistId = null;
                  }),
                ),
                _SidebarNavTile(
                  label: 'Settings',
                  icon: Icons.tune_outlined,
                  selectedIcon: Icons.tune_rounded,
                  selected: _tabIndex == 3,
                  onTap: () => setState(() => _tabIndex = 3),
                ),
                _SidebarNavTile(
                  label: 'Wrapped Stats',
                  icon: Icons.bar_chart_outlined,
                  selectedIcon: Icons.bar_chart_rounded,
                  selected: _tabIndex == 4,
                  onTap: () => setState(() => _tabIndex = 4),
                ),

                const SizedBox(height: 16),
                Divider(height: 1, color: p.border.withValues(alpha: 0.5)),
                const SizedBox(height: 14),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: Text(
                    'PLAYLISTS',
                    style: TextStyle(
                      color: cs.onSurfaceVariant,
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.9,
                    ),
                  ),
                ),
                const SizedBox(height: 8),

                Expanded(
                  child: ListView(
                    children: orderedPlaylists.map((pl) {
                      final active = _tabIndex == 2 && _selectedPlaylistId == pl.id;
                      final isEmpty = pl.tracks.isEmpty;
                      final tile = _SidebarNavTile(
                        label: pl.name,
                        trailing: '${pl.tracks.length}',
                        selected: active,
                        compact: true,
                        onTap: () => _openPlaylistInLibrary(pl.id),
                      );
                      return isEmpty
                          ? Opacity(opacity: active ? 0.72 : 0.45, child: tile)
                          : tile;
                    }).toList(),
                  ),
                ),

                const SizedBox(height: 8),
                // Sync Status M3 Tonal Card at bottom of sidebar -> opens Settings
                Material(
                  color: cs.surfaceContainerHigh,
                  borderRadius: BorderRadius.circular(16),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: () => setState(() => _tabIndex = 3),
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Row(
                        children: [
                          Container(
                            width: 34,
                            height: 34,
                            decoration: BoxDecoration(
                              color: widget.library.syncState.isConnected
                                  ? cs.primaryContainer
                                  : cs.secondaryContainer,
                              borderRadius: BorderRadius.circular(12),
                            ),
                            alignment: Alignment.center,
                            child: Icon(
                              widget.library.syncState.isConnected
                                  ? Icons.cloud_done_rounded
                                  : Icons.devices_rounded,
                              size: 17,
                              color: widget.library.syncState.isConnected
                                  ? cs.onPrimaryContainer
                                  : cs.onSecondaryContainer,
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  widget.library.syncState.isConnected
                                      ? 'Mobile Synced'
                                      : 'Local Crate Ready',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: cs.onSurface,
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  '${widget.library.downloadedTracks.length} offline • ${widget.library.formattedStorageUsed}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: cs.onSurfaceVariant,
                                    fontSize: 11,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),

          // Center Workspace
          Expanded(
            child: _AnimatedTabTransition(
              index: _tabIndex,
              child: IndexedStack(
                index: _tabIndex,
                children: [
                HomeScreen(
                  library: widget.library,
                  player: widget.player,
                  youtube: widget.youtube,
                  metadata: _metadata,
                  onOpenNowPlaying: () {},
                  onOpenLibraryPlaylist: (pl) => _openPlaylistInLibrary(pl.id),
                  isDesktopShell: true,
                ),
                SearchScreen(
                  library: widget.library,
                  player: widget.player,
                  youtube: widget.youtube,
                  metadata: _metadata,
                  onOpenNowPlaying: () {},
                  isDesktopShell: true,
                ),
                PlaylistsLibraryScreen(
                  library: widget.library,
                  player: widget.player,
                  youtube: widget.youtube,
                  metadata: _metadata,
                  onOpenNowPlaying: () {},
                  isDesktopShell: true,
                  selectedPlaylistId: _selectedPlaylistId,
                  onSelectPlaylist: (id) => setState(() => _selectedPlaylistId = id),
                ),
                SettingsScreen(
                  library: widget.library,
                  player: widget.player,
                  spotify: widget.spotify,
                  isDesktopShell: true,
                ),
                StatsScreen(
                  library: widget.library,
                  isDesktopShell: true,
                ),
              ],
            ),
            ),
          ),

          // Right Persistent M3 Tonal Now-Playing Surface
          Container(
            width: 344,
            decoration: BoxDecoration(
              color: cs.surfaceContainerLow,
              border: Border(left: BorderSide(color: p.border.withValues(alpha: 0.6))),
            ),
            child: SafeArea(
              child: NowPlayingPanel(
                player: widget.player,
                library: widget.library,
                metadata: _metadata,
                isDesktopPane: true,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMobileShell(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final p = context.palette;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final canExitApp = !_sheetOpenTarget &&
        !(_tabIndex == 2 && _selectedPlaylistId != null) &&
        _tabIndex == 0;
    final mq = MediaQuery.of(context);
    final topInset = mq.padding.top;
    final bottomInset = mq.padding.bottom > mq.viewPadding.bottom
        ? mq.padding.bottom
        : mq.viewPadding.bottom;
    const navBarHeight = 80.0;
    const miniHeight = 68.0;
    const miniMarginH = 16.0;
    const miniBottomGap = 8.0;

    return PopScope(
      canPop: canExitApp,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        if (_playerSheetCtrl.value > 0.05 || _sheetOpenTarget) {
          _closeMobileNowPlaying();
        } else if (_tabIndex == 2 && _selectedPlaylistId != null) {
          setState(() => _selectedPlaylistId = null);
        } else if (_tabIndex != 0) {
          setState(() => _tabIndex = 0);
        }
      },
      child: LayoutBuilder(
        builder: (context, constraints) {
          final mobileTabIndex = _tabIndex.clamp(0, 3);
          final screenW = constraints.maxWidth;
          final screenH = constraints.maxHeight;
          final miniBottomFromScreen = navBarHeight + bottomInset + miniBottomGap;
          final miniTop = (screenH - miniBottomFromScreen - miniHeight)
              .clamp(0.0, screenH);
          final travelDistance = miniTop.clamp(180.0, 2000.0);
          final safeFullH = (screenH - topInset - bottomInset).clamp(320.0, 2000.0);
          final fullHPad = (screenW * 0.075).clamp(20.0, 36.0);
          final fullContentW = (screenW - fullHPad * 2).clamp(120.0, 420.0);
          final artMin = fullContentW < 160.0 ? fullContentW : 160.0;
          final fullArtSize = safeFullH < 740
              ? (safeFullH * 0.30).clamp(artMin, fullContentW)
              : fullContentW;
          final miniArtSize = 40.0;
          final miniArtX = miniMarginH + 10.0;
          final miniArtY = miniTop + (miniHeight - miniArtSize) / 2;
          final fullArtX = (screenW - fullArtSize) / 2;
          final fullArtY = topInset + 80.0;

          void handleDragUpdate(DragUpdateDetails details) {
            _playerSheetCtrl.stop();
            final next =
                (_playerSheetCtrl.value - details.delta.dy / travelDistance)
                    .clamp(-0.04, 1.03);
            _playerSheetCtrl.value = next;
          }

          void handleDragEnd(DragEndDetails details) {
            final vy = details.primaryVelocity ?? 0.0;
            final normV = -vy / travelDistance;
            final open = normV > 1.1
                ? true
                : (normV < -1.1 ? false : _playerSheetCtrl.value >= 0.45);
            _animatePlayerSheet(open: open, velocity: normV);
          }

          return Scaffold(
            backgroundColor: cs.surface,
            body: Stack(
              fit: StackFit.expand,
              children: [
                // Base tabbed content
                Positioned.fill(
                  bottom: navBarHeight + bottomInset,
                  child: SafeArea(
                    bottom: false,
                    child: _AnimatedTabTransition(
                      index: mobileTabIndex,
                      child: IndexedStack(
                        index: mobileTabIndex,
                        children: [
                          HomeScreen(
                            library: widget.library,
                            player: widget.player,
                            youtube: widget.youtube,
                            metadata: _metadata,
                            onOpenNowPlaying: _openMobileNowPlaying,
                            onOpenLibraryPlaylist: (pl) =>
                                _openPlaylistInLibrary(pl.id),
                          ),
                          SearchScreen(
                            library: widget.library,
                            player: widget.player,
                            youtube: widget.youtube,
                            metadata: _metadata,
                            onOpenNowPlaying: _openMobileNowPlaying,
                          ),
                          PlaylistsLibraryScreen(
                            library: widget.library,
                            player: widget.player,
                            youtube: widget.youtube,
                            metadata: _metadata,
                            onOpenNowPlaying: _openMobileNowPlaying,
                            selectedPlaylistId: _selectedPlaylistId,
                            onSelectPlaylist: (id) =>
                                setState(() => _selectedPlaylistId = id),
                          ),
                          SettingsScreen(
                            library: widget.library,
                            player: widget.player,
                            spotify: widget.spotify,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),

                // Bottom NavigationBar sliding smoothly down as the full player rises
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: AnimatedBuilder(
                    animation: _playerSheetCtrl,
                    builder: (context, child) {
                      final t = _playerSheetCtrl.value.clamp(0.0, 1.0);
                      return Transform.translate(
                        offset: Offset(0, t * (navBarHeight + bottomInset)),
                        child: child,
                      );
                    },
                    child: ColoredBox(
                      color: cs.surfaceContainer,
                      child: Padding(
                        padding: EdgeInsets.only(bottom: bottomInset),
                        child: MediaQuery.removePadding(
                          context: context,
                          removeBottom: true,
                          child: NavigationBar(
                            height: navBarHeight,
                            selectedIndex: mobileTabIndex,
                            onDestinationSelected: (idx) =>
                                setState(() => _tabIndex = idx),
                            destinations: const [
                              NavigationDestination(
                                icon: Icon(Icons.home_outlined),
                                selectedIcon: Icon(Icons.home_rounded),
                                label: 'Home',
                              ),
                              NavigationDestination(
                                icon: Icon(Icons.search_rounded),
                                selectedIcon: Icon(Icons.search_rounded),
                                label: 'Search',
                              ),
                              NavigationDestination(
                                icon: Icon(Icons.library_music_outlined),
                                selectedIcon: Icon(Icons.library_music_rounded),
                                label: 'Library',
                              ),
                              NavigationDestination(
                                icon: Icon(Icons.tune_outlined),
                                selectedIcon: Icon(Icons.tune_rounded),
                                label: 'Settings',
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),

                // Continuous Expanding Surface (mini-player <-> full player)
                Positioned.fill(
                  child: ListenableBuilder(
                    listenable: widget.player,
                    builder: (context, _) {
                    final activeTrack = widget.player.currentTrack;
                    if (activeTrack == null) return const SizedBox.shrink();
                    final activeGrad = widget.player.dynamicGradientColors;
                    return AnimatedBuilder(
                      animation: _playerSheetCtrl,
                      builder: (context, _) {
                        final raw = _playerSheetCtrl.value;
                        final t = raw.clamp(0.0, 1.0);
                        final showFull = raw > 0.005;
                        final showTravelArt = t > 0.01 && t <= 0.94;
                        final miniContentOpacity =
                            (1.0 - t * 3.4).clamp(0.0, 1.0);
                        final fullContentOpacity =
                            ((t - 0.16) / 0.48).clamp(0.0, 1.0);
                        final sideInset = miniMarginH * (1.0 - t);
                        final cornerR = 20.0 * (1.0 - t);
                        final clampedRaw = raw.clamp(-0.04, 1.03);
                        final surfaceY = (1.0 - clampedRaw) * travelDistance;
                        final surfaceHeight =
                            (miniHeight + (screenH - miniHeight) * t)
                                .clamp(miniHeight, screenH);

                        final miniRow = Material(
                          color: Colors.transparent,
                          child: InkWell(
                            borderRadius: BorderRadius.circular(20),
                            onTap: _openMobileNowPlaying,
                            child: SizedBox(
                              height: miniHeight,
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 8,
                                ),
                                child: Row(
                                  crossAxisAlignment: CrossAxisAlignment.center,
                                  children: [
                                    Opacity(
                                      opacity: showTravelArt ? 0.0 : 1.0,
                                      child: OffbeatArtwork(
                                        track: activeTrack,
                                        size: miniArtSize,
                                        borderRadius: 12,
                                      ),
                                    ),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        mainAxisAlignment:
                                            MainAxisAlignment.center,
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Text(
                                            activeTrack.displayTitle,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              color: cs.onSurface,
                                              fontSize: 13,
                                              height: 1.15,
                                              fontWeight: FontWeight.w700,
                                            ),
                                          ),
                                          const SizedBox(height: 1),
                                          Text(
                                            activeTrack.artist,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              color: cs.onSurfaceVariant,
                                              fontSize: 11,
                                              height: 1.15,
                                            ),
                                          ),
                                          const SizedBox(height: 5),
                                          RepaintBoundary(
                                            child: ClipRRect(
                                              borderRadius:
                                                  BorderRadius.circular(99),
                                              child: ValueListenableBuilder<
                                                  Duration>(
                                                valueListenable: widget
                                                    .player.positionNotifier,
                                                builder: (context, pos, _) {
                                                  return LinearProgressIndicator(
                                                    value: widget.player
                                                        .progressFractionFor(pos),
                                                    minHeight: 3,
                                                    backgroundColor: cs
                                                        .surfaceContainerHighest,
                                                    valueColor:
                                                        AlwaysStoppedAnimation(
                                                      cs.primary,
                                                    ),
                                                    stopIndicatorColor:
                                                        Colors.transparent,
                                                    stopIndicatorRadius: 0,
                                                  );
                                                },
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    IconButton.filled(
                                      tooltip: widget.player.isPlaying
                                          ? 'Pause'
                                          : 'Play',
                                      onPressed: widget.player.togglePlayPause,
                                      style: IconButton.styleFrom(
                                        backgroundColor: cs.primaryContainer,
                                        foregroundColor: cs.onPrimaryContainer,
                                        minimumSize: const Size(48, 48),
                                        shape: RoundedRectangleBorder(
                                          borderRadius:
                                              BorderRadius.circular(14),
                                        ),
                                      ),
                                      icon: OffbeatPlayPauseIcon(
                                        isPlaying: widget.player.isPlaying,
                                        color: cs.onPrimaryContainer,
                                        size: 22,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        );

                        return Stack(
                          children: [
                            // Dim scrim behind the rising surface
                            if (t > 0.01)
                              Positioned.fill(
                                child: IgnorePointer(
                                  child: ColoredBox(
                                    color: Colors.black
                                        .withValues(alpha: 0.28 * t),
                                  ),
                                ),
                              ),

                            // Single continuous draggable surface
                            Positioned(
                              left: sideInset,
                              right: sideInset,
                              top: surfaceY,
                              height: surfaceHeight,
                              child: GestureDetector(
                                behavior: HitTestBehavior.translucent,
                                onVerticalDragUpdate: handleDragUpdate,
                                onVerticalDragEnd: handleDragEnd,
                                child: DecoratedBox(
                                  key: const ValueKey('offbeat_mini_player_surface'),
                                  decoration: BoxDecoration(
                                    color: cs.surfaceContainerHigh,
                                    borderRadius:
                                        BorderRadius.circular(cornerR),
                                    border: t < 0.98
                                        ? Border.all(
                                            color: cs.outlineVariant.withValues(
                                              alpha: 0.45 * (1.0 - t),
                                            ),
                                          )
                                        : null,
                                    boxShadow: [
                                      BoxShadow(
                                        color: cs.shadow.withValues(
                                          alpha: 0.16 * (1.0 - t * 0.6),
                                        ),
                                        blurRadius: 18,
                                        offset: const Offset(0, 6),
                                      ),
                                    ],
                                  ),
                                  child: ClipRRect(
                                    borderRadius:
                                        BorderRadius.circular(cornerR),
                                    child: Stack(
                                      children: [
                                        // Ambient crossfading artwork gradient locked at full height
                                        if (showFull)
                                          Positioned(
                                            left: 0,
                                            right: 0,
                                            top: 0,
                                            height: screenH,
                                            child: Opacity(
                                              opacity: t,
                                              child: OffbeatAmbientGradient(
                                                primary: activeGrad?.primary ??
                                                    p.accent,
                                                secondary:
                                                    activeGrad?.secondary ??
                                                        p.tertiary,
                                                baseSurface: p.canvas,
                                                isDark: isDark,
                                              ),
                                            ),
                                          ),

                                        // Full player content locked at full height (no layout reflow)
                                        if (showFull)
                                          Positioned(
                                            left: 0,
                                            right: 0,
                                            top: 0,
                                            height: screenH,
                                            child: Opacity(
                                              opacity: fullContentOpacity,
                                              child: SafeArea(
                                                child: NowPlayingPanel(
                                                  player: widget.player,
                                                  library: widget.library,
                                                  metadata: _metadata,
                                                  isDesktopPane: false,
                                                  showAmbientBackground: false,
                                                  artworkOpacity:
                                                      t > 0.94 ? 1.0 : 0.0,
                                                  onBack:
                                                      _closeMobileNowPlaying,
                                                ),
                                              ),
                                            ),
                                          ),

                                        // Mini-player row pinned to top of the rising surface
                                        if (miniContentOpacity > 0.01)
                                          Positioned(
                                            left: 0,
                                            right: 0,
                                            top: 0,
                                            height: miniHeight,
                                            child: Opacity(
                                              opacity: miniContentOpacity,
                                              child: t < 0.05
                                                  ? Dismissible(
                                                      key: ValueKey(
                                                        'mini_${activeTrack.id}',
                                                      ),
                                                      confirmDismiss:
                                                          (dir) async {
                                                        if (dir ==
                                                            DismissDirection
                                                                .endToStart) {
                                                          await widget.player
                                                              .skipNext();
                                                        } else {
                                                          await widget.player
                                                              .skipPrevious();
                                                        }
                                                        return false;
                                                      },
                                                      child: miniRow,
                                                    )
                                                  : miniRow,
                                            ),
                                          ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ),

                            // Traveling artwork layer (pure Transform, zero layout reflow)
                            if (showTravelArt)
                              Positioned(
                                left: 0,
                                top: 0,
                                child: IgnorePointer(
                                  child: RepaintBoundary(
                                    child: Transform.translate(
                                      offset: Offset(
                                        miniArtX + (fullArtX - miniArtX) * t,
                                        miniArtY + (fullArtY - miniArtY) * t,
                                      ),
                                      child: Transform.scale(
                                        alignment: Alignment.topLeft,
                                        scale: (miniArtSize / fullArtSize) +
                                            (1.0 - miniArtSize / fullArtSize) *
                                                t,
                                        child: OffbeatArtwork(
                                          track: activeTrack,
                                          size: fullArtSize,
                                          borderRadius: 12.0 + 8.0 * t,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        );
                      },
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
  }
}

class _AnimatedTabTransition extends StatefulWidget {
  const _AnimatedTabTransition({
    required this.index,
    required this.child,
  });

  final int index;
  final Widget child;

  @override
  State<_AnimatedTabTransition> createState() => _AnimatedTabTransitionState();
}

class _AnimatedTabTransitionState extends State<_AnimatedTabTransition>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController.unbounded(vsync: this, value: 1.0);
  }

  @override
  void didUpdateWidget(covariant _AnimatedTabTransition oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.index != widget.index) {
      _ctrl.value = 0.0;
      OffbeatMotion.animateSpring(
        _ctrl,
        target: 1.0,
        spring: OffbeatMotion.defaultSpring,
        reduceMotion: OffbeatMotion.reduceMotion(context),
      );
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _ctrl,
      builder: (context, child) {
        final t = _ctrl.value.clamp(0.0, 1.0);
        return Opacity(
          opacity: t,
          child: Transform.translate(
            offset: Offset(0, (1.0 - t) * 12.0),
            child: child,
          ),
        );
      },
      child: widget.child,
    );
  }
}

class _SidebarNavTile extends StatelessWidget {
  const _SidebarNavTile({
    required this.label,
    required this.selected,
    required this.onTap,
    this.icon,
    this.selectedIcon,
    this.trailing,
    this.compact = false,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final IconData? icon;
  final IconData? selectedIcon;
  final String? trailing;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final activeIcon = selected ? (selectedIcon ?? icon) : icon;
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Material(
        color: selected ? cs.secondaryContainer : Colors.transparent,
        shape: const StadiumBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: EdgeInsets.symmetric(
              horizontal: 14,
              vertical: compact ? 9 : 11,
            ),
            child: Row(
              children: [
                if (activeIcon != null) ...[
                  Icon(
                    activeIcon,
                    size: 19,
                    color: selected
                        ? cs.onSecondaryContainer
                        : cs.onSurfaceVariant,
                  ),
                  const SizedBox(width: 12),
                ],
                Expanded(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: selected
                          ? cs.onSecondaryContainer
                          : (compact ? cs.onSurface : cs.onSurfaceVariant),
                      fontSize: 13,
                      fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
                    ),
                  ),
                ),
                if (trailing != null)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                    decoration: BoxDecoration(
                      color: selected
                          ? cs.surface.withValues(alpha: 0.45)
                          : cs.surfaceContainerHighest.withValues(alpha: 0.65),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      trailing!,
                      style: TextStyle(
                        color: selected
                            ? cs.onSecondaryContainer
                            : cs.onSurfaceVariant,
                        fontSize: 10.5,
                        fontWeight: FontWeight.w600,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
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
