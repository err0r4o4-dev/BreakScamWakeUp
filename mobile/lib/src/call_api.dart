import 'dart:convert';

import 'package:http/http.dart' as http;

class Call {
  const Call({required this.id, required this.callerPhone, required this.active});

  final String id;

  /// Null when the carrier sends no number.
  final String? callerPhone;

  /// False while the call is still ringing.
  final bool active;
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

  Future<Map<String, dynamic>> _send(String method, String path) async {
    final request = http.Request(method, _base.resolve(path))..headers['Authorization'] = 'Bearer $_token';
    final response = await _client.send(request).then(http.Response.fromStream).timeout(_timeout);
    return switch (response.statusCode) {
      200 => jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>,
      204 => const {},
      404 || 409 => throw const CallGone(),
      final status => throw http.ClientException('HTTP $status'),
    };
  }
}
