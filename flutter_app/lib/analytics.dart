import 'package:fl_chart/fl_chart.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import 'models.dart';
import 'visuals.dart';

class MonthCount {
  final String label;
  final int count;
  const MonthCount(this.label, this.count);
}

List<MonthCount> completedByMonth(TrackerState state, DateTime now) {
  final indiaNow = istNow(now);
  final first = DateTime(indiaNow.year, indiaNow.month - 5);
  final counts = <String, int>{};
  for (var index = 0; index < 6; index++) {
    final month = DateTime(first.year, first.month + index);
    final key = '${month.year}-${month.month.toString().padLeft(2, '0')}';
    counts[key] = 0;
  }
  for (final task in state.tasks) {
    final completed = DateTime.tryParse(text(task, 'completed_at'));
    if (completed == null) continue;
    final indiaDate = istNow(completed);
    final key =
        '${indiaDate.year}-${indiaDate.month.toString().padLeft(2, '0')}';
    if (counts.containsKey(key)) counts[key] = counts[key]! + 1;
  }
  return [
    for (final entry in counts.entries)
      MonthCount(entry.key.substring(5), entry.value),
  ];
}

class AnalyticsCharts extends StatelessWidget {
  final TrackerState data;
  const AnalyticsCharts({super.key, required this.data});

  @override
  Widget build(BuildContext context) {
    final active = data.active;
    final statuses = [
      ('Completed', active.where((task) => task['status'] == 'done').length),
      (
        'In progress',
        active.where((task) => task['status'] == 'progress').length,
      ),
      ('Pending', active.where((task) => task['status'] == 'pending').length),
    ];
    final monthly = completedByMonth(data, DateTime.now());
    final projects = data.projects
        .map((project) {
          final tasks = data.forProject(text(project, 'id'));
          return (
            text(project, 'name'),
            tasks.where((task) => task['status'] == 'done').length,
            tasks.length,
          );
        })
        .where((project) => project.$3 > 0)
        .take(6)
        .toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  'Task completion · last six months',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 16),
                SizedBox(
                  height: 210,
                  child: BarChart(
                    BarChartData(
                      barGroups: [
                        for (var index = 0; index < monthly.length; index++)
                          BarChartGroupData(
                            x: index,
                            barRods: [
                              BarChartRodData(
                                toY: monthly[index].count.toDouble(),
                                color: crimson,
                                width: 18,
                                borderRadius: BorderRadius.circular(4),
                              ),
                            ],
                          ),
                      ],
                      titlesData: FlTitlesData(
                        topTitles: const AxisTitles(
                          sideTitles: SideTitles(showTitles: false),
                        ),
                        rightTitles: const AxisTitles(
                          sideTitles: SideTitles(showTitles: false),
                        ),
                        bottomTitles: AxisTitles(
                          sideTitles: SideTitles(
                            showTitles: true,
                            getTitlesWidget: (value, meta) {
                              final index = value.toInt();
                              if (index < 0 || index >= monthly.length) {
                                return const SizedBox.shrink();
                              }
                              return SideTitleWidget(
                                meta: meta,
                                child: Text(monthly[index].label),
                              );
                            },
                          ),
                        ),
                      ),
                      gridData: const FlGridData(show: true),
                      borderData: FlBorderData(show: false),
                      barTouchData: BarTouchData(enabled: true),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  'Current task status',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    SizedBox(
                      width: 150,
                      height: 150,
                      child: PieChart(
                        PieChartData(
                          centerSpaceRadius: 28,
                          sections: [
                            for (
                              var index = 0;
                              index < statuses.length;
                              index++
                            )
                              PieChartSectionData(
                                value: statuses[index].$2 == 0
                                    ? .001
                                    : statuses[index].$2.toDouble(),
                                color: [Colors.green, ice, crimson][index],
                                title: '${statuses[index].$2}',
                                radius: 54,
                              ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          for (var index = 0; index < statuses.length; index++)
                            Padding(
                              padding: const EdgeInsets.symmetric(vertical: 5),
                              child: Row(
                                children: [
                                  Container(
                                    width: 10,
                                    height: 10,
                                    decoration: BoxDecoration(
                                      color: [
                                        Colors.green,
                                        ice,
                                        crimson,
                                      ][index],
                                      shape: BoxShape.circle,
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(child: Text(statuses[index].$1)),
                                  Text('${statuses[index].$2}'),
                                ],
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        if (projects.isNotEmpty)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text(
                    'Project completion',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                  for (final project in projects)
                    Padding(
                      padding: const EdgeInsets.only(top: 14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('${project.$1} · ${project.$2}/${project.$3}'),
                          const SizedBox(height: 5),
                          LinearProgressIndicator(
                            value: project.$2 / project.$3,
                            color: crimson,
                            minHeight: 8,
                            borderRadius: BorderRadius.circular(4),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}
