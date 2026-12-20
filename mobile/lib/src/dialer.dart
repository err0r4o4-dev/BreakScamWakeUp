import 'package:flutter/services.dart';

/// The numbers the app may hand to the phone's dialer. Nothing else is ever dialed from here.
const hotlines = {'1441', '191'};

/// Opens the phone's own dialer with a hotline typed in. The user presses call: the app never places the call
/// (docs/SECURITY.md, and AGENTS.md "Call Safety Rules").
abstract interface class Dialer {
  /// Throws [ArgumentError] for any number that is not in [hotlines].
  Future<void> dial(String number);
}

class AndroidDialer implements Dialer {
  const AndroidDialer();

  static const _channel = MethodChannel('breakscamwakeup/dialer');

  @override
  Future<void> dial(String number) {
    if (!hotlines.contains(number)) throw ArgumentError.value(number, 'number', 'not a hotline');
    return _channel.invokeMethod<void>('dial', number);
  }
}
