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
