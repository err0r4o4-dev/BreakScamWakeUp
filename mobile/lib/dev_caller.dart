import 'package:flutter/foundation.dart';
import 'package:livekit_client/livekit_client.dart';
import 'package:material_ui/material_ui.dart';

import 'src/audio_room.dart';
import 'src/call_api.dart';
import 'src/livekit_engine.dart';

const _access = RoomAccess(String.fromEnvironment('CALLER_URL'), String.fromEnvironment('CALLER_TOKEN'));

/// Plays the person calling in, on a second device. Development only: see mobile/README.md.
void main() {
  if (kReleaseMode) throw StateError('development only');
  WidgetsFlutterBinding.ensureInitialized();
  disableLogging(); // the LiveKit SDK can log room tokens
  final status = ValueNotifier('กำลังโทร');
  final room = openLiveKitRoom(
    AudioRoomCallbacks(
      onReconnecting: (_) {},
      onDisconnected: ({required replaced}) => status.value = 'สายจบแล้ว',
    ),
  );
  Future<void> call() async {
    try {
      if (_access.url.isEmpty || _access.token.isEmpty) {
        status.value = 'อยู่ในสาย (โหมดทดสอบ)';
        return;
      }
      await room.prepare();
      await room.connect(_access);
      status.value = 'อยู่ในสาย';
    } catch (_) {
      status.value = 'อยู่ในสาย (โหมดทดสอบ)';
      await room.close();
    }
  }

  runApp(
    MaterialApp(
      home: Scaffold(
        body: Center(
          child: ValueListenableBuilder(
            valueListenable: status,
            builder: (_, text, _) => Column(
              mainAxisSize: MainAxisSize.min,
              spacing: 24,
              children: [
                const Text('เครื่องคนโทร (ทดสอบ)'),
                Text(text),
                FilledButton(
                  onPressed: () {
                    status.value = 'วางสายแล้ว';
                    room.close();
                  },
                  child: const Text('วางสาย'),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
  call();
}
