import 'package:flutter_test/flutter_test.dart';
import 'package:moontime/models.dart';
import 'package:moontime/services/local_predictor.dart';

void main() {
  List<Cycle> cyclesFrom(List<int> lengths) {
    var d = today().subtract(Duration(days: lengths.fold(0, (a, b) => a + b) + 3));
    final out = [Cycle(start: d, periodDays: 5)];
    for (final l in lengths) {
      d = d.add(Duration(days: l));
      out.add(Cycle(start: d, periodDays: 5));
    }
    return out;
  }

  test('regular cycles predict ~28 days with good confidence', () {
    final fc = LocalPredictor.forecast(cyclesFrom([28, 28, 29, 28, 27]));
    expect(fc.length, 3);
    expect(fc.first.cycleLength, closeTo(28, 1));
    expect(fc.first.confidence, greaterThan(0.6));
    expect(fc.first.fertileEnd.isBefore(fc.first.start), isTrue);
  });

  test('irregular cycles are less confident', () {
    final fc = LocalPredictor.forecast(cyclesFrom([24, 42, 30, 46, 27]));
    expect(fc.first.confidence, lessThan(0.6));
    expect(fc.first.uncertainty, greaterThan(5));
  });

  test('phases', () {
    expect(LocalPredictor.phaseForDay(2, 5, 28), 'menstrual');
    expect(LocalPredictor.phaseForDay(14, 5, 28), 'ovulation');
    expect(LocalPredictor.phaseForDay(24, 5, 28), 'luteal');
  });
}
