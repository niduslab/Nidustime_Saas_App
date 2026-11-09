import '../../core/ui/loader.dart';
import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:screen_protector/screen_protector.dart';

import '../../core/api/api_client.dart';
import '../../core/api/json.dart';
import '../../core/time/tenant_time.dart';
import '../../core/ui/kit.dart';
import 'activity_screens.dart';

/// Highest-sensitivity screen in the activity group: screenshots are blocked,
/// images are fetched as authenticated bytes, held in memory only, never
/// written to disk or shared, and dropped when the screen closes.
class ScreenshotsScreen extends StatelessWidget {
  const ScreenshotsScreen({super.key});
  @override
  Widget build(BuildContext context) => MonitoringGate(title: 'My Screenshots', builder: (_) => const _ShotsBody());
}

class _ShotsBody extends ConsumerStatefulWidget {
  const _ShotsBody();
  @override
  ConsumerState<_ShotsBody> createState() => _ShotsBodyState();
}

class _ShotsBodyState extends ConsumerState<_ShotsBody> {
  final _rows = <Map<String, dynamic>>[];
  final _cache = <String, Uint8List>{};
  int _days = 7, _page = 1, _inFlight = 0;
  bool _more = true, _busy = false;
  String? _error;
  final _waiting = <Completer<void>>[];
  final _scroll = ScrollController();

  @override
  void initState() {
    super.initState();
    ScreenProtector.protectDataLeakageOn();
    _scroll.addListener(() {
      if (_scroll.position.pixels > _scroll.position.maxScrollExtent - 400) _fetch();
    });
    _fetch();
  }

  @override
  void dispose() {
    ScreenProtector.protectDataLeakageOff();
    _cache.clear();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _reload() async {
    _rows.clear();
    _cache.clear();
    _page = 1;
    _more = true;
    _error = null;
    await _fetch();
  }

  Future<void> _fetch() async {
    if (_busy || !_more) return;
    setState(() => _busy = true);
    try {
      final res = await ref.api.get('monitor/screenshots', query: {...rangeQuery(ref, _days), 'page': _page});
      final p = parsePage(res);
      _rows.addAll(p.rows);
      _more = p.lastPage != null ? _page < p.lastPage! : p.rows.length >= 60;
      _page++;
    } catch (e) {
      _error = '$e';
      _more = false;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Max 4 concurrent image downloads, like the web client.
  Future<Uint8List> _image(int id, {bool thumb = false}) async {
    final key = '$id${thumb ? 't' : ''}';
    final hit = _cache[key];
    if (hit != null) return hit;
    while (_inFlight >= 4) {
      final c = Completer<void>();
      _waiting.add(c);
      await c.future;
    }
    _inFlight++;
    try {
      final bytes = Uint8List.fromList(await ref.api.bytes('monitor/screenshots/$id/file${thumb ? '?thumb=1' : ''}'));
      _cache[key] = bytes;
      return bytes;
    } finally {
      _inFlight--;
      if (_waiting.isNotEmpty) _waiting.removeAt(0).complete();
    }
  }

  @override
  Widget build(BuildContext context) {
    final byDay = <String, List<Map<String, dynamic>>>{};
    for (final r in _rows) {
      byDay.putIfAbsent(asStr(r['captured_at']).split(RegExp('[ T]')).first, () => []).add(r);
    }
    return Column(children: [
      RangeChips(days: _days, onChanged: (d) {
        _days = d;
        _reload();
      }),
      Expanded(
        child: _error != null && _rows.isEmpty
            ? Center(child: FilledButton(onPressed: _reload, child: Text('$_error\nRetry', textAlign: TextAlign.center)))
            : _rows.isEmpty && !_busy
                ? const Center(child: Text('No screenshots in this period'))
                : RefreshIndicator(
                    onRefresh: _reload,
                    child: ListView(controller: _scroll, padding: const EdgeInsets.fromLTRB(16, 4, 16, 120), children: [
                      for (final e in byDay.entries) ...[
                        Padding(padding: const EdgeInsets.symmetric(vertical: 8), child: Text(e.key, style: Theme.of(context).textTheme.titleSmall)),
                        GridView.builder(
                          shrinkWrap: true,
                          padding: EdgeInsets.zero, // else GridView adds the shell bottom-bar inset as a gap
                          physics: const NeverScrollableScrollPhysics(),
                          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 3, crossAxisSpacing: 6, mainAxisSpacing: 6, childAspectRatio: 1.4),
                          itemCount: e.value.length,
                          itemBuilder: (c, i) => _Thumb(shot: e.value[i], load: (id) => _image(id, thumb: true), onOpen: () => _open(e.value[i])),
                        ),
                      ],
                      if (_busy) const Padding(padding: EdgeInsets.all(16), child: Center(child: AppLoader())),
                    ]),
                  ),
      ),
    ]);
  }

  void _open(Map<String, dynamic> shot) {
    Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => _Viewer(shot: shot, load: (id) => _image(id), tz: ref.session),
    ));
  }
}

class _Thumb extends StatefulWidget {
  const _Thumb({required this.shot, required this.load, required this.onOpen});
  final Map<String, dynamic> shot;
  final Future<Uint8List> Function(int) load;
  final VoidCallback onOpen;
  @override
  State<_Thumb> createState() => _ThumbState();
}

class _ThumbState extends State<_Thumb> {
  late Future<Uint8List> _f = widget.load(asInt(widget.shot['id']));

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: widget.onOpen,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(10),
        child: FutureBuilder<Uint8List>(
          future: _f,
          builder: (c, snap) {
            if (snap.hasError) {
              final staged = snap.error is ApiException && (snap.error as ApiException).statusCode == 409;
              return InkWell(
                onTap: () => setState(() { _f = widget.load(asInt(widget.shot['id'])); }),
                child: ColoredBox(color: Colors.black12, child: Center(child: Icon(staged ? Icons.hourglass_top_rounded : Icons.refresh_rounded))),
              );
            }
            if (!snap.hasData) return const ColoredBox(color: Colors.black12);
            return Image.memory(snap.data!, fit: BoxFit.cover, gaplessPlayback: true);
          },
        ),
      ),
    );
  }
}

class _Viewer extends StatelessWidget {
  const _Viewer({required this.shot, required this.load, required this.tz});
  final Map<String, dynamic> shot;
  final Future<Uint8List> Function(int) load;
  final dynamic tz;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(hm(displayWall(asStr(shot['captured_at']), tz)))),
      body: Column(children: [
        Expanded(
          child: FutureBuilder<Uint8List>(
            future: load(asInt(shot['id'])),
            builder: (c, snap) {
              if (snap.hasError) return Center(child: Text('${snap.error}'));
              if (!snap.hasData) return const Center(child: AppLoader());
              return InteractiveViewer(child: Image.memory(snap.data!));
            },
          ),
        ),
        Padding(
          padding: const EdgeInsets.all(16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            if (asStr(shot['active_app']).isNotEmpty) Text(asStr(shot['active_app']), style: const TextStyle(fontWeight: FontWeight.w600)),
            if (asStr(shot['window_title']).isNotEmpty) Text(asStr(shot['window_title'])),
            if (shot['blurred'] == true) const Text('Blurred by company policy'),
          ]),
        ),
      ]),
    );
  }
}
