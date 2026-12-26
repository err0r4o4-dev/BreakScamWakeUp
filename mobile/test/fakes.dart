import 'dart:async';

import 'package:breakscamwakeup/src/audio_room.dart';
import 'package:breakscamwakeup/src/background_call.dart';
import 'package:breakscamwakeup/src/call_api.dart';
import 'package:breakscamwakeup/src/dialer.dart';

const ringing = Call(id: 'call-1', callerPhone: '02-XXX-XXXX', active: false);
const active = Call(id: 'call-1', callerPhone: '02-XXX-XXXX', active: true);

Call analyzed(Risk risk, [Analysis analysis = Analysis.active]) =>
    Call(id: 'call-1', callerPhone: '02-XXX-XXXX', active: true, analysis: analysis, risk: risk);

class FakeApi implements CallApi {
  List<Call> calls = [];
  final log = <String>[];
  Object? listError, answerError, declineError, endError;
  Completer<void>? answerGate, listGate;
  Object? analysisError, tacticsError;
  List<String> reasons = [];

  Protection protectionState = const Protection(
    status: ProtectionStatus.setupIncomplete,
    issues: ['forwarding_unverified', 'no_trusted_contact'],
  );
  Object? protectionError, contactError, contactsReadError;
  Completer<void>? protectionGate, contactGate;
  int protectionCalls = 0, contactsCalls = 0;
  List<Contact> contactList = [];
  Help helpState = const Help(id: 'help-1', status: HelpStatus.calling, contactId: 'c-1');
  Object? helpStartError, helpReadError;
  Completer<void>? helpGate;

  /// What the room looked like when the request for help arrived.
  bool Function()? onStartHelp;
  bool? leftCallerFirst;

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

  @override
  Future<void> startAnalysis(String id) async {
    log.add('start $id');
    if (analysisError case final e?) throw e;
  }

  @override
  Future<void> stopAnalysis(String id) async {
    log.add('stop $id');
    if (analysisError case final e?) throw e;
  }

  @override
  Future<Protection> protection() async {
    protectionCalls++;
    if (protectionGate case final gate?) await gate.future;
    if (protectionError case final e?) throw e;
    return protectionState;
  }

  @override
  Future<List<Contact>> contacts() async {
    contactsCalls++;
    if (contactGate case final gate?) await gate.future;
    if (contactsReadError case final e?) throw e;
    if (contactError case final e?) throw e;
    return contactList;
  }

  @override
  Future<Contact> createContact({
    required String name,
    required String relationship,
    required String phone,
  }) async {
    log.add('createContact $name');
    await contactGate?.future;
    if (contactError case final e?) throw e;
    if (contactList.any((c) => c.phone == phone)) throw const ContactConflict();
    final created = Contact(
      id: 'c-${contactList.length + 1}',
      name: name,
      relationship: relationship,
      phone: phone,
      priority: contactList.length + 1,
    );
    contactList = [...contactList, created];
    return created;
  }

  @override
  Future<Contact> updateContact(String id, {String? name, String? relationship, String? phone}) async {
    log.add('updateContact $id');
    if (contactError case final e?) throw e;
    final index = contactList.indexWhere((c) => c.id == id);
    if (index == -1) throw const ContactNotFound();
    if (phone != null && contactList.any((c) => c.id != id && c.phone == phone)) {
      throw const ContactConflict();
    }
    final old = contactList[index];
    final updated = Contact(
      id: old.id,
      name: name ?? old.name,
      relationship: relationship ?? old.relationship,
      phone: phone ?? old.phone,
      priority: old.priority,
    );
    contactList = [for (var i = 0; i < contactList.length; i++) i == index ? updated : contactList[i]];
    return updated;
  }

  @override
  Future<void> deleteContact(String id) async {
    log.add('deleteContact $id');
    if (contactError case final e?) throw e;
    final index = contactList.indexWhere((c) => c.id == id);
    if (index == -1) throw const ContactNotFound();
    final remaining = [
      for (var i = 0; i < contactList.length; i++)
        if (i != index) contactList[i],
    ];
    contactList = [
      for (var i = 0; i < remaining.length; i++)
        Contact(
          id: remaining[i].id,
          name: remaining[i].name,
          relationship: remaining[i].relationship,
          phone: remaining[i].phone,
          priority: i + 1,
        ),
    ];
  }

  @override
  Future<List<Contact>> reorderContacts(List<String> contactIds) async {
    log.add('reorderContacts ${contactIds.join(',')}');
    if (contactError case final e?) throw e;
    final byId = {for (final c in contactList) c.id: c};
    if (contactIds.length != byId.length || contactIds.toSet().length != byId.length) {
      throw const ContactInvalid();
    }
    contactList = [
      for (var i = 0; i < contactIds.length; i++)
        if (byId[contactIds[i]] case final c?)
          Contact(id: c.id, name: c.name, relationship: c.relationship, phone: c.phone, priority: i + 1),
    ];
    return contactList;
  }

  @override
  Future<Help> startHelp(String id, String key, {String? contactId}) async {
    log.add('help $id $key');
    leftCallerFirst = onStartHelp?.call();
    await helpGate?.future;
    if (helpStartError case final e?) throw e;
    return helpState;
  }

  @override
  Future<Help> help(String id) async {
    if (helpReadError case final e?) throw e;
    return helpState;
  }

  @override
  Future<List<String>> tactics(String id) async {
    if (tacticsError case final e?) throw e;
    return reasons;
  }
}

class FakeDialer implements Dialer {
  /// What the user asked the phone to dial, in order.
  final numbers = <String>[];
  Object? error;

  @override
  Future<void> dial(String number) async {
    numbers.add(number);
    if (error case final e?) throw e;
  }
}

class FakeBackground implements BackgroundCall {
  Object? error;
  bool held = false;
  int holds = 0;

  /// One entry per warning, true when urgent.
  final warnings = <bool>[];
  bool vibrating = false;

  @override
  Future<void> hold() async {
    holds++;
    if (error case final e?) throw e;
    held = true;
  }

  @override
  Future<void> release() async {
    held = vibrating = false;
    if (error case final e?) throw e;
  }

  @override
  Future<void> warn({required bool urgent}) async {
    if (error case final e?) throw e;
    warnings.add(urgent);
    vibrating = true;
  }

  @override
  Future<void> calm() async {
    if (error case final e?) throw e;
    vibrating = false;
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
