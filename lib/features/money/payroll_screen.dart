import '../../core/ui/loader.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:local_auth/local_auth.dart';
import 'package:screen_protector/screen_protector.dart';

import '../../core/api/json.dart';
import '../../core/theme/glass.dart';
import '../../core/ui/kit.dart';

final _fmt = NumberFormat('#,##0.00');

String _pdfName(Map<String, dynamic> cycle, Map<String, dynamic> row) {
  final n = asStr(cycle['cycle_name']).isEmpty ? 'Payslip_${row['id']}' : 'Payslip_${asStr(cycle['cycle_name'])}';
  return '${n.replaceAll(RegExp(r'[^\w.\-]+'), '_')}.pdf';
}
String _m(dynamic v, String cur) => '${cur.isEmpty ? '' : '$cur '}${_fmt.format(asDouble(v))}';

/// Payroll is the most sensitive module: device re-auth before any figure is
/// fetched, screenshots/recents-preview blocked, nothing persisted locally.
/// Only `/my/*` endpoints are used (the web `payslip-reports` route has no
/// ownership check); the payslip PDF comes from `my/payslips/{id}/pdf`.
class PayrollScreen extends ConsumerStatefulWidget {
  const PayrollScreen({super.key});
  @override
  ConsumerState<PayrollScreen> createState() => _PayrollScreenState();
}

class _PayrollScreenState extends ConsumerState<PayrollScreen> {
  bool? _unlocked;
  String? _authError;

  @override
  void initState() {
    super.initState();
    _guardScreen(true);
    _authenticate();
  }

  @override
  void dispose() {
    _guardScreen(false);
    super.dispose();
  }

  Future<void> _authenticate() async {
    // Browsers (and any platform without the plugin) have no device lock to
    // challenge with: the signed-in session is the only gate there.
    if (kIsWeb) {
      setState(() => _unlocked = true);
      return;
    }
    final auth = LocalAuthentication();
    bool supported;
    try {
      supported = await auth.isDeviceSupported();
    } catch (_) {
      supported = false; // plugin missing / no lock screen enrolled
    }
    if (!supported) {
      if (mounted) setState(() => _unlocked = true);
      return;
    }
    try {
      final ok = await auth.authenticate(localizedReason: 'Confirm your identity to view payroll');
      if (mounted) setState(() => _unlocked = ok);
    } catch (e) {
      if (mounted) {
        setState(() {
          _unlocked = false;
          _authError = 'Could not verify your identity. Try again.';
        });
      }
    }
  }

  /// Blocks screenshots / recents preview; a no-op where the plugin is absent (web).
  Future<void> _guardScreen(bool on) async {
    if (kIsWeb) return;
    try {
      on ? await ScreenProtector.protectDataLeakageOn() : await ScreenProtector.protectDataLeakageOff();
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    if (_unlocked == true) return const _PayrollTabs();
    return ScreenFrame(
      title: 'My Payroll',
      child: Center(
        child: _unlocked == null
            ? const AppLoader()
            : Padding(
                padding: const EdgeInsets.all(24),
                child: GlassCard(
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    const Icon(Icons.lock_rounded, size: 40),
                    const SizedBox(height: 8),
                    Text(_authError ?? 'Authentication required to view payroll', textAlign: TextAlign.center),
                    const SizedBox(height: 12),
                    FilledButton(onPressed: () {
                      setState(() {
                        _unlocked = null;
                        _authError = null;
                      });
                      _authenticate();
                    }, child: const Text('Unlock')),
                  ]),
                ),
              ),
      ),
    );
  }
}

class _PayrollTabs extends StatelessWidget {
  const _PayrollTabs();
  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 3,
      child: ScreenFrame(
        title: 'My Payroll',
        bottom: const TabBar(tabs: [Tab(text: 'Overview'), Tab(text: 'Payslips'), Tab(text: 'Payment')]),
        child: const TabBarView(children: [_OverviewTab(), _PayslipsTab(), _PaymentTab()]),
      ),
    );
  }
}

class _PayslipsTab extends ConsumerStatefulWidget {
  const _PayslipsTab();
  @override
  ConsumerState<_PayslipsTab> createState() => _PayslipsTabState();
}

class _PayslipsTabState extends ConsumerState<_PayslipsTab> {
  final _rows = <Map<String, dynamic>>[];
  int _page = 1;
  bool _more = true, _busy = false;
  String? _error;
  String _cur = '';
  final _scroll = ScrollController();

  @override
  void initState() {
    super.initState();
    _scroll.addListener(() {
      if (_scroll.position.pixels > _scroll.position.maxScrollExtent - 300) _fetch();
    });
    _loadCurrency();
    _fetch();
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _loadCurrency() async {
    try {
      final d = asMap(unwrap(await ref.api.get('my/salary')));
      if (mounted) setState(() => _cur = asStr(asMap(d['profile'])['currency']));
    } catch (_) {}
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
      final p = parsePage(await ref.api.get('my/payslips', query: {'page': _page, 'per_page': 12}));
      _rows.addAll(p.rows);
      _more = p.lastPage != null ? _page < p.lastPage! : p.rows.length >= 12;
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
    if (_error != null && _rows.isEmpty) {
      return Center(child: FilledButton(onPressed: _reload, child: Text('$_error\nRetry', textAlign: TextAlign.center)));
    }
    if (_rows.isEmpty && !_busy) return const Center(child: Text('No payslips yet'));
    return RefreshIndicator(
      onRefresh: _reload,
      child: ListView.builder(
        controller: _scroll,
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 120),
        itemCount: _rows.length + (_busy ? 1 : 0),
        itemBuilder: (c, i) {
          if (i >= _rows.length) return const Padding(padding: EdgeInsets.all(16), child: Center(child: AppLoader()));
          final r = _rows[i];
          final cycle = asMap(r['payrollCycle'] ?? r['payroll_cycle']);
          return Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: GlassCard(
              onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => _PayslipDetail(id: asInt(r['id']), currency: _cur))),
              child: Row(children: [
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(asStr(cycle['cycle_name']).isEmpty ? 'Payslip #${r['id']}' : asStr(cycle['cycle_name']), style: const TextStyle(fontWeight: FontWeight.w600)),
                    Text('Net ${_m(r['net_salary'], _cur)}', style: Theme.of(context).textTheme.titleMedium?.copyWith(color: brand, fontWeight: FontWeight.w700)),
                  ]),
                ),
                StatusChip(asStr(r['status'])),
                IconButton(
                  tooltip: 'Download PDF',
                  icon: const Icon(Icons.download_rounded, color: brand),
                  onPressed: () => openRemoteFile(ref, context, 'my/payslips/${r['id']}/pdf', _pdfName(cycle, r)),
                ),
              ]),
            ),
          );
        },
      ),
    );
  }
}

class _PayslipDetail extends ConsumerStatefulWidget {
  const _PayslipDetail({required this.id, required this.currency});
  final int id;
  final String currency;
  @override
  ConsumerState<_PayslipDetail> createState() => _PayslipDetailState();
}

class _PayslipDetailState extends ConsumerState<_PayslipDetail> {
  late Future<Map<String, dynamic>> _future = _load();
  bool _downloading = false;

  Future<Map<String, dynamic>> _load() async => asMap(unwrap(await ref.api.get('my/payslips/${widget.id}')));

  List<Widget> _lines(String title, dynamic breakdown, String cur) {
    final items = breakdown is List ? breakdown : (breakdown is Map ? breakdown.values.toList() : const []);
    if (items.isEmpty) return [];
    return [
      Padding(padding: const EdgeInsets.only(top: 12, bottom: 4), child: Text(title, style: Theme.of(context).textTheme.titleSmall)),
      for (final i in items.map(asMap))
        Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
          Flexible(child: Text(asStr(i['name'] ?? i['title'] ?? i['label']))),
          Text(_m(i['amount'] ?? i['value'], cur)),
        ]),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final cur = widget.currency;
    return GlassBackground(
      child: Scaffold(
        appBar: AppBar(title: const Text('Payslip')),
        body: AsyncBody<Map<String, dynamic>>(
          future: _future,
          onRetry: () => setState(() { _future = _load(); }),
          builder: (context, p) {
            final cycle = asMap(p['payrollCycle'] ?? p['payroll_cycle']);
            Widget row(String l, dynamic v, {bool bold = false}) => Padding(
                  padding: const EdgeInsets.symmetric(vertical: 3),
                  child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                    Text(l, style: bold ? const TextStyle(fontWeight: FontWeight.w700) : null),
                    Text(_m(v, cur), style: bold ? const TextStyle(fontWeight: FontWeight.w700) : null),
                  ]),
                );
            return ListView(padding: const EdgeInsets.all(16), children: [
              GlassCard(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    Expanded(child: Text(asStr(cycle['cycle_name']), style: Theme.of(context).textTheme.titleLarge)),
                    StatusChip(asStr(p['status'])),
                  ]),
                  if (asStr(p['paid_at']).isNotEmpty) Text('Paid ${asStr(p['paid_at']).split('T').first}'),
                  const Divider(height: 24),
                  row('Basic salary', p['basic_salary']),
                  row('Allowances', p['total_allowances']),
                  if (asDouble(p['overtime_amount']) > 0) row('Overtime', p['overtime_amount']),
                  if (asDouble(p['total_reimbursements']) > 0) row('Reimbursements', p['total_reimbursements']),
                  row('Deductions', p['total_deductions']),
                  row('Taxes', p['total_taxes']),
                  const Divider(height: 24),
                  row('Gross', p['gross_salary']),
                  row('Net pay', p['net_salary'], bold: true),
                  ..._lines('Allowances', p['allowance_breakdown'], cur),
                  ..._lines('Deductions', p['deduction_breakdown'], cur),
                  ..._lines('Taxes', p['tax_breakdown'], cur),
                  ..._lines('Reimbursements', p['reimbursement_breakdown'], cur),
                  const Divider(height: 24),
                  Text('Worked ${asStr(p['worked_days'])} of ${asStr(p['total_days'])} days · leave ${asStr(p['leave_days'])} · overtime ${asStr(p['overtime_hours'])} h',
                      style: Theme.of(context).textTheme.bodySmall),
                ]),
              ),
              const SizedBox(height: 12),
              FilledButton.icon(
                onPressed: _downloading
                    ? null
                    : () async {
                        setState(() => _downloading = true);
                        await openRemoteFile(ref, context, 'my/payslips/${widget.id}/pdf', _pdfName(cycle, p));
                        if (mounted) setState(() => _downloading = false);
                      },
                icon: _downloading
                    ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                    : const Icon(Icons.picture_as_pdf_rounded),
                label: Text(_downloading ? 'Preparing PDF...' : 'Download payslip PDF'),
                style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
              ),
            ]);
          },
        ),
      ),
    );
  }
}

/// Same data as the web "My Payroll" overview: salary summary cards, current
/// allowances / deductions / taxes, payment info and next payday, all from
/// `my/payroll-info` (resolved server-side from the session, no id to tamper with).
class _OverviewTab extends ConsumerStatefulWidget {
  const _OverviewTab();
  @override
  ConsumerState<_OverviewTab> createState() => _OverviewTabState();
}

class _OverviewTabState extends ConsumerState<_OverviewTab> {
  late Future<({Map<String, dynamic> info, String cur})> _future = _load();

  Future<({Map<String, dynamic> info, String cur})> _load() async {
    final info = asMap(unwrap(await ref.api.get('my/payroll-info')));
    var cur = '';
    try {
      cur = asStr(asMap(asMap(unwrap(await ref.api.get('my/salary')))['profile'])['currency']);
    } catch (_) {}
    return (info: info, cur: cur);
  }

  Future<void> _reload() async {
    setState(() => _future = _load());
    await _future.catchError((_) => (info: <String, dynamic>{}, cur: ''));
  }

  @override
  Widget build(BuildContext context) {
    return AsyncBody<({Map<String, dynamic> info, String cur})>(
      future: _future,
      onRetry: _reload,
      builder: (context, r) {
        final d = r.info;
        final cur = r.cur;
        final sum = asMap(d['summary']);
        final prof = asMap(d['salary_profile']);
        final emp = asMap(d['employee']);
        final next = asMap(d['next_payday']);
        final freq = asStr(prof['pay_frequency']).isEmpty ? 'month' : asStr(prof['pay_frequency']);
        if (prof.isEmpty && sum.isEmpty) {
          return const Center(child: Padding(padding: EdgeInsets.all(24), child: Text('No active salary profile yet. Contact HR.', textAlign: TextAlign.center)));
        }

        Widget stat(String label, dynamic v, IconData icon, Color c, String sub) => Expanded(
              child: GlassCard(
                padding: const EdgeInsets.all(12),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Container(
                    width: 30,
                    height: 30,
                    decoration: BoxDecoration(color: c.withValues(alpha: 0.12), shape: BoxShape.circle),
                    child: Icon(icon, size: 17, color: c),
                  ),
                  const SizedBox(height: 8),
                  Text(label, style: const TextStyle(fontSize: 12, color: Color(0xFF6B7391), fontWeight: FontWeight.w600)),
                  FittedBox(fit: BoxFit.scaleDown, child: Text(_m(v, cur), style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800))),
                  Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11, color: Color(0xFF8A91AD))),
                ]),
              ),
            );

        Widget section(String title, IconData icon, Color c, Map<String, dynamic> group, {bool showRate = false}) {
          final items = asList(group['items']).map(asMap).toList();
          return Padding(
            padding: const EdgeInsets.only(top: 12),
            child: GlassCard(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Icon(icon, size: 20, color: c),
                  const SizedBox(width: 8),
                  Expanded(child: Text(title, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15))),
                  Text(_m(group['total'], cur), style: TextStyle(fontWeight: FontWeight.w800, color: c)),
                ]),
                const SizedBox(height: 8),
                if (items.isEmpty) const Text('None', style: TextStyle(color: Color(0xFF8A91AD))),
                for (final i in items)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Row(children: [
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(asStr(i['name']), style: const TextStyle(fontWeight: FontWeight.w600)),
                          Text(_itemNote(i, showRate), style: const TextStyle(fontSize: 11.5, color: Color(0xFF8A91AD))),
                        ]),
                      ),
                      Text(_m(_itemAmount(i, asDouble(sum['base_salary'])), cur), style: const TextStyle(fontWeight: FontWeight.w700)),
                    ]),
                  ),
              ]),
            ),
          );
        }

        return RefreshIndicator(
          onRefresh: _reload,
          child: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 120), children: [
            GlassCard(
              child: Row(children: [
                CircleAvatar(
                  radius: 24,
                  backgroundColor: brand.withValues(alpha: 0.12),
                  child: Text(asStr(emp['name']).isEmpty ? '?' : asStr(emp['name'])[0].toUpperCase(), style: const TextStyle(color: brand, fontWeight: FontWeight.w800, fontSize: 18)),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(asStr(emp['name']), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
                    Text('Employee ID: ${asStr(emp['employee_code']).isEmpty ? asStr(emp['id']) : asStr(emp['employee_code'])}', style: const TextStyle(fontSize: 12.5, color: Color(0xFF6B7391))),
                  ]),
                ),
                Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                  const Text('Current Salary', style: TextStyle(fontSize: 11, color: Color(0xFF6B7391))),
                  Text(_m(sum['base_salary'] ?? prof['basic_salary'], cur), style: const TextStyle(fontWeight: FontWeight.w800, color: Color(0xFF2E9E5B))),
                  Text('per $freq', style: const TextStyle(fontSize: 11, color: Color(0xFF8A91AD))),
                ]),
              ]),
            ),
            const SizedBox(height: 12),
            Row(children: [
              stat('Base Salary', sum['base_salary'], Icons.account_balance_wallet_rounded, const Color(0xFF2563EB), 'Per $freq'),
              const SizedBox(width: 10),
              stat('Allowances', sum['total_allowances'], Icons.add_circle_rounded, const Color(0xFF2E9E5B), '${asInt(asMap(d['current_allowances'])['count'])} active'),
            ]),
            const SizedBox(height: 10),
            Row(children: [
              stat('Deductions', sum['total_deductions'], Icons.remove_circle_rounded, const Color(0xFFE5484D), '${asInt(asMap(d['current_deductions'])['count'])} active'),
              const SizedBox(width: 10),
              stat('Net Salary', sum['net_salary'], Icons.payments_rounded, const Color(0xFF6D5DF6), 'After all adjustments'),
            ]),
            section('Current Allowances', Icons.add_circle_rounded, const Color(0xFF2E9E5B), asMap(d['current_allowances'])),
            section('Current Deductions', Icons.remove_circle_rounded, const Color(0xFFE5484D), asMap(d['current_deductions'])),
            section('Taxes', Icons.receipt_long_rounded, const Color(0xFFF08A24), asMap(d['taxes']), showRate: true),
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: GlassCard(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const Text('Payroll Information', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
                  const SizedBox(height: 8),
                  _kv('Gross Salary', _m(sum['gross_salary'], cur)),
                  _kv('Total Taxes', _m(sum['total_taxes'], cur)),
                  _kv('Pay Frequency', asStr(prof['pay_frequency'])),
                  _kv('Effective From', _date(prof['effective_from'])),
                  if (asStr(prof['effective_to']).isNotEmpty) _kv('Effective To', _date(prof['effective_to'])),
                ]),
              ),
            ),
            if (asStr(next['date']).isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: GlassCard(
                  child: Row(children: [
                    const Icon(Icons.event_available_rounded, color: brand),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        const Text('Next Payday', style: TextStyle(fontWeight: FontWeight.w700)),
                        Text(_date(next['date']), style: const TextStyle(fontSize: 13, color: Color(0xFF6B7391))),
                      ]),
                    ),
                    Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                      const Text('Expected', style: TextStyle(fontSize: 11, color: Color(0xFF6B7391))),
                      Text(_m(next['expected_amount'], cur), style: const TextStyle(fontWeight: FontWeight.w800)),
                    ]),
                  ]),
                ),
              ),
          ]),
        );
      },
    );
  }
}

Widget _kv(String k, String v) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
        Text(k, style: const TextStyle(color: Color(0xFF6B7391))),
        Flexible(child: Text(v.isEmpty ? 'N/A' : v, textAlign: TextAlign.end, style: const TextStyle(fontWeight: FontWeight.w600))),
      ]),
    );

String _date(dynamic v) {
  final d = DateTime.tryParse(asStr(v).length >= 10 ? asStr(v).substring(0, 10) : asStr(v));
  return d == null ? '' : DateFormat('d MMM yyyy').format(d);
}

/// Percentage items resolve against base salary, fixed items use their amount (same as web).
double _itemAmount(Map<String, dynamic> i, double base) {
  final pct = asDouble(i['percentage']);
  return pct > 0 ? base * pct / 100 : asDouble(i['amount']);
}

String _itemNote(Map<String, dynamic> i, bool showRate) {
  final pct = asDouble(i['percentage'] ?? (showRate ? i['rate'] : 0));
  final parts = <String>[
    pct > 0 ? '${pct % 1 == 0 ? pct.toInt() : pct}% ${showRate ? 'rate' : 'of base'}' : 'Fixed amount',
    if (asStr(i['effective_from']).isNotEmpty) 'from ${_date(i['effective_from'])}',
    if (asStr(i['effective_to']).isNotEmpty) 'to ${_date(i['effective_to'])}',
  ];
  return parts.join(' • ');
}

/// Payment methods: the employee may read their own (backend self-check); the
/// primary method from `my/payroll-info` is the fallback. Account numbers are masked.
class _PaymentTab extends ConsumerStatefulWidget {
  const _PaymentTab();
  @override
  ConsumerState<_PaymentTab> createState() => _PaymentTabState();
}

class _PaymentTabState extends ConsumerState<_PaymentTab> {
  late Future<List<Map<String, dynamic>>> _future = _load();

  Future<List<Map<String, dynamic>>> _load() async {
    final id = ref.session.employeeId;
    try {
      final d = unwrap(await ref.api.get('employees/$id/payment-methods'));
      final list = d is Map ? asList(d['paymentMethods'] ?? d['payment_methods'] ?? d['data']) : asList(d);
      final rows = list.map(asMap).where((m) => m.isNotEmpty).toList();
      if (rows.isNotEmpty) return rows;
    } catch (_) {}
    final info = asMap(unwrap(await ref.api.get('my/payroll-info')));
    final p = asMap(info['payment_information']);
    return p.isEmpty ? [] : [p];
  }

  Future<void> _reload() async {
    setState(() => _future = _load());
    await _future.catchError((_) => <Map<String, dynamic>>[]);
  }

  static String _mask(String v) => v.length <= 4 ? v : '****${v.substring(v.length - 4)}';

  static String _type(String t) => t.isEmpty ? 'Payment method' : t.split('_').map((w) => w.isEmpty ? w : w[0].toUpperCase() + w.substring(1)).join(' ');

  @override
  Widget build(BuildContext context) {
    return AsyncBody<List<Map<String, dynamic>>>(
      future: _future,
      onRetry: _reload,
      isEmpty: (r) => r.isEmpty,
      builder: (context, rows) => RefreshIndicator(
        onRefresh: _reload,
        child: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 120), children: [
          for (final m in rows)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: GlassCard(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    const Icon(Icons.account_balance_rounded, color: brand),
                    const SizedBox(width: 10),
                    Expanded(child: Text(_type(asStr(m['payment_type'])), style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15))),
                    if (m['is_primary'] == true || m['is_primary'] == 1) const StatusChip('Primary'),
                  ]),
                  const SizedBox(height: 8),
                  _kv('Account holder', asStr(m['account_holder_name'])),
                  if (asStr(m['bank_name']).isNotEmpty) _kv('Bank', asStr(m['bank_name'])),
                  if (asStr(m['bank_account_number']).isNotEmpty) _kv('Account number', _mask(asStr(m['bank_account_number']))),
                  if (asStr(m['iban']).isNotEmpty) _kv('IBAN', _mask(asStr(m['iban']))),
                  if (asStr(m['swift_code']).isNotEmpty) _kv('SWIFT', asStr(m['swift_code'])),
                  if (asStr(m['wallet_address']).isNotEmpty) _kv('Wallet', _mask(asStr(m['wallet_address']))),
                ]),
              ),
            ),
        ]),
      ),
    );
  }
}
