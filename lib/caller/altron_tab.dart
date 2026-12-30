// Altron inside the one app, without a tab of its own (31 Dec 2026, founder: "Altron ke liye separate tab ki need nahi,
// vo app kholte hi khud khulega", "login ke baad double login kyun", "custom name de paaye setting me").
//
// On app open (Altron.autoStart): Altron's key comes from the team login (/founder/key-from-caller, for the owner and
// team leads only, since the key reads the whole CRM), and listening starts in the background without opening the orb.
// The menu's "Altron" page holds the custom name, Talk now and the on/off switch. The old WhatsApp-code sign-in stays
// there only for a phone whose login cannot get a key. Books moved out of the app (founder, 31 Dec).

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../constants/api_constants.dart';
import '../constants/app_colors.dart';
import '../founder_main.dart' show AltronLogin;
import 'caller_controller.dart';

class Altron {
  static const native = MethodChannel('altron/native');
  static bool _tried = false;

  /// Once per app run, quietly: get a key if there is none, then listen. Any problem leaves Altron off, never in the way.
  static Future<void> autoStart(CallerController c) async {
    if (_tried || c.demo) return;
    _tried = true;
    final p = await SharedPreferences.getInstance();
    if (p.getBool('altron_off') == true) return;
    var key = p.getString('jarvis_key') ?? '';
    if (key.isEmpty) {
      try {
        key = await c.api.altronKey();
      } catch (_) {
        return; // not the owner or a team lead, or no network: the app works without Altron
      }
      if (key.isEmpty) return;
      await p.setString('jarvis_key', key);
    }
    if (!(await Permission.microphone.request()).isGranted) return;
    // The orb needs "Display over other apps"; ask for it once, not on every opening.
    final canOverlay = await native.invokeMethod<bool>('canOverlay').catchError((_) => true) ?? true;
    if (!canOverlay && p.getBool('altron_overlay_asked') == true) return;
    await p.setBool('altron_overlay_asked', true);
    await start(talk: false);
  }

  /// Start listening (talk=false) or talking now (talk=true). Returns what the phone said ("started", "needs_overlay").
  static Future<String> start({required bool talk}) async {
    final p = await SharedPreferences.getInstance();
    final key = p.getString('jarvis_key') ?? '';
    if (key.isEmpty) return 'no_key';
    await [Permission.contacts, Permission.phone].request();
    try {
      return '${await native.invokeMethod('start', {
            'key': key,
            'api': ApiConstants.baseUrl,
            'talk': talk,
            'wake': p.getString('altron_wake') ?? '',
          })}';
    } catch (_) {
      return 'failed';
    }
  }

  /// Signing out of the app signs Altron out too, so the next person on this phone does not get the owner's Altron.
  static Future<void> signOut() async {
    await stop();
    final p = await SharedPreferences.getInstance();
    await p.remove('jarvis_key');
    _tried = false;
  }

  static Future<void> stop() async {
    try {
      await native.invokeMethod('stop');
    } catch (_) {}
  }
}

/// The menu's Altron page: on/off, the custom name, Talk now.
class AltronSettingsScreen extends StatefulWidget {
  const AltronSettingsScreen({super.key});

  @override
  State<AltronSettingsScreen> createState() => _AltronSettingsScreenState();
}

class _AltronSettingsScreenState extends State<AltronSettingsScreen> {
  String? _key;
  bool _on = true;
  String _line = '';
  final _wake = TextEditingController();

  @override
  void initState() {
    super.initState();
    SharedPreferences.getInstance().then((p) => setState(() {
          _key = p.getString('jarvis_key') ?? '';
          _on = p.getBool('altron_off') != true;
          _wake.text = p.getString('altron_wake') ?? '';
        }));
  }

  @override
  void dispose() {
    _wake.dispose();
    super.dispose();
  }

  void _said(String r) => setState(() => _line = switch (r) {
        'needs_overlay' => 'Turn on "Display over other apps" for this app, then come back and tap again.',
        'failed' => 'Altron could not start. Try again.',
        'no_key' => 'Altron is not signed in on this phone.',
        _ => '',
      });

  Future<void> _signedIn(String key) async {
    final p = await SharedPreferences.getInstance();
    await p.setString('jarvis_key', key);
    await p.remove('altron_off');
    setState(() {
      _key = key;
      _on = true;
    });
    _said(await Altron.start(talk: false));
  }

  Future<void> _toggle(bool on) async {
    final p = await SharedPreferences.getInstance();
    setState(() => _on = on);
    if (on) {
      await p.remove('altron_off');
      _said(await Altron.start(talk: false));
    } else {
      await p.setBool('altron_off', true);
      await Altron.stop();
      setState(() => _line = 'Altron is off. It will stay off until you turn it on here.');
    }
  }

  Future<void> _saveWake() async {
    final name = _wake.text.trim().toLowerCase().replaceAll(RegExp(r'[^a-z ]'), ' ').replaceAll(RegExp(r' +'), ' ').trim();
    final p = await SharedPreferences.getInstance();
    await p.setString('altron_wake', name);
    _wake.text = name;
    if (_on) _said(await Altron.start(talk: false));
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(name.isEmpty ? 'Custom name removed. Say "Altron" or "Jarvis".' : 'Say "$name" to call Altron.')));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Altron'), backgroundColor: AppColors.primary, foregroundColor: Colors.white),
      body: _key == null
          ? const Center(child: CircularProgressIndicator())
          : _key!.isEmpty
              ? AltronLogin(onKey: _signedIn)
              : ListView(padding: const EdgeInsets.all(18), children: [
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Altron listens in the background', style: TextStyle(fontWeight: FontWeight.w700)),
                    subtitle: const Text('Starts by itself when the app opens.'),
                    value: _on,
                    onChanged: _toggle,
                  ),
                  const Divider(height: 28),
                  const Text('Your name for Altron', style: TextStyle(fontWeight: FontWeight.w700)),
                  const SizedBox(height: 6),
                  TextField(
                    controller: _wake,
                    textCapitalization: TextCapitalization.words,
                    decoration: const InputDecoration(hintText: 'e.g. Friday', border: OutlineInputBorder(), isDense: true),
                  ),
                  const SizedBox(height: 6),
                  const Text('"Altron" and "Jarvis" always work. A custom name works best as a common English-sounding '
                      'word of one or two parts; a rare name may not be heard, so test it once after saving.',
                      style: TextStyle(fontSize: 12.5, color: AppColors.textSecondary)),
                  const SizedBox(height: 8),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: FilledButton(onPressed: _saveWake, child: const Text('Save name')),
                  ),
                  const Divider(height: 28),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 14)),
                      onPressed: () async => _said(await Altron.start(talk: true)),
                      icon: const Icon(Icons.mic),
                      label: const Text('Talk to Altron now'),
                    ),
                  ),
                  if (_line.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 12), child: Text(_line)),
                ]),
    );
  }
}
