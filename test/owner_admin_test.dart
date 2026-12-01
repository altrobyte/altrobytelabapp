// The owner's admin (1 Dec 2026): English by default, a short menu that still reaches everything, CRM numbers, and a phone
// bar that opens what it says.
import 'package:altrobytelab/l10n/app_localizations.dart';
import 'package:altrobytelab/providers/auth_provider.dart';
import 'package:altrobytelab/providers/institute_provider.dart';
import 'package:altrobytelab/providers/language_provider.dart';
import 'package:altrobytelab/screens/dashboard_screen.dart';
import 'package:altrobytelab/screens/main_layout.dart';
import 'package:altrobytelab/widgets/sidebar_widget.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _routes = ['/dashboard', '/students', '/test-generator', '/attendance', '/settings', '/training-modules', '/live-sessions-admin', '/crm', '/errors'];

Widget _app({required String role, Future<Map<String, dynamic>> Function()? load, String start = '/dashboard'}) {
  final auth = AuthProvider()..role = role;
  Widget page(String r) => r == '/dashboard' && load != null ? Scaffold(body: OwnerDashboard(load: load)) : Scaffold(body: Text('page $r'));
  final router = GoRouter(initialLocation: start, routes: [
    StatefulShellRoute.indexedStack(
      builder: (_, __, shell) => MainLayout(navigationShell: shell),
      branches: [for (final r in _routes) StatefulShellBranch(routes: [GoRoute(path: r, builder: (_, __) => page(r))])],
    ),
  ]);
  return MultiProvider(
    providers: [
      ChangeNotifierProvider<AuthProvider>.value(value: auth),
      ChangeNotifierProvider(create: (_) => InstituteProvider()),
    ],
    child: MaterialApp.router(
      routerConfig: router,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: const Locale('en'),
    ),
  );
}

void _size(WidgetTester t, double w, double h) {
  t.view.physicalSize = Size(w, h);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
}

void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('English by default, Hindi only when chosen', () async {
    final a = LanguageProvider();
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(a.locale.languageCode, 'en');
    SharedPreferences.setMockInitialValues({'app_language': 'hi'});
    final b = LanguageProvider();
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(b.isHindi, isTrue);
  });

  testWidgets('owner menu: short, groups closed, and an old tool one tap away', (t) async {
    _size(t, 1366, 1400);
    await t.pumpWidget(_app(role: 'super_admin'));
    await t.pumpAndSettle();
    for (final s in ['Dashboard', 'CRM', 'Training modules', 'Learning', 'Website', 'System', 'Old institute tools']) {
      expect(find.descendant(of: find.byType(SidebarWidget), matching: find.text(s)), findsOneWidget, reason: s);
    }
    expect(find.text('Attendance'), findsNothing);
    await t.tap(find.text('Old institute tools'));
    await t.pumpAndSettle();
    await t.tap(find.text('Attendance'));
    await t.pumpAndSettle();
    expect(find.text('page /attendance'), findsOneWidget);
  });

  testWidgets('another institute keeps its own menu', (t) async {
    _size(t, 1366, 3000);
    await t.pumpWidget(_app(role: 'admin'));
    await t.pumpAndSettle();
    expect(find.text('Old institute tools'), findsNothing);
    expect(find.text('All institutes'), findsNothing);
    expect(find.text('Booked Calls'), findsOneWidget);
  });

  testWidgets('CRM numbers on the dashboard', (t) async {
    _size(t, 1366, 900);
    await t.pumpWidget(_app(
        role: 'super_admin',
        load: () async => {'active_24h': 7, 'by_stage': {'new': 120, 'interested': 10, 'demo_booked': 3, 'demo_done': 1, 'enrolled': 4, 'token_paid': 2}}));
    await t.pumpAndSettle();
    for (final s in ['7', '120', '14', '6']) {
      expect(find.text(s), findsOneWidget, reason: s);
    }
    expect(t.takeException(), isNull);
  });

  testWidgets('a failed load says so, shows no zeros', (t) async {
    _size(t, 400, 800);
    await t.pumpWidget(_app(role: 'super_admin', load: () async => throw Exception('x')));
    await t.pumpAndSettle();
    expect(find.text('The numbers could not be loaded.'), findsOneWidget);
    expect(find.text('0'), findsNothing);
    expect(t.takeException(), isNull);
  });

  testWidgets('phone bar opens what it says, and Menu opens the menu', (t) async {
    _size(t, 400, 800);
    await t.pumpWidget(_app(role: 'super_admin'));
    await t.pumpAndSettle();
    await t.tap(find.text('Live'));
    await t.pumpAndSettle();
    expect(find.text('page /live-sessions-admin'), findsOneWidget);
    await t.tap(find.text('Menu'));
    await t.pumpAndSettle();
    expect(find.byType(SidebarWidget), findsOneWidget);
    await t.tap(find.descendant(of: find.byType(SidebarWidget), matching: find.text('CRM')));
    await t.pumpAndSettle();
    expect(find.text('page /crm'), findsOneWidget);
    expect(find.byType(SidebarWidget), findsNothing);
  });

  testWidgets('an institute admin on a phone: Attendance opens attendance', (t) async {
    _size(t, 400, 800);
    await t.pumpWidget(_app(role: 'admin'));
    await t.pumpAndSettle();
    await t.tap(find.text('Attend.'));
    await t.pumpAndSettle();
    expect(find.text('page /attendance'), findsOneWidget);
  });
}
