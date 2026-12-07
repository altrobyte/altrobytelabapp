import 'package:flutter/material.dart';
import '../../services/api_service.dart';

/// The Altron voice mock interview (7 Dec 2026, founder's spec, Phase 1): its question bank and the interviews taken.
/// Only APPROVED questions are ever asked. AI-written ones arrive as drafts; approve, edit or retire them here.
class InterviewQuestionsAdminScreen extends StatefulWidget {
  const InterviewQuestionsAdminScreen({super.key});
  @override
  State<InterviewQuestionsAdminScreen> createState() => _State();
}

class _State extends State<InterviewQuestionsAdminScreen> {
  List<dynamic> _qs = [];
  List<dynamic> _runs = [];
  Map<String, dynamic> _counts = {};
  Map<String, dynamic> _roles = {};
  Map<String, dynamic> _ctypes = {};
  double _today = 0;
  int _cap = 0;
  String _status = 'draft';
  String _role = '';
  final Set<int> _picked = {};
  bool _loading = true;
  String _error = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = '';
    });
    try {
      final q = await ApiService.partnerCall('GET', '/admin/interview-questions?status=$_status&role=$_role');
      final r = await ApiService.partnerCall('GET', '/admin/mock-interviews');
      if (!mounted) return;
      setState(() {
        _qs = (q['questions'] as List?) ?? [];
        _counts = Map<String, dynamic>.from(q['counts'] ?? {});
        _roles = Map<String, dynamic>.from(q['roles'] ?? {});
        _ctypes = Map<String, dynamic>.from(q['company_types'] ?? {});
        _runs = (r['interviews'] as List?) ?? [];
        _today = ((r['today_minutes'] ?? 0) as num).toDouble();
        _cap = ((r['daily_cap_minutes'] ?? 0) as num).toInt();
        _picked.removeWhere((id) => !_qs.any((x) => x['id'] == id));
        _loading = false;
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = e is ApiException ? e.message : 'Could not load the question bank. Try again.';
        });
      }
    }
  }

  void _toast(String m) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));

  Future<void> _move(List<int> ids, String status) async {
    if (ids.isEmpty) return;
    try {
      final r = await ApiService.partnerCall('POST', '/admin/interview-questions/status', {'ids': ids, 'status': status});
      _toast('${r['changed']} question${r['changed'] == 1 ? '' : 's'} moved to $status');
      _picked.clear();
      _load();
    } catch (e) {
      _toast(e is ApiException ? e.message : 'Could not save. Try again.');
    }
  }

  Future<void> _edit([Map? q]) async {
    final question = TextEditingController(text: '${q?['question'] ?? ''}');
    final topic = TextEditingController(text: '${q?['topic'] ?? ''}');
    final points = TextEditingController(text: ((q?['expected_points'] as List?) ?? []).join('\n'));
    final follow = TextEditingController(text: ((q?['follow_ups'] as List?) ?? []).join('\n'));
    final ref = TextEditingController(text: '${q?['reference_answer'] ?? ''}');
    final company = TextEditingController(text: '${q?['company'] ?? ''}');
    final note = TextEditingController(text: '${q?['source_note'] ?? ''}');
    final noteId = TextEditingController(text: q?['topic_content_id'] == null ? '' : '${q!['topic_content_id']}');
    final roles = <String>{...((q?['roles'] as List?) ?? ['firmware']).map((e) => '$e')};
    final ctypes = <String>{...((q?['company_types'] as List?) ?? []).map((e) => '$e')};
    int difficulty = (q?['difficulty'] ?? 2) as int;
    String source = '${q?['source'] ?? 'curated'}';
    String status = '${q?['status'] ?? 'draft'}';
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => StatefulBuilder(
        builder: (ctx, set) => AlertDialog(
          title: Text(q == null ? 'Add a question' : 'Edit question #${q['id']}'),
          content: SizedBox(
            width: 560,
            child: SingleChildScrollView(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                TextField(controller: question, maxLines: 3, decoration: const InputDecoration(labelText: 'Question')),
                Row(children: [
                  Expanded(child: TextField(controller: topic, decoration: const InputDecoration(labelText: 'Topic (e.g. I2C)'))),
                  const SizedBox(width: 12),
                  SizedBox(
                    width: 150,
                    child: TextField(controller: noteId, keyboardType: TextInputType.number,
                        decoration: const InputDecoration(labelText: 'Note id (optional)')),
                  ),
                ]),
                const SizedBox(height: 10),
                Wrap(spacing: 6, children: [
                  for (final r in _roles.keys)
                    FilterChip(
                      label: Text('${_roles[r]}'),
                      selected: roles.contains(r),
                      onSelected: (v) => set(() => v ? roles.add(r) : roles.remove(r)),
                    ),
                ]),
                Row(children: [
                  const Text('Difficulty'),
                  Expanded(
                    child: Slider(value: difficulty.toDouble(), min: 1, max: 5, divisions: 4, label: '$difficulty',
                        onChanged: (v) => set(() => difficulty = v.round())),
                  ),
                  Text('$difficulty / 5'),
                ]),
                TextField(controller: points, maxLines: 5,
                    decoration: const InputDecoration(labelText: 'Points a good answer covers (one per line)')),
                TextField(controller: follow, maxLines: 3, decoration: const InputDecoration(labelText: 'Follow-ups (one per line)')),
                TextField(controller: ref, maxLines: 4, decoration: const InputDecoration(labelText: 'Reference answer (shown in the report)')),
                const SizedBox(height: 10),
                const Text('Company types (none = any)', style: TextStyle(fontSize: 12, color: Colors.black54)),
                Wrap(spacing: 6, children: [
                  for (final c in _ctypes.keys.where((k) => k != 'any'))
                    FilterChip(
                      label: Text('${_ctypes[c]}'),
                      selected: ctypes.contains(c),
                      onSelected: (v) => set(() => v ? ctypes.add(c) : ctypes.remove(c)),
                    ),
                ]),
                TextField(controller: company, decoration: const InputDecoration(labelText: 'Company (only with a source note)')),
                DropdownButtonFormField<String>(
                  initialValue: source,
                  decoration: const InputDecoration(labelText: 'Source'),
                  items: const [
                    DropdownMenuItem(value: 'curated', child: Text('Curated by us')),
                    DropdownMenuItem(value: 'public_interview_experience', child: Text('Public interview experience')),
                    DropdownMenuItem(value: 'learner_reported', child: Text('Reported by a learner')),
                    DropdownMenuItem(value: 'ai_generated', child: Text('AI-written (stays a draft when added)')),
                  ],
                  onChanged: (v) => set(() => source = v ?? 'curated'),
                ),
                TextField(controller: note, maxLines: 2,
                    decoration: const InputDecoration(labelText: 'Source note (where it was shared publicly)')),
                DropdownButtonFormField<String>(
                  initialValue: status,
                  decoration: const InputDecoration(labelText: 'Status'),
                  items: const [
                    DropdownMenuItem(value: 'draft', child: Text('Draft: never asked')),
                    DropdownMenuItem(value: 'approved', child: Text('Approved: Altron may ask it')),
                    DropdownMenuItem(value: 'retired', child: Text('Retired')),
                  ],
                  onChanged: (v) => set(() => status = v ?? 'draft'),
                ),
              ]),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Save')),
          ],
        ),
      ),
    );
    if (ok != true) return;
    List<String> lines(TextEditingController c) => c.text.split('\n').map((s) => s.trim()).where((s) => s.isNotEmpty).toList();
    final body = {
      'roles': roles.toList(),
      'topic': topic.text.trim(),
      'topic_content_id': int.tryParse(noteId.text.trim()),
      'difficulty': difficulty,
      'company': company.text.trim(),
      'company_types': ctypes.toList(),
      'question': question.text.trim(),
      'expected_points': lines(points),
      'follow_ups': lines(follow),
      'reference_answer': ref.text.trim(),
      'source': source,
      'source_note': note.text.trim(),
      'status': status,
    };
    try {
      if (q == null) {
        await ApiService.partnerCall('POST', '/admin/interview-questions', body);
      } else {
        await ApiService.partnerCall('PUT', '/admin/interview-questions/${q['id']}', body);
      }
      _toast('Saved');
      _load();
    } catch (e) {
      _toast(e is ApiException ? e.message : 'Could not save. Try again.');
    }
  }

  Widget _question(Map q) {
    final id = q['id'] as int;
    final pts = ((q['expected_points'] as List?) ?? []).map((e) => '• $e').join('\n');
    final roles = ((q['roles'] as List?) ?? []).map((r) => _roles['$r'] ?? r).join(', ');
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: ExpansionTile(
        leading: Checkbox(
          value: _picked.contains(id),
          onChanged: (v) => setState(() => v == true ? _picked.add(id) : _picked.remove(id)),
        ),
        title: Text('${q['question']}'),
        subtitle: Text('${q['topic']} · difficulty ${q['difficulty']} · $roles · ${q['source']}'.replaceAll('_', ' '),
            style: const TextStyle(fontSize: 12)),
        childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
        expandedCrossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('A good answer covers', style: TextStyle(fontWeight: FontWeight.w600)),
          Text(pts),
          if ((q['follow_ups'] as List?)?.isNotEmpty == true) ...[
            const SizedBox(height: 8),
            const Text('Follow-ups', style: TextStyle(fontWeight: FontWeight.w600)),
            Text(((q['follow_ups'] as List)).map((e) => '• $e').join('\n')),
          ],
          if ('${q['reference_answer'] ?? ''}'.isNotEmpty) ...[
            const SizedBox(height: 8),
            const Text('Reference answer', style: TextStyle(fontWeight: FontWeight.w600)),
            Text('${q['reference_answer']}'),
          ],
          const SizedBox(height: 10),
          Wrap(spacing: 8, children: [
            if (q['status'] != 'approved') FilledButton(onPressed: () => _move([id], 'approved'), child: const Text('Approve')),
            OutlinedButton(onPressed: () => _edit(q), child: const Text('Edit')),
            if (q['status'] != 'retired') OutlinedButton(onPressed: () => _move([id], 'retired'), child: const Text('Retire')),
            if (q['status'] != 'draft') TextButton(onPressed: () => _move([id], 'draft'), child: const Text('Back to draft')),
          ]),
        ],
      ),
    );
  }

  Widget _bank() {
    return ListView(padding: const EdgeInsets.all(16), children: [
      Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
        for (final s in const ['draft', 'approved', 'retired'])
          ChoiceChip(
            label: Text('${s[0].toUpperCase()}${s.substring(1)} (${_counts[s] ?? 0})'),
            selected: _status == s,
            onSelected: (_) {
              _status = s;
              _picked.clear();
              _load();
            },
          ),
        DropdownButton<String>(
          value: _role,
          items: [
            const DropdownMenuItem(value: '', child: Text('All roles')),
            for (final r in _roles.keys) DropdownMenuItem(value: r, child: Text('${_roles[r]}')),
          ],
          onChanged: (v) {
            _role = v ?? '';
            _load();
          },
        ),
        FilledButton.icon(onPressed: () => _edit(), icon: const Icon(Icons.add), label: const Text('Add question')),
      ]),
      const SizedBox(height: 8),
      Text(
        _status == 'draft'
            ? 'Drafts are never asked. Read each one, fix it if needed, then approve. AI-written questions need your review.'
            : _status == 'approved'
                ? 'Altron picks from these by role, experience (difficulty) and company type.'
                : 'Retired questions are kept for the old reports, never asked again.',
        style: const TextStyle(color: Colors.black54),
      ),
      if (_qs.isNotEmpty)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Wrap(spacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
            TextButton(
              onPressed: () => setState(() => _picked.length == _qs.length
                  ? _picked.clear()
                  : _picked.addAll(_qs.map((x) => x['id'] as int))),
              child: Text(_picked.length == _qs.length ? 'Select none' : 'Select all ${_qs.length}'),
            ),
            if (_picked.isNotEmpty && _status != 'approved')
              FilledButton(onPressed: () => _move(_picked.toList(), 'approved'), child: Text('Approve ${_picked.length}')),
            if (_picked.isNotEmpty && _status != 'retired')
              OutlinedButton(onPressed: () => _move(_picked.toList(), 'retired'), child: Text('Retire ${_picked.length}')),
          ]),
        ),
      if (_qs.isEmpty) const Padding(padding: EdgeInsets.all(24), child: Text('No questions here.')),
      for (final q in _qs) _question(q as Map),
    ]);
  }

  Widget _interviews() {
    final cost = _runs.fold<double>(0, (a, r) => a + ((r['cost_usd'] ?? 0) as num).toDouble());
    return ListView(padding: const EdgeInsets.all(16), children: [
      Text('Today: ${_today.toStringAsFixed(0)} of $_cap minutes (the daily cap). '
          'Last ${_runs.length} interviews cost about \$${cost.toStringAsFixed(2)}.'),
      const SizedBox(height: 10),
      if (_runs.isEmpty) const Text('No voice interviews yet.'),
      for (final r in _runs)
        Card(
          child: ListTile(
            onTap: () => _openRun(r['id'] as int),
            title: Text('${(r['name'] ?? '').toString().isNotEmpty ? '${r['name']} · ' : ''}'
                '${_roles['${r['role']}'] ?? r['role']} · ${r['level']}'
                '${r['readiness'] == null ? ' · not graded' : ' · ${r['readiness']}% ready'}'),
            subtitle: Text('${r['phone'] ?? 'staff'} · ${r['free'] == true ? 'free' : 'learner'} · ${r['status']} · '
                '${r['minutes_used'] ?? '-'} min · \$${r['cost_usd'] ?? '-'}'
                '${(r['weak_topics'] as List?)?.isNotEmpty == true ? '\nWeak: ${(r['weak_topics'] as List).join(', ')}' : ''}'),
            trailing: Text('${r['created_at'] ?? ''}'.split('T').first),
          ),
        ),
    ]);
  }

  // One interview: the report the candidate saw, what was said, and why grading failed if it did (7 Dec 2026, founder).
  Future<void> _openRun(int id) async {
    Map d;
    try {
      d = await ApiService.partnerCall('GET', '/admin/mock-interviews/$id');
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Could not open this interview. Try again.')));
      return;
    }
    if (!mounted) return;
    final rep = (d['report'] as Map?) ?? {};
    final prof = (d['profile'] as Map?) ?? {};
    final scores = (rep['scores'] as Map?) ?? {};
    final names = (rep['score_names'] as Map?) ?? {};
    final weak = (rep['weak_topics'] as List?) ?? [];
    final talk = (d['transcript'] as List?) ?? [];
    Widget h(String t) => Padding(padding: const EdgeInsets.only(top: 14, bottom: 4),
        child: Text(t, style: const TextStyle(fontWeight: FontWeight.w700)));
    showDialog(context: context, builder: (_) => AlertDialog(
      title: Text('${prof['name'] ?? 'Candidate'} · ${d['readiness'] == null ? 'not graded' : '${d['readiness']}% ready'}'),
      content: SizedBox(width: 640, child: SingleChildScrollView(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        SelectableText('${d['phone'] ?? ''}'
            '${prof['college'] != null ? ' · ${prof['college']}' : ''}'
            '${prof['grad_year'] != null ? ' · graduating ${prof['grad_year']}' : ''}'
            ' · ${_roles['${d['role']}'] ?? d['role']} · ${d['level']} · ${d['minutes_used'] ?? '-'} min'),
        if ((rep['summary'] ?? '').toString().isNotEmpty) ...[h('Summary'), Text('${rep['summary']}')],
        if (scores.isNotEmpty) ...[h('Scores'), for (final k in scores.keys) Text('${names[k] ?? k}: ${scores[k]}/10')],
        if ((rep['strengths'] as List?)?.isNotEmpty == true) ...[h('What went well'), for (final x in rep['strengths']) Text('• $x')],
        if (weak.isNotEmpty) ...[h('Weak topics'), for (final w in weak) Text('• ${w is Map ? (w['topic'] ?? '') : w}'
            '${w is Map && (w['missing'] as List?)?.isNotEmpty == true ? ': missed ${(w['missing'] as List).join('; ')}' : ''}')],
        if (rep['recommendation'] is Map) ...[h('Recommendation'), Text('${(rep['recommendation'] as Map)['why'] ?? ''}')],
        if ((d['grade_error'] ?? '').toString().isNotEmpty) ...[h('Why it was not graded (team only)'),
          SelectableText('${d['grade_error']}', style: const TextStyle(color: Colors.red, fontSize: 12))],
        h('Transcript'),
        if (talk.isEmpty) const Text('Nothing was recorded.'),
        for (final t in talk) Padding(padding: const EdgeInsets.only(bottom: 4),
            child: Text('${t is Map && t['who'] == 'me' ? 'Candidate' : 'Altron'}: ${t is Map ? t['text'] : t}')),
      ]))),
      actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Close'))],
    ));
  }

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Mock interview'),
          actions: [IconButton(onPressed: _load, icon: const Icon(Icons.refresh))],
          bottom: const TabBar(tabs: [Tab(text: 'Question bank'), Tab(text: 'Interviews')]),
        ),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : _error.isNotEmpty
                ? Center(child: Text(_error))
                : TabBarView(children: [_bank(), _interviews()]),
      ),
    );
  }
}
