import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:openwalla/models/adblock_report.dart';

class AdblockActivity extends StatelessWidget {
  final AdblockReport report;
  final VoidCallback? onViewReports;

  const AdblockActivity({
    super.key,
    required this.report,
    required this.onViewReports,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final allowedColor = colors.primary;
    final blockedColor = colors.error;
    final format = MaterialLocalizations.of(context);
    String hourLabel(DateTime value) => format.formatTimeOfDay(
      TimeOfDay.fromDateTime(value.toLocal()),
      alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context),
    );
    final now = DateTime.now().toUtc();
    final end = DateTime.utc(now.year, now.month, now.day, now.hour);
    final start = end.subtract(const Duration(hours: 24));
    final hours = {
      for (final hour in report.hours) hour.time.millisecondsSinceEpoch: hour,
    };
    final slots = List.generate(25, (i) => start.add(Duration(hours: i)));
    final buckets = [
      for (final time in slots) hours[time.millisecondsSinceEpoch],
    ];
    final maxValue = buckets.fold<double>(
      1,
      (value, hour) => math.max(
        value,
        ((hour?.allowed ?? 0) + (hour?.blocked ?? 0)).toDouble(),
      ),
    );
    final rate = report.total == 0 ? 0.0 : report.blocked * 100 / report.total;

    Widget metric(String label, String value, Color color) => Text.rich(
      TextSpan(
        children: [
          WidgetSpan(
            alignment: PlaceholderAlignment.middle,
            child: Icon(Icons.circle, size: 8, color: color),
          ),
          TextSpan(text: ' $value $label'),
        ],
      ),
      style: theme.textTheme.bodySmall,
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'DNS Activity',
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 10,
                children: [
                  Text(
                    format.formatDecimal(report.total),
                    style: theme.textTheme.headlineMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  Text('recorded queries', style: theme.textTheme.bodySmall),
                ],
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 16,
                runSpacing: 6,
                children: [
                  metric(
                    'allowed',
                    format.formatDecimal(report.allowed),
                    allowedColor,
                  ),
                  metric(
                    'blocked',
                    format.formatDecimal(report.blocked),
                    blockedColor,
                  ),
                  Text(
                    '${rate.toStringAsFixed(1)}% blocked',
                    style: theme.textTheme.bodySmall,
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Text(
                'Last 24 hours',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 10),
              SizedBox(
                height: 100,
                child: BarChart(
                  BarChartData(
                    maxY: maxValue * 1.2,
                    gridData: const FlGridData(show: false),
                    borderData: FlBorderData(show: false),
                    titlesData: const FlTitlesData(show: false),
                    barTouchData: BarTouchData(
                      touchTooltipData: BarTouchTooltipData(
                        fitInsideHorizontally: true,
                        fitInsideVertically: true,
                        getTooltipItem: (group, _, rod, _) {
                          final hour = buckets[group.x];
                          return BarTooltipItem(
                            '${format.formatShortDate(slots[group.x].toLocal())} ${hourLabel(slots[group.x])}\n'
                            '${hour?.allowed ?? 0} allowed\n${hour?.blocked ?? 0} blocked',
                            TextStyle(color: colors.onSurface, fontSize: 12),
                          );
                        },
                        getTooltipColor: (_) => colors.surfaceContainerHighest,
                      ),
                    ),
                    barGroups: [
                      for (var i = 0; i < slots.length; i++)
                        BarChartGroupData(
                          x: i,
                          barRods: [
                            BarChartRodData(
                              toY:
                                  ((buckets[i]?.allowed ?? 0) +
                                          (buckets[i]?.blocked ?? 0))
                                      .toDouble(),
                              width: 6,
                              borderRadius: BorderRadius.circular(2),
                              rodStackItems: [
                                BarChartRodStackItem(
                                  0,
                                  (buckets[i]?.allowed ?? 0).toDouble(),
                                  allowedColor,
                                ),
                                BarChartRodStackItem(
                                  (buckets[i]?.allowed ?? 0).toDouble(),
                                  ((buckets[i]?.allowed ?? 0) +
                                          (buckets[i]?.blocked ?? 0))
                                      .toDouble(),
                                  blockedColor,
                                ),
                              ],
                              backDrawRodData: BackgroundBarChartRodData(
                                show: true,
                                toY: maxValue * 1.2,
                                color: colors.onSurface.withValues(alpha: 0.04),
                              ),
                            ),
                          ],
                        ),
                    ],
                  ),
                  duration: Duration.zero,
                ),
              ),
              const SizedBox(height: 6),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Text(
                      hourLabel(start),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.labelSmall,
                    ),
                  ),
                  Expanded(
                    child: Text(
                      hourLabel(start.add(const Duration(hours: 12))),
                      textAlign: TextAlign.center,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.labelSmall,
                    ),
                  ),
                  Expanded(
                    child: Text(
                      'Now',
                      textAlign: TextAlign.right,
                      style: theme.textTheme.labelSmall,
                    ),
                  ),
                ],
              ),
              if (report.total == 0) ...[
                const SizedBox(height: 8),
                Text(
                  'No DNS queries recorded yet.',
                  style: theme.textTheme.bodySmall,
                ),
              ],
            ],
          ),
        ),
        const Divider(height: 1),
        ListTile(
          dense: true,
          title: const Text('View reports'),
          trailing: const Icon(Icons.chevron_right_rounded),
          onTap: onViewReports,
        ),
      ],
    );
  }
}
