// Milk Monitoring Solutions: the screens. Features (whatsapp, voice, bluetooth, usb) are switched on per dairy by
// Altrobyte; a feature that is off is simply not shown, so the base app stays simple.

import 'dart:async';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import 'dairy_main.dart';
import 'dairy_store.dart';

DairyStore get _s => DairyStore.i;

void toast(BuildContext c, String m, {bool bad = false}) => ScaffoldMessenger.of(c)
  ..hideCurrentSnackBar()
  ..showSnackBar(SnackBar(content: Text(m), backgroundColor: bad ? kRed : kInk, behavior: SnackBarBehavior.floating));

/// Runs a save with a "Saving…" box over the screen, so nobody taps Save twice while the server answers.
Future<T> busy<T>(BuildContext c, Future<T> f) async {
  showDialog<void>(context: c, barrierDismissible: false, builder: (_) => const PopScope(canPop: false, child: Center(
      child: Card(child: Padding(padding: EdgeInsets.all(22), child: Row(mainAxisSize: MainAxisSize.min, children: [
        SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 3)), SizedBox(width: 16),
        Text('Saving…', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
      ]))))));
  try {
    return await f;
  } finally {
    if (c.mounted) Navigator.of(c, rootNavigator: true).pop();
  }
}

String niceDay(String d) {
  final p = d.split('-');
  return p.length == 3 ? '${p[2]}/${p[1]}/${p[0]}' : d;
}

/// Numbers like 10, 10.5 or 3,8 (some keyboards type a comma for the decimal point); the comma becomes a point.
final _decimal = TextInputFormatter.withFunction((old, nu) {
  final t = nu.text.replaceAll(',', '.');
  if (!RegExp(r'^\d{0,4}(\.\d{0,2})?$').hasMatch(t)) return old;
  return nu.copyWith(text: t);
});

final _tts = FlutterTts();
final _player = AudioPlayer();
final _clips = <String, Uint8List>{};

/// Speak an entry. Jarvis's natural voice from the cloud, piece by piece (each piece is made once and kept, on the
/// server and here); the phone's own voice when offline or when the cloud is slow.
Future<void> say(List<String> pieces) async {
  if (!_s.on('voice')) return;
  try {
    final audio = <Uint8List>[];
    for (final p in pieces) {
      var b = _clips[p];
      if (b == null) {
        final got = await _s.speech(p);
        if (got == null) throw 'offline';
        b = Uint8List.fromList(got);
        if (_clips.length > 400) _clips.remove(_clips.keys.first);
        _clips[p] = b;
      }
      audio.add(b);
    }
    for (final b in audio) {
      await _player.play(BytesSource(b, mimeType: 'audio/wav'));
      await _player.onPlayerComplete.first.timeout(const Duration(seconds: 8));
    }
  } catch (_) {
    try {
      await _tts.setLanguage('hi-IN');
      await _tts.setSpeechRate(0.5);
      await _tts.speak(pieces.join(', '));
    } catch (_) {}
  }
}

Future<void> openWhatsApp(BuildContext context, String phone, String text) async {
  final d = phone.replaceAll(RegExp(r'\D'), '');
  final to = d.length == 10 ? '91$d' : d;
  final uri = Uri.parse('https://wa.me/$to?text=${Uri.encodeComponent(text)}');
  if (!await launchUrl(uri, mode: LaunchMode.externalApplication) && context.mounted) {
    toast(context, 'WhatsApp could not open on this phone.', bad: true);
  }
}

Widget _seg<T>(List<(T, String)> items, T value, ValueChanged<T> onChanged) => SegmentedButton<T>(
      segments: [for (final i in items) ButtonSegment(value: i.$1, label: Text(i.$2))],
      selected: {value},
      showSelectedIcon: false,
      onSelectionChanged: (v) => onChanged(v.first),
      style: ButtonStyle(visualDensity: VisualDensity.compact, backgroundColor: WidgetStateProperty.resolveWith(
          (st) => st.contains(WidgetState.selected) ? kTeal.withValues(alpha: .15) : Colors.white)),
    );

Future<DateTime?> pickDay(BuildContext c, DateTime d) =>
    showDatePicker(context: c, initialDate: d, firstDate: DateTime(2024), lastDate: DateTime.now().add(const Duration(days: 1)));

// ── Collection ─────────────────────────────────────────────────────────────────

class CollectionScreen extends StatefulWidget {
  const CollectionScreen({super.key});
  @override
  State<CollectionScreen> createState() => _CollectionScreenState();
}

class _CollectionScreenState extends State<CollectionScreen> {
  DateTime _day = DateTime.now();
  String _shift = DateTime.now().hour < 14 ? 'M' : 'E';
  String _animal = 'cow';
  final _code = TextEditingController(), _l = TextEditingController(), _f = TextEditingController(), _n = TextEditingController();
  final _codeFocus = FocusNode(), _lFocus = FocusNode(), _fFocus = FocusNode(), _nFocus = FocusNode();
  Farmer? _farmer;
  List<Map<String, dynamic>> _list = [];
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  Future<void> _reload() async {
    final l = await _s.collections(dayKey(_day), _shift);
    if (mounted) setState(() => _list = l);
  }

  double get _liters => double.tryParse(_l.text) ?? 0;
  double get _fat => double.tryParse(_f.text) ?? 0;
  double get _snf => double.tryParse(_n.text) ?? 0;
  double get _rate => _s.rates[_animal]?.of(_fat, _snf) ?? 0;

  void _pickFarmer(Farmer? f) {
    setState(() {
      _farmer = f;
      if (f != null) {
        _animal = f.animal;
        _code.text = '${f.code}';
      }
    });
    if (f != null) _lFocus.requestFocus();
  }

  Future<void> _search() async {
    final f = await showModalBottomSheet<Farmer>(context: context, isScrollControlled: true, builder: (_) => const _FarmerPicker());
    if (f != null) _pickFarmer(f);
  }

  Future<void> _save() async {
    final f = _farmer;
    if (f == null) return toast(context, 'Enter the farmer code first.', bad: true);
    if (_liters <= 0) return toast(context, 'Enter the litres.', bad: true);
    if (_fat <= 0 || _fat > 15 || _snf <= 0 || _snf > 15) return toast(context, 'Check FAT and SNF.', bad: true);
    if (_list.any((x) => x['customer_id'] == f.id && x['animal'] == _animal)) {
      final again = await showDialog<bool>(context: context, builder: (c) => AlertDialog(
          title: const Text('Already entered'),
          content: Text('${f.name} already has a ${_animal == 'cow' ? 'cow' : 'buffalo'} entry in this shift. Add another?'),
          actions: [TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('No')),
            FilledButton(onPressed: () => Navigator.pop(c, true), style: FilledButton.styleFrom(minimumSize: const Size(80, 44)), child: const Text('Add'))]));
      if (again != true || !mounted) return;
    }
    setState(() => _saving = true);
    try {
      final e = await _s.addCollection(farmer: f, day: dayKey(_day), shift: _shift, animal: _animal,
          liters: _liters, fat: _fat, snf: _snf);
      HapticFeedback.mediumImpact();
      say([f.name, '${_liters.toStringAsFixed(1)} लीटर', '${numOf(e['amount']).round()} रुपये']);
      if (!mounted) return;
      final slip = '${_s.centre['name']}\n${niceDay(dayKey(_day))} ${_shift == 'M' ? 'Morning' : 'Evening'}\n'
          '${f.code} ${f.name}\n${_animal == 'cow' ? 'Cow' : 'Buffalo'}: ${_liters.toStringAsFixed(2)} L, FAT ${_fat.toStringAsFixed(1)}, SNF ${_snf.toStringAsFixed(1)}\n'
          'Rate ${money(numOf(e['rate']))} = ${money(numOf(e['amount']))}';
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(
          behavior: SnackBarBehavior.floating, backgroundColor: kGreen,
          content: Text('Saved: ${f.name}  ${money(numOf(e['amount']))}'),
          action: _s.on('whatsapp') && f.phone.isNotEmpty
              ? SnackBarAction(label: 'WhatsApp slip', textColor: Colors.white, onPressed: () => openWhatsApp(context, f.phone, slip))
              : null,
        ));
      _code.clear(); _l.clear(); _f.clear(); _n.clear();
      setState(() => _farmer = null);
      _codeFocus.requestFocus();
      _reload();
    } on DairyError catch (e) {
      if (mounted) toast(context, e.message, bad: true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Widget _box(String label, TextEditingController c, FocusNode fn, FocusNode? next, {bool big = false}) => Expanded(
        child: TextField(
          controller: c, focusNode: fn, textAlign: TextAlign.center,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          inputFormatters: [_decimal],
          style: TextStyle(fontSize: big ? 26 : 24, fontWeight: FontWeight.w700, color: kInk),
          decoration: InputDecoration(labelText: label, contentPadding: const EdgeInsets.symmetric(vertical: 16)),
          textInputAction: next == null ? TextInputAction.done : TextInputAction.next,
          onChanged: (_) => setState(() {}),
          onSubmitted: (_) => next == null ? _save() : next.requestFocus(),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final tl = _list.fold<double>(0, (a, e) => a + numOf(e['liters']));
    final ta = _list.fold<double>(0, (a, e) => a + numOf(e['amount']));
    return Scaffold(
      appBar: AppBar(title: const Text('Milk collection')),
      body: ListView(padding: const EdgeInsets.fromLTRB(16, 0, 16, 24), children: [
        Row(children: [
          ActionChip(avatar: const Icon(Icons.calendar_month, size: 18), label: Text(niceDay(dayKey(_day))),
              onPressed: () async { final d = await pickDay(context, _day); if (d != null) { setState(() => _day = d); _reload(); } }),
          const SizedBox(width: 8),
          Expanded(child: _seg([('M', 'Morning'), ('E', 'Evening')], _shift, (v) { setState(() => _shift = v); _reload(); })),
        ]),
        const SizedBox(height: 10),
        _seg([('cow', 'Cow  गाय'), ('buffalo', 'Buffalo  भैंस')], _animal, (v) => setState(() => _animal = v)),
        const SizedBox(height: 14),
        Row(children: [
          SizedBox(width: 110, child: TextField(
            controller: _code, focusNode: _codeFocus, autofocus: true, keyboardType: TextInputType.number,
            style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w700),
            decoration: const InputDecoration(labelText: 'Code'),
            onChanged: (v) => setState(() { _farmer = _s.byCode(int.tryParse(v) ?? -1); if (_farmer != null) _animal = _farmer!.animal; }),
            onSubmitted: (_) => _farmer == null ? _search() : _lFocus.requestFocus(),
          )),
          const SizedBox(width: 10),
          Expanded(child: InkWell(
            onTap: _search,
            child: Container(height: 62, padding: const EdgeInsets.symmetric(horizontal: 14), alignment: Alignment.centerLeft,
              decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14), border: Border.all(color: const Color(0xFFDCE3EA))),
              child: Row(children: [
                Expanded(child: Text(_farmer?.name ?? 'Search farmer', maxLines: 1, overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 17, fontWeight: _farmer == null ? FontWeight.w400 : FontWeight.w700, color: _farmer == null ? kSoft : kInk))),
                const Icon(Icons.search, color: kSoft),
              ])),
          )),
        ]),
        const SizedBox(height: 14),
        Row(children: [
          _box('Litres', _l, _lFocus, _fFocus, big: true), const SizedBox(width: 8),
          _box('FAT', _f, _fFocus, _nFocus), const SizedBox(width: 8),
          _box('SNF', _n, _nFocus, null),
        ]),
        const SizedBox(height: 12),
        Card(child: Padding(padding: const EdgeInsets.all(14), child: Row(children: [
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('Rate / litre', style: TextStyle(color: kSoft)),
            Text(money(_rate), style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: kTeal)),
          ])),
          Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
            const Text('Amount', style: TextStyle(color: kSoft)),
            Text(money(_rate * _liters), style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w800, color: kGreen)),
          ]),
        ]))),
        const SizedBox(height: 12),
        FilledButton.icon(onPressed: _saving ? null : _save, icon: const Icon(Icons.check_circle), label: const Text('Save  ·  सेव करें')),
        const SizedBox(height: 20),
        Row(children: [
          Text(count(_list.length, 'entry', 'entries'), style: const TextStyle(fontWeight: FontWeight.w700, color: kInk)),
          if (_list.isNotEmpty) const Text('  · long-press to delete', style: TextStyle(color: kSoft, fontSize: 12)),
          const Spacer(),
          Text('${tl.toStringAsFixed(1)} L  ·  ${money(ta)}', style: const TextStyle(fontWeight: FontWeight.w700, color: kTeal)),
        ]),
        const SizedBox(height: 8),
        for (final e in _list) _CollectionTile(e: e, onDelete: () async {
          final ok = await showDialog<bool>(context: context, builder: (c) => AlertDialog(
              title: const Text('Delete this entry?'),
              actions: [TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('No')),
                FilledButton(onPressed: () => Navigator.pop(c, true), style: FilledButton.styleFrom(minimumSize: const Size(80, 44), backgroundColor: kRed), child: const Text('Delete'))]));
          if (ok == true) { await _s.removeCollection(e); _reload(); }
        }),
      ]),
    );
  }
}

class _CollectionTile extends StatelessWidget {
  final Map<String, dynamic> e;
  final VoidCallback onDelete;
  const _CollectionTile({required this.e, required this.onDelete});
  @override
  Widget build(BuildContext context) {
    final f = _s.byId(e['customer_id'] as int);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Card(child: ListTile(
        onLongPress: onDelete,
        leading: CircleAvatar(backgroundColor: kTeal.withValues(alpha: .12), child: Text('${f?.code ?? '?'}', style: const TextStyle(color: kTeal, fontWeight: FontWeight.w700))),
        title: Text(f?.name ?? 'Farmer', style: const TextStyle(fontWeight: FontWeight.w700)),
        subtitle: Text('${e['animal'] == 'cow' ? 'Cow' : 'Buffalo'} · FAT ${numOf(e['fat']).toStringAsFixed(1)} · SNF ${numOf(e['snf']).toStringAsFixed(1)}'
            '${e['pending'] == true ? '  · waiting to send' : ''}'),
        trailing: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.end, children: [
          Text(money(numOf(e['amount'])), style: const TextStyle(fontWeight: FontWeight.w800, color: kGreen, fontSize: 16)),
          Text('${numOf(e['liters']).toStringAsFixed(2)} L × ${numOf(e['rate']).toStringAsFixed(2)}', style: const TextStyle(color: kSoft, fontSize: 12)),
        ]),
      )),
    );
  }
}

class _FarmerPicker extends StatefulWidget {
  const _FarmerPicker();
  @override
  State<_FarmerPicker> createState() => _FarmerPickerState();
}

class _FarmerPickerState extends State<_FarmerPicker> {
  String _q = '';
  @override
  Widget build(BuildContext context) {
    final q = _q.toLowerCase();
    final list = _s.farmers.where((f) => f.active && (q.isEmpty || f.name.toLowerCase().contains(q) || '${f.code}' == q || f.phone.contains(q))).toList();
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: SizedBox(height: MediaQuery.of(context).size.height * .75, child: Column(children: [
        Padding(padding: const EdgeInsets.all(16), child: TextField(autofocus: true,
            decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Code, name or mobile'),
            onChanged: (v) => setState(() => _q = v.trim()))),
        Expanded(child: ListView(children: [
          for (final f in list)
            ListTile(leading: CircleAvatar(child: Text('${f.code}')), title: Text(f.name), subtitle: Text(f.animal == 'cow' ? 'Cow' : 'Buffalo'),
                onTap: () => Navigator.pop(context, f)),
        ])),
      ])),
    );
  }
}

// ── Farmers ────────────────────────────────────────────────────────────────────

class FarmersScreen extends StatefulWidget {
  const FarmersScreen({super.key});
  @override
  State<FarmersScreen> createState() => _FarmersScreenState();
}

class _FarmersScreenState extends State<FarmersScreen> {
  String _q = '';

  Future<void> _edit([Farmer? f]) async {
    final name = TextEditingController(text: f?.name ?? ''), phone = TextEditingController(text: f?.phone ?? ''), code = TextEditingController();
    String animal = f?.animal ?? 'cow';
    bool active = f?.active ?? true;
    final ok = await showModalBottomSheet<bool>(context: context, isScrollControlled: true, builder: (c) => StatefulBuilder(builder: (c, set) => Padding(
      padding: EdgeInsets.fromLTRB(20, 20, 20, MediaQuery.of(c).viewInsets.bottom + 20),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(f == null ? 'Add farmer' : 'Edit ${f.code}', style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700, color: kInk)),
        const SizedBox(height: 14),
        if (f == null) ...[TextField(controller: code, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Code (leave empty for next number)')), const SizedBox(height: 10)],
        TextField(controller: name, autofocus: f == null, decoration: const InputDecoration(labelText: 'Name')),
        const SizedBox(height: 10),
        TextField(controller: phone, keyboardType: TextInputType.phone, decoration: const InputDecoration(labelText: 'Mobile (for WhatsApp bills)')),
        const SizedBox(height: 10),
        _seg([('cow', 'Cow'), ('buffalo', 'Buffalo')], animal, (v) => set(() => animal = v)),
        if (f != null) SwitchListTile(value: active, onChanged: (v) => set(() => active = v), title: const Text('Active')),
        const SizedBox(height: 12),
        FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Save')),
      ]),
    )));
    if (ok != true || !mounted) return;
    if (name.text.trim().isEmpty) return toast(context, 'Enter the farmer\'s name.', bad: true);
    try {
      await busy(context, f == null
          ? _s.addFarmer(name.text.trim(), phone.text.trim(), animal, int.tryParse(code.text.trim()))
          : _s.editFarmer(f.id, {'name': name.text.trim(), 'phone': phone.text.trim(), 'animal': animal, 'active': active}));
      if (mounted) { setState(() {}); toast(context, 'Saved'); }
    } on DairyError catch (e) {
      if (mounted) toast(context, e.message, bad: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final q = _q.toLowerCase();
    final list = _s.farmers.where((f) => q.isEmpty || f.name.toLowerCase().contains(q) || '${f.code}' == q || f.phone.contains(q)).toList();
    return Scaffold(
      appBar: AppBar(title: Text('Farmers (${_s.farmers.length})')),
      floatingActionButton: FloatingActionButton.extended(onPressed: () => _edit(), backgroundColor: kTeal, foregroundColor: Colors.white,
          icon: const Icon(Icons.person_add), label: const Text('Add')),
      body: Column(children: [
        Padding(padding: const EdgeInsets.fromLTRB(16, 0, 16, 8), child: TextField(
            decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Code, name or mobile'),
            onChanged: (v) => setState(() => _q = v.trim()))),
        Expanded(child: ListView.separated(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 90),
          itemCount: list.length,
          separatorBuilder: (_, __) => const SizedBox(height: 8),
          itemBuilder: (_, i) {
            final f = list[i];
            return Card(child: ListTile(
              onTap: () => _edit(f),
              leading: CircleAvatar(backgroundColor: kTeal.withValues(alpha: .12), child: Text('${f.code}', style: const TextStyle(color: kTeal, fontWeight: FontWeight.w700))),
              title: Text(f.name, style: TextStyle(fontWeight: FontWeight.w700, color: f.active ? kInk : kSoft)),
              subtitle: Text('${f.animal == 'cow' ? 'Cow' : 'Buffalo'}${f.phone.isNotEmpty ? ' · ${f.phone}' : ''}${f.active ? '' : ' · inactive'}'),
              trailing: f.phone.isEmpty ? null : IconButton(icon: const Icon(Icons.call, color: kTeal),
                  onPressed: () => launchUrl(Uri.parse('tel:${f.phone}'))),
            ));
          },
        )),
      ]),
    );
  }
}

// ── Rate chart ─────────────────────────────────────────────────────────────────

class RateScreen extends StatefulWidget {
  const RateScreen({super.key});
  @override
  State<RateScreen> createState() => _RateScreenState();
}

class _RateScreenState extends State<RateScreen> {
  String _animal = 'cow';
  final _c = {for (final k in ['base', 'fat', 'snf', 'fs', 'ss', 'min']) k: TextEditingController()};

  @override
  void initState() {
    super.initState();
    _fill();
  }

  void _fill() {
    final r = _s.rates[_animal];
    _c['base']!.text = r?.base.toStringAsFixed(2) ?? '';
    _c['fat']!.text = r?.fatBase.toStringAsFixed(1) ?? '';
    _c['snf']!.text = r?.snfBase.toStringAsFixed(1) ?? '';
    _c['fs']!.text = r?.fatStep.toStringAsFixed(2) ?? '';
    _c['ss']!.text = r?.snfStep.toStringAsFixed(2) ?? '';
    _c['min']!.text = r?.minRate.toStringAsFixed(2) ?? '0';
  }

  Rate? get _draft {
    final v = {for (final e in _c.entries) e.key: double.tryParse(e.value.text)};
    if (v.values.any((x) => x == null)) return null;
    return Rate(v['base']!, v['fat']!, v['snf']!, v['fs']!, v['ss']!, v['min']!);
  }

  Future<void> _save() async {
    final r = _draft;
    if (r == null) return toast(context, 'Fill every box with a number.', bad: true);
    try {
      await busy(context, _s.saveRate(_animal, r));
      if (mounted) toast(context, 'Rate saved. New entries use it.');
    } on DairyError catch (e) {
      if (mounted) toast(context, e.message, bad: true);
    }
  }

  Widget _f(String k, String label) => Expanded(child: TextField(controller: _c[k],
      keyboardType: const TextInputType.numberWithOptions(decimal: true), inputFormatters: [_decimal],
      decoration: InputDecoration(labelText: label), onChanged: (_) => setState(() {})));

  @override
  Widget build(BuildContext context) {
    final r = _draft;
    final fb = r?.fatBase ?? (_animal == 'cow' ? 3.5 : 6.0), sb = r?.snfBase ?? 8.5;
    final fats = [for (var i = -5; i <= 10; i++) double.parse((fb + i / 10).toStringAsFixed(1))].where((x) => x > 0).toList();
    final snfs = [for (var i = -5; i <= 5; i++) double.parse((sb + i / 10).toStringAsFixed(1))].where((x) => x > 0).toList();
    return Scaffold(
      appBar: AppBar(title: const Text('Rate chart')),
      body: ListView(padding: const EdgeInsets.fromLTRB(16, 0, 16, 24), children: [
        _seg([('cow', 'Cow'), ('buffalo', 'Buffalo')], _animal, (v) => setState(() { _animal = v; _fill(); })),
        const SizedBox(height: 14),
        const Text('Rate at the base FAT and SNF, and how much it goes up (or down) for every 0.1.', style: TextStyle(color: kSoft)),
        const SizedBox(height: 12),
        Row(children: [_f('base', 'Base rate ₹'), const SizedBox(width: 8), _f('fat', 'Base FAT'), const SizedBox(width: 8), _f('snf', 'Base SNF')]),
        const SizedBox(height: 10),
        Row(children: [_f('fs', 'FAT step ₹'), const SizedBox(width: 8), _f('ss', 'SNF step ₹'), const SizedBox(width: 8), _f('min', 'Lowest ₹')]),
        const SizedBox(height: 12),
        FilledButton(onPressed: _save, child: const Text('Save rate')),
        const SizedBox(height: 18),
        const Text('Chart (FAT down, SNF across)', style: TextStyle(fontWeight: FontWeight.w700, color: kInk)),
        const SizedBox(height: 8),
        if (r != null)
          Card(child: SingleChildScrollView(scrollDirection: Axis.horizontal, child: DataTable(
            headingRowHeight: 40, dataRowMinHeight: 34, dataRowMaxHeight: 34, columnSpacing: 14, horizontalMargin: 10,
            headingRowColor: WidgetStatePropertyAll(kTeal.withValues(alpha: .1)),
            columns: [const DataColumn(label: Text('FAT\\SNF')), for (final s in snfs) DataColumn(label: Text(s.toStringAsFixed(1)))],
            rows: [for (final f in fats) DataRow(cells: [
              DataCell(Text(f.toStringAsFixed(1), style: const TextStyle(fontWeight: FontWeight.w700))),
              for (final s in snfs) DataCell(Text(r.of(f, s).toStringAsFixed(2))),
            ])],
          ))),
      ]),
    );
  }
}

// ── Feed, advance, deduction, payment ──────────────────────────────────────────

const _kinds = [('feed', 'Feed', 'पशु आहार'), ('advance', 'Advance', 'एडवांस'), ('deduction', 'Cut', 'कटौती'), ('payment', 'Paid', 'भुगतान')];

class LedgerScreen extends StatefulWidget {
  const LedgerScreen({super.key});
  @override
  State<LedgerScreen> createState() => _LedgerScreenState();
}

class _LedgerScreenState extends State<LedgerScreen> {
  String _kind = 'feed';
  Farmer? _farmer;
  Map<String, dynamic>? _product;
  final _code = TextEditingController(), _qty = TextEditingController(text: '1'), _amt = TextEditingController(), _note = TextEditingController();
  List<Map<String, dynamic>> _recent = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      await _s.sync();
      final r = await _s.api('GET', '/ledger');
      _recent = ((r['items'] as List)).map((x) => Map<String, dynamic>.from(x as Map)).toList();
    } catch (_) {}
    final pend = [for (final e in _s.entries) if (e['type'] == 'led' && e['synced'] != true && _s.mine(e)) Map<String, dynamic>.from(e['data'] as Map)..['pending'] = true];
    if (mounted) setState(() => _recent = [...pend, ..._recent]);
  }

  double get _amount => _kind == 'feed' && _product != null
      ? numOf(_product!['price']) * (double.tryParse(_qty.text) ?? 0)
      : double.tryParse(_amt.text) ?? 0;

  Future<void> _save() async {
    final f = _farmer;
    if (f == null) return toast(context, 'Enter the farmer code.', bad: true);
    if (_amount <= 0) return toast(context, 'Enter the amount.', bad: true);
    final feed = _kind == 'feed' && _product != null;
    try {
      await _s.addLedger(farmer: f, day: dayKey(DateTime.now()), kind: _kind,
          note: feed ? '${_product!['name']}' : _note.text.trim(),
          qty: feed ? (double.tryParse(_qty.text) ?? 1) : 1, rate: feed ? numOf(_product!['price']) : _amount, amount: _amount);
    } on DairyError catch (e) {
      if (mounted) toast(context, e.message, bad: true);
      return;
    }
    if (!mounted) return;
    toast(context, 'Saved: ${f.name}  ${money(_amount)}');
    setState(() { _farmer = null; _code.clear(); _amt.clear(); _note.clear(); _qty.text = '1'; });
    _load();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Feed & advance')),
      body: ListView(padding: const EdgeInsets.fromLTRB(16, 0, 16, 24), children: [
        _seg([for (final k in _kinds) (k.$1, k.$2)], _kind, (v) => setState(() => _kind = v)),
        const SizedBox(height: 14),
        Row(children: [
          SizedBox(width: 110, child: TextField(controller: _code, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Code'),
              onChanged: (v) => setState(() => _farmer = _s.byCode(int.tryParse(v) ?? -1)))),
          const SizedBox(width: 10),
          Expanded(child: Text(_farmer?.name ?? 'Farmer name shows here', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: _farmer == null ? kSoft : kInk))),
        ]),
        const SizedBox(height: 10),
        if (_kind == 'feed' && _s.products.isNotEmpty) ...[
          DropdownButtonFormField<Map<String, dynamic>>(
            initialValue: _product, isExpanded: true,
            decoration: const InputDecoration(labelText: 'Item'),
            items: [for (final p in _s.products) DropdownMenuItem(value: p, child: Text('${p['name']}  ·  ${money(numOf(p['price']))}'))],
            onChanged: (v) => setState(() => _product = v)),
          const SizedBox(height: 10),
          TextField(controller: _qty, keyboardType: const TextInputType.numberWithOptions(decimal: true), inputFormatters: [_decimal], decoration: const InputDecoration(labelText: 'Quantity'), onChanged: (_) => setState(() {})),
        ] else ...[
          TextField(controller: _amt, keyboardType: const TextInputType.numberWithOptions(decimal: true), inputFormatters: [_decimal], decoration: const InputDecoration(labelText: 'Amount ₹'), onChanged: (_) => setState(() {})),
          const SizedBox(height: 10),
          TextField(controller: _note, decoration: const InputDecoration(labelText: 'Note (optional)')),
        ],
        const SizedBox(height: 12),
        FilledButton(onPressed: _save, child: Text('Save  ${money(_amount)}')),
        const SizedBox(height: 20),
        const Text('Last 10 days', style: TextStyle(fontWeight: FontWeight.w700, color: kInk)),
        const SizedBox(height: 8),
        for (final e in _recent)
          Padding(padding: const EdgeInsets.only(bottom: 8), child: Card(child: ListTile(
            title: Text('${_s.byId(e['customer_id'] as int)?.name ?? 'Farmer'} · ${_kinds.firstWhere((k) => k.$1 == e['kind'], orElse: () => _kinds.first).$2}'),
            subtitle: Text('${niceDay('${e['day']}')}${'${e['note'] ?? ''}'.isNotEmpty ? ' · ${e['note']}' : ''}${e['pending'] == true ? ' · waiting to send' : ''}'),
            trailing: Text(money(numOf(e['amount'])), style: const TextStyle(fontWeight: FontWeight.w800, color: kRed)),
          ))),
      ]),
    );
  }
}

// ── Bills ──────────────────────────────────────────────────────────────────────

class BillsScreen extends StatefulWidget {
  const BillsScreen({super.key});
  @override
  State<BillsScreen> createState() => _BillsScreenState();
}

class _BillsScreenState extends State<BillsScreen> {
  late DateTimeRange _r;
  Map<String, dynamic>? _data;
  String _error = '';

  @override
  void initState() {
    super.initState();
    final days = (_s.centre['bill_days'] as num?)?.toInt() ?? 10;
    final now = DateTime.now();
    final end = DateTime(now.year, now.month, now.day);
    _r = DateTimeRange(start: end.subtract(Duration(days: days - 1)), end: end);
    _load();
  }

  Future<void> _load() async {
    setState(() => _error = '');
    try {
      await _s.sync();
      final r = await _s.api('GET', '/bills?start=${dayKey(_r.start)}&end=${dayKey(_r.end)}');
      _data = Map<String, dynamic>.from(r as Map);
    } on DairyError catch (e) {
      _error = e.message;
    }
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final items = (_data?['items'] as List?) ?? [];
    final t = (_data?['total'] as Map?) ?? {};
    return Scaffold(
      appBar: AppBar(title: const Text('Bills')),
      body: RefreshIndicator(onRefresh: _load, child: ListView(padding: const EdgeInsets.fromLTRB(16, 0, 16, 24), children: [
        ActionChip(avatar: const Icon(Icons.date_range, size: 18), label: Text('${niceDay(dayKey(_r.start))}  to  ${niceDay(dayKey(_r.end))}'),
            onPressed: () async {
              final r = await showDateRangePicker(context: context, initialDateRange: _r, firstDate: DateTime(2024), lastDate: DateTime.now());
              if (r != null) { setState(() => _r = r); _load(); }
            }),
        const SizedBox(height: 10),
        if (_error.isNotEmpty) Text(_error, style: const TextStyle(color: kRed)),
        if (_data != null) Card(child: Padding(padding: const EdgeInsets.all(14), child: Row(children: [
          _mini('Litres', numOf(t['liters']).toStringAsFixed(1)),
          _mini('Milk', money(numOf(t['milk']))),
          _mini('Cut', money(numOf(t['cut']))),
          _mini('To pay', money(numOf(t['net'])), c: numOf(t['net']) < 0 ? kRed : kGreen),
        ]))),
        const SizedBox(height: 10),
        for (final x in items)
          Padding(padding: const EdgeInsets.only(bottom: 8), child: Card(child: ListTile(
            onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => BillScreen(customerId: x['id'] as int, range: _r))),
            leading: CircleAvatar(backgroundColor: kTeal.withValues(alpha: .12), child: Text('${x['code']}', style: const TextStyle(color: kTeal, fontWeight: FontWeight.w700))),
            title: Text('${x['name']}', style: const TextStyle(fontWeight: FontWeight.w700)),
            subtitle: Text('${numOf(x['liters']).toStringAsFixed(1)} L · milk ${money(numOf(x['milk']))}'),
            trailing: Text(money(numOf(x['net'])), style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16, color: numOf(x['net']) < 0 ? kRed : kGreen)),
          ))),
        if (_data != null && items.isEmpty) const Padding(padding: EdgeInsets.all(24), child: Text('No entries in these days.', textAlign: TextAlign.center)),
      ])),
    );
  }
}

Widget _mini(String l, String v, {Color c = kInk}) => Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(l, style: const TextStyle(color: kSoft, fontSize: 12)),
      FittedBox(fit: BoxFit.scaleDown, child: Text(v, style: TextStyle(fontWeight: FontWeight.w800, color: c, fontSize: 15))),
    ]));

class BillScreen extends StatefulWidget {
  final int customerId;
  final DateTimeRange range;
  const BillScreen({super.key, required this.customerId, required this.range});
  @override
  State<BillScreen> createState() => _BillScreenState();
}

class _BillScreenState extends State<BillScreen> {
  Map<String, dynamic>? _b;
  String _error = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final r = await _s.api('GET', '/bill/${widget.customerId}?start=${dayKey(widget.range.start)}&end=${dayKey(widget.range.end)}');
      _b = Map<String, dynamic>.from(r as Map);
    } on DairyError catch (e) {
      _error = e.message;
    }
    if (mounted) setState(() {});
  }

  String get _text {
    final b = _b!, c = b['customer'] as Map;
    return '${(b['centre'] as Map)['name']} - Milk bill\n${c['code']} ${c['name']}\n${niceDay('${b['start']}')} to ${niceDay('${b['end']}')}\n'
        'Milk: ${numOf(b['liters']).toStringAsFixed(2)} L = ${money(numOf(b['milk_amount']))}\n'
        'Feed: ${money(numOf(b['feed']))}\nAdvance: ${money(numOf(b['advance']))}\nDeduction: ${money(numOf(b['deduction']))}\n'
        'Paid: ${money(numOf(b['paid']))}\n${numOf(b['net']) < 0 ? 'Farmer owes' : 'To pay'}: ${money(numOf(b['net']).abs())}';
  }

  Future<Uint8List> _pdf() async {
    final b = _b!, c = b['customer'] as Map, ce = b['centre'] as Map;
    String rs(dynamic v) => 'Rs ${numOf(v).toStringAsFixed(2)}';
    final doc = pw.Document();
    doc.addPage(pw.MultiPage(pageFormat: PdfPageFormat.a4, margin: const pw.EdgeInsets.all(28), build: (_) => [
      pw.Text('${ce['name']}', style: pw.TextStyle(fontSize: 20, fontWeight: pw.FontWeight.bold)),
      if ('${ce['address'] ?? ''}'.isNotEmpty) pw.Text('${ce['address']}'),
      pw.SizedBox(height: 10),
      pw.Text('Milk bill: ${c['code']} - ${c['name']}', style: pw.TextStyle(fontSize: 14, fontWeight: pw.FontWeight.bold)),
      pw.Text('${niceDay('${b['start']}')} to ${niceDay('${b['end']}')}'),
      pw.SizedBox(height: 10),
      pw.TableHelper.fromTextArray(
        headers: ['Date', 'Shift', 'Litres', 'FAT', 'SNF', 'Rate', 'Amount'],
        data: [for (final r in (b['rows'] as List)) [
          niceDay('${r['day']}'), r['shift'] == 'M' ? 'Morning' : 'Evening', numOf(r['liters']).toStringAsFixed(2),
          numOf(r['fat']).toStringAsFixed(1), numOf(r['snf']).toStringAsFixed(1), numOf(r['rate']).toStringAsFixed(2), numOf(r['amount']).toStringAsFixed(2)]],
        cellAlignment: pw.Alignment.centerRight, headerStyle: pw.TextStyle(fontWeight: pw.FontWeight.bold), cellStyle: const pw.TextStyle(fontSize: 10)),
      pw.SizedBox(height: 10),
      if ((b['ledger'] as List).isNotEmpty)
        pw.TableHelper.fromTextArray(headers: ['Date', 'Type', 'Item', 'Amount'],
          data: [for (final l in (b['ledger'] as List)) [niceDay('${l['day']}'), '${l['kind']}', '${l['note'] ?? ''}', numOf(l['amount']).toStringAsFixed(2)]],
          cellStyle: const pw.TextStyle(fontSize: 10)),
      pw.SizedBox(height: 14),
      for (final x in [
        ('Milk (${numOf(b['liters']).toStringAsFixed(2)} L, avg FAT ${b['avg_fat']}, SNF ${b['avg_snf']})', rs(b['milk_amount'])),
        ('Feed', '- ${rs(b['feed'])}'), ('Advance', '- ${rs(b['advance'])}'), ('Deduction', '- ${rs(b['deduction'])}'), ('Paid', '- ${rs(b['paid'])}'),
      ]) pw.Row(mainAxisAlignment: pw.MainAxisAlignment.spaceBetween, children: [pw.Text(x.$1), pw.Text(x.$2)]),
      pw.Divider(),
      pw.Row(mainAxisAlignment: pw.MainAxisAlignment.spaceBetween, children: [
        pw.Text(numOf(b['net']) < 0 ? 'Farmer owes' : 'To pay', style: pw.TextStyle(fontSize: 16, fontWeight: pw.FontWeight.bold)),
        pw.Text(rs(numOf(b['net']).abs()), style: pw.TextStyle(fontSize: 16, fontWeight: pw.FontWeight.bold))]),
      pw.SizedBox(height: 24),
      pw.Text('Made with Altrobyte Dairy', style: const pw.TextStyle(fontSize: 9, color: PdfColors.grey600)),
    ]));
    return doc.save();
  }

  @override
  Widget build(BuildContext context) {
    final b = _b;
    return Scaffold(
      appBar: AppBar(title: Text(b == null ? 'Bill' : '${(b['customer'] as Map)['code']} · ${(b['customer'] as Map)['name']}')),
      body: b == null
          ? Center(child: _error.isEmpty ? const CircularProgressIndicator() : Text(_error, style: const TextStyle(color: kRed)))
          : ListView(padding: const EdgeInsets.fromLTRB(16, 0, 16, 24), children: [
              Text('${niceDay('${b['start']}')} to ${niceDay('${b['end']}')}', style: const TextStyle(color: kSoft)),
              const SizedBox(height: 10),
              Card(child: Padding(padding: const EdgeInsets.all(16), child: Column(children: [
                for (final x in [
                  ('Milk  ${numOf(b['liters']).toStringAsFixed(2)} L', money(numOf(b['milk_amount'])), kInk),
                  ('Avg FAT / SNF / rate', '${b['avg_fat']} / ${b['avg_snf']} / ${money(numOf(b['avg_rate']))}', kSoft),
                  ('Feed', '- ${money(numOf(b['feed']))}', kRed), ('Advance', '- ${money(numOf(b['advance']))}', kRed),
                  ('Deduction', '- ${money(numOf(b['deduction']))}', kRed), ('Paid', '- ${money(numOf(b['paid']))}', kRed),
                ]) Padding(padding: const EdgeInsets.symmetric(vertical: 4), child: Row(children: [
                  Expanded(child: Text(x.$1)), Text(x.$2, style: TextStyle(fontWeight: FontWeight.w700, color: x.$3))])),
                const Divider(height: 22),
                Row(children: [Expanded(child: Text(numOf(b['net']) < 0 ? 'Farmer owes' : 'To pay', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800))),
                  Text(money(numOf(b['net']).abs()), style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: numOf(b['net']) < 0 ? kRed : kGreen))]),
              ]))),
              const SizedBox(height: 12),
              Row(children: [
                Expanded(child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(50)),
                  icon: const Icon(Icons.picture_as_pdf), label: const Text('Share PDF'),
                  onPressed: () async {
                    final bytes = await _pdf();
                    final c = b['customer'] as Map;
                    await Share.shareXFiles([XFile.fromData(bytes, name: 'bill-${c['code']}-${b['end']}.pdf', mimeType: 'application/pdf')], text: _text);
                  })),
                if (_s.on('whatsapp')) ...[
                  const SizedBox(width: 10),
                  Expanded(child: FilledButton.icon(
                    style: FilledButton.styleFrom(backgroundColor: kGreen, minimumSize: const Size.fromHeight(50)),
                    icon: const Icon(Icons.chat), label: const Text('WhatsApp'),
                    onPressed: () {
                      final p = '${(b['customer'] as Map)['phone'] ?? ''}';
                      if (p.isEmpty) return toast(context, 'Add this farmer\'s mobile first (Farmers).', bad: true);
                      openWhatsApp(context, p, _text);
                    })),
                ],
              ]),
              const SizedBox(height: 18),
              const Text('Entries', style: TextStyle(fontWeight: FontWeight.w700, color: kInk)),
              const SizedBox(height: 6),
              for (final r in (b['rows'] as List))
                ListTile(dense: true, contentPadding: EdgeInsets.zero,
                  title: Text('${niceDay('${r['day']}')} ${r['shift'] == 'M' ? '☀' : '🌙'}  ${numOf(r['liters']).toStringAsFixed(2)} L'),
                  subtitle: Text('FAT ${numOf(r['fat']).toStringAsFixed(1)} · SNF ${numOf(r['snf']).toStringAsFixed(1)} · ${money(numOf(r['rate']))}'),
                  trailing: Text(money(numOf(r['amount'])), style: const TextStyle(fontWeight: FontWeight.w700))),
            ]),
    );
  }
}

// ── Reports ────────────────────────────────────────────────────────────────────

class ReportScreen extends StatefulWidget {
  const ReportScreen({super.key});
  @override
  State<ReportScreen> createState() => _ReportScreenState();
}

class _ReportScreenState extends State<ReportScreen> {
  late DateTimeRange _r;
  Map<String, dynamic>? _d;
  String _error = '';

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    final end = DateTime(now.year, now.month, now.day);
    _r = DateTimeRange(start: end.subtract(const Duration(days: 6)), end: end);
    _load();
  }

  Future<void> _load() async {
    setState(() => _error = '');
    try {
      await _s.sync();
      _d = Map<String, dynamic>.from(await _s.api('GET', '/report?start=${dayKey(_r.start)}&end=${dayKey(_r.end)}') as Map);
    } on DairyError catch (e) {
      _error = e.message;
    }
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final rows = (_d?['rows'] as List?) ?? [];
    return Scaffold(
      appBar: AppBar(title: const Text('Reports')),
      body: RefreshIndicator(onRefresh: _load, child: ListView(padding: const EdgeInsets.fromLTRB(16, 0, 16, 24), children: [
        ActionChip(avatar: const Icon(Icons.date_range, size: 18), label: Text('${niceDay(dayKey(_r.start))}  to  ${niceDay(dayKey(_r.end))}'),
            onPressed: () async {
              final r = await showDateRangePicker(context: context, initialDateRange: _r, firstDate: DateTime(2024), lastDate: DateTime.now());
              if (r != null) { setState(() => _r = r); _load(); }
            }),
        const SizedBox(height: 10),
        if (_error.isNotEmpty) Text(_error, style: const TextStyle(color: kRed)),
        if (_d != null) Card(child: Padding(padding: const EdgeInsets.all(14), child: Row(children: [
          _mini('Total milk', '${numOf(_d!['liters']).toStringAsFixed(1)} L'),
          _mini('Total amount', money(numOf(_d!['amount'])), c: kGreen),
        ]))),
        const SizedBox(height: 10),
        for (final r in rows)
          Padding(padding: const EdgeInsets.only(bottom: 8), child: Card(child: ListTile(
            title: Text('${niceDay('${r['day']}')} ${r['shift'] == 'M' ? '☀ Morning' : '🌙 Evening'} · ${r['animal'] == 'cow' ? 'Cow' : 'Buffalo'}',
                style: const TextStyle(fontWeight: FontWeight.w700)),
            subtitle: Text('${count((r['farmers'] as num? ?? 0).toInt(), 'farmer', 'farmers')} · FAT ${r['fat']} · SNF ${r['snf']}'),
            trailing: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.end, children: [
              Text('${numOf(r['liters']).toStringAsFixed(1)} L', style: const TextStyle(fontWeight: FontWeight.w800)),
              Text(money(numOf(r['amount'])), style: const TextStyle(color: kGreen)),
            ]),
          ))),
        if (_d != null && rows.isEmpty) const Padding(padding: EdgeInsets.all(24), child: Text('No collection in these days.', textAlign: TextAlign.center)),
      ])),
    );
  }
}

// ── Settings ───────────────────────────────────────────────────────────────────

class SettingsScreen extends StatefulWidget {
  final VoidCallback onSignOut;
  const SettingsScreen({super.key, required this.onSignOut});
  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  static const _names = {
    'whatsapp': ('WhatsApp slips and bills', Icons.chat),
    'voice': ('Speak each entry', Icons.record_voice_over),
    'bluetooth': ('Bluetooth analyzer, scale, printer', Icons.bluetooth),
    'usb': ('USB analyzer and scale', Icons.usb),
  };

  Future<void> _toggle(String k, bool v) async {
    try {
      await busy(context, () async {
        await _s.api('PATCH', '/centres/${_s.centre['id']}', {'features': {k: v}});
        await _s.refresh();
      }());
      if (mounted) setState(() {});
    } on DairyError catch (e) {
      if (mounted) toast(context, e.message, bad: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: ListView(padding: const EdgeInsets.fromLTRB(16, 0, 16, 24), children: [
        Card(child: ListTile(
          leading: const Icon(Icons.store, color: kTeal),
          title: Text('${_s.centre['name']}', style: const TextStyle(fontWeight: FontWeight.w700)),
          subtitle: Text('Bill every ${_s.centre['bill_days'] ?? 10} days${_s.admin ? ' · Altrobyte admin' : ''}'),
        )),
        const SizedBox(height: 16),
        const Text('Features', style: TextStyle(fontWeight: FontWeight.w700, color: kInk)),
        Text(_s.admin ? 'You can switch these for this dairy.' : 'Altrobyte switches these on for your dairy.', style: const TextStyle(color: kSoft)),
        const SizedBox(height: 8),
        Card(child: Column(children: [
          for (final e in _names.entries)
            SwitchListTile(
              secondary: Icon(e.value.$2, color: kTeal),
              title: Text(e.value.$1),
              subtitle: e.key == 'bluetooth' || e.key == 'usb' ? const Text('Turn on only after Altrobyte connects your machine') : null,
              value: _s.on(e.key),
              onChanged: _s.admin ? (v) => _toggle(e.key, v) : null,
            ),
        ])),
        const SizedBox(height: 16),
        Card(child: Column(children: [
          ListTile(leading: const Icon(Icons.sync, color: kTeal), title: const Text('Send waiting entries now'),
              subtitle: Text('${_s.pending} waiting'),
              onTap: () async { final n = await _s.sync(); if (mounted) { setState(() {}); toast(context, n == 0 ? 'All sent' : '$n still waiting (no internet?)'); } }),
          ListTile(leading: const Icon(Icons.support_agent, color: kTeal), title: const Text('Help from Altrobyte'),
              subtitle: const Text('+91 72229 77927 on WhatsApp'),
              onTap: () => openWhatsApp(context, '7222977927', 'Hi Altrobyte, I need help with the dairy app.')),
          ListTile(leading: const Icon(Icons.logout, color: kRed), title: const Text('Sign out'),
              onTap: () async {
                if (_s.pending > 0) {
                  toast(context, 'Some entries are not sent yet. Connect to the internet and send them first.', bad: true);
                  return;
                }
                Navigator.of(context).pop();
                widget.onSignOut();
              }),
        ])),
        const SizedBox(height: 18),
        const Text('Altrobyte Dairy · Milk Monitoring Solutions by Altrobyte Automation', textAlign: TextAlign.center, style: TextStyle(color: kSoft, fontSize: 12)),
      ]),
    );
  }
}
