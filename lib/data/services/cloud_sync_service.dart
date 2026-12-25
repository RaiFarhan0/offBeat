import 'dart:convert';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../../domain/models/playlist.dart';
import '../../domain/models/sync_state.dart';
import '../../domain/models/track.dart';

/// Free-tier Supabase cross-device cloud sync for playlists, likes, rematches, and handoff.
class CloudSyncService {
  bool _initialized = false;
  String _activeUrl = '';

  bool get isInitialized => _initialized;

  Future<bool> initialize({
    required String supabaseUrl,
    required String anonKey,
  }) async {
    final url = supabaseUrl.trim();
    final key = anonKey.trim();
    if (url.isEmpty || key.isEmpty) return false;
    if (_initialized && _activeUrl == url) return true;

    await Supabase.initialize(url: url, publishableKey: key);
    _initialized = true;
    _activeUrl = url;
    return true;
  }

  User? get currentUser =>
      _initialized ? Supabase.instance.client.auth.currentUser : null;

  Future<String> signInOrSignUp({
    required String email,
    required String password,
  }) async {
    if (!_initialized) {
      throw StateError('Configure your free Supabase URL & Anon Key first.');
    }
    final auth = Supabase.instance.client.auth;
    try {
      final res = await auth.signInWithPassword(email: email, password: password);
      return res.user?.email ?? email;
    } on AuthException {
      final res = await auth.signUp(email: email, password: password);
      return res.user?.email ?? email;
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

    final rawPlaylists = data['playlists_json'] as String? ?? '[]';
    final playlists = (jsonDecode(rawPlaylists) as List<dynamic>)
        .whereType<Map<String, dynamic>>()
        .map(OffbeatPlaylist.fromJson)
        .toList();

    final likedIds = (data['liked_ids'] as List<dynamic>? ?? const [])
        .map((e) => e.toString())
        .toSet();

    final rawRematches =
        data['rematched_sources'] as Map<String, dynamic>? ?? const {};
    final rematches = rawRematches.map((k, v) => MapEntry(k, v.toString()));

    final syncState = SyncDeviceState(
      accountEmail: user.email,
      isConnected: true,
      lastSyncedAt: DateTime.tryParse(data['updated_at'] as String? ?? ''),
      connectedDevices: {
        'This Device',
        if ((data['handoff_device_name'] as String?)?.isNotEmpty == true)
          data['handoff_device_name'] as String,
      }.toList(),
      handoffTrackId: data['handoff_track_id'] as String?,
      handoffTrackTitle: data['handoff_track_title'] as String?,
      handoffPositionSeconds:
          (data['handoff_position_seconds'] as num?)?.toInt() ?? 0,
      handoffDeviceName: data['handoff_device_name'] as String?,
    );

    return (
      playlists: playlists,
      likedIds: likedIds,
      rematchedSources: rematches,
      syncState: syncState,
    );
  }
}
