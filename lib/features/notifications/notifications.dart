import '../../core/ui/loader.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/api/api_client.dart';
import '../../core/api/json.dart';
import '../../core/auth/auth_state.dart';
import '../../core/realtime/reverb_socket.dart';
import '../../core/theme/glass.dart';
import '../../core/ui/fx.dart' show kInk;
import '../../core/ui/kit.dart';
import '../../core/ui/liquid.dart';
import '../profile/profile.dart';

/// Flattens both shapes into one map: the REST list returns `formatted_data`
/// (payload merged at top level), the broadcast sends `{id, type, data:{...}}`.
Map<String, dynamic> normalizeNotification(Map<String, dynamic> n) {
  final inner = asMap(n['data']);
  return {...inner, ...n..remove('data')};
}

class NotificationsState {
  const NotificationsState({this.recent = const [], this.unread = 0, this.live = false, this.incoming, this.seq = 0});
  final List<Map<String, dynamic>> recent;
  final int unread;
  final bool live;

  /// Last notification pushed over the socket; [seq] bumps on each so
  /// listeners can show a banner exactly once.
  final Map<String, dynamic>? incoming;
  final int seq;

  NotificationsState copyWith({List<Map<String, dynamic>>? recent, int? unread, bool? live, Map<String, dynamic>? incoming, int? seq}) =>
      NotificationsState(
        recent: recent ?? this.recent,
        unread: unread ?? this.unread,
        live: live ?? this.live,
        incoming: incoming ?? this.incoming,
        seq: seq ?? this.seq,
      );
}

/// Owns the unread badge and the live connection. Realtime comes from the
/// Reverb channel `tenant.{tenantId}.user.{userId}.notifications` (event
/// `notification.sent`, same as web); while the socket is down it polls.
class NotificationsController extends StateNotifier<NotificationsState> {
  NotificationsController(this._session, this._api) : super(const NotificationsState()) {
    if (_session == null || _api == null) return;
    refresh();
    final s = _session;
    if (s.userId != null && s.tenantId != null) {
      _socket = ReverbSocket(
        baseUrl: s.baseUrl,
        api: _api,
        channel: 'tenant.${s.tenantId}.user.${s.userId}.notifications',
        onEvent: _onEvent,
        onConnectionChange: (v) {
          if (!mounted) return;
          state = state.copyWith(live: v);
          if (v) refresh(); // catch up on anything missed while offline
        },
      )..connect();
    }
    _poll = Timer.periodic(const Duration(seconds: 30), (_) {
      if (!state.live) refresh();
    });
    _lifecycle = AppLifecycleListener(onResume: refresh);
  }

  final Session? _session;
  final ApiClient? _api;
  ReverbSocket? _socket;
  Timer? _poll;
  AppLifecycleListener? _lifecycle;

  Future<void> refresh() async {
    final api = _api;
    if (api == null) return;
    try {
      final results = await Future.wait([api.get('notifications/unread-count'), api.get('notifications', query: {'limit': 10})]);
      if (!mounted) return;
      final count = results[0] is Map ? asInt((results[0] as Map)['count']) : 0;
      final rows = asList(unwrap(results[1])).map((e) => normalizeNotification(asMap(e))).toList();
      state = state.copyWith(unread: count, recent: rows);
    } catch (_) {
      // Badge is best effort; the screen surfaces errors itself.
    }
  }

  void _onEvent(String event, Map<String, dynamic> data) {
    if (event != 'notification.sent' || !mounted) return;
    final n = normalizeNotification(data);
    if (state.recent.any((r) => '${r['id']}' == '${n['id']}')) return;
    state = state.copyWith(
      recent: [n, ...state.recent].take(10).toList(),
      unread: state.unread + 1,
      incoming: n,
      seq: state.seq + 1,
    );
  }

  Future<void> markRead(Map<String, dynamic> n) async {
    if (n['read_at'] != null || _api == null) return;
    n['read_at'] = DateTime.now().toIso8601String();
    state = state.copyWith(unread: (state.unread - 1).clamp(0, 1 << 30));
    try {
      await _api.request('PATCH', 'notifications/${n['id']}/mark-read');
    } catch (_) {}
  }

  Future<void> markAllRead() async {
    if (_api == null) return;
    await _api.request('PATCH', 'notifications/mark-all-read');
    state = state.copyWith(unread: 0, recent: [for (final r in state.recent) {...r, 'read_at': r['read_at'] ?? DateTime.now().toIso8601String()}]);
  }

  @override
  void dispose() {
    _socket?.close();
    _poll?.cancel();
    _lifecycle?.dispose();
    super.dispose();
  }
}

final notificationsProvider = StateNotifierProvider<NotificationsController, NotificationsState>((ref) {
  // Rebuilt (old socket closed) whenever the signed-in session changes.
  final session = ref.watch(authProvider.select((a) => a.session));
  ApiClient? api;
  if (session != null) {
    try {
      api = ref.read(authProvider.notifier).client;
    } catch (_) {}
  }
  return NotificationsController(session, api);
});

/// Employee route for a notification type, mirroring web getNotificationPath
/// (employee branch). Null when the app has no matching screen.
String? notificationRoute(Map<String, dynamic> n) {
  final t = asStr(n['type']).toLowerCase();
  const map = [
    ('leave', '/leave-request'),
    ('punch', '/punch-request'),
    ('overtime', '/overtime-request'),
    ('wfh', '/work-from-home'),
    ('work_from_home', '/work-from-home'),
    ('meeting', '/meetings'),
    ('notice', '/notices'),
    ('announcement', '/notices'),
    ('attendance', '/attendance'),
    ('shift', '/attendance'),
    ('holiday', '/holidays'),
    ('payroll', '/payroll'),
    ('payslip', '/payroll'),
    ('document_request', '/document-requests'),
    ('asset', '/assets'),
    ('expense', '/expense-claims'),
    ('task', '/projects'),
    ('project', '/projects'),
  ];
  for (final (k, path) in map) {
    if (t.contains(k)) return path;
  }
  return null;
}

IconData _icon(Map<String, dynamic> n) {
  final t = asStr(n['type']).toLowerCase();
  if (t.contains('approved') || t.contains('resolved')) return Icons.check_circle_rounded;
  if (t.contains('rejected')) return Icons.cancel_rounded;
  if (t.contains('leave')) return Icons.beach_access_rounded;
  if (t.contains('punch') || t.contains('attendance') || t.contains('overtime')) return Icons.schedule_rounded;
  if (t.contains('meeting')) return Icons.video_call_rounded;
  if (t.contains('notice') || t.contains('announcement')) return Icons.campaign_rounded;
  if (t.contains('payroll')) return Icons.payments_rounded;
  if (t.contains('asset')) return Icons.inventory_2_rounded;
  if (t.contains('document')) return Icons.description_rounded;
  if (t.contains('birthday')) return Icons.cake_rounded;
  if (t.contains('incident')) return Icons.report_rounded;
  return Icons.notifications_rounded;
}

Color _tint(Map<String, dynamic> n) {
  final t = asStr(n['type']).toLowerCase();
  if (t.contains('approved') || t.contains('resolved')) return const Color(0xFF2E9E5B);
  if (t.contains('rejected')) return const Color(0xFFD64545);
  return brand;
}

/// Relative time from the real UTC `created_at` (not wall clock, so no tenant tz needed).
String timeAgo(dynamic createdAt) {
  final d = DateTime.tryParse(asStr(createdAt));
  if (d == null) return '';
  final s = DateTime.now().difference(d.toLocal()).inSeconds;
  if (s < 60) return 'just now';
  if (s < 3600) return '${s ~/ 60}m ago';
  if (s < 86400) return '${s ~/ 3600}h ago';
  if (s < 604800) return '${s ~/ 86400}d ago';
  return '${d.toLocal().year}-${_two(d.toLocal().month)}-${_two(d.toLocal().day)}';
}

String _two(int n) => n.toString().padLeft(2, '0');

void openNotification(BuildContext context, WidgetRef ref, Map<String, dynamic> n) {
  ref.read(notificationsProvider.notifier).markRead(n);
  final path = notificationRoute(n);
  if (path != null) context.go(path);
}

/// App-bar bell with unread badge; opens the notifications screen.
class NotificationBell extends ConsumerWidget {
  const NotificationBell({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final unread = ref.watch(notificationsProvider.select((s) => s.unread));
    return IconButton(
      tooltip: 'Notifications',
      onPressed: () => context.go('/notifications'),
      icon: Badge.count(
        count: unread,
        isLabelVisible: unread > 0,
        child: Icon(unread > 0 ? Icons.notifications_active_rounded : Icons.notifications_none_rounded),
      ),
    );
  }
}

/// Wraps the shell: shows an in-app banner for each live notification.
class LiveNotificationHost extends ConsumerWidget {
  const LiveNotificationHost({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.listen<int>(notificationsProvider.select((s) => s.seq), (_, _) {
      final n = ref.read(notificationsProvider).incoming;
      if (n == null) return;
      HapticFeedback.mediumImpact();
      final path = notificationRoute(n);
      final messenger = ScaffoldMessenger.of(context);
      final tint = _tint(n);
      final title = asStr(n['title']).isEmpty ? 'New notification' : asStr(n['title']);
      final message = asStr(n['message']);
      void open() {
        messenger.hideCurrentSnackBar();
        ref.read(notificationsProvider.notifier).markRead(n);
        GoRouter.of(context).go(path ?? '/notifications');
      }

      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(
          behavior: SnackBarBehavior.floating,
          margin: const EdgeInsets.fromLTRB(14, 0, 14, 10),
          duration: const Duration(seconds: 8),
          backgroundColor: Colors.transparent,
          elevation: 0,
          padding: EdgeInsets.zero,
          content: GestureDetector(
            onTap: open,
            child: LiquidSurface(
              shader: true,
              radius: 26,
              tint: tint,
              strength: 0.22,
              padding: const EdgeInsets.fromLTRB(14, 14, 8, 14),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(15),
                    color: tint.withValues(alpha: 0.18),
                    border: Border.all(color: Colors.white.withValues(alpha: 0.9), width: 1),
                  ),
                  child: Icon(_icon(n), color: tint, size: 24),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(title, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(color: kInk, fontWeight: FontWeight.w800, fontSize: 15.5, height: 1.2)),
                    if (message.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(message, maxLines: 3, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Color(0xFF3A4260), fontSize: 13, height: 1.3)),
                    ],
                    const SizedBox(height: 10),
                    FilledButton(
                      onPressed: open,
                      style: FilledButton.styleFrom(
                        backgroundColor: tint,
                        foregroundColor: Colors.white,
                        minimumSize: const Size(0, 34),
                        padding: const EdgeInsets.symmetric(horizontal: 18),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        textStyle: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13),
                      ),
                      child: const Text('View'),
                    ),
                  ]),
                ),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  tooltip: 'Dismiss',
                  onPressed: messenger.hideCurrentSnackBar,
                  icon: const Icon(Icons.close_rounded, size: 20, color: Color(0xFF5A6384)),
                ),
              ]),
            ),
          ),
        ));
    });
    // Admin can change the tenant timezone or this employee's own timezone at any
    // time; follow the profile so times switch without signing in again.
    ref.listen(profileProvider, (_, next) {
      final u = next.valueOrNull;
      if (u == null || u.isEmpty) return;
      ref.read(authProvider.notifier).applyTimezones(
            tenant: asStr(asMap(u['tenantSettings'])['timezone']),
            employee: asStr(asMap(u['employeeInfo'])['timezone']),
          );
    });
    // Keep the controller (and its socket) alive for the whole signed-in shell.
    ref.watch(notificationsProvider.select((s) => s.live));
    return child;
  }
}

/// Full list: All / Unread, paged, mark one or all read.
class NotificationsScreen extends ConsumerStatefulWidget {
  const NotificationsScreen({super.key});
  @override
  ConsumerState<NotificationsScreen> createState() => _NotificationsScreenState();
}

class _NotificationsScreenState extends ConsumerState<NotificationsScreen> {
  final _rows = <Map<String, dynamic>>[];
  bool _unreadOnly = false;
  bool _loading = true;
  bool _more = false;
  String? _error;
  int _page = 1;

  @override
  void initState() {
    super.initState();
    _load(reset: true);
  }

  Future<void> _load({bool reset = false}) async {
    if (reset) {
      _page = 1;
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      final res = await ref.api.get('notifications', query: {'page': _page, 'per_page': 20});
      final rows = asList(res is Map ? res['data'] : null).map((e) => normalizeNotification(asMap(e))).toList();
      final last = asInt(asMap(res is Map ? res['meta'] : null)['last_page']);
      if (!mounted) return;
      setState(() {
        if (reset) _rows.clear();
        _rows.addAll(rows);
        _more = _page < last;
        _loading = false;
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.message;
        _loading = false;
      });
    }
  }

  Future<void> _loadMore() async {
    _page++;
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final st = ref.watch(notificationsProvider);
    // A live arrival while this screen is open goes straight to the top.
    ref.listen<int>(notificationsProvider.select((s) => s.seq), (_, _) {
      final n = ref.read(notificationsProvider).incoming;
      if (n != null && !_rows.any((r) => '${r['id']}' == '${n['id']}')) setState(() => _rows.insert(0, n));
    });
    final rows = _unreadOnly ? _rows.where((r) => r['read_at'] == null).toList() : _rows;

    return LiquidBackdrop(
      child: ScreenFrame(
      title: 'Notifications',
      child: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 8, 4),
          child: Row(children: [
            _chip('All', !_unreadOnly, () => setState(() => _unreadOnly = false)),
            const SizedBox(width: 8),
            _chip('Unread (${st.unread})', _unreadOnly, () => setState(() => _unreadOnly = true)),
            const Spacer(),
            Tooltip(
              message: st.live ? 'Live' : 'Reconnecting, checking every 30s',
              child: Icon(Icons.circle, size: 10, color: st.live ? const Color(0xFF2E9E5B) : const Color(0xFFB0B7C3)),
            ),
            TextButton(
              onPressed: st.unread == 0
                  ? null
                  : () async {
                      try {
                        await ref.read(notificationsProvider.notifier).markAllRead();
                        final now = DateTime.now().toIso8601String();
                        setState(() {
                          for (final r in _rows) {
                            r['read_at'] ??= now;
                          }
                        });
                      } on ApiException catch (e) {
                        if (context.mounted) toast(context, e.message, error: true);
                      }
                    },
              child: const Text('Mark all read'),
            ),
          ]),
        ),
        Expanded(child: _body(rows)),
      ]),
      ),
    );
  }

  Widget _chip(String label, bool on, VoidCallback tap) => GestureDetector(
        onTap: tap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 220),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(20),
            color: on ? brand : Colors.white.withValues(alpha: 0.7),
            border: Border.all(color: Colors.white.withValues(alpha: 0.9)),
            boxShadow: on ? [BoxShadow(color: brand.withValues(alpha: 0.3), blurRadius: 12, offset: const Offset(0, 4))] : null,
          ),
          child: Text(label, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: on ? Colors.white : kInk)),
        ),
      );

  Widget _body(List<Map<String, dynamic>> rows) {
    if (_loading) return const Center(child: AppLoader());
    if (_error != null) {
      return Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text(_error!),
          TextButton(onPressed: () => _load(reset: true), child: const Text('Retry')),
        ]),
      );
    }
    return RefreshIndicator(
      onRefresh: () async {
        await _load(reset: true);
        await ref.read(notificationsProvider.notifier).refresh();
      },
      child: rows.isEmpty
          ? ListView(children: const [SizedBox(height: 120), Center(child: Text('No notifications'))])
          : ListView.separated(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 120),
              itemCount: rows.length + (_more && !_unreadOnly ? 1 : 0),
              separatorBuilder: (_, _) => const SizedBox(height: 6),
              itemBuilder: (context, i) {
                if (i == rows.length) {
                  return Center(child: TextButton(onPressed: _loadMore, child: const Text('Load more')));
                }
                return _tile(rows[i]);
              },
            ),
    );
  }

  Widget _tile(Map<String, dynamic> n) {
    final unread = n['read_at'] == null;
    final tint = _tint(n);
    return LiquidSurface(
      padding: EdgeInsets.zero,
      radius: 20,
      tint: tint,
      strength: unread ? 0.20 : 0.07,
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: () {
          setState(() {}); // reflect read state immediately
          openNotification(context, ref, n);
        },
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: tint.withValues(alpha: 0.16),
                border: Border.all(color: Colors.white.withValues(alpha: 0.95)),
              ),
              child: Icon(_icon(n), size: 18, color: tint),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Expanded(
                    child: Text(asStr(n['title']).isEmpty ? 'Notification' : asStr(n['title']),
                        maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontWeight: unread ? FontWeight.w700 : FontWeight.w500)),
                  ),
                  Text(timeAgo(n['created_at']), style: const TextStyle(fontSize: 11, color: Color(0xFF7A869A))),
                ]),
                if (asStr(n['message']).isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(asStr(n['message']), maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13, color: Color(0xFF5A6478))),
                ],
              ]),
            ),
            if (unread) ...[
              const SizedBox(width: 8),
              Padding(padding: const EdgeInsets.only(top: 6), child: Container(width: 8, height: 8, decoration: const BoxDecoration(color: brand, shape: BoxShape.circle))),
            ],
          ]),
        ),
      ),
    );
  }
}
