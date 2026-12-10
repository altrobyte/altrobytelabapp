// Altron inside the one app (10 Dec 2026, founder: "dono ek hi app"). Sign in once with the WhatsApp code (founder's
// or team's number), then Altron listens for its name all the time; the button starts a talk now. The tasks widget on
// the home screen uses the same sign-in.

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../constants/api_constants.dart';
import '../constants/app_colors.dart';
import '../founder_main.dart' show AltronLogin;
import 'books_screen.dart';

const _native = MethodChannel('altron/native');

class AltronTab extends StatefulWidget {
  const AltronTab({super.key});

  @override
  State<AltronTab> createState() => _AltronTabState();
}

class _AltronTabState extends State<AltronTab> {
  String? _key;
  String _line = '';

  @override
  void initState() {
    super.initState();
    SharedPreferences.getInstance().then((p) => setState(() => _key = p.getString('jarvis_key') ?? ''));
  }

  Future<void> _signedIn(String key) async {
    await (await SharedPreferences.getInstance()).setString('jarvis_key', key);
    setState(() => _key = key);
    _talk();
  }

  Future<void> _talk() async {
    if (!(await Permission.microphone.request()).isGranted) {
      setState(() => _line = 'Altron needs the microphone. Allow it in Settings → Apps → Altron → Permissions.');
      return;
    }
    await [Permission.contacts, Permission.phone].request();
    try {
      final r = await _native.invokeMethod('start', {'key': _key, 'api': ApiConstants.baseUrl});
      setState(() => _line = r == 'needs_overlay' ? 'Turn on "Display over other apps" for Altron, then come back.' : '');
    } catch (_) {
      setState(() => _line = 'Altron could not start. Try again.');
    }
  }

  Future<void> _signOut() async {
    try { await _native.invokeMethod('stop'); } catch (_) {}
    await (await SharedPreferences.getInstance()).remove('jarvis_key');
    setState(() => _key = '');
  }

  @override
  Widget build(BuildContext context) {
    if (_key == null) return const Center(child: CircularProgressIndicator());
    if (_key!.isEmpty) return AltronLogin(onKey: _signedIn);
    return ListView(padding: const EdgeInsets.all(20), children: [
      const SizedBox(height: 12),
      const Icon(Icons.graphic_eq, size: 72, color: AppColors.primary),
      const SizedBox(height: 12),
      const Text('Say "Altron" anytime', textAlign: TextAlign.center, style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700)),
      const SizedBox(height: 8),
      const Text('Calls, leads, feedback, follow-ups, tasks: just tell Altron and it does it.',
          textAlign: TextAlign.center, style: TextStyle(fontSize: 15, color: Colors.black54)),
      const SizedBox(height: 24),
      FilledButton.icon(onPressed: _talk, icon: const Icon(Icons.mic), label: const Text('Talk to Altron now')),
      if (_line.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 14), child: Text(_line, textAlign: TextAlign.center)),
      const SizedBox(height: 12),
      OutlinedButton.icon(
        onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => BooksScreen(founderKey: _key!))),
        icon: const Icon(Icons.account_balance_wallet_outlined),
        label: const Text('Books: sales and expenses'),
      ),
      const SizedBox(height: 28),
      const Card(child: Padding(padding: EdgeInsets.all(14), child: Text(
          'Tasks on your home screen: long-press the home screen → Widgets → Altron → drag "Altron · Today" out. Tap its title to refresh.',
          style: TextStyle(fontSize: 14)))),
      const SizedBox(height: 12),
      TextButton(onPressed: _signOut, child: const Text('Turn off Altron and sign out')),
    ]);
  }
}
