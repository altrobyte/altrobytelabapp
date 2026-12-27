// Class batches (27 Dec 2026, founder): the current batch and who is in it, picked from the paid live-class
// registrations; its classes; and the WhatsApp reminders (60 and 5 minutes before a class, and the next day at 11 AM to
// hand in the industrial challenge). Reminders stay off until switched on here. Backend: class_batches.py.

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:intl/intl.dart';

import '../../constants/api_constants.dart';
import '../../services/api_service.dart';

const _ink = Color(0xFF13315C);
const _teal = Color(0xFF0E7C7B);
const _soft = Color(0xFF6B7A90);
const _red = Color(0xFFD64545);
const _days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

Future<dynamic> _api(String method, String path, [Object? body]) async {
  final t = await ApiService.getToken();
  final uri = Uri.parse('${ApiConstants.baseUrl}/admin/class-batches$path');
  final h = {'Content-Type': 'application/json', if (t != null) 'Authorization': 'Bearer $t'};
  final b = body == null ? null : jsonEncode(body);
  final r = await switch (method) {
    'GET' => http.get(uri, headers: h),
    'POST' => http.post(uri, headers: h, body: b),
    'PATCH' => http.patch(uri, headers: h, body: b),
    _ => http.delete(uri, headers: h),
  }
      .timeout(const Duration(seconds: 30));
  dynamic data;
  try {
    data = jsonDecode(utf8.decode(r.bodyBytes));
  } catch (_) {}
  if (r.statusCode >= 400) {
    final d = data is Map ? data['detail'] : null;
    throw Exception(d is String ? d : 'Could not save. Please try again.');
  }
  return data;
}

void _toast(BuildContext c, String m, {bool bad = false}) => ScaffoldMessenger.of(c)
  ..hideCurrentSnackBar()
  ..showSnackBar(SnackBar(content: Text(m), backgroundColor: bad ? _red : _ink));

String _err(Object e) => '$e'.replaceFirst('Exception: ', '');

String _daysLabel(String raw) {
  final d = raw.split(',').where((x) => int.tryParse(x) != null).map((x) => _days[int.parse(x) - 1]).toList();
  return d.isEmpty ? 'No days set' : d.join(', ');
}

String _at(String? iso) {
  if (iso == null || iso.isEmpty) return '';
  final t = DateTime.tryParse(iso);
  return t == null ? iso : DateFormat('EEE d MMM, h:mm a').format(t);
}

class ClassBatchesAdminScreen extends StatefulWidget {
  const ClassBatchesAdminScreen({super.key});
  @override
  State<ClassBatchesAdminScreen> createState() => _ClassBatchesAdminScreenState();
}

class _ClassBatchesAdminScreenState extends State<ClassBatchesAdminScreen> {
  List<Map<String, dynamic>> _items = [];
  bool _loading = true;
  String _error = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() { _loading = true; _error = ''; });
    try {
      final r = await _api('GET', '');
      _items = ((r['items'] as List?) ?? []).map((x) => Map<String, dynamic>.from(x as Map)).toList();
    } catch (e) {
      _error = _err(e);
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _add() async {
    final saved = await showDialog<bool>(context: context, builder: (_) => const _BatchForm());
    if (saved == true) _load();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Class batches'), actions: [IconButton(onPressed: _load, icon: const Icon(Icons.refresh))]),
        floatingActionButton: FloatingActionButton.extended(onPressed: _add, icon: const Icon(Icons.add), label: const Text('New batch')),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 96), children: [
                const Text('Only the students you add to a batch get its class reminders. Reminders stay off until you switch them on.',
                    style: TextStyle(color: _soft)),
                const SizedBox(height: 12),
                if (_error.isNotEmpty) Text(_error, style: const TextStyle(color: _red)),
                if (_items.isEmpty && _error.isEmpty)
                  const Padding(padding: EdgeInsets.all(32), child: Text('No batch yet. Tap "New batch".', textAlign: TextAlign.center)),
                for (final b in _items)
                  Card(
                    margin: const EdgeInsets.only(bottom: 10),
                    child: ListTile(
                      onTap: () async {
                        await Navigator.of(context).push(MaterialPageRoute(builder: (_) => _BatchScreen(id: b['id'] as int)));
                        _load();
                      },
                      title: Text('${b['name']}', style: const TextStyle(fontWeight: FontWeight.w700, color: _ink)),
                      subtitle: Text('${_daysLabel('${b['class_days'] ?? ''}')} · ${b['start_time'] ?? ''} · ${b['members']} students'
                          '${b['next_class'] != null ? '\nNext class: ${_at('${b['next_class']}')}' : '\nNo upcoming class'}'
                          '${b['is_active'] == false ? '\nInactive' : ''}'),
                      isThreeLine: true,
                      trailing: Chip(
                        label: Text(b['reminders_on'] == true ? 'Reminders ON' : 'Reminders off'),
                        backgroundColor: b['reminders_on'] == true ? _teal.withValues(alpha: .15) : Colors.grey.shade200,
                      ),
                    ),
                  ),
              ]),
      );
}

class _BatchForm extends StatefulWidget {
  final Map<String, dynamic>? batch;
  const _BatchForm({this.batch});
  @override
  State<_BatchForm> createState() => _BatchFormState();
}

class _BatchFormState extends State<_BatchForm> {
  late final _name = TextEditingController(text: '${widget.batch?['name'] ?? ''}');
  late final _link = TextEditingController(text: '${widget.batch?['meeting_link'] ?? ''}');
  late final _dur = TextEditingController(text: '${widget.batch?['duration_minutes'] ?? 90}');
  late final Set<int> _sel = '${widget.batch?['class_days'] ?? ''}'.split(',').map(int.tryParse).whereType<int>().toSet();
  late String _time = '${widget.batch?['start_time'] ?? ''}';
  late String? _start = widget.batch?['start_date'] as String?, _end = widget.batch?['end_date'] as String?;
  bool _busy = false;

  Future<void> _save() async {
    if (_name.text.trim().isEmpty) return _toast(context, 'Enter a name for the batch.', bad: true);
    setState(() => _busy = true);
    final body = {
      'name': _name.text.trim(), 'class_days': (_sel.toList()..sort()).join(','), 'start_time': _time,
      'duration_minutes': int.tryParse(_dur.text) ?? 90, 'meeting_link': _link.text.trim(),
      'start_date': _start, 'end_date': _end,
    };
    try {
      if (widget.batch == null) {
        await _api('POST', '', body);
      } else {
        await _api('PATCH', '/${widget.batch!['id']}', body);
      }
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) _toast(context, _err(e), bad: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<String?> _pickDate(String? cur) async {
    final d = await showDatePicker(context: context, initialDate: DateTime.tryParse(cur ?? '') ?? DateTime.now(),
        firstDate: DateTime(2025), lastDate: DateTime(2030));
    return d == null ? cur : DateFormat('yyyy-MM-dd').format(d);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text(widget.batch == null ? 'New batch' : 'Edit batch'),
        content: SizedBox(width: 460, child: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          TextField(controller: _name, decoration: const InputDecoration(labelText: 'Batch name, e.g. Jan 2027 Weekday')),
          const SizedBox(height: 12),
          const Text('Class days', style: TextStyle(color: _soft)),
          Wrap(spacing: 6, children: [
            for (var i = 1; i <= 7; i++)
              FilterChip(label: Text(_days[i - 1]), selected: _sel.contains(i),
                  onSelected: (v) => setState(() => v ? _sel.add(i) : _sel.remove(i))),
          ]),
          const SizedBox(height: 8),
          Row(children: [
            Expanded(child: OutlinedButton.icon(
              icon: const Icon(Icons.schedule),
              label: Text(_time.isEmpty ? 'Class time (IST)' : 'Starts $_time IST'),
              onPressed: () async {
                final p = _time.split(':');
                final t = await showTimePicker(context: context,
                    initialTime: p.length == 2 ? TimeOfDay(hour: int.tryParse(p[0]) ?? 19, minute: int.tryParse(p[1]) ?? 0) : const TimeOfDay(hour: 19, minute: 0));
                if (t != null) setState(() => _time = '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}');
              },
            )),
            const SizedBox(width: 8),
            SizedBox(width: 120, child: TextField(controller: _dur, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Minutes'))),
          ]),
          const SizedBox(height: 8),
          TextField(controller: _link, decoration: const InputDecoration(labelText: 'Joining link (Meet / Zoom)')),
          const SizedBox(height: 8),
          Row(children: [
            Expanded(child: TextButton(onPressed: () async { final d = await _pickDate(_start); setState(() => _start = d); },
                child: Text(_start == null ? 'Start date (optional)' : 'From $_start'))),
            Expanded(child: TextButton(onPressed: () async { final d = await _pickDate(_end); setState(() => _end = d); },
                child: Text(_end == null ? 'End date (optional)' : 'To $_end'))),
          ]),
        ]))),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
          FilledButton(onPressed: _busy ? null : _save, child: const Text('Save')),
        ],
      );
}

class _BatchScreen extends StatefulWidget {
  final int id;
  const _BatchScreen({required this.id});
  @override
  State<_BatchScreen> createState() => _BatchScreenState();
}

class _BatchScreenState extends State<_BatchScreen> {
  Map<String, dynamic>? _b;
  List<Map<String, dynamic>> _members = [], _classes = [];
  Map<String, dynamic>? _preview;
  String _error = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  List<Map<String, dynamic>> _list(dynamic r) => ((r['items'] as List?) ?? []).map((x) => Map<String, dynamic>.from(x as Map)).toList();

  Future<void> _load() async {
    try {
      final all = _list(await _api('GET', ''));
      _b = all.firstWhere((x) => x['id'] == widget.id);
      _members = _list(await _api('GET', '/${widget.id}/members'));
      _classes = _list(await _api('GET', '/${widget.id}/classes'));
      _preview = Map<String, dynamic>.from(await _api('GET', '/${widget.id}/preview') as Map);
      _error = '';
    } catch (e) {
      _error = _err(e);
    }
    if (mounted) setState(() {});
  }

  Future<void> _do(Future<dynamic> f, [String? ok]) async {
    try {
      await f;
      if (ok != null && mounted) _toast(context, ok);
    } catch (e) {
      if (mounted) _toast(context, _err(e), bad: true);
    }
    _load();
  }

  Future<void> _reminders(bool on) async {
    if (on) {
      final n = _members.where((m) => m['active'] == true).length;
      final yes = await showDialog<bool>(context: context, builder: (c) => AlertDialog(
            title: const Text('Switch on WhatsApp reminders?'),
            content: Text('$n students of ${_b!['name']} will get a WhatsApp message 60 and 5 minutes before every class, '
                'and one the next day at 11 AM to hand in the industrial challenge.'),
            actions: [TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
              FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Switch on'))],
          ));
      if (yes != true) return;
    }
    _do(_api('PATCH', '/${widget.id}', {'reminders_on': on}), on ? 'Reminders are on' : 'Reminders are off');
  }

  Future<void> _pick() async {
    List<Map<String, dynamic>> c;
    try {
      c = _list(await _api('GET', '/${widget.id}/candidates'));
    } catch (e) {
      if (mounted) _toast(context, _err(e), bad: true);
      return;
    }
    if (!mounted) return;
    final chosen = <int>{};
    String q = '';
    final ok = await showDialog<bool>(context: context, builder: (ctx) => StatefulBuilder(builder: (ctx, set) {
      final list = c.where((x) => q.isEmpty || '${x['name']} ${x['phone']} ${x['session']}'.toLowerCase().contains(q)).toList();
      return AlertDialog(
        title: Text('Paid registrations (${c.length})'),
        content: SizedBox(width: 520, height: 480, child: Column(children: [
          TextField(decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Name, number or class'),
              onChanged: (v) => set(() => q = v.trim().toLowerCase())),
          Expanded(child: list.isEmpty
              ? const Center(child: Text('No paid registration left to add.'))
              : ListView(children: [
                  for (final x in list)
                    CheckboxListTile(
                      value: chosen.contains(x['reg_id']),
                      onChanged: (v) => set(() => v == true ? chosen.add(x['reg_id'] as int) : chosen.remove(x['reg_id'])),
                      title: Text('${x['name'] ?? ''}'),
                      subtitle: Text('${x['phone']} · ${x['session']} · ${x['status']}'),
                    ),
                ])),
        ])),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text('Add ${chosen.length}')),
        ],
      );
    }));
    if (ok == true && chosen.isNotEmpty) _do(_api('POST', '/${widget.id}/members/import', {'reg_ids': chosen.toList()}), 'Added');
  }

  Future<void> _addByNumber() async {
    final phone = TextEditingController(), name = TextEditingController();
    final ok = await showDialog<bool>(context: context, builder: (c) => AlertDialog(
          title: const Text('Add a student by number'),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(controller: name, decoration: const InputDecoration(labelText: 'Name')),
            TextField(controller: phone, keyboardType: TextInputType.phone, decoration: const InputDecoration(labelText: 'WhatsApp number')),
          ]),
          actions: [TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
            FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Add'))],
        ));
    if (ok == true) _do(_api('POST', '/${widget.id}/members', {'phone': phone.text, 'name': name.text}), 'Added');
  }

  Future<void> _addClass() async {
    final d = await showDatePicker(context: context, initialDate: DateTime.now(), firstDate: DateTime.now().subtract(const Duration(days: 1)),
        lastDate: DateTime.now().add(const Duration(days: 365)));
    if (d == null || !mounted) return;
    final p = '${_b?['start_time'] ?? ''}'.split(':');
    final t = await showTimePicker(context: context,
        initialTime: p.length == 2 ? TimeOfDay(hour: int.tryParse(p[0]) ?? 19, minute: int.tryParse(p[1]) ?? 0) : const TimeOfDay(hour: 19, minute: 0));
    if (t == null) return;
    final at = DateTime(d.year, d.month, d.day, t.hour, t.minute);
    _do(_api('POST', '/${widget.id}/classes', {'starts_at': DateFormat("yyyy-MM-dd'T'HH:mm:00").format(at)}), 'Class added');
  }

  Future<void> _editClass(Map<String, dynamic> c) async {
    final topic = TextEditingController(text: '${c['topic'] ?? ''}');
    final link = TextEditingController(text: '${c['meeting_link'] ?? ''}');
    final aid = TextEditingController(text: c['assignment_content_id'] == null ? '' : '${c['assignment_content_id']}');
    final act = await showDialog<String>(context: context, builder: (x) => AlertDialog(
          title: Text(_at('${c['starts_at']}')),
          content: SizedBox(width: 440, child: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(controller: topic, decoration: const InputDecoration(labelText: 'Topic (goes in the reminder)')),
            TextField(controller: link, decoration: const InputDecoration(labelText: 'Joining link for this class only (optional)')),
            TextField(controller: aid, keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'Assignment content id (optional)',
                    helperText: 'Set it and students who handed that in get no reminder', helperMaxLines: 2)),
          ])),
          actions: [
            TextButton(onPressed: () => Navigator.pop(x, 'delete'), child: const Text('Delete', style: TextStyle(color: _red))),
            TextButton(onPressed: () => Navigator.pop(x, c['cancelled'] == true ? 'restore' : 'cancel'),
                child: Text(c['cancelled'] == true ? 'Restore class' : 'Cancel class (holiday)')),
            FilledButton(onPressed: () => Navigator.pop(x, 'save'), child: const Text('Save')),
          ],
        ));
    final path = '/${widget.id}/classes/${c['id']}';
    switch (act) {
      case 'save':
        _do(_api('PATCH', path, {'topic': topic.text, 'meeting_link': link.text,
          'assignment_content_id': int.tryParse(aid.text.trim())}), 'Saved');
      case 'cancel':
        _do(_api('PATCH', path, {'cancelled': true}), 'Class cancelled: no reminder for it');
      case 'restore':
        _do(_api('PATCH', path, {'cancelled': false}), 'Class restored');
      case 'delete':
        _do(_api('DELETE', path), 'Deleted');
    }
  }

  @override
  Widget build(BuildContext context) {
    final b = _b;
    return DefaultTabController(
      length: 3,
      child: Scaffold(
        appBar: AppBar(
          title: Text(b == null ? 'Batch' : '${b['name']}'),
          actions: [
            if (b != null) IconButton(tooltip: 'Edit batch', icon: const Icon(Icons.edit),
                onPressed: () async { final s = await showDialog<bool>(context: context, builder: (_) => _BatchForm(batch: b)); if (s == true) _load(); }),
            if (b != null) PopupMenuButton<String>(onSelected: (v) async {
              if (v == 'active') _do(_api('PATCH', '/${widget.id}', {'is_active': b['is_active'] != true}));
              if (v == 'delete') {
                final yes = await showDialog<bool>(context: context, builder: (c) => AlertDialog(
                      title: const Text('Delete this batch?'), content: const Text('Its student list and classes go too.'),
                      actions: [TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('No')),
                        FilledButton(style: FilledButton.styleFrom(backgroundColor: _red), onPressed: () => Navigator.pop(c, true), child: const Text('Delete'))]));
                if (yes == true) {
                  try {
                    await _api('DELETE', '/${widget.id}');
                    if (context.mounted) Navigator.pop(context);
                  } catch (e) {
                    if (context.mounted) _toast(context, _err(e), bad: true);
                  }
                }
              }
            }, itemBuilder: (_) => [
              PopupMenuItem(value: 'active', child: Text(b['is_active'] == true ? 'Mark batch finished (inactive)' : 'Mark batch active')),
              const PopupMenuItem(value: 'delete', child: Text('Delete batch')),
            ]),
          ],
          bottom: TabBar(tabs: [
            Tab(text: 'Students (${_members.where((m) => m['active'] == true).length})'),
            Tab(text: 'Classes (${_classes.where((c) => c['cancelled'] != true).length})'),
            const Tab(text: 'Reminders'),
          ]),
        ),
        body: b == null
            ? Center(child: _error.isEmpty ? const CircularProgressIndicator() : Text(_error, style: const TextStyle(color: _red)))
            : TabBarView(children: [
                // Students
                ListView(padding: const EdgeInsets.all(16), children: [
                  Wrap(spacing: 8, runSpacing: 8, children: [
                    FilledButton.icon(onPressed: _pick, icon: const Icon(Icons.playlist_add_check), label: const Text('Pick from paid registrations')),
                    OutlinedButton.icon(onPressed: _addByNumber, icon: const Icon(Icons.person_add), label: const Text('Add by number')),
                  ]),
                  const SizedBox(height: 12),
                  if (_members.isEmpty) const Text('No student in this batch yet.', style: TextStyle(color: _soft)),
                  for (final m in _members)
                    Card(child: ListTile(
                      title: Text('${m['name'] ?? ''}'.isEmpty ? '${m['phone']}' : '${m['name']}',
                          style: TextStyle(color: m['active'] == true ? _ink : _soft, fontWeight: FontWeight.w600)),
                      subtitle: Text('${m['phone']}${m['active'] == true ? '' : ' · gets no reminder'}'),
                      trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                        Switch(value: m['active'] == true,
                            onChanged: (v) => _do(_api('PATCH', '/${widget.id}/members/${m['id']}', {'active': v}))),
                        IconButton(icon: const Icon(Icons.delete_outline), onPressed: () => _do(_api('DELETE', '/${widget.id}/members/${m['id']}'), 'Removed')),
                      ]),
                    )),
                ]),
                // Classes
                ListView(padding: const EdgeInsets.all(16), children: [
                  Text('${_daysLabel('${b['class_days'] ?? ''}')} at ${b['start_time'] ?? '-'} IST, ${b['duration_minutes']} min', style: const TextStyle(color: _soft)),
                  const SizedBox(height: 8),
                  Wrap(spacing: 8, runSpacing: 8, children: [
                    FilledButton.icon(onPressed: () => _do(_api('POST', '/${widget.id}/classes/generate', {'weeks': 4}), 'Classes made for the next 4 weeks'),
                        icon: const Icon(Icons.event_repeat), label: const Text('Make classes for 4 weeks')),
                    OutlinedButton.icon(onPressed: _addClass, icon: const Icon(Icons.add), label: const Text('Add one class')),
                  ]),
                  const SizedBox(height: 12),
                  if (_classes.isEmpty) const Text('No upcoming class. Set the days and time, then "Make classes".', style: TextStyle(color: _soft)),
                  for (final c in _classes)
                    Card(child: ListTile(
                      onTap: () => _editClass(c),
                      leading: Icon(c['cancelled'] == true ? Icons.event_busy : Icons.event, color: c['cancelled'] == true ? _red : _teal),
                      title: Text(_at('${c['starts_at']}'),
                          style: TextStyle(decoration: c['cancelled'] == true ? TextDecoration.lineThrough : null, fontWeight: FontWeight.w600)),
                      subtitle: Text('${'${c['topic'] ?? ''}'.isEmpty ? 'No topic' : c['topic']}${c['cancelled'] == true ? ' · cancelled' : ''}'
                          '${c['assignment_content_id'] != null ? ' · assignment ${c['assignment_content_id']}' : ''}'),
                      trailing: const Icon(Icons.edit, size: 18),
                    )),
                ]),
                // Reminders
                ListView(padding: const EdgeInsets.all(16), children: [
                  Card(child: SwitchListTile(
                    value: b['reminders_on'] == true,
                    onChanged: _reminders,
                    title: const Text('WhatsApp reminders', style: TextStyle(fontWeight: FontWeight.w700)),
                    subtitle: const Text('60 and 5 minutes before each class, and the next day at 11 AM to hand in the challenge. '
                        'Only students switched on in this batch. Anyone who wrote STOP gets nothing.'),
                  )),
                  const SizedBox(height: 12),
                  if (_preview?['next'] == null)
                    const Text('No upcoming class, so nothing is due.', style: TextStyle(color: _soft))
                  else ...[
                    Text('Next class: ${_at('${_preview!['next']['starts_at']}')} · ${_preview!['members']} students',
                        style: const TextStyle(fontWeight: FontWeight.w700, color: _ink)),
                    const SizedBox(height: 8),
                    for (final m in (_preview!['messages'] as List))
                      Card(child: ListTile(
                        leading: const Icon(Icons.chat, color: _teal),
                        title: Text('${m['when']}', style: const TextStyle(fontWeight: FontWeight.w600)),
                        subtitle: Text('${m['text']}'),
                      )),
                    const Text('The words are close to what WhatsApp shows; the approved template adds its own greeting line.',
                        style: TextStyle(color: _soft, fontSize: 12)),
                  ],
                ]),
              ]),
      ),
    );
  }
}
