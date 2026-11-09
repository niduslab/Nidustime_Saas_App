import '../../core/ui/loader.dart';
import 'package:dio/dio.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../core/api/api_client.dart';
import '../../core/api/json.dart';
import '../../core/time/tenant_time.dart';
import '../../core/ui/fx.dart';
import '../../core/ui/kit.dart';

const _maxAttachments = 5;
const _maxFileMb = 10; // backend: 10 MB per file, jpg / jpeg / png / pdf

const _statusColors = {
  'new': Color(0xFFE09A1A),
  'under_review': Color(0xFF2563EB),
  'resolved': Color(0xFF2E9E5B),
  'dismissed': Color(0xFF7A869A),
};
const _severityColors = {
  'low': Color(0xFF7A869A),
  'medium': Color(0xFF2563EB),
  'high': Color(0xFFF08A24),
  'critical': Color(0xFFE5484D),
};

String _label(String v) => v.isEmpty ? '' : v.replaceAll('_', ' ').split(' ').map((w) => w.isEmpty ? w : w[0].toUpperCase() + w.substring(1)).join(' ');

Widget _pill(String text, Color c) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
      decoration: BoxDecoration(color: c.withValues(alpha: 0.13), borderRadius: BorderRadius.circular(20)),
      child: Text(text, style: TextStyle(color: c, fontSize: 11.5, fontWeight: FontWeight.w700)),
    );

/// Confidential incident reporting: file a report (optionally anonymous), see
/// your own reports, and check an anonymous report by its reference number.
class IncidentsScreen extends ConsumerStatefulWidget {
  const IncidentsScreen({super.key});
  @override
  ConsumerState<IncidentsScreen> createState() => _IncidentsScreenState();
}

class _IncidentsScreenState extends ConsumerState<IncidentsScreen> {
  late Future<List<Map<String, dynamic>>> _future = _load();
  final _ref = TextEditingController();
  bool _checking = false;
  Map<String, dynamic>? _checked;

  Future<List<Map<String, dynamic>>> _load() async => asList(unwrap(await ref.api.get('employee/incidents'))).map(asMap).toList();

  Future<void> _reload() async {
    setState(() => _future = _load());
    await _future.catchError((_) => <Map<String, dynamic>>[]);
  }

  @override
  void dispose() {
    _ref.dispose();
    super.dispose();
  }

  String _when(dynamic iso) {
    final d = DateTime.tryParse(asStr(iso));
    if (d == null) return '';
    final s = ref.session;
    return DateFormat('d MMM yyyy').format(instantInZone(d, s.employeeTimezone ?? s.tenantTimezone));
  }

  Future<void> _check() async {
    final code = _ref.text.trim();
    if (code.isEmpty) return;
    setState(() {
      _checking = true;
      _checked = null;
    });
    try {
      final d = asMap(unwrap(await ref.api.get('employee/incidents/status/${Uri.encodeComponent(code)}')));
      if (mounted) setState(() => _checked = d);
    } on ApiException catch (e) {
      if (mounted) toast(context, e.message, error: true);
    } finally {
      if (mounted) setState(() => _checking = false);
    }
  }

  Future<void> _report() async {
    List<Map<String, dynamic>> cats;
    try {
      cats = asList(unwrap(await ref.api.get('employee/incident-categories'))).map(asMap).toList();
    } on ApiException catch (e) {
      if (mounted) toast(context, e.message, error: true);
      return;
    }
    if (!mounted) return;
    int? catId;
    String severity = 'medium';
    bool anonymous = false;
    final title = TextEditingController();
    final desc = TextEditingController();
    final files = <PlatformFile>[];
    String? message;

    final ok = await showFormSheet(
      context,
      title: 'Report an Incident',
      submitLabel: 'Submit Report',
      fields: (set) {
        final catDesc = cats.where((c) => asInt(c['id']) == catId).map((c) => asStr(c['description'])).firstOrNull ?? '';
        return [
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: const Color(0xFFEFF4FF), border: Border.all(color: const Color(0xFFCADBFF)), borderRadius: BorderRadius.circular(12)),
            child: const Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Icon(Icons.lock_rounded, size: 18, color: Color(0xFF2563EB)),
              SizedBox(width: 8),
              Expanded(
                child: Text(
                  'This goes directly to management. Whoever is assigned to review it is kept confidential; your report will not be visible to your colleagues.',
                  style: TextStyle(fontSize: 12, color: Color(0xFF1E40AF), height: 1.3),
                ),
              ),
            ]),
          ),
          DropdownButtonFormField<int>(
            initialValue: catId,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Category *'),
            items: [for (final c in cats) DropdownMenuItem(value: asInt(c['id']), child: Text(asStr(c['name']), overflow: TextOverflow.ellipsis))],
            onChanged: (v) => set(() => catId = v),
          ),
          if (catDesc.isNotEmpty) Text(catDesc, style: const TextStyle(fontSize: 12, color: kMuted)),
          TextField(controller: title, maxLength: 255, decoration: const InputDecoration(labelText: 'Title *', hintText: 'Brief summary of what happened')),
          Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('Severity', style: TextStyle(fontWeight: FontWeight.w700)),
            const SizedBox(height: 6),
            Wrap(spacing: 8, children: [
              for (final s in const ['low', 'medium', 'high', 'critical'])
                ChoiceChip(
                  label: Text(_label(s)),
                  selected: severity == s,
                  selectedColor: _severityColors[s]!.withValues(alpha: 0.18),
                  labelStyle: TextStyle(color: severity == s ? _severityColors[s] : null, fontWeight: FontWeight.w700),
                  onSelected: (_) => set(() => severity = s),
                ),
            ]),
          ]),
          TextField(controller: desc, minLines: 4, maxLines: 8, decoration: const InputDecoration(labelText: 'Description *', hintText: 'What happened, when, where, and who was involved', alignLabelWithHint: true)),
          Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Attachments (optional, up to $_maxAttachments)', style: const TextStyle(fontWeight: FontWeight.w700)),
            const SizedBox(height: 6),
            Row(children: [
              FilledButton.tonalIcon(
                icon: const Icon(Icons.attach_file_rounded, size: 18),
                label: const Text('Attach file'),
                onPressed: files.length >= _maxAttachments
                    ? null
                    : () async {
                        final picked = await FilePicker.pickFiles(type: FileType.custom, allowedExtensions: ['jpg', 'jpeg', 'png', 'pdf']);
                        for (final f in picked) {
                          final size = await f.length() ?? 0;
                          if (!mounted) return;
                          if (size > _maxFileMb * 1024 * 1024) {
                            toast(context, '${f.name} is larger than $_maxFileMb MB.', error: true);
                          } else if (files.length < _maxAttachments) {
                            set(() => files.add(f));
                          }
                        }
                      },
              ),
              const SizedBox(width: 10),
              const Expanded(child: Text('JPG, PNG or PDF, max 10 MB each', style: TextStyle(fontSize: 11.5, color: kMuted))),
            ]),
            if (files.isNotEmpty)
              Wrap(spacing: 8, children: [
                for (var i = 0; i < files.length; i++)
                  InputChip(
                    avatar: Icon(files[i].name.toLowerCase().endsWith('.pdf') ? Icons.picture_as_pdf_rounded : Icons.image_rounded, size: 16),
                    label: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 140), child: Text(files[i].name, overflow: TextOverflow.ellipsis)),
                    onDeleted: () => set(() => files.removeAt(i)),
                  ),
              ]),
          ]),
          Container(
            decoration: BoxDecoration(color: kTile, border: Border.all(color: kTileBorder), borderRadius: BorderRadius.circular(12)),
            child: SwitchListTile(
              value: anonymous,
              onChanged: (v) => set(() => anonymous = v),
              title: const Text('Submit anonymously', style: TextStyle(fontWeight: FontWeight.w700)),
              subtitle: const Text(
                'Your identity is not attached. Anonymous reports will not appear in "My Reports": save the reference number shown after submitting to check the status later.',
                style: TextStyle(fontSize: 11.5, height: 1.3),
              ),
            ),
          ),
        ];
      },
      onSubmit: () async {
        if (catId == null) throw 'Please select a category';
        if (title.text.trim().isEmpty || desc.text.trim().isEmpty) throw 'Please provide a title and description';
        final form = FormData.fromMap({
          'incident_category_id': catId,
          'title': title.text.trim(),
          'description': desc.text.trim(),
          'severity': severity,
          'is_anonymous': anonymous ? '1' : '0',
        });
        for (var i = 0; i < files.length; i++) {
          form.files.add(MapEntry('attachments[$i]', MultipartFile.fromBytes(await files[i].readAsBytes(), filename: files[i].name)));
        }
        final res = await ref.api.post('employee/incidents', body: form);
        message = res is Map ? asStr(res['message']) : null;
      },
    );
    if (!ok || !mounted) return;
    _reload();
    final refNo = RegExp(r'Reference number:\s*(\S+)').firstMatch(message ?? '')?[1];
    if (anonymous && refNo != null) {
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
          backgroundColor: Colors.white,
          title: const Text('Report submitted', style: TextStyle(fontWeight: FontWeight.w800)),
          content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('Save this reference number. It is the only way to check the status of an anonymous report.'),
            const SizedBox(height: 12),
            SelectableText(refNo, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
          ]),
          actions: [
            TextButton(
              onPressed: () {
                Clipboard.setData(ClipboardData(text: refNo));
                toast(ctx, 'Reference number copied');
              },
              child: const Text('Copy'),
            ),
            FilledButton(onPressed: () => Navigator.pop(ctx), child: const Text('Done')),
          ],
        ),
      );
    } else if (mounted) {
      toast(context, message?.isNotEmpty == true ? message! : 'Incident reported successfully');
    }
  }

  @override
  Widget build(BuildContext context) {
    return ScreenFrame(
      title: 'Incident Reports',
      action: FloatingActionButton.extended(
        onPressed: _report,
        backgroundColor: const Color(0xFF6D5DF6),
        foregroundColor: Colors.white,
        icon: const Icon(Icons.add_rounded),
        label: const Text('Report', style: TextStyle(fontWeight: FontWeight.w700)),
      ),
      child: RefreshIndicator(
        onRefresh: _reload,
        child: ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 160), children: [
          const Text('Report a concern directly to management. The assigned reviewer is kept confidential.', style: TextStyle(color: kMuted, fontSize: 13, height: 1.3)),
          const SizedBox(height: 12),
          GlassPanel(
            radius: 16,
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('Check status of an anonymous report', style: TextStyle(fontWeight: FontWeight.w700)),
              const SizedBox(height: 10),
              Row(children: [
                Expanded(
                  child: TextField(
                    controller: _ref,
                    textInputAction: TextInputAction.search,
                    onSubmitted: (_) => _check(),
                    decoration: const InputDecoration(labelText: 'Reference number', hintText: 'e.g. INC/ACME/2026/000123', prefixIcon: Icon(Icons.search_rounded)),
                  ),
                ),
                const SizedBox(width: 10),
                FilledButton(
                  onPressed: _checking ? null : _check,
                  style: FilledButton.styleFrom(minimumSize: const Size(72, 52), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
                  child: _checking ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)) : const Text('Check'),
                ),
              ]),
              if (_checked != null) ...[
                const SizedBox(height: 12),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(color: kTile, border: Border.all(color: kTileBorder), borderRadius: BorderRadius.circular(12)),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Row(children: [
                      _pill(_label(asStr(_checked!['status'])), _statusColors[asStr(_checked!['status'])] ?? kMuted),
                      const SizedBox(width: 8),
                      Expanded(child: Text(asStr(_checked!['reference_number']), style: const TextStyle(fontSize: 12, color: kMuted), overflow: TextOverflow.ellipsis)),
                    ]),
                    if (asStr(_checked!['resolution_notes']).isNotEmpty) Padding(padding: const EdgeInsets.only(top: 8), child: Text(asStr(_checked!['resolution_notes']))),
                  ]),
                ),
              ],
            ]),
          ),
          const SizedBox(height: 18),
          const Text('My Reports', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: kInk)),
          const SizedBox(height: 10),
          FutureBuilder<List<Map<String, dynamic>>>(
            future: _future,
            builder: (context, snap) {
              if (snap.connectionState != ConnectionState.done) {
                return const Padding(padding: EdgeInsets.symmetric(vertical: 40), child: Center(child: AppLoader()));
              }
              if (snap.hasError) {
                return GlassPanel(
                  child: Column(children: [
                    const Icon(Icons.cloud_off_rounded, size: 34),
                    const SizedBox(height: 6),
                    Text('${snap.error}', textAlign: TextAlign.center),
                    const SizedBox(height: 8),
                    FilledButton(onPressed: _reload, child: const Text('Retry')),
                  ]),
                );
              }
              final rows = snap.data!;
              if (rows.isEmpty) {
                return GlassPanel(
                  padding: const EdgeInsets.symmetric(vertical: 28, horizontal: 20),
                  child: const Column(children: [
                    Icon(Icons.shield_outlined, size: 44, color: Color(0xFFB8BDD0)),
                    SizedBox(height: 10),
                    Text('No incident reports yet', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
                    SizedBox(height: 4),
                    Text('Reports you submit with your identity attached will appear here so you can track their status.', textAlign: TextAlign.center, style: TextStyle(color: kMuted, fontSize: 13)),
                  ]),
                );
              }
              return Column(children: [
                for (var i = 0; i < rows.length; i++)
                  FadeSlideIn(
                    index: i.clamp(0, 6),
                    child: Padding(padding: const EdgeInsets.only(bottom: 10), child: _card(rows[i])),
                  ),
              ]);
            },
          ),
        ]),
      ),
    );
  }

  Widget _card(Map<String, dynamic> r) {
    final status = asStr(r['status']);
    final sev = asStr(r['severity']);
    return GlassPanel(
      radius: 16,
      padding: const EdgeInsets.all(14),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Container(
          width: 42,
          height: 42,
          decoration: BoxDecoration(color: const Color(0xFF6D5DF6).withValues(alpha: 0.12), borderRadius: BorderRadius.circular(12)),
          child: const Icon(Icons.shield_rounded, color: Color(0xFF6D5DF6)),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(asStr(r['title']), maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15, color: kInk)),
            const SizedBox(height: 2),
            Text('${asStr(asMap(r['category'])['name'])}${asStr(asMap(r['category'])['name']).isEmpty ? '' : ' · '}Reported ${_when(r['created_at'])}', style: const TextStyle(fontSize: 12, color: kMuted)),
            const SizedBox(height: 8),
            Wrap(spacing: 6, runSpacing: 6, children: [
              _pill(_label(status), _statusColors[status] ?? kMuted),
              if (sev.isNotEmpty) _pill(_label(sev), _severityColors[sev] ?? kMuted),
            ]),
            if (asStr(r['resolution_notes']).isNotEmpty)
              Container(
                width: double.infinity,
                margin: const EdgeInsets.only(top: 10),
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(color: kTile, borderRadius: BorderRadius.circular(10)),
                child: Text(asStr(r['resolution_notes']), style: const TextStyle(fontSize: 12.5, height: 1.3)),
              ),
          ]),
        ),
      ]),
    );
  }
}
