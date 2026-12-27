// Milk Monitoring Solutions by Altrobyte Automation (26 Dec 2026): the dairy collection app.
// Entry point of the `dairy` flavor:  flutter run --flavor dairy -t lib/dairy/dairy_main.dart
//
// Sign-in is the same WhatsApp code as every Altrobyte app; the number must be linked to a dairy by Altrobyte (the
// founder and team land in the Demo Dairy). Everything else is in dairy_screens.dart; data in dairy_store.dart.
// 27 Dec 2026: premium look (deep navy, teal, a gold touch), Hindi by default with an English switch, ads module.

import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;

import '../constants/api_constants.dart';
import 'dairy_screens.dart';
import 'dairy_store.dart';

const kInk = Color(0xFF102A43);
const kTeal = Color(0xFF0B7A75);
const kCream = Color(0xFFF5F3EC);
const kGold = Color(0xFFB7862B);
const kGreen = Color(0xFF1E8E55);
const kRed = Color(0xFFC94040);
const kSoft = Color(0xFF66788A);
const kLine = Color(0xFFE3E6EA);

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
  SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(statusBarColor: Colors.transparent, statusBarIconBrightness: Brightness.dark));
  await DairyStore.i.load();
  runApp(const DairyApp());
}

ThemeData dairyTheme() {
  final base = ThemeData(useMaterial3: true, colorScheme: ColorScheme.fromSeed(seedColor: kTeal, primary: kTeal, secondary: kInk, surface: Colors.white));
  return base.copyWith(
    scaffoldBackgroundColor: kCream,
    appBarTheme: const AppBarTheme(backgroundColor: kCream, foregroundColor: kInk, elevation: 0, scrolledUnderElevation: 0, centerTitle: false,
        titleTextStyle: TextStyle(color: kInk, fontSize: 21, fontWeight: FontWeight.w800)),
    inputDecorationTheme: InputDecorationTheme(
      filled: true, fillColor: Colors.white,
      labelStyle: const TextStyle(color: kSoft),
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: const BorderSide(color: kLine)),
      enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: const BorderSide(color: kLine)),
      focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: const BorderSide(color: kTeal, width: 2)),
    ),
    filledButtonTheme: FilledButtonThemeData(style: FilledButton.styleFrom(
        backgroundColor: kTeal, minimumSize: const Size.fromHeight(56),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        textStyle: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800))),
    outlinedButtonTheme: OutlinedButtonThemeData(style: OutlinedButton.styleFrom(
        foregroundColor: kInk, side: const BorderSide(color: kLine), backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)))),
    cardTheme: CardThemeData(color: Colors.white, elevation: 1.5, shadowColor: kInk.withValues(alpha: .18), surfaceTintColor: Colors.transparent,
        margin: EdgeInsets.zero, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20))),
    chipTheme: base.chipTheme.copyWith(backgroundColor: Colors.white, side: const BorderSide(color: kLine),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
    snackBarTheme: SnackBarThemeData(shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
    dialogTheme: DialogThemeData(shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)), backgroundColor: Colors.white),
    bottomSheetTheme: const BottomSheetThemeData(backgroundColor: Colors.white, showDragHandle: true,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(26)))),
  );
}

class DairyApp extends StatelessWidget {
  const DairyApp({super.key});
  @override
  Widget build(BuildContext context) => ValueListenableBuilder<String>(
        valueListenable: DairyStore.i.lang,
        builder: (_, __, ___) => MaterialApp(
          title: 'Altrobyte Dairy',
          debugShowCheckedModeBanner: false,
          theme: dairyTheme(),
          home: const _Gate(),
        ),
      );
}

/// हिंदी / English switch, used on sign-in and in Settings.
class LangSwitch extends StatelessWidget {
  const LangSwitch({super.key});
  @override
  Widget build(BuildContext context) {
    final s = DairyStore.i;
    return SegmentedButton<String>(
      segments: const [ButtonSegment(value: 'hi', label: Text('हिंदी')), ButtonSegment(value: 'en', label: Text('English'))],
      selected: {s.lang.value},
      showSelectedIcon: false,
      onSelectionChanged: (v) => s.setLang(v.first),
      style: ButtonStyle(visualDensity: VisualDensity.compact, backgroundColor: WidgetStateProperty.resolveWith(
          (st) => st.contains(WidgetState.selected) ? kTeal.withValues(alpha: .14) : Colors.white)),
    );
  }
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
    if (_loading) {
      return const Scaffold(body: Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
        _Logo(size: 72), SizedBox(height: 22), SizedBox(width: 26, height: 26, child: CircularProgressIndicator(strokeWidth: 3)),
      ])));
    }
    if (s.token.isEmpty) return SignIn(onDone: _start);
    if (s.me.isEmpty) {
      return Scaffold(
        body: SafeArea(child: Padding(padding: const EdgeInsets.all(24), child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
          const Icon(Icons.info_outline, size: 48, color: kInk),
          const SizedBox(height: 12),
          Text(_error.isEmpty ? tr('Could not open your dairy.', 'डेयरी नहीं खुल पाई।') : _error, textAlign: TextAlign.center, style: const TextStyle(fontSize: 16)),
          const SizedBox(height: 20),
          FilledButton(onPressed: _start, child: Text(tr('Try again', 'फिर से कोशिश करें'))),
          TextButton(onPressed: () async { await s.setToken(''); _start(); }, child: Text(tr('Use another number', 'दूसरा नंबर डालें'))),
        ]))),
      );
    }
    return HomeScreen(onSignOut: () async { await s.setToken(''); _start(); });
  }
}

class _Logo extends StatelessWidget {
  final double size;
  const _Logo({this.size = 64});
  @override
  Widget build(BuildContext context) => Container(
        width: size, height: size,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(size * .3),
          gradient: const LinearGradient(colors: [kInk, kTeal], begin: Alignment.topLeft, end: Alignment.bottomRight),
          boxShadow: [BoxShadow(color: kTeal.withValues(alpha: .35), blurRadius: 18, offset: const Offset(0, 8))],
        ),
        child: Icon(Icons.water_drop_rounded, color: Colors.white, size: size * .55),
      );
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
    if (r.statusCode >= 400) throw DairyError(data is Map && data['detail'] is String ? data['detail'] : tr('Could not sign in.', 'साइन इन नहीं हो पाया।'));
    if (data is Map && data['token'] is String) await DairyStore.i.setToken(data['token']);
  }

  Future<void> _go() async {
    setState(() { _busy = true; _error = ''; });
    try {
      if (!_sent) {
        if (_digits.length != 10) throw DairyError(tr('Enter your 10-digit WhatsApp number.', 'अपना 10 अंक का WhatsApp नंबर डालें।'));
        await _post('/student/standalone/request-otp', {'phone': _digits, 'name': ''});
        setState(() => _sent = true);
      } else {
        if (_otp.text.trim().isEmpty) throw DairyError(tr('Enter the code we sent on WhatsApp.', 'WhatsApp पर आया कोड डालें।'));
        if (_needName && _name.text.trim().length < 2) throw DairyError(tr('Enter your name to finish.', 'अपना नाम डालें।'));
        await _post('/student/standalone/verify-otp', {'phone': _digits, 'otp': _otp.text.trim(), 'name': _name.text.trim()});
        widget.onDone();
      }
    } on _NeedName {
      setState(() { _needName = true; _error = tr('Welcome! You are new here. Enter your name and tap Sign in.', 'स्वागत है! आप नए हैं। अपना नाम डालकर साइन इन दबाएं।'); });
    } on DairyError catch (e) {
      setState(() => _error = e.message);
    } catch (_) {
      setState(() => _error = tr('Could not sign in. Check the internet and try again.', 'साइन इन नहीं हो पाया। इंटरनेट देखकर फिर कोशिश करें।'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        body: SafeArea(
          child: ListView(padding: const EdgeInsets.fromLTRB(24, 20, 24, 24), children: [
            const Align(alignment: Alignment.centerRight, child: LangSwitch()),
            const SizedBox(height: 28),
            const Align(alignment: Alignment.centerLeft, child: _Logo()),
            const SizedBox(height: 22),
            const Text('Altrobyte Dairy', style: TextStyle(fontSize: 30, fontWeight: FontWeight.w900, color: kInk, letterSpacing: -.5)),
            const SizedBox(height: 6),
            Text(tr('Milk collection, bills and reports. Simple and fast.', 'दूध संकलन, बिल और रिपोर्ट। आसान और तेज़।'),
                style: const TextStyle(color: kSoft, fontSize: 16)),
            const SizedBox(height: 34),
            TextField(controller: _phone, enabled: !_sent, keyboardType: TextInputType.phone,
                style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w600),
                decoration: InputDecoration(labelText: tr('WhatsApp number', 'WhatsApp नंबर'), prefixText: '+91 ')),
            if (_sent) ...[
              const SizedBox(height: 14),
              TextField(controller: _otp, autofocus: true, keyboardType: TextInputType.number, style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w600, letterSpacing: 4),
                  decoration: InputDecoration(labelText: tr('Code from WhatsApp', 'WhatsApp पर आया कोड')), onSubmitted: (_) => _go()),
              if (_needName) ...[
                const SizedBox(height: 14),
                TextField(controller: _name, autofocus: true, textCapitalization: TextCapitalization.words,
                    style: const TextStyle(fontSize: 19),
                    decoration: InputDecoration(labelText: tr('Your name', 'आपका नाम')), onSubmitted: (_) => _go()),
              ],
              Align(alignment: Alignment.centerLeft,
                  child: TextButton(onPressed: _busy ? null : () => setState(() { _sent = false; _needName = false; _error = ''; _otp.clear(); }),
                      child: Text(tr('Change number', 'नंबर बदलें')))),
            ],
            if (_error.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 10), child: Text(_error, style: const TextStyle(color: kRed, fontSize: 15))),
            const SizedBox(height: 20),
            FilledButton(onPressed: _busy ? null : _go,
                child: _busy ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                    : Text(_sent ? tr('Sign in', 'साइन इन') : tr('Send code on WhatsApp', 'WhatsApp पर कोड भेजें'))),
            const SizedBox(height: 36),
            Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              const Icon(Icons.verified_rounded, size: 16, color: kGold),
              const SizedBox(width: 6),
              Text(tr('by Altrobyte Automation', 'Altrobyte Automation द्वारा'), style: const TextStyle(color: kSoft, fontSize: 13)),
            ]),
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
    final h = DateTime.now().hour;
    final morning = h < 14;
    final hello = h < 12 ? tr('Good morning', 'सुप्रभात') : h < 17 ? tr('Good afternoon', 'नमस्ते') : tr('Good evening', 'शुभ संध्या');
    final tiles = <(IconData, String, Color, Widget)>[
      (Icons.groups_rounded, tr('Farmers', 'किसान'), const Color(0xFF2F6FDB), const FarmersScreen()),
      (Icons.grid_on_rounded, tr('Rate chart', 'रेट चार्ट'), const Color(0xFF8A4FD1), const RateScreen()),
      (Icons.inventory_2_rounded, tr('Feed & advance', 'आहार / एडवांस'), const Color(0xFFD9822B), const LedgerScreen()),
      (Icons.receipt_long_rounded, tr('Bills', 'बिल'), kGreen, const BillsScreen()),
      (Icons.insights_rounded, tr('Reports', 'रिपोर्ट'), kTeal, const ReportScreen()),
      (Icons.tune_rounded, tr('Settings', 'सेटिंग'), const Color(0xFF5B6B7F), SettingsScreen(onSignOut: widget.onSignOut)),
    ];
    return Scaffold(
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: () async { try { await s.refresh(); } catch (_) {} await _load(); },
          child: ListView(padding: const EdgeInsets.fromLTRB(18, 14, 18, 28), children: [
            Row(children: [
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(hello, style: const TextStyle(color: kGold, fontWeight: FontWeight.w700, fontSize: 14)),
                Text('${s.centre['name'] ?? 'Dairy'}', maxLines: 2, overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 25, fontWeight: FontWeight.w900, color: kInk, letterSpacing: -.3)),
                if ('${s.centre['address'] ?? ''}'.isNotEmpty) Text('${s.centre['address']}', style: const TextStyle(color: kSoft)),
              ])),
              _SyncChip(onTap: () async { await s.sync(); setState(() {}); }),
            ]),
            if (s.centre['is_demo'] == true)
              Container(margin: const EdgeInsets.only(top: 12), padding: const EdgeInsets.fromLTRB(14, 8, 6, 8),
                  decoration: BoxDecoration(color: const Color(0xFFFFF4D6), borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: const Color(0xFFF1DFA6))),
                  child: Row(children: [
                    const Icon(Icons.auto_awesome, size: 18, color: Color(0xFF9A7200)),
                    const SizedBox(width: 8),
                    Expanded(child: Text(
                        s.limit == null
                            ? tr('Altrobyte demo dairy with sample farmers. Try anything.', 'Altrobyte डेमो डेयरी, नमूना किसानों के साथ। सब कुछ आज़माएं।')
                            : s.limitReached
                                ? tr('Free demo over: ${s.limit!['max']} entries used. Subscribe to keep adding.',
                                    'फ्री डेमो खत्म: ${s.limit!['max']} एंट्री हो गईं। आगे के लिए सब्सक्राइब करें।')
                                : tr('Altrobyte free demo: ${s.limit!['used']} of ${s.limit!['max']} entries used.',
                                    'Altrobyte फ्री डेमो: ${s.limit!['max']} में से ${s.limit!['used']} एंट्री हुईं।'),
                        style: const TextStyle(color: Color(0xFF7A5A00)))),
                    if (s.limit != null)
                      TextButton(
                          onPressed: () => openWhatsApp(context, '7222977927', 'Hi Altrobyte, I want to subscribe to the Altrobyte Dairy app.'),
                          child: Text(tr('Subscribe', 'सब्सक्राइब'))),
                  ])),
            const SizedBox(height: 16),
            // Today card
            Container(
              clipBehavior: Clip.antiAlias,
              decoration: BoxDecoration(borderRadius: BorderRadius.circular(26),
                  gradient: const LinearGradient(colors: [kInk, Color(0xFF12506B), kTeal], begin: Alignment.topLeft, end: Alignment.bottomRight),
                  boxShadow: [BoxShadow(color: kInk.withValues(alpha: .28), blurRadius: 22, offset: const Offset(0, 10))]),
              child: Stack(children: [
                Positioned(right: -24, bottom: -30, child: Icon(Icons.water_drop_rounded, size: 170, color: Colors.white.withValues(alpha: .07))),
                Padding(padding: const EdgeInsets.fromLTRB(20, 18, 20, 20), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    Text(tr('TODAY', 'आज'), style: TextStyle(color: Colors.white70, letterSpacing: s.hi ? 0 : 1.6, fontSize: 13, fontWeight: FontWeight.w800)),
                    const Spacer(),
                    Container(padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                        decoration: BoxDecoration(color: kGold.withValues(alpha: .25), borderRadius: BorderRadius.circular(20),
                            border: Border.all(color: const Color(0xFFE7C77D).withValues(alpha: .6))),
                        child: Text(morning ? tr('Morning shift', 'सुबह की पाली') : tr('Evening shift', 'शाम की पाली'),
                            style: const TextStyle(color: Color(0xFFFFE6A8), fontSize: 12, fontWeight: FontWeight.w700))),
                  ]),
                  const SizedBox(height: 10),
                  Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                    Text(liters.toStringAsFixed(1), style: const TextStyle(color: Colors.white, fontSize: 40, fontWeight: FontWeight.w900, height: 1)),
                    const SizedBox(width: 6),
                    Padding(padding: const EdgeInsets.only(bottom: 4), child: Text(tr('litres milk', 'लीटर दूध'),
                        style: const TextStyle(color: Colors.white70, fontSize: 15, fontWeight: FontWeight.w600))),
                  ]),
                  const SizedBox(height: 14),
                  Container(height: 1, color: Colors.white.withValues(alpha: .15)),
                  const SizedBox(height: 12),
                  Row(children: [
                    _Stat(money(amount), tr('to pay farmers', 'किसानों को देना')),
                    _Stat('$farmers', tr('farmer visits', 'किसान आए')),
                  ]),
                ])),
              ]),
            ),
            const SizedBox(height: 16),
            // Main action
            Container(
              decoration: BoxDecoration(borderRadius: BorderRadius.circular(22),
                  boxShadow: [BoxShadow(color: kTeal.withValues(alpha: .35), blurRadius: 16, offset: const Offset(0, 8))]),
              child: Material(
              color: kTeal,
              borderRadius: BorderRadius.circular(22),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: () => _open(const CollectionScreen()),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
                  child: Row(children: [
                    Container(width: 50, height: 50, decoration: BoxDecoration(color: Colors.white.withValues(alpha: .18), borderRadius: BorderRadius.circular(15)),
                        child: const Icon(Icons.add_rounded, color: Colors.white, size: 32)),
                    const SizedBox(width: 14),
                    Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(tr('New collection', 'दूध संकलन'), style: const TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.w900)),
                      Text(tr('Code · litres · FAT · SNF', 'कोड · लीटर · FAT · SNF'), style: const TextStyle(color: Colors.white70, fontSize: 13)),
                    ])),
                    const Icon(Icons.arrow_forward_rounded, color: Colors.white),
                  ]),
                ),
              ),
            )),
            const SizedBox(height: 16),
            GridView.count(
              crossAxisCount: 2, shrinkWrap: true, physics: const NeverScrollableScrollPhysics(),
              mainAxisSpacing: 12, crossAxisSpacing: 12, childAspectRatio: 1.5,
              children: [
                for (final t in tiles)
                  Card(clipBehavior: Clip.antiAlias, child: InkWell(
                    onTap: () => _open(t.$4),
                    child: Padding(padding: const EdgeInsets.all(14), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Container(width: 42, height: 42, decoration: BoxDecoration(color: t.$3.withValues(alpha: .12), borderRadius: BorderRadius.circular(13)),
                          child: Icon(t.$1, color: t.$3, size: 24)),
                      const Spacer(),
                      Text(t.$2, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16, color: kInk)),
                    ])),
                  )),
              ],
            ),
            if (s.on('ads')) ...[
              const SizedBox(height: 12),
              Card(clipBehavior: Clip.antiAlias, child: InkWell(
                onTap: () => _open(const AdsScreen()),
                child: Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(gradient: LinearGradient(colors: [const Color(0xFFFFF8E7), Colors.white.withValues(alpha: 1)])),
                  child: Row(children: [
                    Container(width: 42, height: 42, decoration: BoxDecoration(color: kGold.withValues(alpha: .16), borderRadius: BorderRadius.circular(13)),
                        child: const Icon(Icons.campaign_rounded, color: kGold, size: 24)),
                    const SizedBox(width: 12),
                    Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(tr('Earn from ads', 'विज्ञापन से कमाई'), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16, color: kInk)),
                      Text(tr('${s.liveAds.length} ads running on slips and bills', '${s.liveAds.length} विज्ञापन पर्ची और बिल पर चालू'),
                          style: const TextStyle(color: kSoft, fontSize: 13)),
                    ])),
                    const Icon(Icons.chevron_right_rounded, color: kSoft),
                  ]),
                ),
              )),
            ],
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
        FittedBox(fit: BoxFit.scaleDown, child: Text(v, style: const TextStyle(color: Colors.white, fontSize: 21, fontWeight: FontWeight.w800))),
        Text(l, style: const TextStyle(color: Colors.white70, fontSize: 13)),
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
      label: Text(ok ? tr('Synced', 'सब भेजा') : (n > 0 ? tr('$n waiting', '$n बाकी') : tr('Offline', 'ऑफलाइन'))),
      backgroundColor: Colors.white,
    );
  }
}
