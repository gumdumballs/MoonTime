import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../models.dart';
import '../state/app_state.dart';
import '../theme.dart';
import '../widgets/common.dart';

/// Visualisations of cycle trends, symptoms, mood and pain across phases (objective 1).
class InsightsScreen extends StatefulWidget {
  const InsightsScreen({super.key});

  @override
  State<InsightsScreen> createState() => _InsightsScreenState();
}

class _InsightsScreenState extends State<InsightsScreen> {
  @override
  void initState() {
    super.initState();
    context.read<AppState>().loadInsights();
  }

  @override
  Widget build(BuildContext context) {
    final data = context.watch<AppState>().insights;
    return Scaffold(
      appBar: AppBar(title: const Text('Insights')),
      body: data == null
          ? const Center(child: Text('Connect to the internet to load your insights.'))
          : _body(data),
    );
  }

  Widget _body(Map<String, dynamic> d) {
    final stats = Map<String, dynamic>.from(d['cycle_stats'] as Map);
    final history = (d['cycle_history'] as List).where((c) => c['length'] != null).toList();
    final symptoms = d['top_symptoms'] as List;
    final pain = Map<String, dynamic>.from(d['avg_pain_by_phase'] as Map);
    final moodsMap = Map<String, dynamic>.from(d['mood_distribution'] as Map);
    final tips = (d['tips'] as List).cast<String>();

    return ListView(padding: const EdgeInsets.fromLTRB(20, 0, 20, 32), children: [
      Wrap(spacing: 8, runSpacing: 8, children: [
        StatTile(label: 'Avg cycle', value: stats['average_length'] == null ? '—' : '${stats['average_length']} d'),
        StatTile(label: 'Variation', value: stats['variation_sd'] == null ? '—' : '±${stats['variation_sd']} d'),
        StatTile(label: 'Tracked', value: '${stats['cycles_tracked']} cycles'),
        StatTile(
          label: 'Pattern',
          value: stats['irregular'] == true ? 'Irregular' : 'Regular',
          color: stats['irregular'] == true ? MoonColors.fertile : null,
        ),
      ]),
      const SectionTitle('Personal insights'),
      for (final t in tips)
        Container(
          margin: const EdgeInsets.only(bottom: 8),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(color: MoonColors.blush, borderRadius: BorderRadius.circular(12)),
          child: Text(t),
        ),
      if (history.length >= 2) ...[
        const SectionTitle('Cycle length history'),
        SizedBox(height: 200, child: _cycleChart(history)),
      ],
      if (pain.isNotEmpty) ...[
        const SectionTitle('Average pain by phase'),
        SizedBox(height: 180, child: _painChart(pain)),
      ],
      if (symptoms.isNotEmpty) ...[
        const SectionTitle('Most frequent symptoms'),
        for (final s in symptoms) _bar(pretty(s['name'] as String), s['count'] as int, symptoms.first['count'] as int),
      ],
      if (moodsMap.isNotEmpty) ...[
        const SectionTitle('Mood log'),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final e in moodsMap.entries)
            Chip(label: Text('${moods[e.key] ?? ''} ${pretty(e.key)} · ${e.value}')),
        ]),
      ],
      const SizedBox(height: 16),
      Text(d['disclaimer'] as String, style: const TextStyle(fontSize: 12, color: MoonColors.muted)),
    ]);
  }

  Widget _bar(String label, int value, int max) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Row(children: [
          SizedBox(width: 120, child: Text(label, overflow: TextOverflow.ellipsis)),
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: LinearProgressIndicator(
                value: max == 0 ? 0 : value / max,
                minHeight: 12,
                color: MoonColors.primary,
                backgroundColor: MoonColors.blush,
              ),
            ),
          ),
          SizedBox(width: 36, child: Text('$value', textAlign: TextAlign.right)),
        ]),
      );

  Widget _cycleChart(List history) {
    final spots = <FlSpot>[];
    for (var i = 0; i < history.length; i++) {
      spots.add(FlSpot(i.toDouble(), (history[i]['length'] as num).toDouble()));
    }
    return LineChart(LineChartData(
      minY: 15,
      gridData: const FlGridData(drawVerticalLine: false),
      borderData: FlBorderData(show: false),
      titlesData: FlTitlesData(
        topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
        rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
        leftTitles: const AxisTitles(sideTitles: SideTitles(showTitles: true, reservedSize: 32, interval: 5)),
        bottomTitles: AxisTitles(
          sideTitles: SideTitles(
            showTitles: true,
            interval: 1,
            getTitlesWidget: (v, meta) {
              final i = v.toInt();
              if (i < 0 || i >= history.length) return const SizedBox.shrink();
              return Text(DateFormat('MMM').format(parseYmd(history[i]['start_date'] as String)),
                  style: const TextStyle(fontSize: 10));
            },
          ),
        ),
      ),
      lineBarsData: [
        LineChartBarData(
          spots: spots,
          isCurved: true,
          color: MoonColors.primary,
          barWidth: 3,
          dotData: const FlDotData(show: true),
          belowBarData: BarAreaData(show: true, color: MoonColors.blush.withValues(alpha: 0.6)),
        ),
      ],
    ));
  }

  Widget _painChart(Map<String, dynamic> pain) {
    const order = ['menstrual', 'follicular', 'ovulation', 'luteal'];
    final phases = order.where(pain.containsKey).toList();
    return BarChart(BarChartData(
      maxY: 10,
      gridData: const FlGridData(drawVerticalLine: false),
      borderData: FlBorderData(show: false),
      titlesData: FlTitlesData(
        topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
        rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
        leftTitles: const AxisTitles(sideTitles: SideTitles(showTitles: true, reservedSize: 28, interval: 2)),
        bottomTitles: AxisTitles(
          sideTitles: SideTitles(
            showTitles: true,
            getTitlesWidget: (v, meta) => Text(phaseLabel(phases[v.toInt()]), style: const TextStyle(fontSize: 11)),
          ),
        ),
      ),
      barGroups: [
        for (var i = 0; i < phases.length; i++)
          BarChartGroupData(x: i, barRods: [
            BarChartRodData(
              toY: (pain[phases[i]] as num).toDouble(),
              color: MoonColors.primary,
              width: 22,
              borderRadius: BorderRadius.circular(6),
            ),
          ]),
      ],
    ));
  }
}
