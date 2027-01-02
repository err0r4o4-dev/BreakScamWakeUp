import 'dart:async';
import 'dart:convert';

import 'package:breakscamwakeup/src/auth_api.dart';
import 'package:breakscamwakeup/src/auth_session.dart';
import 'package:breakscamwakeup/src/call_api.dart';
import 'package:breakscamwakeup/src/call_controller.dart';
import 'package:breakscamwakeup/src/login_screen.dart';
import 'package:breakscamwakeup/src/screens.dart';
import 'package:breakscamwakeup/src/theme.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

import 'fakes.dart';

class _FakeAuthApi implements AuthApi {
  final log = <String>[];
  Object? requestError;
  Object? verifyError;
  Object? refreshError;
  Object? logoutError;
  Completer<AuthTokens>? refreshCompleter;
  OtpChallenge challenge = OtpChallenge(challengeId: 'ch-1', expiresAt: DateTime.utc(2027, 1, 1, 12, 5));
  AuthTokens tokens = AuthTokens(
    accessToken: 'access-1',
    refreshToken: 'refresh-1',
    expiresAt: DateTime.utc(2027, 1, 1, 12, 15),
  );

  @override
  Future<OtpChallenge> requestOtp(String phoneE164) async {
    log.add('requestOtp $phoneE164');
    if (requestError != null) throw requestError!;
    return challenge;
  }

  @override
  Future<AuthTokens> verifyOtp(String challengeId, String code) async {
    log.add('verifyOtp $challengeId $code');
    if (verifyError != null) throw verifyError!;
    return tokens;
  }

  @override
  Future<AuthTokens> refresh(String refreshToken) async {
    log.add('refresh $refreshToken');
    if (refreshCompleter != null) return refreshCompleter!.future;
    if (refreshError != null) throw refreshError!;
    return AuthTokens(
      accessToken: 'access-2',
      refreshToken: 'refresh-2',
      expiresAt: DateTime.utc(2027, 1, 1, 12, 30),
    );
  }

  @override
  Future<void> logout(String accessToken) async {
    log.add('logout $accessToken');
    if (logoutError != null) throw logoutError!;
  }
}

void main() {
  group('HttpAuthApi contract', () {
    test('sends method, path, headers, and JSON body matching openapi.yaml', () async {
      final seen = <String>[];
      final client = MockClient((req) async {
        seen.add('${req.method} ${req.url.path} ${req.body} ${req.headers['Authorization'] ?? ''}');
        if (req.url.path == '/v1/auth/otp') {
          return http.Response(jsonEncode({'challengeId': 'ch-1', 'expiresAt': '2027-01-01T12:05:00Z'}), 202);
        }
        if (req.url.path == '/v1/auth/otp/verify' || req.url.path == '/v1/auth/refresh') {
          return http.Response(
            jsonEncode({
              'accessToken': 'tok-a',
              'refreshToken': 'tok-r',
              'expiresAt': '2027-01-01T12:15:00Z',
            }),
            200,
          );
        }
        return http.Response('', 204);
      });

      final api = HttpAuthApi(Uri.parse('http://localhost:8080'), client);
      final challenge = await api.requestOtp('+66812345678');
      expect(challenge.challengeId, 'ch-1');
      final tokens = await api.verifyOtp('ch-1', '123456');
      expect(tokens.accessToken, 'tok-a');
      final refreshed = await api.refresh('tok-r');
      expect(refreshed.refreshToken, 'tok-r');
      await api.logout('tok-a');

      expect(seen, [
        'POST /v1/auth/otp {"phone":"+66812345678"} ',
        'POST /v1/auth/otp/verify {"challengeId":"ch-1","code":"123456"} ',
        'POST /v1/auth/refresh {"refreshToken":"tok-r"} ',
        'POST /v1/auth/logout  Bearer tok-a',
      ]);
    });
  });

  group('AuthSession single-flight refresh and retry', () {
    test('concurrent 401 responses refresh only once and retry with same Idempotency-Key', () async {
      final authApi = _FakeAuthApi()..refreshCompleter = Completer<AuthTokens>();
      final session = AuthSession(authApi)
        ..signIn(
          AuthTokens(
            accessToken: 'old-access',
            refreshToken: 'old-refresh',
            expiresAt: DateTime.utc(2027, 1, 1, 12, 15),
          ),
        );

      final seenAuth = <String>[];
      final seenKeys = <String>[];
      final client = MockClient((req) async {
        seenAuth.add('${req.url.path}:${req.headers['Authorization']}');
        if (req.headers['Idempotency-Key'] case final key?) {
          seenKeys.add(key);
        }
        if (req.headers['Authorization'] == 'Bearer old-access') {
          return http.Response('{"code":"unauthorized"}', 401);
        }
        if (req.url.path == '/v1/calls/c-1/interventions') {
          return http.Response('{"id":"h-1","status":"isolating"}', 202);
        }
        return http.Response('{"items":[]}', 200);
      });

      final callApi = HttpCallApi.withSession(
        Uri.parse('http://localhost:8080'),
        tokenProvider: () => session.accessToken,
        onUnauthorized: session.refreshSession,
        client: client,
      );

      final listFuture = callApi.list();
      final helpFuture = callApi.startHelp('c-1', 'idem-key-123');
      await Future<void>.delayed(Duration.zero);
      authApi.refreshCompleter!.complete(
        AuthTokens(
          accessToken: 'new-access',
          refreshToken: 'new-refresh',
          expiresAt: DateTime.utc(2027, 1, 1, 12, 30),
        ),
      );

      final calls = await listFuture;
      final help = await helpFuture;
      expect(calls, isEmpty);
      expect(help.id, 'h-1');
      expect(authApi.log, ['refresh old-refresh']);
      expect(seenKeys, ['idem-key-123', 'idem-key-123']);
      expect(seenAuth, contains('/v1/calls:Bearer new-access'));
    });

    test('network error during refresh keeps session intact', () async {
      final authApi = _FakeAuthApi()..refreshError = const AuthUnavailable();
      final session = AuthSession(
        authApi,
      )..signIn(AuthTokens(accessToken: 'a', refreshToken: 'r', expiresAt: DateTime.utc(2027, 1, 1, 12, 15)));

      final ok = await session.refreshSession();
      expect(ok, isFalse);
      expect(session.isSignedIn, isTrue);
      expect(session.accessToken, 'a');
    });

    test('401 refresh during active call defers sign-out until call finishes', () async {
      final authApi = _FakeAuthApi()..refreshError = const AuthUnauthorized();
      final callApi = FakeApi();
      late CallController controller;
      final session = AuthSession(
        authApi,
        onSignedOut: () => controller.stop(),
      )..signIn(AuthTokens(accessToken: 'a', refreshToken: 'r', expiresAt: DateTime.utc(2027, 1, 1, 12, 15)));
      controller = CallController(callApi, FakeRoom.new, FakeBackground());

      callApi.calls = [ringing];
      await controller.refresh();
      await controller.answer();
      expect(controller.phase, CallPhase.talking);

      final ok = await session.refreshSession(inCall: true);
      expect(ok, isFalse);
      expect(session.isSignedIn, isTrue);
      expect(session.expiredWhileBusy, isTrue);
      expect(controller.phase, CallPhase.talking);

      callApi.calls = [];
      await controller.hangUp();
      session.finishDeferredSignOut();
      expect(session.isSignedIn, isFalse);
    });

    test('logout stops polling and clears memory even when API is unreachable', () async {
      final authApi = _FakeAuthApi()..logoutError = const AuthUnavailable();
      final callApi = FakeApi()
        ..contactList = const [Contact(id: 'c-1', name: 'แม่', relationship: 'มารดา', phone: '+66812345678')];
      late CallController controller;
      final session = AuthSession(authApi, onSignedOut: () => controller.stop());
      controller = CallController(callApi, FakeRoom.new, FakeBackground());

      session.signIn(
        AuthTokens(
          accessToken: 'access-1',
          refreshToken: 'refresh-1',
          expiresAt: DateTime.utc(2027, 1, 1, 12, 15),
        ),
      );
      await controller.refresh();
      expect(controller.homeContacts, hasLength(1));

      await session.logout();
      expect(session.isSignedIn, isFalse);
      expect(session.accessToken, isNull);
      expect(controller.homeContacts, isNull);
      expect(controller.online, isFalse);
      expect(authApi.log, ['logout access-1']);
    });
  });

  group('LoginScreen (A3)', () {
    testWidgets('shows login without polling, then signs in and enters home', (tester) async {
      final authApi = _FakeAuthApi()
        // CallApp uses the real clock, so the code must expire after the real time.
        ..challenge = OtpChallenge(
          challengeId: 'ch-1',
          expiresAt: DateTime.now().add(const Duration(minutes: 5)),
        );
      final callApi = FakeApi();
      late CallController controller;
      final session = AuthSession(authApi, onSignedOut: () => controller.stop());
      controller = CallController(callApi, FakeRoom.new, FakeBackground());

      await tester.pumpWidget(CallApp(controller, authApi: authApi, session: session));
      addTearDown(() => tester.pumpWidget(const SizedBox()));
      await tester.pump();

      expect(find.text('เข้าสู่ระบบ'), findsOneWidget);
      expect(callApi.log, isEmpty);

      await tester.enterText(find.byType(TextFormField), '081-234-5678');
      await tester.tap(find.text('ขอรหัส'));
      await tester.pumpAndSettle();

      expect(authApi.log, ['requestOtp +66812345678']);
      expect(find.text('รหัสนี้ใช้กรอกในแอปเท่านั้น เราจะไม่โทรไปขอรหัสจากคุณ'), findsOneWidget);

      await tester.enterText(find.byType(TextFormField), '123456');
      await tester.tap(find.text('ยืนยัน'));
      await tester.pumpAndSettle();

      expect(authApi.log, ['requestOtp +66812345678', 'verifyOtp ch-1 123456']);
      expect(session.isSignedIn, isTrue);
      expect(find.byType(NavigationBar), findsOneWidget);

      controller.dispose();
    });

    testWidgets('shows Thai errors for wrong code, expired code, 429, and offline', (tester) async {
      final authApi = _FakeAuthApi();
      var now = DateTime.utc(2027, 1, 1, 12, 0);
      final session = AuthSession(authApi);

      await tester.pumpWidget(
        MaterialApp(
          theme: appTheme(Brightness.light),
          home: LoginScreen(authApi: authApi, session: session, onSignedIn: () {}, clock: () => now),
        ),
      );

      await tester.enterText(find.byType(TextFormField), '0812345678');
      authApi.requestError = const AuthRateLimited();
      await tester.tap(find.text('ขอรหัส'));
      await tester.pumpAndSettle();
      expect(find.text('ขอรหัสบ่อยเกินไป กรุณารอสักครู่แล้วลองใหม่'), findsOneWidget);

      authApi.requestError = const AuthUnavailable();
      await tester.tap(find.text('ขอรหัส'));
      await tester.pumpAndSettle();
      expect(find.text('เชื่อมต่อไม่ได้ กรุณาตรวจสอบการเชื่อมต่อแล้วลองใหม่'), findsOneWidget);

      authApi.requestError = null;
      await tester.tap(find.text('ขอรหัส'));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextFormField), '111111');
      authApi.verifyError = const AuthInvalid();
      await tester.tap(find.text('ยืนยัน'));
      await tester.pumpAndSettle();
      expect(find.text('รหัสไม่ถูกต้อง ลองอีกครั้งหรือขอรหัสใหม่'), findsOneWidget);

      now = DateTime.utc(2027, 1, 1, 12, 10);
      await tester.tap(find.text('ยืนยัน'));
      await tester.pumpAndSettle();
      expect(find.text('รหัสหมดอายุแล้ว กรุณาขอรหัสใหม่'), findsOneWidget);
    });

    for (final brightness in Brightness.values) {
      testWidgets('login phone and OTP steps fit at 320 px and 200% text, ${brightness.name}', (
        tester,
      ) async {
        tester.view
          ..physicalSize = const Size(320, 568)
          ..devicePixelRatio = 1;
        tester.platformDispatcher
          ..textScaleFactorTestValue = 2
          ..platformBrightnessTestValue = brightness;
        addTearDown(tester.view.reset);
        addTearDown(tester.platformDispatcher.clearAllTestValues);

        final authApi = _FakeAuthApi();
        final session = AuthSession(authApi);
        await tester.pumpWidget(
          MaterialApp(
            theme: appTheme(brightness),
            home: LoginScreen(authApi: authApi, session: session, onSignedIn: () {}),
          ),
        );

        expect(find.text('ขอรหัส').hitTestable(), findsOneWidget);
        expect(tester.takeException(), isNull);

        await tester.enterText(find.byType(TextFormField), '0812345678');
        await tester.tap(find.text('ขอรหัส'));
        await tester.pumpAndSettle();
        expect(find.text('ยืนยัน').hitTestable(), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }
  });
}
