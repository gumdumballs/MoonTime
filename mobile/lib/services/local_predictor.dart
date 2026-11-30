import 'dart:math';

import '../models.dart';

/// Offline fallback for the server's prediction engine (backend/app/ml/engine.py).
/// Uses the same adaptive statistics (EWMA + baseline blending + SD) without the ML model,
/// so the calendar keeps working with no connection.
class LocalPredictor {
  static const luteal = 14;

  static List<Forecast> forecast(List<Cycle> cycles, {int baseline = 28, int basePeriod = 5, int horizon = 3}) {
    if (cycles.isEmpty) return [];
    final starts = cycles.map((c) => c.start).toList()..sort();
    final lengths = <int>[];
    for (var i = 1; i < starts.length; i++) {
      final l = starts[i].difference(starts[i - 1]).inDays;
      if (l >= 10 && l <= 120) lengths.add(l);
    }
    double pred = baseline.toDouble();
    double sd = 4;
    double conf = 0.35;
    if (lengths.isNotEmpty) {
      var m = lengths.first.toDouble();
      for (final l in lengths.skip(1)) {
        m = 0.35 * l + 0.65 * m;
      }
      final n = lengths.length;
      final w = n / (n + 2);
      pred = w * m + (1 - w) * baseline;
      if (n > 1) {
        final mean = lengths.reduce((a, b) => a + b) / n;
        sd = sqrt(lengths.map((l) => pow(l - mean, 2)).reduce((a, b) => a + b) / (n - 1));
      } else {
        sd = 3;
      }
      sd = max(sd, 1.0);
      final cv = sd / pred;
      conf = ((1 - 2.5 * cv) * min(1.0, 0.45 + n / 12)).clamp(0.2, 0.95).toDouble();
    }
    final durations = cycles.map((c) => c.periodDays).whereType<int>().toList();
    final periodLen = durations.isEmpty
        ? basePeriod
        : (durations.reduce((a, b) => a + b) / durations.length).round();

    final out = <Forecast>[];
    var anchor = starts.last;
    for (var k = 1; k <= horizon; k++) {
      var next = anchor.add(Duration(days: pred.round()));
      if (k == 1 && next.isBefore(today())) next = today();
      final ov = next.subtract(const Duration(days: luteal));
      out.add(Forecast(
        start: next,
        end: next.add(Duration(days: periodLen - 1)),
        fertileStart: ov.subtract(const Duration(days: 5)),
        fertileEnd: ov.add(const Duration(days: 1)),
        cycleLength: double.parse(pred.toStringAsFixed(1)),
        uncertainty: min(10, max(1, (sd * sqrt(k)).round())),
        confidence: max(0.15, conf * pow(0.9, k - 1)),
        method: 'offline-statistical',
      ));
      anchor = next;
    }
    return out;
  }

  static String phaseForDay(int day, int periodLen, double cycleLen) {
    final ov = cycleLen.round() - luteal;
    if (day <= periodLen) return 'menstrual';
    if (day >= ov - 5 && day <= ov + 1) return 'ovulation';
    if (day < ov) return 'follicular';
    return 'luteal';
  }
}
