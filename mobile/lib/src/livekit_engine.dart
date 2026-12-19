import 'package:flutter/services.dart';
import 'package:livekit_client/livekit_client.dart';

import 'audio_room.dart';
import 'call_api.dart';

AudioRoom openLiveKitRoom(AudioRoomCallbacks callbacks) => SafeAudioRoom(LiveKitEngine(callbacks));

/// Use through [SafeAudioRoom] only: the SDK does not keep overlapping calls in order.
class LiveKitEngine implements AudioEngine {
  LiveKitEngine(AudioRoomCallbacks callbacks) {
    _listener
      ..on<RoomReconnectingEvent>((_) => callbacks.onReconnecting(true))
      ..on<RoomResumingEvent>((_) => callbacks.onReconnecting(true))
      ..on<RoomReconnectedEvent>((_) => callbacks.onReconnecting(false))
      ..on<RoomDisconnectedEvent>((event) {
        final replaced = event.reason == DisconnectReason.duplicateIdentity;
        if ((_published || replaced) && !_leaving) callbacks.onDisconnected(replaced: replaced);
      });
  }

  static const _sdk = MethodChannel('livekit_client');

  final _room = Room();
  late final _listener = _room.createListener();
  LocalAudioTrack? _microphone;
  bool _published = false, _leaving = false;

  @override
  Future<void> openMicrophone() async => _microphone = await LocalAudioTrack.create();

  @override
  Future<void> join(RoomAccess access) => _room.connect(access.url, access.token);

  @override
  Future<void> publish() async {
    await _room.localParticipant!.publishAudioTrack(_microphone!);
    _published = true;
  }

  @override
  bool get connected => _room.connectionState != ConnectionState.disconnected;

  @override
  void setVoice(bool on) => _microphone?.mediaStreamTrack.enabled = on;

  // Keeps the microphone open while muted. Restarting it on unmute is slow, and can outlive a hang up.
  @override
  Future<void> setMuted(bool value) async {
    if (!_published) return;
    await (value ? _microphone!.mute(stopOnMute: false) : _microphone!.unmute(stopOnMute: false));
  }

  @override
  Future<void> setSpeaker(bool value) => AudioManager.instance.setSpeakerOutputPreferred(value);

  @override
  Future<void> stopMicrophone() async {
    final microphone = _microphone;
    if (microphone == null) return;
    try {
      await microphone.stop();
    } finally {
      // Publishing starts the Android recorder before anything that would stop it exists, and the SDK offers no
      // public way to stop it. Without this, hanging up at that moment leaves the microphone recording.
      await _sdk.invokeMethod<void>('stopLocalRecording', const <String, Object?>{});
    }
  }

  @override
  Future<void> leave() {
    _leaving = true;
    return _room.disconnect();
  }

  @override
  Future<void> dispose() async {
    await _listener.dispose();
    await _room.dispose();
  }
}
