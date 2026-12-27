// Milk Monitoring Solutions (Altrobyte Automation, 26 Dec 2026): the phone's data layer.
//
// Offline-first: farmers, rates and products are kept on the phone; every entry is saved on the phone first with its
// own uid and sent to the server in batches (/dairy/sync) whenever the internet is there. A resend never doubles an
// entry, because the server upserts by uid.

import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../constants/api_constants.dart';

/// The app's words in the language picked in Settings (Hindi by default: most dairy operators read Hindi first).
String tr(String en, String hi) => DairyStore.i.hi ? hi : en;

class DairyError implements Exception {
  final String message;
  DairyError(this.message);
  @override
  String toString() => message;
}

String uidNew() {
  final r = Random.secure();
  return DateTime.now().microsecondsSinceEpoch.toRadixString(36) +
      List.generate(10, (_) => r.nextInt(36).toRadixString(36)).join();
}

String dayKey(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

/// ₹1,23,456.50 (Indian grouping); a negative amount reads -₹3,300.00.
String money(num v) {
  final neg = v < 0;
  final p = v.abs().toStringAsFixed(2).split('.');
  var w = p[0];
  if (w.length > 3) {
    final last3 = w.substring(w.length - 3);
    var rest = w.substring(0, w.length - 3);
    final parts = <String>[];
    while (rest.length > 2) {
      parts.insert(0, rest.substring(rest.length - 2));
      rest = rest.substring(0, rest.length - 2);
    }
    if (rest.isNotEmpty) parts.insert(0, rest);
    w = '${parts.join(',')},$last3';
  }
  return '${neg ? '-' : ''}₹$w.${p[1]}';
}

/// "1 entry", "2 entries" (Hindi words do not change: "2 एंट्री").
String count(int n, String one, String many) => '$n ${n == 1 ? one : many}';

double numOf(dynamic v) => v is num ? v.toDouble() : double.tryParse('$v') ?? 0;

class Farmer {
  final int id, code;
  final String name, phone, animal;
  final bool active;
  Farmer(this.id, this.code, this.name, this.phone, this.animal, this.active);
  factory Farmer.from(Map m) => Farmer(m['id'] as int, m['code'] as int, '${m['name']}', '${m['phone'] ?? ''}',
      '${m['animal'] ?? 'cow'}', m['active'] != false);
}

class Rate {
  final double base, fatBase, snfBase, fatStep, snfStep, minRate;
  Rate(this.base, this.fatBase, this.snfBase, this.fatStep, this.snfStep, this.minRate);
  factory Rate.from(Map m) => Rate(numOf(m['base_rate']), numOf(m['fat_base']), numOf(m['snf_base']),
      numOf(m['fat_step']), numOf(m['snf_step']), numOf(m['min_rate']));

  /// Same formula as the server: base rate at base FAT/SNF, plus a step for every 0.1 above (minus below).
  double of(double fat, double snf) {
    final v = base + ((fat - fatBase) * 10).round() * fatStep + ((snf - snfBase) * 10).round() * snfStep;
    return double.parse(max(v, minRate).toStringAsFixed(2));
  }

  Map<String, dynamic> toJson() => {
        'base_rate': base, 'fat_base': fatBase, 'snf_base': snfBase, 'fat_step': fatStep, 'snf_step': snfStep,
        'min_rate': minRate,
      };
}

class DairyStore {
  DairyStore._();
  static final DairyStore i = DairyStore._();

  String token = '';
  Map<String, dynamic> me = {};
  List<Farmer> farmers = [];
  Map<String, Rate> rates = {};
  List<Map<String, dynamic>> products = [];

  /// 'hi' or 'en'; the whole app rebuilds when it changes.
  final lang = ValueNotifier<String>('hi');
  bool get hi => lang.value == 'hi';
  Future<void> setLang(String l) async {
    lang.value = l;
    (await _p).setString('dairy_lang', l);
  }

  /// The dairy's own ads (feature 'ads'): one goes under each slip or bill sent, in turn. How often each went out is
  /// counted here and sent with the next sync, so the dairy can tell the shop "your ad reached farmers 1,200 times".
  List<Map<String, dynamic>> ads = [];
  Map<String, int> adViews = {};
  int _adTurn = Random().nextInt(1000);
  List<Map<String, dynamic>> get liveAds => on('ads') ? ads.where((a) => a['active'] != false).toList() : [];

  /// The next ad to print (and counts it), or null when ads are off or none is active.
  Map<String, dynamic>? takeAd() {
    final l = liveAds;
    if (l.isEmpty) return null;
    final a = l[_adTurn++ % l.length];
    adViews['${a['id']}'] = (adViews['${a['id']}'] ?? 0) + 1;
    _p.then((p) => p.setString('dairy_ad_views', jsonEncode(adViews)));
    return a;
  }

  /// An ad as the last lines of a WhatsApp slip or bill.
  String adText(Map a) => '\n\n— ${tr('Advertisement', 'विज्ञापन')} —\n${a['title']}'
      '${'${a['body'] ?? ''}'.isNotEmpty ? '\n${a['body']}' : ''}${'${a['phone'] ?? ''}'.isNotEmpty ? '\n📞 ${a['phone']}' : ''}';

  /// Entries made on this phone (last 15 days), each with 'synced'.
  List<Map<String, dynamic>> entries = [];
  bool online = true;

  Map<String, bool> get features => {
        for (final e in ((me['features'] as Map?) ?? {}).entries) '${e.key}': e.value == true,
      };
  bool on(String f) => features[f] == true;
  Map get centre => (me['centre'] as Map?) ?? {};
  bool get admin => me['admin'] == true;
  int get pending => entries.where((e) => e['synced'] != true && mine(e)).length;

  /// Entries made on this phone for the dairy now signed in (a phone can be used by two dairies, one after another).
  bool mine(Map e) => e['cid'] == null || e['cid'] == centre['id'];

  /// A free demo dairy may add only a few entries (server says how many in /me 'limit'); null means no limit.
  Map? get limit => me['limit'] as Map?;
  String limitMessage = '';
  String get limitText => tr('Free demo: ${limit?['max'] ?? 10} entries used. To keep adding, subscribe on WhatsApp +91 72229 77927.',
      'फ्री डेमो: ${limit?['max'] ?? 10} एंट्री पूरी हो गईं। आगे एंट्री के लिए WhatsApp +91 72229 77927 पर सब्सक्राइब करें।');
  bool get limitReached {
    final l = limit;
    return l != null && ((l['used'] as num?) ?? 0) >= ((l['max'] as num?) ?? 0);
  }

  /// Called before a new entry is saved: stop at the limit, else count it.
  Future<void> _useEntry() async {
    final l = limit;
    if (l == null) return;
    if (limitReached) throw DairyError(limitText);
    l['used'] = ((l['used'] as num?) ?? 0) + 1;
    (await _p).setString('dairy_me', jsonEncode(me));
  }

  Farmer? byCode(int code) {
    for (final f in farmers) {
      if (f.code == code) return f;
    }
    return null;
  }

  Farmer? byId(int id) {
    for (final f in farmers) {
      if (f.id == id) return f;
    }
    return null;
  }

  Future<SharedPreferences> get _p => SharedPreferences.getInstance();

  Future<void> load() async {
    final p = await _p;
    token = p.getString('dairy_token') ?? '';
    lang.value = p.getString('dairy_lang') ?? 'hi';
    try {
      final b = p.getString('dairy_boot');
      if (b != null) _applyBoot(jsonDecode(b) as Map);
      final m = p.getString('dairy_me');
      if (m != null) me = Map<String, dynamic>.from(jsonDecode(m) as Map);
      final e = p.getString('dairy_entries');
      if (e != null) entries = (jsonDecode(e) as List).map((x) => Map<String, dynamic>.from(x as Map)).toList();
      final v = p.getString('dairy_ad_views');
      if (v != null) adViews = {for (final x in (jsonDecode(v) as Map).entries) '${x.key}': (x.value as num).toInt()};
    } catch (_) {}
  }

  /// Today's totals from the server, kept so the home screen is right without internet.
  Future<void> keepToday(Map r) async => (await _p).setString('dairy_today', jsonEncode(r));
  Future<Map<String, dynamic>?> lastToday() async {
    try {
      final v = (await _p).getString('dairy_today');
      return v == null ? null : Map<String, dynamic>.from(jsonDecode(v) as Map);
    } catch (_) {
      return null;
    }
  }

  Future<void> setToken(String t) async {
    token = t;
    final p = await _p;
    if (t.isEmpty) {
      for (final k in ['dairy_token', 'dairy_boot', 'dairy_me', 'dairy_today', 'dairy_ad_views']) {
        await p.remove(k);
      }
      me = {};
      ads = [];
      adViews = {};
      farmers = [];
      // Sent entries belong to the dairy that signed out; only unsent ones stay (they go when it signs in again).
      entries.removeWhere((e) => e['synced'] == true);
      await p.setString('dairy_entries', jsonEncode(entries));
    } else {
      await p.setString('dairy_token', t);
    }
  }

  void _applyBoot(Map b) {
    farmers = ((b['customers'] as List?) ?? []).map((m) => Farmer.from(m as Map)).toList();
    rates = {for (final e in ((b['rates'] as Map?) ?? {}).entries) '${e.key}': Rate.from(e.value as Map)};
    products = ((b['products'] as List?) ?? []).map((m) => Map<String, dynamic>.from(m as Map)).toList();
    ads = ((b['ads'] as List?) ?? []).map((m) => Map<String, dynamic>.from(m as Map)).toList();
  }

  Future<void> _saveEntries() async {
    final cut = dayKey(DateTime.now().subtract(const Duration(days: 15)));
    entries.removeWhere((e) => e['synced'] == true && '${e['data']['day']}'.compareTo(cut) < 0);
    (await _p).setString('dairy_entries', jsonEncode(entries));
  }

  // ── server ──────────────────────────────────────────────────────────────────
  Future<dynamic> api(String method, String path, [Object? body]) async {
    final uri = Uri.parse('${ApiConstants.baseUrl}/dairy$path');
    final h = {'Authorization': 'Bearer $token', 'Content-Type': 'application/json'};
    http.Response r;
    try {
      final b = body == null ? null : jsonEncode(body);
      r = await (method == 'GET'
              ? http.get(uri, headers: h)
              : method == 'POST'
                  ? http.post(uri, headers: h, body: b)
                  : method == 'PUT'
                      ? http.put(uri, headers: h, body: b)
                      : method == 'PATCH'
                          ? http.patch(uri, headers: h, body: b)
                          : http.delete(uri, headers: h))
          .timeout(const Duration(seconds: 20));
      online = true;
    } on TimeoutException {
      online = false;
      throw DairyError(_noNet);
    } catch (_) {
      online = false;
      throw DairyError(_noNet);
    }
    dynamic data;
    try {
      data = jsonDecode(utf8.decode(r.bodyBytes));
    } catch (_) {}
    if (r.statusCode >= 400) {
      final d = data is Map ? data['detail'] : null;
      if (r.statusCode == 401) await setToken('');
      throw DairyError(d is String ? d : tr('Something went wrong. Please try again.', 'कुछ गड़बड़ हुई। फिर से कोशिश करें।'));
    }
    return data;
  }

  String get _noNet => tr('No internet. Your entries are saved on the phone and will be sent later.',
      'इंटरनेट नहीं है। एंट्री फ़ोन में सेव है, इंटरनेट आते ही चली जाएगी।');

  /// One piece of an entry in the natural voice (wav), or null when the cloud cannot answer in time.
  Future<List<int>?> speech(String text) async {
    try {
      final r = await http.post(Uri.parse('${ApiConstants.baseUrl}/dairy/speech'),
          headers: {'Authorization': 'Bearer $token', 'Content-Type': 'application/json'},
          body: jsonEncode({'text': text})).timeout(const Duration(seconds: 6));
      return r.statusCode == 200 ? r.bodyBytes : null;
    } catch (_) {
      return null;
    }
  }

  Future<void> refresh() async {
    final m = await api('GET', '/me');
    me = Map<String, dynamic>.from(m as Map);
    final l = limit;
    if (l != null) {
      // Entries still on this phone are not counted by the server yet.
      l['used'] = ((l['used'] as num?) ?? 0) +
          entries.where((e) => e['synced'] != true && mine(e) && e['data']['deleted'] != true).length;
    }
    final b = await api('GET', '/bootstrap');
    _applyBoot(b as Map);
    final p = await _p;
    await p.setString('dairy_me', jsonEncode(me));
    await p.setString('dairy_boot', jsonEncode(b));
  }

  bool _syncing = false;
  Future<int>? _running;

  /// Send what is waiting. Returns how many are still waiting.
  Future<int> sync() {
    if (_running != null) return _running!;
    final f = _sync();
    _running = f;
    f.whenComplete(() => _running = null);
    return f;
  }

  Future<int> _sync() async {
    if (_syncing || token.isEmpty) return pending;
    final wait = entries.where((e) => e['synced'] != true && mine(e)).take(400).toList();
    final views = Map<String, int>.from(adViews);
    if (wait.isEmpty && views.isEmpty) return 0;
    _syncing = true;
    try {
      final r = await api('POST', '/sync', {
        'collections': [for (final e in wait) if (e['type'] == 'col') e['data']],
        'ledger': [for (final e in wait) if (e['type'] == 'led') e['data']],
        if (views.isNotEmpty) 'ad_views': views,
      });
      // Counted by the server now; slips sent meanwhile stay for the next sync.
      for (final k in views.keys) {
        final left = (adViews[k] ?? 0) - views[k]!;
        if (left > 0) { adViews[k] = left; } else { adViews.remove(k); }
      }
      (await _p).setString('dairy_ad_views', jsonEncode(adViews));
      final done = {...((r['done'] as List?) ?? []), ...((r['skipped'] as List?) ?? [])};
      for (final e in entries) {
        if (done.contains(e['data']['uid'])) e['synced'] = true;
      }
      // Over the free demo limit: the server did not keep these, so they leave this phone too.
      final limited = {...((r['limited'] as List?) ?? [])};
      if (limited.isNotEmpty) {
        entries.removeWhere((e) => limited.contains(e['data']['uid']));
        limitMessage = '${r['limit_message'] ?? ''}';
        final l = limit;
        if (l != null) l['used'] = l['max'];
      }
      await _saveEntries();
    } catch (_) {
    } finally {
      _syncing = false;
    }
    return pending;
  }

  Future<Map<String, dynamic>> addCollection({
    required Farmer farmer, required String day, required String shift, required String animal,
    required double liters, required double fat, required double snf,
  }) async {
    final r = rates[animal];
    if (r == null) throw DairyError(tr('Set the $animal rate first (Rate chart).', 'पहले रेट चार्ट में रेट डालें।'));
    await _useEntry();
    final rate = r.of(fat, snf);
    final data = {
      'uid': uidNew(), 'customer_id': farmer.id, 'day': day, 'shift': shift, 'animal': animal,
      'liters': liters, 'fat': fat, 'snf': snf, 'rate': rate,
      'amount': double.parse((rate * liters).toStringAsFixed(2)),
    };
    entries.add({'type': 'col', 'data': data, 'synced': false, 'cid': centre['id']});
    await _saveEntries();
    unawaited(sync());
    return data;
  }

  Future<void> removeCollection(Map<String, dynamic> data) async {
    final d = Map<String, dynamic>.from(data)..['deleted'] = true;
    entries.removeWhere((e) => e['data']['uid'] == data['uid']);
    entries.add({'type': 'col', 'data': d, 'synced': false, 'cid': centre['id']});
    await _saveEntries();
    unawaited(sync());
  }

  Future<Map<String, dynamic>> addLedger({
    required Farmer farmer, required String day, required String kind, String note = '',
    double qty = 1, double rate = 0, required double amount,
  }) async {
    await _useEntry();
    final data = {
      'uid': uidNew(), 'customer_id': farmer.id, 'day': day, 'kind': kind, 'note': note, 'qty': qty,
      'rate': rate, 'amount': amount,
    };
    entries.add({'type': 'led', 'data': data, 'synced': false, 'cid': centre['id']});
    await _saveEntries();
    unawaited(sync());
    return data;
  }

  /// Collections of a day and shift: the server's, plus this phone's not yet sent.
  Future<List<Map<String, dynamic>>> collections(String day, String shift) async {
    final byUid = <String, Map<String, dynamic>>{};
    try {
      await sync();
      final r = await api('GET', '/collections?day=$day&shift=$shift');
      for (final x in (r['items'] as List)) {
        final m = Map<String, dynamic>.from(x as Map);
        byUid['${m['uid']}'] = m;
      }
    } catch (_) {}
    for (final e in entries) {
      if (e['type'] != 'col' || !mine(e)) continue;
      final d = Map<String, dynamic>.from(e['data'] as Map);
      if (d['day'] != day || d['shift'] != shift) continue;
      if (d['deleted'] == true) {
        byUid.remove('${d['uid']}');
      } else {
        byUid['${d['uid']}'] = d..['pending'] = e['synced'] != true;
      }
    }
    final list = byUid.values.toList()..sort((a, b) => '${b['uid']}'.compareTo('${a['uid']}'));
    return list;
  }

  Future<void> addFarmer(String name, String phone, String animal, int? code) async {
    final r = await api('POST', '/customers', {'name': name, 'phone': phone, 'animal': animal, if (code != null) 'code': code});
    if (r is Map && r['id'] is int) farmers = [...farmers, Farmer.from(r)]..sort((a, b) => a.code.compareTo(b.code));
    unawaited(refresh().catchError((_) {}));
  }

  Future<void> editFarmer(int id, Map<String, dynamic> patch) async {
    await api('PATCH', '/customers/$id', patch);
    await refresh();
  }

  Future<void> saveAd(Map<String, dynamic> a, {int? id}) async {
    await api(id == null ? 'POST' : 'PATCH', id == null ? '/ads' : '/ads/$id', a);
    await refresh();
  }

  Future<void> deleteAd(int id) async {
    await api('DELETE', '/ads/$id');
    await refresh();
  }

  Future<void> saveRate(String animal, Rate r) async {
    await api('PUT', '/rates/$animal', r.toJson());
    await refresh();
  }
}
