import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';
import '../constants/app_colors.dart';
import '../l10n/app_localizations.dart';
import '../providers/auth_provider.dart';

class SidebarWidget extends StatelessWidget {
  const SidebarWidget({super.key});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 240,
      color: AppColors.sidebar,
      child: Column(
        children: [
          _Header(),
          Expanded(child: _Nav()),
          _Footer(),
        ],
      ),
    );
  }
}

String _instituteInitials(String? name) {
  if (name == null || name.trim().isEmpty) return 'EHL';
  final words = name.trim().split(RegExp(r'\s+'));
  if (words.length >= 3) {
    return '${words[0][0]}${words[1][0]}${words[2][0]}'.toUpperCase();
  }
  if (words.length == 2) return '${words[0][0]}${words[1][0]}'.toUpperCase();
  final n = name.trim();
  return n.substring(0, n.length >= 2 ? 2 : n.length).toUpperCase();
}

class _Header extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    final l10n = AppLocalizations.of(context)!;
    final initials = _instituteInitials(auth.instituteName);
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 40, 20, 20),
      child: Column(
        children: [
          Container(
            width: 56,
            height: 56,
            decoration: BoxDecoration(
              color: AppColors.accent,
              borderRadius: BorderRadius.circular(28),
            ),
            child: Center(
              child: Text(initials,
                  style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.bold,
                      fontSize: 20)),
            ),
          ),
          const SizedBox(height: 10),
          Text(
            auth.instituteName ?? 'AltrobyteLab',
            style: GoogleFonts.poppins(
                color: Colors.white,
                fontWeight: FontWeight.w600,
                fontSize: 14),
            textAlign: TextAlign.center,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
          const SizedBox(height: 6),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(
              color: auth.isManager
                  ? AppColors.primary
                  : AppColors.accent,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Text(
              auth.isManager
                  ? l10n.roleManager
                  : auth.isSuperAdmin
                      ? l10n.roleSuperAdmin
                      : l10n.roleAdmin,
              style: GoogleFonts.inter(
                  color: Colors.white, fontSize: 10, fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }
}

class _Nav extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final location = GoRouterState.of(context).uri.toString();
    final auth = context.watch<AuthProvider>();
    final l10n = AppLocalizations.of(context)!;

    if (auth.isSuperAdmin) return _OwnerNav(location: location);

    final allItems = [
      _NavItem(Icons.dashboard_rounded, l10n.navDashboard, '/dashboard'),
      _NavItem(Icons.people_rounded, l10n.navStudents, '/students'),
      _NavItem(Icons.class_rounded, l10n.navBatches, '/batches'),
      _NavItem(Icons.auto_awesome_rounded, l10n.navTestGenerator, '/test-generator',
          highlight: true),
      _NavItem(Icons.school_rounded, l10n.navTrainingModules, '/training-modules'),
      _NavItem(Icons.science_rounded, 'Experiments', '/experiments'),
      _NavItem(Icons.video_camera_front_rounded, 'Live Sessions', '/live-sessions-admin'),
      _NavItem(Icons.emoji_events_rounded, 'Challenges', '/challenges-admin'),
      _NavItem(Icons.view_stream_rounded, 'Home Strip', '/home-strip-admin'),
      _NavItem(Icons.collections_rounded, 'Stories & Lab', '/showcase-admin'),
      _NavItem(Icons.inventory_2_rounded, 'Lab kits shop', '/kits-admin'),
      _NavItem(Icons.checklist_rounded, 'My tasks', '/tasks'),
      _NavItem(Icons.workspace_premium_rounded, 'Student work', '/student-work'),
      _NavItem(Icons.route_rounded, 'Curriculum', '/curriculum-admin'),
      // Free demos are just Live Sessions with no price — there is no second
      // thing to manage, and a separate tab for them was always empty.
      _NavItem(Icons.event_available_rounded, 'Booked Calls', '/bookings'),
      _NavItem(Icons.contact_phone_rounded, 'CRM & Users', '/crm'),
      // Who can open the course: requests, who has access and why, give or remove (access.py).
      _NavItem(Icons.lock_open_rounded, 'Access', '/access'),
      // Next to the CRM: a review comes from somebody already in it.
      _NavItem(Icons.format_quote_rounded, 'Reviews', '/reviews-admin'),
      _NavItem(Icons.handshake_rounded, 'Clients & Projects', '/company-admin'),
      _NavItem(Icons.workspace_premium_rounded, 'Scholarship', '/scholarship-admin'),
      _NavItem(Icons.school_rounded, 'Scholars', '/scholars'),
      _NavItem(Icons.forum_rounded, 'WhatsApp', '/wa-messages'),
      _NavItem(Icons.timeline_rounded, 'Activity Feed', '/activity-feed-admin'),
      _NavItem(Icons.event_rounded, 'Events', '/events-admin'),
      _NavItem(Icons.work_rounded, 'Job Updates', '/jobs-admin'),
      _NavItem(Icons.mail_outline_rounded, 'Enquiries', '/enquiries-admin'),
      _NavItem(Icons.sell_rounded, 'Pricing', '/pricing-admin'),
      _NavItem(Icons.check_circle_rounded, l10n.navAttendance, '/attendance'),
      _NavItem(Icons.account_balance_wallet_rounded, l10n.navFeeManagement, '/fees'),
      _NavItem(Icons.receipt_long_rounded, 'Invoices', '/invoices'),
      _NavItem(Icons.handshake_outlined, 'Partners', '/partners-admin'),
      _NavItem(Icons.record_voice_over_outlined, 'Mock interview', '/interview-admin'),
      _NavItem(Icons.assignment_turned_in_rounded, 'Enrolment forms', '/enrolment-forms'),
      _NavItem(Icons.bar_chart_rounded, l10n.navAnalytics, '/analytics'),
      if (auth.canBroadcast)
        _NavItem(Icons.campaign_rounded, l10n.navBroadcast, '/broadcast'),
      if (auth.canAccessSettings)
        _NavItem(Icons.settings_rounded, l10n.navSettings, '/settings'),
      // Admin only, like Settings: it spends model tokens on the shared Groq key.
      if (auth.canAccessSettings)
        _NavItem(Icons.smart_toy_rounded, 'AI Trainer', '/trainer-admin'),
      // Where learners get to with the trainer, and who is stuck: the V1 numbers.
      _NavItem(Icons.insights_rounded, 'Trainer Usage', '/trainer-usage'),
      // Last, because it should usually be empty — and first thing you look
      // at when something is wrong.
      _NavItem(Icons.bug_report_rounded, 'Errors', '/errors'),
    ];

    return ListView(
      padding: const EdgeInsets.symmetric(vertical: 8),
      children: allItems.map((item) {
        final active = location.startsWith(item.route);
        return _NavTile(item: item, active: active);
      }).toList(),
    );
  }
}

/// The owner's menu (1 Dec 2026, founder: "remove unnecessary everything"). What is used every day is in sight; the rest
/// is one tap away in a closed group, and nothing is gone. The group of the open page is open.
class _OwnerNav extends StatelessWidget {
  final String location;
  const _OwnerNav({required this.location});

  static const daily = [
    _NavItem(Icons.dashboard_rounded, 'Dashboard', '/dashboard'),
    _NavItem(Icons.contact_phone_rounded, 'CRM', '/crm'),
    _NavItem(Icons.forum_rounded, 'WhatsApp', '/wa-messages'),
    _NavItem(Icons.event_available_rounded, 'Booked calls', '/bookings'),
    _NavItem(Icons.mail_outline_rounded, 'Enquiries', '/enquiries-admin'),
    _NavItem(Icons.assignment_turned_in_rounded, 'Enrolment forms', '/enrolment-forms'),
    _NavItem(Icons.lock_open_rounded, 'Access', '/access'),
    _NavItem(Icons.receipt_long_rounded, 'Invoices', '/invoices'),
    _NavItem(Icons.school_rounded, 'Training modules', '/training-modules'),
    _NavItem(Icons.video_camera_front_rounded, 'Live sessions', '/live-sessions-admin'),
    _NavItem(Icons.checklist_rounded, 'My tasks', '/tasks'),
  ];

  static const groups = <(String, List<_NavItem>)>[
    ('Learning', [
      _NavItem(Icons.route_rounded, 'Curriculum', '/curriculum-admin'),
      _NavItem(Icons.auto_awesome_rounded, 'Test generator', '/test-generator'),
      _NavItem(Icons.emoji_events_rounded, 'Challenges', '/challenges-admin'),
      _NavItem(Icons.science_rounded, 'Experiments', '/experiments'),
      _NavItem(Icons.workspace_premium_rounded, 'Student work', '/student-work'),
      _NavItem(Icons.workspace_premium_rounded, 'Scholarship', '/scholarship-admin'),
      _NavItem(Icons.school_rounded, 'Scholars', '/scholars'),
      _NavItem(Icons.smart_toy_rounded, 'AI Trainer', '/trainer-admin'),
      _NavItem(Icons.insights_rounded, 'Trainer usage', '/trainer-usage'),
    ]),
    ('Website', [
      _NavItem(Icons.view_stream_rounded, 'Home strip', '/home-strip-admin'),
      _NavItem(Icons.collections_rounded, 'Stories & Lab', '/showcase-admin'),
      _NavItem(Icons.inventory_2_rounded, 'Lab kits shop', '/kits-admin'),
      _NavItem(Icons.event_rounded, 'Events', '/events-admin'),
      _NavItem(Icons.work_rounded, 'Job updates', '/jobs-admin'),
      _NavItem(Icons.format_quote_rounded, 'Reviews', '/reviews-admin'),
      _NavItem(Icons.handshake_rounded, 'Clients & projects', '/company-admin'),
      _NavItem(Icons.timeline_rounded, 'Activity feed', '/activity-feed-admin'),
      _NavItem(Icons.sell_rounded, 'Pricing', '/pricing-admin'),
    ]),
    ('System', [
      _NavItem(Icons.settings_rounded, 'Settings', '/settings'),
      _NavItem(Icons.tune_rounded, 'Platform settings', '/super/settings'),
      _NavItem(Icons.sell_rounded, 'Platform pricing', '/super/pricing'),
      _NavItem(Icons.bug_report_rounded, 'Errors', '/errors'),
    ]),
    ('Old institute tools', [
      _NavItem(Icons.people_rounded, 'Students', '/students'),
      _NavItem(Icons.class_rounded, 'Batches', '/batches'),
      _NavItem(Icons.check_circle_rounded, 'Attendance', '/attendance'),
      _NavItem(Icons.account_balance_wallet_rounded, 'Fees', '/fees'),
      _NavItem(Icons.bar_chart_rounded, 'Analytics', '/analytics'),
      _NavItem(Icons.campaign_rounded, 'Broadcast', '/broadcast'),
      _NavItem(Icons.apartment_rounded, 'All institutes', '/super/dashboard'),
      _NavItem(Icons.percent_rounded, 'Commissions', '/super/commissions'),
    ]),
  ];

  bool _on(_NavItem i) => location == i.route || location.startsWith('${i.route}/') || location.startsWith('${i.route}?');

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.symmetric(vertical: 8),
      children: [
        for (final i in daily) _NavTile(item: i, active: _on(i)),
        const Padding(padding: EdgeInsets.fromLTRB(16, 8, 16, 2), child: Divider(color: Colors.white24, height: 1)),
        for (final (title, items) in groups)
          Theme(
            data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
            child: Material(
              color: Colors.transparent,
              child: ExpansionTile(
                key: PageStorageKey('nav-$title'),
                initiallyExpanded: items.any(_on),
                tilePadding: const EdgeInsets.symmetric(horizontal: 26),
                childrenPadding: EdgeInsets.zero,
                minTileHeight: 42,
                iconColor: Colors.white70,
                collapsedIconColor: Colors.white60,
                title: Text(title, style: GoogleFonts.inter(color: Colors.white70, fontSize: 13)),
                children: [for (final i in items) _NavTile(item: i, active: _on(i))],
              ),
            ),
          ),
      ],
    );
  }
}

class _NavItem {
  final IconData icon;
  final String label;
  final String route;
  final bool highlight;
  const _NavItem(this.icon, this.label, this.route, {this.highlight = false});
}

class _NavTile extends StatelessWidget {
  final _NavItem item;
  final bool active;
  const _NavTile({required this.item, required this.active});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
      child: Material(
        color: active
            ? Colors.white.withValues(alpha: 0.15)
            : Colors.transparent,
        borderRadius: BorderRadius.circular(10),
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: () {
            Scaffold.maybeOf(context)?.closeDrawer();        // on a phone the menu is a drawer
            context.go(item.route);
          },
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: Row(
              children: [
                Icon(item.icon,
                    color: active
                        ? Colors.white
                        : item.highlight
                            ? AppColors.accentLight
                            : Colors.white60,
                    size: 20),
                const SizedBox(width: 12),
                Expanded(child: Text(
                  item.label,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.inter(
                    color: active
                        ? Colors.white
                        : item.highlight
                            ? AppColors.accentLight
                            : Colors.white70,
                    fontWeight: active ? FontWeight.w600 : FontWeight.normal,
                    fontSize: 13,
                  ),
                )),
                if (active) ...[
                  Container(
                    width: 4,
                    height: 4,
                    decoration: const BoxDecoration(
                        color: AppColors.accent, shape: BoxShape.circle),
                  )
                ]
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Footer extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        children: [
          const Divider(color: Colors.white24),
          const SizedBox(height: 8),
          InkWell(
            onTap: () {
              context.read<AuthProvider>().logout();
              context.go('/login');
            },
            borderRadius: BorderRadius.circular(8),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
              child: Row(
                children: [
                  const Icon(Icons.logout_rounded,
                      color: Colors.white60, size: 18),
                  const SizedBox(width: 10),
                  Text(AppLocalizations.of(context)!.navLogout,
                      style: GoogleFonts.inter(
                          color: Colors.white60, fontSize: 13)),
                ],
              ),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            AppLocalizations.of(context)!.poweredByAltrobyte,
            style: GoogleFonts.inter(color: Colors.white30, fontSize: 10),
          ),
        ],
      ),
    );
  }
}
