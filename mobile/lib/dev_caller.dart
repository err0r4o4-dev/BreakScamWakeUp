import 'package:flutter/foundation.dart';
import 'package:livekit_client/livekit_client.dart';
import 'package:material_ui/material_ui.dart';

import 'src/audio_room.dart';
import 'src/call_api.dart';

const _access = RoomAccess(String.fromEnvironment('CALLER_URL'), String.fromEnvironment('CALLER_TOKEN'));

/// Plays the person calling in, on a second device. Development only: see mobile/README.md.
void main() {
  if (kReleaseMode) throw StateError('development only');
  WidgetsFlutterBinding.ensureInitialized();
  disableLogging(); // the LiveKit SDK can log room tokens
  final status = ValueNotifier('กำลังโทร');
  final room = LiveKitAudioRoom(
    AudioRoomCallbacks(onReconnecting: (_) {}, onDisconnected: () => status.value = 'สายจบแล้ว'),
  );
  Future<void> call() async {
    try {
      await room.prepare();
      await room.connect(_access);
      status.value = 'อยู่ในสาย';
    } catch (_) {
      status.value = 'โทรไม่สำเร็จ';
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
                  onPressed: () async {
                    await room.close();
                    status.value = 'วางสายแล้ว';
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
