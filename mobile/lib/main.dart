import 'package:flutter/foundation.dart';
import 'package:livekit_client/livekit_client.dart';
import 'package:material_ui/material_ui.dart';

import 'src/background_call.dart';
import 'src/call_api.dart';
import 'src/call_controller.dart';
import 'src/livekit_engine.dart';
import 'src/screens.dart';

const _apiUrl = String.fromEnvironment('API_URL', defaultValue: 'http://127.0.0.1:8080');
const _userToken = String.fromEnvironment('DEV_USER_TOKEN');

void main() {
  // There is no real sign-in yet, so refuse to run as anything but a development build.
  if (kReleaseMode) throw StateError('real sign-in is not implemented');
  if (_userToken.isEmpty) throw StateError('DEV_USER_TOKEN is not set: see mobile/README.md');
  WidgetsFlutterBinding.ensureInitialized();
  disableLogging(); // the LiveKit SDK can log room tokens
  final api = HttpCallApi(Uri.parse(_apiUrl), _userToken);
  runApp(CallApp(CallController(api, openLiveKitRoom, const AndroidBackgroundCall())..start()));
}
