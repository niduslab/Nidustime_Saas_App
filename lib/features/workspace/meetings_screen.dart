import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/api/json.dart';
import '../../core/auth/auth_state.dart';
import '../../core/theme/glass.dart';
import '../../core/time/tenant_time.dart';
import '../../core/ui/fx.dart';
import '../../core/ui/kit.dart';
import '../profile/profile.dart';

const _pageSize = 10;
const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
const _monthsLong = ['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October', 'November', 'December'];
const _days = ['Sunday', 'Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday'];
const _blue = Color(0xFF2563EB);

/// A meeting with its start already re-expressed in the viewer's timezone.
class _Mtg {
  _Mtg(this.raw, this.start, this.minutes);
  final Map<String, dynamic> raw;
  final DateTime start;
  final int minutes;

  DateTime get end => start.add(Duration(minutes: minutes));
  String get title => asStr(raw['title']);
  String get link => asStr(raw['meeting_link']);
  List<Map<String, dynamic>> get attendees => asList(raw['attendees']).map(asMap).toList();
  List<Map<String, dynamic>> get departments => asList(raw['departments']).map(asMap).toList();
}

/// Same behaviour as the web "My Meetings" page: your meetings (organiser,
/// attendee or invited department), upcoming / past tabs, a date-range filter,
/// stats, ten per page. Start times are stored as the tenant's wall clock and are
/// shown in the viewer's timezone (their override, else the tenant's).
class MeetingsScreen extends ConsumerStatefulWidget {
  const MeetingsScreen({super.key});
  @override
  ConsumerState<MeetingsScreen> createState() => _MeetingsScreenState();
}

class _MeetingsScreenState extends ConsumerState<MeetingsScreen> {
  late Future<List<Map<String, dynamic>>> _future = _load();
  bool _past = false;
  int _page = 1;
  DateTime? _from, _to;

  Future<List<Map<String, dynamic>>> _load() async {
    // view=employee limits to meetings I created, attend, or my department is invited to.
    final d = unwrap(await ref.api.get('meetings', query: {'view': 'employee', 'per_page': 100}));
    return (d is Map ? asList(d['data']) : asList(d)).map(asMap).toList();
  }

  Future<void> _reload() async {
    setState(() => _future = _load());
    await _future.catchError((_) => <Map<String, dynamic>>[]);
  }

  String _start(Map<String, dynamic> m) => asStr(m['start_time']).isNotEmpty ? asStr(m['start_time']) : '${asStr(m['date']).split('T').first} ${asStr(m['time'])}:00';

  @override
  Widget build(BuildContext context) {
    return ScreenFrame(
      title: 'My Meetings',
      child: AsyncBody<List<Map<String, dynamic>>>(
        future: _future,
        onRetry: _reload,
        builder: (context, all) {
          final s = ref.session;
          // The response carries the server's current zones; the login snapshot can lag behind a profile change.
          final tenantZ = all.isEmpty ? s.tenantTimezone : (asStr(all.first['tenant_timezone']).isNotEmpty ? asStr(all.first['tenant_timezone']) : s.tenantTimezone);
          final viewerZ = all.isEmpty ? (s.employeeTimezone ?? s.tenantTimezone) : (asStr(all.first['viewer_timezone']).isNotEmpty ? asStr(all.first['viewer_timezone']) : (s.employeeTimezone ?? tenantZ));
          final now = nowInZone(viewerZ);

          final list = <_Mtg>[
            for (final m in all)
              if (convertWall(_start(m), tenantZ, viewerZ) case final st?) _Mtg(m, st, asInt(m['duration']) == 0 ? 60 : asInt(m['duration'])),
          ];
          final upcoming = list.where((m) => !m.start.isBefore(now)).toList()..sort((a, b) => a.start.compareTo(b.start));
          final past = list.where((m) => m.start.isBefore(now)).toList()..sort((a, b) => b.start.compareTo(a.start));
          final todayCount = list.where((m) => m.start.year == now.year && m.start.month == now.month && m.start.day == now.day).length;

          var shown = _past ? past : upcoming;
          if (_from != null) shown = shown.where((m) => !m.start.isBefore(_from!)).toList();
          if (_to != null) shown = shown.where((m) => m.start.isBefore(DateTime(_to!.year, _to!.month, _to!.day + 1))).toList();
          final pages = (shown.length / _pageSize).ceil().clamp(1, 1 << 20);
          final page = _page.clamp(1, pages);
          final paged = shown.skip((page - 1) * _pageSize).take(_pageSize).toList();

          return RefreshIndicator(
            onRefresh: _reload,
            child: ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 120), children: [
              Row(children: [
                _stat(Icons.event_available_rounded, 'Upcoming', upcoming.length, const Color(0xFF2E9E5B)),
                const SizedBox(width: 10),
                _stat(Icons.today_rounded, "Today's", todayCount, _blue),
                const SizedBox(width: 10),
                _stat(Icons.groups_rounded, 'Total', list.length, const Color(0xFF6D5DF6)),
              ]),
              const SizedBox(height: 14),
              _tabs(upcoming.length, past.length),
              const SizedBox(height: 10),
              _filter(),
              const SizedBox(height: 14),
              if (list.isEmpty)
                _empty(Icons.event_busy_rounded, 'No meetings scheduled', "You don't have any meetings scheduled at the moment.")
              else if (paged.isEmpty)
                _empty(Icons.search_off_rounded, 'No matching meetings', 'Try a different tab or date range.')
              else ...[
                for (var i = 0; i < paged.length; i++)
                  FadeSlideIn(index: i.clamp(0, 6), child: Padding(padding: const EdgeInsets.only(bottom: 12), child: _card(paged[i], now))),
                if (pages > 1) Padding(padding: const EdgeInsets.only(top: 4), child: _Pager(page: page, pages: pages, onChange: (p) => setState(() => _page = p))),
              ],
            ]),
          );
        },
      ),
    );
  }

  // ------------------------------------------------------------- chrome

  Widget _stat(IconData icon, String label, int n, Color c) => Expanded(
        child: GlassPanel(
          radius: 16,
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 10),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Container(width: 30, height: 30, decoration: BoxDecoration(color: c.withValues(alpha: 0.13), borderRadius: BorderRadius.circular(10)), child: Icon(icon, size: 17, color: c)),
            const SizedBox(height: 8),
            Text('$n', style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: kInk, height: 1.1)),
            Text(label, style: const TextStyle(fontSize: 11.5, color: kMuted, fontWeight: FontWeight.w700)),
          ]),
        ),
      );

  Widget _tabs(int up, int pa) {
    Widget seg(String label, bool value) {
      final on = _past == value;
      return Expanded(
        child: Pressable(
          onTap: () => setState(() {
            _past = value;
            _page = 1;
          }),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 220),
            padding: const EdgeInsets.symmetric(vertical: 10),
            decoration: BoxDecoration(
              gradient: on ? const LinearGradient(colors: [Color(0xFF6D5DF6), Color(0xFF9A8BFF)]) : null,
              borderRadius: BorderRadius.circular(14),
              boxShadow: on ? [BoxShadow(color: const Color(0xFF6D5DF6).withValues(alpha: 0.3), blurRadius: 10, offset: const Offset(0, 4))] : null,
            ),
            child: Center(child: Text(label, style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13.5, color: on ? Colors.white : kMuted))),
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.8), border: Border.all(color: kTileBorder), borderRadius: BorderRadius.circular(18)),
      child: Row(children: [seg('Upcoming ($up)', false), seg('Past ($pa)', true)]),
    );
  }

  Widget _filter() {
    Future<void> pick(bool from) async {
      final now = DateTime.now();
      final d = await showDatePicker(
        context: context,
        initialDate: (from ? _from : _to) ?? now,
        firstDate: DateTime(now.year - 2),
        lastDate: DateTime(now.year + 3),
      );
      if (d != null) {
        setState(() {
          if (from) {
            _from = d;
          } else {
            _to = d;
          }
          _page = 1;
        });
      }
    }

    Widget chip(String label, DateTime? v, bool from) => Expanded(
          child: Pressable(
            onTap: () => pick(from),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(color: v == null ? Colors.white.withValues(alpha: 0.8) : const Color(0xFF6D5DF6).withValues(alpha: 0.10), border: Border.all(color: v == null ? kTileBorder : const Color(0xFF6D5DF6)), borderRadius: BorderRadius.circular(14)),
              child: Row(children: [
                Icon(Icons.calendar_today_rounded, size: 15, color: v == null ? kMuted : const Color(0xFF6D5DF6)),
                const SizedBox(width: 8),
                Expanded(child: Text(v == null ? label : '${v.day} ${_months[v.month - 1]} ${v.year}', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: v == null ? kMuted : kInk))),
              ]),
            ),
          ),
        );

    return Row(children: [
      chip('From date', _from, true),
      const Padding(padding: EdgeInsets.symmetric(horizontal: 8), child: Text('to', style: TextStyle(color: kMuted, fontWeight: FontWeight.w600))),
      chip('To date', _to, false),
      if (_from != null || _to != null)
        Padding(
          padding: const EdgeInsets.only(left: 6),
          child: IconButton(
            tooltip: 'Clear dates',
            onPressed: () => setState(() {
              _from = null;
              _to = null;
              _page = 1;
            }),
            icon: const Icon(Icons.close_rounded),
          ),
        ),
    ]);
  }

  Widget _empty(IconData icon, String title, String sub) => GlassPanel(
        padding: const EdgeInsets.symmetric(vertical: 34, horizontal: 20),
        child: Column(children: [
          Icon(icon, size: 46, color: const Color(0xFFB8BDD0)),
          const SizedBox(height: 10),
          Text(title, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
          const SizedBox(height: 4),
          Text(sub, textAlign: TextAlign.center, style: const TextStyle(color: kMuted, fontSize: 13)),
        ]),
      );

  // --------------------------------------------------------------- card

  /// "Today", "Tomorrow", "In 3 days" ... for an upcoming meeting (the web's wording).
  String _until(DateTime start, DateTime now) {
    final days = DateTime(start.year, start.month, start.day).difference(DateTime(now.year, now.month, now.day)).inDays;
    if (days <= 0) return 'Today';
    if (days == 1) return 'Tomorrow';
    if (days < 7) return 'In $days days';
    if (days < 30) return 'In ${(days / 7).ceil()} weeks';
    return 'In ${(days / 30).ceil()} months';
  }

  Widget _card(_Mtg m, DateTime now) {
    final upcoming = !m.start.isBefore(now);
    final online = m.link.isNotEmpty;
    final others = _others(m);
    return Pressable(
      onTap: () => _details(m, now),
      child: GlassPanel(
        radius: 18,
        padding: const EdgeInsets.all(14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(color: online ? _blue : _blue.withValues(alpha: 0.12), shape: BoxShape.circle),
              child: Icon(online ? Icons.videocam_rounded : Icons.apartment_rounded, size: 19, color: online ? Colors.white : _blue),
            ),
            const SizedBox(width: 10),
            Expanded(child: Padding(padding: const EdgeInsets.only(top: 6), child: Text(m.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 16.5, fontWeight: FontWeight.w700, color: kInk, height: 1.2)))),
            if (others.isNotEmpty) ...[const SizedBox(width: 8), Padding(padding: const EdgeInsets.only(top: 4), child: _AvatarStack(people: others))],
          ]),
          const SizedBox(height: 10),
          Row(children: [
            Icon(Icons.event_rounded, size: 15, color: upcoming ? const Color(0xFF2E9E5B) : kMuted),
            const SizedBox(width: 6),
            Expanded(child: Text('${_days[m.start.weekday % 7].substring(0, 3)}, ${m.start.day} ${_months[m.start.month - 1]} · ${m.minutes} min', style: const TextStyle(fontSize: 12.5, color: kMuted, fontWeight: FontWeight.w600))),
            if (upcoming) Container(padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3), decoration: BoxDecoration(color: const Color(0xFF2E9E5B).withValues(alpha: 0.13), borderRadius: BorderRadius.circular(20)), child: Text(_until(m.start, now), style: const TextStyle(color: Color(0xFF2E9E5B), fontSize: 11.5, fontWeight: FontWeight.w800))),
          ]),
          const SizedBox(height: 10),
          Row(children: [
            Flexible(
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(20), border: Border.all(color: kTileBorder)),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  const Icon(Icons.schedule_rounded, size: 16, color: kMuted),
                  const SizedBox(width: 6),
                  Flexible(child: Text('${hm12(m.start)} - ${hm12(m.end)}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: kInk))),
                ]),
              ),
            ),
            const Spacer(),
            if (online && upcoming)
              Pressable(
                onTap: () => _join(m.link),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
                  decoration: BoxDecoration(color: _blue, borderRadius: BorderRadius.circular(20), boxShadow: [BoxShadow(color: _blue.withValues(alpha: 0.35), blurRadius: 10, offset: const Offset(0, 4))]),
                  child: const Text('Join Meet', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 13)),
                ),
              )
            else
              Text(online ? 'Ended' : 'offline', style: const TextStyle(color: kInk, fontWeight: FontWeight.w600, fontSize: 13.5)),
          ]),
        ]),
      ),
    );
  }

  /// Attendees other than me, as {name, image}.
  List<({String name, String image})> _others(_Mtg m) {
    final me = ref.session.employeeId;
    return [
      for (final a in m.attendees)
        if (asInt(a['id']) != me) (name: asStr(asMap(a['user'])['name']).isEmpty ? asStr(a['name']) : asStr(asMap(a['user'])['name']), image: asStr(asMap(a['profile'])['image_name'])),
    ];
  }

  Future<void> _join(String link) async {
    final uri = Uri.tryParse(link);
    if (uri == null || !await launchUrl(uri, mode: LaunchMode.externalApplication)) {
      if (mounted) toast(context, 'Could not open the meeting link', error: true);
    }
  }

  void _details(_Mtg m, DateTime now) {
    final upcoming = !m.start.isBefore(now);
    final people = _others(m);
    final creator = asStr(asMap(m.raw['creator'])['name']);
    showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
      builder: (_) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            Text(m.title, style: const TextStyle(fontSize: 21, fontWeight: FontWeight.w800, color: kInk)),
            const SizedBox(height: 10),
            _line(Icons.event_rounded, '${_days[m.start.weekday % 7]}, ${_monthsLong[m.start.month - 1]} ${m.start.day}, ${m.start.year}${upcoming ? ' · ${_until(m.start, now)}' : ''}'),
            _line(Icons.schedule_rounded, '${hm12(m.start)} - ${hm12(m.end)} (${m.minutes} min)'),
            if (creator.isNotEmpty) _line(Icons.person_rounded, 'Organised by $creator'),
            _line(m.link.isNotEmpty ? Icons.videocam_rounded : Icons.apartment_rounded, m.link.isNotEmpty ? 'Online meeting' : 'In person (offline)'),
            if (m.departments.isNotEmpty) ...[
              const SizedBox(height: 12),
              const Text('Departments', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 14, color: kInk)),
              const SizedBox(height: 6),
              Wrap(spacing: 8, runSpacing: 8, children: [
                for (final d in m.departments) Container(padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5), decoration: BoxDecoration(color: const Color(0xFF6D5DF6).withValues(alpha: 0.12), borderRadius: BorderRadius.circular(20)), child: Text(asStr(d['name']), style: const TextStyle(color: Color(0xFF6D5DF6), fontWeight: FontWeight.w700, fontSize: 12.5))),
              ]),
            ],
            if (people.isNotEmpty) ...[
              const SizedBox(height: 14),
              Text('${m.attendees.length} attendee${m.attendees.length == 1 ? '' : 's'}', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14, color: kInk)),
              const SizedBox(height: 6),
              for (final p in people)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(children: [
                    _Face(name: p.name, image: p.image, size: 32),
                    const SizedBox(width: 10),
                    Expanded(child: Text(p.name.isEmpty ? 'Unknown' : p.name, style: const TextStyle(fontWeight: FontWeight.w600, color: kInk))),
                  ]),
                ),
            ],
            if (m.link.isNotEmpty && upcoming) ...[
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: () => _join(m.link),
                icon: const Icon(Icons.videocam_rounded),
                label: const Text('Join Meeting'),
                style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50), backgroundColor: _blue, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
              ),
            ],
          ]),
        ),
      ),
    );
  }

  Widget _line(IconData icon, String text) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(children: [
          Icon(icon, size: 18, color: kMuted),
          const SizedBox(width: 10),
          Expanded(child: Text(text, style: const TextStyle(fontSize: 14, color: kInk, fontWeight: FontWeight.w600))),
        ]),
      );
}

/// A person's photo, or coloured initials when there is none (or it fails to load).
class _Face extends ConsumerWidget {
  const _Face({required this.name, required this.image, this.size = 28, this.ring = false});
  final String name, image;
  final double size;
  final bool ring;

  static const _colors = [Color(0xFF9A8BFF), Color(0xFF7FB8F5), Color(0xFFF2A98B), Color(0xFF7BD3A8), Color(0xFFF2C46B)];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final initials = name.trim().isEmpty ? '?' : name.trim().split(RegExp(r'\s+')).take(2).map((w) => w[0]).join().toUpperCase();
    final fallback = Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(color: _colors[name.hashCode.abs() % _colors.length], shape: BoxShape.circle),
      child: Text(initials, style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: size * 0.4)),
    );
    final url = imageUrl(ref.watch(authProvider.select((a) => a.session?.baseUrl ?? '')), image);
    final face = url == null
        ? fallback
        : ClipOval(child: Image.network(url, width: size, height: size, fit: BoxFit.cover, errorBuilder: (_, _, _) => fallback, loadingBuilder: (_, c, p) => p == null ? c : fallback));
    return ring ? Container(padding: const EdgeInsets.all(1.5), decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle), child: face) : face;
  }
}

/// Overlapping faces with a "+N" for the rest, like the design.
class _AvatarStack extends StatelessWidget {
  const _AvatarStack({required this.people});
  final List<({String name, String image})> people;

  @override
  Widget build(BuildContext context) {
    final shown = people.take(3).toList();
    final extra = people.length - shown.length;
    return Row(mainAxisSize: MainAxisSize.min, children: [
      SizedBox(
        width: 29.0 + (shown.length - 1) * 19,
        height: 29,
        child: Stack(children: [
          for (var i = 0; i < shown.length; i++) Positioned(left: i * 19.0, child: _Face(name: shown[i].name, image: shown[i].image, size: 28, ring: true)),
        ]),
      ),
      if (extra > 0) Padding(padding: const EdgeInsets.only(left: 6), child: Text('+$extra', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13, color: kInk))),
    ]);
  }
}

/// « 1 2 … 3 » round page buttons.
class _Pager extends StatelessWidget {
  const _Pager({required this.page, required this.pages, required this.onChange});
  final int page, pages;
  final ValueChanged<int> onChange;

  @override
  Widget build(BuildContext context) {
    final nums = <int>{1, pages, page - 1, page, page + 1}.where((p) => p >= 1 && p <= pages).toList()..sort();
    final items = <Widget>[];
    Widget circle(Widget child, {bool on = false, VoidCallback? tap}) => Pressable(
          onTap: tap,
          child: Container(
            width: 40,
            height: 40,
            alignment: Alignment.center,
            decoration: BoxDecoration(color: on ? _blue : Colors.white, shape: BoxShape.circle, boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.07), blurRadius: 8, offset: const Offset(0, 2))]),
            child: child,
          ),
        );
    items.add(circle(const Icon(Icons.keyboard_double_arrow_left_rounded, size: 20), tap: page > 1 ? () => onChange(1) : null));
    for (var i = 0; i < nums.length; i++) {
      if (i > 0 && nums[i] - nums[i - 1] > 1) items.add(const SizedBox(width: 36, child: Center(child: Text('…', style: TextStyle(fontWeight: FontWeight.w800, color: kMuted)))));
      final n = nums[i];
      items.add(circle(Text('$n', style: TextStyle(fontWeight: FontWeight.w800, color: n == page ? Colors.white : kInk)), on: n == page, tap: () => onChange(n)));
    }
    items.add(circle(const Icon(Icons.keyboard_double_arrow_right_rounded, size: 20), tap: page < pages ? () => onChange(pages) : null));
    return Wrap(alignment: WrapAlignment.center, spacing: 8, runSpacing: 8, children: items);
  }
}
