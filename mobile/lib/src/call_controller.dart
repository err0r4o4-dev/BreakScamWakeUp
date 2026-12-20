import 'dart:async';

import 'package:flutter/foundation.dart';

import 'audio_room.dart';
import 'background_call.dart';
import 'call_api.dart';

enum CallPhase { idle, incoming, connecting, talking }

enum CallNotice { microphone, failed, ended, lost, moved }

/// Owns the one call on screen. It polls because push is not built yet.
class CallController extends ChangeNotifier {
  CallController(
    this._api,
    this._openRoom,
    this._background, {
    this.retryDelay = const Duration(seconds: 2),
    this.closeTimeout = const Duration(seconds: 15),
  });

  static const rejoinAttempts = 5;

  final CallApi _api;
  final AudioRoom Function(AudioRoomCallbacks) _openRoom;
  final BackgroundCall _background;
  final Duration retryDelay, closeTimeout;

  CallPhase phase = CallPhase.idle;
  Call? call;
  CallNotice? notice;

  /// True only after the latest check reached the backend.
  bool online = false;
  bool weak = false, muted = false, speaker = false;
  DateTime? talkingSince;

  AudioRoom? _room;

  /// Rooms share the device's microphone and sound routing, so one must finish closing before the next opens.
  Future<void> _closed = Future.value();
  Timer? _timer;
  bool _disposed = false;

  /// Calls the user already left. The backend may not know yet, so keep telling it.
  final _left = <String>{};

  void start() {
    Future<void> tick() async {
      await refresh();
      if (!_disposed) _timer = Timer(const Duration(seconds: 1), tick);
    }

    unawaited(tick());
  }

  Future<void> refresh() async {
    final List<Call> calls;
    try {
      calls = await _api.list();
    } catch (_) {
      online = false;
      _changed();
      return;
    }
    online = true;
    // Forget a call only once the backend no longer lists it.
    _left.retainAll({for (final c in calls) c.id});
    for (final c in calls.where((c) => _left.contains(c.id))) {
      await _leave(c);
    }
    if (phase == CallPhase.idle || phase == CallPhase.incoming) {
      final next = calls.where((c) => !_left.contains(c.id)).firstOrNull;
      if (next != null && next.id != call?.id) notice = null;
      // These tell the user to press a button that is leaving the screen.
      if (next == null && notice != null && notice != CallNotice.lost) notice = CallNotice.ended;
      call = next;
      phase = next == null ? CallPhase.idle : CallPhase.incoming;
    } else if (call case final current? when weak && !calls.any((c) => c.id == current.id)) {
      // The SDK keeps retrying a room that is gone. Working audio is left alone: a restarted backend forgets calls.
      _finish(current, CallNotice.ended);
    }
    _changed();
  }

  Future<void> answer() async {
    final target = call;
    if (phase != CallPhase.incoming || target == null) return;
    phase = CallPhase.connecting;
    notice = null;
    muted = speaker = weak = false;
    _changed();
    try {
      await _join(target);
    } on CallGone {
      _finish(target, CallNotice.ended);
    } on _MicrophoneRefused {
      _backToIncoming(target, CallNotice.microphone);
    } catch (_) {
      _backToIncoming(target, CallNotice.failed);
    }
  }

  Future<void> decline() => _userLeaves();

  Future<void> hangUp() => _userLeaves();

  Future<void> setMuted(bool value) async {
    final room = _room;
    muted = value;
    _changed();
    try {
      await room?.setMuted(value);
    } catch (_) {
      if (_room != room || muted != value) return;
      // Unsure what the other side hears, so fall back to silence and show it.
      muted = true;
      _changed();
      await room?.setMuted(true).catchError((_) {});
    }
  }

  Future<void> setSpeaker(bool value) async {
    final room = _room;
    speaker = value;
    _changed();
    try {
      await room?.setSpeaker(value);
    } catch (_) {
      if (_room != room || speaker != value) return;
      speaker = !value;
      _changed();
    }
  }

  /// Returns without joining when the user leaves first.
  Future<void> _join(Call target, {bool rejoin = false}) async {
    late final AudioRoom room;
    room = _openRoom(
      AudioRoomCallbacks(
        onReconnecting: (value) {
          if (_room != room) return;
          weak = value;
          _changed();
        },
        onDisconnected: ({required replaced}) {
          if (_room != room) return;
          replaced ? _movedAway(target) : unawaited(_rejoin(target));
        },
      ),
    );
    _room = room;
    try {
      await _closed.timeout(closeTimeout, onTimeout: () {});
      if (_room != room) return;
      await room.setMuted(muted);
      // On a rejoin, learn that the call is over before opening the microphone again.
      RoomAccess? access = rejoin ? await _api.answer(target.id) : null;
      if (_room != room) return;
      try {
        await room.prepare();
      } catch (_) {
        throw const _MicrophoneRefused();
      }
      if (_room != room) return;
      // A rejoin may happen off screen, where Android refuses to start this, so it stays on from the first join.
      if (!rejoin) _bestEffort(_background.hold());
      access ??= await _api.answer(target.id);
      if (_room != room) return;
      await room.connect(access);
      if (_room != room) return;
      await setSpeaker(speaker); // a failure here must not end the call
    } catch (_) {
      if (_room != room) return; // the user already left, so the failure no longer matters
      _closeRoom();
      rethrow;
    }
    if (_room != room) return;
    phase = CallPhase.talking;
    talkingSince ??= DateTime.now();
    weak = false;
    _changed();
  }

  Future<void> _rejoin(Call target) async {
    _closeRoom();
    weak = true;
    _changed();
    for (var i = 0; i < rejoinAttempts; i++) {
      if (call?.id != target.id) return;
      try {
        return await _join(target, rejoin: true);
      } on CallGone {
        return _finish(target, CallNotice.ended);
      } catch (_) {
        await Future<void>.delayed(retryDelay);
      }
    }
    if (call?.id == target.id) await _userLeaves(CallNotice.lost);
  }

  /// The call goes on elsewhere. Taking it back must be the user's choice, or two devices would fight over it.
  void _movedAway(Call target) {
    _closeRoom();
    call = Call(id: target.id, callerPhone: target.callerPhone, active: true);
    talkingSince = null;
    weak = muted = speaker = false;
    _backToIncoming(target, CallNotice.moved);
  }

  Future<void> _userLeaves([CallNotice? reason]) async {
    final target = call;
    if (target == null) return;
    // Once answering has started the backend may already count the call as active.
    final answered = target.active || phase != CallPhase.incoming;
    _left.add(target.id);
    _finish(target, reason);
    await _leave(Call(id: target.id, callerPhone: null, active: answered));
  }

  Future<void> _leave(Call target) async {
    try {
      await (target.active ? _api.end(target.id) : _api.decline(target.id));
    } catch (_) {
      // refresh() sees the call again if the backend still holds it, and repeats this.
    }
  }

  void _finish(Call target, CallNotice? reason) {
    if (call?.id != target.id) return;
    _closeRoom();
    _bestEffort(_background.release());
    call = null;
    phase = CallPhase.idle;
    notice = reason;
    talkingSince = null;
    weak = muted = speaker = false;
    _changed();
  }

  void _backToIncoming(Call target, CallNotice reason) {
    if (call?.id != target.id) return;
    _bestEffort(_background.release());
    phase = CallPhase.incoming;
    notice = reason;
    _changed();
  }

  void _closeRoom() {
    final room = _room;
    _room = null;
    // Closing is best effort: the call must leave the screen even if it fails.
    if (room != null) _closed = Future.wait([_closed, room.close().catchError((_) {})]).then<void>((_) {});
  }

  /// Staying audible off screen must never cost the user the call itself.
  void _bestEffort(Future<void> step) => unawaited(step.catchError((_) {}));

  void _changed() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    call = null; // stops a pending rejoin
    _timer?.cancel();
    _closeRoom();
    _bestEffort(_background.release());
    super.dispose();
  }
}

class _MicrophoneRefused implements Exception {
  const _MicrophoneRefused();
}
