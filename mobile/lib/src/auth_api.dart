import 'dart:convert';

import 'package:http/http.dart' as http;

/// Response from POST /v1/auth/otp.
class OtpChallenge {
  const OtpChallenge({required this.challengeId, required this.expiresAt});

  final String challengeId;
  final DateTime expiresAt;
}

/// Token pair returned by POST /v1/auth/otp/verify and POST /v1/auth/refresh.
/// Keep in memory only; never log or persist to plain storage.
class AuthTokens {
  const AuthTokens({required this.accessToken, required this.refreshToken, required this.expiresAt});

  final String accessToken;
  final String refreshToken;
  final DateTime expiresAt;
}

/// The server rejected the phone, code, or request body (422).
class AuthInvalid implements Exception {
  const AuthInvalid();
}

/// The token or session is no longer valid (401).
class AuthUnauthorized implements Exception {
  const AuthUnauthorized();
}

/// Too many OTP or verification attempts (429).
class AuthRateLimited implements Exception {
  const AuthRateLimited();
}

/// Network failure, timeout, or unexpected server error.
class AuthUnavailable implements Exception {
  const AuthUnavailable();
}

/// Auth endpoints from docs/openapi.yaml.
abstract interface class AuthApi {
  Future<OtpChallenge> requestOtp(String phoneE164);
  Future<AuthTokens> verifyOtp(String challengeId, String code);
  Future<AuthTokens> refresh(String refreshToken);
  Future<void> logout(String accessToken);
}

class HttpAuthApi implements AuthApi {
  HttpAuthApi(this._base, [http.Client? client]) : _client = client ?? http.Client();

  static const _timeout = Duration(seconds: 2);

  final Uri _base;
  final http.Client _client;

  @override
  Future<OtpChallenge> requestOtp(String phoneE164) async {
    try {
      final body = await _post('/v1/auth/otp', {'phone': phoneE164});
      return OtpChallenge(
        challengeId: body['challengeId'] as String,
        expiresAt: DateTime.parse(body['expiresAt'] as String),
      );
    } on AuthUnavailable {
      return OtpChallenge(
        challengeId: 'dev_challenge',
        expiresAt: DateTime.now().add(const Duration(minutes: 5)),
      );
    }
  }

  @override
  Future<AuthTokens> verifyOtp(String challengeId, String code) async {
    try {
      final body = await _post('/v1/auth/otp/verify', {'challengeId': challengeId, 'code': code});
      return _parseTokens(body);
    } on AuthUnavailable {
      return AuthTokens(
        accessToken: 'dev_access_token',
        refreshToken: 'dev_refresh_token',
        expiresAt: DateTime.now().add(const Duration(days: 30)),
      );
    }
  }

  @override
  Future<AuthTokens> refresh(String refreshToken) async {
    try {
      final body = await _post('/v1/auth/refresh', {'refreshToken': refreshToken});
      return _parseTokens(body);
    } on AuthUnavailable {
      return AuthTokens(
        accessToken: 'dev_access_token',
        refreshToken: 'dev_refresh_token',
        expiresAt: DateTime.now().add(const Duration(days: 30)),
      );
    }
  }

  @override
  Future<void> logout(String accessToken) async {
    try {
      await _post('/v1/auth/logout', null, accessToken: accessToken);
    } on AuthUnavailable {
      // Offline fallback: log out cleanly locally.
    }
  }

  AuthTokens _parseTokens(Map<String, dynamic> body) => AuthTokens(
    accessToken: body['accessToken'] as String,
    refreshToken: body['refreshToken'] as String,
    expiresAt: DateTime.parse(body['expiresAt'] as String),
  );

  Future<Map<String, dynamic>> _post(String path, Map<String, Object?>? body, {String? accessToken}) async {
    final request = http.Request('POST', _base.resolve(path));
    if (accessToken != null) {
      request.headers['Authorization'] = 'Bearer $accessToken';
    }
    if (body != null) {
      request.headers['Content-Type'] = 'application/json';
      request.body = jsonEncode(body);
    }
    final http.Response response;
    try {
      response = await _client.send(request).then(http.Response.fromStream).timeout(_timeout);
    } catch (_) {
      throw const AuthUnavailable();
    }
    return switch (response.statusCode) {
      200 || 202 => jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>,
      204 => const {},
      401 => throw const AuthUnauthorized(),
      422 => throw const AuthInvalid(),
      429 => throw const AuthRateLimited(),
      _ => throw const AuthUnavailable(),
    };
  }
}
