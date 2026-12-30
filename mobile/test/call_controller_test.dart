import 'dart:async';

import 'package:breakscamwakeup/src/call_api.dart';
import 'package:breakscamwakeup/src/call_controller.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fakes.dart';

void main() {
  late FakeApi api;
  late List<FakeRoom> rooms;
  late FakeBackground background;
  late CallController c;
  Object? prepareError, connectError;

  setUp(() {
    api = FakeApi();
    rooms = [];
    background = FakeBackground();
    prepareError = connectError = null;
    c = CallController(
      api,
      (callbacks) {
        final room = FakeRoom(callbacks)
          ..prepareError = prepareError
          ..connectError = connectError;
        rooms.add(room);
        return room;
      },
      background,
      retryDelay: Duration.zero,
    );
  });

  Future<void> ring() async {
    api.calls = [ringing];
    await c.refresh();
  }

  Future<void> talk() async {
    await ring();
    await c.answer();
    api.calls = [active];
  }

  test('a ringing call is shown, then removed when the caller gives up', () async {
    await ring();
    expect(c.phase, CallPhase.incoming);
    expect(c.call, ringing);
    api.calls = [];
    await c.refresh();
    expect(c.phase, CallPhase.idle);
  });

  test('an unreachable backend is never shown as ready', () async {
    expect(c.online, isFalse);
    await c.refresh();
    expect(c.online, isTrue);
    api.listError = Exception('offline');
    await c.refresh();
    expect(c.online, isFalse);
  });

  test('answer joins the room', () async {
    await talk();
    expect(c.phase, CallPhase.talking);
    expect(rooms.single.connected, isTrue);
  });

  test('a refused microphone does not answer the call', () async {
    prepareError = Exception('denied');
    await ring();
    await c.answer();
    expect(api.log, isEmpty);
    expect(c.phase, CallPhase.incoming);
    expect(c.notice, CallNotice.microphone);
    expect(rooms.single.closed, isTrue);
  });

  test('answering a call that just finished returns to idle', () async {
    api.answerError = const CallGone();
    await ring();
    await c.answer();
    expect(c.phase, CallPhase.idle);
    expect(c.notice, CallNotice.ended);
    expect(rooms.single.closed, isTrue);
  });

  test('a failed answer can be tried again', () async {
    api.answerError = Exception('offline');
    await ring();
    await c.answer();
    expect(c.phase, CallPhase.incoming);
    expect(c.notice, CallNotice.failed);
    api.answerError = null;
    await c.answer();
    expect(c.phase, CallPhase.talking);
    expect(c.notice, isNull);
  });

  test('two taps answer once', () async {
    await ring();
    await Future.wait([c.answer(), c.answer()]);
    expect(api.log, ['answer call-1']);
  });

  test('hanging up while connecting never joins the room', () async {
    api.answerGate = Completer();
    await ring();
    final answering = c.answer();
    await pumpEventQueue();
    expect(c.phase, CallPhase.connecting);
    await c.hangUp();
    api.answerGate!.complete();
    await answering;
    expect(rooms.single.connected, isFalse);
    expect(rooms.single.closed, isTrue);
    expect(c.phase, CallPhase.idle);
    expect(api.log, contains('end call-1'));
  });

  test('hang up leaves the room even when the backend fails, and retries the end', () async {
    await talk();
    api.endError = Exception('offline');
    await c.hangUp();
    expect(rooms.single.closed, isTrue);
    expect(c.phase, CallPhase.idle);
    api.endError = null;
    await c.refresh();
    expect(c.phase, CallPhase.idle);
    expect(api.log.where((e) => e == 'end call-1'), hasLength(2));
  });

  test('a failed decline stays off the screen and is retried', () async {
    api.declineError = Exception('offline');
    await ring();
    await c.decline();
    expect(c.phase, CallPhase.idle);
    api.declineError = null;
    await c.refresh();
    expect(c.phase, CallPhase.idle);
    expect(api.log, ['decline call-1', 'decline call-1']);
  });

  test('a list that started before hang up cannot bring the call back', () async {
    await ring();
    api.listGate = Completer();
    final stale = c.refresh();
    await c.decline();
    api.listGate!.complete();
    await stale;
    expect(c.phase, CallPhase.idle);
  });

  test('losing the room rejoins while the call is still active', () async {
    await talk();
    await c.setMuted(true);
    rooms.single.callbacks.onDisconnected(replaced: false);
    await pumpEventQueue();
    expect(c.phase, CallPhase.talking);
    expect(rooms, hasLength(2));
    expect(rooms.last.connected, isTrue);
    expect(rooms.last.muted, isTrue, reason: 'mute must survive a rejoin');
  });

  test('losing the room ends the call when the backend says it is over', () async {
    await talk();
    api.answerError = const CallGone();
    rooms.single.callbacks.onDisconnected(replaced: false);
    await pumpEventQueue();
    expect(c.phase, CallPhase.idle);
    expect(c.notice, CallNotice.ended);
  });

  test('rejoining stops after a few failures', () async {
    await talk();
    api.answerError = Exception('offline');
    rooms.single.callbacks.onDisconnected(replaced: false);
    await pumpEventQueue(times: 100);
    expect(c.phase, CallPhase.idle);
    expect(c.notice, CallNotice.lost);
    expect(api.log.where((e) => e == 'answer call-1'), hasLength(1 + CallController.rejoinAttempts));
  });

  test('a backend outage does not drop the conversation', () async {
    await talk();
    api.listError = Exception('offline');
    await c.refresh();
    expect(c.phase, CallPhase.talking);
    expect(rooms.single.closed, isFalse);
  });

  test('an active call found at start waits for the user before opening the microphone', () async {
    api.calls = [active];
    await c.refresh();
    expect(c.phase, CallPhase.incoming);
    expect(rooms, isEmpty);
    await c.decline();
    expect(api.log, ['end call-1']);
  });

  test('a weak connection is shown until it recovers', () async {
    await talk();
    rooms.single.callbacks.onReconnecting(true);
    expect(c.weak, isTrue);
    rooms.single.callbacks.onReconnecting(false);
    expect(c.weak, isFalse);
  });

  test('a call that finished while the connection is down ends on screen', () async {
    await talk();
    rooms.single.callbacks.onReconnecting(true);
    api.calls = [];
    await c.refresh();
    expect(c.phase, CallPhase.idle);
    expect(c.notice, CallNotice.ended);
    expect(rooms.single.closed, isTrue);
  });

  test('a backend that lost the call does not cut a working conversation', () async {
    await talk();
    api.calls = [];
    await c.refresh();
    expect(c.phase, CallPhase.talking);
    expect(rooms.single.closed, isFalse);
  });

  test('the call is kept in the background until the user hangs up', () async {
    await ring();
    expect(background.held, isFalse);
    await c.answer();
    expect(background.held, isTrue);
    await c.hangUp();
    expect(background.held, isFalse);
  });

  test('a refused microphone never starts the background call', () async {
    prepareError = Exception('denied');
    await ring();
    await c.answer();
    expect(background.holds, 0);
  });

  test('a failed join stops the background call', () async {
    connectError = Exception('network');
    await ring();
    await c.answer();
    expect((background.holds, background.held), (1, false));
  });

  test('a rejoin keeps the background call, because Android may refuse to start it again', () async {
    await talk();
    rooms.single.callbacks.onDisconnected(replaced: false);
    expect(background.held, isTrue);
    await pumpEventQueue();
    expect(rooms, hasLength(2));
    expect((background.holds, background.held), (1, true));
  });

  test('the background call stops when the call ends or moves to another device', () async {
    await talk();
    rooms.single.callbacks.onDisconnected(replaced: true);
    await pumpEventQueue();
    expect(background.held, isFalse);
    await c.answer();
    expect(background.held, isTrue);
    api.answerError = const CallGone();
    rooms.last.callbacks.onDisconnected(replaced: false);
    await pumpEventQueue();
    expect((c.phase, background.held), (CallPhase.idle, false));
  });

  test('a background call that fails to start does not drop the call', () async {
    background.error = Exception('platform');
    await talk();
    expect(c.phase, CallPhase.talking);
    await c.hangUp();
    expect(c.phase, CallPhase.idle);
  });

  test('a call taken over by another device is not taken back by itself', () async {
    await talk();
    rooms.single.callbacks.onDisconnected(replaced: true);
    await pumpEventQueue();
    await c.refresh();
    expect(rooms, hasLength(1));
    expect(rooms.single.closed, isTrue);
    expect(c.phase, CallPhase.incoming);
    expect(c.notice, CallNotice.moved);
    expect(api.log, ['answer call-1'], reason: 'the other device is still talking');
  });

  test('a rejoin does not open the microphone for a finished call', () async {
    await talk();
    api.answerError = const CallGone();
    rooms.single.callbacks.onDisconnected(replaced: false);
    await pumpEventQueue();
    expect(rooms, hasLength(2));
    expect(rooms.last.prepared, isFalse);
  });

  test('dispose stops a pending rejoin', () async {
    await talk();
    api.answerError = Exception('offline');
    rooms.single.callbacks.onDisconnected(replaced: false);
    c.dispose();
    await pumpEventQueue(times: 100);
    expect(rooms.every((r) => r.closed), isTrue);
    expect(rooms.length, lessThanOrEqualTo(2));
  });

  test('a call that moved away can be taken back or ended by the user', () async {
    await talk();
    rooms.single.callbacks.onDisconnected(replaced: true);
    await c.refresh();
    await c.answer();
    expect(c.phase, CallPhase.talking);
    rooms.last.callbacks.onDisconnected(replaced: true);
    await c.decline();
    expect(api.log.last, 'end call-1');
  });

  test('being replaced while joining does not start a fight', () async {
    await ring();
    final gate = Completer<void>();
    final answering = c.answer();
    rooms.single.connectGate = gate;
    await pumpEventQueue();
    rooms.single.callbacks.onDisconnected(replaced: true);
    rooms.single.connectError = Exception('closed');
    gate.complete();
    await answering;
    expect(c.notice, CallNotice.moved);
    expect(rooms, hasLength(1));
    expect(api.log, ['answer call-1']);
  });

  test('a notice about a button goes away with the button', () async {
    await talk();
    rooms.single.callbacks.onDisconnected(replaced: true);
    api.calls = [];
    await c.refresh();
    expect((c.phase, c.notice), (CallPhase.idle, CallNotice.ended));
  });

  test('the next call waits until the last room has closed', () async {
    await talk();
    final gate = rooms.single.closeGate = Completer();
    await c.hangUp();
    api.calls = [const Call(id: 'call-2', callerPhone: null, active: false)];
    await c.refresh();
    final answering = c.answer();
    await pumpEventQueue();
    expect(rooms.last.prepared, isFalse);
    gate.complete();
    await answering;
    expect(c.phase, CallPhase.talking);
  });

  test('a room that never closes does not block the next call forever', () async {
    c = CallController(
      api,
      (callbacks) {
        final room = FakeRoom(callbacks)..closeGate = Completer();
        rooms.add(room);
        return room;
      },
      background,
      closeTimeout: const Duration(milliseconds: 10),
    );
    await talk();
    await c.hangUp();
    api.calls = [const Call(id: 'call-2', callerPhone: null, active: false)];
    await c.refresh();
    await c.answer();
    expect(c.phase, CallPhase.talking);
  });

  test('a failed unmute or speaker change is shown truthfully and keeps the call', () async {
    await talk();
    rooms.single
      ..mutedError = Exception('platform')
      ..speakerError = Exception('platform');
    await c.setMuted(true);
    await c.setMuted(false);
    await c.setSpeaker(true);
    expect((c.muted, rooms.single.muted, c.speaker), (true, true, false));
    expect(c.phase, CallPhase.talking);
  });

  group('analysis', () {
    Future<void> see(Risk risk, [Analysis analysis = Analysis.active]) async {
      api.calls = [analyzed(risk, analysis)];
      await c.refresh();
    }

    test('starts and stops only when the user asks', () async {
      await talk();
      await c.refresh();
      expect(api.log, ['answer call-1']);
      await c.setAnalyzing(true);
      await c.setAnalyzing(false);
      expect(api.log, ['answer call-1', 'start call-1', 'stop call-1']);
    });

    test('a failure to start leaves the call alone', () async {
      await talk();
      api.analysisError = Exception('down');
      api.calls = [analyzed(Risk.unknown, Analysis.unavailable)];
      await c.setAnalyzing(true);
      expect(c.phase, CallPhase.talking);
      expect(c.changingAnalysis, isFalse);
      expect(c.call!.analysis, Analysis.unavailable);
      expect(rooms.single.closed, isFalse);
    });

    test('warns once per level, and again only when the risk rises', () async {
      await talk();
      api.reasons = ['fear'];
      await see(Risk.medium);
      expect((c.warning, c.tactics, background.warnings.length), (false, api.reasons, 0));
      await see(Risk.high);
      await see(Risk.high);
      expect(c.warning, isTrue);
      expect(background.warnings, [false]);
      c.dismissWarning();
      await see(Risk.high);
      expect((c.warning, background.vibrating), (false, false));
      await see(Risk.critical);
      expect((c.warning, background.vibrating), (true, true));
      expect(background.warnings, [false, true]);
    });

    test('hanging up ends the warning, and the next call can warn again', () async {
      await talk();
      api.reasons = ['fear'];
      await see(Risk.critical);
      await c.hangUp();
      expect((c.warning, background.vibrating), (false, false));
      expect(c.tactics, isEmpty);
      api.calls = [const Call(id: 'call-2', callerPhone: null, active: false)];
      await c.refresh();
      await c.answer();
      api.calls = [const Call(id: 'call-2', callerPhone: null, active: true, risk: Risk.high)];
      await c.refresh();
      expect(c.warning, isTrue);
    });

    test('warns even when the reasons or the vibration fail', () async {
      await talk();
      api.tacticsError = background.error = Exception('x');
      await see(Risk.high);
      expect(c.warning, isTrue);
      expect(c.tactics, isEmpty);
    });

    test('a backend that forgot the call cannot vouch for the analysis', () async {
      await talk();
      await see(Risk.low);
      api.calls = [];
      await c.refresh();
      expect(
        (c.phase, c.call!.analysis, c.call!.risk),
        (CallPhase.talking, Analysis.unavailable, Risk.unknown),
      );
      await see(Risk.high);
      api.calls = [];
      await c.refresh();
      expect((c.warning, c.call!.risk), (true, Risk.high));
    });
  });
  group('help', () {
    const mother = Contact(id: 'c-1', name: 'ลูก');
    Future<void> critical() async {
      api.contactList = [mother];
      await talk();
      api.calls = [analyzed(Risk.critical)];
      await c.refresh();
    }

    Future<void> see(HelpStatus status) async {
      api.helpState = Help(id: 'help-1', status: status, contactId: 'c-1');
      await c.refresh();
    }

    test('the user leaves the caller before the backend is even asked', () async {
      await critical();
      api.onStartHelp = () => rooms.single.closed;
      await c.requestHelp();
      expect(api.leftCallerFirst, isTrue);
      expect(c.phase, CallPhase.helping);
      expect(c.contactName, 'ลูก');
      expect(c.warning, isFalse);
      expect(background.vibrating, isFalse);
    });

    test('there is nobody to call without a trusted contact', () async {
      await talk();
      expect(c.canGetHelp, isFalse);
      await c.requestHelp();
      expect((c.phase, rooms.single.closed), (CallPhase.talking, false));
      expect(api.log, ['answer call-1']);
    });

    test('the user joins the contact only once the contact accepted', () async {
      await critical();
      await c.requestHelp();
      for (final status in [HelpStatus.calling, HelpStatus.briefing]) {
        await see(status);
        expect(rooms.length, 1, reason: '$status');
        expect(c.help!.status, status);
      }
      await see(HelpStatus.connected);
      expect(rooms.length, 2);
      expect((rooms.last.connected, c.phase, c.talkingSince != null), (true, CallPhase.helping, true));
      expect(api.log.last, 'answer call-1');
      await see(HelpStatus.connected);
      expect(rooms.length, 2, reason: 'one room for one contact');
    });

    test('a failed request for help is shown, and the user is not sent back to the caller', () async {
      await critical();
      await c.requestHelp();
      await see(HelpStatus.failed);
      expect((c.phase, c.help!.status), (CallPhase.helping, HelpStatus.failed));
      expect(rooms.length, 1);
      final first = api.log.last;
      await c.requestHelp();
      expect(api.log.last, isNot(first), reason: 'a request the backend refused is a new request');
      await c.hangUp();
      expect(c.phase, CallPhase.idle);
      expect(api.log.last, 'end call-1');
    });

    test('a request that may have arrived is repeated with the same key', () async {
      await critical();
      api.helpStartError = Exception('timeout');
      await c.requestHelp();
      expect((c.phase, c.helpUnreachable), (CallPhase.helping, true));
      expect(c.help, isNull);
      final first = api.log.last;
      api.helpStartError = null;
      await c.requestHelp();
      expect(api.log.last, first);
      expect((c.help!.id, c.helpUnreachable), ('help-1', false));
    });

    test('a call that already ended when help was asked returns to idle', () async {
      await critical();
      api.helpStartError = const CallGone();
      await c.requestHelp();
      expect((c.phase, c.notice), (CallPhase.idle, CallNotice.ended));
    });

    test('losing the contact room never rejoins the caller', () async {
      await critical();
      await c.requestHelp();
      await see(HelpStatus.connected);
      api.answerError = const CallGone();
      rooms.last.callbacks.onDisconnected(replaced: false);
      await Future<void>.delayed(Duration.zero);
      expect(c.phase, CallPhase.idle);
    });

    test('a rejoin that was waiting to retry gives way to help', () async {
      final slow = CallController(
        api,
        (callbacks) {
          final room = FakeRoom(callbacks);
          rooms.add(room);
          return room;
        },
        background,
        retryDelay: const Duration(milliseconds: 50),
      );
      addTearDown(slow.dispose);
      api.contactList = [mother];
      api.calls = [ringing];
      await slow.refresh();
      await slow.answer();
      api.calls = [analyzed(Risk.critical)];
      await slow.refresh();
      api.answerError = Exception('offline');
      rooms.last.callbacks.onDisconnected(replaced: false); // starts a rejoin, whose first try fails at once
      await Future<void>.delayed(const Duration(milliseconds: 10));
      await slow.requestHelp();
      await Future<void>.delayed(const Duration(milliseconds: 400)); // longer than all the rejoin tries
      expect(slow.phase, CallPhase.helping, reason: 'the rejoin must not end the call that help is about');
      expect(api.log.where((l) => l.startsWith('answer')).length, lessThanOrEqualTo(2));
      expect(api.log.where((l) => l.startsWith('end')), isEmpty);
    });

    test('the warning does not return while help is on its way', () async {
      await critical();
      await c.requestHelp();
      api.calls = [analyzed(Risk.critical, Analysis.stopped)];
      await c.refresh();
      expect((c.warning, background.vibrating), (false, false));
    });

    test('leaving a help call stores an in-memory summary for D5 and clears it on dismiss', () async {
      api.reasons = ['money_request', 'fear'];
      await critical();
      await c.refresh(); // fetches tactics
      await c.requestHelp();
      await see(HelpStatus.connected);
      await c.hangUp();

      expect(c.phase, CallPhase.idle);
      expect(c.afterCall, isNotNull);
      expect(c.afterCall!.callerNumber, '02-XXX-XXXX');
      expect(c.afterCall!.trustedContactName, 'ลูก');
      expect(c.afterCall!.reasons, ['ขอให้โอนหรือจ่ายเงิน', 'ทำให้คุณตกใจกลัว']);
      expect(c.afterCall!.duration, isNotNull);

      c.dismissAfterCall();
      expect(c.afterCall, isNull);
    });

    test('call ending on its own during help also stores the D5 summary', () async {
      await critical();
      api.helpStartError = const CallGone();
      await c.requestHelp();

      expect(c.phase, CallPhase.idle);
      expect(c.afterCall, isNotNull);
      expect(c.afterCall!.callerNumber, '02-XXX-XXXX');
      expect(c.afterCall!.trustedContactName, 'ลูก');
    });

    test('leaving after help failed also stores the D5 summary', () async {
      await critical();
      await c.requestHelp();
      await see(HelpStatus.failed);
      await c.hangUp();

      expect(c.phase, CallPhase.idle);
      expect(c.afterCall, isNotNull);
      expect(c.afterCall!.callerNumber, '02-XXX-XXXX');
      expect(c.afterCall!.duration, isNull);
    });

    test('leaving a normal call does not create a D5 summary', () async {
      await talk();
      await c.hangUp();
      expect(c.phase, CallPhase.idle);
      expect(c.afterCall, isNull);
    });

    test('a new incoming call clears the D5 summary immediately', () async {
      await critical();
      await c.requestHelp();
      await c.hangUp();
      expect(c.afterCall, isNotNull);

      api.calls = [const Call(id: 'call-2', callerPhone: '08-XXX-XXXX', active: false)];
      await c.refresh();

      expect(c.phase, CallPhase.incoming);
      expect(c.afterCall, isNull);
    });

    test('callHotline records the failed number when the dialer cannot open', () async {
      final dialer = FakeDialer()..error = Exception('no dialer');
      c = CallController(api, FakeRoom.new, background, dialer: dialer);
      await c.callHotline('1441');
      expect(c.dialerErrorNumber, '1441');

      dialer.error = null;
      await c.callHotline('1441');
      expect(c.dialerErrorNumber, isNull);
    });
  });
}
