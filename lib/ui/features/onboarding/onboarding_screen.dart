import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/motion_widgets.dart';
import '../../core/offbeat_theme.dart';
import '../../view_models/library_viewmodel.dart';

/// Welcome & onboarding screen introducing Offbeat's sync and Spotify import.
class OnboardingScreen extends StatelessWidget {
  const OnboardingScreen({
    super.key,
    required this.library,
    required this.onConnectSpotify,
  });

  final LibraryViewModel library;
  final VoidCallback onConnectSpotify;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;

    return Scaffold(
      backgroundColor: p.canvas,
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 460),
            child: Stack(
              children: [
                // Concentric ambient soundwave rings in upper canvas
                Positioned.fill(
                  child: IgnorePointer(
                    child: CustomPaint(
                      painter: _AmbientRingsPainter(ringColor: p.border),
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // Top Header
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Row(
                            children: [
                              Container(
                                width: 32,
                                height: 32,
                                decoration: BoxDecoration(
                                  color: p.primaryContainer,
                                  borderRadius: BorderRadius.circular(11),
                                ),
                                alignment: Alignment.center,
                                child: Icon(
                                  Icons.graphic_eq_rounded,
                                  size: 18,
                                  color: p.onPrimaryContainer,
                                ),
                              ),
                              const SizedBox(width: 10),
                              Text(
                                'offbeat',
                                style: TextStyle(
                                  color: p.ink,
                                  fontSize: 24,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: -0.8,
                                ),
                              ),
                            ],
                          ),
                          TextButton(
                            onPressed: library.completeOnboarding,
                            child: Text(
                              'Skip',
                              style: TextStyle(
                                color: p.mutedInk,
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ),

                      // Floating Organic Soundwave Art Medallions
                      Expanded(
                        child: Stack(
                          alignment: Alignment.center,
                          children: [
                            Positioned(
                              left: 8,
                              top: 64,
                              child: OffbeatFadeSlide(
                                index: 1,
                                child: _OrganicMedallion(
                                  size: 112,
                                  lobes: 8,
                                  ampFactor: 0.08,
                                  gradientColors: [p.accent, p.primaryContainer],
                                  label: 'YT',
                                ),
                              ),
                            ),
                            Positioned(
                              right: 26,
                              top: 20,
                              child: OffbeatFadeSlide(
                                index: 2,
                                child: _OrganicMedallion(
                                  size: 128,
                                  lobes: 9,
                                  ampFactor: 0.14,
                                  gradientColors: [p.tertiary, p.tertiaryContainer],
                                  label: 'SYNC',
                                ),
                              ),
                            ),
                            Positioned(
                              right: 12,
                              bottom: 24,
                              child: OffbeatFadeSlide(
                                index: 3,
                                child: Container(
                                  width: 148,
                                  height: 148,
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    border: Border.all(color: p.border),
                                    gradient: LinearGradient(
                                      begin: Alignment.topLeft,
                                      end: Alignment.bottomRight,
                                      colors: [
                                        p.secondaryContainer,
                                        p.primaryContainer,
                                        p.accent,
                                      ],
                                    ),
                                  ),
                                  alignment: Alignment.center,
                                  child: Container(
                                    width: 44,
                                    height: 44,
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      color: p.canvas,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),

                      // Editorial Headline & M3 Expressive CTAs
                      OffbeatFadeSlide(
                        index: 4,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            RichText(
                              text: TextSpan(
                                style: TextStyle(
                                  color: p.ink,
                                  fontSize: 32,
                                  height: 1.15,
                                  letterSpacing: -0.8,
                                  fontWeight: FontWeight.w300,
                                ),
                                children: const [
                                  TextSpan(
                                    text: 'Elevate ',
                                    style: TextStyle(fontWeight: FontWeight.w800),
                                  ),
                                  TextSpan(text: 'Every\nMoment With '),
                                  TextSpan(
                                    text: 'Music',
                                    style: TextStyle(fontWeight: FontWeight.w800),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 12),
                            Text(
                              'Import Spotify playlists, stream via YouTube Music, and save tracks offline across mobile & laptop.',
                              style: TextStyle(
                                color: p.mutedInk,
                                fontSize: 13.5,
                                height: 1.5,
                              ),
                            ),
                            const SizedBox(height: 24),
                            FilledButton(
                              onPressed: library.completeOnboarding,
                              style: FilledButton.styleFrom(
                                padding: const EdgeInsets.symmetric(vertical: 16),
                              ),
                              child: const Text('Start Listening'),
                            ),
                            const SizedBox(height: 10),
                            FilledButton.tonal(
                              onPressed: () async {
                                await library.completeOnboarding();
                                onConnectSpotify();
                              },
                              style: FilledButton.styleFrom(
                                padding: const EdgeInsets.symmetric(vertical: 15),
                              ),
                              child: const Text('Import Spotify Playlist'),
                            ),
                            const SizedBox(height: 14),
                            Text(
                              '100% Free  •  Lightweight  •  Zero Ads',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                color: p.mutedInk,
                                fontSize: 11.5,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ],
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
    );
  }
}

class _OrganicMedallion extends StatelessWidget {
  const _OrganicMedallion({
    required this.size,
    required this.lobes,
    required this.ampFactor,
    required this.gradientColors,
    required this.label,
  });

  final double size;
  final int lobes;
  final double ampFactor;
  final List<Color> gradientColors;
  final String label;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return ClipPath(
      clipper: _MedallionClipper(lobes: lobes, ampFactor: ampFactor),
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: gradientColors,
          ),
        ),
        alignment: Alignment.center,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          decoration: BoxDecoration(
            color: p.canvas.withValues(alpha: 0.9),
            borderRadius: BorderRadius.circular(999),
          ),
          child: Text(
            label,
            style: TextStyle(
              color: p.ink,
              fontSize: 10,
              fontWeight: FontWeight.w800,
              letterSpacing: 0.6,
            ),
          ),
        ),
      ),
    );
  }
}

class _MedallionClipper extends CustomClipper<Path> {
  const _MedallionClipper({required this.lobes, required this.ampFactor});

  final int lobes;
  final double ampFactor;

  @override
  Path getClip(Size size) {
    final cx = size.width / 2;
    final cy = size.height / 2;
    final baseR = (math.min(size.width, size.height) / 2) * (1 - ampFactor);
    final amp = baseR * ampFactor;
    final path = Path();
    const steps = 120;
    for (var i = 0; i <= steps; i++) {
      final t = (i / steps) * 2 * math.pi;
      final r = baseR + amp * math.sin(lobes * t);
      final x = cx + r * math.cos(t);
      final y = cy + r * math.sin(t);
      if (i == 0) {
        path.moveTo(x, y);
      } else {
        path.lineTo(x, y);
      }
    }
    path.close();
    return path;
  }

  @override
  bool shouldReclip(covariant _MedallionClipper oldClipper) => false;
}

class _AmbientRingsPainter extends CustomPainter {
  const _AmbientRingsPainter({required this.ringColor});

  final Color ringColor;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = ringColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.0;

    canvas.drawCircle(Offset(size.width * 0.25, size.height * 0.16), 90, paint);
    canvas.drawCircle(Offset(size.width * 0.25, size.height * 0.16), 145, paint);
    canvas.drawCircle(Offset(size.width * 0.72, size.height * 0.36), 105, paint);
    canvas.drawCircle(Offset(size.width * 0.72, size.height * 0.36), 160, paint);
  }

  @override
  bool shouldRepaint(covariant _AmbientRingsPainter oldDelegate) =>
      oldDelegate.ringColor != ringColor;
}
