// The Templates tab is never blank (27 Nov 2026): the reason and ready-made templates when nothing loads; the saved list
// with a warning when Meta is down; what each template did; a ready-made one opens the form already filled.
import 'dart:convert';

import 'package:altrobytelab/caller/bulk_screen.dart';
import 'package:altrobytelab/caller/caller_api.dart';
import 'package:altrobytelab/caller/caller_controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';

Map<String, dynamic> _tpl(String name, String status, {int sent = 0, int replied = 0, int campaigns = 0}) => {
      'name': name, 'status': status, 'category': 'MARKETING', 'language': 'en', 'body': 'Hi {{1}}, join our demo {{2}} today',
      'header_kind': '', 'header': '', 'footer': '', 'buttons': [], 'vars': ['name', 'text'], 'rejected_reason': '',
      'usage': {'campaigns': campaigns, 'sent': sent, 'replied': replied, 'last_used': campaigns > 0 ? '2026-11-20T10:00:00Z' : ''},
    };

Future<void> _show(WidgetTester tester, http.Response Function(http.Request) server) async {
  final api = CallerApi(client: MockClient((r) async => server(r)), hosts: ['https://test.local']);
  final c = CallerController(api: api, demo: true);
  await tester.binding.setSurfaceSize(const Size(420, 1400));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(ChangeNotifierProvider.value(value: c, child: const MaterialApp(home: BulkScreen())));
  await tester.tap(find.text('Templates'));
  for (var i = 0; i < 4; i++) {
    await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 150)));
    await tester.pump(const Duration(milliseconds: 400));
  }
}

http.Response _json(int status, Object body) =>
    http.Response(jsonEncode(body), status, headers: {'content-type': 'application/json'});

void main() {
  testWidgets('nothing loads: the reason and ready-made templates, not a blank page', (tester) async {
    await _show(tester, (r) => r.url.path == '/crm/wa-templates'
        ? _json(400, {'detail': 'The WhatsApp access token on the server has expired or is wrong. Renew it in Meta Business and update WA_TOKEN.'})
        : _json(200, {}));
    expect(find.text('Could not load the templates'), findsOneWidget);
    expect(find.textContaining('access token'), findsOneWidget);
    expect(find.text('Free demo class invite'), findsOneWidget);
    expect(find.text('Try again'), findsOneWidget);
  });

  testWidgets('saved list with a warning, usage, best replies, filters and fix-and-send', (tester) async {
    await _show(tester, (r) => r.url.path == '/crm/wa-templates'
        ? _json(200, {
            'templates': [
              _tpl('demo_invite', 'approved', sent: 100, replied: 25, campaigns: 2),
              _tpl('kit_offer', 'approved', sent: 40, replied: 2, campaigns: 1),
              _tpl('fee_note', 'rejected'),
            ],
            'warning': 'Could not reach WhatsApp just now. Showing the list saved earlier.',
            'saved_at': '2026-11-26T10:00:00Z',
          })
        : _json(200, {}));
    expect(find.text('Showing the saved list'), findsOneWidget);
    expect(find.textContaining('Sent to 100 in 2 campaigns · 25 replied (25%)'), findsOneWidget);
    expect(find.text('★ Best replies'), findsOneWidget);
    expect(find.text('Rejected 1'), findsOneWidget);
    expect(find.text('Fix and send again'), findsOneWidget);

    await tester.tap(find.text('Rejected 1'));
    await tester.pump();
    expect(find.text('demo_invite'), findsNothing);
    expect(find.text('fee_note'), findsOneWidget);

    await tester.tap(find.text('Fix and send again'));
    await tester.pumpAndSettle();
    expect(find.text('New template'), findsWidgets);
    expect(find.widgetWithText(TextField, 'fee_note_v2'), findsOneWidget);
    expect(find.widgetWithText(TextField, 'Hi {{name}}, join our demo {{text}} today'), findsOneWidget);
  });

  testWidgets('a ready-made template opens the form already written', (tester) async {
    await _show(tester, (r) => _json(200, {'templates': [], 'warning': ''}));
    await tester.tap(find.text('Class reminder'));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(TextField, 'class reminder'), findsOneWidget);
    expect(find.textContaining('your Altrobyte Lab class is'), findsWidgets);
  });
}
