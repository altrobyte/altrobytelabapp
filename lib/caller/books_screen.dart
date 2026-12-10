// Books in the Altron app (10 Dec 2026, founder: "sales ke saath expense bhi dikhega"): the month's sales from the Lab's
// invoices and the expenses from the CA ledger (Manager WhatsApp). The server shows them to the founder's phone only.

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:url_launcher/url_launcher.dart';

import '../constants/api_constants.dart';
import '../constants/app_colors.dart';

class BooksScreen extends StatefulWidget {
  final String founderKey;
  const BooksScreen({super.key, required this.founderKey});

  @override
  State<BooksScreen> createState() => _BooksScreenState();
}

class _BooksScreenState extends State<BooksScreen> {
  DateTime _month = DateTime(DateTime.now().year, DateTime.now().month);
  Map<String, dynamic>? _b;
  String _err = '';
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  String get _m => '${_month.year}-${_month.month.toString().padLeft(2, '0')}';

  Future<void> _load() async {
    setState(() { _busy = true; _err = ''; });
    try {
      final r = await http.get(Uri.parse('${ApiConstants.baseUrl}/founder/books?month=$_m'),
          headers: {'X-Founder-Key': widget.founderKey}).timeout(const Duration(seconds: 30));
      if (r.statusCode == 200) {
        _b = jsonDecode(r.body) as Map<String, dynamic>;
      } else {
        _b = null;
        _err = r.statusCode == 403 ? 'Only the founder can see the books.' : 'Could not load the books. Pull down to try again.';
      }
    } catch (_) {
      _err = 'Could not load the books. Check the internet and pull down to try again.';
    }
    if (mounted) setState(() => _busy = false);
  }

  // The month's Excel for the CA: a one-time link the browser downloads.
  Future<void> _excel() async {
    final msg = ScaffoldMessenger.of(context);
    try {
      final r = await http.get(Uri.parse('${ApiConstants.baseUrl}/founder/books/export-link?month=$_m'),
          headers: {'X-Founder-Key': widget.founderKey}).timeout(const Duration(seconds: 30));
      if (r.statusCode != 200) throw Exception();
      final path = (jsonDecode(r.body) as Map)['path'] as String;
      if (!await launchUrl(Uri.parse('${ApiConstants.baseUrl}$path'), mode: LaunchMode.externalApplication)) throw Exception();
      msg.showSnackBar(const SnackBar(content: Text('Excel is downloading. Send it to your CA from Downloads.')));
    } catch (_) {
      msg.showSnackBar(const SnackBar(content: Text('Could not make the Excel just now. Try again.')));
    }
  }

  void _shift(int d) { _month = DateTime(_month.year, _month.month + d); _load(); }

  static String rs(dynamic v) {
    final n = (v is num ? v : num.tryParse('$v') ?? 0).round();
    final s = n.abs().toString();
    String out;
    if (s.length <= 3) {
      out = s;
    } else {
      final last3 = s.substring(s.length - 3);
      var rest = s.substring(0, s.length - 3);
      final parts = <String>[];
      while (rest.length > 2) { parts.insert(0, rest.substring(rest.length - 2)); rest = rest.substring(0, rest.length - 2); }
      if (rest.isNotEmpty) parts.insert(0, rest);
      out = '${parts.join(',')},$last3';
    }
    return '${n < 0 ? '-' : ''}₹$out';
  }

  Widget _tile(String label, dynamic v, {Color? color, bool big = false}) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(children: [
          Expanded(child: Text(label, style: const TextStyle(fontSize: 14.5, color: Colors.black87))),
          Text(rs(v), style: TextStyle(fontSize: big ? 20 : 15.5, fontWeight: big ? FontWeight.w800 : FontWeight.w600, color: color)),
        ]),
      );

  Widget _card(String title, List<Widget> kids) => Card(
        margin: const EdgeInsets.only(bottom: 12),
        child: Padding(padding: const EdgeInsets.all(14), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
          const SizedBox(height: 6),
          ...kids,
        ])),
      );

  Widget _row(Map x, {String? sub}) => ListTile(
        dense: true, contentPadding: EdgeInsets.zero,
        title: Text('${x['name'] ?? ''}', maxLines: 1, overflow: TextOverflow.ellipsis),
        subtitle: Text([x['on'], sub].where((e) => e != null && '$e'.isNotEmpty).join(' · ')),
        trailing: Text(rs(x['rupees']), style: const TextStyle(fontWeight: FontWeight.w600)),
      );

  @override
  Widget build(BuildContext context) {
    const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    final b = _b, s = b?['sales'] as Map?, e = b?['expenses'] as Map?;
    return Scaffold(
      appBar: AppBar(backgroundColor: AppColors.primary, foregroundColor: Colors.white, title: const Text('Books'),
          actions: [TextButton.icon(onPressed: _excel, icon: const Icon(Icons.table_view, color: Colors.white),
              label: const Text('Excel for CA', style: TextStyle(color: Colors.white)))]),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(padding: const EdgeInsets.all(14), children: [
          Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            IconButton(onPressed: () => _shift(-1), icon: const Icon(Icons.chevron_left)),
            Text('${months[_month.month - 1]} ${_month.year}', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
            IconButton(onPressed: () => _shift(1), icon: const Icon(Icons.chevron_right)),
          ]),
          if (_busy) const LinearProgressIndicator(),
          if (_err.isNotEmpty) Padding(padding: const EdgeInsets.all(16), child: Text(_err, textAlign: TextAlign.center)),
          if (s != null && e != null) ...[
            _card('This month', [
              _tile('Received (sales)', s['received'], color: Colors.green.shade700),
              _tile('Spent (expenses)', e['total'], color: Colors.red.shade700),
              const Divider(),
              _tile('Received − spent', b!['net_received_minus_spent'], big: true),
            ]),
            _card('Sales', [
              _tile('Invoiced, before GST', s['invoiced_before_gst'], big: true),
              _tile('Invoiced incl. GST (${s['invoices']} invoices)', s['invoiced_total']),
              _tile('Payments received (${s['payments']})', s['received']),
              _tile('Unpaid, all months (${(s['unpaid'] as Map)['count']})', (s['unpaid'] as Map)['rupees'], color: Colors.orange.shade800),
              if ((s['latest'] as List).isNotEmpty) const Divider(),
              for (final x in (s['latest'] as List)) _row(x as Map),
            ]),
            _card('Expenses', [
              if (e['available'] != true)
                const Text('Expenses could not be loaded just now. Send bills on the Manager WhatsApp number; they show here.')
              else ...[
                _tile('Total spent', e['total'], big: true),
                _tile('GST paid', e['gst_paid']),
                _tile('ITC you can claim', e['itc_claimable'], color: Colors.green.shade700),
                _tile('Paid in cash', e['cash_paid']),
                if ((e['flagged'] ?? 0) > 0)
                  Padding(padding: const EdgeInsets.only(top: 4), child: Text('${e['flagged']} entries need attention',
                      style: TextStyle(color: Colors.orange.shade800, fontWeight: FontWeight.w600))),
                if ((e['by_category'] as List).isNotEmpty) const Divider(),
                for (final c in (e['by_category'] as List)) _tile('${c[0]}', c[1]),
                if ((e['latest'] as List).isNotEmpty) const Divider(),
                for (final x in (e['latest'] as List)) _row(x as Map, sub: '${x['category'] ?? ''}'),
              ],
            ]),
          ],
        ]),
      ),
    );
  }
}
