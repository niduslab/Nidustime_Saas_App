import 'loader.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../api/api_client.dart';
import '../api/json.dart';
import '../auth/auth_state.dart';
import '../nav/back.dart';
import 'liquid.dart';
import '../theme/glass.dart';
import 'save_file.dart';
import '../time/tenant_time.dart';
import '../../features/notifications/notifications.dart';

extension RefApi on WidgetRef {
  ApiClient get api => read(authProvider.notifier).client;
  Session get session => read(authProvider).session!;
}

/// App-wide feedback banner: floats above the bottom bar (a plain SnackBar sat
/// underneath it, so errors such as "Access denied" were never seen), with an
/// icon and a colour accent for errors.
void toast(BuildContext context, String msg, {bool error = false}) {
  final accent = error ? const Color(0xFFE5484D) : const Color(0xFF2E9E5B);
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(
      behavior: SnackBarBehavior.floating,
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 10),
      padding: EdgeInsets.zero,
      backgroundColor: Colors.transparent,
      elevation: 0,
      duration: Duration(seconds: error ? 6 : 3),
      content: LiquidSurface(
        shader: true,
        radius: 22,
        tint: accent,
        strength: 0.22,
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Container(
            width: 32,
            height: 32,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: accent.withValues(alpha: 0.16),
              border: Border.all(color: Colors.white.withValues(alpha: 0.95)),
            ),
            child: Icon(error ? Icons.error_rounded : Icons.check_circle_rounded, color: accent, size: 20),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
              Text(error ? 'Something went wrong' : 'Done', style: const TextStyle(color: Color(0xFF0F1633), fontWeight: FontWeight.w700, fontSize: 14)),
              const SizedBox(height: 2),
              Text(msg, style: const TextStyle(color: Color(0xFF51597A), fontSize: 13, height: 1.3)),
            ]),
          ),
        ]),
      ),
    ));
}

/// Page frame used by every module: title bar + body + optional floating action.
class ScreenFrame extends StatelessWidget {
  const ScreenFrame({super.key, required this.title, required this.child, this.action, this.bottom});
  final String title;
  final Widget child;
  final Widget? action;
  final PreferredSizeWidget? bottom;

  @override
  Widget build(BuildContext context) {
    return Stack(children: [
      Column(children: [
        // Outside a Scaffold the AppBar gets unbounded height; with a TabBar
        // that crashes layout, so give it its exact preferred height.
        SizedBox(height: kToolbarHeight + (bottom?.preferredSize.height ?? 0), child: AppBar(leading: const MenuButton(), title: Text(title), actions: const [NotificationBell()], bottom: bottom)),
        Expanded(child: child),
      ]),
      if (action != null) Positioned(right: 20, bottom: 100, child: action!),
    ]);
  }
}

Color statusColor(String s) {
  switch (s.toLowerCase()) {
    case 'approved':
    case 'present':
    case 'completed':
    case 'active':
      return const Color(0xFF2E9E5B);
    case 'pending':
    case 'late':
      return const Color(0xFFE09A1A);
    case 'rejected':
    case 'absent':
      return const Color(0xFFD64545);
    default:
      return const Color(0xFF7A869A);
  }
}

class StatusChip extends StatelessWidget {
  const StatusChip(this.status, {super.key});
  final String status;
  @override
  Widget build(BuildContext context) {
    final c = statusColor(status);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
      decoration: BoxDecoration(color: c.withValues(alpha: 0.15), borderRadius: BorderRadius.circular(20)),
      child: Text(status, style: TextStyle(color: c, fontSize: 12, fontWeight: FontWeight.w600)),
    );
  }
}

/// Extracts the row list from `{data:{data:[...],pagination}}`, `{data:[...]}`
/// or a bare list, and the last page if the server reports one.
({List<Map<String, dynamic>> rows, int? lastPage}) parsePage(dynamic res) {
  final d = unwrap(res);
  List rows;
  int? last;
  if (d is Map) {
    rows = asList(d['data']);
    final p = d['pagination'] ?? d['meta'] ?? d;
    if (p is Map) last = int.tryParse('${p['last_page'] ?? p['total_pages'] ?? ''}');
  } else {
    rows = asList(d);
  }
  return (rows: rows.map(asMap).toList(), lastPage: last);
}

class StatusFilter extends StatelessWidget {
  const StatusFilter({super.key, required this.value, required this.onChanged, this.statuses = const ['pending', 'approved', 'rejected']});
  final String? value;
  final ValueChanged<String?> onChanged;
  final List<String> statuses;
  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 44,
      child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 16), children: [
        for (final s in [null, ...statuses])
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: ChoiceChip(label: Text(s ?? 'All'), selected: value == s, onSelected: (_) => onChanged(s)),
          ),
      ]),
    );
  }
}

/// Generic paged request list (punch / leave / overtime / WFH).
class RequestList extends ConsumerStatefulWidget {
  const RequestList({
    super.key,
    required this.title,
    required this.path,
    required this.itemBuilder,
    this.onCreate,
    this.extraQuery,
    this.header,
    this.statusParam = 'status',
    this.statuses = const ['pending', 'approved', 'rejected'],
    this.statusValue = _same,
  });

  /// Filter chip values, and how a chip maps to the query value (e.g. the
  /// expense API wants capitalised statuses).
  final List<String> statuses;
  final String Function(String) statusValue;
  static String _same(String s) => s;
  final String title;
  final String Function(int employeeId) path;
  final Widget Function(BuildContext, Map<String, dynamic> row, Future<void> Function() reload) itemBuilder;

  /// Opens the create form; returns true when a record was created.
  final Future<bool> Function(BuildContext)? onCreate;
  final Map<String, dynamic> Function()? extraQuery;
  final Widget Function(BuildContext)? header;
  final String statusParam;

  @override
  ConsumerState<RequestList> createState() => _RequestListState();
}

class _RequestListState extends ConsumerState<RequestList> {
  final _rows = <Map<String, dynamic>>[];
  String? _status;
  int _page = 1;
  bool _more = true, _busy = false;
  String? _error;
  final _scroll = ScrollController();

  @override
  void initState() {
    super.initState();
    _scroll.addListener(() {
      if (_scroll.position.pixels > _scroll.position.maxScrollExtent - 300) _fetch();
    });
    _reload();
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _reload() async {
    _rows.clear();
    _page = 1;
    _more = true;
    _error = null;
    await _fetch();
  }

  Future<void> _fetch() async {
    if (_busy || !_more) return;
    setState(() => _busy = true);
    try {
      final id = ref.session.employeeId;
      if (id == null) throw ApiException('No employee record for this account');
      final res = await ref.api.get(widget.path(id), query: {
        'page': _page,
        'limit': 20,
        'per_page': 20,
        if (_status != null) widget.statusParam: widget.statusValue(_status!),
        ...?widget.extraQuery?.call(),
      });
      final p = parsePage(res);
      _rows.addAll(p.rows);
      _more = p.lastPage != null ? _page < p.lastPage! : p.rows.length >= 20;
      _page++;
    } catch (e) {
      _error = '$e';
      _more = false;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return ScreenFrame(
      title: widget.title,
      action: widget.onCreate == null
          ? null
          : FloatingActionButton.extended(
              onPressed: () async {
                if (await widget.onCreate!(context)) _reload();
              },
              icon: const Icon(Icons.add_rounded),
              label: const Text('New'),
            ),
      child: Column(children: [
        StatusFilter(value: _status, statuses: widget.statuses, onChanged: (s) {
          _status = s;
          _reload();
        }),
        if (widget.header != null) widget.header!(context),
        Expanded(
          child: RefreshIndicator(
            onRefresh: _reload,
            child: _error != null && _rows.isEmpty
                ? ListView(children: [
                    Padding(
                      padding: const EdgeInsets.all(24),
                      child: GlassCard(
                        child: Column(children: [
                          Text(_error!, textAlign: TextAlign.center),
                          const SizedBox(height: 12),
                          FilledButton(onPressed: _reload, child: const Text('Retry')),
                        ]),
                      ),
                    ),
                  ])
                : _rows.isEmpty && !_busy
                    ? ListView(children: const [Padding(padding: EdgeInsets.all(48), child: Center(child: Text('No requests yet')))])
                    : ListView.builder(
                        controller: _scroll,
                        padding: const EdgeInsets.fromLTRB(16, 8, 16, 160),
                        itemCount: _rows.length + (_busy ? 1 : 0),
                        itemBuilder: (c, i) => i >= _rows.length
                            ? const Padding(padding: EdgeInsets.all(16), child: Center(child: AppLoader()))
                            : Padding(padding: const EdgeInsets.only(bottom: 10), child: widget.itemBuilder(c, _rows[i], _reload)),
                      ),
          ),
        ),
      ]),
    );
  }
}

/// Bottom-sheet form shell with duplicate-submit protection.
Future<bool> showFormSheet(
  BuildContext context, {
  required String title,
  required List<Widget> Function(StateSetter) fields,
  required Future<void> Function() onSubmit,
  String submitLabel = 'Submit',
}) async {
  final ok = await showModalBottomSheet<bool>(
    useRootNavigator: true, // above the shell nav bar, not under it
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (ctx) {
      var busy = false;
      return StatefulBuilder(builder: (ctx, set) {
        return Padding(
          padding: EdgeInsets.fromLTRB(20, 0, 20, MediaQuery.of(ctx).viewInsets.bottom + 20),
          child: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(children: [
                Expanded(child: Text(title, style: Theme.of(ctx).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800))),
                IconButton(icon: const Icon(Icons.close_rounded), tooltip: 'Close', onPressed: () => Navigator.pop(ctx, false)),
              ]),
              const SizedBox(height: 8),
              ...fields(set).expand((w) => [w, const SizedBox(height: 12)]),
              FilledButton(
                onPressed: busy
                    ? null
                    : () async {
                        set(() => busy = true);
                        try {
                          await onSubmit();
                          if (ctx.mounted) Navigator.pop(ctx, true);
                        } catch (e) {
                          if (ctx.mounted) toast(ctx, '$e', error: true);
                          set(() => busy = false);
                        }
                      },
                child: busy ? const SizedBox(height: 18, width: 18, child: CircularProgressIndicator(strokeWidth: 2)) : Text(submitLabel),
              ),
            ]),
          ),
        );
      });
    },
  );
  return ok ?? false;
}

class DateField extends StatelessWidget {
  const DateField({super.key, required this.label, required this.value, required this.onChanged, this.first, this.last});
  final String label;
  final String? value;
  final ValueChanged<String> onChanged;
  final DateTime? first, last;

  @override
  Widget build(BuildContext context) {
    return TextField(
      readOnly: true,
      controller: TextEditingController(text: value ?? ''),
      decoration: InputDecoration(labelText: label, suffixIcon: const Icon(Icons.calendar_today_rounded, size: 18)),
      onTap: () async {
        final now = DateTime.now();
        final d = await showDatePicker(
          context: context,
          initialDate: DateTime.tryParse(value ?? '') ?? now,
          firstDate: first ?? DateTime(now.year - 1),
          lastDate: last ?? DateTime(now.year + 2),
        );
        if (d != null) onChanged(ymd(d));
      },
    );
  }
}

class TimeField extends StatelessWidget {
  const TimeField({super.key, required this.label, required this.value, required this.onChanged});
  final String label;
  final String? value;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    return TextField(
      readOnly: true,
      controller: TextEditingController(text: value ?? ''),
      decoration: InputDecoration(labelText: label, suffixIcon: const Icon(Icons.schedule_rounded, size: 18)),
      onTap: () async {
        final t = await showTimePicker(context: context, initialTime: TimeOfDay.now());
        if (t != null) onChanged('${two(t.hour)}:${two(t.minute)}');
      },
    );
  }
}

Future<bool> confirm(BuildContext context, String message, {String action = 'Confirm'}) async {
  final r = await showDialog<bool>(
    context: context,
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
          Text(message, style: const TextStyle(color: Color(0xFF0F1633), fontSize: 15.5, height: 1.35, fontWeight: FontWeight.w600)),
          const SizedBox(height: 14),
          Row(mainAxisAlignment: MainAxisAlignment.end, children: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Back')),
            const SizedBox(width: 6),
            FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(action)),
          ]),
        ]),
      ),
    ),
  );
  return r ?? false;
}

/// Downloads an authenticated file to the OS temp dir and opens it with the
/// system viewer. Never writes to shared storage or the gallery.
Future<void> openRemoteFile(WidgetRef ref, BuildContext context, String path, String filename) async {
  try {
    final bytes = await ref.api.bytes(path);
    final err = await saveAndOpenBytes(bytes, filename);
    if (err != null && context.mounted) toast(context, err, error: true);
  } catch (e) {
    if (context.mounted) toast(context, '$e', error: true);
  }
}

/// Top-left back button (kept under the old name so every page header uses it).
/// Goes to the previous page; the drawer stays reachable from the "Menu" tab.
class MenuButton extends StatelessWidget {
  const MenuButton({super.key});
  @override
  Widget build(BuildContext context) => IconButton(
        icon: const Icon(Icons.arrow_back_rounded),
        tooltip: 'Back',
        onPressed: () => navigateBack(context),
      );
}
