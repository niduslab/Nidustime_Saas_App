import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';
import 'package:path_provider/path_provider.dart';

const _maxBytes = 150 * 1024 * 1024;
const _keepBytes = 110 * 1024 * 1024;

Directory? _dir;
int _writes = 0;
final _shared = _CachingClient(http.Client());

/// HTTP client for the map: serves a tile from disk when it has it, otherwise
/// downloads it and keeps a copy. With no signal the tiles already seen still draw.
http.Client openTileClient() => _shared;

Future<Directory> _cacheDir() async {
  if (_dir != null) return _dir!;
  final base = await getApplicationSupportDirectory();
  final d = Directory('${base.path}/map_tiles');
  if (!await d.exists()) await d.create(recursive: true);
  return _dir = d;
}

// Same tile from any of the a-d hosts is one file.
String _key(Uri u) => u.path.replaceAll(RegExp(r'[^\w@.]'), '_');

class _CachingClient extends http.BaseClient {
  _CachingClient(this._inner);
  final http.Client _inner;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    if (request.method != 'GET') return _inner.send(request);
    File? file;
    try {
      file = File('${(await _cacheDir()).path}/${_key(request.url)}');
      if (await file.exists()) {
        final bytes = await file.readAsBytes();
        if (bytes.isNotEmpty) {
          return http.StreamedResponse(Stream.value(bytes), 200, contentLength: bytes.length, headers: {'content-type': 'image/png'}, request: request);
        }
      }
    } catch (_) {
      file = null;
    }
    final res = await _inner.send(request);
    final bytes = await res.stream.toBytes();
    if (res.statusCode == 200 && bytes.isNotEmpty && file != null) {
      unawaited(_store(file, bytes));
    }
    return http.StreamedResponse(Stream.value(bytes), res.statusCode, contentLength: bytes.length, headers: res.headers, request: request, reasonPhrase: res.reasonPhrase);
  }
}

Future<void> _store(File f, List<int> bytes) async {
  try {
    await f.writeAsBytes(bytes, flush: false);
    if (++_writes % 200 == 0) await _prune();
  } catch (_) {}
}

/// Keep the cache under the size cap by dropping the oldest tiles.
Future<void> _prune() async {
  try {
    final files = <File>[];
    var total = 0;
    await for (final e in (await _cacheDir()).list()) {
      if (e is File) {
        files.add(e);
        total += await e.length();
      }
    }
    if (total <= _maxBytes) return;
    files.sort((a, b) => a.lastModifiedSync().compareTo(b.lastModifiedSync()));
    for (final f in files) {
      if (total <= _keepBytes) break;
      total -= await f.length();
      await f.delete();
    }
  } catch (_) {}
}

final _done = <String>{};

/// Download the tiles around [center] (street level down to a wide view) so the map
/// still shows if the signal drops. Done once per area; quiet on any failure.
Future<void> prefetchTiles(LatLng center) async {
  final area = '${center.latitude.toStringAsFixed(2)},${center.longitude.toStringAsFixed(2)}';
  if (!_done.add(area)) return;
  try {
    final dir = await _cacheDir();
    // Small area only: OSM's tile policy forbids bulk downloads.
    for (var z = 14; z <= 17; z++) {
      final n = pow(2, z).toInt();
      final x0 = ((center.longitude + 180) / 360 * n).floor();
      final latRad = center.latitude * pi / 180;
      final y0 = ((1 - log(tan(latRad) + 1 / cos(latRad)) / pi) / 2 * n).floor();
      const r = 1;
      for (var x = x0 - r; x <= x0 + r; x++) {
        for (var y = y0 - r; y <= y0 + r; y++) {
          final url = Uri.parse('https://tile.openstreetmap.org/$z/$x/$y.png');
          if (await File('${dir.path}/${_key(url)}').exists()) continue;
          try {
            final res = await _shared.send(http.Request('GET', url)..headers['User-Agent'] = 'com.niduslab.nidustime');
            await res.stream.drain<void>();
          } catch (_) {
            _done.remove(area); // offline right now: try this area again later
            return;
          }
        }
      }
    }
  } catch (_) {}
}
