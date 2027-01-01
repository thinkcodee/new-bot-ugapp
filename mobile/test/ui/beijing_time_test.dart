import 'package:flutter_test/flutter_test.dart';
import 'package:new_bot_mobile/ui/beijing_time.dart';

void main() {
  test('Millisecond timestamps roll over at Beijing midnight', () {
    final midnight = DateTime.utc(2026, 12, 31, 16).millisecondsSinceEpoch;
    expect(beijingTimeFromMilliseconds(midnight - 1), '2026-12-31 23:59');
    expect(beijingTimeFromMilliseconds(midnight), '2027-01-01 00:00');
  });
}
