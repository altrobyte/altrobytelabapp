// Milk Monitoring Solutions: the screens. Features (whatsapp, voice, bluetooth, usb) are switched on per dairy by
// Altrobyte; a feature that is off is simply not shown, so the base app stays simple.

import 'dart:async';
import 'dart:ui' as ui;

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
  showDialog<void>(context: c, barrierDismissible: false, builder: (_) => PopScope(canPop: false, child: Center(
      child: Card(child: Padding(padding: const EdgeInsets.all(22), child: Row(mainAxisSize: MainAxisSize.min, children: [
        const SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 3)), const SizedBox(width: 16),
        Text(tr('Saving…', 'सेव हो रहा है…'), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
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
    toast(context, tr('WhatsApp could not open on this phone.', 'इस फ़ोन में WhatsApp नहीं खुला।'), bad: true);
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

String shiftName(String s) => s == 'M' ? tr('Morning', 'सुबह') : tr('Evening', 'शाम');
String animalName(String a) => a == 'cow' ? tr('Cow', 'गाय') : tr('Buffalo', 'भैंस');

/// Section heading used on every screen.
Widget heading(String t, {Widget? trailing}) => Padding(padding: const EdgeInsets.only(bottom: 8), child: Row(children: [
      Container(width: 4, height: 18, decoration: BoxDecoration(color: kGold, borderRadius: BorderRadius.circular(2))),
      const SizedBox(width: 8),
      Expanded(child: Text(t, style: const TextStyle(fontWeight: FontWeight.w800, color: kInk, fontSize: 16))),
      if (trailing != null) trailing,
    ]));

/// Text drawn by Flutter into a picture for the bill PDF: the PDF's own font has no Hindi letters, Flutter's has.
Future<pw.Widget> pdfText(String text, {double size = 11, bool bold = false, double width = 520}) async {
  const k = 3.0;
  final tp = TextPainter(
      text: TextSpan(text: text, style: TextStyle(fontSize: size * k, fontWeight: bold ? FontWeight.w700 : FontWeight.w400, color: const Color(0xFF111111))),
      textDirection: TextDirection.ltr)
    ..layout(maxWidth: width * k);
  final rec = ui.PictureRecorder();
  tp.paint(Canvas(rec), Offset.zero);
  final w = tp.width.ceil().clamp(1, 100000), h = tp.height.ceil().clamp(1, 100000);
  final img = await rec.endRecording().toImage(w, h);
  final png = await img.toByteData(format: ui.ImageByteFormat.png);
  return pw.Image(pw.MemoryImage(png!.buffer.asUint8List()), width: w / k, height: h / k);
}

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
    if (f == null) return toast(context, tr('Enter the farmer code first.', 'पहले किसान का कोड डालें।'), bad: true);
    if (_liters <= 0) return toast(context, tr('Enter the litres.', 'लीटर डालें।'), bad: true);
    if (_fat <= 0 || _fat > 15 || _snf <= 0 || _snf > 15) return toast(context, tr('Check FAT and SNF.', 'FAT और SNF जांचें।'), bad: true);
    if (_list.any((x) => x['customer_id'] == f.id && x['animal'] == _animal)) {
      final again = await showDialog<bool>(context: context, builder: (c) => AlertDialog(
          title: Text(tr('Already entered', 'पहले से एंट्री है')),
          content: Text(tr('${f.name} already has a ${_animal == 'cow' ? 'cow' : 'buffalo'} entry in this shift. Add another?',
              '${f.name} की इस पाली में ${animalName(_animal)} की एंट्री पहले से है। एक और जोड़ें?')),
          actions: [TextButton(onPressed: () => Navigator.pop(c, false), child: Text(tr('No', 'नहीं'))),
            FilledButton(onPressed: () => Navigator.pop(c, true), style: FilledButton.styleFrom(minimumSize: const Size(80, 44)), child: Text(tr('Add', 'जोड़ें')))]));
      if (again != true || !mounted) return;
    }
    setState(() => _saving = true);
    try {
      final e = await _s.addCollection(farmer: f, day: dayKey(_day), shift: _shift, animal: _animal,
          liters: _liters, fat: _fat, snf: _snf);
      HapticFeedback.mediumImpact();
      say([f.name, '${_liters.toStringAsFixed(1)} लीटर', '${numOf(e['amount']).round()} रुपये']);
      if (!mounted) return;
      final slip = '${_s.centre['name']}\n${niceDay(dayKey(_day))} ${shiftName(_shift)}\n'
          '${f.code} ${f.name}\n${animalName(_animal)}: ${_liters.toStringAsFixed(2)} L, FAT ${_fat.toStringAsFixed(1)}, SNF ${_snf.toStringAsFixed(1)}\n'
          '${tr('Rate', 'रेट')} ${money(numOf(e['rate']))} = ${money(numOf(e['amount']))}';
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(
          behavior: SnackBarBehavior.floating, backgroundColor: kGreen,
          content: Text('${tr('Saved', 'सेव')}: ${f.name}  ${money(numOf(e['amount']))}'),
          action: _s.on('whatsapp') && f.phone.isNotEmpty
              ? SnackBarAction(label: tr('WhatsApp slip', 'WhatsApp पर्ची'), textColor: Colors.white, onPressed: () {
                  final ad = _s.takeAd();
                  openWhatsApp(context, f.phone, ad == null ? slip : slip + _s.adText(ad));
                })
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
      appBar: AppBar(title: Text(tr('Milk collection', 'दूध संकलन'))),
      body: ListView(padding: const EdgeInsets.fromLTRB(16, 0, 16, 24), children: [
        Row(children: [
          ActionChip(avatar: const Icon(Icons.calendar_month, size: 18), label: Text(niceDay(dayKey(_day))),
              onPressed: () async { final d = await pickDay(context, _day); if (d != null) { setState(() => _day = d); _reload(); } }),
          const SizedBox(width: 8),
          Expanded(child: _seg([('M', shiftName('M')), ('E', shiftName('E'))], _shift, (v) { setState(() => _shift = v); _reload(); })),
        ]),
        const SizedBox(height: 10),
        _seg([('cow', animalName('cow')), ('buffalo', animalName('buffalo'))], _animal, (v) => setState(() => _animal = v)),
        const SizedBox(height: 14),
        Row(children: [
          SizedBox(width: 110, child: TextField(
            controller: _code, focusNode: _codeFocus, autofocus: true, keyboardType: TextInputType.number,
            style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w700),
            decoration: InputDecoration(labelText: tr('Code', 'कोड')),
            onChanged: (v) => setState(() { _farmer = _s.byCode(int.tryParse(v) ?? -1); if (_farmer != null) _animal = _farmer!.animal; }),
            onSubmitted: (_) => _farmer == null ? _search() : _lFocus.requestFocus(),
          )),
          const SizedBox(width: 10),
          Expanded(child: InkWell(
            onTap: _search,
            child: Container(height: 62, padding: const EdgeInsets.symmetric(horizontal: 14), alignment: Alignment.centerLeft,
              decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16), border: Border.all(color: kLine)),
              child: Row(children: [
                Expanded(child: Text(_farmer?.name ?? tr('Search farmer', 'किसान खोजें'), maxLines: 1, overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 17, fontWeight: _farmer == null ? FontWeight.w400 : FontWeight.w700, color: _farmer == null ? kSoft : kInk))),
                const Icon(Icons.search, color: kSoft),
              ])),
          )),
        ]),
        const SizedBox(height: 14),
        Row(children: [
          _box(tr('Litres', 'लीटर'), _l, _lFocus, _fFocus, big: true), const SizedBox(width: 8),
          _box('FAT', _f, _fFocus, _nFocus), const SizedBox(width: 8),
          _box('SNF', _n, _nFocus, null),
        ]),
        const SizedBox(height: 12),
        Card(child: Padding(padding: const EdgeInsets.all(14), child: Row(children: [
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(tr('Rate / litre', 'रेट / लीटर'), style: const TextStyle(color: kSoft)),
            Text(money(_rate), style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: kTeal)),
          ])),
          Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
            Text(tr('Amount', 'रकम'), style: const TextStyle(color: kSoft)),
            Text(money(_rate * _liters), style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w800, color: kGreen)),
          ]),
        ]))),
        const SizedBox(height: 12),
        FilledButton.icon(onPressed: _saving ? null : _save, icon: const Icon(Icons.check_circle), label: Text(tr('Save', 'सेव करें'))),
        const SizedBox(height: 20),
        Row(children: [
          Text(count(_list.length, tr('entry', 'एंट्री'), tr('entries', 'एंट्री')), style: const TextStyle(fontWeight: FontWeight.w800, color: kInk)),
          if (_list.isNotEmpty) Flexible(child: Text(tr('  · long-press to delete', '  · हटाने के लिए दबाकर रखें'), overflow: TextOverflow.ellipsis, style: const TextStyle(color: kSoft, fontSize: 12))),
          const Spacer(),
          Text('${tl.toStringAsFixed(1)} L  ·  ${money(ta)}', style: const TextStyle(fontWeight: FontWeight.w700, color: kTeal)),
        ]),
        const SizedBox(height: 8),
        for (final e in _list) _CollectionTile(e: e, onDelete: () async {
          final ok = await showDialog<bool>(context: context, builder: (c) => AlertDialog(
              title: Text(tr('Delete this entry?', 'यह एंट्री हटाएं?')),
              actions: [TextButton(onPressed: () => Navigator.pop(c, false), child: Text(tr('No', 'नहीं'))),
                FilledButton(onPressed: () => Navigator.pop(c, true), style: FilledButton.styleFrom(minimumSize: const Size(80, 44), backgroundColor: kRed), child: Text(tr('Delete', 'हटाएं')))]));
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
        title: Text(f?.name ?? tr('Farmer', 'किसान'), style: const TextStyle(fontWeight: FontWeight.w700)),
        subtitle: Text('${animalName('${e['animal']}')} · FAT ${numOf(e['fat']).toStringAsFixed(1)} · SNF ${numOf(e['snf']).toStringAsFixed(1)}'
            '${e['pending'] == true ? tr('  · waiting to send', '  · भेजना बाकी') : ''}'),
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
            decoration: InputDecoration(prefixIcon: const Icon(Icons.search), hintText: tr('Code, name or mobile', 'कोड, नाम या मोबाइल')),
            onChanged: (v) => setState(() => _q = v.trim()))),
        Expanded(child: ListView(children: [
          for (final f in list)
            ListTile(leading: CircleAvatar(child: Text('${f.code}')), title: Text(f.name), subtitle: Text(animalName(f.animal)),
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
        Text(f == null ? tr('Add farmer', 'नया किसान') : '${tr('Edit', 'बदलें')} ${f.code}', style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: kInk)),
        const SizedBox(height: 14),
        if (f == null) ...[TextField(controller: code, keyboardType: TextInputType.number, decoration: InputDecoration(labelText: tr('Code (leave empty for next number)', 'कोड (खाली छोड़ें तो अगला नंबर)'))), const SizedBox(height: 10)],
        TextField(controller: name, autofocus: f == null, decoration: InputDecoration(labelText: tr('Name', 'नाम'))),
        const SizedBox(height: 10),
        TextField(controller: phone, keyboardType: TextInputType.phone, decoration: InputDecoration(labelText: tr('Mobile (for WhatsApp bills)', 'मोबाइल (WhatsApp बिल के लिए)'))),
        const SizedBox(height: 10),
        _seg([('cow', animalName('cow')), ('buffalo', animalName('buffalo'))], animal, (v) => set(() => animal = v)),
        if (f != null) SwitchListTile(value: active, onChanged: (v) => set(() => active = v), title: Text(tr('Active', 'चालू'))),
        const SizedBox(height: 12),
        FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(tr('Save', 'सेव करें'))),
      ]),
    )));
    if (ok != true || !mounted) return;
    if (name.text.trim().isEmpty) return toast(context, tr('Enter the farmer\'s name.', 'किसान का नाम डालें।'), bad: true);
    try {
      await busy(context, f == null
          ? _s.addFarmer(name.text.trim(), phone.text.trim(), animal, int.tryParse(code.text.trim()))
          : _s.editFarmer(f.id, {'name': name.text.trim(), 'phone': phone.text.trim(), 'animal': animal, 'active': active}));
      if (mounted) { setState(() {}); toast(context, tr('Saved', 'सेव हो गया')); }
    } on DairyError catch (e) {
      if (mounted) toast(context, e.message, bad: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final q = _q.toLowerCase();
    final list = _s.farmers.where((f) => q.isEmpty || f.name.toLowerCase().contains(q) || '${f.code}' == q || f.phone.contains(q)).toList();
    return Scaffold(
      appBar: AppBar(title: Text('${tr('Farmers', 'किसान')} (${_s.farmers.length})')),
      floatingActionButton: FloatingActionButton.extended(onPressed: () => _edit(), backgroundColor: kTeal, foregroundColor: Colors.white,
          icon: const Icon(Icons.person_add), label: Text(tr('Add', 'जोड़ें'))),
      body: Column(children: [
        Padding(padding: const EdgeInsets.fromLTRB(16, 0, 16, 8), child: TextField(
            decoration: InputDecoration(prefixIcon: const Icon(Icons.search), hintText: tr('Code, name or mobile', 'कोड, नाम या मोबाइल')),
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
              subtitle: Text('${animalName(f.animal)}${f.phone.isNotEmpty ? ' · ${f.phone}' : ''}${f.active ? '' : tr(' · inactive', ' · बंद')}'),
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
    if (r == null) return toast(context, tr('Fill every box with a number.', 'हर खाने में नंबर भरें।'), bad: true);
    try {
      await busy(context, _s.saveRate(_animal, r));
      if (mounted) toast(context, tr('Rate saved. New entries use it.', 'रेट सेव हो गया। नई एंट्री इसी से बनेंगी।'));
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
      appBar: AppBar(title: Text(tr('Rate chart', 'रेट चार्ट'))),
      body: ListView(padding: const EdgeInsets.fromLTRB(16, 0, 16, 24), children: [
        _seg([('cow', animalName('cow')), ('buffalo', animalName('buffalo'))], _animal, (v) => setState(() { _animal = v; _fill(); })),
        const SizedBox(height: 14),
        Text(tr('Rate at the base FAT and SNF, and how much it goes up (or down) for every 0.1.',
            'बेस FAT और SNF पर रेट, और हर 0.1 पर कितना बढ़े (या घटे)।'), style: const TextStyle(color: kSoft)),
        const SizedBox(height: 12),
        Row(children: [_f('base', tr('Base rate ₹', 'बेस रेट ₹')), const SizedBox(width: 8), _f('fat', tr('Base FAT', 'बेस FAT')), const SizedBox(width: 8), _f('snf', tr('Base SNF', 'बेस SNF'))]),
        const SizedBox(height: 10),
        Row(children: [_f('fs', tr('FAT step ₹', 'FAT स्टेप ₹')), const SizedBox(width: 8), _f('ss', tr('SNF step ₹', 'SNF स्टेप ₹')), const SizedBox(width: 8), _f('min', tr('Lowest ₹', 'न्यूनतम ₹'))]),
        const SizedBox(height: 12),
        FilledButton(onPressed: _save, child: Text(tr('Save rate', 'रेट सेव करें'))),
        const SizedBox(height: 20),
        heading(tr('Chart (FAT down, SNF across)', 'चार्ट (FAT नीचे, SNF दाएं)')),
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

List<(String, String)> get _kinds => [('feed', tr('Feed', 'आहार')), ('advance', tr('Advance', 'एडवांस')), ('deduction', tr('Cut', 'कटौती')), ('payment', tr('Paid', 'भुगतान'))];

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
    if (f == null) return toast(context, tr('Enter the farmer code.', 'किसान का कोड डालें।'), bad: true);
    if (_amount <= 0) return toast(context, tr('Enter the amount.', 'रकम डालें।'), bad: true);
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
    toast(context, '${tr('Saved', 'सेव')}: ${f.name}  ${money(_amount)}');
    setState(() { _farmer = null; _code.clear(); _amt.clear(); _note.clear(); _qty.text = '1'; });
    _load();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(tr('Feed & advance', 'पशु आहार / एडवांस'))),
      body: ListView(padding: const EdgeInsets.fromLTRB(16, 0, 16, 24), children: [
        _seg([for (final k in _kinds) (k.$1, k.$2)], _kind, (v) => setState(() => _kind = v)),
        const SizedBox(height: 14),
        Row(children: [
          SizedBox(width: 110, child: TextField(controller: _code, keyboardType: TextInputType.number, decoration: InputDecoration(labelText: tr('Code', 'कोड')),
              onChanged: (v) => setState(() => _farmer = _s.byCode(int.tryParse(v) ?? -1)))),
          const SizedBox(width: 10),
          Expanded(child: Text(_farmer?.name ?? tr('Farmer name shows here', 'किसान का नाम यहां दिखेगा'), style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: _farmer == null ? kSoft : kInk))),
        ]),
        const SizedBox(height: 10),
        if (_kind == 'feed' && _s.products.isNotEmpty) ...[
          DropdownButtonFormField<Map<String, dynamic>>(
            initialValue: _product, isExpanded: true,
            decoration: InputDecoration(labelText: tr('Item', 'सामान')),
            items: [for (final p in _s.products) DropdownMenuItem(value: p, child: Text('${p['name']}  ·  ${money(numOf(p['price']))}'))],
            onChanged: (v) => setState(() => _product = v)),
          const SizedBox(height: 10),
          TextField(controller: _qty, keyboardType: const TextInputType.numberWithOptions(decimal: true), inputFormatters: [_decimal], decoration: InputDecoration(labelText: tr('Quantity', 'मात्रा')), onChanged: (_) => setState(() {})),
        ] else ...[
          TextField(controller: _amt, keyboardType: const TextInputType.numberWithOptions(decimal: true), inputFormatters: [_decimal], decoration: InputDecoration(labelText: tr('Amount ₹', 'रकम ₹')), onChanged: (_) => setState(() {})),
          const SizedBox(height: 10),
          TextField(controller: _note, decoration: InputDecoration(labelText: tr('Note (optional)', 'नोट (ज़रूरी नहीं)'))),
        ],
        const SizedBox(height: 12),
        FilledButton(onPressed: _save, child: Text('${tr('Save', 'सेव करें')}  ${money(_amount)}')),
        const SizedBox(height: 22),
        heading(tr('Last 10 days', 'पिछले 10 दिन')),
        for (final e in _recent)
          Padding(padding: const EdgeInsets.only(bottom: 8), child: Card(child: ListTile(
            title: Text('${_s.byId(e['customer_id'] as int)?.name ?? tr('Farmer', 'किसान')} · ${_kinds.firstWhere((k) => k.$1 == e['kind'], orElse: () => _kinds.first).$2}'),
            subtitle: Text('${niceDay('${e['day']}')}${'${e['note'] ?? ''}'.isNotEmpty ? ' · ${e['note']}' : ''}${e['pending'] == true ? tr(' · waiting to send', ' · भेजना बाकी') : ''}'),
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
      appBar: AppBar(title: Text(tr('Bills', 'बिल'))),
      body: RefreshIndicator(onRefresh: _load, child: ListView(padding: const EdgeInsets.fromLTRB(16, 0, 16, 24), children: [
        ActionChip(avatar: const Icon(Icons.date_range, size: 18), label: Text('${niceDay(dayKey(_r.start))}  ${tr('to', 'से')}  ${niceDay(dayKey(_r.end))}'),
            onPressed: () async {
              final r = await showDateRangePicker(context: context, initialDateRange: _r, firstDate: DateTime(2024), lastDate: DateTime.now());
              if (r != null) { setState(() => _r = r); _load(); }
            }),
        const SizedBox(height: 10),
        if (_error.isNotEmpty) Text(_error, style: const TextStyle(color: kRed)),
        if (_data != null) Card(child: Padding(padding: const EdgeInsets.all(14), child: Row(children: [
          _mini(tr('Litres', 'लीटर'), numOf(t['liters']).toStringAsFixed(1)),
          _mini(tr('Milk', 'दूध'), money(numOf(t['milk']))),
          _mini(tr('Cut', 'कटौती'), money(numOf(t['cut']))),
          _mini(tr('To pay', 'देना है'), money(numOf(t['net'])), c: numOf(t['net']) < 0 ? kRed : kGreen),
        ]))),
        const SizedBox(height: 10),
        for (final x in items)
          Padding(padding: const EdgeInsets.only(bottom: 8), child: Card(child: ListTile(
            onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => BillScreen(customerId: x['id'] as int, range: _r))),
            leading: CircleAvatar(backgroundColor: kTeal.withValues(alpha: .12), child: Text('${x['code']}', style: const TextStyle(color: kTeal, fontWeight: FontWeight.w700))),
            title: Text('${x['name']}', style: const TextStyle(fontWeight: FontWeight.w700)),
            subtitle: Text('${numOf(x['liters']).toStringAsFixed(1)} L · ${tr('milk', 'दूध')} ${money(numOf(x['milk']))}'),
            trailing: Text(money(numOf(x['net'])), style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16, color: numOf(x['net']) < 0 ? kRed : kGreen)),
          ))),
        if (_data != null && items.isEmpty) Padding(padding: const EdgeInsets.all(24), child: Text(tr('No entries in these days.', 'इन दिनों में कोई एंट्री नहीं।'), textAlign: TextAlign.center)),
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

  String _text(Map? ad) {
    final b = _b!, c = b['customer'] as Map;
    final t = '${(b['centre'] as Map)['name']} - ${tr('Milk bill', 'दूध बिल')}\n${c['code']} ${c['name']}\n${niceDay('${b['start']}')} ${tr('to', 'से')} ${niceDay('${b['end']}')}\n'
        '${tr('Milk', 'दूध')}: ${numOf(b['liters']).toStringAsFixed(2)} L = ${money(numOf(b['milk_amount']))}\n'
        '${tr('Feed', 'पशु आहार')}: ${money(numOf(b['feed']))}\n${tr('Advance', 'एडवांस')}: ${money(numOf(b['advance']))}\n${tr('Deduction', 'कटौती')}: ${money(numOf(b['deduction']))}\n'
        '${tr('Paid', 'भुगतान')}: ${money(numOf(b['paid']))}\n${numOf(b['net']) < 0 ? tr('Farmer owes', 'किसान से लेना') : tr('To pay', 'देना है')}: ${money(numOf(b['net']).abs())}';
    return ad == null ? t : t + _s.adText(ad);
  }

  Future<Uint8List> _pdf(Map? ad) async {
    final b = _b!, c = b['customer'] as Map, ce = b['centre'] as Map;
    String rs(dynamic v) => 'Rs ${numOf(v).toStringAsFixed(2)}';
    // Names may be in Hindi, which the PDF font cannot draw: they go in as pictures drawn by Flutter.
    final title = await pdfText('${ce['name']}', size: 20, bold: true);
    final who = await pdfText('Milk bill: ${c['code']} - ${c['name']}', size: 14, bold: true);
    final adBox = ad == null ? null : await pdfText(
        '${tr('Advertisement', 'विज्ञापन')}\n${ad['title']}${'${ad['body'] ?? ''}'.isNotEmpty ? '\n${ad['body']}' : ''}'
        '${'${ad['phone'] ?? ''}'.isNotEmpty ? '\nPh: ${ad['phone']}' : ''}', size: 12, width: 500);
    final doc = pw.Document();
    doc.addPage(pw.MultiPage(pageFormat: PdfPageFormat.a4, margin: const pw.EdgeInsets.all(28), build: (_) => [
      title,
      if ('${ce['address'] ?? ''}'.isNotEmpty) pw.Text('${ce['address']}'),
      pw.SizedBox(height: 10),
      who,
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
      if (adBox != null) ...[
        pw.SizedBox(height: 22),
        pw.Container(width: double.infinity, padding: const pw.EdgeInsets.all(10),
            decoration: pw.BoxDecoration(border: pw.Border.all(color: PdfColors.grey500), borderRadius: pw.BorderRadius.circular(6)),
            child: adBox),
      ],
      pw.SizedBox(height: 24),
      pw.Text('Made with Altrobyte Dairy', style: const pw.TextStyle(fontSize: 9, color: PdfColors.grey600)),
    ]));
    return doc.save();
  }

  @override
  Widget build(BuildContext context) {
    final b = _b;
    return Scaffold(
      appBar: AppBar(title: Text(b == null ? tr('Bill', 'बिल') : '${(b['customer'] as Map)['code']} · ${(b['customer'] as Map)['name']}')),
      body: b == null
          ? Center(child: _error.isEmpty ? const CircularProgressIndicator() : Text(_error, style: const TextStyle(color: kRed)))
          : ListView(padding: const EdgeInsets.fromLTRB(16, 0, 16, 24), children: [
              Text('${niceDay('${b['start']}')} ${tr('to', 'से')} ${niceDay('${b['end']}')}', style: const TextStyle(color: kSoft)),
              const SizedBox(height: 10),
              Card(child: Padding(padding: const EdgeInsets.all(16), child: Column(children: [
                for (final x in [
                  ('${tr('Milk', 'दूध')}  ${numOf(b['liters']).toStringAsFixed(2)} L', money(numOf(b['milk_amount'])), kInk),
                  (tr('Avg FAT / SNF / rate', 'औसत FAT / SNF / रेट'), '${b['avg_fat']} / ${b['avg_snf']} / ${money(numOf(b['avg_rate']))}', kSoft),
                  (tr('Feed', 'पशु आहार'), '- ${money(numOf(b['feed']))}', kRed), (tr('Advance', 'एडवांस'), '- ${money(numOf(b['advance']))}', kRed),
                  (tr('Deduction', 'कटौती'), '- ${money(numOf(b['deduction']))}', kRed), (tr('Paid', 'भुगतान'), '- ${money(numOf(b['paid']))}', kRed),
                ]) Padding(padding: const EdgeInsets.symmetric(vertical: 4), child: Row(children: [
                  Expanded(child: Text(x.$1)), Text(x.$2, style: TextStyle(fontWeight: FontWeight.w700, color: x.$3))])),
                const Divider(height: 22),
                Row(children: [Expanded(child: Text(numOf(b['net']) < 0 ? tr('Farmer owes', 'किसान से लेना') : tr('To pay', 'देना है'), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800))),
                  Text(money(numOf(b['net']).abs()), style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: numOf(b['net']) < 0 ? kRed : kGreen))]),
              ]))),
              const SizedBox(height: 12),
              Row(children: [
                Expanded(child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(50)),
                  icon: const Icon(Icons.picture_as_pdf), label: Text(tr('Share PDF', 'PDF भेजें')),
                  onPressed: () async {
                    final ad = _s.takeAd();
                    final bytes = await _pdf(ad);
                    final c = b['customer'] as Map;
                    await Share.shareXFiles([XFile.fromData(bytes, name: 'bill-${c['code']}-${b['end']}.pdf', mimeType: 'application/pdf')], text: _text(ad));
                  })),
                if (_s.on('whatsapp')) ...[
                  const SizedBox(width: 10),
                  Expanded(child: FilledButton.icon(
                    style: FilledButton.styleFrom(backgroundColor: kGreen, minimumSize: const Size.fromHeight(50)),
                    icon: const Icon(Icons.chat), label: const Text('WhatsApp'),
                    onPressed: () {
                      final p = '${(b['customer'] as Map)['phone'] ?? ''}';
                      if (p.isEmpty) return toast(context, tr('Add this farmer\'s mobile first (Farmers).', 'पहले किसान का मोबाइल नंबर डालें (किसान)।'), bad: true);
                      openWhatsApp(context, p, _text(_s.takeAd()));
                    })),
                ],
              ]),
              const SizedBox(height: 18),
              heading(tr('Entries', 'एंट्री')),
              for (final r in (b['rows'] as List))
                ListTile(dense: true, contentPadding: EdgeInsets.zero,
                  title: Text('${niceDay('${r['day']}')} ${shiftName('${r['shift']}')}  ${numOf(r['liters']).toStringAsFixed(2)} L'),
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
      appBar: AppBar(title: Text(tr('Reports', 'रिपोर्ट'))),
      body: RefreshIndicator(onRefresh: _load, child: ListView(padding: const EdgeInsets.fromLTRB(16, 0, 16, 24), children: [
        ActionChip(avatar: const Icon(Icons.date_range, size: 18), label: Text('${niceDay(dayKey(_r.start))}  ${tr('to', 'से')}  ${niceDay(dayKey(_r.end))}'),
            onPressed: () async {
              final r = await showDateRangePicker(context: context, initialDateRange: _r, firstDate: DateTime(2024), lastDate: DateTime.now());
              if (r != null) { setState(() => _r = r); _load(); }
            }),
        const SizedBox(height: 10),
        if (_error.isNotEmpty) Text(_error, style: const TextStyle(color: kRed)),
        if (_d != null) Card(child: Padding(padding: const EdgeInsets.all(14), child: Row(children: [
          _mini(tr('Total milk', 'कुल दूध'), '${numOf(_d!['liters']).toStringAsFixed(1)} L'),
          _mini(tr('Total amount', 'कुल रकम'), money(numOf(_d!['amount'])), c: kGreen),
        ]))),
        const SizedBox(height: 10),
        for (final r in rows)
          Padding(padding: const EdgeInsets.only(bottom: 8), child: Card(child: ListTile(
            title: Text('${niceDay('${r['day']}')} ${shiftName('${r['shift']}')} · ${animalName('${r['animal']}')}',
                style: const TextStyle(fontWeight: FontWeight.w700)),
            subtitle: Text('${count((r['farmers'] as num? ?? 0).toInt(), tr('farmer', 'किसान'), tr('farmers', 'किसान'))} · FAT ${r['fat']} · SNF ${r['snf']}'),
            trailing: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.end, children: [
              Text('${numOf(r['liters']).toStringAsFixed(1)} L', style: const TextStyle(fontWeight: FontWeight.w800)),
              Text(money(numOf(r['amount'])), style: const TextStyle(color: kGreen)),
            ]),
          ))),
        if (_d != null && rows.isEmpty) Padding(padding: const EdgeInsets.all(24), child: Text(tr('No collection in these days.', 'इन दिनों में कोई संकलन नहीं।'), textAlign: TextAlign.center)),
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
  Map<String, (String, IconData)> get _names => {
        'whatsapp': (tr('WhatsApp slips and bills', 'WhatsApp पर्ची और बिल'), Icons.chat),
        'voice': (tr('Speak each entry', 'हर एंट्री बोलकर सुनाए'), Icons.record_voice_over),
        'ads': (tr('Earn from ads on slips and bills', 'पर्ची और बिल पर विज्ञापन से कमाई'), Icons.campaign_rounded),
        'bluetooth': (tr('Bluetooth analyzer, scale, printer', 'Bluetooth मशीन, कांटा, प्रिंटर'), Icons.bluetooth),
        'usb': (tr('USB analyzer and scale', 'USB मशीन और कांटा'), Icons.usb),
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
      appBar: AppBar(title: Text(tr('Settings', 'सेटिंग'))),
      body: ListView(padding: const EdgeInsets.fromLTRB(16, 0, 16, 24), children: [
        Card(child: ListTile(
          leading: const Icon(Icons.store, color: kTeal),
          title: Text('${_s.centre['name']}', style: const TextStyle(fontWeight: FontWeight.w800)),
          subtitle: Text('${tr('Bill every', 'हर')} ${_s.centre['bill_days'] ?? 10} ${tr('days', 'दिन में बिल')}${_s.admin ? ' · Altrobyte admin' : ''}'),
        )),
        const SizedBox(height: 18),
        heading(tr('Language', 'भाषा'), trailing: const LangSwitch()),
        const SizedBox(height: 10),
        heading(tr('Features', 'सुविधाएं')),
        Text(_s.admin ? tr('You can switch these for this dairy.', 'आप इस डेयरी के लिए इन्हें चालू/बंद कर सकते हैं।')
            : tr('Altrobyte switches these on for your dairy.', 'ये सुविधाएं Altrobyte आपकी डेयरी के लिए चालू करता है।'), style: const TextStyle(color: kSoft)),
        const SizedBox(height: 8),
        Card(child: Column(children: [
          for (final e in _names.entries)
            SwitchListTile(
              secondary: Icon(e.value.$2, color: kTeal),
              title: Text(e.value.$1),
              subtitle: e.key == 'bluetooth' || e.key == 'usb'
                  ? Text(tr('Turn on only after Altrobyte connects your machine', 'Altrobyte मशीन जोड़ दे, तभी चालू करें')) : null,
              value: _s.on(e.key),
              onChanged: _s.admin ? (v) => _toggle(e.key, v) : null,
            ),
        ])),
        const SizedBox(height: 16),
        Card(child: Column(children: [
          ListTile(leading: const Icon(Icons.sync, color: kTeal), title: Text(tr('Send waiting entries now', 'बाकी एंट्री अभी भेजें')),
              subtitle: Text('${_s.pending} ${tr('waiting', 'बाकी')}'),
              onTap: () async { final n = await _s.sync(); if (mounted) { setState(() {}); toast(context, n == 0 ? tr('All sent', 'सब भेज दी') : tr('$n still waiting (no internet?)', '$n अभी बाकी (इंटरनेट नहीं?)')); } }),
          ListTile(leading: const Icon(Icons.support_agent, color: kTeal), title: Text(tr('Help from Altrobyte', 'Altrobyte से मदद')),
              subtitle: const Text('+91 72229 77927 · WhatsApp'),
              onTap: () => openWhatsApp(context, '7222977927', 'Hi Altrobyte, I need help with the dairy app.')),
          ListTile(leading: const Icon(Icons.logout, color: kRed), title: Text(tr('Sign out', 'साइन आउट')),
              onTap: () async {
                if (_s.pending > 0) {
                  toast(context, tr('Some entries are not sent yet. Connect to the internet and send them first.',
                      'कुछ एंट्री अभी भेजी नहीं गईं। पहले इंटरनेट चालू करके भेजें।'), bad: true);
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

// ── Ads: the dairy's own advertisers on slips and bills ────────────────────────

class AdsScreen extends StatefulWidget {
  const AdsScreen({super.key});
  @override
  State<AdsScreen> createState() => _AdsScreenState();
}

class _AdsScreenState extends State<AdsScreen> {
  @override
  void initState() {
    super.initState();
    _s.refresh().then((_) { if (mounted) setState(() {}); }).catchError((_) {});
  }

  Future<void> _edit([Map<String, dynamic>? a]) async {
    final title = TextEditingController(text: '${a?['title'] ?? ''}'), body = TextEditingController(text: '${a?['body'] ?? ''}'),
        phone = TextEditingController(text: '${a?['phone'] ?? ''}');
    final act = await showModalBottomSheet<String>(context: context, isScrollControlled: true, builder: (c) => Padding(
      padding: EdgeInsets.fromLTRB(20, 0, 20, MediaQuery.of(c).viewInsets.bottom + 20),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(a == null ? tr('New ad', 'नया विज्ञापन') : tr('Edit ad', 'विज्ञापन बदलें'), style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: kInk)),
        const SizedBox(height: 14),
        TextField(controller: title, autofocus: a == null, maxLength: 60,
            decoration: InputDecoration(labelText: tr('Shop or product name', 'दुकान या प्रोडक्ट का नाम'))),
        TextField(controller: body, maxLength: 160, maxLines: 2,
            decoration: InputDecoration(labelText: tr('Offer or details', 'ऑफर या जानकारी'))),
        TextField(controller: phone, keyboardType: TextInputType.phone, maxLength: 15,
            decoration: InputDecoration(labelText: tr('Phone (optional)', 'फ़ोन (ज़रूरी नहीं)'))),
        const SizedBox(height: 6),
        FilledButton(onPressed: () => Navigator.pop(c, 'save'), child: Text(tr('Save', 'सेव करें'))),
        if (a != null) TextButton(onPressed: () => Navigator.pop(c, 'delete'),
            child: Text(tr('Delete this ad', 'यह विज्ञापन हटाएं'), style: const TextStyle(color: kRed))),
      ]),
    ));
    if (act == null || !mounted) return;
    try {
      if (act == 'delete') {
        await busy(context, _s.deleteAd(a!['id'] as int));
      } else {
        if (title.text.trim().isEmpty) return toast(context, tr('Enter the shop or product name.', 'दुकान या प्रोडक्ट का नाम डालें।'), bad: true);
        await busy(context, _s.saveAd({'title': title.text.trim(), 'body': body.text.trim(), 'phone': phone.text.trim()}, id: a?['id'] as int?));
      }
      if (mounted) { setState(() {}); toast(context, tr('Saved', 'सेव हो गया')); }
    } on DairyError catch (e) {
      if (mounted) toast(context, e.message, bad: true);
    }
  }

  Future<void> _active(Map<String, dynamic> a, bool v) async {
    try {
      await busy(context, _s.saveAd({'active': v}, id: a['id'] as int));
      if (mounted) setState(() {});
    } on DairyError catch (e) {
      if (mounted) toast(context, e.message, bad: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ads = _s.ads;
    final total = ads.fold<int>(0, (n, a) => n + ((a['views'] as num?) ?? 0).toInt() + (_s.adViews['${a['id']}'] ?? 0));
    final sample = _s.liveAds.isEmpty ? null : _s.liveAds.first;
    return Scaffold(
      appBar: AppBar(title: Text(tr('Earn from ads', 'विज्ञापन से कमाई'))),
      floatingActionButton: FloatingActionButton.extended(onPressed: () => _edit(), backgroundColor: kTeal, foregroundColor: Colors.white,
          icon: const Icon(Icons.add), label: Text(tr('New ad', 'नया विज्ञापन'))),
      body: ListView(padding: const EdgeInsets.fromLTRB(16, 0, 16, 96), children: [
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(borderRadius: BorderRadius.circular(20),
              gradient: const LinearGradient(colors: [Color(0xFF3A2A06), Color(0xFF8A6314)], begin: Alignment.topLeft, end: Alignment.bottomRight)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(tr('Reached farmers', 'किसानों तक पहुंचे'), style: const TextStyle(color: Color(0xFFF3DDA6), fontWeight: FontWeight.w700)),
            Text('$total ${tr('times', 'बार')}', style: const TextStyle(color: Colors.white, fontSize: 30, fontWeight: FontWeight.w900)),
            const SizedBox(height: 6),
            Text(tr('Put local shops, mandi, vet or feed sellers on every slip and bill you send. You charge them and keep the money. Show them this count.',
                'अपने इलाके की दुकान, मंडी, डॉक्टर या पशु आहार वाले का विज्ञापन हर पर्ची और बिल पर भेजें। पैसा आप उनसे लें। उन्हें यह गिनती दिखाएं।'),
                style: const TextStyle(color: Colors.white70, fontSize: 13.5)),
          ]),
        ),
        if (!_s.on('whatsapp')) Padding(padding: const EdgeInsets.only(top: 10), child: Text(
            tr('WhatsApp slips are off for this dairy; ads still go on PDF bills.', 'इस डेयरी में WhatsApp पर्ची बंद है; विज्ञापन PDF बिल पर जाएंगे।'),
            style: const TextStyle(color: Color(0xFF9A7200)))),
        const SizedBox(height: 18),
        heading(tr('Your ads', 'आपके विज्ञापन'), trailing: Text('${_s.liveAds.length}/${ads.length} ${tr('on', 'चालू')}', style: const TextStyle(color: kSoft))),
        if (ads.isEmpty) Padding(padding: const EdgeInsets.all(20), child: Text(
            tr('No ads yet. Tap "New ad".', 'अभी कोई विज्ञापन नहीं। "नया विज्ञापन" दबाएं।'), textAlign: TextAlign.center, style: const TextStyle(color: kSoft))),
        for (final a in ads)
          Padding(padding: const EdgeInsets.only(bottom: 10), child: Card(child: InkWell(
            borderRadius: BorderRadius.circular(20),
            onTap: () => _edit(a),
            child: Padding(padding: const EdgeInsets.fromLTRB(14, 12, 6, 12), child: Row(children: [
              Container(width: 42, height: 42, decoration: BoxDecoration(color: kGold.withValues(alpha: .14), borderRadius: BorderRadius.circular(13)),
                  child: const Icon(Icons.storefront_rounded, color: kGold)),
              const SizedBox(width: 12),
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('${a['title']}', style: const TextStyle(fontWeight: FontWeight.w800, color: kInk, fontSize: 15.5)),
                if ('${a['body'] ?? ''}'.isNotEmpty) Text('${a['body']}', maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(color: kSoft)),
                Text('${((a['views'] as num?) ?? 0).toInt() + (_s.adViews['${a['id']}'] ?? 0)} ${tr('times sent', 'बार भेजा')}',
                    style: const TextStyle(color: kTeal, fontSize: 12.5, fontWeight: FontWeight.w700)),
              ])),
              Switch(value: a['active'] != false, onChanged: (v) => _active(a, v)),
            ])),
          ))),
        if (sample != null) ...[
          const SizedBox(height: 10),
          heading(tr('How it looks on a slip', 'पर्ची पर ऐसा दिखेगा')),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(color: const Color(0xFFE7F6E9), borderRadius: BorderRadius.circular(16)),
            child: Text('${_s.centre['name']}\n${niceDay(dayKey(DateTime.now()))} ${shiftName('M')}\n1 Ramesh\n${animalName('cow')}: 10.00 L, FAT 4.0, SNF 8.5\n'
                '${tr('Rate', 'रेट')} ₹31.50 = ₹315.00${_s.adText(sample)}', style: const TextStyle(fontSize: 13.5, height: 1.35)),
          ),
          const SizedBox(height: 6),
          Text(tr('Ads take turns: each slip or bill carries the next one.', 'विज्ञापन बारी-बारी से जाते हैं: हर पर्ची या बिल पर अगला।'),
              style: const TextStyle(color: kSoft, fontSize: 12.5)),
        ],
      ]),
    );
  }
}
