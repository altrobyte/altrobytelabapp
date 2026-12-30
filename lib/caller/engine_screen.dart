// Lead Engine (31 Dec 2026, founder: "lead engine par kaam karna hai, uska tab rakh dena bas, jisme connect Instagram
// ka option ho for now"). Where the last 30 days' leads came from, read from the CRM, and the way to connect Instagram:
// that connection already lives in Altrobot (its Instagram screen), so this opens it instead of building a second one.

import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../constants/app_colors.dart';
import 'caller_api.dart';
import 'caller_controller.dart';

const altrobotInstagram = 'https://dhantrack-29b4c.web.app/#/instagram';

class EngineScreen extends StatefulWidget {
  const EngineScreen({super.key});

  @override
  State<EngineScreen> createState() => _EngineScreenState();
}

class _EngineScreenState extends State<EngineScreen> {
  Map<String, dynamic>? _data;
  String? _problem;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _problem = null);
    try {
      final d = await context.read<CallerController>().api.analytics(30);
      if (mounted) setState(() => _data = d);
    } on CallerError catch (e) {
      if (mounted) setState(() => _problem = e.message);
    } catch (_) {
      if (mounted) setState(() => _problem = 'Could not load the sources. Pull down to try again.');
    }
  }

  Future<void> _instagram() async {
    final msg = ScaffoldMessenger.of(context);
    var ok = false;
    try {
      ok = await launchUrl(Uri.parse(altrobotInstagram), mode: LaunchMode.externalApplication);
    } catch (_) {}
    if (!ok) msg.showSnackBar(const SnackBar(content: Text('Could not open the browser. Open Altrobot > Instagram.')));
  }

  @override
  Widget build(BuildContext context) {
    final sources = ((_data?['sources'] as List?) ?? const []).map((e) => (e as Map).cast<String, dynamic>()).toList();
    final top = sources.isEmpty ? 1 : sources.map((s) => (s['n'] as num).toInt()).reduce((a, b) => a > b ? a : b);
    final total = sources.fold<int>(0, (a, s) => a + (s['n'] as num).toInt());
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(padding: const EdgeInsets.all(14), children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Row(children: [
                FaIcon(FontAwesomeIcons.instagram, color: Color(0xFFC13584)),
                SizedBox(width: 10),
                Text('Instagram', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
              ]),
              const SizedBox(height: 6),
              const Text('Connect the Instagram account so DMs and comments come in as leads and get an automatic reply '
                  'with the WhatsApp number.', style: TextStyle(color: AppColors.textSecondary)),
              const SizedBox(height: 10),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(backgroundColor: const Color(0xFFC13584)),
                  onPressed: _instagram,
                  icon: const Icon(Icons.link),
                  label: const Text('Connect Instagram'),
                ),
              ),
              const SizedBox(height: 4),
              const Text('Opens Altrobot in the browser; sign in there with the business login.',
                  style: TextStyle(fontSize: 12, color: AppColors.textSecondary)),
            ]),
          ),
        ),
        const SizedBox(height: 12),
        Text('Where leads came from · last 30 days${total > 0 ? ' · $total' : ''}',
            style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
        const SizedBox(height: 8),
        if (_problem != null)
          Column(children: [Text(_problem!), TextButton(onPressed: _load, child: const Text('Try again'))])
        else if (_data == null)
          const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator()))
        else if (sources.isEmpty)
          const Text('No new leads in the last 30 days.', style: TextStyle(color: AppColors.textSecondary))
        else
          for (final s in sources)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Expanded(child: Text(_label('${s['source']}'), style: const TextStyle(fontWeight: FontWeight.w600))),
                  Text('${s['n']}', style: const TextStyle(fontWeight: FontWeight.w800)),
                ]),
                const SizedBox(height: 4),
                ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: LinearProgressIndicator(
                    value: (s['n'] as num).toDouble() / top,
                    minHeight: 8,
                    backgroundColor: Colors.black12,
                    color: AppColors.primary,
                  ),
                ),
              ]),
            ),
      ]),
    );
  }
}

/// The CRM's source codes in plain words; anything unknown is shown as it is.
String _label(String s) => const {
      'other': 'Other / not known',
      'call': 'Phone calls',
      'calls': 'Phone calls',
      'whatsapp': 'WhatsApp',
      'wa': 'WhatsApp',
      'booking': 'Demo booking page',
      'instagram': 'Instagram',
      'website': 'Website',
      'signup': 'App / website sign-up',
      'live_session': 'Live class registration',
    }[s.toLowerCase()] ??
    s.replaceAll('_', ' ');
