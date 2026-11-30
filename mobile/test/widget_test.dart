import 'package:flutter_test/flutter_test.dart';
import 'package:moontime/models.dart';

void main() {
  test('date helpers round-trip', () {
    final d = DateTime(2026, 3, 15);
    expect(ymd(d), '2026-03-15');
    expect(parseYmd('2026-03-15'), d);
    expect(pretty('mood_swings'), 'Mood swings');
  });
}
