import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';

import '../../domain/models/track.dart';
import 'offbeat_theme.dart';

/// Shared Apple Music-inspired spring physics and motion tokens for Offbeat.
class OffbeatMotion {
  OffbeatMotion._();

  /// Critically damped default spring for movement, sheets, and cards.
  static final SpringDescription defaultSpring =
      SpringDescription.withDampingRatio(
    mass: 1.0,
    stiffness: 320.0,
    ratio: 1.0,
  );

  /// Instant, crisp critically damped spring for press feedback and toggles.
  static final SpringDescription snappySpring =
      SpringDescription.withDampingRatio(
    mass: 1.0,
    stiffness: 520.0,
    ratio: 1.0,
  );

  /// Slightly playful under-damped spring (0.8) reserved for likes/badges.
  static final SpringDescription playfulSpring =
      SpringDescription.withDampingRatio(
    mass: 1.0,
    stiffness: 380.0,
    ratio: 0.8,
  );

  /// Smooth critically damped spring for the continuous mini↔full player sheet.
  static final SpringDescription sheetSpring =
      SpringDescription.withDampingRatio(
    mass: 1.0,
    stiffness: 290.0,
    ratio: 1.0,
  );

  /// Smooth spring for active lyric line auto-scrolling.
  static final SpringDescription lyricsSpring =
      SpringDescription.withDampingRatio(
    mass: 1.0,
    stiffness: 210.0,
    ratio: 1.0,
  );

  static const Duration fast = Duration(milliseconds: 150);
  static const Duration transition = Duration(milliseconds: 260);
  static const Duration ambient = Duration(milliseconds: 850);
  static const Curve curve = Curves.easeOutCubic;

  static bool reduceMotion(BuildContext context) =>
      MediaQuery.maybeDisableAnimationsOf(context) ?? false;

  /// Bouncing overscroll on mobile/touch; clamping on desktop (no fake touch bounce).
  static ScrollPhysics scrollPhysics(
    BuildContext context, {
    bool isDesktop = false,
  }) {
    if (isDesktop || reduceMotion(context)) {
      return const ClampingScrollPhysics();
    }
    final platform = Theme.of(context).platform;
    if (platform == TargetPlatform.windows ||
        platform == TargetPlatform.linux ||
        platform == TargetPlatform.macOS) {
      return const ClampingScrollPhysics();
    }
    return const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics());
  }

  /// Drives [controller] toward [target] using [SpringSimulation], preserving [velocity].
  static TickerFuture animateSpring(
    AnimationController controller, {
    required double target,
    double velocity = 0.0,
    SpringDescription? spring,
    bool reduceMotion = false,
  }) {
    if (reduceMotion) {
      controller.value = target;
      return TickerFuture.complete();
    }
    final simulation = SpringSimulation(
      spring ?? defaultSpring,
      controller.value,
      target,
      velocity,
    );
    return controller.animateWith(simulation);
  }
}

/// Tactile press-scale (0.97) with spring release and subtle desktop hover lift.
class OffbeatTapScale extends StatefulWidget {
  const OffbeatTapScale({
    super.key,
    required this.onTap,
    required this.child,
    this.scaleDown = 0.97,
    this.hoverLift = 1.5,
  });

  final VoidCallback? onTap;
  final Widget child;
  final double scaleDown;
  final double hoverLift;

  @override
  State<OffbeatTapScale> createState() => _OffbeatTapScaleState();
}

class _OffbeatTapScaleState extends State<OffbeatTapScale>
    with SingleTickerProviderStateMixin {
  late final AnimationController _scaleCtrl;
  bool _hovered = false;
  bool _pressed = false;

  @override
  void initState() {
    super.initState();
    _scaleCtrl = AnimationController.unbounded(vsync: this, value: 1.0);
  }

  @override
  void dispose() {
    _scaleCtrl.dispose();
    super.dispose();
  }

  void _driveScale(double target, {bool instant = false}) {
    final reduce = OffbeatMotion.reduceMotion(context);
    if (reduce || instant) {
      _scaleCtrl.stop();
      _scaleCtrl.value = target;
      return;
    }
    OffbeatMotion.animateSpring(
      _scaleCtrl,
      target: target,
      spring: OffbeatMotion.snappySpring,
    );
  }

  double get _restingScale => _hovered ? 1.01 : 1.0;

  @override
  Widget build(BuildContext context) {
    final reduce = OffbeatMotion.reduceMotion(context);
    final enabled = widget.onTap != null;
    final targetLift = (_hovered && !_pressed && enabled && !reduce)
        ? -widget.hoverLift
        : 0.0;

    return MouseRegion(
      cursor: enabled ? SystemMouseCursors.click : MouseCursor.defer,
      onEnter: !enabled
          ? null
          : (_) {
              setState(() => _hovered = true);
              if (!_pressed) _driveScale(1.01);
            },
      onExit: !enabled
          ? null
          : (_) {
              setState(() => _hovered = false);
              if (!_pressed) _driveScale(1.0);
            },
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: !enabled
            ? null
            : (_) {
                setState(() => _pressed = true);
                // Instant press feedback with no delay.
                _driveScale(widget.scaleDown, instant: true);
              },
        onTapUp: !enabled
            ? null
            : (_) {
                setState(() => _pressed = false);
                _driveScale(_restingScale);
              },
        onTapCancel: () {
          if (_pressed) {
            setState(() => _pressed = false);
            _driveScale(_restingScale);
          }
        },
        onTap: widget.onTap,
        child: AnimatedBuilder(
          animation: _scaleCtrl,
          builder: (context, child) {
            final liftY = targetLift;
            return Transform.translate(
              offset: Offset(0, liftY),
              child: Transform.scale(
                scale: _scaleCtrl.value.clamp(0.90, 1.06),
                child: child,
              ),
            );
          },
          child: widget.child,
        ),
      ),
    );
  }
}

/// Morphing Play/Pause icon driven by a critically damped spring.
class OffbeatPlayPauseIcon extends StatefulWidget {
  const OffbeatPlayPauseIcon({
    super.key,
    required this.isPlaying,
    required this.color,
    this.size = 24,
  });

  final bool isPlaying;
  final Color color;
  final double size;

  @override
  State<OffbeatPlayPauseIcon> createState() => _OffbeatPlayPauseIconState();
}

class _OffbeatPlayPauseIconState extends State<OffbeatPlayPauseIcon>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController.unbounded(
      vsync: this,
      value: widget.isPlaying ? 1.0 : 0.0,
    );
  }

  @override
  void didUpdateWidget(covariant OffbeatPlayPauseIcon oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.isPlaying == widget.isPlaying) return;
    OffbeatMotion.animateSpring(
      _ctrl,
      target: widget.isPlaying ? 1.0 : 0.0,
      velocity: _ctrl.velocity,
      spring: OffbeatMotion.snappySpring,
      reduceMotion: OffbeatMotion.reduceMotion(context),
    );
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
      builder: (context, _) {
        final clamped = _ctrl.value.clamp(0.0, 1.0);
        return AnimatedIcon(
          icon: AnimatedIcons.play_pause,
          progress: AlwaysStoppedAnimation<double>(clamped),
          color: widget.color,
          size: widget.size,
        );
      },
    );
  }
}

/// Heart like button with playful spring physics (damping ratio 0.8).
class OffbeatHeartPopButton extends StatefulWidget {
  const OffbeatHeartPopButton({
    super.key,
    required this.isLiked,
    required this.onPressed,
    required this.backgroundColor,
    required this.foregroundColor,
    this.size = 19,
  });

  final bool isLiked;
  final VoidCallback onPressed;
  final Color backgroundColor;
  final Color foregroundColor;
  final double size;

  @override
  State<OffbeatHeartPopButton> createState() => _OffbeatHeartPopButtonState();
}

class _OffbeatHeartPopButtonState extends State<OffbeatHeartPopButton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _scaleCtrl;

  @override
  void initState() {
    super.initState();
    _scaleCtrl = AnimationController.unbounded(vsync: this, value: 1.0);
  }

  @override
  void didUpdateWidget(covariant OffbeatHeartPopButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    final reduce = OffbeatMotion.reduceMotion(context);
    if (oldWidget.isLiked == widget.isLiked || reduce) return;
    // Playful damping 0.8 spring impulse when liked; calm settle when unliked.
    if (widget.isLiked) {
      _scaleCtrl.value = 0.82;
      OffbeatMotion.animateSpring(
        _scaleCtrl,
        target: 1.0,
        velocity: 5.5,
        spring: OffbeatMotion.playfulSpring,
      );
    } else {
      OffbeatMotion.animateSpring(
        _scaleCtrl,
        target: 1.0,
        velocity: -2.0,
        spring: OffbeatMotion.defaultSpring,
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
    return IconButton.filledTonal(
      tooltip: widget.isLiked ? 'Unlike' : 'Like',
      onPressed: widget.onPressed,
      style: IconButton.styleFrom(
        backgroundColor: widget.backgroundColor,
        foregroundColor: widget.foregroundColor,
        minimumSize: const Size(44, 44),
      ),
      icon: AnimatedBuilder(
        animation: _scaleCtrl,
        builder: (context, child) {
          return Transform.scale(
            scale: _scaleCtrl.value.clamp(0.75, 1.38),
            child: child,
          );
        },
        child: Icon(
          widget.isLiked ? Icons.favorite_rounded : Icons.favorite_border_rounded,
          size: widget.size,
        ),
      ),
    );
  }
}

/// Slow crossfading ambient artwork gradient background (transform/paint only).
class OffbeatAmbientGradient extends StatelessWidget {
  const OffbeatAmbientGradient({
    super.key,
    required this.primary,
    required this.secondary,
    required this.baseSurface,
    this.isDark = false,
  });

  final Color primary;
  final Color secondary;
  final Color baseSurface;
  final bool isDark;

  @override
  Widget build(BuildContext context) {
    final reduce = OffbeatMotion.reduceMotion(context);
    final duration = reduce ? Duration.zero : OffbeatMotion.ambient;
    final topAlpha = isDark ? 0.36 : 0.20;
    final midAlpha = isDark ? 0.20 : 0.11;

    return RepaintBoundary(
      child: IgnorePointer(
        child: TweenAnimationBuilder<Color?>(
          tween: ColorTween(end: primary),
          duration: duration,
          curve: Curves.easeInOutCubic,
          builder: (context, pColor, _) {
            return TweenAnimationBuilder<Color?>(
              tween: ColorTween(end: secondary),
              duration: duration,
              curve: Curves.easeInOutCubic,
              builder: (context, sColor, _) {
                final c1 = (pColor ?? primary).withValues(alpha: topAlpha);
                final c2 = (sColor ?? secondary).withValues(alpha: midAlpha);
                return DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      stops: const [0.0, 0.45, 0.85, 1.0],
                      colors: [
                        Color.alphaBlend(c1, baseSurface),
                        Color.alphaBlend(c2, baseSurface),
                        Color.alphaBlend(c1.withValues(alpha: topAlpha * 0.22), baseSurface),
                        baseSurface,
                      ],
                    ),
                  ),
                );
              },
            );
          },
        ),
      ),
    );
  }
}

/// Mobile-style collapsing large title header; stays crisp and static on desktop.
class OffbeatLargeTitleSliver extends StatelessWidget {
  const OffbeatLargeTitleSliver({
    super.key,
    required this.title,
    this.subtitle,
    this.trailing,
    this.isDesktop = false,
    this.horizontalPadding = 16,
  });

  final String title;
  final String? subtitle;
  final Widget? trailing;
  final bool isDesktop;
  final double horizontalPadding;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    if (isDesktop) {
      return SliverPadding(
        padding: EdgeInsets.fromLTRB(horizontalPadding, 24, horizontalPadding, 12),
        sliver: SliverToBoxAdapter(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: p.ink,
                        fontSize: 24,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.6,
                      ),
                    ),
                    if (subtitle != null && subtitle!.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(
                        subtitle!,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: p.mutedInk, fontSize: 12.5),
                      ),
                    ],
                  ],
                ),
              ),
              if (trailing != null) ...[
                const SizedBox(width: 12),
                trailing!,
              ],
            ],
          ),
        ),
      );
    }

    return SliverPersistentHeader(
      pinned: true,
      delegate: _CollapsingTitleDelegate(
        title: title,
        subtitle: subtitle,
        trailing: trailing,
        backgroundColor: p.canvas,
        inkColor: p.ink,
        mutedColor: p.mutedInk,
        borderColor: p.border,
        horizontalPadding: horizontalPadding,
      ),
    );
  }
}

class _CollapsingTitleDelegate extends SliverPersistentHeaderDelegate {
  _CollapsingTitleDelegate({
    required this.title,
    required this.subtitle,
    required this.trailing,
    required this.backgroundColor,
    required this.inkColor,
    required this.mutedColor,
    required this.borderColor,
    required this.horizontalPadding,
  });

  final String title;
  final String? subtitle;
  final Widget? trailing;
  final Color backgroundColor;
  final Color inkColor;
  final Color mutedColor;
  final Color borderColor;
  final double horizontalPadding;

  @override
  double get minExtent => 52;

  @override
  double get maxExtent => subtitle != null && subtitle!.isNotEmpty ? 92 : 76;

  @override
  Widget build(BuildContext context, double shrinkOffset, bool overlapsContent) {
    final range = (maxExtent - minExtent).clamp(1.0, double.infinity);
    final t = (shrinkOffset / range).clamp(0.0, 1.0);
    final scale = 1.0 - (0.28 * t);
    final subtitleOpacity = (1.0 - t * 1.8).clamp(0.0, 1.0);

    return DecoratedBox(
      decoration: BoxDecoration(
        color: backgroundColor,
        border: t > 0.85
            ? Border(
                bottom: BorderSide(
                  color: borderColor.withValues(alpha: (t - 0.85) * 4.0),
                  width: 0.75,
                ),
              )
            : null,
      ),
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: horizontalPadding),
        child: Stack(
          alignment: Alignment.centerLeft,
          children: [
            Positioned(
              left: 0,
              right: trailing != null ? 140 : 0,
              bottom: 10 + (1.0 - t) * (subtitle != null && subtitle!.isNotEmpty ? 18 : 2),
              child: Transform.scale(
                scale: scale,
                alignment: Alignment.centerLeft,
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: inkColor,
                    fontSize: 28,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.7,
                  ),
                ),
              ),
            ),
            if (subtitle != null && subtitle!.isNotEmpty && subtitleOpacity > 0.02)
              Positioned(
                left: 0,
                right: trailing != null ? 120 : 0,
                bottom: 6,
                child: Opacity(
                  opacity: subtitleOpacity,
                  child: Text(
                    subtitle!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: mutedColor, fontSize: 12.5),
                  ),
                ),
              ),
            if (trailing != null)
              Positioned(
                right: 0,
                bottom: 8,
                child: trailing!,
              ),
          ],
        ),
      ),
    );
  }

  @override
  bool shouldRebuild(covariant _CollapsingTitleDelegate oldDelegate) {
    return oldDelegate.title != title ||
        oldDelegate.subtitle != subtitle ||
        oldDelegate.trailing != trailing ||
        oldDelegate.backgroundColor != backgroundColor ||
        oldDelegate.inkColor != inkColor ||
        oldDelegate.mutedColor != mutedColor ||
        oldDelegate.borderColor != borderColor ||
        oldDelegate.horizontalPadding != horizontalPadding;
  }
}

/// Subtle tonal skeleton loader list replacing blocking spinners.
class OffbeatSkeletonList extends StatefulWidget {
  const OffbeatSkeletonList({
    super.key,
    this.itemCount = 5,
    this.rowHeight = 64,
  });

  final int itemCount;
  final double rowHeight;

  @override
  State<OffbeatSkeletonList> createState() => _OffbeatSkeletonListState();
}

class _OffbeatSkeletonListState extends State<OffbeatSkeletonList>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  late final AnimationController _ctrl;
  bool _isAppActive = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncAnimation();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _isAppActive = state == AppLifecycleState.resumed;
    _syncAnimation();
  }

  void _syncAnimation() {
    if (!mounted) return;
    final reduce = OffbeatMotion.reduceMotion(context);
    final active = _isAppActive && !reduce;
    if (active && !_ctrl.isAnimating) {
      _ctrl.repeat(reverse: true);
    } else if (!active && _ctrl.isAnimating) {
      _ctrl.stop();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return RepaintBoundary(
      child: AnimatedBuilder(
        animation: _ctrl,
        builder: (context, _) {
          final alpha = 0.45 + 0.35 * _ctrl.value;
          final barColor = p.surfaceHighest.withValues(alpha: alpha);
          return Column(
            children: List.generate(widget.itemCount, (i) {
              return Container(
                height: widget.rowHeight,
                margin: const EdgeInsets.only(bottom: OffbeatDesign.space8),
                padding: const EdgeInsets.symmetric(
                  horizontal: OffbeatDesign.space16,
                  vertical: OffbeatDesign.space8,
                ),
                decoration: BoxDecoration(
                  color: p.card,
                  borderRadius: BorderRadius.circular(OffbeatDesign.radiusRow),
                ),
                child: Row(
                  children: [
                    Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        color: barColor,
                        borderRadius:
                            BorderRadius.circular(OffbeatDesign.radiusRow),
                      ),
                    ),
                    const SizedBox(width: OffbeatDesign.space16),
                    Expanded(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Container(
                            height: 12,
                            width: i.isEven ? 180 : 140,
                            decoration: BoxDecoration(
                              color: barColor,
                              borderRadius: BorderRadius.circular(6),
                            ),
                          ),
                          const SizedBox(height: OffbeatDesign.space8),
                          Container(
                            height: 10,
                            width: i.isEven ? 110 : 90,
                            decoration: BoxDecoration(
                              color: barColor,
                              borderRadius: BorderRadius.circular(6),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              );
            }),
          );
        },
      ),
    );
  }
}

/// Spring-driven transform + opacity reveal for list items and cards.
class OffbeatFadeSlide extends StatefulWidget {
  const OffbeatFadeSlide({
    super.key,
    required this.child,
    this.index = 0,
  });

  final Widget child;
  final int index;

  @override
  State<OffbeatFadeSlide> createState() => _OffbeatFadeSlideState();
}

class _OffbeatFadeSlideState extends State<OffbeatFadeSlide>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;
  bool _started = false;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController.unbounded(vsync: this, value: 0.0);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    final reduce = OffbeatMotion.reduceMotion(context);
    if (reduce) {
      _ctrl.value = 1.0;
      return;
    }
    final delayMs = widget.index.clamp(0, 6) * 28;
    if (delayMs == 0) {
      OffbeatMotion.animateSpring(
        _ctrl,
        target: 1.0,
        spring: OffbeatMotion.defaultSpring,
      );
    } else {
      Future.delayed(Duration(milliseconds: delayMs), () {
        if (mounted) {
          OffbeatMotion.animateSpring(
            _ctrl,
            target: 1.0,
            spring: OffbeatMotion.defaultSpring,
          );
        }
      });
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (OffbeatMotion.reduceMotion(context)) {
      return widget.child;
    }
    return AnimatedBuilder(
      animation: _ctrl,
      builder: (context, child) {
        final t = _ctrl.value.clamp(0.0, 1.0);
        return Opacity(
          opacity: t,
          child: Transform.translate(
            offset: Offset(0, (1.0 - t) * 14.0),
            child: child,
          ),
        );
      },
      child: widget.child,
    );
  }
}

/// Minimalist animated 3-bar playback indicator, frozen when paused or hidden.
/// Animates transform scaleY only (no layout reflow per frame).
class OffbeatPlayingBars extends StatefulWidget {
  const OffbeatPlayingBars({super.key, required this.isPlaying});

  final bool isPlaying;

  @override
  State<OffbeatPlayingBars> createState() => _OffbeatPlayingBarsState();
}

class _OffbeatPlayingBarsState extends State<OffbeatPlayingBars>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  late final AnimationController _ctrl;
  bool _isAppActive = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 680),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncAnimation();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _isAppActive = state == AppLifecycleState.resumed;
    _syncAnimation();
  }

  @override
  void didUpdateWidget(covariant OffbeatPlayingBars oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncAnimation();
  }

  void _syncAnimation() {
    if (!mounted) return;
    final reduce = OffbeatMotion.reduceMotion(context);
    final shouldRun = widget.isPlaying && _isAppActive && !reduce;
    if (shouldRun && !_ctrl.isAnimating) {
      _ctrl.repeat(reverse: true);
    } else if (!shouldRun && _ctrl.isAnimating) {
      _ctrl.stop();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return RepaintBoundary(
      child: AnimatedBuilder(
        animation: _ctrl,
        builder: (context, _) {
          final t = widget.isPlaying ? _ctrl.value : 0.25;
          return SizedBox(
            height: 14,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                _bar(p.accent, 0.30 + 0.68 * t),
                const SizedBox(width: 2),
                _bar(p.accent, 1.0 - 0.62 * t),
                const SizedBox(width: 2),
                _bar(p.accent, 0.42 + 0.54 * (1 - t)),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _bar(Color color, double scaleY) {
    return Transform.scale(
      scaleY: scaleY.clamp(0.2, 1.0),
      alignment: Alignment.bottomCenter,
      child: Container(
        width: 2.5,
        height: 13,
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(2),
        ),
      ),
    );
  }
}

/// Cached artwork widget decoded at exact display pixel size with gapless playback.
class OffbeatArtwork extends StatelessWidget {
  const OffbeatArtwork({
    super.key,
    required this.track,
    this.size = 44,
    this.borderRadius = 12,
    this.circular = false,
  });

  final Track track;
  final double size;
  final double borderRadius;
  final bool circular;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final radius = BorderRadius.circular(circular ? size / 2 : borderRadius);

    final fallback = Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        borderRadius: radius,
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            p.primaryContainer,
            p.tertiaryContainer,
          ],
        ),
      ),
      alignment: Alignment.center,
      child: Text(
        track.initials,
        style: TextStyle(
          color: p.onPrimaryContainer,
          fontSize: size * 0.30,
          fontWeight: FontWeight.w800,
          letterSpacing: -0.5,
        ),
      ),
    );

    if (track.artworkUrl == null || track.artworkUrl!.isEmpty) {
      return fallback;
    }

    final decodePx =
        (size * MediaQuery.devicePixelRatioOf(context)).round().clamp(96, 720);

    return ClipRRect(
      borderRadius: radius,
      child: SizedBox(
        width: size,
        height: size,
        child: Image.network(
          track.artworkUrl!,
          fit: BoxFit.cover,
          gaplessPlayback: true,
          filterQuality: FilterQuality.medium,
          cacheWidth: decodePx,
          cacheHeight: decodePx,
          errorBuilder: (_, _, _) => fallback,
          loadingBuilder: (context, child, progress) {
            if (progress == null) return child;
            return fallback;
          },
        ),
      ),
    );
  }
}
