import 'package:flutter/material.dart';
import '../../services/api_service.dart';

/// The Partner Program, Refer & Earn (7 Dec 2026, founder's spec, Phase 1): who joined, which leads came through whose
/// code, every rule as a setting. Suspending, attaching a code and changing a rule each ask for a reason, which the
/// server keeps with who did it. Rewards (the ledger) start in Phase 2.
class PartnersAdminScreen extends StatefulWidget {
  const PartnersAdminScreen({super.key});
  @override
  State<PartnersAdminScreen> createState() => _PartnersAdminScreenState();
}

class _PartnersAdminScreenState extends State<PartnersAdminScreen> {
  List<dynamic> _partners = [];
  List<dynamic> _attrs = [];
  List<dynamic> _ledger = [];
  List<dynamic> _settings = [];
  bool _tdsMissing = false;
  bool _loading = true;
  String _error = '';
  final Map<String, TextEditingController> _ctrl = {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    for (final c in _ctrl.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = '';
    });
    try {
      final p = await ApiService.partnerCall('GET', '/admin/partners');
      final r = await ApiService.partnerCall('GET', '/admin/referrals');
      final s = await ApiService.partnerCall('GET', '/admin/partner-settings');
      if (!mounted) return;
      setState(() {
        _partners = (p['partners'] as List?) ?? [];
        _attrs = (r['attributions'] as List?) ?? [];
        _ledger = (r['ledger'] as List?) ?? [];
        _settings = (s['settings'] as List?) ?? [];
        _tdsMissing = s['tds_missing'] == true;
        for (final x in _settings) {
          _ctrl.putIfAbsent('${x['key']}', () => TextEditingController()).text = '${x['value'] ?? ''}';
        }
        _loading = false;
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = e is ApiException ? e.message : 'Could not load the Partner Program. Try again.';
        });
      }
    }
  }

  void _toast(String m) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));

  Future<String?> _askReason(String title, {String hint = 'Why? (kept in the audit log)'}) async {
    final c = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: Text(title),
        content: TextField(controller: c, autofocus: true, maxLength: 300, decoration: InputDecoration(hintText: hint)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Save')),
        ],
      ),
    );
    final r = c.text.trim();
    c.dispose();
    if (ok != true) return null;
    if (r.length < 3) {
      _toast('Write a short reason.');
      return null;
    }
    return r;
  }

  Future<void> _setStatus(Map p, String status) async {
    final why = await _askReason(status == 'suspended' ? 'Suspend ${p['name']}?' : 'Activate ${p['name']} again?');
    if (why == null) return;
    try {
      await ApiService.partnerCall('PUT', '/admin/partners/${p['id']}', {'status': status, 'reason': why});
      _toast(status == 'suspended' ? 'Partner suspended' : 'Partner active');
      _load();
    } catch (e) {
      _toast(e is ApiException ? e.message : 'Could not save. Try again.');
    }
  }

  Future<void> _attach() async {
    final phone = TextEditingController(), code = TextEditingController(), why = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Attach a partner code to a lead'),
        content: SizedBox(
          width: 380,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(controller: phone, decoration: const InputDecoration(labelText: 'Lead\'s WhatsApp number'), keyboardType: TextInputType.phone),
            TextField(controller: code, decoration: const InputDecoration(labelText: 'Partner code', hintText: 'ALT-RAHUL7')),
            TextField(controller: why, maxLength: 300, decoration: const InputDecoration(labelText: 'Reason', hintText: 'Said Rahul referred him, on the call of 7 Dec')),
            const Text('The "already active" rule is skipped: you vouch for it. Self-referral and the 30-day lock still apply.',
                style: TextStyle(fontSize: 12, color: Colors.black54)),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Attach')),
        ],
      ),
    );
    if (ok == true) {
      try {
        final r = await ApiService.partnerCall('POST', '/admin/referrals/attach',
            {'phone': phone.text.trim(), 'code': code.text.trim(), 'reason': why.text.trim()});
        _toast(r['ok'] == true ? 'Attached to ${r['partner']}' : 'Not attached: ${r['reason']}');
        _load();
      } catch (e) {
        _toast(e is ApiException ? e.message : 'Could not attach. Check the number, code and reason.');
      }
    }
    phone.dispose();
    code.dispose();
    why.dispose();
  }

  Future<void> _saveSettings() async {
    final why = await _askReason('Save the Partner Program settings?');
    if (why == null) return;
    try {
      final r = await ApiService.partnerCall('PUT', '/admin/partner-settings', {
        'values': {for (final e in _ctrl.entries) e.key: e.value.text.trim()},
        'reason': why,
      });
      final n = (r['changed'] as Map?)?.length ?? 0;
      _toast(n == 0 ? 'Nothing changed' : 'Saved $n setting${n == 1 ? '' : 's'}');
      _load();
    } catch (e) {
      _toast(e is ApiException ? e.message : 'Could not save. Try again.');
    }
  }

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 3,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Partner Program'),
          actions: [
            TextButton.icon(onPressed: _attach, icon: const Icon(Icons.link), label: const Text('Attach code')),
            IconButton(onPressed: _load, icon: const Icon(Icons.refresh)),
          ],
          bottom: TabBar(tabs: [
            Tab(text: 'Partners (${_partners.length})'),
            Tab(text: 'Referrals (${_attrs.length})'),
            const Tab(text: 'Settings'),
          ]),
        ),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : _error.isNotEmpty
                ? Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
                    Text(_error),
                    const SizedBox(height: 10),
                    OutlinedButton(onPressed: _load, child: const Text('Try again')),
                  ]))
                : TabBarView(children: [_partnerList(), _referrals(), _settingsForm()]),
      ),
    );
  }

  Widget _empty(String t) => Center(child: Padding(padding: const EdgeInsets.all(32), child: Text(t, textAlign: TextAlign.center)));

  Widget _chip(String t, {Color? color}) => Container(
        margin: const EdgeInsets.only(right: 6, top: 6),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(color: (color ?? Colors.blueGrey).withValues(alpha: .12), borderRadius: BorderRadius.circular(8)),
        child: Text(t, style: TextStyle(fontSize: 12, color: color ?? Colors.blueGrey.shade800, fontWeight: FontWeight.w600)),
      );

  String _rs(dynamic n) => '₹${(n is num ? n : num.tryParse('$n') ?? 0).round()}';

  Widget _partnerList() {
    if (_partners.isEmpty) return _empty('No partners yet. Anyone can join at altrobytelab.com/partner.');
    return ListView.builder(
      padding: const EdgeInsets.all(12),
      itemCount: _partners.length,
      itemBuilder: (_, i) {
        final p = _partners[i] as Map;
        final active = p['status'] == 'active';
        final flags = (p['flags'] as List?) ?? [];
        return Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Expanded(child: Text('${p['name']}', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16))),
                SelectableText('${p['code']}', style: const TextStyle(fontFamily: 'monospace', fontWeight: FontWeight.w700)),
              ]),
              const SizedBox(height: 4),
              Text('${p['phone']} · ${p['city'] ?? ''} · UPI ${p['upi_id']} · PAN ${('${p['pan'] ?? ''}').isEmpty ? 'not given' : 'on file'}',
                  style: const TextStyle(color: Colors.black54, fontSize: 13)),
              Wrap(children: [
                _chip(active ? 'Active' : 'Suspended', color: active ? Colors.green : Colors.red),
                _chip('${p['leads']} leads'),
                if ((p['invalid'] ?? 0) > 0) _chip('${p['invalid']} not counted', color: Colors.orange),
                _chip('Earned ${_rs(p['earned'])}'),
                _chip('Paid ${_rs(p['paid_out'])}'),
                for (final f in flags) _chip('⚑ $f', color: Colors.red),
              ]),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  onPressed: () => _setStatus(p, active ? 'suspended' : 'active'),
                  child: Text(active ? 'Suspend' : 'Activate'),
                ),
              ),
            ]),
          ),
        );
      },
    );
  }

  Widget _referrals() {
    if (_attrs.isEmpty && _ledger.isEmpty) return _empty('No referrals yet.');
    final color = {'valid': Colors.green, 'invalid': Colors.red, 'expired': Colors.grey};
    return ListView(padding: const EdgeInsets.all(12), children: [
      for (final a in _attrs.cast<Map>())
        Card(
          child: ListTile(
            title: Text('${(a['lead_name'] ?? '').toString().isEmpty ? a['phone'] : '${a['lead_name']} · ${a['phone']}'}'),
            subtitle: Text([
              '${a['partner']} (${a['code']}) · ${a['source']}',
              if ('${a['invalid_reason'] ?? ''}'.isNotEmpty) '${a['invalid_reason']}',
              if ('${a['by_whom'] ?? ''}'.isNotEmpty) 'by ${a['by_whom']}',
              '${a['captured_at']}'.split('T').first + (a['stage'] != null ? ' · stage ${a['stage']}' : ''),
            ].join('\n')),
            isThreeLine: true,
            trailing: _chip('${a['status']}', color: color[a['status']]),
          ),
        ),
      const Padding(
        padding: EdgeInsets.fromLTRB(4, 18, 4, 6),
        child: Text('Reward ledger', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
      ),
      if (_ledger.isEmpty)
        const Padding(padding: EdgeInsets.all(8), child: Text('No reward lines yet. Rewards are credited from paid invoices (Phase 2).'))
      else
        for (final l in _ledger.cast<Map>())
          ListTile(
            dense: true,
            title: Text('${l['partner']} · ${_rs(l['amount'])} · ${l['type']}'),
            subtitle: Text('${l['phone'] ?? ''} · ${l['note'] ?? ''}'),
            trailing: _chip('${l['status']}'),
          ),
    ]);
  }

  Widget _settingsForm() {
    return ListView(padding: const EdgeInsets.all(16), children: [
      if (_tdsMissing)
        Container(
          padding: const EdgeInsets.all(12),
          margin: const EdgeInsets.only(bottom: 12),
          decoration: BoxDecoration(color: Colors.orange.withValues(alpha: .12), borderRadius: BorderRadius.circular(10)),
          child: const Text('TDS (section 194H) rate and threshold are not set. Fill them in once the CA confirms; payouts will '
              'show a TDS warning until then.'),
        ),
      for (final s in _settings.cast<Map>())
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: TextField(
            controller: _ctrl['${s['key']}'],
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(labelText: '${s['label']}', helperText: 'Default ${s['default'] == '' ? '(blank)' : s['default']}',
                border: const OutlineInputBorder()),
          ),
        ),
      Align(alignment: Alignment.centerRight, child: FilledButton(onPressed: _saveSettings, child: const Text('Save settings'))),
    ]);
  }
}
