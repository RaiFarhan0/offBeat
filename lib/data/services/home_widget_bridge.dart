import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:home_widget/home_widget.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import '../../domain/models/track.dart';

/// Syncs current track metadata, theme, like state, and playback state to the native Android Home-Screen Widget.
class HomeWidgetBridge {
  static const String _androidProvider = 'OffbeatWidgetProvider';

  static String? _cachedArtworkTrackId;
  static String? _cachedArtworkPath;

  static bool get _supported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  static Future<void> updateNowPlaying({
    required Track? track,
    required bool isPlaying,
    bool isDark = false,
    bool isLiked = false,
    double progressFraction = 0.0,
    Color? accentColor,
  }) async {
    if (!_supported) return;
    try {
      await HomeWidget.saveWidgetData<bool>('is_dark', isDark);
      final hex = accentColor != null
          ? '#${accentColor.toARGB32().toRadixString(16).padLeft(8, '0')}'
          : '';
      await HomeWidget.saveWidgetData<String>('accent_hex', hex);
      await HomeWidget.saveWidgetData<bool>('is_playing', isPlaying);
      await HomeWidget.saveWidgetData<int>(
        'progress_percent',
        (progressFraction.clamp(0.0, 1.0) * 100).round(),
      );

      if (track != null) {
        await HomeWidget.saveWidgetData<String>(
          'track_title',
          track.displayTitle,
        );
        await HomeWidget.saveWidgetData<String>('track_artist', track.artist);
        await HomeWidget.saveWidgetData<bool>('is_liked', isLiked);
        await HomeWidget.saveWidgetData<String>(
          'source_badge',
          track.sourceBadgeLabel,
        );
        final artPath = await _cacheArtworkForWidget(track);
        if (artPath != null) {
          await HomeWidget.saveWidgetData<String>('artwork_path', artPath);
        }
      }
      // When track is null, preserve the last saved track so the widget shows it with a Play button.
      await HomeWidget.updateWidget(androidName: _androidProvider);
    } catch (_) {
      // Ignore in widget tests or unsupported launchers.
    }
  }

  static Future<String?> _cacheArtworkForWidget(Track track) async {
    if (_cachedArtworkTrackId == track.id && _cachedArtworkPath != null) {
      return _cachedArtworkPath;
    }
    final url = track.artworkUrl;
    if (url == null || url.isEmpty) return null;

    try {
      final res = await http.get(Uri.parse(url)).timeout(const Duration(seconds: 6));
      if (res.statusCode != 200) return null;
      final dir = await getTemporaryDirectory();
      final file = File('${dir.path}/offbeat_widget_art.jpg');
      await file.writeAsBytes(res.bodyBytes);
      _cachedArtworkTrackId = track.id;
      _cachedArtworkPath = file.path;
      return file.path;
    } catch (_) {
      return null;
    }
  }
}
