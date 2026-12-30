import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';

import 'audio_room.dart';
import 'background_call.dart';
import 'call_api.dart';
import 'dialer.dart';

enum CallPhase { idle, incoming, connecting, talking, helping }

enum CallNotice { microphone, failed, ended, lost, moved }

/// In-memory summary shown on D5 after leaving a help call (ADR-0004).
/// Never persisted or logged; cleared when D5 closes or a new call arrives.
class AfterCallSummary {
  const AfterCallSummary({
    this.callerNumber,
    this.duration,
    this.reasons = const [],
    this.trustedContactName,
  });

  final String? callerNumber;
  final String? duration;
  final List<String> reasons;
  final String? trustedContactName;
}

const _reasonLabels = {
  'impersonate_authority': 'อาจแอบอ้างเป็นเจ้าหน้าที่',
  'impersonate_relative': 'อาจแอบอ้างเป็นคนรู้จัก',
  'fear': 'ทำให้คุณตกใจกลัว',
  'urgency': 'เร่งให้ตัดสินใจ',
  'secrecy': 'ห้ามบอกคนอื่น',
  'isolation': 'ไม่ให้คุณปรึกษาใคร',
  'trust_building': 'ตีสนิทให้คุณไว้ใจ',
  'money_request': 'ขอให้โอนหรือจ่ายเงิน',
  'credential_request': 'ขอรหัสหรือข้อมูลส่วนตัว',
  'remote_access': 'ให้ติดตั้งแอปหรือกดลิงก์',
  'investment_offer': 'ชวนลงทุน',
};

/// Owns the one call on screen. It polls because push is not built yet.
class CallController extends ChangeNotifier {
  CallController(
    this._api,
    this._openRoom,
    this._background, {
    this.dialer = const AndroidDialer(),
    this.retryDelay = const Duration(seconds: 2),
    this.closeTimeout = const Duration(seconds: 15),
  });

  static const rejoinAttempts = 5;

  final CallApi _api;
  final AudioRoom Function(AudioRoomCallbacks) _openRoom;
  final BackgroundCall _background;

  /// Opens the phone's dialer. Only a tap of the user may reach it.
  final Dialer dialer;
  final Duration retryDelay, closeTimeout;

  CallPhase phase = CallPhase.idle;
  Call? call;
  CallNotice? notice;

  /// True only after the latest check reached the backend.
  bool online = false;
  bool weak = false, muted = false, speaker = false;
  DateTime? talkingSince;

  /// Codes behind the current risk. Empty when there are none, or they could not be read.
  List<String> tactics = const [];

  /// True from the moment the risk becomes serious until the user answers the warning.
  bool warning = false;
  bool changingAnalysis = false;

  /// Who the user can ask for help. Empty when none are known, and then the app offers no way to ask.
  List<Contact> contacts = const [];

  /// Latest protection status from GET /v1/protection. Null when unreadable or not fetched yet.
  Protection? protection;

  /// Trusted contacts shown on the home screen while idle.
  List<Contact> homeContacts = const [];

  /// The request for help, from the moment the user leaves the caller. Null while the backend has not answered.
  Help? help;

  /// The last request may or may not have reached the backend.
  bool helpUnreachable = false;

  /// In-memory summary for D5 after leaving a help call. Null outside D5.
  AfterCallSummary? afterCall;

  /// Non-null when opening the device dialer failed for that hotline number.
  String? dialerErrorNumber;

  String? _helpKey;
  Risk _warned = Risk.unknown;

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
    if (phase == CallPhase.helping) {
      final latest = calls.where((c) => c.id == call?.id).firstOrNull;
      if (latest != null) await _followHelp(latest);
    } else if (phase == CallPhase.idle || phase == CallPhase.incoming) {
      final next = calls.where((c) => !_left.contains(c.id)).firstOrNull;
      if (next != null && next.id != call?.id) {
        notice = null;
        afterCall = null;
        dialerErrorNumber = null;
      }
      // These tell the user to press a button that is leaving the screen.
      if (next == null && notice != null && notice != CallNotice.lost) notice = CallNotice.ended;
      call = next;
      phase = next == null ? CallPhase.idle : CallPhase.incoming;
    } else if (call case final current?) {
      final latest = calls.where((c) => c.id == current.id).firstOrNull;
      if (latest != null) {
        await _follow(latest);
      } else if (weak) {
        // The SDK keeps retrying a room that is gone. Working audio is left alone: a restarted backend forgets calls.
        _finish(current, CallNotice.ended);
      } else {
        // Nobody can say that the AI still listens. A warning that was given still holds.
        call = Call(
          id: current.id,
          callerPhone: current.callerPhone,
          active: true,
          analysis: current.analysis == Analysis.off ? Analysis.off : Analysis.unavailable,
          risk: _warned,
        );
      }
    }
    if (phase == CallPhase.idle) {
      await _loadHome();
    }
    _changed();
  }

  Future<void> _loadHome() async {
    try {
      protection = await _api.protection();
    } catch (_) {
      protection = null;
    }
    try {
      homeContacts = await _api.contacts();
    } catch (_) {
      homeContacts = const [];
    }
  }

  Future<Contact> createContact({
    required String name,
    required String relationship,
    required String phone,
  }) async {
    await _api.createContact(name: name, relationship: relationship, phone: phone);
    await _loadHome();
    _changed();
    return homeContacts.last;
  }

  Future<Contact> updateContact(String id, {String? name, String? relationship, String? phone}) async {
    final updated = await _api.updateContact(id, name: name, relationship: relationship, phone: phone);
    await _loadHome();
    _changed();
    return updated;
  }

  Future<void> deleteContact(String id) async {
    await _api.deleteContact(id);
    await _loadHome();
    _changed();
  }

  Future<void> reorderContacts(List<String> contactIds) async {
    homeContacts = await _api.reorderContacts(contactIds);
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

  Future<void> _follow(Call latest) async {
    call = latest;
    if (latest.risk.index >= Risk.high.index && latest.risk.index > _warned.index) {
      _warned = latest.risk;
      warning = true;
      _bestEffort(_background.warn(urgent: latest.risk == Risk.critical));
    }
    if (latest.risk.index < Risk.medium.index) {
      tactics = const [];
      return;
    }
    _changed(); // the warning does not wait for its reasons
    try {
      final found = await _api.tactics(latest.id);
      if (call?.id == latest.id) tactics = found;
    } catch (_) {
      // The level matters more than the reasons, and the next check asks again.
    }
  }

  /// The user taps a hotline. A phone that cannot open its dialer leaves the number on screen to dial by hand.
  Future<void> callHotline(String number) async {
    dialerErrorNumber = null;
    try {
      await dialer.dial(number);
    } catch (_) {
      // The number stays on screen.
      dialerErrorNumber = number;
    }
    _changed();
  }

  /// Closes D5 and clears its in-memory summary immediately (ADR-0004).
  void dismissAfterCall() {
    if (afterCall == null && dialerErrorNumber == null) return;
    afterCall = null;
    dialerErrorNumber = null;
    _changed();
  }

  bool get canGetHelp => contacts.isNotEmpty && phase == CallPhase.talking;

  String? get contactName {
    final id = help?.contactId;
    return (contacts.where((c) => c.id == id).firstOrNull ?? contacts.firstOrNull)?.name;
  }

  /// The user chooses to leave the caller for a trusted contact. The caller stops hearing the user at once,
  /// before the backend answers, and the user is never sent back to the caller by this app.
  Future<void> requestHelp() async {
    final target = call;
    final retrying = phase == CallPhase.helping && help?.status != HelpStatus.connected;
    if (target == null || !canGetHelp && !retrying) {
      return;
    }
    if (phase == CallPhase.talking) {
      phase = CallPhase.helping;
      help = null;
      talkingSince = null;
      weak = false;
      if (warning) _bestEffort(_background.calm());
      warning = false;
      _closeRoom();
    }
    // Repeating a request that may have arrived keeps its key. A refused one is a new request.
    _helpKey ??= _newKey();
    helpUnreachable = false;
    _changed();
    try {
      help = await _api.startHelp(target.id, _helpKey!);
      if (help!.status == HelpStatus.failed) _helpKey = null;
    } on CallGone {
      _finish(target, CallNotice.ended);
      return;
    } catch (_) {
      helpUnreachable = true;
    }
    _changed();
  }

  static String _newKey() {
    final random = Random.secure();
    return [for (var i = 0; i < 16; i++) random.nextInt(256).toRadixString(16).padLeft(2, '0')].join();
  }

  Future<void> _followHelp(Call latest) async {
    call = latest;
    final current = help;
    if (current == null || current.status == HelpStatus.failed) return; // a failed request is final
    try {
      help = await _api.help(current.id);
    } catch (_) {
      return; // asked again at the next check
    }
    if (help!.status == HelpStatus.failed) _helpKey = null;
    if (help!.status == HelpStatus.connected && _room == null && !_joiningHelp) await _joinContact(latest);
  }

  bool _joiningHelp = false;

  Future<void> _joinContact(Call target) async {
    _joiningHelp = true;
    try {
      await _join(target);
    } on CallGone {
      _finish(target, CallNotice.ended);
    } catch (_) {
      // The room closes itself. The next check tries again while the contact is there.
      _closeRoom();
    } finally {
      _joiningHelp = false;
    }
  }

  /// The user read the warning and goes on talking.
  void dismissWarning() {
    warning = false;
    _bestEffort(_background.calm());
    _changed();
  }

  Future<void> setAnalyzing(bool value) async {
    final target = call;
    if (target == null || changingAnalysis) return;
    changingAnalysis = true;
    _changed();
    try {
      await (value ? _api.startAnalysis(target.id) : _api.stopAnalysis(target.id));
    } catch (_) {
      // The state read below tells the user what is true now.
    }
    changingAnalysis = false;
    await refresh();
  }

  void _clearWarning() {
    if (warning) _bestEffort(_background.calm());
    warning = false;
    _warned = Risk.unknown;
    tactics = const [];
    contacts = const [];
    help = null;
    helpUnreachable = false;
    _helpKey = null;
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
    phase = help == null ? CallPhase.talking : CallPhase.helping;
    talkingSince ??= DateTime.now();
    weak = false;
    _changed();
    if (!rejoin && help == null) unawaited(_loadContacts(target));
  }

  Future<void> _loadContacts(Call target) async {
    try {
      final found = await _api.contacts();
      if (call?.id == target.id) {
        contacts = found;
        _changed();
      }
    } catch (_) {
      // Without them the app offers no help, and says nothing it cannot do.
    }
  }

  /// Help took the user away from the caller and no contact room is open yet. Rejoining then would go back to
  /// the caller, which is not a decision for a loop that only means to restore a lost connection.
  bool get _helpPending => phase == CallPhase.helping && help?.status != HelpStatus.connected;

  Future<void> _rejoin(Call target) async {
    _closeRoom();
    weak = true;
    _changed();
    for (var i = 0; i < rejoinAttempts; i++) {
      if (call?.id != target.id || _helpPending) return;
      try {
        return await _join(target, rejoin: true);
      } on CallGone {
        return _finish(target, CallNotice.ended);
      } catch (_) {
        await Future<void>.delayed(retryDelay);
      }
    }
    if (call?.id == target.id && !_helpPending) await _userLeaves(CallNotice.lost);
  }

  /// The call goes on elsewhere. Taking it back must be the user's choice, or two devices would fight over it.
  void _movedAway(Call target) {
    _closeRoom();
    call = Call(
      id: target.id,
      callerPhone: target.callerPhone,
      active: true,
      analysis: call?.analysis ?? Analysis.off,
      risk: call?.risk ?? Risk.unknown,
    );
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
    if (phase == CallPhase.helping) {
      afterCall = _buildAfterCallSummary(target);
      dialerErrorNumber = null;
    }
    _closeRoom();
    _bestEffort(_background.release());
    _clearWarning();
    call = null;
    phase = CallPhase.idle;
    notice = reason;
    talkingSince = null;
    weak = muted = speaker = false;
    _changed();
  }

  AfterCallSummary _buildAfterCallSummary(Call target) {
    final since = talkingSince;
    String? duration;
    if (since != null) {
      final totalSeconds = DateTime.now().difference(since).inSeconds;
      final minutes = (totalSeconds ~/ 60).toString().padLeft(2, '0');
      final seconds = (totalSeconds % 60).toString().padLeft(2, '0');
      duration = '$minutes:$seconds';
    }
    return AfterCallSummary(
      callerNumber: target.callerPhone,
      duration: duration,
      reasons: List.unmodifiable(tactics.map((t) => _reasonLabels[t]).nonNulls),
      trustedContactName: contactName,
    );
  }

  void _backToIncoming(Call target, CallNotice reason) {
    if (call?.id != target.id) return;
    _bestEffort(_background.release());
    _clearWarning();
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
    afterCall = null;
    dialerErrorNumber = null;
    _timer?.cancel();
    _closeRoom();
    _bestEffort(_background.release());
    super.dispose();
  }
}

class _MicrophoneRefused implements Exception {
  const _MicrophoneRefused();
}
