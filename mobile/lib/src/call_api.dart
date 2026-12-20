import 'dart:convert';

import 'package:http/http.dart' as http;

/// AnalysisStatus in docs/openapi.yaml.
enum Analysis { off, starting, active, stopped, unavailable }

/// RiskLevel in docs/openapi.yaml, from least to most serious.
enum Risk { unknown, low, medium, high, critical }

class Call {
  const Call({
    required this.id,
    required this.callerPhone,
    required this.active,
    this.analysis = Analysis.off,
    this.risk = Risk.unknown,
  });

  final String id;

  /// Null when the carrier sends no number.
  final String? callerPhone;

  /// False while the call is still ringing.
  final bool active;
  final Analysis analysis;

  /// The level the backend decided to show.
  final Risk risk;
}

/// Lets this app join one room. Never log it.
class RoomAccess {
  const RoomAccess(this.url, this.token);

  final String url, token;
}

/// The call has finished, so no further command applies to it.
class CallGone implements Exception {
  const CallGone();
}

/// The call operations of docs/openapi.yaml.
abstract interface class CallApi {
  Future<List<Call>> list();

  /// May be repeated while the call is active, to rejoin after a lost connection.
  Future<RoomAccess> answer(String id);
  Future<void> decline(String id);
  Future<void> end(String id);

  Future<void> startAnalysis(String id);
  Future<void> stopAnalysis(String id);

  /// Codes of the behavior behind the current risk. Never what was said.
  Future<List<String>> tactics(String id);
}

class HttpCallApi implements CallApi {
  HttpCallApi(this._base, this._token, [http.Client? client]) : _client = client ?? http.Client();

  static const _timeout = Duration(seconds: 10);

  final Uri _base;
  final String _token;
  final http.Client _client;

  @override
  Future<List<Call>> list() async {
    final body = await _send('GET', '/v1/calls');
    return [
      for (final item in (body['items'] as List).cast<Map<String, dynamic>>())
        if (item['status'] case 'ringing' || 'active')
          Call(
            id: item['id'] as String,
            callerPhone: item['callerPhone'] as String?,
            active: item['status'] == 'active',
            // A value this version does not know must not look safe.
            analysis: Analysis.values.asNameMap()[item['analysisStatus']] ?? Analysis.unavailable,
            risk: Risk.values.asNameMap()[item['currentRisk']] ?? Risk.unknown,
          ),
    ];
  }

  @override
  Future<RoomAccess> answer(String id) async {
    final body = await _send('POST', '/v1/calls/$id/answer');
    return RoomAccess(body['url'] as String, body['token'] as String);
  }

  @override
  Future<void> decline(String id) => _send('POST', '/v1/calls/$id/decline');

  @override
  Future<void> end(String id) => _send('POST', '/v1/calls/$id/end');

  @override
  Future<void> startAnalysis(String id) => _send('POST', '/v1/calls/$id/analysis/start');

  @override
  Future<void> stopAnalysis(String id) => _send('POST', '/v1/calls/$id/analysis/stop');

  @override
  Future<List<String>> tactics(String id) async =>
      ((await _send('GET', '/v1/calls/$id'))['tactics'] as List).cast<String>();

  Future<Map<String, dynamic>> _send(String method, String path) async {
    final request = http.Request(method, _base.resolve(path))..headers['Authorization'] = 'Bearer $_token';
    final response = await _client.send(request).then(http.Response.fromStream).timeout(_timeout);
    return switch (response.statusCode) {
      200 || 202 => jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>,
      204 => const {},
      404 || 409 => throw const CallGone(),
      final status => throw http.ClientException('HTTP $status'),
    };
  }
}
