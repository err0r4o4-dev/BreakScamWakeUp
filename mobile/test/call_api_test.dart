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
      return http.Response(
        body == null ? '' : jsonEncode(body),
        status,
        headers: const {'content-type': 'application/json; charset=utf-8'},
      );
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

  test('reads protection status and treats unknown values as degraded', () async {
    final seen = <http.Request>[];
    final incomplete = await api(200, {
      'status': 'setup_incomplete',
      'issues': ['forwarding_unverified', 'no_trusted_contact'],
      'mode': 'manual',
      'autoCallEnabled': false,
      'pausedUntil': null,
    }, seen).protection();
    expect(seen.single.method, 'GET');
    expect(seen.single.url.path, '/v1/protection');
    expect(incomplete.status, ProtectionStatus.setupIncomplete);
    expect(incomplete.issues, ['forwarding_unverified', 'no_trusted_contact']);

    for (final (raw, expected) in [
      ('active', ProtectionStatus.active),
      ('paused', ProtectionStatus.paused),
      ('degraded', ProtectionStatus.degraded),
      ('something_new', ProtectionStatus.degraded),
    ]) {
      final result = await api(200, {
        'status': raw,
        'issues': <String>[],
        'mode': 'manual',
        'autoCallEnabled': false,
        'pausedUntil': null,
      }).protection();
      expect(result.status, expected);
    }
  });

  test('lists contacts with full fields', () async {
    final seen = <http.Request>[];
    final list = await api(200, [
      {
        'id': 'c-1',
        'name': 'แม่',
        'relationship': 'มารดา',
        'phone': '+66812345678',
        'priority': 1,
        'testedAt': null,
      },
    ], seen).contacts();
    expect(seen.single.method, 'GET');
    expect(seen.single.url.path, '/v1/contacts');
    expect(list.single.id, 'c-1');
    expect(list.single.name, 'แม่');
    expect(list.single.relationship, 'มารดา');
    expect(list.single.phone, '+66812345678');
    expect(list.single.priority, 1);
  });

  test('creates, updates, reorders, and deletes contacts', () async {
    final seen = <http.Request>[];
    final contactJson = {
      'id': 'c-1',
      'name': 'แม่',
      'relationship': 'มารดา',
      'phone': '+66812345678',
      'priority': 1,
      'testedAt': null,
    };

    final created = await api(
      201,
      contactJson,
      seen,
    ).createContact(name: 'แม่', relationship: 'มารดา', phone: '+66812345678');
    expect(created.id, 'c-1');
    expect(jsonDecode(seen.last.body), {'name': 'แม่', 'relationship': 'มารดา', 'phone': '+66812345678'});

    final updated = await api(200, {
      ...contactJson,
      'name': 'คุณแม่',
    }, seen).updateContact('c-1', name: 'คุณแม่');
    expect(updated.name, 'คุณแม่');
    expect(jsonDecode(seen.last.body), {'name': 'คุณแม่'});

    final reordered = await api(200, [contactJson], seen).reorderContacts(['c-1']);
    expect(reordered.single.id, 'c-1');
    expect(jsonDecode(seen.last.body), {
      'contactIds': ['c-1'],
    });

    await api(204, null, seen).deleteContact('c-1');

    expect(seen.map((r) => '${r.method} ${r.url.path}'), [
      'POST /v1/contacts',
      'PATCH /v1/contacts/c-1',
      'PUT /v1/contacts/order',
      'DELETE /v1/contacts/c-1',
    ]);
  });

  test('maps contact errors separately from CallGone', () async {
    for (final (status, matcher) in [
      (409, isA<ContactConflict>()),
      (422, isA<ContactInvalid>()),
      (404, isA<ContactNotFound>()),
    ]) {
      await expectLater(
        api(status, {'code': 'x'}).updateContact('c-1', name: 'แม่'),
        throwsA(allOf(matcher, isNot(isA<CallGone>()))),
      );
      await expectLater(
        api(status, {'code': 'x'}).deleteContact('c-1'),
        throwsA(allOf(matcher, isNot(isA<CallGone>()))),
      );
    }
    await expectLater(
      api(409, {'code': 'x'}).createContact(name: 'แม่', relationship: 'มารดา', phone: '+66812345678'),
      throwsA(isA<ContactConflict>()),
    );
    await expectLater(api(422, {'code': 'x'}).reorderContacts(['c-1']), throwsA(isA<ContactInvalid>()));
  });
}
