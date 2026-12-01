import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import '../constants/app_colors.dart';
import '../l10n/app_localizations.dart';
import '../providers/auth_provider.dart';
import '../widgets/sidebar_widget.dart';

class MainLayout extends StatelessWidget {
  final StatefulNavigationShell navigationShell;
  const MainLayout({super.key, required this.navigationShell});

  @override
  Widget build(BuildContext context) {
    final isMobile = MediaQuery.of(context).size.width < 700;

    if (isMobile) {
      return Scaffold(
        drawer: const Drawer(width: 240, child: SidebarWidget()),
        body: SafeArea(child: navigationShell),
        bottomNavigationBar: const _BottomNav(),
      );
    }

    return Scaffold(
      body: Row(
        children: [
          const SidebarWidget(),
          Expanded(child: SafeArea(child: navigationShell)),
        ],
      ),
    );
  }
}

/// The phone's bar. Each button is an address, never a branch number: the numbers move when a screen is added, and then
/// "Attendance" opened Job Updates. "Menu" opens the same menu the computer shows at the side.
class _BottomNav extends StatelessWidget {
  const _BottomNav();

  static const _owner = [
    (Icons.dashboard_rounded, 'Home', '/dashboard'),
    (Icons.contact_phone_rounded, 'CRM', '/crm'),
    (Icons.school_rounded, 'Modules', '/training-modules'),
    (Icons.video_camera_front_rounded, 'Live', '/live-sessions-admin'),
    (Icons.menu_rounded, 'Menu', ''),
  ];

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final items = context.watch<AuthProvider>().isSuperAdmin
        ? _owner
        : [
            (Icons.dashboard_rounded, l10n.bottomNavHome, '/dashboard'),
            (Icons.people_rounded, l10n.bottomNavStudents, '/students'),
            (Icons.auto_awesome_rounded, l10n.bottomNavTests, '/test-generator'),
            (Icons.check_circle_rounded, l10n.bottomNavAttendance, '/attendance'),
            (Icons.menu_rounded, 'Menu', ''),
          ];
    final path = GoRouterState.of(context).uri.path;
    final at = items.indexWhere((i) => i.$3.isNotEmpty && path.startsWith(i.$3));

    return BottomNavigationBar(
      type: BottomNavigationBarType.fixed,
      currentIndex: at < 0 ? items.length - 1 : at,
      selectedItemColor: AppColors.primary,
      unselectedItemColor: AppColors.textSecondary,
      backgroundColor: Colors.white,
      selectedFontSize: 10,
      unselectedFontSize: 10,
      onTap: (i) => items[i].$3.isEmpty ? Scaffold.of(context).openDrawer() : context.go(items[i].$3),
      items: [for (final i in items) BottomNavigationBarItem(icon: Icon(i.$1, size: 22), label: i.$2)],
    );
  }
}
