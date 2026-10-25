import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import '../api/api_client.dart';

/// Public Reverb app key of the production backend (same value the web app
/// ships as VITE_REVERB_APP_KEY; it is not a secret).
const reverbAppKey = 'w4yz0iz3m67pae49w6zd';

/// Minimal Pusher-protocol client for Laravel Reverb: one private channel,
/// authorised through the tenant `broadcasting/auth` route with the bearer
/// token, auto-reconnect with backoff. Mirrors what laravel-echo does on web.
class ReverbSocket {
  ReverbSocket({
    required this.baseUrl,
    required this.api,
    required this.channel,
    required this.onEvent,
    this.onConnectionChange,
  });

  final String baseUrl;
  final ApiClient api;

  /// Channel name without the `private-` prefix, e.g. `tenant.x.user.1.notifications`.
  final String channel;
  final void Function(String event, Map<String, dynamic> data) onEvent;
  final void Function(bool connected)? onConnectionChange;

  WebSocketChannel? _ws;
  StreamSubscription? _sub;
  Timer? _ping;
  Timer? _retry;
  int _attempt = 0;
  bool _closed = false;
  bool _connected = false;

  String get _url {
    final u = Uri.parse(baseUrl);
    final secure = u.scheme == 'https';
    return Uri(
      scheme: secure ? 'wss' : 'ws',
      host: u.host,
      port: u.hasPort ? u.port : (secure ? 443 : 80),
      path: '/app/$reverbAppKey',
      queryParameters: {'protocol': '7', 'client': 'nidustime-flutter', 'version': '1.0', 'flash': 'false'},
    ).toString();
  }

  void connect() {
    _closed = false;
    _open();
  }

  void _open() {
    if (_closed) return;
    try {
      final ws = WebSocketChannel.connect(Uri.parse(_url));
      _ws = ws;
      _sub = ws.stream.listen(_onMessage, onDone: _onDown, onError: (_) => _onDown(), cancelOnError: true);
    } catch (_) {
      _onDown();
    }
  }

  Future<void> _onMessage(dynamic raw) async {
    final msg = _decode(raw);
    final event = '${msg['event'] ?? ''}';
    switch (event) {
      case 'pusher:connection_established':
        final data = _decode(msg['data']);
        final timeout = int.tryParse('${data['activity_timeout'] ?? ''}') ?? 30;
        _ping?.cancel();
        _ping = Timer.periodic(Duration(seconds: timeout), (_) => _send('pusher:ping', {}));
        await _subscribe('${data['socket_id']}');
      case 'pusher:ping':
        _send('pusher:pong', {});
      case 'pusher_internal:subscription_succeeded':
        _attempt = 0;
        _setConnected(true);
      case 'pusher:error':
      case 'pusher:subscription_error':
        if (kDebugMode) debugPrint('REVERB $event ${msg['data']}');
      default:
        if (event.isNotEmpty && !event.startsWith('pusher') && msg['channel'] == 'private-$channel') {
          onEvent(event, _decode(msg['data']));
        }
    }
  }

  Future<void> _subscribe(String socketId) async {
    try {
      final res = await api.post('broadcasting/auth', body: {'socket_id': socketId, 'channel_name': 'private-$channel'});
      final auth = res is Map ? res['auth'] : null;
      if (auth == null) throw StateError('no auth signature');
      _send('pusher:subscribe', {'channel': 'private-$channel', 'auth': auth});
    } catch (e) {
      if (kDebugMode) debugPrint('REVERB auth failed: $e');
      _ws?.sink.close();
    }
  }

  void _send(String event, Map<String, dynamic> data) {
    try {
      _ws?.sink.add(jsonEncode({'event': event, 'data': data}));
    } catch (_) {}
  }

  void _onDown() {
    _ping?.cancel();
    _sub?.cancel();
    _ws = null;
    _setConnected(false);
    if (_closed) return;
    // 2s, 4s, 8s ... capped at 60s.
    final delay = Duration(seconds: (2 << _attempt.clamp(0, 5)).clamp(2, 60));
    _attempt++;
    _retry?.cancel();
    _retry = Timer(delay, _open);
  }

  void _setConnected(bool v) {
    if (_connected == v) return;
    _connected = v;
    onConnectionChange?.call(v);
  }

  void close() {
    _closed = true;
    _retry?.cancel();
    _ping?.cancel();
    _sub?.cancel();
    _ws?.sink.close();
    _ws = null;
    _setConnected(false);
  }

  static Map<String, dynamic> _decode(dynamic v) {
    if (v is Map) return Map<String, dynamic>.from(v);
    if (v is String && v.isNotEmpty) {
      try {
        final d = jsonDecode(v);
        if (d is Map) return Map<String, dynamic>.from(d);
      } catch (_) {}
    }
    return {};
  }
}
