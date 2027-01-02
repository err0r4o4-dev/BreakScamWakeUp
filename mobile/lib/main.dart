import 'package:flutter/foundation.dart';
import 'package:livekit_client/livekit_client.dart';
import 'package:material_ui/material_ui.dart';

import 'src/auth_api.dart';
import 'src/auth_session.dart';
import 'src/background_call.dart';
import 'src/call_api.dart';
import 'src/call_controller.dart';
import 'src/livekit_engine.dart';
import 'src/screens.dart';

String get _resolvedApiUrl {
  const custom = String.fromEnvironment('API_URL');
  if (custom.isNotEmpty) return custom;
  if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
    return 'http://10.0.2.2:8080';
  }
  return 'http://127.0.0.1:8080';
}

/// Decodes the logo, which the splash and the home screen show first.
Future<void> _loadLogos(BuildContext context) => Future.wait([
  for (final name in ['logo', 'logo_dark']) precacheImage(AssetImage('assets/images/$name.png'), context),
]);

const _userToken = String.fromEnvironment('DEV_USER_TOKEN');

void main() {
  // There is no real sign-in yet, so refuse to run as anything but a development build.
  if (kReleaseMode) throw StateError('real sign-in is not implemented');
  WidgetsFlutterBinding.ensureInitialized();
  disableLogging(); // the LiveKit SDK can log room tokens
  final base = Uri.parse(_resolvedApiUrl);
  if (_userToken.isNotEmpty) {
    final api = HttpCallApi(base, _userToken);
    final controller = CallController(api, openLiveKitRoom, const AndroidBackgroundCall())..start();
    runApp(CallApp(controller, startup: _loadLogos));
    return;
  }

  final authApi = HttpAuthApi(base);
  late final CallController controller;
  final session = AuthSession(authApi, onSignedOut: () => controller.stop());
  final api = HttpCallApi.withSession(
    base,
    tokenProvider: () => session.accessToken,
    onUnauthorized: () => session.refreshSession(inCall: controller.phase != CallPhase.idle),
  );
  controller = CallController(api, openLiveKitRoom, const AndroidBackgroundCall());
  runApp(CallApp(controller, authApi: authApi, session: session, onboarding: true, startup: _loadLogos));
}
