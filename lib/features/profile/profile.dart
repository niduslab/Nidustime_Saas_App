import '../../core/ui/loader.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../core/api/json.dart';
import '../../core/auth/auth_state.dart';
import '../../core/time/tenant_time.dart';
import '../../core/ui/fx.dart';
import '../../core/ui/kit.dart';

/// Fresh copy of the employee profile (same `employee/profile/{userId}` call the
/// web profile page uses): name, email, tenant, employeeInfo with profile,
/// department, designation and current shift. Empty map when signed out.
final profileProvider = FutureProvider<Map<String, dynamic>>((ref) async {
  final userId = ref.watch(authProvider.select((a) => a.session?.userId));
  if (userId == null) return {};
  final res = await ref.read(authProvider.notifier).client.get('employee/profile/$userId');
  return asMap(asMap(unwrap(res))['user']);
});

/// Absolute URL of the employee photo, or null when none is set.
String? photoUrl(String baseUrl, Map<String, dynamic> user) => imageUrl(baseUrl, asStr(asMap(user['employeeInfo'])['image_name']));

/// Absolute URL for a stored image path such as `/storage/.../photo.jpg`; null when empty.
String? imageUrl(String baseUrl, String path) {
  if (path.isEmpty) return null;
  if (path.startsWith('http')) return path;
  final base = baseUrl.replaceAll(RegExp(r'/+$'), '');
  return '$base${path.startsWith('/') ? '' : '/'}$path';
}

/// Round employee photo with a gradient-initials fallback (no photo, loading, or failed load).
class UserAvatar extends ConsumerWidget {
  const UserAvatar({super.key, this.size = 48, this.ring = true});
  final double size;
  final bool ring;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = ref.watch(authProvider.select((a) => a.session));
    final user = ref.watch(profileProvider).valueOrNull ?? const <String, dynamic>{};
    final name = asStr(user['name']).isEmpty ? (session?.userName ?? '') : asStr(user['name']);
    final url = session == null ? null : photoUrl(session.baseUrl, user);
    final fallback = Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: const BoxDecoration(
        shape: BoxShape.circle,
        gradient: LinearGradient(colors: [Color(0xFF6D5DF6), Color(0xFF9A8BFF)], begin: Alignment.topLeft, end: Alignment.bottomRight),
      ),
      child: Text(_initials(name), style: TextStyle(color: Colors.white, fontSize: size * 0.38, fontWeight: FontWeight.w800)),
    );
    final face = url == null
        ? fallback
        : ClipOval(
            child: Image.network(
              url,
              width: size,
              height: size,
              fit: BoxFit.cover,
              errorBuilder: (_, _, _) => fallback,
              loadingBuilder: (_, child, p) => p == null ? child : fallback,
            ),
          );
    if (!ring) return face;
    return Container(
      padding: const EdgeInsets.all(2.5),
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: Colors.white,
        boxShadow: [BoxShadow(color: const Color(0xFF3B3F8F).withValues(alpha: 0.25), blurRadius: 14, offset: const Offset(0, 5))],
      ),
      child: face,
    );
  }
}

String _initials(String name) {
  final parts = name.trim().split(RegExp(r'\s+')).where((e) => e.isNotEmpty).take(2).toList();
  return parts.isEmpty ? '?' : parts.map((e) => e[0]).join().toUpperCase();
}

const _empty = '—';

String _title(dynamic v) {
  final s = asStr(v);
  if (s.isEmpty) return _empty;
  return s.replaceAll(RegExp(r'[_-]+'), ' ').split(' ').map((w) => w.isEmpty ? w : w[0].toUpperCase() + w.substring(1)).join(' ');
}

/// Date-only columns arrive as midnight UTC: read the date part so it never shifts a day.
String _date(dynamic v) {
  final raw = asStr(v);
  final d = DateTime.tryParse(raw.length >= 10 ? raw.substring(0, 10) : raw);
  return d == null ? _empty : DateFormat('d MMMM yyyy').format(d);
}

String _time(dynamic v) {
  final m = RegExp(r'^(\d{1,2}):(\d{2})').firstMatch(asStr(v));
  return m == null ? _empty : hm12(DateTime(2000, 1, 1, int.parse(m[1]!), int.parse(m[2]!)));
}

String _tenure(dynamic hire, dynamic end) {
  final s = DateTime.tryParse(asStr(hire).length >= 10 ? asStr(hire).substring(0, 10) : '');
  if (s == null) return _empty;
  final e = DateTime.tryParse(asStr(end).length >= 10 ? asStr(end).substring(0, 10) : '') ?? DateTime.now();
  var months = (e.year - s.year) * 12 + (e.month - s.month);
  if (e.day < s.day) months -= 1;
  if (months < 0) return _empty;
  final y = months ~/ 12, m = months % 12;
  if (y == 0 && m == 0) return 'Less than a month';
  return [if (y > 0) '$y yr${y > 1 ? 's' : ''}', if (m > 0) '$m mo'].join(' ');
}

String _mask(dynamic v) {
  final s = asStr(v);
  if (s.isEmpty) return _empty;
  return s.length <= 4 ? s : '${'•' * (s.length - 4)}${s.substring(s.length - 4)}';
}

/// Same sections as the web "My Profile" page, laid out for a phone.
class ProfileScreen extends ConsumerWidget {
  const ProfileScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(profileProvider);
    return ScreenFrame(
      title: 'My Profile',
      child: async.when(
        loading: () => const Center(child: AppLoader()),
        error: (e, _) => Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Text('$e', textAlign: TextAlign.center),
              const SizedBox(height: 10),
              FilledButton(onPressed: () => ref.invalidate(profileProvider), child: const Text('Retry')),
            ]),
          ),
        ),
        data: (user) => user.isEmpty ? const Center(child: Text('Profile not available')) : RefreshIndicator(onRefresh: () async => ref.refresh(profileProvider.future), child: _Body(user: user)),
      ),
    );
  }
}

class _Body extends StatelessWidget {
  const _Body({required this.user});
  final Map<String, dynamic> user;

  @override
  Widget build(BuildContext context) {
    final emp = asMap(user['employeeInfo']);
    final prof = asMap(emp['profile']);
    final dept = asMap(emp['department']);
    final desig = asMap(emp['designation']);
    final shift = asMap(emp['current_shift']);
    final settings = asMap(user['tenantSettings']);
    final tenant = asMap(user['tenant']);
    final roles = asList(user['roles']).map(asStr).toList();
    final status = asStr(emp['status']).isEmpty ? 'active' : asStr(emp['status']).toLowerCase();
    final zone = asStr(emp['timezone']).isNotEmpty ? asStr(emp['timezone']) : asStr(settings['timezone']);
    final checks = [prof['image_name'], prof['personal_contact'], prof['official_contact'], prof['address'], prof['date_of_birth'], prof['nid_ssn'], prof['emergency_contact_name'], prof['emergency_contact_phone']];
    final complete = (checks.where((c) => asStr(c).isNotEmpty).length / checks.length * 100).round();
    final contract = asStr(emp['contract_hours']);

    return ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 120), children: [
      FadeSlideIn(index: 0, child: _identity(context, user, emp, prof, dept, desig, tenant, status)),
      const SizedBox(height: 12),
      FadeSlideIn(
        index: 1,
        child: GridView(
          shrinkWrap: true,
          padding: EdgeInsets.zero,
          physics: const NeverScrollableScrollPhysics(),
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 2, mainAxisSpacing: 10, crossAxisSpacing: 10, mainAxisExtent: 72),
          children: [
            _stat(Icons.hourglass_bottom_rounded, 'Tenure', _tenure(emp['hire_date'], emp['termination_date']), const Color(0xFF6D5DF6)),
            _stat(Icons.work_rounded, 'Employment', _title(emp['employment_type']), const Color(0xFF2E9E5B)),
            _stat(Icons.schedule_rounded, 'Contract', contract.isEmpty ? _empty : '${double.tryParse(contract)?.toStringAsFixed(0) ?? contract} hrs / week', const Color(0xFFF08A24)),
            _stat(Icons.layers_rounded, 'Grade', asStr(desig['grade']).isEmpty ? _empty : asStr(desig['grade']), const Color(0xFFE5484D)),
          ],
        ),
      ),
      _section(2, Icons.person_rounded, 'Personal Information', [
        _row('Full Name', asStr(user['name'])),
        _row('Date of Birth', _date(prof['date_of_birth'])),
        _row('Personal Email', asStr(user['email'])),
        _row('Personal Contact', asStr(prof['personal_contact'])),
        _row('Official Email', asStr(prof['official_email'])),
        _row('Official Contact', asStr(prof['official_contact'])),
        _row('National ID / SSN', _mask(prof['nid_ssn'])),
        _row('Address', asStr(prof['address'])),
      ]),
      _section(3, Icons.business_rounded, 'Employment Details', [
        _row('Employee ID', asStr(emp['employee_code'])),
        _row('Employment Type', _title(emp['employment_type'])),
        _row('Department', asStr(dept['name']).isEmpty ? '' : '${asStr(dept['name'])}${asStr(dept['code']).isEmpty ? '' : ' (${asStr(dept['code'])})'}'),
        _row('Designation', asStr(desig['title'])),
        _row('Grade Level', asStr(desig['grade'])),
        _row('Hire Date', _date(emp['hire_date'])),
        if (asStr(emp['termination_date']).isNotEmpty) _row('Termination Date', _date(emp['termination_date'])),
        _row('Timezone', zone),
        if (asStr(desig['responsibilities']).isNotEmpty) _note('Responsibilities', asStr(desig['responsibilities'])),
      ]),
      _section(4, Icons.access_time_rounded, 'Work Schedule', [
        _row('Shift Type', _title(shift['shift_type'])),
        _row('Start', _time(shift['start_time'])),
        _row('End', _time(shift['end_time'])),
        _row('Office Hours', asStr(shift['office_hours']).isEmpty ? '' : '${asStr(shift['office_hours'])} h'),
        _row('Meal Break', asStr(shift['meal_break_duration']).isEmpty ? '' : '${asStr(shift['meal_break_duration'])} min'),
        if (asStr(shift['meal_start_time']).isNotEmpty || asStr(shift['meal_end_time']).isNotEmpty) _row('Meal Window', '${_time(shift['meal_start_time'])} – ${_time(shift['meal_end_time'])}'),
      ]),
      _section(5, Icons.favorite_rounded, 'Emergency Contact', [
        _row('Name', asStr(prof['emergency_contact_name'])),
        _row('Relationship', _title(prof['emergency_contact_relationship'])),
        _row('Phone', asStr(prof['emergency_contact_phone'])),
      ]),
      FadeSlideIn(
        index: 6,
        child: Padding(
          padding: const EdgeInsets.only(top: 12),
          child: GlassPanel(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const SectionHeader('Profile Completeness'),
              const SizedBox(height: 12),
              TweenAnimationBuilder<double>(
                tween: Tween(begin: 0, end: complete / 100),
                duration: const Duration(milliseconds: 900),
                curve: Curves.easeOutCubic,
                builder: (_, v, _) => ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: LinearProgressIndicator(value: v, minHeight: 10, backgroundColor: const Color(0xFFE9EAF7), valueColor: const AlwaysStoppedAnimation(Color(0xFF6D5DF6))),
                ),
              ),
              const SizedBox(height: 6),
              Text('$complete% complete', style: const TextStyle(color: kMuted, fontWeight: FontWeight.w600, fontSize: 12.5)),
            ]),
          ),
        ),
      ),
      _section(7, Icons.login_rounded, 'Account', [
        _row('Last Login', _lastLogin(prof['last_login'], zone)),
        _row('Company', asStr(tenant['name'])),
        _row('Company Domain', asStr(tenant['domain'])),
      ]),
      if (roles.isNotEmpty)
        FadeSlideIn(
          index: 8,
          child: Padding(
            padding: const EdgeInsets.only(top: 12),
            child: GlassPanel(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const SectionHeader('Roles'),
                const SizedBox(height: 10),
                Wrap(spacing: 8, runSpacing: 8, children: [
                  for (final r in roles)
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                      decoration: BoxDecoration(color: const Color(0xFF6D5DF6).withValues(alpha: 0.12), borderRadius: BorderRadius.circular(20)),
                      child: Text(r, style: const TextStyle(color: Color(0xFF6D5DF6), fontWeight: FontWeight.w700, fontSize: 12.5)),
                    ),
                ]),
              ]),
            ),
          ),
        ),
    ]);
  }

  /// `last_login` is a real instant (UTC): show it in the employee/tenant timezone, never device-local.
  String _lastLogin(dynamic v, String zone) {
    final d = DateTime.tryParse(asStr(v));
    return d == null ? '' : DateFormat('d MMM yyyy, h:mm a').format(instantInZone(d, zone));
  }

  Widget _identity(BuildContext context, Map<String, dynamic> user, Map<String, dynamic> emp, Map<String, dynamic> prof, Map<String, dynamic> dept, Map<String, dynamic> desig, Map<String, dynamic> tenant, String status) {
    final statusColor = status == 'active' ? kGreen : (status == 'suspended' ? kAmber : (status == 'terminated' ? kRed : const Color(0xFF7A869A)));
    final code = asStr(emp['employee_code']);
    return GlassPanel(
      padding: EdgeInsets.zero,
      child: Column(children: [
        Container(
          height: 84,
          decoration: const BoxDecoration(
            borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
            gradient: LinearGradient(colors: [Color(0xFF6D5DF6), Color(0xFF9A8BFF), Color(0xFF7FB8F5)], begin: Alignment.topLeft, end: Alignment.bottomRight),
          ),
        ),
        Transform.translate(offset: const Offset(0, -34), child: const UserAvatar(size: 76)),
        Transform.translate(
          offset: const Offset(0, -26),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 0),
            child: Column(children: [
              Text(asStr(user['name']), textAlign: TextAlign.center, style: const TextStyle(fontSize: 21, fontWeight: FontWeight.w800, color: kInk)),
              const SizedBox(height: 4),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                decoration: BoxDecoration(color: statusColor.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(20)),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  Icon(Icons.check_circle_rounded, size: 14, color: statusColor),
                  const SizedBox(width: 4),
                  Text(_title(status), style: TextStyle(color: statusColor, fontWeight: FontWeight.w700, fontSize: 12)),
                ]),
              ),
              const SizedBox(height: 6),
              Text([asStr(desig['title']), asStr(dept['name'])].where((e) => e.isNotEmpty).join(' · '), textAlign: TextAlign.center, style: const TextStyle(color: kMuted, fontWeight: FontWeight.w500)),
              const SizedBox(height: 10),
              _contact(Icons.mail_outline_rounded, asStr(user['email'])),
              if (asStr(prof['official_contact']).isNotEmpty) _contact(Icons.phone_outlined, asStr(prof['official_contact'])),
              if (asStr(tenant['name']).isNotEmpty) _contact(Icons.business_outlined, asStr(tenant['name'])),
              if (code.isNotEmpty) ...[
                const SizedBox(height: 10),
                Pressable(
                  onTap: () {
                    Clipboard.setData(ClipboardData(text: code));
                    toast(context, 'Employee ID copied');
                  },
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                    decoration: BoxDecoration(color: kTile, border: Border.all(color: kTileBorder), borderRadius: BorderRadius.circular(12)),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      const Icon(Icons.badge_rounded, size: 18, color: Color(0xFF6D5DF6)),
                      const SizedBox(width: 8),
                      Text(code, style: const TextStyle(fontWeight: FontWeight.w800, color: kInk)),
                      const SizedBox(width: 8),
                      const Icon(Icons.copy_rounded, size: 16, color: kMuted),
                    ]),
                  ),
                ),
              ],
              const SizedBox(height: 16),
            ]),
          ),
        ),
      ]),
    );
  }

  Widget _contact(IconData icon, String text) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          Icon(icon, size: 16, color: kMuted),
          const SizedBox(width: 6),
          Flexible(child: Text(text, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13, color: kMuted, fontWeight: FontWeight.w500))),
        ]),
      );

  Widget _stat(IconData icon, String label, String value, Color c) => GlassPanel(
        radius: 16,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        child: Row(children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(color: c.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(12)),
            child: Icon(icon, size: 20, color: c),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(label, style: const TextStyle(fontSize: 11.5, color: kMuted, fontWeight: FontWeight.w600)),
              Text(value, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: kInk)),
            ]),
          ),
        ]),
      );

  Widget _section(int index, IconData icon, String title, List<Widget> rows) => FadeSlideIn(
        index: index,
        child: Padding(
          padding: const EdgeInsets.only(top: 12),
          child: GlassPanel(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Container(
                  width: 32,
                  height: 32,
                  decoration: BoxDecoration(color: const Color(0xFF6D5DF6).withValues(alpha: 0.12), borderRadius: BorderRadius.circular(10)),
                  child: Icon(icon, size: 18, color: const Color(0xFF6D5DF6)),
                ),
                const SizedBox(width: 10),
                Expanded(child: Text(title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: kInk))),
              ]),
              const SizedBox(height: 10),
              ...rows,
            ]),
          ),
        ),
      );

  Widget _row(String k, String v) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(flex: 4, child: Text(k, style: const TextStyle(fontSize: 12.5, color: kMuted, fontWeight: FontWeight.w600))),
          Expanded(flex: 6, child: Text(v.isEmpty ? _empty : v, textAlign: TextAlign.end, style: const TextStyle(fontSize: 13.5, color: kInk, fontWeight: FontWeight.w700))),
        ]),
      );

  Widget _note(String title, String text) => Container(
        margin: const EdgeInsets.only(top: 8),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(color: kTile, border: Border.all(color: kTileBorder), borderRadius: BorderRadius.circular(12)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(title, style: const TextStyle(fontSize: 11.5, color: kMuted, fontWeight: FontWeight.w700)),
          const SizedBox(height: 4),
          Text(text, style: const TextStyle(fontSize: 13, color: kInk, height: 1.35)),
        ]),
      );
}
