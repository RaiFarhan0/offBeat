import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:offbeat/data/services/cloud_sync_service.dart';
import 'package:offbeat/data/services/devanagari_transliterator.dart';
import 'package:offbeat/data/services/local_storage_service.dart';
import 'package:offbeat/data/services/lyrics_service.dart';
import 'package:offbeat/data/services/multi_platform_import_service.dart';
import 'package:offbeat/data/services/platform_file_helper.dart';
import 'package:offbeat/data/services/spotify_import_service.dart';
import 'package:offbeat/data/services/spotify_web_session_client.dart';
import 'package:offbeat/data/services/youtube_music_service.dart';
import 'package:offbeat/domain/models/lyric_line.dart';
import 'package:offbeat/domain/models/smart_playlist.dart';
import 'package:offbeat/domain/models/sync_state.dart';
import 'package:offbeat/domain/models/track.dart';
import 'package:offbeat/ui/core/offbeat_theme.dart';
import 'package:offbeat/ui/view_models/library_viewmodel.dart';
import 'package:shared_preferences/shared_preferences.dart';

double _contrastRatio(Color a, Color b) {
  final l1 = a.computeLuminance();
  final l2 = b.computeLuminance();
  final bright = l1 > l2 ? l1 : l2;
  final dark = l1 > l2 ? l2 : l1;
  return (bright + 0.05) / (dark + 0.05);
}

LibraryViewModel _makeLibrary({
  SpotifyImportService? spotify,
  YouTubeMusicService? youtube,
  LyricsService? lyrics,
}) {
  return LibraryViewModel(
    storage: LocalStorageService(),
    spotify: spotify ??
        SpotifyImportService(
          client: MockClient((_) async => http.Response('{}', 500)),
        ),
    youtube: youtube ??
        YouTubeMusicService(
          client: MockClient((_) async => http.Response('{}', 500)),
        ),
    lyrics: lyrics ??
        LyricsService(
          client: MockClient((_) async => http.Response('[]', 200)),
        ),
    cloudSync: CloudSyncService(),
  );
}

void main() {
  group('Offline album cache & local fallback', () {
    test('fetchSpotifyAlbumById returns cached album when offline without network calls', () async {
      SharedPreferences.setMockInitialValues({
        'offbeat_onboarding_done': true,
        'offbeat_spotify_album_cache': jsonEncode({
          'alb_1': {
            'id': 'alb_1',
            'title': 'Alif Laila',
            'artist': 'Farhan Khan',
            'artworkUrl': 'https://example.com/alif.jpg',
            'releaseYear': '2025',
            'tracks': [
              {
                'id': 'sp_t1',
                'title': 'Masoom',
                'artist': 'Farhan Khan',
                'album': 'Alif Laila',
                'durationSeconds': 200,
              },
            ],
          },
        }),
      });
      final lib = _makeLibrary();
      await lib.initialize();
      await lib.setOfflineMode(true);

      final result = await lib.fetchSpotifyAlbumById('alb_1');
      expect(result, isNotNull);
      expect(result!.title, 'Alif Laila');
      expect(result.tracks.single.title, 'Masoom');
      lib.dispose();
    });

    test('fetchSpotifyAlbumById falls back to matching local/downloaded album tracks offline', () async {
      SharedPreferences.setMockInitialValues({
        'offbeat_onboarding_done': true,
        'offbeat_downloaded_tracks': jsonEncode([
          {
            'id': 'sp_offline_1',
            'title': 'Pehli Mohabbat',
            'artist': 'Farhan Khan',
            'album': 'Alif Laila',
            'durationSeconds': 205,
            'localPath': 'C:/music/pehli.webm',
            'sourceType': 'offline',
          },
        ]),
      });
      final lib = _makeLibrary();
      await lib.initialize();
      await lib.setOfflineMode(true);

      final result = await lib.fetchSpotifyAlbumById(
        'alb_uncached',
        albumTitleHint: 'Alif Laila',
      );
      expect(result, isNotNull);
      expect(result!.title, 'Alif Laila');
      expect(result.tracks.single.title, 'Pehli Mohabbat');
      lib.dispose();
    });
  });

  group('Liked source-of-truth & local download protection', () {
    test('unliking a track whose model has isLiked: true marks it unliked everywhere', () async {
      SharedPreferences.setMockInitialValues({'offbeat_onboarding_done': true});
      final lib = _makeLibrary();
      await lib.initialize();

      const track = Track(
        id: 't_like_bug',
        title: 'Track',
        artist: 'Artist',
        isLiked: true,
      );
      await lib.toggleLike(track);
      expect(lib.likedIds.contains(track.id), isTrue);
      await lib.toggleLike(track);
      expect(lib.likedIds.contains(track.id), isFalse);
      expect(lib.enrichTrack(track).isLiked, isFalse);
      lib.dispose();
    });

    test('downloadTrack refuses TrackSourceType.local so user files are never deleted', () async {
      SharedPreferences.setMockInitialValues({'offbeat_onboarding_done': true});
      final lib = _makeLibrary();
      await lib.initialize();

      const localTrack = Track(
        id: 'local_abc123',
        title: 'My Song',
        artist: 'Local Artist',
        localPath: 'C:/Users/me/Music/mysong.mp3',
        sourceType: TrackSourceType.local,
      );
      await lib.downloadTrack(localTrack);
      expect(lib.downloadedTracks, isEmpty);
      lib.dispose();
    });

    test('artwork sanitizer preserves spotifyItemUid and addedAtIso', () async {
      SharedPreferences.setMockInitialValues({
        'offbeat_onboarding_done': true,
        'offbeat_playlists': jsonEncode([
          {
            'id': 'pl_art',
            'name': 'Playlist',
            'origin': 'spotify',
            'artworkUrl': 'https://img.example/cover.jpg',
            'tracks': [
              {
                'id': 't1',
                'title': 'Song 1',
                'artist': 'Artist',
                'artworkUrl': 'https://img.example/cover.jpg',
                'spotifyItemUid': 'uid_1',
                'addedAtIso': '2026-01-01T00:00:00Z',
              },
              {
                'id': 't2',
                'title': 'Song 2',
                'artist': 'Artist',
                'artworkUrl': 'https://img.example/cover.jpg',
                'spotifyItemUid': 'uid_2',
                'addedAtIso': '2026-01-02T00:00:00Z',
              },
            ],
          },
        ]),
      });
      final lib = _makeLibrary();
      await lib.initialize();

      final pl = lib.playlists.firstWhere((p) => p.id == 'pl_art');
      expect(pl.tracks[0].artworkUrl, isNull);
      expect(pl.tracks[0].spotifyItemUid, 'uid_1');
      expect(pl.tracks[0].addedAtIso, '2026-01-01T00:00:00Z');
      expect(pl.tracks[1].spotifyItemUid, 'uid_2');
      lib.dispose();
    });
  });

  group('Storage resilience & export sanitization', () {
    test('LocalStorageService survives malformed JSON without crashing', () async {
      SharedPreferences.setMockInitialValues({
        'offbeat_playlists': '{broken-json',
        'offbeat_liked_ids': 'not-a-list',
        'offbeat_rematched_sources': '123',
        'offbeat_sync_state': '[]',
        'offbeat_play_stats': '{bad',
        'offbeat_lastfm_config': 'bad',
        'offbeat_spotify_album_cache': '[1,2,3]',
      });
      final storage = LocalStorageService();
      expect(await storage.loadPlaylists(), isEmpty);
      expect(await storage.loadLikedIds(), isEmpty);
      expect(await storage.loadRematchedSources(), isEmpty);
      expect((await storage.loadSyncState()).isConnected, isFalse);
      expect((await storage.loadPlayStats())['totalSeconds'], 0);
      expect(
        await storage.loadLastFmConfig(),
        (apiKey: '', apiSecret: '', sessionKey: '', username: ''),
      );
      expect(await storage.loadSpotifyAlbumCache(), isEmpty);
    });

    test('sanitizeExportFileName strips traversal and Windows reserved names', () {
      expect(
        PlatformFileHelper.sanitizeExportFileName('../../CON.mp3'),
        isNot(contains('..')),
      );
      expect(
        PlatformFileHelper.sanitizeExportFileName('CON'),
        isNot('CON'),
      );
      expect(
        PlatformFileHelper.sanitizeExportFileName('hello/world:test?.webm'),
        isNot(contains('/')),
      );
    });
  });

  group('Model parsers & transliteration regressions', () {
    test('LyricLine supports multi-timestamp LRC lines and strips inline tags', () {
      const raw = '''
[00:10.00][01:20.50]<00:10.10>Chorus line
[00:59.00]Valid
[01:60.00]Invalid seconds
''';
      final parsed = LyricLine.parseLrc(raw);
      expect(parsed.length, 3);
      expect(parsed[0].text, 'Chorus line');
      expect(parsed[0].timestamp, const Duration(seconds: 10));
      expect(parsed[2].timestamp, const Duration(minutes: 1, seconds: 20, milliseconds: 500));
    });

    test('LyricLine.fromPlainText spreads lines evenly even when track is short', () {
      final lines = LyricLine.fromPlainText(
        List.generate(20, (i) => 'Line $i').join('\n'),
        1,
      );
      expect(lines.length, 20);
      expect(lines.last.timestamp.inMilliseconds, greaterThanOrEqualTo(0));
    });

    test('DevanagariTransliterator handles nukta, conjuncts, and visarga', () {
      expect(DevanagariTransliterator.toRoman('क़'), contains('q'));
      expect(DevanagariTransliterator.toRoman('ज्ञ').toLowerCase(), contains('gy'));
      expect(DevanagariTransliterator.toRoman('नमः').toLowerCase(), contains('h'));
    });

    test('SmartPlaylistRules.parseLocally handles negation and combined rules', () {
      final notOffline = SmartPlaylistRules.parseLocally('songs not offline').rules;
      expect(notOffline.offlineOnly, isFalse);

      final combined = SmartPlaylistRules.parseLocally(
        'more than 5 plays and under 3 min',
      ).rules;
      expect(combined.minPlayCount, 5);
      expect(combined.maxDurationSeconds, 180);

      final neverPlayed = SmartPlaylistRules.parseLocally('top 10 never played').rules;
      expect(neverPlayed.maxPlayCount, 0);
      expect(neverPlayed.minPlayCount, isNull);
    });

    test('DownloadTaskItem.copyWith clamps progress to [0, 1]', () {
      const item = DownloadTaskItem(
        trackId: 't1',
        title: 'Song',
        artist: 'Artist',
        status: DownloadStatus.downloading,
      );
      expect(item.copyWith(progress: 9.5).progress, 1.0);
      expect(item.copyWith(progress: -2.0).progress, 0.0);
    });
  });

  group('Spotify, MultiPlatform & Theme contrast regressions', () {
    test('SpotifyWebSessionClient caps HTTP 429 retries', () async {
      var calls = 0;
      final client = SpotifyWebSessionClient(
        client: MockClient((_) async {
          calls++;
          return http.Response('rate limited', 429, headers: {'retry-after': '0'});
        }),
      );
      await expectLater(
        () => client.loginWithSpDc('dummy'),
        throwsA(isA<StateError>()),
      );
      // Should abort cleanly after a bounded number of attempts.
      expect(calls, lessThanOrEqualTo(5));
    });

    test('MultiPlatformImportService detects valid hosts and rejects spoofing', () {
      expect(
        MultiPlatformImportService.detectSource('https://open.deezer.com/playlist/123'),
        'Deezer',
      );
      expect(
        MultiPlatformImportService.detectSource('https://evil.com/deezer.com/playlist/123'),
        isNull,
      );
      expect(
        MultiPlatformImportService.detectSource('https://music.amazon.in/albums/B012345678'),
        'Amazon Music',
      );
      expect(
        MultiPlatformImportService.detectSource('https://music.amazon.evil.com/albums/123'),
        isNull,
      );
    });

    test('OffbeatPalette light and dark dynamic accents meet WCAG AA button contrast', () {
      for (final seed in const [Color(0xFFFACC15), Color(0xFF4F46E5), Color(0xFF10B981)]) {
        final light = OffbeatPalette.light.withDynamicAccent(seed, isDark: false);
        final dark = OffbeatPalette.dark.withDynamicAccent(seed, isDark: true);
        expect(_contrastRatio(light.accent, light.onAccent), greaterThanOrEqualTo(4.5));
        expect(_contrastRatio(dark.accent, dark.onAccent), greaterThanOrEqualTo(4.5));
      }
    });
  });

  group('Track metadata helpers', () {
    test('sourceBadgeLabel respects offline readiness', () {
      const t = Track(
        id: 't1',
        title: 'Track',
        artist: 'Artist',
        localPath: '/tmp/a.webm',
        sourceType: TrackSourceType.offline,
        codecLabel: 'OPUS',
      );
      expect(t.sourceBadgeLabel, 'Offline ✓');
    });

    test('Track.copyWith clears nullable fields when requested', () {
      const t = Track(
        id: 't1',
        title: 'Track',
        artist: 'Artist',
        artworkUrl: 'https://example.com/a.jpg',
        spotifyItemUid: 'uid1',
      );
      final cleared = t.copyWith(clearArtworkUrl: true, clearSpotifyItemUid: true);
      expect(cleared.artworkUrl, isNull);
      expect(cleared.spotifyItemUid, isNull);
    });

    test('Track.initials handles emoji safely', () {
      const t = Track(id: 't1', title: '🔥 Song', artist: 'Artist');
      expect(t.initials.isNotEmpty, isTrue);
    });
  });
}
