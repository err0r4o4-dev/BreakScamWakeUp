import 'package:breakscamwakeup/src/dialer.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  // The app only ever hands the phone these two numbers: a bug elsewhere must not dial anyone else.
  test('only the two hotlines can be dialed', () async {
    const dialer = AndroidDialer();
    for (final number in ['112', '0812345678', '1441 ', '1441;', '+661441', '', '19', '1911', 'tel:191']) {
      expect(() => dialer.dial(number), throwsArgumentError, reason: number);
    }
  });
}
