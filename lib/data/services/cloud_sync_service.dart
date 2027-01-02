import 'dart:convert';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../../domain/models/playlist.dart';
import '../../domain/models/sync_state.dart';
import '../../domain/models/track.dart';

/// Free-tier Supabase cross-device cloud sync for playlists, likes, rematches, and handoff.
class CloudSyncService {
  bool _initialized = false;
  String _activeUrl = '';
  String _activeAnonKey = '';

  bool get isInitialized => _initialized;

  Future<bool> initialize({
    required String supabaseUrl,
    required String anonKey,
  }) async {
    final url = supabaseUrl.trim();
    final key = anonKey.trim();
    if (url.isEmpty || key.isEmpty) return false;
    final parsed = Uri.tryParse(url);
    if (parsed == null || parsed.scheme != 'https' || parsed.host.isEmpty) {
      throw ArgumentError('Supabase URL must be a valid https:// URL.');
    }
    if (_initialized) {
      if (_activeUrl == url && _activeAnonKey == key) return true;
      throw StateError(
        'Restart the app to apply a new Supabase URL or Anon Key.',
      );
    }

    await Supabase.initialize(url: url, publishableKey: key);
    _initialized = true;
    _activeUrl = url;
    _activeAnonKey = key;
    return true;
  }

  User? get currentUser =>
      _initialized ? Supabase.instance.client.auth.currentUser : null;

  Future<String> signInOrSignUp({
    required String email,
    required String password,
    bool createAccountIfMissing = false,
  }) async {
    if (!_initialized) {
      throw StateError('Configure your free Supabase URL & Anon Key first.');
    }
    final auth = Supabase.instance.client.auth;
    try {
      final res = await auth.signInWithPassword(email: email, password: password);
      return res.user?.email ?? email;
    } on AuthException catch (e) {
      final msg = e.message.toLowerCase();
      final isInvalidCreds = msg.contains('invalid login credentials') ||
          msg.contains('user not found');
      if (createAccountIfMissing && isInvalidCreds) {
        final res = await auth.signUp(email: email, password: password);
        if (res.session == null && auth.currentUser == null) {
          throw StateError(
            'Account created! Confirm your email address before syncing.',
          );
        }
        return res.user?.email ?? email;
      }
      rethrow;
    }
  }

  Future<void> signOut() async {
    if (!_initialized) return;
    await Supabase.instance.client.auth.signOut();
  }

  /// Pushes lightweight metadata (playlists, likes, source rematches, handoff) to Supabase.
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
    final user = currentUser;
    if (user == null) {
      throw StateError('Sign in to sync across devices.');
    }

    final payload = {
      'user_id': user.id,
      'playlists_json': jsonEncode(playlists.map((p) => p.toJson()).toList()),
      'liked_ids': likedIds.toList(),
      'rematched_sources': rematchedSources,
      'handoff_track_id': handoffTrackIdOverride ?? handoffTrack?.id,
      'handoff_track_title': handoffTrackTitleOverride ?? handoffTrack?.title,
      'handoff_position_seconds': handoffPositionSeconds,
      'handoff_device_name': handoffDeviceNameOverride ?? deviceName,
      'updated_at': (updatedAt ?? DateTime.now()).toUtc().toIso8601String(),
    };

    await Supabase.instance.client
        .from('offbeat_sync_profiles')
        .upsert(payload, onConflict: 'user_id');
  }

  /// Updates only the playback handoff fields for an existing sync profile row.
  /// Returns `false` if no sync row exists yet for the current user.
  Future<bool> updateHandoff({
    required Track handoffTrack,
    required int handoffPositionSeconds,
    required String deviceName,
    DateTime? updatedAt,
  }) async {
    final user = currentUser;
    if (user == null) return false;

    final updated = await Supabase.instance.client
        .from('offbeat_sync_profiles')
        .update({
          'handoff_track_id': handoffTrack.id,
          'handoff_track_title': handoffTrack.title,
          'handoff_position_seconds': handoffPositionSeconds,
          'handoff_device_name': deviceName,
          'updated_at': (updatedAt ?? DateTime.now()).toUtc().toIso8601String(),
        })
        .eq('user_id', user.id)
        .select('user_id')
        .maybeSingle();

    return updated != null;
  }

  /// Pulls synced playlists, likes, rematches, and handoff state from Supabase.
  Future<
      ({
        List<OffbeatPlaylist> playlists,
        Set<String> likedIds,
        Map<String, String> rematchedSources,
        SyncDeviceState syncState,
      })?> pullSnapshot() async {
    final user = currentUser;
    if (user == null) return null;

    final data = await Supabase.instance.client
        .from('offbeat_sync_profiles')
        .select()
        .eq('user_id', user.id)
        .maybeSingle();

    if (data == null) return null;

    final rawPlaylists = data['playlists_json'];
    final playlists = <OffbeatPlaylist>[];
    if (rawPlaylists is String && rawPlaylists.isNotEmpty) {
      try {
        final decoded = jsonDecode(rawPlaylists);
        if (decoded is List) {
          for (final item in decoded) {
            if (item is Map) {
              try {
                playlists.add(
                  OffbeatPlaylist.fromJson(Map<String, dynamic>.from(item)),
                );
              } catch (_) {}
            }
          }
        }
      } catch (_) {}
    }

    final rawLiked = data['liked_ids'];
    final likedIds = rawLiked is List
        ? rawLiked.whereType<String>().toSet()
        : <String>{};

    final rawRematches = data['rematched_sources'];
    final rematches = <String, String>{};
    if (rawRematches is Map) {
      for (final entry in rawRematches.entries) {
        rematches[entry.key.toString()] = entry.value.toString();
      }
    }

    final handoffDevice = data['handoff_device_name'] is String
        ? data['handoff_device_name'] as String
        : null;
    final rawUpdated = data['updated_at'];
    final rawPos = data['handoff_position_seconds'];
    final syncState = SyncDeviceState(
      accountEmail: user.email,
      isConnected: true,
      lastSyncedAt: rawUpdated is String ? DateTime.tryParse(rawUpdated) : null,
      connectedDevices: {
        'This Device',
        if (handoffDevice != null && handoffDevice.isNotEmpty) handoffDevice,
      }.toList(),
      handoffTrackId: data['handoff_track_id'] is String
          ? data['handoff_track_id'] as String
          : null,
      handoffTrackTitle: data['handoff_track_title'] is String
          ? data['handoff_track_title'] as String
          : null,
      handoffPositionSeconds:
          rawPos is num ? rawPos.toInt().clamp(0, 86400) : 0,
      handoffDeviceName: handoffDevice,
    );

    return (
      playlists: playlists,
      likedIds: likedIds,
      rematchedSources: rematches,
      syncState: syncState,
    );
  }
}
