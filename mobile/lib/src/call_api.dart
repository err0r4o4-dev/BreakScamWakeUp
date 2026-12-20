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

/// A person the user trusts.
class Contact {
  const Contact({required this.id, required this.name});

  final String id, name;
}

/// InterventionStatus in docs/openapi.yaml. Only the user starts help, so there is no countdown.
enum HelpStatus { isolating, calling, briefing, connected, completed, cancelled, failed }

class Help {
  const Help({required this.id, required this.status, this.contactId});

  final String id;
  final HelpStatus status;

  /// The contact being called now.
  final String? contactId;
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

  Future<List<Contact>> contacts();

  /// Takes the user away from the caller and calls a contact. Repeating a [key] never starts a second one.
  Future<Help> startHelp(String id, String key, {String? contactId});
  Future<Help> help(String id);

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

  @override
  Future<List<Contact>> contacts() async => [
    for (final item in (await _send('GET', '/v1/contacts'))['_list'] as List)
      Contact(id: (item as Map<String, dynamic>)['id'] as String, name: item['name'] as String),
  ];

  @override
  Future<Help> startHelp(String id, String key, {String? contactId}) async =>
      _help(await _send('POST', '/v1/calls/$id/interventions', key: key, body: {'contactId': ?contactId}));

  @override
  Future<Help> help(String id) async => _help(await _send('GET', '/v1/interventions/$id'));

  Help _help(Map<String, dynamic> body) => Help(
    id: body['id'] as String,
    // A value this version does not know must not look like progress.
    status: HelpStatus.values.asNameMap()[body['status']] ?? HelpStatus.failed,
    contactId: body['currentContactId'] as String?,
  );

  Future<Map<String, dynamic>> _send(
    String method,
    String path, {
    String? key,
    Map<String, Object?>? body,
  }) async {
    final request = http.Request(method, _base.resolve(path))..headers['Authorization'] = 'Bearer $_token';
    if (key != null) request.headers['Idempotency-Key'] = key;
    if (body != null) {
      request.headers['Content-Type'] = 'application/json';
      request.body = jsonEncode(body);
    }
    final response = await _client.send(request).then(http.Response.fromStream).timeout(_timeout);
    return switch (response.statusCode) {
      200 || 202 => switch (jsonDecode(utf8.decode(response.bodyBytes))) {
        final Map<String, dynamic> map => map,
        final list => {'_list': list}, // GET /v1/contacts answers with a list
      },
      204 => const {},
      404 || 409 => throw const CallGone(),
      final status => throw http.ClientException('HTTP $status'),
    };
  }
}
