import 'package:livekit_client/livekit_client.dart';

import 'call_api.dart';

class AudioRoomCallbacks {
  const AudioRoomCallbacks({required this.onReconnecting, required this.onDisconnected});

  final void Function(bool reconnecting) onReconnecting;

  /// The room is gone and will not come back by itself. Not called after [AudioRoom.close].
  final void Function() onDisconnected;
}

/// One connection to the audio of one call.
abstract interface class AudioRoom {
  /// Opens the microphone, asking for permission when needed. Nothing is sent yet.
  Future<void> prepare();
  Future<void> connect(RoomAccess access);
  Future<void> setMuted(bool value);
  Future<void> setSpeaker(bool value);

  /// Leaves and releases the microphone. Safe at any point, and more than once.
  Future<void> close();
}

class LiveKitAudioRoom implements AudioRoom {
  LiveKitAudioRoom(AudioRoomCallbacks callbacks) {
    _listener
      ..on<RoomReconnectingEvent>((_) => callbacks.onReconnecting(true))
      ..on<RoomResumingEvent>((_) => callbacks.onReconnecting(true))
      ..on<RoomReconnectedEvent>((_) => callbacks.onReconnecting(false))
      ..on<RoomDisconnectedEvent>((_) {
        if (!_closed && _joined) callbacks.onDisconnected();
      });
  }

  final _room = Room();
  late final _listener = _room.createListener();
  LocalAudioTrack? _microphone;
  bool _joined = false, _closed = false;

  @override
  Future<void> prepare() async {
    final microphone = await LocalAudioTrack.create();
    _microphone = microphone;
    if (_closed) await microphone.stop();
  }

  @override
  Future<void> connect(RoomAccess access) async {
    await _room.connect(access.url, access.token);
    await _room.localParticipant!.publishAudioTrack(_microphone!);
    _joined = true;
    if (_closed) {
      await _room.disconnect();
    } else if (_room.connectionState == ConnectionState.disconnected) {
      throw StateError('the room closed while joining');
    }
  }

  @override
  Future<void> setMuted(bool value) async {
    await (value ? _microphone?.mute() : _microphone?.unmute());
  }

  @override
  Future<void> setSpeaker(bool value) => AudioManager.instance.setSpeakerOutputPreferred(value);

  @override
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    // Stop the microphone first, so a slow disconnect cannot keep sending the user's voice.
    await _microphone?.stop();
    await _room.disconnect();
    await _listener.dispose();
    await _room.dispose();
  }
}
