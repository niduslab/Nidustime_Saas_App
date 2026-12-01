import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../auth/auth_state.dart';
import '../reminders/note_reminders.dart' show rootNavKey;

/// Android channel id; must match TimeFcmClient::channelId() on the backend,
/// otherwise Android drops the push into a silent "Miscellaneous" channel.
const _generalChannel = AndroidNotificationChannel(
  'nidustime_general',
  'NidusTime updates',
  description: 'Approvals, notices, meetings and other account updates',
  importance: Importance.high,
);

Future<void> initPushChannel() async {
  final android = FlutterLocalNotificationsPlugin()
      .resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
  await android?.createNotificationChannel(_generalChannel);
}

/// Background / terminated isolate. Pushes carry a `notification` block, so the
/// OS shows them itself; nothing to do here beyond keeping Firebase alive.
@pragma('vm:entry-point')
Future<void> timeBackgroundHandler(RemoteMessage m) async {
  if (Firebase.apps.isEmpty) await Firebase.initializeApp();
}

/// Push while the app is closed or in the background. The realtime socket
/// (LiveNotificationHost) already covers the foreground, so foreground
/// messages are not shown twice.
class PushService {
  PushService(this.ref);
  final Ref ref;

  String? _token;
  bool _started = false;
  Timer? _retry;
  final List<StreamSubscription<dynamic>> _subs = [];

  Future<void> start() async {
    if (_started || kIsWeb) return;
    try {
      if (Firebase.apps.isEmpty) await Firebase.initializeApp();
    } catch (e) {
      debugPrint('Push off: Firebase is not configured ($e)');
      return;
    }
    _started = true;
    final fm = FirebaseMessaging.instance;
    String? token;
    try {
      final perm = await fm.requestPermission();
      if (perm.authorizationStatus == AuthorizationStatus.denied) {
        _started = false;
        return;
      }
      // ignore: deprecated_member_use
      token = await fm.getToken();
    } catch (e) {
      debugPrint('Push: token fetch failed ($e)');
    }
    if (token == null) {
      _started = false;
      _retry?.cancel();
      _retry = Timer(const Duration(seconds: 30), () {
        if (ref.read(authProvider).session != null) start();
      });
      return;
    }
    await _register(token);
    _subs
      // ignore: deprecated_member_use
      ..add(fm.onTokenRefresh.listen(_register))
      ..add(FirebaseMessaging.onMessageOpenedApp.listen((_) => _open()));
    if (await fm.getInitialMessage() != null) _open();
  }

  /// Before sign-out (the token still works): server stops pushing to this phone.
  Future<void> stop() async {
    _retry?.cancel();
    for (final s in _subs) {
      await s.cancel();
    }
    _subs.clear();
    final token = _token;
    _token = null;
    _started = false;
    if (token == null) return;
    try {
      await ref.read(authProvider.notifier).client.request('DELETE', 'notifications/devices', body: {'token': token});
    } catch (_) {}
  }

  Future<void> _register(String token) async {
    _token = token;
    try {
      await ref.read(authProvider.notifier).client.post('notifications/devices', body: {
        'token': token,
        'platform': defaultTargetPlatform == TargetPlatform.iOS ? 'ios' : 'android',
      });
    } catch (e) {
      debugPrint('Push: device registration failed ($e)');
    }
  }

  /// Tapping a push opens the notification list.
  void _open() {
    final ctx = rootNavKey.currentContext;
    if (ctx != null) GoRouter.of(ctx).go('/notifications');
  }
}

final pushServiceProvider = Provider<PushService>((ref) => PushService(ref));
