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
  static int _updateSeq = 0;

  static bool get _supported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  static Future<void> updateNowPlaying({
    required Track? track,
    required bool isPlaying,
    bool isDark = false,
    bool isLiked = false,
    bool offlineMode = false,
    double progressFraction = 0.0,
    Color? accentColor,
  }) async {
    if (!_supported) return;
    final seq = ++_updateSeq;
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
      }
      // Push playback & text updates immediately so slow artwork never delays Play/Pause UI.
      if (seq != _updateSeq) return;
      await HomeWidget.updateWidget(androidName: _androidProvider);

      if (track != null) {
        final artPath = await _cacheArtworkForWidget(
          track,
          offlineMode: offlineMode,
          seq: seq,
        );
        if (seq != _updateSeq) return;
        if (artPath != null) {
          await HomeWidget.saveWidgetData<String>('artwork_path', artPath);
          await HomeWidget.updateWidget(androidName: _androidProvider);
        } else if (_cachedArtworkTrackId != track.id) {
          await HomeWidget.saveWidgetData<String>('artwork_path', '');
          await HomeWidget.updateWidget(androidName: _androidProvider);
        }
      }
    } catch (_) {
      // Ignore in widget tests or unsupported launchers.
    }
  }

  static Future<String?> _cacheArtworkForWidget(
    Track track, {
    required bool offlineMode,
    required int seq,
  }) async {
    if (_cachedArtworkTrackId == track.id && _cachedArtworkPath != null) {
      if (File(_cachedArtworkPath!).existsSync()) {
        return _cachedArtworkPath;
      }
      _cachedArtworkTrackId = null;
      _cachedArtworkPath = null;
    }
    if (offlineMode) return null;
    final url = track.artworkUrl;
    if (url == null || !url.startsWith('http')) return null;

    try {
      final res =
          await http.get(Uri.parse(url)).timeout(const Duration(seconds: 6));
      if (seq != _updateSeq) return null;
      if (res.statusCode != 200 || res.bodyBytes.isEmpty) return null;
      final dir = await getTemporaryDirectory();
      final tempFile = File('${dir.path}/offbeat_widget_art.tmp');
      final finalFile = File('${dir.path}/offbeat_widget_art.jpg');
      await tempFile.writeAsBytes(res.bodyBytes);
      if (seq != _updateSeq) return null;
      if (await finalFile.exists()) {
        await finalFile.delete();
      }
      await tempFile.rename(finalFile.path);
      _cachedArtworkTrackId = track.id;
      _cachedArtworkPath = finalFile.path;
      return finalFile.path;
    } catch (_) {
      return null;
    }
  }
}
