import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../constants/app_colors.dart';
import '../../services/api_service.dart';
import '../../widgets/auth_sheet.dart';
import '../../widgets/registration_success_card.dart';
import 'plan_pay.dart';

/// The page behind an enrolment form's link (/enroll/<slug>). Public: anyone with the link can open it, and fills it
/// after signing in with their WhatsApp number. The server checks the sign-in itself; this page never decides who someone is.
class EnrolScreen extends StatefulWidget {
  final String slug;

  /// The programme plan chosen on the plans page (plan1, plan2, plan3), when the person came from there.
  final String? plan;
  const EnrolScreen({super.key, required this.slug, this.plan});

  @override
  State<EnrolScreen> createState() => _EnrolScreenState();
}

class _EnrolScreenState extends State<EnrolScreen> {
  Map<String, dynamic>? _form;
  String? _loadError;
  bool _signedIn = false;
  final _phone = TextEditingController();
  final Map<String, TextEditingController> _text = {};
  final Map<String, String?> _choice = {};
  final Map<String, Set<String>> _multi = {};
  bool _busy = false;
  String? _error;
  Map<String, dynamic>? _done;
  Map<String, dynamic>? _checkout; // what the chosen plan costs today, from the server

  @override
  void initState() {
    super.initState();
    ApiService.learnerToken().then((t) {
      if (mounted && t != null && t.isNotEmpty) setState(() => _signedIn = true);
    });
    final plan = widget.plan;
    if (plan != null && plan.isNotEmpty) {
      ApiService.programCheckout(plan).then((c) {
        if (mounted) setState(() => _checkout = c);
      }).catchError((_) {}); // an unknown plan: the form still works, without the payment step
    }
    () async {
      try {
        final f = await ApiService.publicEnrolmentForm(widget.slug);
        for (final q in (f['fields'] as List)) {
          if (q['type'] == 'choice') {
            _choice['${q['id']}'] = null;
          } else if (q['type'] == 'multi') {
            _multi['${q['id']}'] = <String>{};
          } else {
            _text['${q['id']}'] = TextEditingController();
          }
        }
        _form = f;
      } catch (e) {
        _loadError = e.toString().replaceFirst('Exception: ', '');
      }
      if (mounted) setState(() {});
    }();
  }

  Future<void> _signIn() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      _signedIn = await showAuthSheet(context, reason: 'to fill the enrolment form', phoneOnly: true);
    } catch (_) {
      _error = 'Sign-in did not complete. Please try again.';
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _submit() async {
    if (!_signedIn) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final answers = <String, dynamic>{
        for (final e in _text.entries) e.key: e.value.text.trim(),
        for (final e in _choice.entries) e.key: e.value ?? '',
        for (final e in _multi.entries) e.key: e.value.toList(),
      };
      _done = await ApiService.submitEnrolment(widget.slug, '', _phone.text.trim(), answers, plan: _checkout == null ? null : widget.plan);
    } catch (e) {
      _error = e.toString().replaceFirst('Exception: ', '');
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  void dispose() {
    _phone.dispose();
    for (final c in _text.values) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF4F6FB),
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: Card(
              elevation: 0,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: BorderSide(color: Colors.black.withValues(alpha: 0.08))),
              child: Padding(padding: const EdgeInsets.all(24), child: _body()),
            ),
          ),
        ),
      ),
    );
  }

  Widget _body() {
    if (_loadError != null) {
      return Column(mainAxisSize: MainAxisSize.min, children: [
        const Icon(Icons.error_outline_rounded, size: 40, color: Colors.black38),
        const SizedBox(height: 10),
        Text(_loadError!, textAlign: TextAlign.center),
      ]);
    }
    final form = _form;
    if (form == null) return const SizedBox(height: 120, child: Center(child: CircularProgressIndicator()));
    final done = _done;
    final checkout = _checkout;
    if (done != null && checkout != null && done['plan'] != null) {
      // Enrolled for a plan: the next thing is paying for it, not a thank-you page.
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
        Row(children: [
          const Icon(Icons.check_circle_rounded, color: AppColors.success),
          const SizedBox(width: 8),
          Expanded(child: Text('Step 1 done: your details are saved (${done['email']})', style: GoogleFonts.inter(fontWeight: FontWeight.w600, fontSize: 13.5))),
        ]),
        const SizedBox(height: 18),
        PlanPaySection(
          checkout: checkout,
          onPaid: (reference) async {
            final r = await ApiService.enrolPaid(widget.slug, '', reference);
            // 19 Dec 2026, founder: a card to download and share right after paying.
            if (mounted) {
              final plan = '${checkout['name'] ?? 'Altrobyte'}'.split(' (').first;
              final college = _text['college']?.text.trim() ?? '';
              final branch = _text['branch']?.text.trim() ?? '';
              showRegistrationSuccessDialog(context,
                  typeLabel: 'PROGRAM',
                  title: 'Product Engineering Program · $plan',
                  studentName: '${done['name'] ?? ''}'.trim().isEmpty ? null : '${done['name']}',
                  affiliation: college.isEmpty ? null : college,
                  branch: branch.isEmpty ? null : branch,
                  claimedPaid: true);
            }
            return '${r['message'] ?? 'Thank you! We will confirm your seat on WhatsApp.'}';
          },
        ),
        const SizedBox(height: 14),
        Center(
          child: TextButton.icon(
            onPressed: () => context.go('/download'),
            icon: const Icon(Icons.download_rounded, size: 18),
            label: const Text('Meanwhile: get the Altrobyte app'),
          ),
        ),
      ]);
    }
    if (done != null) {
      return Column(mainAxisSize: MainAxisSize.min, children: [
        const Icon(Icons.check_circle_rounded, size: 52, color: AppColors.success),
        const SizedBox(height: 12),
        Text(done['updated'] == true ? 'Your response is updated' : 'You are enrolled', style: GoogleFonts.poppins(fontWeight: FontWeight.w700, fontSize: 20)),
        const SizedBox(height: 8),
        Text('${done['message']}', textAlign: TextAlign.center, style: GoogleFonts.inter(height: 1.5)),
        const SizedBox(height: 6),
        Text('${done['email']}', style: GoogleFonts.inter(color: AppColors.textSecondary, fontSize: 12)),
        const SizedBox(height: 16),
        ElevatedButton.icon(
          onPressed: () => context.go('/download'),
          icon: const Icon(Icons.download_rounded),
          label: const Text('Next: get the Altrobyte app'),
          style: ElevatedButton.styleFrom(backgroundColor: AppColors.accent, foregroundColor: Colors.white, padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14)),
        ),
        const SizedBox(height: 8),
        TextButton(onPressed: () => setState(() => _done = null), child: const Text('Change my answers')),
      ]);
    }
    final fields = (form['fields'] as List).cast<Map>();
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        Image.asset('assets/images/altrobyte_icon.png', height: 28, errorBuilder: (_, __, ___) => const SizedBox.shrink()),
        const SizedBox(width: 8),
        Text('Altrobyte Lab', style: GoogleFonts.poppins(fontWeight: FontWeight.w600, color: AppColors.primary)),
      ]),
      const SizedBox(height: 16),
      Text('${form['title']}', style: GoogleFonts.poppins(fontWeight: FontWeight.w700, fontSize: 22, color: AppColors.textPrimary)),
      if ('${form['description']}'.isNotEmpty) ...[
        const SizedBox(height: 8),
        Text('${form['description']}', style: GoogleFonts.inter(height: 1.5, color: AppColors.textSecondary)),
      ],
      // What the seat opens, before any price (14 Nov 2026, founder: the price comes after, not first).
      if (checkout != null) ...[
        const SizedBox(height: 14),
        for (final line in const [
          'Every lesson of the roadmap: notes, recordings, experiments and projects',
          'Altron, the AI teacher, on every lesson',
          'Live classes with industrial engineers, online or in Indore',
          'Your own lab kit, mentor reviews and placement help',
        ])
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Icon(Icons.check_circle_rounded, size: 18, color: AppColors.success),
              const SizedBox(width: 8),
              Expanded(child: Text(line, style: GoogleFonts.inter(fontSize: 14, height: 1.4, color: AppColors.textPrimary))),
            ]),
          ),
      ],
      const SizedBox(height: 20),
      if (form['is_open'] != true)
        Text('This form is not accepting responses right now.', style: GoogleFonts.inter(color: AppColors.error, fontWeight: FontWeight.w600))
      else if (!_signedIn) ...[
        Text('Sign in with your WhatsApp number to fill this form.', style: GoogleFonts.inter(fontWeight: FontWeight.w600)),
        const SizedBox(height: 12),
        SizedBox(
          width: double.infinity,
          height: 48,
          child: OutlinedButton.icon(
            onPressed: _busy ? null : _signIn,
            icon: const Icon(Icons.login_rounded),
            label: Text(_busy ? 'Opening…' : 'Sign in with WhatsApp'),
          ),
        ),
        if (checkout != null) ...[const SizedBox(height: 18), PlanBanner(checkout: checkout)],
      ] else ...[
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(color: const Color(0xFFF1F5FF), borderRadius: BorderRadius.circular(10)),
          child: Row(children: [
            const Icon(Icons.verified_user_rounded, color: AppColors.primary, size: 20),
            const SizedBox(width: 10),
            Expanded(child: Text('Signed in with your WhatsApp number', style: GoogleFonts.inter(fontWeight: FontWeight.w600))),
          ]),
        ),
        const SizedBox(height: 14),
        TextField(controller: _phone, keyboardType: TextInputType.phone, decoration: _dec('Mobile / WhatsApp number *', hint: 'e.g. 9876543210')),
        for (var i = 0; i < fields.length; i++) ...[
          if ('${fields[i]['section'] ?? ''}'.isNotEmpty && (i == 0 || '${fields[i - 1]['section'] ?? ''}' != '${fields[i]['section']}')) ...[
            const SizedBox(height: 22),
            Text('${fields[i]['section']}', style: GoogleFonts.poppins(fontWeight: FontWeight.w700, fontSize: 15, color: AppColors.primary)),
            const Divider(height: 14),
          ],
          const SizedBox(height: 12),
          _question(fields[i]),
        ],
        if (_error != null) Padding(padding: const EdgeInsets.only(top: 12), child: Text(_error!, style: GoogleFonts.inter(color: AppColors.error, fontSize: 13))),
        if (checkout != null) ...[const SizedBox(height: 18), PlanBanner(checkout: checkout)],
        const SizedBox(height: 18),
        SizedBox(
          width: double.infinity,
          height: 48,
          child: ElevatedButton(
            onPressed: _busy ? null : _submit,
            style: ElevatedButton.styleFrom(backgroundColor: AppColors.primary, foregroundColor: Colors.white),
            child: Text(_busy ? 'Submitting…' : 'Submit'),
          ),
        ),
      ],
      if (!_signedIn && _error != null) Padding(padding: const EdgeInsets.only(top: 12), child: Text(_error!, style: GoogleFonts.inter(color: AppColors.error, fontSize: 13))),
    ]);
  }

  Widget _question(Map q) {
    final id = '${q['id']}';
    final label = '${q['label']}${q['required'] == true ? ' *' : ''}';
    switch (q['type']) {
      case 'choice':
        return DropdownButtonFormField<String>(
          initialValue: _choice[id],
          isExpanded: true,
          decoration: _dec(label),
          items: [for (final o in (q['options'] as List)) DropdownMenuItem(value: '$o', child: Text('$o'))],
          onChanged: (v) => setState(() => _choice[id] = v),
        );
      case 'multi':
        return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(label, style: GoogleFonts.inter(fontWeight: FontWeight.w600, fontSize: 13.5)),
          const SizedBox(height: 8),
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final o in (q['options'] as List))
              FilterChip(
                label: Text('$o'),
                selected: _multi[id]?.contains('$o') == true,
                onSelected: (on) => setState(() => on ? _multi[id]!.add('$o') : _multi[id]!.remove('$o')),
              ),
          ]),
        ]);
      default:
        return TextField(controller: _text[id], maxLines: q['type'] == 'long' ? 4 : 1, decoration: _dec(label));
    }
  }

  InputDecoration _dec(String label, {String? hint}) =>
      InputDecoration(labelText: label, hintText: hint, border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)));
}
