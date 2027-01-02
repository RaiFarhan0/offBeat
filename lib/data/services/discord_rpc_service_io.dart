import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../../domain/models/track.dart';

/// Native WebSocket Discord Gateway Rich Presence client (Listening status).
class DiscordRpcService {
  static const String _gatewayUrl = 'wss://gateway.discord.gg/?v=10&encoding=json';

  WebSocket? _socket;
  StreamSubscription<dynamic>? _subscription;
  Timer? _heartbeatTimer;
  Timer? _reconnectTimer;
  Timer? _presenceDebounce;

  bool _enabled = false;
  String _token = '';
  bool _ready = false;
  bool _connecting = false;
  int _connectEpoch = 0;
  int _reconnectAttempts = 0;
  bool _awaitingHeartbeatAck = false;
  int? _seq;
  String? _lastError;
  DateTime? _lastSentAt;

  Track? _latestTrack;
  bool _latestPlaying = false;
  Duration _latestPosition = Duration.zero;
  Duration _latestDuration = Duration.zero;

  bool get isConnected => _ready && _socket != null;
  String? get lastError => _lastError;

  void updateConfig({
    required bool enabled,
    required String token,
  }) {
    final clean = token.trim();
    if (_enabled == enabled && _token == clean) return;
    _enabled = enabled;
    _token = clean;

    if (!_enabled || _token.isEmpty) {
      _disconnect();
      return;
    }
    _disconnect();
    unawaited(_connect());
  }

  void updatePresence({
    required Track? track,
    required bool isPlaying,
    required Duration position,
    required Duration duration,
  }) {
    _latestTrack = track;
    _latestPlaying = isPlaying;
    _latestPosition = position;
    _latestDuration = duration;

    if (!_enabled || _token.isEmpty) return;
    if (!_ready && !_connecting) {
      unawaited(_connect());
      return;
    }
    if (!_ready) return;

    _presenceDebounce?.cancel();
    final elapsedSinceLast = _lastSentAt == null
        ? const Duration(seconds: 10)
        : DateTime.now().difference(_lastSentAt!);
    final delay = elapsedSinceLast >= const Duration(seconds: 4)
        ? Duration.zero
        : const Duration(seconds: 4) - elapsedSinceLast;

    _presenceDebounce = Timer(delay, _sendLatestPresence);
  }

  Future<void> _connect() async {
    if (_connecting || _ready || !_enabled || _token.isEmpty) return;
    _reconnectTimer?.cancel();
    _connecting = true;
    final epoch = ++_connectEpoch;
    _lastError = null;
    try {
      final ws = await WebSocket.connect(_gatewayUrl)
          .timeout(const Duration(seconds: 12));
      if (!_enabled || epoch != _connectEpoch) {
        try {
          await ws.close();
        } catch (_) {}
        return;
      }
      _heartbeatTimer?.cancel();
      _subscription?.cancel();
      try {
        _socket?.close();
      } catch (_) {}
      _socket = ws;
      _ready = false;
      _awaitingHeartbeatAck = false;
      _subscription = ws.listen(
        _handleMessage,
        onError: (Object err) {
          if (epoch != _connectEpoch) return;
          _lastError = err.toString();
          _handleDisconnect(scheduleRetry: true);
        },
        onDone: () {
          if (epoch != _connectEpoch) return;
          final code = ws.closeCode;
          // Stop reconnecting forever on fatal auth / disallowed intent codes.
          const fatalCodes = {4004, 4010, 4011, 4012, 4013, 4014};
          if (code != null && fatalCodes.contains(code)) {
            _lastError = 'Discord closed connection (code $code). Check your token.';
            _handleDisconnect(scheduleRetry: false);
            return;
          }
          _handleDisconnect(scheduleRetry: true);
        },
      );
    } catch (e) {
      if (epoch == _connectEpoch) {
        _lastError = e.toString();
        _handleDisconnect(scheduleRetry: true);
      }
    } finally {
      if (epoch == _connectEpoch) {
        _connecting = false;
      }
    }
  }

  void _handleMessage(dynamic raw) {
    if (raw is! String) return;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) return;
      final op = (decoded['op'] as num?)?.toInt() ?? -1;
      final s = (decoded['s'] as num?)?.toInt();
      if (s != null) _seq = s;
      final t = decoded['t'] as String?;
      final d = decoded['d'];

      switch (op) {
        case 10: // HELLO
          final intervalMs = (d is Map<String, dynamic>)
              ? ((d['heartbeat_interval'] as num?)?.toInt() ?? 41250)
              : 41250;
          _startHeartbeat(intervalMs);
          _sendIdentify();
        case 11: // HEARTBEAT ACK
          _awaitingHeartbeatAck = false;
        case 1: // HEARTBEAT REQUEST
          _sendHeartbeat();
        case 0: // DISPATCH
          if (t == 'READY' || t == 'RESUMED') {
            _ready = true;
            _reconnectAttempts = 0;
            _lastError = null;
            _sendLatestPresence();
          }
        case 7: // RECONNECT
          _handleDisconnect(scheduleRetry: true);
        case 9: // INVALID_SESSION
          _seq = null;
          _handleDisconnect(scheduleRetry: true);
      }
    } catch (_) {}
  }

  void _startHeartbeat(int intervalMs) {
    _heartbeatTimer?.cancel();
    _awaitingHeartbeatAck = false;
    _heartbeatTimer = Timer.periodic(
      Duration(milliseconds: intervalMs.clamp(5000, 120000)),
      (_) {
        if (_awaitingHeartbeatAck) {
          _handleDisconnect(scheduleRetry: true);
          return;
        }
        _awaitingHeartbeatAck = true;
        _sendHeartbeat();
      },
    );
  }

  void _sendHeartbeat() {
    _sendFrame({'op': 1, 'd': _seq});
  }

  void _sendIdentify() {
    _sendFrame({
      'op': 2,
      'd': {
        'token': _token,
        'intents': 0,
        'properties': {
          'os': Platform.operatingSystem,
          'browser': 'offBeat',
          'device': 'offBeat',
        },
        'compress': false,
      },
    });
  }

  void _sendLatestPresence() {
    if (!_ready || _socket == null) return;
    final track = _latestTrack;
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    _lastSentAt = DateTime.now();

    if (track == null || !_latestPlaying) {
      _sendFrame({
        'op': 3,
        'd': {
          'since': nowMs,
          'activities': const <dynamic>[],
          'status': 'online',
          'afk': false,
        },
      });
      return;
    }

    String clamp128(String s) => s.length > 128 ? s.substring(0, 128) : s;
    final startMs = nowMs - _latestPosition.inMilliseconds;
    final endMs = _latestDuration > _latestPosition
        ? nowMs + (_latestDuration - _latestPosition).inMilliseconds
        : null;

    _sendFrame({
      'op': 3,
      'd': {
        'since': nowMs,
        'activities': [
          {
            'name': 'offBeat Music',
            'type': 2, // Listening
            'details': clamp128(track.displayTitle),
            'state': clamp128(track.artist),
            if (track.album.isNotEmpty)
              'assets': {'large_text': clamp128(track.album)},
            'timestamps': {
              'start': startMs,
              'end': ?endMs,
            },
          },
        ],
        'afk': false,
      },
    });
  }

  void _sendFrame(Map<String, dynamic> payload) {
    final ws = _socket;
    if (ws == null) return;
    try {
      ws.add(jsonEncode(payload));
    } catch (_) {
      _handleDisconnect(scheduleRetry: true);
    }
  }

  void _handleDisconnect({required bool scheduleRetry}) {
    _ready = false;
    _awaitingHeartbeatAck = false;
    _presenceDebounce?.cancel();
    _heartbeatTimer?.cancel();
    _heartbeatTimer = null;
    final sub = _subscription;
    _subscription = null;
    unawaited(sub?.cancel());
    final ws = _socket;
    _socket = null;
    if (ws != null) {
      try {
        unawaited(ws.close().catchError((_) {}));
      } catch (_) {}
    }

    if (scheduleRetry && _enabled && _token.isNotEmpty && _reconnectAttempts < 6) {
      final delaySec = (8 * (1 << _reconnectAttempts)).clamp(8, 120);
      _reconnectAttempts++;
      _reconnectTimer?.cancel();
      _reconnectTimer = Timer(Duration(seconds: delaySec), _connect);
    }
  }

  void _disconnect() {
    _connectEpoch++;
    _connecting = false;
    _seq = null;
    _reconnectAttempts = 0;
    _presenceDebounce?.cancel();
    _reconnectTimer?.cancel();
    _handleDisconnect(scheduleRetry: false);
  }

  void dispose() {
    _enabled = false;
    _disconnect();
  }
}
