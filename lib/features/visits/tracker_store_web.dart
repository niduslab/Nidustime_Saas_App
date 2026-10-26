import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import 'tracker_store.dart';

/// Browser fallback (debug builds in Chrome). Real tracking happens on a phone.
TrackerStore openTrackerStore(String key) => _PrefsStore(key);

class _PrefsStore implements TrackerStore {
  _PrefsStore(this.key);
  final String key;

  String get _ops => 'visit_tracker_${key}_ops';
  String get _state => 'visit_tracker_${key}_state';

  @override
  Future<List<String>> readOps() async {
    final p = await SharedPreferences.getInstance();
    final raw = p.getString(_ops);
    return raw == null ? [] : (jsonDecode(raw) as List).cast<String>();
  }

  @override
  Future<void> appendOp(String line) async {
    final all = await readOps()
      ..add(line);
    await writeOps(all);
  }

  @override
  Future<void> writeOps(List<String> lines) async {
    final p = await SharedPreferences.getInstance();
    await p.setString(_ops, jsonEncode(lines));
  }

  @override
  Future<String?> readState() async => (await SharedPreferences.getInstance()).getString(_state);

  @override
  Future<void> writeState(String? json) async {
    final p = await SharedPreferences.getInstance();
    json == null ? await p.remove(_state) : await p.setString(_state, json);
  }
}
