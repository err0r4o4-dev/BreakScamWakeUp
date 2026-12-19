import 'dart:async';

import 'package:breakscamwakeup/src/audio_room.dart';
import 'package:breakscamwakeup/src/call_api.dart';
import 'package:flutter_test/flutter_test.dart';

const access = RoomAccess('ws://room', 'room-token');

/// Holds any step until the test releases it, and tracks what the device and the caller would see.
class FakeEngine implements AudioEngine {
  final gates = <String, Completer<void>>{};
  final failures = <String>{};
  final log = <String>[];
  bool open = false, voice = false, inRoom = false, published = false, toldMuted = false, disposed = false;

  /// True if the caller could hear the user at any moment.
  bool leaked = false;
  bool get audible => open && voice && inRoom && published;

  Future<void> _step(String name, void Function() effect) async {
    log.add(name);
    await gates[name]?.future;
    if (failures.contains(name)) throw StateError(name);
    effect();
    leaked |= audible;
  }

  @override
  Future<void> openMicrophone() => _step('open', () => open = voice = true);
  @override
  Future<void> join(RoomAccess access) => _step('join', () => inRoom = true);
  @override
  Future<void> publish() => _step('publish', () => published = true);
  @override
  bool get connected => inRoom;
  @override
  void setVoice(bool on) {
    voice = on;
    leaked |= audible;
  }

  @override
  Future<void> setMuted(bool value) => _step('mute $value', () {
    if (!published || value == toldMuted) return; // like the SDK
    toldMuted = value;
    voice = !value;
  });
  @override
  Future<void> setSpeaker(bool value) async {}
  @override
  Future<void> stopMicrophone() => _step('stop', () => open = false);
  @override
  Future<void> leave() => _step('leave', () => inRoom = false);
  @override
  Future<void> dispose() => _step('dispose', () => disposed = true);
}

void main() {
  late FakeEngine engine;
  late SafeAudioRoom room;

  setUp(() {
    engine = FakeEngine();
    room = SafeAudioRoom(engine, stepTimeout: const Duration(milliseconds: 20));
  });

  Future<void> join() async {
    await room.prepare();
    await room.connect(access);
  }

  void expectReleased() {
    expect((engine.open, engine.inRoom, engine.disposed), (false, false, true));
  }

  test('joins with the voice on', () async {
    await join();
    expect(engine.audible, isTrue);
  });

  test('a mute during a slow unmute wins', () async {
    await join();
    await room.setMuted(true);
    final gate = engine.gates['mute false'] = Completer();
    final unmuting = room.setMuted(false);
    await pumpEventQueue();
    final muting = room.setMuted(true);
    expect(engine.voice, isFalse, reason: 'mute must not wait');
    await pumpEventQueue();
    gate.complete();
    await Future.wait([unmuting, muting]);
    expect((engine.voice, engine.toldMuted), (false, true));
  });

  test('an unmute during a slow mute wins', () async {
    await join();
    final gate = engine.gates['mute true'] = Completer();
    final muting = room.setMuted(true);
    await pumpEventQueue();
    final unmuting = room.setMuted(false);
    await pumpEventQueue();
    gate.complete();
    await Future.wait([muting, unmuting]);
    expect((engine.voice, engine.toldMuted), (true, false));
  });

  test('joining while muted never sends the voice', () async {
    await room.setMuted(true);
    await join();
    expect(engine.leaked, isFalse);
    expect(engine.toldMuted, isTrue);
  });

  test('an unmute before joining restores the voice', () async {
    await room.setMuted(true);
    await room.prepare();
    await room.setMuted(true);
    await room.setMuted(false);
    await room.connect(access);
    expect(engine.audible, isTrue);
  });

  for (final startMuted in [true, false]) {
    test('an unmute while publishing is heard, ${startMuted ? 'joined muted' : 'muted meanwhile'}', () async {
      if (startMuted) await room.setMuted(true);
      await room.prepare();
      final gate = engine.gates['publish'] = Completer();
      final joining = room.connect(access);
      await pumpEventQueue();
      final taps = [if (!startMuted) room.setMuted(true), room.setMuted(false)];
      gate.complete();
      await Future.wait([joining, ...taps]);
      expect((engine.audible, engine.toldMuted), (true, false));
    });
  }

  test('a mute while joining is kept', () async {
    await room.prepare();
    final gate = engine.gates['join'] = Completer();
    final joining = room.connect(access);
    await pumpEventQueue();
    unawaited(room.setMuted(true));
    gate.complete();
    await joining;
    expect(engine.leaked, isFalse);
  });

  test('a mute cuts the voice at once, even while something slow is running', () async {
    await room.prepare();
    final gate = engine.gates['publish'] = Completer();
    final joining = room.connect(access);
    await pumpEventQueue();
    expect(engine.voice, isTrue);
    final muting = room.setMuted(true);
    expect(engine.voice, isFalse);
    gate.complete();
    await Future.wait([joining, muting]);
    expect(engine.leaked, isFalse);
  });

  for (final step in ['open', 'join', 'publish']) {
    test('closing during "$step" releases everything once it finishes', () async {
      final gate = engine.gates[step] = Completer();
      final joining = expectLater(join(), throwsStateError);
      await pumpEventQueue();
      final closing = room.close();
      await pumpEventQueue();
      gate.complete();
      await joining;
      await closing;
      expectReleased();
      expect(engine.leaked, isFalse);
      if (step != 'publish') expect(engine.log, isNot(contains('publish')));
    });
  }

  test('closing during a slow unmute leaves the microphone closed', () async {
    await join();
    await room.setMuted(true);
    final gate = engine.gates['mute false'] = Completer();
    final unmuting = room.setMuted(false);
    await pumpEventQueue();
    final closing = room.close();
    gate.complete();
    await unmuting;
    await closing;
    expectReleased();
  });

  test('a microphone that fails or hangs on stop does not keep the user in the room', () async {
    await join();
    engine.failures.add('stop');
    await room.close();
    expect((engine.inRoom, engine.voice), (false, false));

    engine = FakeEngine();
    room = SafeAudioRoom(engine, stepTimeout: const Duration(milliseconds: 20));
    await join();
    engine.gates['stop'] = Completer();
    await room.close();
    expect((engine.inRoom, engine.voice), (false, false));
  });

  test('nothing runs after close', () async {
    await join();
    await room.close();
    final before = engine.log.length;
    await room.setMuted(false);
    await room.close();
    await expectLater(room.connect(access), throwsStateError);
    expect(engine.log, hasLength(before));
  });
}
