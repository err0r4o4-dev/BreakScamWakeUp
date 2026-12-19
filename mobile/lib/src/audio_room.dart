import 'dart:async';

import 'call_api.dart';

class AudioRoomCallbacks {
  const AudioRoomCallbacks({required this.onReconnecting, required this.onDisconnected});

  final void Function(bool reconnecting) onReconnecting;

  /// The room is gone and will not come back by itself. Not called after [AudioRoom.close].
  /// [replaced] means the user joined the same call on another device. That is reported even while joining.
  final void Function({required bool replaced}) onDisconnected;
}

/// One connection to the audio of one call.
abstract interface class AudioRoom {
  /// Opens the microphone, asking for permission when needed. Nothing is sent yet.
  Future<void> prepare();
  Future<void> connect(RoomAccess access);

  /// May be called at any time, also before [connect]. The last call wins.
  Future<void> setMuted(bool value);
  Future<void> setSpeaker(bool value);

  /// Leaves and releases the microphone. Safe at any point, and more than once.
  Future<void> close();
}

/// The media SDK. Its calls may be slow, fail, or finish after the user has already left.
abstract interface class AudioEngine {
  Future<void> openMicrophone();
  Future<void> join(RoomAccess access);
  Future<void> publish();
  bool get connected;

  /// Cuts or restores the user's voice at once, whether or not it is published. Does nothing without a microphone.
  void setVoice(bool on);

  /// Tells the other side about mute, and applies it to a published microphone.
  Future<void> setMuted(bool value);
  Future<void> setSpeaker(bool value);
  Future<void> stopMicrophone();
  Future<void> leave();
  Future<void> dispose();
}

/// Runs engine calls one at a time, so a slow one can never undo a later mute or hang up.
class SafeAudioRoom implements AudioRoom {
  SafeAudioRoom(this._engine, {this.stepTimeout = const Duration(seconds: 5)});

  final AudioEngine _engine;

  /// How long [close] waits for one step before it goes on to the next.
  final Duration stepTimeout;

  Future<void> _last = Future.value();
  bool _muted = false;
  Future<void>? _closing;

  @override
  Future<void> prepare() => _run(_engine.openMicrophone);

  @override
  Future<void> connect(RoomAccess access) => _run(() async {
    await _engine.join(access);
    _checkOpen();
    _engine.setVoice(!_muted); // before anything is sent
    await _engine.publish();
    _checkOpen();
    await _applyMute();
    if (!_engine.connected) throw StateError('the room closed while joining');
  });

  @override
  Future<void> setMuted(bool value) {
    if (_closing != null) return Future.value();
    _muted = value;
    if (value) _engine.setVoice(false); // do not wait for earlier work
    // Hanging up meanwhile is not a failure.
    return _run(_applyMute).catchError((_) {}, test: (_) => _closing != null);
  }

  Future<void> _applyMute() async {
    await _engine.setMuted(_muted);
    // The SDK skips a change it believes is already in place, so set the voice itself as well.
    if (_closing == null) _engine.setVoice(!_muted);
  }

  @override
  Future<void> setSpeaker(bool value) => _engine.setSpeaker(value);

  @override
  Future<void> close() => _closing ??= _close();

  Future<void> _close() async {
    try {
      _engine.setVoice(false);
    } catch (_) {
      // Stopping the microphone and leaving still follow.
    }
    await _release();
    // Work that was already running may have opened the microphone or joined after that.
    await _last;
    await _release();
    await _attempt(_engine.dispose);
  }

  Future<void> _release() async {
    await _attempt(_engine.stopMicrophone);
    await _attempt(_engine.leave);
  }

  Future<void> _attempt(Future<void> Function() step) async {
    try {
      await step().timeout(stepTimeout);
    } catch (_) {
      // One failed step must not keep the others from running.
    }
  }

  void _checkOpen() {
    if (_closing != null) throw StateError('the room is closed');
  }

  Future<void> _run(Future<void> Function() step) {
    final result = _last.then((_) async {
      _checkOpen();
      await step();
      _checkOpen();
    });
    _last = result.catchError((_) {});
    return result;
  }
}
