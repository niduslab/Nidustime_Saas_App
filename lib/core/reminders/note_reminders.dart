import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_ringtone_player/flutter_ringtone_player.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/data/latest_all.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import '../theme/glass.dart' show brand;
import '../ui/liquid.dart';

/// Root navigator, so a reminder can pop a dialog from anywhere.
final GlobalKey<NavigatorState> rootNavKey = GlobalKey<NavigatorState>();

/// How a reminder rings. Saved on the device; changing it re-arms pending reminders.
class ReminderSettings {
  const ReminderSettings({this.sound = 'alarm', this.vibrate = true, this.popup = true, this.repeat = false});

  /// 'alarm' | 'notification' | 'ringtone' | 'silent'
  final String sound;
  final bool vibrate;

  /// Heads-up popup (and full-screen on a locked phone where Android allows it).
  final bool popup;

  /// Keep ringing until dismissed.
  final bool repeat;

  ReminderSettings copyWith({String? sound, bool? vibrate, bool? popup, bool? repeat}) =>
      ReminderSettings(sound: sound ?? this.sound, vibrate: vibrate ?? this.vibrate, popup: popup ?? this.popup, repeat: repeat ?? this.repeat);

  static const soundLabels = {
    'alarm': 'Alarm tone',
    'notification': 'Notification tone',
    'ringtone': 'Phone ringtone',
    'silent': 'Silent (vibrate / popup only)',
  };

  static Future<ReminderSettings> load() async {
    try {
      final p = await SharedPreferences.getInstance();
      final s = p.getString('rem_sound') ?? 'alarm';
      return ReminderSettings(
        sound: soundLabels.containsKey(s) ? s : 'alarm',
        vibrate: p.getBool('rem_vibrate') ?? true,
        popup: p.getBool('rem_popup') ?? true,
        repeat: p.getBool('rem_repeat') ?? false,
      );
    } catch (_) {
      return const ReminderSettings();
    }
  }

  Future<void> save() async {
    final p = await SharedPreferences.getInstance();
    await p.setString('rem_sound', sound);
    await p.setBool('rem_vibrate', vibrate);
    await p.setBool('rem_popup', popup);
    await p.setBool('rem_repeat', repeat);
  }

  /// Plays the chosen tone through the app itself (alarm volume for the alarm
  /// tone), so it is audible even where a notification channel is muted by the
  /// phone's own app settings. 'silent' plays nothing.
  Future<void> playTone({bool loop = false}) async {
    final p = FlutterRingtonePlayer();
    switch (sound) {
      case 'alarm':
        await p.playAlarm(looping: loop, asAlarm: true);
      case 'ringtone':
        await p.playRingtone(looping: loop);
      case 'notification':
        await p.playNotification(looping: loop);
      default:
        break;
    }
  }

  static Future<void> stopTone() async {
    try {
      await FlutterRingtonePlayer().stop();
    } catch (_) {}
  }

  /// Android notification channels fix their sound once created, so every
  /// distinct sound/vibration/popup combination gets its own channel.
  NotificationDetails details() {
    final alarm = sound == 'alarm';
    final UriAndroidNotificationSound? uri = switch (sound) {
      'alarm' => const UriAndroidNotificationSound('content://settings/system/alarm_alert'),
      'ringtone' => const UriAndroidNotificationSound('content://settings/system/ringtone'),
      _ => null,
    };
    return NotificationDetails(
      android: AndroidNotificationDetails(
        'note_rem_${sound}_${vibrate ? 1 : 0}_${popup ? 1 : 0}',
        'Note reminders (${soundLabels[sound]})',
        channelDescription: 'Reminders you set on your notes',
        importance: popup ? Importance.max : Importance.high,
        priority: Priority.max,
        playSound: sound != 'silent',
        sound: uri,
        enableVibration: vibrate,
        vibrationPattern: vibrate ? Int64List.fromList([0, 600, 300, 600, 300, 600]) : null,
        audioAttributesUsage: alarm ? AudioAttributesUsage.alarm : (sound == 'ringtone' ? AudioAttributesUsage.notificationRingtone : AudioAttributesUsage.notification),
        category: AndroidNotificationCategory.alarm,
        fullScreenIntent: popup,
        visibility: NotificationVisibility.public,
        additionalFlags: repeat ? Int32List.fromList([4]) : null, // FLAG_INSISTENT
        styleInformation: const BigTextStyleInformation(''),
      ),
    );
  }
}

/// Device-local note reminders (the API has no reminder field): one scheduled
/// local notification per note, remembered in SharedPreferences by note key.
/// A reminder is an absolute moment, so the device timezone never matters.
class NoteReminders {
  NoteReminders._();

  static final _plugin = FlutterLocalNotificationsPlugin();
  static const _prefsKey = 'note_reminders_v1';
  static bool _ready = false;
  static final Map<String, Timer> _timers = {};

  static Future<void> init() async {
    if (_ready) return;
    tzdata.initializeTimeZones();
    try {
      await _plugin.initialize(
        settings: const InitializationSettings(android: AndroidInitializationSettings('@mipmap/ic_launcher')),
        onDidReceiveNotificationResponse: (r) => _openNotebook(),
      );
      _ready = true;
    } catch (e) {
      debugPrint('NoteReminders init failed: $e');
    }
    // App was closed and reopened: re-arm the in-app popups for what is still pending.
    (await _load()).forEach((k, v) {
      if (v is Map) {
        final at = DateTime.fromMillisecondsSinceEpoch((v['at'] as num).toInt());
        if (at.isAfter(DateTime.now())) _arm(k, at, '${v['title'] ?? ''}', '${v['body'] ?? ''}');
      }
    });
  }

  static int _idFor(String key) => key.hashCode & 0x7fffffff;

  static Future<Map<String, dynamic>> _load() async {
    try {
      final p = await SharedPreferences.getInstance();
      final raw = p.getString(_prefsKey);
      if (raw == null || raw.isEmpty) return {};
      return Map<String, dynamic>.from(jsonDecode(raw) as Map);
    } catch (_) {
      return {};
    }
  }

  static Future<void> _store(Map<String, dynamic> m) async {
    final p = await SharedPreferences.getInstance();
    await p.setString(_prefsKey, jsonEncode(m));
  }

  /// The pending reminder for [key], or null (also null once it has passed).
  static Future<DateTime?> get(String key) async => (await pending())[key];

  /// Keys that currently have a pending reminder.
  static Future<Map<String, DateTime>> pending() async {
    final now = DateTime.now();
    final out = <String, DateTime>{};
    (await _load()).forEach((k, v) {
      if (v is Map) {
        final at = DateTime.fromMillisecondsSinceEpoch((v['at'] as num).toInt());
        if (at.isAfter(now)) out[k] = at;
      }
    });
    return out;
  }

  /// Asks for the notification (and exact-alarm) permission. False when the user refuses.
  static Future<bool> ensurePermission() async {
    await init();
    final android = _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
    if (android == null) return true;
    final ok = await android.requestNotificationsPermission() ?? true;
    if (!ok) return false;
    if (await android.canScheduleExactNotifications() != true) {
      await android.requestExactAlarmsPermission();
    }
    return true;
  }

  /// Schedules (or replaces) the reminder for [key]. Returns false if it could not be scheduled.
  static Future<bool> schedule({required String key, required String title, required String body, required DateTime at}) async {
    if (!at.isAfter(DateTime.now())) return false;
    if (!await ensurePermission()) return false;
    final android = _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
    final exact = await android?.canScheduleExactNotifications() ?? true;
    final settings = await ReminderSettings.load();
    try {
      await _plugin.zonedSchedule(
        id: _idFor(key),
        title: title.isEmpty ? 'Note reminder' : title,
        body: body,
        scheduledDate: tz.TZDateTime.fromMillisecondsSinceEpoch(tz.UTC, at.millisecondsSinceEpoch),
        notificationDetails: settings.details(),
        androidScheduleMode: exact ? AndroidScheduleMode.exactAllowWhileIdle : AndroidScheduleMode.inexactAllowWhileIdle,
        payload: key,
      );
    } catch (e) {
      debugPrint('NoteReminders schedule failed: $e');
      return false;
    }
    final m = await _load();
    m[key] = {'at': at.millisecondsSinceEpoch, 'title': title, 'body': body};
    await _store(m);
    _arm(key, at, title, body);
    return true;
  }

  static Future<void> cancel(String key) async {
    await init();
    _timers.remove(key)?.cancel();
    try {
      await _plugin.cancel(id: _idFor(key));
    } catch (_) {}
    final m = await _load();
    if (m.remove(key) != null) await _store(m);
  }

  /// Re-arms every pending reminder, used after the ring settings change.
  static Future<void> rescheduleAll() async {
    final m = await _load();
    for (final e in m.entries) {
      final v = e.value;
      if (v is! Map) continue;
      final at = DateTime.fromMillisecondsSinceEpoch((v['at'] as num).toInt());
      if (at.isAfter(DateTime.now())) {
        await schedule(key: e.key, title: '${v['title'] ?? ''}', body: '${v['body'] ?? ''}', at: at);
      }
    }
  }

  /// Rings once, right now, with the saved settings.
  static Future<void> test() async {
    if (!await ensurePermission()) return;
    final s = await ReminderSettings.load();
    await _plugin.show(id: 987654, title: 'Note reminder', body: 'This is how your reminders will ring.', notificationDetails: s.details());
  }

  /// Plays the saved tone for a few seconds (settings preview).
  static Future<void> preview() async {
    final s = await ReminderSettings.load();
    await ReminderSettings.stopTone();
    await s.playTone();
    Timer(const Duration(seconds: 4), ReminderSettings.stopTone);
  }

  // ---- in-app popup when the app is open at the reminder time ----

  static void _arm(String key, DateTime at, String title, String body) {
    _timers.remove(key)?.cancel();
    final wait = at.difference(DateTime.now());
    if (wait.isNegative) return;
    _timers[key] = Timer(wait, () => _fireInApp(key, title, body));
  }

  static Future<void> _fireInApp(String key, String title, String body) async {
    _timers.remove(key);
    final m = await _load();
    if (m.remove(key) != null) await _store(m); // it has rung
    final ctx = rootNavKey.currentContext;
    if (ctx == null || !ctx.mounted) return;
    final settings = await ReminderSettings.load();
    // The app is open: the dialog and the tone below replace the system notification.
    try {
      await _plugin.cancel(id: _idFor(key));
    } catch (_) {}
    await settings.playTone(loop: settings.repeat);
    if (settings.vibrate) HapticFeedback.heavyImpact();
    if (!ctx.mounted) return;
    final open = await showDialog<bool>(
      context: ctx,
      barrierDismissible: false,
      barrierColor: const Color(0x66101533),
      builder: (c) => Dialog(
        backgroundColor: Colors.transparent,
        elevation: 0,
        insetPadding: const EdgeInsets.symmetric(horizontal: 28),
        child: LiquidSurface(
          shader: true,
          radius: 28,
          padding: const EdgeInsets.fromLTRB(22, 22, 16, 12),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(shape: BoxShape.circle, color: brand.withValues(alpha: 0.16)),
                child: const Icon(Icons.alarm_rounded, color: brand),
              ),
              const SizedBox(width: 12),
              const Expanded(child: Text('Note reminder', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: Color(0xFF6B7391)))),
            ]),
            const SizedBox(height: 12),
            Text(title.isEmpty ? 'Reminder' : title, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: Color(0xFF0F1633))),
            if (body.isNotEmpty) ...[
              const SizedBox(height: 6),
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 160),
                child: SingleChildScrollView(child: Text(body, style: const TextStyle(fontSize: 14.5, height: 1.35, color: Color(0xFF3A4260)))),
              ),
            ],
            const SizedBox(height: 14),
            Row(mainAxisAlignment: MainAxisAlignment.end, children: [
              TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Dismiss')),
              const SizedBox(width: 6),
              FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Open notes')),
            ]),
          ]),
        ),
      ),
    );
    await ReminderSettings.stopTone();
    if (open == true) _openNotebook();
  }

  static void _openNotebook() {
    final ctx = rootNavKey.currentContext;
    if (ctx != null && ctx.mounted) GoRouter.of(ctx).go('/notebook');
  }
}

/// Date then time picker; null when cancelled or the moment is not in the future.
Future<DateTime?> pickReminder(BuildContext context, {DateTime? initial}) async {
  final now = DateTime.now();
  final date = await showDatePicker(
    context: context,
    initialDate: initial != null && initial.isAfter(now) ? initial : now,
    firstDate: DateTime(now.year, now.month, now.day),
    lastDate: now.add(const Duration(days: 365 * 3)),
    helpText: 'Remind me on',
  );
  if (date == null || !context.mounted) return null;
  final time = await showTimePicker(
    context: context,
    initialTime: TimeOfDay.fromDateTime(initial ?? now.add(const Duration(hours: 1))),
    helpText: 'Remind me at',
  );
  if (time == null) return null;
  final at = DateTime(date.year, date.month, date.day, time.hour, time.minute);
  if (!at.isAfter(now) && context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Pick a time in the future')));
    return null;
  }
  return at;
}

String reminderLabel(DateTime at) {
  final n = DateTime.now();
  final today = DateTime(n.year, n.month, n.day);
  final d = DateTime(at.year, at.month, at.day);
  final days = d.difference(today).inDays;
  const mo = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  final h = at.hour % 12 == 0 ? 12 : at.hour % 12;
  final t = '$h:${at.minute.toString().padLeft(2, '0')} ${at.hour >= 12 ? 'PM' : 'AM'}';
  final day = days == 0 ? 'Today' : days == 1 ? 'Tomorrow' : '${mo[at.month - 1]} ${at.day}';
  return '$day, $t';
}
