// The home screen (31 Dec 2026, founder: "analytics proper real hona jo app ke home page par data dikhe with data and
// graphs with timelines, for leads, follow-ups, demo, enrolled"). Everything comes from /crm/analytics, which counts
// real rows; nothing here is estimated. A team lead sees the whole CRM, anyone else their own leads.

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../constants/app_colors.dart';
import 'caller_api.dart';
import 'caller_controller.dart';

const _leadsColor = Color(0xFF1F6FEB);
const _followColor = Color(0xFFE67E22);
const _demoColor = Color(0xFF7C4DFF);
const _enrolColor = Color(0xFF2E7D32);

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  int _days = 30;
  Map<String, dynamic>? _data;
  String? _problem;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _problem = null);
    try {
      final d = await context.read<CallerController>().api.analytics(_days);
      if (mounted) setState(() => _data = d);
    } on CallerError catch (e) {
      if (mounted) setState(() => _problem = e.message);
    } catch (_) {
      if (mounted) setState(() => _problem = 'Could not load the numbers. Pull down to try again.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final d = _data;
    final now = (d?['now'] as Map?)?.cast<String, dynamic>() ?? const {};
    final totals = (d?['totals'] as Map?)?.cast<String, dynamic>() ?? const {};
    final series = ((d?['series'] as List?) ?? const []).map((e) => (e as Map).cast<String, dynamic>()).toList();
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(padding: const EdgeInsets.fromLTRB(14, 12, 14, 24), children: [
        if (_problem != null)
          Padding(
            padding: const EdgeInsets.all(24),
            child: Column(children: [
              Text(_problem!, textAlign: TextAlign.center),
              TextButton(onPressed: _load, child: const Text('Try again')),
            ]),
          )
        else if (d == null)
          const Padding(padding: EdgeInsets.all(40), child: Center(child: CircularProgressIndicator()))
        else ...[
          Text(d['scope'] == 'team' ? 'Right now · whole team' : 'Right now · your leads',
              style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
          const SizedBox(height: 8),
          GridView.count(
            crossAxisCount: 3,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            mainAxisSpacing: 8,
            crossAxisSpacing: 8,
            childAspectRatio: 1.25,
            children: [
              _Tile('Follow-ups due', now['followups_due'], _followColor, Icons.alarm),
              _Tile('Later today', now['followups_later_today'], _followColor.withValues(alpha: .75), Icons.schedule),
              _Tile('Demos coming', now['upcoming_demos'], _demoColor, Icons.event_available),
              _Tile('Open leads', now['open_leads'], _leadsColor, Icons.people),
              _Tile('Enrolled', now['enrolled_total'], _enrolColor, Icons.school),
              _Tile('Leads ${_days}d', totals['leads'], _leadsColor.withValues(alpha: .75), Icons.person_add_alt),
            ],
          ),
          const SizedBox(height: 16),
          Row(children: [
            const Expanded(child: Text('Timeline', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15))),
            for (final n in const [7, 30, 90])
              Padding(
                padding: const EdgeInsets.only(left: 6),
                child: ChoiceChip(
                  label: Text('${n}d'),
                  selected: _days == n,
                  onSelected: (_) {
                    setState(() => _days = n);
                    _load();
                  },
                ),
              ),
          ]),
          const SizedBox(height: 6),
          _Chart('New leads', 'leads', series, _leadsColor, totals['leads']),
          _Chart('Follow-ups done', 'followups', series, _followColor, totals['followups']),
          _Chart('Demos booked', 'demos', series, _demoColor, totals['demos']),
          _Chart('Enrolled', 'enrolled', series, _enrolColor, totals['enrolled']),
          const SizedBox(height: 6),
          Text('From ${_day(d['from'])} to ${_day(d['to'])}. Follow-ups done are calls that answered a set follow-up; '
              'enrolled is the first day someone paid or was marked enrolled.',
              style: const TextStyle(fontSize: 12, color: AppColors.textSecondary)),
        ],
      ]),
    );
  }
}

String _day(dynamic iso) {
  final t = DateTime.tryParse('${iso ?? ''}');
  return t == null ? '' : DateFormat('d MMM').format(t);
}

class _Tile extends StatelessWidget {
  final String label;
  final dynamic value;
  final Color color;
  final IconData icon;
  const _Tile(this.label, this.value, this.color, this.icon);

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: color.withValues(alpha: .08),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: color.withValues(alpha: .25)),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
          Icon(icon, size: 18, color: color),
          Text('${value ?? 0}', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: color)),
          Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11.5, color: AppColors.textSecondary)),
        ]),
      );
}

/// One measure, one bar a day; long ranges show a date label every week or so.
class _Chart extends StatelessWidget {
  final String title, keyName;
  final List<Map<String, dynamic>> series;
  final Color color;
  final dynamic total;
  const _Chart(this.title, this.keyName, this.series, this.color, this.total);

  @override
  Widget build(BuildContext context) {
    final values = [for (final s in series) ((s[keyName] ?? 0) as num).toDouble()];
    final top = values.isEmpty ? 1.0 : values.reduce((a, b) => a > b ? a : b);
    final maxY = top < 4 ? 4.0 : (top * 1.2).ceilToDouble();
    final every = series.length <= 7 ? 1 : series.length <= 31 ? 7 : 15;
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Container(width: 10, height: 10, decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
            const SizedBox(width: 6),
            Expanded(child: Text(title, style: const TextStyle(fontWeight: FontWeight.w700))),
            Text('${total ?? 0}', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16, color: color)),
          ]),
          const SizedBox(height: 8),
          SizedBox(
            height: 120,
            child: BarChart(BarChartData(
              maxY: maxY,
              alignment: BarChartAlignment.spaceBetween,
              borderData: FlBorderData(show: false),
              gridData: FlGridData(
                drawVerticalLine: false,
                horizontalInterval: (maxY / 4).ceilToDouble().clamp(1, double.infinity),
                getDrawingHorizontalLine: (_) => FlLine(color: Colors.black12, strokeWidth: 1),
              ),
              titlesData: FlTitlesData(
                topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                leftTitles: AxisTitles(
                  sideTitles: SideTitles(
                    showTitles: true,
                    reservedSize: 28,
                    interval: (maxY / 4).ceilToDouble().clamp(1, double.infinity),
                    getTitlesWidget: (v, _) => Text(v.toInt().toString(), style: const TextStyle(fontSize: 10, color: Colors.black45)),
                  ),
                ),
                bottomTitles: AxisTitles(
                  sideTitles: SideTitles(
                    showTitles: true,
                    reservedSize: 20,
                    getTitlesWidget: (v, _) {
                      final i = v.toInt();
                      if (i < 0 || i >= series.length || (series.length - 1 - i) % every != 0) return const SizedBox.shrink();
                      return Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Text(_day(series[i]['date']), style: const TextStyle(fontSize: 9.5, color: Colors.black45)),
                      );
                    },
                  ),
                ),
              ),
              barTouchData: BarTouchData(
                touchTooltipData: BarTouchTooltipData(
                  getTooltipItem: (g, _, rod, __) =>
                      BarTooltipItem('${_day(series[g.x]['date'])}\n${rod.toY.toInt()}', const TextStyle(color: Colors.white, fontSize: 12)),
                ),
              ),
              barGroups: [
                for (final (i, v) in values.indexed)
                  BarChartGroupData(x: i, barRods: [
                    BarChartRodData(
                      toY: v,
                      color: color,
                      width: series.length > 60 ? 2 : series.length > 20 ? 5 : 14,
                      borderRadius: const BorderRadius.vertical(top: Radius.circular(3)),
                    ),
                  ]),
              ],
            )),
          ),
        ]),
      ),
    );
  }
}
