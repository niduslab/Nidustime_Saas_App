import 'dart:convert';

// Durable storage for the visit tracker. On a phone the queue lives in a file
// in the app's private storage; in a browser (debug only) it falls back to
// shared preferences.
export 'tracker_store_io.dart' if (dart.library.js_interop) 'tracker_store_web.dart';

/// What the tracker persists: an append-only list of operations (start, samples, end)
/// waiting for the server, and one small state document describing the visit in progress.
abstract class TrackerStore {
  Future<List<String>> readOps();
  Future<void> appendOp(String line);
  Future<void> writeOps(List<String> lines);
  Future<String?> readState();
  Future<void> writeState(String? json);
}

/// Memory-only store, for tests.
class MemoryTrackerStore implements TrackerStore {
  final List<String> ops = [];
  String? state;

  @override
  Future<List<String>> readOps() async => List.of(ops);
  @override
  Future<void> appendOp(String line) async => ops.add(line);
  @override
  Future<void> writeOps(List<String> lines) async {
    ops
      ..clear()
      ..addAll(lines);
  }

  @override
  Future<String?> readState() async => state;
  @override
  Future<void> writeState(String? json) async => state = json;
}

String encodeOp(Map<String, dynamic> op) => jsonEncode(op);
