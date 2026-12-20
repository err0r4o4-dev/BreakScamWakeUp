import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:livekit_client/livekit_client.dart';
import 'package:material_ui/material_ui.dart';

import 'src/audio_room.dart';
import 'src/call_api.dart';
import 'src/livekit_engine.dart';

const _apiUrl = String.fromEnvironment('API_URL', defaultValue: 'http://127.0.0.1:8080');
const _contactToken = String.fromEnvironment('DEV_CONTACT_TOKEN');

/// Plays the trusted contact who is called for help, on a third device. Development only: see mobile/README.md.
/// There is no phone number and no spoken briefing: "press 1" is a button.
void main() {
  if (kReleaseMode) throw StateError('development only');
  if (_contactToken.isEmpty) throw StateError('DEV_CONTACT_TOKEN is not set: see mobile/README.md');
  WidgetsFlutterBinding.ensureInitialized();
  disableLogging(); // the LiveKit SDK can log room tokens
  runApp(MaterialApp(home: const _Contact()));
}

class _Contact extends StatefulWidget {
  const _Contact();

  @override
  State<_Contact> createState() => _ContactState();
}

class _ContactState extends State<_Contact> {
  final _client = http.Client();
  Timer? _timer;
  AudioRoom? _room;
  String? _name;
  String _status = 'ยังไม่มีสาย';
  bool _joined = false, _busy = false;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) => _poll());
  }

  @override
  void dispose() {
    _timer?.cancel();
    _room?.close();
    _client.close();
    super.dispose();
  }

  Future<http.Response> _send(String method, String path) {
    final request = http.Request(method, Uri.parse(_apiUrl).resolve('/dev/v1/contact-call$path'))
      ..headers['Authorization'] = 'Bearer $_contactToken';
    return _client.send(request).then(http.Response.fromStream).timeout(const Duration(seconds: 10));
  }

  Future<void> _poll() async {
    try {
      final response = await _send('GET', '');
      if (!mounted) return;
      if (response.statusCode == 200) {
        final body = jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
        setState(() {
          _name = body['name'] as String;
          _status = body['status'] as String;
        });
      } else if (_name != null) {
        await _leave('สายจบแล้ว');
      }
    } catch (_) {
      // The next check tries again.
    }
  }

  Future<void> _leave(String status) async {
    final room = _room;
    _room = null;
    await room?.close();
    if (mounted) {
      setState(() {
        _name = null;
        _joined = false;
        _status = status;
      });
    }
  }

  Future<void> _answer() async {
    if (_busy) return;
    setState(() => _busy = true);
    final room = openLiveKitRoom(
      AudioRoomCallbacks(
        onReconnecting: (_) {},
        onDisconnected: ({required replaced}) => _leave('สายจบแล้ว'),
      ),
    );
    try {
      final response = await _send('POST', '/answer');
      final body = jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
      await room.prepare();
      await room.connect(RoomAccess(body['url'] as String, body['token'] as String));
      _room = room;
      if (mounted) setState(() => _joined = true);
    } catch (_) {
      await room.close();
      if (mounted) setState(() => _status = 'รับสายไม่สำเร็จ');
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _pressOne() async {
    try {
      await _send('POST', '/accept');
    } catch (_) {
      // The user sees nothing change, and presses again.
    }
  }

  Future<void> _decline() async {
    try {
      await _send('POST', '/decline');
    } catch (_) {
      // The next check shows what is true.
    }
    await _leave('วางสายแล้ว');
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        spacing: 24,
        children: [
          const Text('เครื่องญาติ (ทดสอบ)'),
          Text(_name == null ? _status : '$_name ถูกโทรหา ($_status)'),
          if (_name != null && !_joined) FilledButton(onPressed: _answer, child: const Text('รับสาย')),
          if (_joined) FilledButton(onPressed: _pressOne, child: const Text('กด 1')),
          if (_name != null) OutlinedButton(onPressed: _decline, child: const Text('วางสาย')),
        ],
      ),
    ),
  );
}
