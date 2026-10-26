import 'dart:io';

import 'package:path_provider/path_provider.dart';

import 'tracker_store.dart';

/// One file pair per employee, in the app's private support directory (survives
/// restarts and is not reachable by other apps).
TrackerStore openTrackerStore(String key) => _FileStore(key);

class _FileStore implements TrackerStore {
  _FileStore(this.key);
  final String key;
  Directory? _dir;

  Future<File> _file(String name) async {
    _dir ??= await getApplicationSupportDirectory();
    final safe = key.replaceAll(RegExp(r'[^\w\-]'), '_');
    return File('${_dir!.path}/visit_tracker_${safe}_$name');
  }

  @override
  Future<List<String>> readOps() async {
    final f = await _file('ops.jsonl');
    if (!await f.exists()) return [];
    return (await f.readAsLines()).where((l) => l.trim().isNotEmpty).toList();
  }

  @override
  Future<void> appendOp(String line) async {
    final f = await _file('ops.jsonl');
    // flush: true so a sample is on disk before we move on (a dying battery should lose nothing).
    await f.writeAsString('$line\n', mode: FileMode.append, flush: true);
  }

  @override
  Future<void> writeOps(List<String> lines) async {
    final f = await _file('ops.jsonl');
    final tmp = File('${f.path}.tmp');
    await tmp.writeAsString(lines.isEmpty ? '' : '${lines.join('\n')}\n', flush: true);
    await tmp.rename(f.path); // swap, never a half-written queue
  }

  @override
  Future<String?> readState() async {
    final f = await _file('state.json');
    return await f.exists() ? f.readAsString() : null;
  }

  @override
  Future<void> writeState(String? json) async {
    final f = await _file('state.json');
    if (json == null) {
      if (await f.exists()) await f.delete();
    } else {
      final tmp = File('${f.path}.tmp');
      await tmp.writeAsString(json, flush: true);
      await tmp.rename(f.path);
    }
  }
}
