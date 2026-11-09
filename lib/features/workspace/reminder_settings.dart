import 'package:flutter/material.dart';

import '../../core/reminders/note_reminders.dart';
import '../../core/theme/glass.dart' show brand;
import '../../core/ui/fx.dart' show kInk, kMuted;

/// Bottom sheet to choose how note reminders ring (sound, vibration, popup, repeat).
Future<void> showReminderSettings(BuildContext context) => showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      barrierColor: const Color(0x55101533),
      builder: (_) => const _ReminderSettingsSheet(),
    );

class _ReminderSettingsSheet extends StatefulWidget {
  const _ReminderSettingsSheet();
  @override
  State<_ReminderSettingsSheet> createState() => _ReminderSettingsSheetState();
}

class _ReminderSettingsSheetState extends State<_ReminderSettingsSheet> {
  ReminderSettings? _s;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    ReminderSettings.load().then((v) => mounted ? setState(() => _s = v) : null);
  }

  /// Saves and re-arms pending reminders so they use the new sound.
  Future<void> _apply(ReminderSettings next) async {
    setState(() {
      _s = next;
      _saving = true;
    });
    await next.save();
    await NoteReminders.rescheduleAll();
    if (mounted) setState(() => _saving = false);
  }

  @override
  Widget build(BuildContext context) {
    final s = _s;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
      child: Container(
        padding: const EdgeInsets.fromLTRB(18, 16, 18, 14),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(28),
          boxShadow: [BoxShadow(color: const Color(0xFF1B2559).withValues(alpha: 0.18), blurRadius: 24, offset: const Offset(0, 8))],
        ),
        child: s == null
            ? const SizedBox(height: 120, child: Center(child: CircularProgressIndicator()))
            : SingleChildScrollView(
                child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    const Icon(Icons.alarm_rounded, color: brand),
                    const SizedBox(width: 8),
                    const Expanded(child: Text('Reminder alert', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: kInk))),
                    if (_saving) const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)),
                  ]),
                  const SizedBox(height: 4),
                  const Text('How a note reminder rings when its time comes.', style: TextStyle(color: kMuted, fontSize: 12.5)),
                  const SizedBox(height: 8),
                  RadioGroup<String>(
                    groupValue: s.sound,
                    onChanged: (v) => v == null ? null : _apply(s.copyWith(sound: v)),
                    child: Column(children: [
                      for (final e in ReminderSettings.soundLabels.entries)
                        RadioListTile<String>(
                          value: e.key,
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          activeColor: brand,
                          title: Text(e.value, style: const TextStyle(fontWeight: FontWeight.w600, color: kInk)),
                        ),
                    ]),
                  ),
                  const Divider(height: 8),
                  SwitchListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    value: s.vibrate,
                    activeThumbColor: brand,
                    title: const Text('Vibrate', style: TextStyle(fontWeight: FontWeight.w600, color: kInk)),
                    onChanged: (v) => _apply(s.copyWith(vibrate: v)),
                  ),
                  SwitchListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    value: s.popup,
                    activeThumbColor: brand,
                    title: const Text('Show popup', style: TextStyle(fontWeight: FontWeight.w600, color: kInk)),
                    subtitle: const Text('Pop over other apps, and on the lock screen'),
                    onChanged: (v) => _apply(s.copyWith(popup: v)),
                  ),
                  SwitchListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    value: s.repeat,
                    activeThumbColor: brand,
                    title: const Text('Keep ringing until dismissed', style: TextStyle(fontWeight: FontWeight.w600, color: kInk)),
                    onChanged: (v) => _apply(s.copyWith(repeat: v)),
                  ),
                  const SizedBox(height: 6),
                  Wrap(alignment: WrapAlignment.end, spacing: 8, children: [
                    OutlinedButton.icon(
                      onPressed: NoteReminders.preview,
                      icon: const Icon(Icons.volume_up_rounded),
                      label: const Text('Play tone'),
                    ),
                    OutlinedButton.icon(
                      onPressed: NoteReminders.test,
                      icon: const Icon(Icons.notifications_active_outlined),
                      label: const Text('Test notification'),
                    ),
                  ]),
                ]),
              ),
      ),
    );
  }
}
