import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:local_auth/local_auth.dart';
import 'package:screen_protector/screen_protector.dart';

import '../../core/api/json.dart';
import '../../core/theme/glass.dart';
import '../../core/ui/kit.dart';

String _m(dynamic v, String cur) => '$cur ${asDouble(v).toStringAsFixed(2)}';

/// Payroll is the most sensitive module: device re-auth before any figure is
/// fetched, screenshots/recents-preview blocked, nothing persisted locally.
/// Only `/my/*` endpoints are used (the web `payslip-reports` route has no
/// ownership check). Payslip PDF download is blocked: no working backend route.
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
    ScreenProtector.protectDataLeakageOn();
    _authenticate();
  }

  @override
  void dispose() {
    ScreenProtector.protectDataLeakageOff();
    super.dispose();
  }

  Future<void> _authenticate() async {
    final auth = LocalAuthentication();
    try {
      // No lock screen enrolled: nothing to challenge with, so allow in
      // (the session itself is already authenticated).
      if (!await auth.isDeviceSupported()) {
        setState(() => _unlocked = true);
        return;
      }
      final ok = await auth.authenticate(localizedReason: 'Confirm your identity to view payroll');
      if (mounted) setState(() => _unlocked = ok);
    } catch (e) {
      if (mounted) {
        setState(() {
          _unlocked = false;
          _authError = '$e';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_unlocked == true) return const _PayrollTabs();
    return ScreenFrame(
      title: 'My Payroll',
      child: Center(
        child: _unlocked == null
            ? const CircularProgressIndicator()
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
      length: 2,
      child: ScreenFrame(
        title: 'My Payroll',
        bottom: const TabBar(tabs: [Tab(text: 'Payslips'), Tab(text: 'Salary')]),
        child: const TabBarView(children: [_PayslipsTab(), _SalaryTab()]),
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
          if (i >= _rows.length) return const Padding(padding: EdgeInsets.all(16), child: Center(child: CircularProgressIndicator()));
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
              const Opacity(
                opacity: 0.7,
                child: GlassCard(child: Text('PDF download is not available yet: the server has no working payslip PDF endpoint.')),
              ),
            ]);
          },
        ),
      ),
    );
  }
}

class _SalaryTab extends ConsumerStatefulWidget {
  const _SalaryTab();
  @override
  ConsumerState<_SalaryTab> createState() => _SalaryTabState();
}

class _SalaryTabState extends ConsumerState<_SalaryTab> {
  late Future<Map<String, dynamic>> _future = _load();
  Future<Map<String, dynamic>> _load() async => asMap(unwrap(await ref.api.get('my/salary')));

  @override
  Widget build(BuildContext context) {
    return AsyncBody<Map<String, dynamic>>(
      future: _future,
      onRetry: () => setState(() { _future = _load(); }),
      builder: (context, d) {
        final p = asMap(d['profile']);
        final cur = asStr(p['currency']);
        Widget lines(String title, dynamic list) {
          final items = asList(list).map(asMap).toList();
          if (items.isEmpty) return const SizedBox.shrink();
          return Padding(
            padding: const EdgeInsets.only(top: 12),
            child: GlassCard(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title, style: Theme.of(context).textTheme.titleMedium),
                const SizedBox(height: 6),
                for (final i in items)
                  Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                    Flexible(child: Text(asStr(i['name'] ?? i['title']))),
                    Text(asStr(i['amount'] ?? i['value'])),
                  ]),
              ]),
            ),
          );
        }

        return ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 120), children: [
          GlassCard(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Basic salary', style: Theme.of(context).textTheme.labelMedium),
              Text(_m(p['basic_salary'], cur), style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700, color: brand)),
              Text('${asStr(p['pay_frequency'])} · effective ${asStr(p['effective_from']).split('T').first}'),
              if (asStr(asMap(d['salary_structure'])['name']).isNotEmpty) Text('Structure: ${asStr(asMap(d['salary_structure'])['name'])}'),
            ]),
          ),
          lines('Allowances', d['allowances']),
          lines('Deductions', d['deductions']),
        ]);
      },
    );
  }
}
