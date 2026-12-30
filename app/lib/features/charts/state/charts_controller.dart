import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/models/protocol.dart';
import '../../connection/state/connection_controller.dart';

class ChartPoint {
  const ChartPoint(this.x, this.y);
  final double x;
  final double y;
}

class ChartsState {
  const ChartsState({
    this.series = const {},
    this.sampleCounter = 0,
  });

  final Map<String, List<ChartPoint>> series;
  final int sampleCounter;

  /// Exporta las series visibles como CSV (`sample,<serie1>,<serie2>,...`).
  String toCsv({Set<String> hidden = const {}}) {
    final cols = series.keys.where((k) => !hidden.contains(k)).toList();
    if (cols.isEmpty) return '';
    final allX = <int>{};
    final byCol = <String, Map<int, double>>{};
    for (final col in cols) {
      final map = <int, double>{};
      for (final pt in series[col] ?? const <ChartPoint>[]) {
        final x = pt.x.round();
        map[x] = pt.y;
        allX.add(x);
      }
      byCol[col] = map;
    }
    final sortedX = allX.toList()..sort();
    final buf = StringBuffer();
    buf.write('sample');
    for (final col in cols) {
      final safe = col.contains(',') || col.contains('"')
          ? '"${col.replaceAll('"', '""')}"'
          : col;
      buf.write(',$safe');
    }
    for (final x in sortedX) {
      buf.writeln();
      buf.write(x);
      for (final col in cols) {
        final val = byCol[col]![x];
        buf.write(',');
        if (val != null) buf.write(val);
      }
    }
    return buf.toString();
  }
}

class ChartsController extends Notifier<ChartsState> {
  static const int maxPoints = 300;

  @override
  ChartsState build() {
    final connection = ref.read(connectionProvider.notifier);
    final sub = connection.messages.listen((msg) {
      if (msg is DataSample) {
        addSample(msg);
      }
    });
    ref.onDispose(sub.cancel);
    return const ChartsState();
  }

  void addSample(DataSample sample) {
    final nextX = (state.sampleCounter + 1).toDouble();
    final updated = <String, List<ChartPoint>>{
      for (final e in state.series.entries) e.key: List.of(e.value),
    };
    sample.values.forEach((key, value) {
      final pts = updated.putIfAbsent(key, () => []);
      pts.add(ChartPoint(nextX, value));
      if (pts.length > maxPoints) {
        pts.removeRange(0, pts.length - maxPoints);
      }
    });
    state = ChartsState(
      series: updated,
      sampleCounter: state.sampleCounter + 1,
    );
  }

  void clear() => state = const ChartsState();
}

final chartsProvider = NotifierProvider<ChartsController, ChartsState>(
  ChartsController.new,
);
