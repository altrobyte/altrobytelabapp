// The founder's Altron as its own small Android app (24-25 Oct 2026).
//
// Everything Altron does lives in the phone's own code (android/app/src/altron, WakeService): it listens for "Altron"
// offline, shows a see-through HUD orb over any app (drag it anywhere; a tap ends the talk), runs the live voice out of
// sight under it, and stops the voice the moment the talk is over. Stop in the notification turns it all off.
//
// This screen only asks for the microphone, hands the app's key to that code and steps away. The key is traded for a
// sign-in each time Altron wakes. Since 21 Nov 2026 (founder: "login only mere number se") the key comes from a one-time
// WhatsApp OTP to the founder's own number (the server refuses every other number) and is kept on the phone; a key
// built in with --dart-define=FOUNDER_KEY still works and skips the login.
//
//   python tools/fetch_vosk_model.py
//   flutter build apk --release --flavor altron -t lib/founder_main.dart

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'constants/api_constants.dart';

const _builtInKey = String.fromEnvironment('FOUNDER_KEY');
const _native = MethodChannel('altron/native');

void main() => runApp(const MaterialApp(debugShowCheckedModeBanner: false, home: _Start()));

class _Start extends StatefulWidget {
  const _Start();

  @override
  State<_Start> createState() => _StartState();
}

class _StartState extends State<_Start> {
  String _line = '';
  bool _login = false;

  @override
  void initState() {
    super.initState();
    _go();
  }

  Future<void> _go() async {
    var key = _builtInKey;
    if (key.isEmpty) {
      key = (await SharedPreferences.getInstance()).getString('jarvis_key') ?? '';
    }
    if (key.isEmpty) {
      if (mounted) setState(() => _login = true);
      return;
    }
    if (!(await Permission.microphone.request()).isGranted) {
      setState(() => _line = 'Altron needs the microphone. Allow it in Settings → Apps → Altron → Permissions, then open Altron again.');
      return;
    }
    // For "Altron, Ravi ko call karo". Saying no only means Altron cannot place calls.
    await [Permission.contacts, Permission.phone].request();
    try {
      final r = await _native.invokeMethod('start', {'key': key, 'api': ApiConstants.baseUrl});
      if (r == 'needs_overlay' && mounted) setState(() => _line = 'Turn on "Display over other apps" for Altron, then come back.');
    } catch (_) {
      if (mounted) setState(() => _line = 'Altron could not start. Open it again.');
    }
  }

  Future<void> _signedIn(String key) async {
    await (await SharedPreferences.getInstance()).setString('jarvis_key', key);
    if (!mounted) return;
    setState(() => _login = false);
    _go();
  }

  @override
  Widget build(BuildContext context) => _login
      ? AltronLogin(onKey: _signedIn)
      : Scaffold(
        backgroundColor: Colors.transparent,
        body: _line.isEmpty
            ? const SizedBox.shrink()
            : Center(
                child: Container(
                  margin: const EdgeInsets.all(24),
                  padding: const EdgeInsets.all(18),
                  decoration: BoxDecoration(color: const Color(0xFF0F2530), borderRadius: BorderRadius.circular(16)),
                  child: Text(_line, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontSize: 15, height: 1.4)),
                ),
              ),
      );
}

/// One-time sign-in: a WhatsApp code to the founder's number. The server sends a code only to that number.
class AltronLogin extends StatefulWidget {
  const AltronLogin({super.key, required this.onKey});
  final Future<void> Function(String key) onKey;

  @override
  State<AltronLogin> createState() => _AltronLoginState();
}

class _AltronLoginState extends State<AltronLogin> {
  final _phone = TextEditingController();
  final _otp = TextEditingController();
  bool _sent = false, _busy = false;
  String _msg = '';

  Future<void> _post(String path, Map<String, String> body, Future<void> Function(Map<String, dynamic>) ok) async {
    setState(() { _busy = true; _msg = ''; });
    try {
      final r = await http
          .post(Uri.parse('${ApiConstants.baseUrl}$path'), headers: {'Content-Type': 'application/json'}, body: jsonEncode(body))
          .timeout(const Duration(seconds: 25));
      if (!mounted) return;
      if (r.statusCode == 200) {
        await ok(jsonDecode(r.body) as Map<String, dynamic>);
      } else if (r.statusCode == 403) {
        setState(() => _msg = 'Altron sirf founder ya team ke number se khulta hai.');
      } else if (r.statusCode == 400) {
        setState(() => _msg = 'Code galat hai ya purana ho gaya. Naya code mangaiye.');
      } else {
        setState(() => _msg = 'Code nahi bhej paaye. Ek minute baad phir try kijiye.');
      }
    } catch (_) {
      if (mounted) setState(() => _msg = 'Internet check kijiye aur phir try kijiye.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _send() => _post('/founder/otp/request', {'phone': _phone.text.trim()}, (_) async => setState(() => _sent = true));

  void _verify() => _post('/founder/otp/verify', {'phone': _phone.text.trim(), 'otp': _otp.text.trim()},
      (j) => widget.onKey(j['key'] as String));

  InputDecoration _box(String hint) => InputDecoration(
        hintText: hint,
        hintStyle: const TextStyle(color: Color(0xFF5F7E8C)),
        filled: true,
        fillColor: const Color(0xFF0B1820),
        counterText: '',
        enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: const BorderSide(color: Color(0xFF1D3442))),
        disabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: const BorderSide(color: Color(0xFF13232D))),
        focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: const BorderSide(color: Color(0xFF00E5FF))),
      );

  @override
  void dispose() {
    _phone.dispose();
    _otp.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: const Color(0xFF05080D),
        body: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                const Text('JARVIS',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: Color(0xFF00E5FF), fontSize: 30, letterSpacing: 8, fontWeight: FontWeight.w300)),
                const SizedBox(height: 8),
                Text(_sent ? 'WhatsApp par aaya 6 digit code daaliye' : 'Apna number daaliye, WhatsApp par code aayega',
                    textAlign: TextAlign.center, style: const TextStyle(color: Color(0xFF8FB3C2))),
                const SizedBox(height: 28),
                TextField(
                  controller: _phone,
                  enabled: !_sent && !_busy,
                  keyboardType: TextInputType.phone,
                  maxLength: 13,
                  style: const TextStyle(color: Colors.white, fontSize: 18, letterSpacing: 1.5),
                  decoration: _box('Mobile number'),
                ),
                if (_sent) ...[
                  const SizedBox(height: 14),
                  TextField(
                    controller: _otp,
                    enabled: !_busy,
                    autofocus: true,
                    keyboardType: TextInputType.number,
                    maxLength: 6,
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: Colors.white, fontSize: 24, letterSpacing: 10),
                    decoration: _box('------'),
                    onSubmitted: (_) => _verify(),
                  ),
                ],
                const SizedBox(height: 20),
                FilledButton(
                  style: FilledButton.styleFrom(
                      backgroundColor: const Color(0xFF00E5FF),
                      foregroundColor: const Color(0xFF02161C),
                      padding: const EdgeInsets.symmetric(vertical: 16),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
                  onPressed: _busy ? null : (_sent ? _verify : _send),
                  child: _busy
                      ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                      : Text(_sent ? 'Login' : 'Code bhejo', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
                ),
                if (_sent)
                  TextButton(
                    onPressed: _busy ? null : () => setState(() { _sent = false; _otp.clear(); _msg = ''; }),
                    child: const Text('Number badlein / naya code', style: TextStyle(color: Color(0xFF8FB3C2))),
                  ),
                if (_msg.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  Text(_msg, textAlign: TextAlign.center, style: const TextStyle(color: Color(0xFFFF8A80))),
                ],
              ]),
            ),
          ),
        ),
      );
}
