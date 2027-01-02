import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:offbeat/data/services/cloud_sync_service.dart';
import 'package:offbeat/data/services/devanagari_transliterator.dart';
import 'package:offbeat/data/services/lastfm_service.dart';
import 'package:offbeat/data/services/local_storage_service.dart';
import 'package:offbeat/data/services/lyrics_service.dart';
import 'package:offbeat/data/services/multi_platform_import_service.dart';
import 'package:offbeat/data/services/spotify_import_service.dart';
import 'package:offbeat/data/services/spotify_loopback_server.dart';
import 'package:offbeat/data/services/youtube_music_service.dart';
import 'package:offbeat/domain/models/lyric_line.dart';
import 'package:offbeat/domain/models/playlist.dart';
import 'package:offbeat/domain/models/smart_playlist.dart';
import 'package:offbeat/domain/models/sync_state.dart';
import 'package:offbeat/domain/models/track.dart';
import 'package:offbeat/ui/core/offbeat_theme.dart';
import 'package:offbeat/ui/features/home/home_screen.dart';
import 'package:offbeat/ui/view_models/audio_player_viewmodel.dart';
import 'package:offbeat/ui/view_models/library_viewmodel.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:youtube_explode_dart/youtube_explode_dart.dart';

void main() {
  group('SpotifyImportService.extractPlaylistId', () {
    test('parses standard Spotify playlist URLs', () {
      expect(
        SpotifyImportService.extractPlaylistId(
          'https://open.spotify.com/playlist/37i9dQZF1DXcBWIGoYBM5M?si=abc123',
        ),
        '37i9dQZF1DXcBWIGoYBM5M',
      );
      expect(
        SpotifyImportService.extractPlaylistId(
          'https://open.spotify.com/intl-en/playlist/37i9dQZF1DX0XUsuxWHRQd',
        ),
        '37i9dQZF1DX0XUsuxWHRQd',
      );
      expect(
        SpotifyImportService.extractPlaylistId('37i9dQZF1DXcBWIGoYBM5M'),
        '37i9dQZF1DXcBWIGoYBM5M',
      );
      expect(
        SpotifyImportService.extractPlaylistId('https://example.com/not-spotify'),
        isNull,
      );
    });
  });

  group('LyricLine.parseLrc', () {
    test('parses sorted LRC timestamps and text', () {
      const raw = '''
[00:12.50] Second line
[00:04.00] First line
[invalid] Ignored
[01:02.120] Third line
''';
      final lines = LyricLine.parseLrc(raw);
      expect(lines.length, 3);
      expect(lines[0].text, 'First line');
      expect(lines[0].timestamp, const Duration(seconds: 4));
      expect(lines[1].text, 'Second line');
      expect(lines[2].timestamp, const Duration(minutes: 1, seconds: 2, milliseconds: 120));
    });
  });

  group('Track & OffbeatPlaylist JSON roundtrip', () {
    test('preserves offline state and metadata across serialization', () {
      const track = Track(
        id: 'sp_123',
        title: 'Midnight City',
        artist: 'M83',
        durationSeconds: 243,
        youtubeVideoId: 'dX3k_QDnzHE',
        localPath: '/storage/midnight.webm',
        sourceType: TrackSourceType.offline,
        codecLabel: 'OPUS',
        bitrateKbps: 128,
        fileSizeBytes: 3900000,
        isLiked: true,
      );
      final playlist = OffbeatPlaylist(
        id: 'pl_1',
        name: 'Night Drive',
        origin: PlaylistOrigin.spotify,
        tracks: const [track],
      );

      final decoded = OffbeatPlaylist.fromJson(playlist.toJson());
      expect(decoded.name, 'Night Drive');
      expect(decoded.offlineCount, 1);
      expect(decoded.tracks.first.youtubeVideoId, 'dX3k_QDnzHE');
      expect(decoded.tracks.first.isOfflineReady, isTrue);
      expect(decoded.tracks.first.isLiked, isTrue);
    });
  });

  group('DevanagariTransliterator', () {
    test('detects and transliterates Hindi script to Roman script', () {
      expect(DevanagariTransliterator.containsDevanagari('तेरे बिना'), isTrue);
      expect(DevanagariTransliterator.containsDevanagari('Tere bina'), isFalse);
      final roman = DevanagariTransliterator.toRoman('तेरे बिना दिल');
      expect(roman.toLowerCase(), contains('tere'));
      expect(DevanagariTransliterator.containsDevanagari(roman), isFalse);
    });
  });

  group('LastFmService & Dynamic Accent Theme', () {
    test('generates deterministic alphabetical MD5 api_sig', () {
      final sig1 = LastFmService.signParams(
        {'method': 'track.scrobble', 'artist[0]': 'M83', 'api_key': 'k1'},
        'sec123',
      );
      final sig2 = LastFmService.signParams(
        {'api_key': 'k1', 'artist[0]': 'M83', 'method': 'track.scrobble'},
        'sec123',
      );
      expect(sig1, sig2);
      expect(sig1.length, 32);
    });

    test('adapts OffbeatPalette accent color cleanly in light and dark modes', () {
      const seed = Color(0xFF4F46E5);
      final lightThemed = OffbeatPalette.light.withDynamicAccent(seed, isDark: false);
      final darkThemed = OffbeatPalette.dark.withDynamicAccent(seed, isDark: true);
      expect(lightThemed.accent, isNot(OffbeatPalette.light.accent));
      expect(darkThemed.accent, isNot(OffbeatPalette.dark.accent));
      expect(OffbeatPalette.light.withDynamicAccent(null, isDark: false).accent,
          OffbeatPalette.light.accent);
    });
  });

  group('YouTube Playlist, M3U & JSON Backup Restore', () {
    test('extracts YouTube playlist IDs and parses M3U playlists', () {
      expect(
        YouTubeMusicService.extractPlaylistId(
          'https://music.youtube.com/playlist?list=PL1234567890ABCDEF',
        ),
        'PL1234567890ABCDEF',
      );
      expect(
        YouTubeMusicService.extractPlaylistId('https://example.com/list=bad'),
        isNull,
      );

      const m3u = '''
#EXTM3U
#EXTINF:210,Talha Anjum - Downers At Dusk
/storage/emulated/0/Music/downers.mp3
#EXTINF:185,M83 - Midnight City
https://example.com/midnight.mp3
''';
      final parsed = YouTubeMusicService.parseM3uContent(m3u);
      expect(parsed.length, 2);
      expect(parsed[0].artist, 'Talha Anjum');
      expect(parsed[0].title, 'Downers At Dusk');
      expect(parsed[0].durationSeconds, 210);
      expect(parsed[1].title, 'Midnight City');
    });

    test('parses JSON backup payload cleanly', () async {
      final storage = LocalStorageService();
      const raw = '''
{
  "app": "Offbeat",
  "version": 1,
  "playlists": [{"id": "p1", "name": "Mix", "origin": "custom", "tracks": []}],
  "likedIds": ["t1", "t2"],
  "rematchedSources": {"t1": "abc123"},
  "recentTracks": []
}
''';
      final parsed = await storage.parseBackupJson(raw);
      expect(parsed.playlists.length, 1);
      expect(parsed.playlists.first.name, 'Mix');
      expect(parsed.likedIds, {'t1', 't2'});
      expect(parsed.rematchedSources['t1'], 'abc123');
    });
  });

  group('LibraryViewModel playlist CRUD', () {
    test('creates, adds, reorders, renames, removes tracks, and deletes playlists', () async {
      SharedPreferences.setMockInitialValues({'offbeat_onboarding_done': true});
      final lib = LibraryViewModel(
        storage: LocalStorageService(),
        spotify: SpotifyImportService(),
        youtube: YouTubeMusicService(),
        lyrics: LyricsService(),
        cloudSync: CloudSyncService(),
      );
      await lib.initialize();

      final pl = await lib.createCustomPlaylist('Road Trip');
      const t1 = Track(id: 't_1', title: 'Song One', artist: 'Artist A');
      const t2 = Track(id: 't_2', title: 'Song Two', artist: 'Artist B');

      await lib.addTrackToPlaylist(pl.id, t1);
      await lib.addTrackToPlaylist(pl.id, t2);
      var current = lib.playlists.firstWhere((p) => p.id == pl.id);
      expect(current.tracks.map((t) => t.id).toList(), ['t_1', 't_2']);

      await lib.reorderPlaylistTracks(pl.id, 0, 2);
      current = lib.playlists.firstWhere((p) => p.id == pl.id);
      expect(current.tracks.map((t) => t.id).toList(), ['t_2', 't_1']);

      await lib.renamePlaylist(pl.id, 'Night Drive');
      current = lib.playlists.firstWhere((p) => p.id == pl.id);
      expect(current.name, 'Night Drive');

      await lib.removeTrackFromPlaylist(pl.id, 't_1');
      current = lib.playlists.firstWhere((p) => p.id == pl.id);
      expect(current.tracks.map((t) => t.id).toList(), ['t_2']);

      await lib.deletePlaylist(pl.id);
      expect(lib.playlists.any((p) => p.id == pl.id), isFalse);
    });
  });

  group('Playback session persistence & Opus 251 stream selection', () {
    test('saves and restores active queue, index, position, shuffle, and repeat mode', () async {
      SharedPreferences.setMockInitialValues({});
      final storage = LocalStorageService();
      const t1 = Track(id: 't1', title: 'Track 1', artist: 'Artist 1');
      const t2 = Track(id: 't2', title: 'Track 2', artist: 'Artist 2');

      await storage.savePlaybackSession(
        [t1, t2],
        1,
        75000,
        true,
        OffbeatRepeatMode.all,
      );

      final restored = await storage.loadPlaybackSession();
      expect(restored.queue.length, 2);
      expect(restored.queue[1].id, 't2');
      expect(restored.currentIndex, 1);
      expect(restored.positionMs, 75000);
      expect(restored.shuffle, isTrue);
      expect(restored.repeat, OffbeatRepeatMode.all);
    });

    test('prioritizes Opus 251 over muxed itag 18 for High quality tier', () {
      final yt = YouTubeMusicService();
      const vid = 'dX3k_QDnzHE';
      AudioOnlyStreamInfo makeAudio({
        required int tag,
        required String container,
        required int bitsPerSecond,
        required String audioCodec,
        required String mimeType,
      }) {
        return AudioOnlyStreamInfo.fromJson({
          'videoId': {'value': vid},
          'tag': tag,
          'url': 'https://example.com/$tag.$container',
          'container': {'name': container},
          'size': {'totalBytes': 4000000},
          'bitrate': {'bitsPerSecond': bitsPerSecond},
          'audioCodec': audioCodec,
          'qualityLabel': 'audio',
          'fragments': <dynamic>[],
          'codec': mimeType,
          'audioTrack': null,
        });
      }

      final manifest = StreamManifest([
        MuxedStreamInfo.fromJson({
          'videoId': {'value': vid},
          'tag': 18,
          'url': 'https://example.com/muxed18.mp4',
          'container': {'name': 'mp4'},
          'size': {'totalBytes': 5000000},
          'bitrate': {'bitsPerSecond': 128000},
          'audioCodec': 'mp4a.40.2',
          'videoCodec': 'avc1.42001E',
          'qualityLabel': '360p',
          'videoQuality': 'medium360',
          'videoResolution': {'width': 640, 'height': 360},
          'framerate': {'framesPerSecond': 30},
          'codec': 'video/mp4',
        }),
        makeAudio(
          tag: 249,
          container: 'webm',
          bitsPerSecond: 56000,
          audioCodec: 'opus',
          mimeType: 'audio/webm',
        ),
        makeAudio(
          tag: 140,
          container: 'mp4',
          bitsPerSecond: 128000,
          audioCodec: 'mp4a.40.2',
          mimeType: 'audio/mp4',
        ),
        makeAudio(
          tag: 251,
          container: 'webm',
          bitsPerSecond: 160 * 1024,
          audioCodec: 'opus',
          mimeType: 'audio/webm',
        ),
      ]);

      final high = yt.selectStreamFromManifest(
        vid,
        manifest,
        qualityTier: AudioQualityTier.high,
      );
      expect(high.streamInfo.tag, 251);
      expect(high.codecLabel, 'OPUS');
      expect(high.fileExtension, 'webm');
      expect(high.bitrateKbps, 160);

      final med = yt.selectStreamFromManifest(
        vid,
        manifest,
        qualityTier: AudioQualityTier.medium,
      );
      expect(med.streamInfo.tag, 140);
      expect(med.codecLabel, 'AAC');
      expect(med.fileExtension, 'm4a');

      final low = yt.selectStreamFromManifest(
        vid,
        manifest,
        qualityTier: AudioQualityTier.low,
      );
      expect(low.streamInfo.tag, 249);
      expect(low.codecLabel, 'OPUS');
      expect(low.fileExtension, 'webm');
    });
  });

  group('Search suggestions & GoogleVideo HEAD-to-Range fix', () {
    test('parses YouTube Music and Google autocomplete suggestions', () {
      const ytMusicJson = '''
{
  "contents": [
    {
      "searchSuggestionsSectionRenderer": {
        "contents": [
          {
            "searchSuggestionRenderer": {
              "suggestion": {
                "runs": [
                  {"text": "midnight "},
                  {"text": "city"}
                ]
              }
            }
          },
          {
            "searchSuggestionRenderer": {
              "suggestion": {
                "runs": [
                  {"text": "midnight city m83"}
                ]
              }
            }
          }
        ]
      }
    }
  ]
}
''';
      expect(
        YouTubeMusicService.parseMusicSuggestionsResponse(ytMusicJson),
        ['midnight city', 'midnight city m83'],
      );

      const googleJson = '["tere bin",["tere bin","tere bina","tere bin song"]]';
      expect(
        YouTubeMusicService.parseGoogleSuggestionsResponse(googleJson, limit: 2),
        ['tere bin', 'tere bina'],
      );
    });

    test('fetchSearchSuggestions falls back to Google suggest when YT Music fails', () async {
      final mockClient = MockClient((request) async {
        if (request.url.host == 'music.youtube.com') {
          return http.Response('error', 500);
        }
        if (request.url.host == 'suggestqueries.google.com') {
          return http.Response(
            jsonEncode([
              'downers',
              ['downers at dusk', 'downers at dusk talha anjum'],
            ]),
            200,
          );
        }
        return http.Response('not found', 404);
      });

      final yt = YouTubeMusicService(client: mockClient);
      expect(await yt.fetchSearchSuggestions(''), isEmpty);
      expect(
        await yt.fetchSearchSuggestions('https://open.spotify.com/playlist/123'),
        isEmpty,
      );
      expect(
        await yt.fetchSearchSuggestions('downers'),
        ['downers at dusk', 'downers at dusk talha anjum'],
      );
      yt.dispose();
    });

    test('rewrites GoogleVideo HEAD probes to GET Range requests in getAudioStreamCandidates', () async {
      var sawHeadToGoogleVideo = false;
      var sawRangeGetToGoogleVideo = false;

      final mockClient = MockClient((request) async {
        if (request.url.path.contains('/youtubei/v1/player')) {
          return http.Response(
            jsonEncode({
              'playabilityStatus': {'status': 'OK'},
              'streamingData': {
                'adaptiveFormats': [
                  {
                    'itag': 140,
                    'url': 'https://rr1---sn-test.googlevideo.com/videoplayback?id=123&c=ANDROID',
                    'mimeType': 'audio/mp4; codecs="mp4a.40.2"',
                    'bitrate': 129000,
                    'contentLength': '3456789',
                    'audioQuality': 'AUDIO_QUALITY_MEDIUM',
                  },
                ],
              },
            }),
            200,
            request: request,
          );
        }

        if (request.url.host.endsWith('googlevideo.com')) {
          if (request.method.toUpperCase() == 'HEAD') {
            sawHeadToGoogleVideo = true;
            return http.Response('', 403, request: request);
          }
          if (request.method.toUpperCase() == 'GET' &&
              request.headers['Range'] == 'bytes=0-0') {
            sawRangeGetToGoogleVideo = true;
            return http.Response.bytes(
              [0],
              206,
              request: request,
              headers: {'content-range': 'bytes 0-0/3456789'},
            );
          }
        }
        return http.Response('not found', 404, request: request);
      });

      final yt = YouTubeMusicService(client: mockClient);
      final streams = await yt.getAudioStreamCandidates(
        'dX3k_QDnzHE',
        qualityTier: AudioQualityTier.medium,
      );
      expect(sawHeadToGoogleVideo, isFalse);
      expect(sawRangeGetToGoogleVideo, isTrue);
      expect(streams, isNotEmpty);
      expect(streams.first.codecLabel, 'AAC');
      expect(streams.first.totalBytes, 3456789);
      yt.dispose();
    });

    test('detects Android AudioEffect initialization errors for fallback', () {
      final fxError = PlatformException(
        code: 'error',
        message:
            'Cannot initialize effect engine for type: 0bed4300-ddd6-11db-8f34-0002a5d5c51b Error: -3',
      );
      expect(AudioPlayerViewModel.isAndroidEffectInitError(fxError), isTrue);
      expect(
        AudioPlayerViewModel.isAndroidEffectInitError(
          StateError('Connection timed out'),
        ),
        isFalse,
      );
    });

    test('fetches visitorData and prioritizes verified VISIONOS stream over 403-blocked clients', () async {
      String? seenVisitorDataInPlayer;

      final mockClient = MockClient((request) async {
        if (request.url.path.contains('/youtubei/v1/visitor_id')) {
          return http.Response(
            jsonEncode({
              'responseContext': {'visitorData': 'test_visitor_123'},
            }),
            200,
            request: request,
          );
        }

        if (request.url.path.contains('/youtubei/v1/player')) {
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          final client = (body['context'] as Map<String, dynamic>)['client']
              as Map<String, dynamic>;
          final clientName = client['clientName'];
          if (clientName == 'VISIONOS') {
            seenVisitorDataInPlayer = client['visitorData'] as String?;
            if (seenVisitorDataInPlayer == 'test_visitor_123') {
              return http.Response(
                jsonEncode({
                  'playabilityStatus': {'status': 'OK'},
                  'streamingData': {
                    'adaptiveFormats': [
                      {
                        'itag': 251,
                        'url': 'https://rr1---sn-test.googlevideo.com/videoplayback?id=ok&c=VISIONOS',
                        'mimeType': 'audio/webm; codecs="opus"',
                        'bitrate': 143 * 1024,
                        'contentLength': '3456789',
                        'audioQuality': 'AUDIO_QUALITY_MEDIUM',
                      },
                    ],
                  },
                }),
                200,
                request: request,
              );
            }
          }
          return http.Response(
            jsonEncode({
              'playabilityStatus': {
                'status': 'LOGIN_REQUIRED',
                'reason': 'Sign in to confirm you are not a bot',
              },
            }),
            200,
            request: request,
          );
        }

        if (request.url.host.endsWith('googlevideo.com')) {
          final range = request.headers['Range'] ?? '';
          if (range == 'bytes=0-0' || range == 'bytes=1200000-1200000') {
            return http.Response.bytes(
              [0],
              206,
              request: request,
              headers: {'content-range': 'bytes 0-0/3456789'},
            );
          }
        }
        return http.Response('not found', 404, request: request);
      });

      final yt = YouTubeMusicService(client: mockClient);
      final streams = await yt.getAudioStreamCandidates(
        'dX3k_QDnzHE',
        qualityTier: AudioQualityTier.high,
      );
      expect(seenVisitorDataInPlayer, 'test_visitor_123');
      expect(streams, isNotEmpty);
      expect(streams.first.codecLabel, 'OPUS');
      expect(streams.first.bitrateKbps, 143);
      yt.dispose();
    });
  });

  group('Spotify Web Session TOTP & Pathfinder auto-sync', () {
    test('generates 6-digit TOTP codes deterministically', () {
      final c1 = SpotifyTotp.code(1797236227000);
      final c2 = SpotifyTotp.code(1797236227000);
      expect(c1.length, 6);
      expect(int.tryParse(c1), isNotNull);
      expect(c1, c2);
    });

    test('connectSpotifyWithSpDc exchanges tokens and syncs playlists & liked songs', () async {
      SharedPreferences.setMockInitialValues({'offbeat_onboarding_done': true});

      final mockClient = MockClient((request) async {
        final path = request.url.path;
        if (path == '/api/token') {
          expect(request.headers['Cookie'], contains('sp_dc=mock_sp_dc_cookie'));
          return http.Response(
            jsonEncode({
              'accessToken': 'web_access_token_123',
              'accessTokenExpirationTimestampMs':
                  DateTime.now().millisecondsSinceEpoch + 3600000,
              'isAnonymous': false,
            }),
            200,
          );
        }
        if (path == '/v1/clienttoken') {
          return http.Response(
            jsonEncode({
              'granted_token': {'token': 'web_client_token_456'},
            }),
            200,
          );
        }
        if (path == '/pathfinder/v2/query') {
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          final op = body['operationName'] as String?;
          if (op == 'profileAttributes') {
            return http.Response(
              jsonEncode({
                'data': {
                  'me': {
                    'profile': {'name': 'Test Listener', 'username': 'tester1'},
                  },
                },
              }),
              200,
            );
          }
          if (op == 'libraryV3') {
            return http.Response(
              jsonEncode({
                'data': {
                  'me': {
                    'libraryV3': {
                      'totalCount': 1,
                      'items': [
                        {
                          'item': {
                            '__typename': 'PlaylistResponseWrapper',
                            '_uri': 'spotify:playlist:pl_abc123',
                            'data': {
                              '__typename': 'Playlist',
                              'uri': 'spotify:playlist:pl_abc123',
                              'name': 'My Private Mix',
                            },
                          },
                        },
                      ],
                    },
                  },
                },
              }),
              200,
            );
          }
          if (op == 'fetchPlaylist') {
            return http.Response(
              jsonEncode({
                'data': {
                  'playlistV2': {
                    'name': 'My Private Mix',
                    'images': {
                      'items': [
                        {
                          'sources': [
                            {'url': 'https://i.scdn.co/image/cover1'},
                          ],
                        },
                      ],
                    },
                    'content': {
                      'totalCount': 1,
                      'items': [
                        {
                          'itemV2': {
                            '_uri': 'spotify:track:trk1',
                            'data': {
                              '__typename': 'Track',
                              'uri': 'spotify:track:trk1',
                              'name': 'Downers At Dusk',
                              'artists': {
                                'items': [
                                  {
                                    'profile': {'name': 'Talha Anjum'},
                                  },
                                ],
                              },
                              'albumOfTrack': {
                                'name': 'Open Letter',
                                'coverArt': {
                                  'sources': [
                                    {'url': 'https://i.scdn.co/image/trk1'},
                                  ],
                                },
                              },
                              'duration': {'totalMilliseconds': 254000},
                            },
                          },
                        },
                      ],
                    },
                  },
                },
              }),
              200,
            );
          }
          if (op == 'fetchLibraryTracks') {
            return http.Response(
              jsonEncode({
                'data': {
                  'me': {
                    'library': {
                      'tracks': {
                        'totalCount': 1,
                        'items': [
                          {
                            'track': {
                              '_uri': 'spotify:track:liked1',
                              'data': {
                                '__typename': 'Track',
                                'uri': 'spotify:track:liked1',
                                'name': 'Gumaan',
                                'artists': {
                                  'items': [
                                    {
                                      'profile': {'name': 'Young Stunners'},
                                    },
                                  ],
                                },
                                'albumOfTrack': {
                                  'name': 'Single',
                                  'coverArt': {'sources': []},
                                },
                                'duration': {'totalMilliseconds': 270000},
                              },
                            },
                          },
                        ],
                      },
                    },
                  },
                },
              }),
              200,
            );
          }
        }
        return http.Response('{}', 404);
      });

      final storage = LocalStorageService();
      final lib = LibraryViewModel(
        storage: storage,
        spotify: SpotifyImportService(client: mockClient),
        youtube: YouTubeMusicService(client: mockClient),
        lyrics: LyricsService(client: mockClient),
        cloudSync: CloudSyncService(),
      );
      await lib.initialize();

      final res = await lib.connectSpotifyWithSpDc('mock_sp_dc_cookie');
      expect(res.playlistsCount, 1);
      expect(res.likedCount, 1);
      expect(lib.isSpotifyConnected, isTrue);
      expect(lib.spotifySession?.displayName, 'Test Listener');
      expect(
        lib.playlists.any((p) => p.name == 'My Private Mix' && p.tracks.length == 1),
        isTrue,
      );
      expect(lib.likedTracks.any((t) => t.title == 'Gumaan'), isTrue);

      final savedSession = await storage.loadSpotifyWebSession();
      expect(savedSession?.spDc, 'mock_sp_dc_cookie');
      expect(savedSession?.accessToken, 'web_access_token_123');
    });

    test('fetches Spotify Home feed, Music category chips, New Releases, and Album details', () async {
      SharedPreferences.setMockInitialValues({'offbeat_onboarding_done': true});

      final mockClient = MockClient((request) async {
        final path = request.url.path;
        if (path == '/api/token') {
          return http.Response(
            jsonEncode({
              'accessToken': 'web_access_token_123',
              'accessTokenExpirationTimestampMs':
                  DateTime.now().millisecondsSinceEpoch + 3600000,
              'isAnonymous': false,
            }),
            200,
          );
        }
        if (path == '/v1/clienttoken') {
          return http.Response(
            jsonEncode({
              'granted_token': {'token': 'web_client_token_456'},
            }),
            200,
          );
        }
        if (path == '/pathfinder/v2/query') {
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          final op = body['operationName'] as String?;
          if (op == 'home') {
            return http.Response(
              jsonEncode({
                'data': {
                  'home': {
                    'greeting': {'transformedLabel': 'Good afternoon'},
                    'sectionContainer': {
                      'sections': {
                        'items': [
                          {
                            'uri': 'spotify:section:shortcuts',
                            'data': {
                              '__typename': 'HomeShortsSectionData',
                              'title': {'transformedLabel': 'Quick Picks'},
                            },
                            'sectionItems': {
                              'items': [
                                {
                                  'content': {
                                    '__typename': 'PlaylistResponseWrapper',
                                    'data': {
                                      'uri': 'spotify:playlist:daily1',
                                      'name': 'Daily Mix 1',
                                      'ownerV2': {
                                        'data': {'name': 'Spotify'},
                                      },
                                    },
                                  },
                                },
                              ],
                            },
                          },
                          {
                            'uri': 'spotify:section:made_for_you',
                            'data': {
                              '__typename': 'HomeGenericSectionData',
                              'title': {'transformedLabel': 'Made For You'},
                            },
                            'sectionItems': {
                              'items': [
                                {
                                  'content': {
                                    '__typename': 'ArtistResponseWrapper',
                                    'data': {
                                      'uri': 'spotify:artist:art1',
                                      'profile': {'name': 'Talha Anjum'},
                                    },
                                  },
                                },
                              ],
                            },
                          },
                        ],
                      },
                    },
                  },
                },
              }),
              200,
            );
          }
          if (op == 'browsePage') {
            return http.Response(
              jsonEncode({
                'data': {
                  'browse': {
                    'sections': {
                      'items': [
                        {
                          'data': {'__typename': 'BrowseGridSectionData'},
                          'sectionItems': {
                            'items': [
                              {
                                'uri': 'spotify:page:hiphop',
                                'content': {
                                  'data': {
                                    'data': {
                                      'cardRepresentation': {
                                        'title': {'transformedLabel': 'Hip-Hop'},
                                      },
                                    },
                                  },
                                },
                              },
                            ],
                          },
                        },
                      ],
                    },
                  },
                },
              }),
              200,
            );
          }
          if (op == 'queryWhatsNewFeed') {
            return http.Response(
              jsonEncode({
                'data': {
                  'whatsNewFeedItems': {
                    'items': [
                      {
                        'content': {
                          '__typename': 'AlbumResponseWrapper',
                          'data': {
                            'uri': 'spotify:album:alb1',
                            'name': 'Open Letter',
                            'artists': {
                              'items': [
                                {
                                  'profile': {'name': 'Talha Anjum'},
                                },
                              ],
                            },
                          },
                        },
                      },
                    ],
                  },
                },
              }),
              200,
            );
          }
          if (op == 'getAlbum') {
            return http.Response(
              jsonEncode({
                'data': {
                  'albumUnion': {
                    'name': 'Open Letter',
                    'artists': {
                      'items': [
                        {
                          'profile': {'name': 'Talha Anjum'},
                        },
                      ],
                    },
                    'date': {'year': 2023},
                    'tracksV2': {
                      'totalCount': 1,
                      'items': [
                        {
                          'track': {
                            'uri': 'spotify:track:trk99',
                            'name': 'Downers At Dusk',
                            'artists': {
                              'items': [
                                {
                                  'profile': {'name': 'Talha Anjum'},
                                },
                              ],
                            },
                            'duration': {'totalMilliseconds': 254000},
                          },
                        },
                      ],
                    },
                  },
                },
              }),
              200,
            );
          }
        }
        return http.Response('{}', 404);
      });

      final sp = SpotifyImportService(client: mockClient);
      const session = SpotifyWebSession(
        spDc: 'mock_sp_dc',
        accessToken: 'web_access_token_123',
        accessTokenExpiresAtMs: 4000000000000,
        clientToken: 'web_client_token_456',
      );
      final feed = await sp.fetchHomeFeed(session);
      expect(feed.greeting, 'Good afternoon');
      expect(feed.categories.map((c) => c.title).toList(), ['Hip-Hop']);
      expect(feed.shelves.length, 2);
      expect(feed.shelves.first.isCompact, isTrue);
      expect(feed.shelves.first.items.first.title, 'Daily Mix 1');
      expect(feed.newReleases.first.title, 'Open Letter');

      final album = await sp.fetchAlbumById(session, 'alb1');
      expect(album.title, 'Open Letter');
      expect(album.releaseYear, '2023');
      expect(album.tracks.first.title, 'Downers At Dusk');
    });

    test('searches Spotify catalog, fetches artist overview & flushes two-way like outbox', () async {
      SharedPreferences.setMockInitialValues({'offbeat_onboarding_done': true});
      final calledOps = <String>[];
      var addedLibraryUris = <String>[];

      final mockClient = MockClient((request) async {
        final path = request.url.path;
        if (path == '/api/token') {
          return http.Response(
            jsonEncode({
              'accessToken': 'web_access_token_123',
              'accessTokenExpirationTimestampMs':
                  DateTime.now().millisecondsSinceEpoch + 3600000,
              'isAnonymous': false,
            }),
            200,
          );
        }
        if (path == '/v1/clienttoken') {
          return http.Response(
            jsonEncode({
              'granted_token': {'token': 'web_client_token_456'},
            }),
            200,
          );
        }
        if (path == '/pathfinder/v2/query') {
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          final op = body['operationName'] as String?;
          if (op != null) calledOps.add(op);
          if (op == 'searchDesktop') {
            return http.Response(
              jsonEncode({
                'data': {
                  'searchV2': {
                    'tracksV2': {
                      'items': [
                        {
                          'item': {
                            '__typename': 'TrackResponseWrapper',
                            'data': {
                              '__typename': 'Track',
                              'uri': 'spotify:track:spsearch1',
                              'name': 'Agency',
                              'artists': {
                                'items': [
                                  {'profile': {'name': 'Talha Anjum'}},
                                ],
                              },
                              'albumOfTrack': {'name': 'Singles'},
                              'duration': {'totalMilliseconds': 210000},
                            },
                          },
                        },
                      ],
                    },
                    'albumsV2': {
                      'items': [
                        {
                          '__typename': 'AlbumResponseWrapper',
                          'data': {
                            'uri': 'spotify:album:alb99',
                            'name': 'Khanabadosh',
                            'artists': {
                              'items': [
                                {'profile': {'name': 'Jokhay'}},
                              ],
                            },
                          },
                        },
                      ],
                    },
                    'artists': {
                      'items': [
                        {
                          '__typename': 'ArtistResponseWrapper',
                          'data': {
                            'uri': 'spotify:artist:art99',
                            'profile': {'name': 'Talha Anjum'},
                          },
                        },
                      ],
                    },
                    'playlists': {'items': []},
                  },
                },
              }),
              200,
            );
          }
          if (op == 'queryArtistOverview') {
            return http.Response(
              jsonEncode({
                'data': {
                  'artistUnion': {
                    'profile': {'name': 'Talha Anjum'},
                    'relatedContent': {
                      'relatedArtists': {
                        'items': [
                          {
                            'uri': 'spotify:artist:rel1',
                            'profile': {'name': 'Talhah Yunus'},
                          },
                        ],
                      },
                    },
                    'discography': {
                      'topTracks': {'items': []},
                      'albums': {'items': []},
                    },
                  },
                },
              }),
              200,
            );
          }
          if (op == 'addToLibrary') {
            final vars = body['variables'] as Map<String, dynamic>;
            addedLibraryUris = ((vars['libraryItemUris'] as List?) ?? const [])
                .map((e) => e.toString())
                .toList();
            return http.Response(jsonEncode({'data': {}}), 200);
          }
          if (op == 'libraryV3' ||
              op == 'fetchLibraryTracks' ||
              op == 'profileAttributes') {
            return http.Response(
              jsonEncode({
                'data': {
                  'me': {
                    'profile': {'name': 'Tester', 'username': 'tester'},
                    'libraryV3': {'totalCount': 0, 'items': []},
                    'library': {'tracks': {'totalCount': 0, 'items': []}},
                  },
                },
              }),
              200,
            );
          }
        }
        return http.Response('{}', 404);
      });

      final sp = SpotifyImportService(client: mockClient);
      const session = SpotifyWebSession(
        spDc: 'mock_sp_dc',
        accessToken: 'web_access_token_123',
        accessTokenExpiresAtMs: 4000000000000,
        clientToken: 'web_client_token_456',
      );
      final search = await sp.searchSession(session, 'Agency');
      expect(search.tracks.first.title, 'Agency');
      expect(search.albums.first.title, 'Khanabadosh');
      expect(search.artists.first.title, 'Talha Anjum');

      final overview = await sp.fetchArtistOverview(session, 'art99');
      expect(overview?.relatedArtists.first.title, 'Talhah Yunus');

      // Test offline queued like + sync flush via LibraryViewModel.
      final storage = LocalStorageService();
      await storage.saveSpotifyWebSession(session);
      final lib = LibraryViewModel(
        storage: storage,
        spotify: sp,
        youtube: YouTubeMusicService(client: mockClient),
        lyrics: LyricsService(client: mockClient),
        cloudSync: CloudSyncService(),
      );
      await lib.initialize();
      while (lib.isSyncingSpotify) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      await lib.setOfflineMode(true);
      await lib.toggleLike(
        const Track(
          id: 'sp_spsearch1',
          title: 'Agency',
          artist: 'Talha Anjum',
          spotifyTrackId: 'spsearch1',
        ),
      );
      expect(lib.pendingSpotifyLikesCount, 1);

      await lib.setOfflineMode(false);
      await lib.syncSpotifyLibrary();
      expect(calledOps, contains('addToLibrary'));
      expect(addedLibraryUris, ['spotify:track:spsearch1']);
      expect(lib.pendingSpotifyLikesCount, 0);
    });
  });

  group('Multi-platform importers, TrackMatcher & Meld library helpers', () {
    test('detects Deezer, Apple Music, Tidal, and Amazon Music URLs & imports Deezer JSON', () async {
      expect(
        MultiPlatformImportService.detectSource(
          'https://www.deezer.com/playlist/12345',
        ),
        'Deezer',
      );
      expect(
        MultiPlatformImportService.detectSource(
          'https://music.apple.com/us/playlist/favorites/pl.u-12345',
        ),
        'Apple Music',
      );
      expect(
        MultiPlatformImportService.detectSource(
          'https://tidal.com/browse/playlist/abc-123',
        ),
        'Tidal',
      );
      expect(
        MultiPlatformImportService.detectSource(
          'https://music.amazon.com/albums/B08XYZ1234',
        ),
        'Amazon Music',
      );

      final mockClient = MockClient((request) async {
        if (request.url.toString() == 'https://api.deezer.com/playlist/777') {
          return http.Response(
            jsonEncode({'title': 'Deezer Chill', 'picture_xl': null}),
            200,
          );
        }
        if (request.url.toString() ==
            'https://api.deezer.com/playlist/777/tracks?limit=100') {
          return http.Response(
            jsonEncode({
              'data': [
                {
                  'id': 501,
                  'title': 'Midnight City',
                  'duration': 243,
                  'artist': {'name': 'M83'},
                  'album': {'title': 'Hurry Up'},
                },
              ],
            }),
            200,
          );
        }
        return http.Response('{}', 404);
      });

      final importer = MultiPlatformImportService(client: mockClient);
      final pl = await importer.importUrl('https://www.deezer.com/playlist/777');
      expect(pl.name, 'Deezer Chill');
      expect(pl.tracks.length, 1);
      expect(pl.tracks.first.title, 'Midnight City');
    });

    test('normalizes video noise & sorts/filters tracks cleanly', () async {
      expect(
        YouTubeMusicService.normalizeMatchText(
          'After Hours (Official Audio) [feat. Drake]',
        ),
        'after hours',
      );

      const tracks = [
        Track(
          id: '1',
          title: 'Zeta',
          artist: 'Beta',
          album: 'Alb2',
          durationSeconds: 300,
          addedAtIso: '2026-01-01T00:00:00Z',
        ),
        Track(
          id: '2',
          title: 'Alpha Song',
          artist: 'Artist A',
          album: 'Alb1',
          durationSeconds: 180,
          addedAtIso: '2026-06-01T00:00:00Z',
        ),
      ];

      expect(
        LibraryViewModel.arrangeTracks(tracks, sort: PlaylistTrackSort.title)
            .map((t) => t.id)
            .toList(),
        ['2', '1'],
      );
      expect(
        LibraryViewModel.arrangeTracks(tracks, sort: PlaylistTrackSort.duration)
            .map((t) => t.id)
            .toList(),
        ['2', '1'],
      );
      expect(
        LibraryViewModel.arrangeTracks(tracks, sort: PlaylistTrackSort.dateAdded)
            .map((t) => t.id)
            .toList(),
        ['2', '1'],
      );
      expect(
        LibraryViewModel.arrangeTracks(tracks, query: 'alpha')
            .map((t) => t.id)
            .toList(),
        ['2'],
      );

      SharedPreferences.setMockInitialValues({'offbeat_onboarding_done': true});
      final lib = LibraryViewModel(
        storage: LocalStorageService(),
        spotify: SpotifyImportService(client: MockClient((_) async => http.Response('{}', 404))),
        youtube: YouTubeMusicService(client: MockClient((_) async => http.Response('{}', 404))),
        lyrics: LyricsService(client: MockClient((_) async => http.Response('{}', 404))),
        cloudSync: CloudSyncService(),
      );
      await lib.initialize();
      const pinItem = SpotifyHomeCardItem(
        kind: SpotifyHomeItemKind.album,
        id: 'alb1',
        uri: 'spotify:album:alb1',
        title: 'Open Letter',
        subtitle: 'Talha Anjum',
      );
      await lib.toggleSpeedDialPin(pinItem);
      expect(lib.isSpeedDialPinned('alb1'), isTrue);
      await lib.toggleSpeedDialPin(pinItem);
      expect(lib.isSpeedDialPinned('alb1'), isFalse);
    });

    test('JSON backup export and restore preserves Spotify session, Speed Dial pins, and playlist sorts', () async {
      SharedPreferences.setMockInitialValues({'offbeat_onboarding_done': true});
      final storage = LocalStorageService();
      await storage.saveSpotifyWebSession(
        const SpotifyWebSession(
          spDc: 'AQDemoCookieValue',
          spT: 'DemoSpT',
          accountName: 'Raifa',
          accountUsername: 'raifa_id',
        ),
      );
      await storage.saveSpeedDialPins(const [
        SpotifyHomeCardItem(
          kind: SpotifyHomeItemKind.album,
          id: 'alb_pin',
          uri: 'spotify:album:alb_pin',
          title: 'Open Letter',
          subtitle: 'Talha Anjum',
        ),
      ]);
      await storage.savePlaylistSorts({'pl_1': 'title'});

      final exportedDefault = await storage.exportLibraryJson();
      final exportedDefaultMap =
          jsonDecode(exportedDefault) as Map<String, dynamic>;
      expect(exportedDefaultMap.containsKey('spotifySession'), isFalse);

      final exportedRaw = await storage.exportLibraryJson(
        includeSpotifySession: true,
      );

      SharedPreferences.setMockInitialValues({'offbeat_onboarding_done': true});
      final lib = LibraryViewModel(
        storage: LocalStorageService(),
        spotify: SpotifyImportService(
          client: MockClient((_) async => http.Response('{}', 404)),
        ),
        youtube: YouTubeMusicService(
          client: MockClient((_) async => http.Response('{}', 404)),
        ),
        lyrics: LyricsService(
          client: MockClient((_) async => http.Response('{}', 404)),
        ),
        cloudSync: CloudSyncService(),
      );
      await lib.initialize();
      await lib.restoreBackupJson(exportedRaw);

      expect(lib.isSpotifyConnected, isTrue);
      expect(lib.spotifySession?.displayName, 'Raifa');
      expect(lib.isSpeedDialPinned('alb_pin'), isTrue);
      expect(lib.getPlaylistSort('pl_1'), PlaylistTrackSort.title);
      expect(
        SpotifyLoopbackServer.desktopRedirectUri,
        'http://127.0.0.1:43821/spotify-callback',
      );
    });
  });

  group('YouTube Music playlist import (WEB_REMIX & lockupViewModel fallback)', () {
    test('extractPlaylistId handles YT Music URLs, browse/VL paths, and RD/OLAK IDs', () {
      expect(
        YouTubeMusicService.extractPlaylistId(
          'https://music.youtube.com/playlist?list=RDCLAK5uy_kmPRjHDECIcuVwnKsx2Ng7fyNgFKWNJFs&si=test',
        ),
        'RDCLAK5uy_kmPRjHDECIcuVwnKsx2Ng7fyNgFKWNJFs',
      );
      expect(
        YouTubeMusicService.extractPlaylistId(
          'https://music.youtube.com/browse/VLPLFgquLnL59alCl_2TQvOiD5Vgm1hCaGSI',
        ),
        'PLFgquLnL59alCl_2TQvOiD5Vgm1hCaGSI',
      );
      expect(
        YouTubeMusicService.extractPlaylistId(
          'music.youtube.com/playlist?list=OLAK5uy_k1234567890',
        ),
        'OLAK5uy_k1234567890',
      );
      expect(
        YouTubeMusicService.extractPlaylistId(
          'RDCLAK5uy_kmPRjHDECIcuVwnKsx2Ng7fyNgFKWNJFs',
        ),
        'RDCLAK5uy_kmPRjHDECIcuVwnKsx2Ng7fyNgFKWNJFs',
      );
    });

    test('imports playlist tracks and pagination via WEB_REMIX browse API', () async {
      final yt = YouTubeMusicService(
        client: MockClient((req) async {
          if (req.url.host == 'music.youtube.com' &&
              req.url.path.contains('/youtubei/v1/browse')) {
            final body = jsonDecode(req.body) as Map<String, dynamic>;
            if (body['browseId'] == 'VLRDCLAK5uy_testplaylist') {
              return http.Response(
                jsonEncode({
                  'contents': {
                    'twoColumnBrowseResultsRenderer': {
                      'tabs': [
                        {
                          'tabRenderer': {
                            'content': {
                              'sectionListRenderer': {
                                'contents': [
                                  {
                                    'musicResponsiveHeaderRenderer': {
                                      'title': {
                                        'runs': [
                                          {'text': 'The Hit List'}
                                        ]
                                      },
                                      'thumbnail': {
                                        'musicThumbnailRenderer': {
                                          'thumbnail': {
                                            'thumbnails': [
                                              {'url': 'https://img.example/cover.jpg'}
                                            ]
                                          }
                                        }
                                      },
                                    },
                                  },
                                ],
                              },
                            },
                          },
                        },
                      ],
                      'secondaryContents': {
                        'sectionListRenderer': {
                          'contents': [
                            {
                              'musicPlaylistShelfRenderer': {
                                'contents': [
                                  {
                                    'musicResponsiveListItemRenderer': {
                                      'playlistItemData': {'videoId': 'vid11111111'},
                                      'flexColumns': [
                                        {
                                          'musicResponsiveListItemFlexColumnRenderer': {
                                            'text': {
                                              'runs': [
                                                {'text': 'Man I Need'}
                                              ]
                                            },
                                          },
                                        },
                                        {
                                          'musicResponsiveListItemFlexColumnRenderer': {
                                            'text': {
                                              'runs': [
                                                {'text': 'Olivia Dean'}
                                              ]
                                            },
                                          },
                                        },
                                        {
                                          'musicResponsiveListItemFlexColumnRenderer': {
                                            'text': {
                                              'runs': [
                                                {'text': 'The Art of Loving'}
                                              ]
                                            },
                                          },
                                        },
                                      ],
                                      'fixedColumns': [
                                        {
                                          'musicResponsiveListItemFixedColumnRenderer': {
                                            'text': {
                                              'runs': [
                                                {'text': '3:22'}
                                              ]
                                            },
                                          },
                                        },
                                      ],
                                      'thumbnail': {
                                        'musicThumbnailRenderer': {
                                          'thumbnail': {
                                            'thumbnails': [
                                              {'url': 'https://img.example/t1.jpg'}
                                            ]
                                          }
                                        }
                                      },
                                    },
                                  },
                                  {
                                    'continuationItemRenderer': {
                                      'continuationEndpoint': {
                                        'continuationCommand': {'token': 'NEXT_PAGE_1'}
                                      },
                                    },
                                  },
                                ],
                              },
                            },
                          ],
                        },
                      },
                    },
                  },
                }),
                200,
              );
            }
            if (body['continuation'] == 'NEXT_PAGE_1') {
              return http.Response(
                jsonEncode({
                  'onResponseReceivedActions': [
                    {
                      'appendContinuationItemsAction': {
                        'continuationItems': [
                          {
                            'musicResponsiveListItemRenderer': {
                              'playlistItemData': {'videoId': 'vid22222222'},
                              'flexColumns': [
                                {
                                  'musicResponsiveListItemFlexColumnRenderer': {
                                    'text': {
                                      'runs': [
                                        {'text': 'BELLAKEO'}
                                      ]
                                    },
                                  },
                                },
                                {
                                  'musicResponsiveListItemFlexColumnRenderer': {
                                    'text': {
                                      'runs': [
                                        {'text': 'Peso Pluma'},
                                        {'text': ' & '},
                                        {'text': 'Anitta'},
                                      ]
                                    },
                                  },
                                },
                              ],
                              'fixedColumns': [
                                {
                                  'musicResponsiveListItemFixedColumnRenderer': {
                                    'text': {
                                      'runs': [
                                        {'text': '3:55'}
                                      ]
                                    },
                                  },
                                },
                              ],
                            },
                          },
                        ],
                      },
                    },
                  ],
                }),
                200,
              );
            }
          }
          return http.Response('Not Found', 404);
        }),
      );

      final result = await yt.importYouTubePlaylist(
        'https://music.youtube.com/playlist?list=RDCLAK5uy_testplaylist',
      );
      expect(result.title, 'The Hit List');
      expect(result.artworkUrl, 'https://img.example/cover.jpg');
      expect(result.tracks.length, 2);
      expect(result.tracks[0].title, 'Man I Need');
      expect(result.tracks[0].artist, 'Olivia Dean');
      expect(result.tracks[0].album, 'The Art of Loving');
      expect(result.tracks[0].durationSeconds, 202);
      expect(result.tracks[0].youtubeVideoId, 'vid11111111');
      expect(result.tracks[1].title, 'BELLAKEO');
      expect(result.tracks[1].artist, 'Peso Pluma & Anitta');
      expect(result.tracks[1].durationSeconds, 235);
      expect(result.tracks[1].youtubeVideoId, 'vid22222222');
      yt.dispose();
    });

    test('falls back to www.youtube.com lockupViewModel HTML parsing when WEB_REMIX fails', () async {
      final initialData = jsonEncode({
        'metadata': {
          'playlistMetadataRenderer': {'title': 'YouTube Web Mix'},
        },
        'contents': {
          'twoColumnBrowseResultsRenderer': {
            'tabs': [
              {
                'tabRenderer': {
                  'content': {
                    'sectionListRenderer': {
                      'contents': [
                        {
                          'itemSectionRenderer': {
                            'contents': [
                              {
                                'lockupViewModel': {
                                  'contentId': 'abc12345678',
                                  'contentImage': {
                                    'thumbnailViewModel': {
                                      'image': {
                                        'sources': [
                                          {'url': 'https://img.example/lockup.jpg'}
                                        ],
                                      },
                                      'overlays': [
                                        {
                                          'thumbnailBottomOverlayViewModel': {
                                            'badges': [
                                              {
                                                'thumbnailBadgeViewModel': {
                                                  'text': '4:10',
                                                },
                                              },
                                            ],
                                          },
                                        },
                                      ],
                                    },
                                  },
                                  'metadata': {
                                    'lockupMetadataViewModel': {
                                      'title': {'content': 'Night Song'},
                                      'metadata': {
                                        'contentMetadataViewModel': {
                                          'metadataRows': [
                                            {
                                              'metadataParts': [
                                                {
                                                  'text': {
                                                    'content': 'Artist Name - Topic'
                                                  },
                                                },
                                              ],
                                            },
                                          ],
                                        },
                                      },
                                    },
                                  },
                                },
                              },
                            ],
                          },
                        },
                      ],
                    },
                  },
                },
              },
            ],
          },
        },
      });

      final yt = YouTubeMusicService(
        client: MockClient((req) async {
          if (req.url.host == 'music.youtube.com') {
            return http.Response('{}', 500);
          }
          if (req.url.host == 'www.youtube.com' &&
              req.url.path == '/playlist') {
            return http.Response(
              '<html><script>var ytInitialData = $initialData;</script></html>',
              200,
            );
          }
          return http.Response('Not Found', 404);
        }),
      );

      final result = await yt.importYouTubePlaylist(
        'https://www.youtube.com/playlist?list=PLfallback12345678',
      );
      expect(result.title, 'YouTube Web Mix');
      expect(result.tracks.length, 1);
      expect(result.tracks.first.youtubeVideoId, 'abc12345678');
      expect(result.tracks.first.title, 'Night Song');
      expect(result.tracks.first.artist, 'Artist Name');
      expect(result.tracks.first.durationSeconds, 250);
      expect(result.tracks.first.artworkUrl, 'https://img.example/lockup.jpg');
      yt.dispose();
    });

    test('throws instead of returning an empty 0-track playlist when no songs resolve', () async {
      final yt = YouTubeMusicService(
        client: MockClient((_) async => http.Response('{}', 404)),
      );
      await expectLater(
        yt.importYouTubePlaylist(
          'https://music.youtube.com/playlist?list=PLempty1234567890',
        ),
        throwsStateError,
      );
      yt.dispose();
    });
  });

  group('Bugfix regressions: offline count & download retry', () {
    test('offlineCountForPlaylist counts downloaded tracks even when playlist entries are un-enriched', () async {
      const spTrack = Track(
        id: 'sp_track_1',
        title: 'Ambitionz Az A Ridah',
        artist: '2Pac',
        sourceType: TrackSourceType.ytStream,
      );
      const spTrack2 = Track(
        id: 'sp_track_2',
        title: 'Many Men',
        artist: '50 Cent',
        sourceType: TrackSourceType.ytStream,
      );
      final downloaded = spTrack.copyWith(
        localPath: '/docs/offbeat_downloads/sp_track_1.webm',
        sourceType: TrackSourceType.offline,
      );
      final playlist = OffbeatPlaylist(
        id: 'sp_pl_untouchable',
        name: 'Untouchable',
        origin: PlaylistOrigin.spotify,
        tracks: const [spTrack, spTrack2],
      );

      SharedPreferences.setMockInitialValues({
        'offbeat_onboarding_done': true,
        'offbeat_playlists': jsonEncode([playlist.toJson()]),
        'offbeat_downloaded_tracks': jsonEncode([downloaded.toJson()]),
      });

      final lib = LibraryViewModel(
        storage: LocalStorageService(),
        spotify: SpotifyImportService(),
        youtube: YouTubeMusicService(),
        lyrics: LyricsService(),
        cloudSync: CloudSyncService(),
      );
      await lib.initialize();

      // Raw model getter stays 0, while ViewModel live index reports 1.
      expect(playlist.offlineCount, 0);
      expect(lib.isTrackOffline('sp_track_1'), isTrue);
      expect(lib.isTrackOffline('sp_track_2'), isFalse);
      expect(lib.offlineCountForPlaylist(lib.playlists.first), 1);
      lib.dispose();
    });

    test('openDirectByteStream retries transient HTTP 403/429 with Range header fallback', () async {
      var calls = 0;
      final yt = YouTubeMusicService(
        client: MockClient((req) async {
          calls++;
          if (calls == 1) {
            return http.Response('forbidden', 403);
          }
          expect(req.headers['Range'], 'bytes=0-3');
          return http.Response.bytes([1, 2, 3, 4], 206);
        }),
      );

      final fakeInfo = AudioOnlyStreamInfo.fromJson({
        'videoId': {'value': 'dX3k_QDnzHE'},
        'tag': 251,
        'url': 'https://rr1.googlevideo.com/videoplayback?c=VISIONOS',
        'container': {'name': 'webm'},
        'size': {'totalBytes': 4},
        'bitrate': {'bitsPerSecond': 160000},
        'audioCodec': 'opus',
        'qualityLabel': 'audio',
        'fragments': <dynamic>[],
        'codec': 'audio/webm',
        'audioTrack': null,
      });

      final stream = ResolvedAudioStream(
        videoId: 'dX3k_QDnzHE',
        streamUrl: 'https://rr1.googlevideo.com/videoplayback?c=VISIONOS',
        codecLabel: 'OPUS',
        fileExtension: 'webm',
        bitrateKbps: 160,
        totalBytes: 4,
        streamInfo: fakeInfo,
      );

      final bytes = <int>[];
      await for (final chunk in yt.openDirectByteStream(stream)) {
        bytes.addAll(chunk);
      }

      expect(calls, 2);
      expect(bytes, [1, 2, 3, 4]);
      yt.dispose();
    });
  });

  group('Smart Playlists', () {
    test('parseLocally parses Roman Urdu rule prompt accurately', () {
      final parsed = SmartPlaylistRules.parseLocally(
        '30 din se nahi suna + liked + 4 minute se kam',
      );
      expect(parsed.rules.likedOnly, isTrue);
      expect(parsed.rules.notPlayedInDays, 30);
      expect(parsed.rules.maxDurationSeconds, 240);
      expect(parsed.rules.offlineOnly, isFalse);
    });

    test('evaluateSmartRules filters by liked, notPlayedInDays, and maxDurationSeconds', () async {
      const oldShortLiked = Track(
        id: 't_match',
        title: 'Short Gem',
        artist: 'Artist A',
        durationSeconds: 185,
      );
      const longLiked = Track(
        id: 't_long',
        title: 'Long Epic',
        artist: 'Artist A',
        durationSeconds: 360,
      );
      const recentShortLiked = Track(
        id: 't_recent',
        title: 'Just Played',
        artist: 'Artist B',
        durationSeconds: 180,
      );
      const unlikedShort = Track(
        id: 't_unliked',
        title: 'Not Liked',
        artist: 'Artist C',
        durationSeconds: 150,
      );

      final now = DateTime.now();
      final oldMs = now.subtract(const Duration(days: 45)).millisecondsSinceEpoch;
      final recentMs = now.subtract(const Duration(days: 2)).millisecondsSinceEpoch;

      SharedPreferences.setMockInitialValues({
        'offbeat_onboarding_done': true,
        'offbeat_playlists': jsonEncode([
          OffbeatPlaylist(
            id: 'pl_test',
            name: 'All',
            tracks: const [oldShortLiked, longLiked, recentShortLiked, unlikedShort],
          ).toJson(),
        ]),
        'offbeat_liked_ids': ['t_match', 't_long', 't_recent'],
        'offbeat_play_stats': jsonEncode({
          'totalSeconds': 600,
          'totalPlays': 3,
          'artistCounts': <String, int>{},
          'hourBuckets': <String, int>{},
          'trackCounts': {
            't_match': {'title': 'Short Gem', 'artist': 'Artist A', 'count': 2, 'lastPlayedMs': oldMs},
            't_recent': {'title': 'Just Played', 'artist': 'Artist B', 'count': 5, 'lastPlayedMs': recentMs},
          },
        }),
      });

      final lib = LibraryViewModel(
        storage: LocalStorageService(),
        spotify: SpotifyImportService(),
        youtube: YouTubeMusicService(),
        lyrics: LyricsService(),
        cloudSync: CloudSyncService(),
      );
      await lib.initialize();

      const rules = SmartPlaylistRules(
        likedOnly: true,
        notPlayedInDays: 30,
        maxDurationSeconds: 240,
      );
      final matches = lib.evaluateSmartRules(rules, nowOverride: now);
      expect(matches.map((t) => t.id).toList(), ['t_match']);
      lib.dispose();
    });
  });

  group('Track title cleaning & Speed Dial columns', () {
    test('cleans official/lyrics tags and matching artist prefix while keeping raw metadata', () {
      const t1 = Track(
        id: '1',
        title: 'HAVI, Samar Jafri - Hanju (Official Audio)',
        artist: 'HAVI and Samar Jafri',
      );
      expect(t1.displayTitle, 'Hanju');
      expect(t1.title, 'HAVI, Samar Jafri - Hanju (Official Audio)');

      expect(
        Track.cleanTitleForDisplay('Changes [Lyrics]', '2Pac'),
        'Changes',
      );
      expect(
        Track.cleanTitleForDisplay('M83 - Midnight City (Official Music Video)', 'M83'),
        'Midnight City',
      );
      expect(
        Track.cleanTitleForDisplay('Part 1 - Intro (Audio)', '2Pac'),
        'Part 1 - Intro',
      );
      expect(
        Track.cleanTitleForDisplay('2Pac - Changes', 'The Weeknd'),
        '2Pac - Changes',
      );
    });

    test('LyricsService queries LRCLIB with cleaned title', () async {
      Uri? captured;
      final client = MockClient((req) async {
        captured = req.url;
        return http.Response('[]', 200);
      });
      final service = LyricsService(client: client);
      await service.fetchLyrics(
        const Track(
          id: '1',
          title: 'HAVI, Samar Jafri - Hanju (Official Audio) [Lyrics]',
          artist: 'HAVI and Samar Jafri',
        ),
      );
      expect(captured?.queryParameters['track_name'], 'Hanju');
    });

    test('pickSpeedDialColumns avoids orphan single card in last desktop row', () {
      expect(pickSpeedDialColumns(itemCount: 4, width: 800, isDesktop: true), 4);
      expect(pickSpeedDialColumns(itemCount: 4, width: 600, isDesktop: true), 2);
      expect(pickSpeedDialColumns(itemCount: 5, width: 800, isDesktop: true), 3);
      expect(pickSpeedDialColumns(itemCount: 6, width: 800, isDesktop: true), 4);
      expect(pickSpeedDialColumns(itemCount: 7, width: 800, isDesktop: true), 4);
      expect(pickSpeedDialColumns(itemCount: 4, width: 320, isDesktop: false), 2);
    });
  });

  group('Cloud sync handoff merge', () {
    const mobileTrack = Track(
      id: 'trk_mobile',
      title: 'Laapata',
      artist: 'Jokhay, Talha Anjum',
    );
    const laptopTrack = Track(
      id: 'trk_laptop',
      title: 'Midnight City',
      artist: 'M83',
    );

    test('shouldUseLocalHandoff protects newer or remote handoff on idle device', () {
      final t1 = DateTime.utc(2026, 12, 24, 10, 0, 0);
      final t2 = DateTime.utc(2026, 12, 24, 10, 5, 0);
      final remote = SyncDeviceState(
        isConnected: true,
        lastSyncedAt: t2,
        handoffTrackId: mobileTrack.id,
        handoffTrackTitle: mobileTrack.title,
        handoffPositionSeconds: 100,
        handoffDeviceName: 'ANDROID',
      );

      expect(
        LibraryViewModel.shouldUseLocalHandoff(
          localTrack: null,
          localPlaybackAt: t2.add(const Duration(minutes: 1)),
          remoteState: remote,
        ),
        isFalse,
      );
      expect(
        LibraryViewModel.shouldUseLocalHandoff(
          localTrack: laptopTrack,
          localPlaybackAt: null,
          remoteState: remote,
        ),
        isFalse,
      );
      expect(
        LibraryViewModel.shouldUseLocalHandoff(
          localTrack: laptopTrack,
          localPlaybackAt: t1,
          remoteState: remote,
        ),
        isFalse,
      );
      expect(
        LibraryViewModel.shouldUseLocalHandoff(
          localTrack: laptopTrack,
          localPlaybackAt: t2.add(const Duration(seconds: 10)),
          remoteState: remote,
        ),
        isTrue,
      );
      expect(
        LibraryViewModel.shouldUseLocalHandoff(
          localTrack: laptopTrack,
          localPlaybackAt: null,
          remoteState: const SyncDeviceState(isConnected: true),
        ),
        isTrue,
      );
    });

    test('syncWithCloud pulls before pushing and preserves remote handoff when idle', () async {
      SharedPreferences.setMockInitialValues({});
      final remoteTime = DateTime.utc(2026, 12, 24, 12, 0, 0);
      final fakeCloud = _FakeCloudSyncService(
        remoteSnapshot: (
          playlists: const <OffbeatPlaylist>[],
          likedIds: <String>{mobileTrack.id},
          rematchedSources: const <String, String>{},
          syncState: SyncDeviceState(
            accountEmail: 'user@example.com',
            isConnected: true,
            lastSyncedAt: remoteTime,
            connectedDevices: const ['This Device', 'ANDROID'],
            handoffTrackId: mobileTrack.id,
            handoffTrackTitle: mobileTrack.title,
            handoffPositionSeconds: 95,
            handoffDeviceName: 'ANDROID',
          ),
        ),
      );
      final lib = LibraryViewModel(
        storage: LocalStorageService(),
        spotify: SpotifyImportService(client: MockClient((_) async => http.Response('{}', 200))),
        youtube: YouTubeMusicService(client: MockClient((_) async => http.Response('{}', 200))),
        lyrics: LyricsService(client: MockClient((_) async => http.Response('[]', 200))),
        cloudSync: fakeCloud,
      );
      await lib.syncWithCloud(
        currentTrack: laptopTrack,
        currentPositionSeconds: 12,
        localPlaybackAt: null,
      );

      expect(fakeCloud.events, ['pull', 'push']);
      expect(fakeCloud.lastPushedTrackId, mobileTrack.id);
      expect(fakeCloud.lastPushedTrackTitle, mobileTrack.title);
      expect(fakeCloud.lastPushedPositionSeconds, 95);
      expect(fakeCloud.lastPushedDeviceName, 'ANDROID');
      expect(lib.syncState.handoffTrackId, mobileTrack.id);
      expect(lib.syncState.handoffPositionSeconds, 95);
    });

    test('syncWithCloud pushes local handoff when local playback is newer than remote', () async {
      SharedPreferences.setMockInitialValues({});
      final remoteTime = DateTime.utc(2026, 12, 24, 12, 0, 0);
      final newerLocalTime = remoteTime.add(const Duration(minutes: 2));
      final fakeCloud = _FakeCloudSyncService(
        remoteSnapshot: (
          playlists: const <OffbeatPlaylist>[],
          likedIds: const <String>{},
          rematchedSources: const <String, String>{},
          syncState: SyncDeviceState(
            accountEmail: 'user@example.com',
            isConnected: true,
            lastSyncedAt: remoteTime,
            connectedDevices: const ['This Device', 'ANDROID'],
            handoffTrackId: mobileTrack.id,
            handoffTrackTitle: mobileTrack.title,
            handoffPositionSeconds: 95,
            handoffDeviceName: 'ANDROID',
          ),
        ),
      );
      final lib = LibraryViewModel(
        storage: LocalStorageService(),
        spotify: SpotifyImportService(client: MockClient((_) async => http.Response('{}', 200))),
        youtube: YouTubeMusicService(client: MockClient((_) async => http.Response('{}', 200))),
        lyrics: LyricsService(client: MockClient((_) async => http.Response('[]', 200))),
        cloudSync: fakeCloud,
      );
      await lib.syncWithCloud(
        currentTrack: laptopTrack,
        currentPositionSeconds: 140,
        localPlaybackAt: newerLocalTime,
      );

      expect(fakeCloud.events, ['pull', 'push']);
      expect(fakeCloud.lastPushedTrackId, laptopTrack.id);
      expect(fakeCloud.lastPushedPositionSeconds, 140);
      expect(lib.syncState.handoffTrackId, laptopTrack.id);
      expect(lib.syncState.handoffPositionSeconds, 140);
    });
  });

  group('Toyota reliability: YouTube recovery, stream integrity & error formatting', () {
    test('formatUserFriendlyError turns raw YouTube/network failures into clear messages', () {
      expect(
        YouTubeMusicService.formatUserFriendlyError(
          Exception("VideoUnplayableException: Video 'iv7lcUkFVSc' is unplayable. Streams are not available for this video."),
        ),
        contains('unavailable'),
      );
      expect(
        YouTubeMusicService.formatUserFriendlyError(
          Exception("LOGIN_REQUIRED: Sign in to confirm you're not a bot"),
        ),
        contains('temporarily blocked'),
      );
      expect(
        YouTubeMusicService.formatUserFriendlyError(Exception('TimeoutException after 15s')),
        contains('timed out'),
      );
      expect(
        YouTubeMusicService.formatUserFriendlyError(Exception('Download failed (HTTP 429)')),
        contains('rate-limiting'),
      );
      expect(
        YouTubeMusicService.formatUserFriendlyError(StateError('Incomplete download (1024 / 4096 bytes).')),
        contains('ended early'),
      );
    });

    test('buildVisionOsClient attaches matching User-Agent and visitorData headers', () {
      final client = YouTubeMusicService.buildVisionOsClient('vd_abc');
      expect(client.headers['User-Agent'], YouTubeMusicService.visionOsClientHeaders['User-Agent']);
      expect(client.headers['X-Goog-Visitor-Id'], 'vd_abc');
      expect(client.headers['X-YouTube-Client-Name'], '101');
    });

    test('getAudioStreamCandidates refreshes visitorData when VISIONOS returns 403-blocked streams', () async {
      var visitorCalls = 0;
      final seenVds = <String>[];

      final mockClient = MockClient((request) async {
        if (request.url.path.contains('/youtubei/v1/visitor_id')) {
          visitorCalls++;
          return http.Response(
            jsonEncode({
              'responseContext': {'visitorData': 'vd_$visitorCalls'},
            }),
            200,
            request: request,
          );
        }

        if (request.url.path.contains('/youtubei/v1/player')) {
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          final client = (body['context'] as Map<String, dynamic>)['client']
              as Map<String, dynamic>;
          if (client['clientName'] == 'VISIONOS') {
            final vd = (client['visitorData'] ?? '').toString();
            seenVds.add(vd);
            final idTag = vd == 'vd_1' ? 'bad' : 'good';
            return http.Response(
              jsonEncode({
                'playabilityStatus': {'status': 'OK'},
                'streamingData': {
                  'adaptiveFormats': [
                    {
                      'itag': 251,
                      'url': 'https://rr1---sn-test.googlevideo.com/videoplayback?id=$idTag&c=VISIONOS',
                      'mimeType': 'audio/webm; codecs="opus"',
                      'bitrate': 160 * 1024,
                      'contentLength': '3456789',
                      'audioQuality': 'AUDIO_QUALITY_MEDIUM',
                    },
                  ],
                },
              }),
              200,
              request: request,
            );
          }
          return http.Response(
            jsonEncode({
              'playabilityStatus': {'status': 'LOGIN_REQUIRED'},
            }),
            200,
            request: request,
          );
        }

        if (request.url.host.endsWith('googlevideo.com')) {
          final isBad = request.url.queryParameters['id'] == 'bad';
          if (isBad) {
            return http.Response('forbidden', 403, request: request);
          }
          return http.Response.bytes(
            [0],
            206,
            request: request,
            headers: {'content-range': 'bytes 0-0/3456789'},
          );
        }
        return http.Response('not found', 404, request: request);
      });

      final yt = YouTubeMusicService(client: mockClient);
      final streams = await yt.getAudioStreamCandidates(
        'iv7lcUkFVSc',
        qualityTier: AudioQualityTier.high,
      );
      expect(visitorCalls, greaterThanOrEqualTo(2));
      expect(seenVds, containsAll(['vd_1', 'vd_2']));
      expect(streams.first.streamUrl, contains('id=good'));
      yt.dispose();
    });

    test('openDirectByteStream rejects HTTP 200 full-body response on offset > 0 to avoid corruption', () async {
      final chunk1 = List<int>.filled(2 * 1024 * 1024, 7);
      final mockClient = MockClient((req) async {
        final rangeHdr = req.headers['Range'] ?? '';
        final rangeQ = req.url.queryParameters['range'] ?? '';
        if (rangeHdr.startsWith('bytes=0-') || rangeQ.startsWith('0-')) {
          return http.Response.bytes(chunk1, 206);
        }
        // Misbehaving proxy ignores Range and returns 200 on offset > 0.
        return http.Response.bytes(List<int>.filled(100, 9), 200);
      });

      final yt = YouTubeMusicService(client: mockClient);
      final fakeInfo = AudioOnlyStreamInfo.fromJson({
        'videoId': {'value': 'dX3k_QDnzHE'},
        'tag': 251,
        'url': 'https://rr1.googlevideo.com/videoplayback?c=VISIONOS',
        'container': {'name': 'webm'},
        'size': {'totalBytes': chunk1.length + 512},
        'bitrate': {'bitsPerSecond': 160000},
        'audioCodec': 'opus',
        'qualityLabel': 'audio',
        'fragments': <dynamic>[],
        'codec': 'audio/webm',
        'audioTrack': null,
      });
      final stream = ResolvedAudioStream(
        videoId: 'dX3k_QDnzHE',
        streamUrl: 'https://rr1.googlevideo.com/videoplayback?c=VISIONOS',
        codecLabel: 'OPUS',
        fileExtension: 'webm',
        bitrateKbps: 160,
        totalBytes: chunk1.length + 512,
        streamInfo: fakeInfo,
      );

      expect(
        () async {
          await for (final _ in yt.openDirectByteStream(stream)) {}
        },
        throwsA(isA<StateError>()),
      );
      yt.dispose();
    });

    test('parseYouTubeMusicSearchResponse extracts songs from WEB_REMIX search payload', () {
      final payload = {
        'contents': {
          'tabbedSearchResultsRenderer': {
            'tabs': [
              {
                'tabRenderer': {
                  'content': {
                    'sectionListRenderer': {
                      'contents': [
                        {
                          'musicShelfRenderer': {
                            'contents': [
                              {
                                'musicResponsiveListItemRenderer': {
                                  'playlistItemData': {'videoId': 'abc123XYZ99'},
                                  'flexColumns': [
                                    {
                                      'musicResponsiveListItemFlexColumnRenderer': {
                                        'text': {
                                          'runs': [
                                            {'text': 'O Re Piya'},
                                          ],
                                        },
                                      },
                                    },
                                    {
                                      'musicResponsiveListItemFlexColumnRenderer': {
                                        'text': {
                                          'runs': [
                                            {'text': 'Rahat Fateh Ali Khan • Aaja Nachle'},
                                          ],
                                        },
                                      },
                                    },
                                  ],
                                  'fixedColumns': [
                                    {
                                      'musicResponsiveListItemFixedColumnRenderer': {
                                        'text': {
                                          'runs': [
                                            {'text': '6:19'},
                                          ],
                                        },
                                      },
                                    },
                                  ],
                                },
                              },
                            ],
                          },
                        },
                      ],
                    },
                  },
                },
              },
            ],
          },
        },
      };

      final tracks = YouTubeMusicService.parseYouTubeMusicSearchResponse(payload);
      expect(tracks, hasLength(1));
      expect(tracks.first.youtubeVideoId, 'abc123XYZ99');
      expect(tracks.first.title, 'O Re Piya');
      expect(tracks.first.artist, 'Rahat Fateh Ali Khan');
      expect(tracks.first.durationSeconds, 379);
    });
  });
}

class _FakeCloudSyncService extends CloudSyncService {
  _FakeCloudSyncService({this.remoteSnapshot});

  @override
  bool get isInitialized => true;

  @override
  User? get currentUser => User(
        id: 'user-1',
        appMetadata: const {},
        userMetadata: const {},
        aud: 'authenticated',
        createdAt: '2026-01-01T00:00:00Z',
        email: 'user@example.com',
      );

  final ({
    List<OffbeatPlaylist> playlists,
    Set<String> likedIds,
    Map<String, String> rematchedSources,
    SyncDeviceState syncState,
  })? remoteSnapshot;

  final List<String> events = <String>[];
  String? lastPushedTrackId;
  String? lastPushedTrackTitle;
  int? lastPushedPositionSeconds;
  String? lastPushedDeviceName;

  @override
  Future<
      ({
        List<OffbeatPlaylist> playlists,
        Set<String> likedIds,
        Map<String, String> rematchedSources,
        SyncDeviceState syncState,
      })?> pullSnapshot() async {
    events.add('pull');
    return remoteSnapshot;
  }

  @override
  Future<void> pushSnapshot({
    required List<OffbeatPlaylist> playlists,
    required Set<String> likedIds,
    required Map<String, String> rematchedSources,
    required Track? handoffTrack,
    required int handoffPositionSeconds,
    required String deviceName,
    String? handoffTrackIdOverride,
    String? handoffTrackTitleOverride,
    String? handoffDeviceNameOverride,
    DateTime? updatedAt,
  }) async {
    events.add('push');
    lastPushedTrackId = handoffTrackIdOverride ?? handoffTrack?.id;
    lastPushedTrackTitle = handoffTrackTitleOverride ?? handoffTrack?.title;
    lastPushedPositionSeconds = handoffPositionSeconds;
    lastPushedDeviceName = handoffDeviceNameOverride ?? deviceName;
  }
}
