import 'dart:math';

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/l10n/app_strings.dart';
import '../../../core/theme/lab_theme.dart';
import '../../../core/widgets/lab_widgets.dart';
import '../state/charts_controller.dart';

class ChartsPage extends ConsumerStatefulWidget {
  const ChartsPage({super.key});

  @override
  ConsumerState<ChartsPage> createState() => _ChartsPageState();
}

class _ChartsPageState extends ConsumerState<ChartsPage> {
  final Set<String> _hidden = {};

  Future<void> _copyCsv(ChartsState chartsState, AppStrings s) async {
    final csv = chartsState.toCsv(hidden: _hidden);
    if (csv.isEmpty) return;
    await Clipboard.setData(ClipboardData(text: csv));
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(s.csvCopied),
          behavior: SnackBarBehavior.floating,
          duration: const Duration(seconds: 2),
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    final chartsState = ref.watch(chartsProvider);
    final s = ref.watch(appStringsProvider);
    final lab = context.lab;
    final keys = chartsState.series.keys.toList();

    if (keys.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: LabCard(
            padding: const EdgeInsets.symmetric(vertical: 28, horizontal: 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 52,
                  height: 52,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: lab.accentContainer,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: lab.accent, width: 1),
                  ),
                  child: Icon(Icons.show_chart, size: 28, color: lab.accent),
                ),
                const SizedBox(height: 14),
                Text(
                  s.waitingTelemetryTitle,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 6),
                Text(
                  s.waitingTelemetrySubtitle,
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 9,
                  ),
                  decoration: BoxDecoration(
                    color: lab.consoleSurface,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: lab.borderSubtle, width: 1),
                  ),
                  child: Text(
                    '{"type":"data","temp":24.5,"adc":1800}',
                    style: TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 11.5,
                      color: lab.accent,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
          child: Row(
            children: [
              Expanded(
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      for (var i = 0; i < keys.length; i++)
                        Builder(
                          builder: (context) {
                            final color =
                                lab.chartPalette[i % lab.chartPalette.length];
                            final selected = !_hidden.contains(keys[i]);
                            return Padding(
                              padding: const EdgeInsets.only(right: 6),
                              child: FilterChip(
                                avatar: Container(
                                  width: 8,
                                  height: 8,
                                  decoration: BoxDecoration(
                                    color: selected ? color : lab.textMuted,
                                    shape: BoxShape.circle,
                                  ),
                                ),
                                label: Text(keys[i]),
                                selected: selected,
                                showCheckmark: false,
                                side: BorderSide(
                                  color: selected
                                      ? color.withValues(alpha: 0.8)
                                      : lab.borderSubtle,
                                  width: 1,
                                ),
                                onSelected: (isSelected) {
                                  setState(() {
                                    if (isSelected) {
                                      _hidden.remove(keys[i]);
                                    } else {
                                      _hidden.add(keys[i]);
                                    }
                                  });
                                },
                              ),
                            );
                          },
                        ),
                    ],
                  ),
                ),
              ),
              IconButton(
                tooltip: s.copyCsvTooltip,
                style: IconButton.styleFrom(
                  backgroundColor: lab.surfaceElevated,
                  minimumSize: const Size(34, 34),
                  maximumSize: const Size(34, 34),
                  padding: EdgeInsets.zero,
                  side: BorderSide(color: lab.borderSubtle, width: 1),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
                icon: Icon(
                  Icons.copy_outlined,
                  size: 18,
                  color: chartsState.series.keys.every(_hidden.contains)
                      ? lab.textMuted
                      : lab.textSecondary,
                ),
                onPressed: chartsState.series.keys.every(_hidden.contains)
                    ? null
                    : () => _copyCsv(chartsState, s),
              ),
              const SizedBox(width: 6),
              IconButton(
                tooltip: s.clearChartsTooltip,
                style: IconButton.styleFrom(
                  backgroundColor: lab.surfaceElevated,
                  minimumSize: const Size(34, 34),
                  maximumSize: const Size(34, 34),
                  padding: EdgeInsets.zero,
                  side: BorderSide(color: lab.borderSubtle, width: 1),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
                icon: Icon(
                  Icons.delete_outline,
                  size: 18,
                  color: lab.textSecondary,
                ),
                onPressed: ref.read(chartsProvider.notifier).clear,
              ),
            ],
          ),
        ),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(12, 4, 12, 14),
            children: [
              for (var i = 0; i < keys.length; i++)
                if (!_hidden.contains(keys[i]))
                  _SeriesCard(
                    name: keys[i],
                    points: chartsState.series[keys[i]] ?? const [],
                    color: lab.chartPalette[i % lab.chartPalette.length],
                    strings: s,
                  ),
            ],
          ),
        ),
      ],
    );
  }
}

class _SeriesCard extends StatelessWidget {
  const _SeriesCard({
    required this.name,
    required this.points,
    required this.color,
    required this.strings,
  });

  final String name;
  final List<ChartPoint> points;
  final Color color;
  final AppStrings strings;

  @override
  Widget build(BuildContext context) {
    if (points.isEmpty) return const SizedBox.shrink();
    final lab = context.lab;

    final spots = points.map((p) => FlSpot(p.x, p.y)).toList();
    var minY = points.first.y;
    var maxY = points.first.y;
    for (final p in points) {
      if (p.y < minY) minY = p.y;
      if (p.y > maxY) maxY = p.y;
    }
    final span = max(maxY - minY, 1.0);
    final pad = span * 0.15;
    final last = points.last.y;
    final formattedLast =
        last.toStringAsFixed(last == last.roundToDouble() ? 0 : 2);

    return LabCard(
      margin: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 9,
                height: 9,
                decoration: BoxDecoration(
                  color: color,
                  shape: BoxShape.circle,
                  boxShadow: [
                    BoxShadow(
                      color: color.withValues(alpha: 0.45),
                      blurRadius: 6,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Text(
                name,
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const Spacer(),
              Text(
                formattedLast,
                style: TextStyle(
                  fontFamily: 'monospace',
                  fontSize: 22,
                  fontWeight: FontWeight.w700,
                  color: color,
                  letterSpacing: -0.5,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: LabMetricCell(
                  label: strings.metricMin,
                  value: minY.toStringAsFixed(1),
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: LabMetricCell(
                  label: strings.metricMax,
                  value: maxY.toStringAsFixed(1),
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: LabMetricCell(
                  label: strings.metricSamples,
                  value: '${points.length}',
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Container(
            height: 170,
            padding: const EdgeInsets.fromLTRB(6, 12, 12, 8),
            decoration: BoxDecoration(
              color: lab.consoleSurface,
              borderRadius: BorderRadius.circular(LabMetrics.radiusSm),
              border: Border.all(color: lab.borderSubtle, width: 1),
            ),
            child: LineChart(
              LineChartData(
                minY: minY - pad,
                maxY: maxY + pad,
                gridData: FlGridData(
                  show: true,
                  drawVerticalLine: false,
                  getDrawingHorizontalLine: (_) => FlLine(
                    color: lab.borderSubtle.withValues(alpha: 0.8),
                    strokeWidth: 1,
                    dashArray: const [4, 4],
                  ),
                ),
                borderData: FlBorderData(show: false),
                titlesData: FlTitlesData(
                  topTitles: const AxisTitles(
                    sideTitles: SideTitles(showTitles: false),
                  ),
                  rightTitles: const AxisTitles(
                    sideTitles: SideTitles(showTitles: false),
                  ),
                  bottomTitles: const AxisTitles(
                    sideTitles: SideTitles(showTitles: false),
                  ),
                  leftTitles: AxisTitles(
                    sideTitles: SideTitles(
                      showTitles: true,
                      reservedSize: 44,
                      getTitlesWidget: (val, meta) => Text(
                        meta.formattedValue,
                        style: TextStyle(
                          fontFamily: 'monospace',
                          fontSize: 9.5,
                          color: lab.textMuted,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                  ),
                ),
                lineBarsData: [
                  LineChartBarData(
                    spots: spots,
                    isCurved: false,
                    color: color,
                    barWidth: 2.2,
                    dotData: const FlDotData(show: false),
                    belowBarData: BarAreaData(
                      show: true,
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          color.withValues(alpha: 0.24),
                          color.withValues(alpha: 0.01),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
              duration: Duration.zero,
            ),
          ),
        ],
      ),
    );
  }
}
