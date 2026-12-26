// Milk Monitoring Solutions by Altrobyte Automation (26 Dec 2026): the dairy collection app.
// Entry point of the `dairy` flavor:  flutter run --flavor dairy -t lib/dairy/dairy_main.dart
//
// Sign-in is the same WhatsApp code as every Altrobyte app; the number must be linked to a dairy by Altrobyte (the
// founder and team land in the Demo Dairy). Everything else is in dairy_screens.dart; data in dairy_store.dart.

import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;

import '../constants/api_constants.dart';
import 'dairy_screens.dart';
import 'dairy_store.dart';

const kInk = Color(0xFF13315C);
const kTeal = Color(0xFF0E7C7B);
const kCream = Color(0xFFF6F4EE);
const kGreen = Color(0xFF1E9E5A);
const kRed = Color(0xFFD64545);
const kSoft = Color(0xFF6B7A90);

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
  await DairyStore.i.load();
  runApp(const DairyApp());
}

ThemeData dairyTheme() {
  final base = ThemeData(useMaterial3: true, colorScheme: ColorScheme.fromSeed(seedColor: kTeal, primary: kTeal, secondary: kInk));
  return base.copyWith(
    scaffoldBackgroundColor: kCream,
    appBarTheme: const AppBarTheme(backgroundColor: kCream, foregroundColor: kInk, elevation: 0, centerTitle: false,
        titleTextStyle: TextStyle(color: kInk, fontSize: 20, fontWeight: FontWeight.w700)),
    inputDecorationTheme: InputDecorationTheme(
      filled: true, fillColor: Colors.white,
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: const BorderSide(color: Color(0xFFDCE3EA))),
      enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: const BorderSide(color: Color(0xFFDCE3EA))),
      focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: const BorderSide(color: kTeal, width: 2)),
    ),
    filledButtonTheme: FilledButtonThemeData(style: FilledButton.styleFrom(
        backgroundColor: kTeal, minimumSize: const Size.fromHeight(54),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        textStyle: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700))),
    cardTheme: CardThemeData(color: Colors.white, elevation: 0, margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18), side: const BorderSide(color: Color(0xFFE6EAF0)))),
  );
}

class DairyApp extends StatelessWidget {
  const DairyApp({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'Altrobyte Dairy',
        debugShowCheckedModeBanner: false,
        theme: dairyTheme(),
        home: const _Gate(),
      );
}

class _Gate extends StatefulWidget {
  const _Gate();
  @override
  State<_Gate> createState() => _GateState();
}

class _GateState extends State<_Gate> {
  String _error = '';
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _start();
  }

  Future<void> _start() async {
    final s = DairyStore.i;
    setState(() { _loading = true; _error = ''; });
    if (s.token.isNotEmpty) {
      try {
        await s.refresh();
      } on DairyError catch (e) {
        // Offline with a saved copy: work offline. Otherwise show why.
        if (s.me.isEmpty || s.token.isEmpty) _error = e.message;
      }
    }
    if (mounted) setState(() => _loading = false);
  }

  @override
  Widget build(BuildContext context) {
    final s = DairyStore.i;
    if (_loading) return const Scaffold(body: Center(child: CircularProgressIndicator()));
    if (s.token.isEmpty) return SignIn(onDone: _start);
    if (s.me.isEmpty) {
      return Scaffold(
        body: SafeArea(child: Padding(padding: const EdgeInsets.all(24), child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
          const Icon(Icons.info_outline, size: 48, color: kInk),
          const SizedBox(height: 12),
          Text(_error.isEmpty ? 'Could not open your dairy.' : _error, textAlign: TextAlign.center, style: const TextStyle(fontSize: 16)),
          const SizedBox(height: 20),
          FilledButton(onPressed: _start, child: const Text('Try again')),
          TextButton(onPressed: () async { await s.setToken(''); _start(); }, child: const Text('Use another number')),
        ]))),
      );
    }
    return HomeScreen(onSignOut: () async { await s.setToken(''); _start(); });
  }
}

class SignIn extends StatefulWidget {
  final VoidCallback onDone;
  const SignIn({super.key, required this.onDone});
  @override
  State<SignIn> createState() => _SignInState();
}

class _SignInState extends State<SignIn> {
  final _phone = TextEditingController(), _otp = TextEditingController(), _name = TextEditingController();
  bool _sent = false, _busy = false, _needName = false;
  String _error = '';

  String get _digits {
    final d = _phone.text.replaceAll(RegExp(r'\D'), '');
    return d.length > 10 ? d.substring(d.length - 10) : d;
  }

  Future<void> _post(String path, Map body) async {
    final r = await http.post(Uri.parse('${ApiConstants.baseUrl}$path'),
        headers: {'Content-Type': 'application/json'}, body: jsonEncode(body)).timeout(const Duration(seconds: 20));
    final data = jsonDecode(utf8.decode(r.bodyBytes));
    // A first-time number: the server wants a name before it makes the account (the code stays valid).
    if (r.statusCode == 422 && path.endsWith('verify-otp')) throw _NeedName();
    if (r.statusCode >= 400) throw DairyError(data is Map && data['detail'] is String ? data['detail'] : 'Could not sign in.');
    if (data is Map && data['token'] is String) await DairyStore.i.setToken(data['token']);
  }

  Future<void> _go() async {
    setState(() { _busy = true; _error = ''; });
    try {
      if (!_sent) {
        if (_digits.length != 10) throw DairyError('Enter your 10-digit WhatsApp number.');
        await _post('/student/standalone/request-otp', {'phone': _digits, 'name': ''});
        setState(() => _sent = true);
      } else {
        if (_otp.text.trim().isEmpty) throw DairyError('Enter the code we sent on WhatsApp.');
        if (_needName && _name.text.trim().length < 2) throw DairyError('Enter your name to finish.');
        await _post('/student/standalone/verify-otp', {'phone': _digits, 'otp': _otp.text.trim(), 'name': _name.text.trim()});
        widget.onDone();
      }
    } on _NeedName {
      setState(() { _needName = true; _error = 'Welcome! You are new here. Enter your name and tap Sign in.'; });
    } on DairyError catch (e) {
      setState(() => _error = e.message);
    } catch (_) {
      setState(() => _error = 'Could not sign in. Check the internet and try again.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        body: SafeArea(
          child: ListView(padding: const EdgeInsets.fromLTRB(24, 48, 24, 24), children: [
            Align(alignment: Alignment.centerLeft, child: Container(width: 64, height: 64, decoration: BoxDecoration(color: kTeal, borderRadius: BorderRadius.circular(18)),
                child: const Icon(Icons.water_drop_rounded, color: Colors.white, size: 36))),
            const SizedBox(height: 20),
            const Text('Altrobyte Dairy', style: TextStyle(fontSize: 28, fontWeight: FontWeight.w800, color: kInk)),
            const SizedBox(height: 4),
            const Text('Milk collection, bills and reports. Simple and fast.', style: TextStyle(color: kSoft, fontSize: 15)),
            const SizedBox(height: 32),
            TextField(controller: _phone, enabled: !_sent, keyboardType: TextInputType.phone,
                style: const TextStyle(fontSize: 18),
                decoration: const InputDecoration(labelText: 'WhatsApp number', prefixText: '+91 ')),
            if (_sent) ...[
              const SizedBox(height: 14),
              TextField(controller: _otp, autofocus: true, keyboardType: TextInputType.number, style: const TextStyle(fontSize: 18),
                  decoration: const InputDecoration(labelText: 'Code from WhatsApp'), onSubmitted: (_) => _go()),
              if (_needName) ...[
                const SizedBox(height: 14),
                TextField(controller: _name, autofocus: true, textCapitalization: TextCapitalization.words,
                    style: const TextStyle(fontSize: 18),
                    decoration: const InputDecoration(labelText: 'Your name'), onSubmitted: (_) => _go()),
              ],
              Align(alignment: Alignment.centerLeft,
                  child: TextButton(onPressed: _busy ? null : () => setState(() { _sent = false; _needName = false; _error = ''; _otp.clear(); }), child: const Text('Change number'))),
            ],
            if (_error.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 10), child: Text(_error, style: const TextStyle(color: kRed))),
            const SizedBox(height: 20),
            FilledButton(onPressed: _busy ? null : _go,
                child: _busy ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                    : Text(_sent ? 'Sign in' : 'Send code on WhatsApp')),
            const SizedBox(height: 28),
            const Text('by Altrobyte Automation', textAlign: TextAlign.center, style: TextStyle(color: kSoft, fontSize: 13)),
          ]),
        ),
      );
}

class _NeedName implements Exception {}

class HomeScreen extends StatefulWidget {
  final VoidCallback onSignOut;
  const HomeScreen({super.key, required this.onSignOut});
  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  Map<String, dynamic>? _today;
  Timer? _t;

  @override
  void initState() {
    super.initState();
    _load();
    _t = Timer.periodic(const Duration(seconds: 45), (_) async { await DairyStore.i.sync(); if (mounted) setState(() {}); });
  }

  @override
  void dispose() {
    _t?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    final s = DairyStore.i;
    await s.sync();
    try {
      final d = dayKey(DateTime.now());
      final r = await s.api('GET', '/report?start=$d&end=$d');
      _today = Map<String, dynamic>.from(r as Map);
      await s.keepToday({..._today!, 'day': d});
    } catch (_) {
      // No internet: the last totals fetched today, so sent entries still count.
      final last = await s.lastToday();
      _today = last != null && last['day'] == dayKey(DateTime.now()) ? last : {'liters': 0, 'amount': 0, 'rows': []};
    }
    // Entries on this phone not sent yet are part of today too (no internet must not show 0).
    final d = dayKey(DateTime.now());
    for (final e in s.entries) {
      final x = e['data'] as Map;
      if (e['type'] != 'col' || e['synced'] == true || !s.mine(e) || x['day'] != d || x['deleted'] == true) continue;
      _today!['liters'] = numOf(_today!['liters']) + numOf(x['liters']);
      _today!['amount'] = numOf(_today!['amount']) + numOf(x['amount']);
    }
    if (mounted) setState(() {});
  }

  Future<void> _open(Widget w) async {
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => w));
    _load();
  }

  @override
  Widget build(BuildContext context) {
    final s = DairyStore.i;
    final liters = numOf(_today?['liters']), amount = numOf(_today?['amount']);
    final farmers = ((_today?['rows'] as List?) ?? []).fold<int>(0, (a, r) => a + ((r as Map)['farmers'] as num? ?? 0).toInt());
    final tiles = <(IconData, String, String, Widget)>[
      (Icons.groups_rounded, 'Farmers', 'किसान', const FarmersScreen()),
      (Icons.grid_on_rounded, 'Rate chart', 'दर', const RateScreen()),
      (Icons.inventory_2_rounded, 'Feed & advance', 'पशु आहार / एडवांस', const LedgerScreen()),
      (Icons.receipt_long_rounded, 'Bills', 'बिल', const BillsScreen()),
      (Icons.insights_rounded, 'Reports', 'रिपोर्ट', const ReportScreen()),
      (Icons.tune_rounded, 'Settings', 'सेटिंग', SettingsScreen(onSignOut: widget.onSignOut)),
    ];
    return Scaffold(
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: () async { try { await s.refresh(); } catch (_) {} await _load(); },
          child: ListView(padding: const EdgeInsets.fromLTRB(18, 14, 18, 24), children: [
            Row(children: [
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('${s.centre['name'] ?? 'Dairy'}', style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w800, color: kInk)),
                if ('${s.centre['address'] ?? ''}'.isNotEmpty) Text('${s.centre['address']}', style: const TextStyle(color: kSoft)),
              ])),
              _SyncChip(onTap: () async { await s.sync(); setState(() {}); }),
            ]),
            if (s.centre['is_demo'] == true)
              Container(margin: const EdgeInsets.only(top: 10), padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  decoration: BoxDecoration(color: const Color(0xFFFFF4D6), borderRadius: BorderRadius.circular(10)),
                  child: Row(children: [
                    Expanded(child: Text(
                        s.limit == null
                            ? 'Altrobyte demo dairy with sample farmers. Try anything.'
                            : s.limitReached
                                ? 'Free demo over: ${s.limit!['max']} entries used. Subscribe to keep adding.'
                                : 'Altrobyte free demo: ${s.limit!['used']} of ${s.limit!['max']} entries used.',
                        style: const TextStyle(color: Color(0xFF7A5A00)))),
                    if (s.limit != null)
                      TextButton(
                          onPressed: () => openWhatsApp(context, '7222977927', 'Hi Altrobyte, I want to subscribe to the Altrobyte Dairy app.'),
                          child: const Text('Subscribe')),
                  ])),
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(borderRadius: BorderRadius.circular(22),
                  gradient: const LinearGradient(colors: [kInk, kTeal], begin: Alignment.topLeft, end: Alignment.bottomRight)),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Text('TODAY', style: TextStyle(color: Colors.white70, letterSpacing: 1.4, fontSize: 12, fontWeight: FontWeight.w700)),
                const SizedBox(height: 8),
                Row(children: [
                  _Stat('${liters.toStringAsFixed(1)} L', 'milk'),
                  _Stat(money(amount), 'to pay'),
                  _Stat('$farmers', 'farmer visits'),
                ]),
              ]),
            ),
            const SizedBox(height: 16),
            SizedBox(height: 64, child: FilledButton.icon(
              onPressed: () => _open(const CollectionScreen()),
              icon: const Icon(Icons.add_circle_rounded, size: 28),
              label: const Text('New collection  ·  दूध संकलन', style: TextStyle(fontSize: 18)),
            )),
            const SizedBox(height: 16),
            GridView.count(
              crossAxisCount: 2, shrinkWrap: true, physics: const NeverScrollableScrollPhysics(),
              mainAxisSpacing: 12, crossAxisSpacing: 12, childAspectRatio: 1.45,
              children: [
                for (final t in tiles)
                  InkWell(
                    borderRadius: BorderRadius.circular(18),
                    onTap: () => _open(t.$4),
                    child: Card(child: Padding(padding: const EdgeInsets.all(14), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Icon(t.$1, color: kTeal, size: 30),
                      const Spacer(),
                      Text(t.$2, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16, color: kInk)),
                      Text(t.$3, style: const TextStyle(color: kSoft, fontSize: 12.5)),
                    ]))),
                  ),
              ],
            ),
          ]),
        ),
      ),
    );
  }
}

class _Stat extends StatelessWidget {
  final String v, l;
  const _Stat(this.v, this.l);
  @override
  Widget build(BuildContext context) => Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        FittedBox(fit: BoxFit.scaleDown, child: Text(v, style: const TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.w800))),
        Text(l, style: const TextStyle(color: Colors.white70, fontSize: 12.5)),
      ]));
}

class _SyncChip extends StatelessWidget {
  final VoidCallback onTap;
  const _SyncChip({required this.onTap});
  @override
  Widget build(BuildContext context) {
    final s = DairyStore.i;
    final n = s.pending;
    final ok = n == 0 && s.online;
    return ActionChip(
      onPressed: onTap,
      avatar: Icon(ok ? Icons.cloud_done_rounded : Icons.cloud_upload_rounded, size: 18, color: ok ? kGreen : const Color(0xFFB7791F)),
      label: Text(ok ? 'Synced' : (n > 0 ? '$n waiting' : 'Offline')),
      backgroundColor: Colors.white,
    );
  }
}
