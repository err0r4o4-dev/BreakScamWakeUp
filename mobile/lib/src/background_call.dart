import 'package:flutter/services.dart';

/// Keeps the call audible while the app is not on screen. Android mutes the microphone otherwise.
abstract interface class BackgroundCall {
  /// Call while the app is on screen and the microphone is allowed: Android refuses later.
  Future<void> hold();

  /// Safe to repeat, and without [hold].
  Future<void> release();
}

class AndroidBackgroundCall implements BackgroundCall {
  const AndroidBackgroundCall();

  static const _channel = MethodChannel('breakscamwakeup/background_call');

  @override
  Future<void> hold() => _channel.invokeMethod<void>('hold');

  @override
  Future<void> release() => _channel.invokeMethod<void>('release');
}
