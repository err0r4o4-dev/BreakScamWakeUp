import 'dart:async';

import 'package:breakscamwakeup/src/audio_room.dart';
import 'package:breakscamwakeup/src/background_call.dart';
import 'package:breakscamwakeup/src/call_api.dart';

const ringing = Call(id: 'call-1', callerPhone: '02-XXX-XXXX', active: false);
const active = Call(id: 'call-1', callerPhone: '02-XXX-XXXX', active: true);

class FakeApi implements CallApi {
  List<Call> calls = [];
  final log = <String>[];
  Object? listError, answerError, declineError, endError;
  Completer<void>? answerGate, listGate;

  @override
  Future<List<Call>> list() async {
    final result = calls;
    await listGate?.future;
    if (listError case final e?) throw e;
    return result;
  }

  @override
  Future<RoomAccess> answer(String id) async {
    log.add('answer $id');
    await answerGate?.future;
    if (answerError case final e?) throw e;
    return const RoomAccess('ws://room', 'room-token');
  }

  @override
  Future<void> decline(String id) async {
    log.add('decline $id');
    if (declineError case final e?) throw e;
  }

  @override
  Future<void> end(String id) async {
    log.add('end $id');
    if (endError case final e?) throw e;
  }
}

class FakeBackground implements BackgroundCall {
  Object? error;
  bool held = false;
  int holds = 0;

  @override
  Future<void> hold() async {
    holds++;
    if (error case final e?) throw e;
    held = true;
  }

  @override
  Future<void> release() async {
    held = false;
    if (error case final e?) throw e;
  }
}

class FakeRoom implements AudioRoom {
  FakeRoom(this.callbacks);

  final AudioRoomCallbacks callbacks;
  Object? prepareError, connectError, mutedError, speakerError;
  Completer<void>? closeGate, connectGate;
  bool prepared = false, connected = false, closed = false, muted = false, speaker = false;

  @override
  Future<void> prepare() async {
    if (prepareError case final e?) throw e;
    prepared = true;
  }

  @override
  Future<void> connect(RoomAccess access) async {
    await connectGate?.future;
    if (connectError case final e?) throw e;
    connected = true;
  }

  @override
  Future<void> setMuted(bool value) async {
    muted = value;
    if (mutedError case final e? when !value && connected) throw e;
  }

  @override
  Future<void> setSpeaker(bool value) async {
    if (speakerError case final e?) throw e;
    speaker = value;
  }

  @override
  Future<void> close() async {
    closed = true;
    await closeGate?.future;
  }
}
