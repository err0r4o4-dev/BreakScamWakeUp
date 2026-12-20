import 'dart:convert';

import 'package:breakscamwakeup/src/call_api.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  HttpCallApi api(int status, [Object? body, List<http.Request>? seen]) => HttpCallApi(
    Uri.parse('http://127.0.0.1:8080'),
    'user-token',
    MockClient((r) async {
      seen?.add(r);
      return http.Response(body == null ? '' : jsonEncode(body), status);
    }),
  );

  Map<String, Object?> item(String status, [String? phone]) => {
    'id': 'a',
    'status': status,
    'callerPhone': phone,
  };

  test('lists ringing and active calls with the user token', () async {
    final seen = <http.Request>[];
    final calls = await api(200, {
      'items': [item('ringing', '+6620000000'), item('active')],
    }, seen).list();
    expect(seen.single.url.path, '/v1/calls');
    expect(seen.single.headers['authorization'], 'Bearer user-token');
    expect(calls.map((c) => (c.callerPhone, c.active)), [('+6620000000', false), (null, true)]);
  });

  test('ignores states this app cannot join', () async {
    expect(
      await api(200, {
        'items': [item('isolated'), item('ended')],
      }).list(),
      isEmpty,
    );
  });

  test('reads the analysis, and never takes an unknown value as safe', () async {
    final calls = await api(200, {
      'items': [
        {...item('active'), 'analysisStatus': 'active', 'currentRisk': 'high'},
        {...item('active'), 'analysisStatus': 'new', 'currentRisk': 'new'},
      ],
    }).list();
    expect(calls.map((c) => (c.analysis, c.risk)), [
      (Analysis.active, Risk.high),
      (Analysis.unavailable, Risk.unknown),
    ]);
  });

  test('analysis commands and reasons', () async {
    final seen = <http.Request>[];
    await api(202, {'id': 'a'}, seen).startAnalysis('a');
    await api(200, {'id': 'a'}, seen).stopAnalysis('a');
    final reasons = await api(200, {
      'tactics': ['fear'],
    }, seen).tactics('a');
    expect(reasons, ['fear']);
    expect(seen.map((r) => '${r.method} ${r.url.path}'), [
      'POST /v1/calls/a/analysis/start',
      'POST /v1/calls/a/analysis/stop',
      'GET /v1/calls/a',
    ]);
  });

  test('answer returns room access', () async {
    final access = await api(200, {
      'url': 'ws://x',
      'token': 't',
      'expiresAt': '2026-12-20T00:00:00Z',
    }).answer('a');
    expect((access.url, access.token), ('ws://x', 't'));
  });

  test('a finished or deleted call is reported as gone', () async {
    for (final status in [404, 409]) {
      await expectLater(api(status, {'code': 'x'}).answer('a'), throwsA(isA<CallGone>()));
      await expectLater(api(status, {'code': 'x'}).end('a'), throwsA(isA<CallGone>()));
    }
  });

  test('other failures are not mistaken for a finished call, and never show the token', () async {
    for (final status in [401, 500]) {
      await expectLater(
        api(status).list(),
        throwsA(allOf(isNot(isA<CallGone>()), predicate((e) => !'$e'.contains('user-token')))),
      );
    }
  });
}
