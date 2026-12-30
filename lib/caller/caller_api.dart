// The caller app's line to the CRM. Every failure comes back as a CallerError whose message can be shown to a caller as
// it is: no status codes, no stack traces. Whether it is worth trying again is on the error, for the outbox.

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:http_parser/http_parser.dart';

import '../constants/api_constants.dart';

class CallerError implements Exception {
  final String message;
  final int? status;
  const CallerError(this.message, {this.status});

  /// No answer at all, or one that says try later: send again. Anything else the server refused for a reason.
  bool get retryable => status == null || status == 408 || status == 429 || status! >= 500;
  bool get signedOut => status == 401;

  @override
  String toString() => message;
}

class CallerApi {
  CallerApi({http.Client? client, this.token, List<String>? hosts})
      : _client = client ?? http.Client(),
        _hosts = hosts ?? [ApiConstants.baseUrl, ApiConstants.fallbackBaseUrl].where((h) => h.isNotEmpty).toSet().toList();

  final http.Client _client;
  final List<String> _hosts;
  String? token;
  String? _live;

  String get baseUrl => _live ?? _hosts.first;

  static const _timeout = Duration(seconds: 20);

  Map<String, String> get _headers => {
        'Content-Type': 'application/json',
        if (token != null && token!.isNotEmpty) 'Authorization': 'Bearer $token',
      };

  /// One request, tried on the other host when this one cannot be reached at all, and once more on a timeout.
  Future<dynamic> _send(String method, String path, [Object? body, Duration timeout = _timeout]) async {
    final order = [if (_live != null) _live!, ..._hosts.where((h) => h != _live)];
    CallerError? last;
    for (final host in order) {
      for (var attempt = 0; attempt < 2; attempt++) {
        try {
          final uri = Uri.parse('$host$path');
          final req = http.Request(method, uri)..headers.addAll(_headers);
          if (body != null) req.body = jsonEncode(body);
          final res = await http.Response.fromStream(await _client.send(req).timeout(timeout));
          _live = host;
          return _read(res);
        } on CallerError {
          rethrow;
        } on TimeoutException {
          last = const CallerError('The network is slow right now. We will keep trying.');
          continue;
        } on SocketException {
          last = const CallerError('No internet right now. Your work is saved on the phone and will sync.');
          break;
        } on http.ClientException {
          last = const CallerError('No internet right now. Your work is saved on the phone and will sync.');
          break;
        } on HandshakeException {
          last = const CallerError('Could not reach the CRM securely. Check the phone\'s date and time.');
          break;
        }
      }
    }
    throw last ?? const CallerError('Could not reach the CRM. We will keep trying.');
  }

  dynamic _read(http.Response res) {
    dynamic body;
    try {
      body = res.body.isEmpty ? null : jsonDecode(res.body);
    } catch (_) {
      body = null;
    }
    if (res.statusCode < 400) return body;
    final detail = body is Map ? body['detail'] : null;
    throw CallerError(plainError(res.statusCode, detail is String ? detail : null), status: res.statusCode);
  }

  /// What to tell a caller when the server says no. The server's own words are used when they are a sentence written
  /// for a person (ours are), never when they are a validation dump.
  static String plainError(int status, String? detail) {
    if (status == 401) return 'Your login has ended. Please sign in again.';
    if (status == 429) return 'Too many tries. Wait a minute and try again.';
    if (status >= 500 && status != 502) return 'The CRM is having a problem. We will keep trying.';
    final d = (detail ?? '').trim();
    final human = d.isNotEmpty && d.length < 200 && !d.contains('{') && !d.contains('one of (');
    if (human) return d;
    if (status == 403) return 'You do not have access to this.';
    if (status == 404) return 'This lead is not in the CRM.';
    return 'That did not go through. Please check and try again.';
  }

  // ── sign in ──
  Future<Map<String, dynamic>> login(String email, String password, {bool admin = false}) async {
    final r = await _send('POST', admin ? '/auth/login' : '/manager/login', {'email': email.trim(), 'password': password});
    return (r as Map).cast<String, dynamic>();
  }

  /// The institute owner's WhatsApp code: sent to the number on the account (auth.py request_otp / verify_otp).
  Future<void> requestOtp(String phone) =>
      _send('POST', '/auth/request-otp?phone=${Uri.encodeQueryComponent(phone.trim())}');

  Future<Map<String, dynamic>> verifyOtp(String phone, String otp) async => ((await _send('POST',
          '/auth/verify-otp?phone=${Uri.encodeQueryComponent(phone.trim())}&otp=${Uri.encodeQueryComponent(otp.trim())}'))
      as Map)
      .cast<String, dynamic>();

  // ── the queue and leads ──
  Future<Map<String, dynamic>> myQueue({String owner = ''}) async =>
      ((await _send('GET', '/crm/my-queue${owner.isEmpty ? '' : '?owner=${Uri.encodeQueryComponent(owner)}'}')) as Map)
          .cast<String, dynamic>();

  Future<Map<String, dynamic>> logCall(Map<String, dynamic> body) async =>
      ((await _send('POST', '/crm/leads/${body['phone']}/calls', body)) as Map).cast<String, dynamic>();

  /// The phone's own calls, sent by themselves (crm_calls.sync_calls).
  Future<Map<String, dynamic>> syncCalls(List<Map<String, dynamic>> calls, {bool addNew = true}) async =>
      ((await _send('POST', '/crm/calls/sync', {'calls': calls, 'add_new': addNew}, const Duration(seconds: 60))) as Map)
          .cast<String, dynamic>();

  /// Takes back leads the sync made from personal contacts (only ones nobody worked on).
  /// Takes a lead out of the CRM for good: a personal contact (10 Dec 2026).
  Future<void> markPersonal(String phone) => _send('POST', '/crm/leads/$phone/personal');

  Future<int> forgetPersonal(List<String> phones) async =>
      (((await _send('POST', '/crm/calls/forget', {'phones': phones})) as Map)['removed'] as num?)?.toInt() ?? 0;

  /// Every lead (the whole CRM for a team lead), hottest first.
  Future<Map<String, dynamic>> browse({String q = '', String heat = ''}) async {
    final query = {if (q.isNotEmpty) 'q': q, if (heat.isNotEmpty) 'heat': heat, 'limit': '1000'};
    return ((await _send('GET', Uri(path: '/crm/browse', queryParameters: query).toString())) as Map).cast<String, dynamic>();
  }

  /// Every WhatsApp sent and received (the owner's view): filter all|sent|received|failed, over the last [days].
  Future<Map<String, dynamic>> messages({String filter = 'all', int days = 1, String q = ''}) async =>
      ((await _send('GET', Uri(path: '/crm/messages', queryParameters: {'filter': filter, 'days': '$days', 'q': q, 'limit': '300'}).toString()))
              as Map)
          .cast<String, dynamic>();

  /// The chats, newest first, one per person (filter all|reply|jarvis|failed).
  Future<Map<String, dynamic>> conversations({String filter = 'all', String q = '', int days = 60}) async =>
      ((await _send('GET', Uri(path: '/crm/conversations', queryParameters: {'filter': filter, 'days': '$days', if (q.isNotEmpty) 'q': q}).toString()))
              as Map)
          .cast<String, dynamic>();

  /// One lead with their recent WhatsApp messages and whether WhatsApp's 24-hour window is open.
  Future<Map<String, dynamic>> lead(String phone) async => ((await _send('GET', '/crm/leads/$phone')) as Map).cast<String, dynamic>();

  /// Write to them on WhatsApp (inside the 24-hour window). Returns who answers the chat now.
  Future<Map<String, dynamic>> sendWhatsApp(String phone, String text) async =>
      ((await _send('POST', '/crm/leads/$phone/send', {'text': text})) as Map).cast<String, dynamic>();

  /// Who answers this chat: "bot" (the WhatsApp AI) or "human" (the team). [set] changes it.
  Future<String> chatMode(String phone, {String? set}) async =>
      '${((await _send(set == null ? 'GET' : 'PUT', '/crm/leads/$phone/mode', set == null ? null : {'status': set})) as Map)['mode'] ?? ''}';

  /// They were sent a WhatsApp from the team's own phone: put it on the lead's record (409 if they asked for none).
  Future<void> waOwn(String phone, {bool force = false}) => _send('POST', '/crm/leads/$phone/wa-own', {'force': force});

  Future<Map<String, dynamic>> timeline(String phone) async =>
      ((await _send('GET', '/crm/leads/$phone/timeline')) as Map).cast<String, dynamic>();

  Future<Map<String, dynamic>> callerId(String phone) async =>
      ((await _send('GET', '/crm/caller-id/$phone')) as Map).cast<String, dynamic>();

  Future<List<String>> labels() async => _list(await _send('GET', '/crm/labels'), 'labels').map((e) => '$e').toList();

  Future<List<Map<String, dynamic>>> quickMessages() async => _maps(await _send('GET', '/crm/quick-wa'), 'messages');

  static List _list(dynamic body, String key) => body is Map && body[key] is List ? body[key] as List : const [];
  static List<Map<String, dynamic>> _maps(dynamic body, String key) =>
      _list(body, key).whereType<Map>().map((e) => e.cast<String, dynamic>()).toList();

  Future<void> quickWa(String phone, String kind) => _send('POST', '/crm/leads/$phone/quick-wa', {'kind': kind});

  // ── bulk WhatsApp (crm_bulk.py; owner and admins) ──
  Future<Map<String, dynamic>> bulk(List<String> phones, String text, {DateTime? sendAt}) async =>
      ((await _send('POST', '/crm/bulk', {'phones': phones, 'text': text, if (sendAt != null) 'send_at': sendAt.toUtc().toIso8601String()},
              const Duration(seconds: 60))) as Map)
          .cast<String, dynamic>();

  Future<List<Map<String, dynamic>>> bulkJobs() async => _maps(await _send('GET', '/crm/bulk/jobs'), 'jobs');

  Future<void> bulkCancel(int id) => _send('DELETE', '/crm/bulk/jobs/$id');

  // ── templates and campaigns (crm_campaigns.py) ──
  Future<List<Map<String, dynamic>>> waTemplates() async => _maps(await _send('GET', '/crm/wa-templates', null, const Duration(seconds: 40)), 'templates');

  /// The templates with the server's warning when Meta could not be read and the saved list is shown instead.
  Future<({List<Map<String, dynamic>> templates, String warning})> waTemplateList() async {
    final r = await _send('GET', '/crm/wa-templates', null, const Duration(seconds: 40));
    return (templates: _maps(r, 'templates'), warning: r is Map ? '${r['warning'] ?? ''}' : '');
  }
  Future<void> deleteTemplate(String name) => _send('DELETE', '/crm/wa-templates/${Uri.encodeComponent(name)}');

  /// A form with an optional file, sent once to the host that answered last.
  Future<Map<String, dynamic>> _multipart(String path, Map<String, String> fields, {List<int>? bytes, String? filename, String field = 'file'}) async {
    final req = http.MultipartRequest('POST', Uri.parse('$baseUrl$path'))..fields.addAll(fields);
    if (token != null && token!.isNotEmpty) req.headers['Authorization'] = 'Bearer $token';
    if (bytes != null) req.files.add(http.MultipartFile.fromBytes(field, bytes, filename: filename ?? 'file', contentType: _mime(filename ?? '')));
    try {
      final res = await http.Response.fromStream(await _client.send(req).timeout(const Duration(seconds: 120)));
      return ((_read(res) as Map?) ?? const {}).cast<String, dynamic>();
    } on CallerError {
      rethrow;
    } catch (_) {
      throw const CallerError('Could not upload just now. Check the internet and try again.');
    }
  }

  static MediaType? _mime(String name) {
    final n = name.toLowerCase();
    if (n.endsWith('.jpg') || n.endsWith('.jpeg')) return MediaType('image', 'jpeg');
    if (n.endsWith('.png')) return MediaType('image', 'png');
    if (n.endsWith('.pdf')) return MediaType('application', 'pdf');
    if (n.endsWith('.mp4')) return MediaType('video', 'mp4');
    return null;
  }

  Future<Map<String, dynamic>> createTemplate(Map<String, String> fields, {List<int>? sample, String? sampleName}) =>
      _multipart('/crm/wa-templates', fields, bytes: sample, filename: sampleName, field: 'sample');

  Future<Map<String, dynamic>> campaignMedia(List<int> bytes, String filename) => _multipart('/crm/campaign-media', const {}, bytes: bytes, filename: filename);

  Future<Map<String, dynamic>> campaign(Map<String, dynamic> body) async =>
      ((await _send('POST', '/crm/campaigns', body, const Duration(seconds: 60))) as Map).cast<String, dynamic>();

  Future<List<Map<String, dynamic>>> campaigns() async => _maps(await _send('GET', '/crm/campaigns'), 'campaigns');

  Future<Map<String, dynamic>> campaignOne(int id) async => ((await _send('GET', '/crm/campaigns/$id')) as Map).cast<String, dynamic>();

  Future<void> campaignCancel(int id) => _send('DELETE', '/crm/campaigns/$id');

  // ── team leads ──
  /// The home screen's numbers: day-by-day leads, follow-ups done, demos and enrolled, what stands now, lead sources.
  Future<Map<String, dynamic>> analytics(int days) async =>
      ((await _send('GET', '/crm/analytics?days=$days')) as Map).cast<String, dynamic>();

  /// Who did what and when (calls, notes, WhatsApp), newest first, with a count per person.
  Future<Map<String, dynamic>> teamActivity(int days) async =>
      ((await _send('GET', '/crm/team/activity?days=$days')) as Map).cast<String, dynamic>();

  /// Altron's own key from this login (owner and team leads), so Altron needs no second sign-in.
  Future<String> altronKey() async => '${((await _send('POST', '/founder/key-from-caller')) as Map)['key'] ?? ''}';

  Future<Map<String, dynamic>> teamStats(int days) async =>
      ((await _send('GET', '/crm/team-stats?days=$days')) as Map).cast<String, dynamic>();

  Future<List<Map<String, dynamic>>> team() async => _maps(await _send('GET', '/crm/team'), 'team');

  Future<List<Map<String, dynamic>>> unassigned() async => _maps(await _send('GET', '/crm/unassigned'), 'leads');

  Future<Map<String, dynamic>> assign(List<String> phones, {String? owner, List<String>? roundRobin}) async =>
      ((await _send('PUT', '/crm/assign', {
        'phones': phones,
        if (owner != null) 'owner': owner,
        if (roundRobin != null) 'round_robin': roundRobin,
      })) as Map)
          .cast<String, dynamic>();
}
