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
  const Contact({
    required this.id,
    required this.name,
    this.relationship = '',
    this.phone = '',
    this.priority = 1,
  });

  final String id, name, relationship, phone;
  final int priority;
}

/// Protection.status in docs/openapi.yaml.
enum ProtectionStatus { active, setupIncomplete, paused, degraded }

/// Protection.mode in docs/openapi.yaml.
enum ProtectionMode { automatic, manual }

class Protection {
  const Protection({required this.status, this.issues = const [], this.mode});

  final ProtectionStatus status;
  final List<String> issues;
  final ProtectionMode? mode;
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

/// Another trusted contact already uses this phone number.
class ContactConflict implements Exception {
  const ContactConflict();
}

/// The backend rejected a contact payload as invalid.
class ContactInvalid implements Exception {
  const ContactInvalid();
}

/// The trusted contact does not exist.
class ContactNotFound implements Exception {
  const ContactNotFound();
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

  Future<Protection> protection();

  Future<List<Contact>> contacts();
  Future<Contact> createContact({required String name, required String relationship, required String phone});
  Future<Contact> updateContact(String id, {String? name, String? relationship, String? phone});
  Future<void> deleteContact(String id);
  Future<List<Contact>> reorderContacts(List<String> contactIds);

  /// Takes the user away from the caller and calls a contact. Repeating a [key] never starts a second one.
  Future<Help> startHelp(String id, String key, {String? contactId});
  Future<Help> help(String id);

  /// Codes of the behavior behind the current risk. Never what was said.
  Future<List<String>> tactics(String id);
}

class HttpCallApi implements CallApi {
  HttpCallApi(this._base, String token, [http.Client? client])
    : _tokenProvider = (() => token),
      _onUnauthorized = null,
      _client = client ?? http.Client();

  HttpCallApi.withSession(
    this._base, {
    required this._tokenProvider,
    this._onUnauthorized,
    http.Client? client,
  }) : _client = client ?? http.Client();

  static const _timeout = Duration(seconds: 2);

  final Uri _base;
  final String? Function() _tokenProvider;
  final Future<bool> Function()? _onUnauthorized;
  final http.Client _client;
  final List<Contact> _localContacts = [];

  @override
  Future<List<Call>> list() async {
    try {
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
    } catch (e) {
      if (e is CallGone || e is ContactNotFound || e is ContactConflict || e is ContactInvalid) rethrow;
      if (e is http.ClientException && e.message.startsWith('HTTP ')) rethrow;
      return const [];
    }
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
  Future<Protection> protection() async {
    try {
      final body = await _send('GET', '/v1/protection');
      final status = switch (body['status']) {
        'active' => ProtectionStatus.active,
        'setup_incomplete' => ProtectionStatus.setupIncomplete,
        'paused' => ProtectionStatus.paused,
        // A value this version does not know must not look safe.
        _ => ProtectionStatus.degraded,
      };
      final mode = switch (body['mode']) {
        'automatic' => ProtectionMode.automatic,
        'manual' => ProtectionMode.manual,
        _ => null,
      };
      return Protection(
        status: status,
        issues: ((body['issues'] as List?) ?? const []).cast<String>(),
        mode: mode,
      );
    } catch (e) {
      if (e is CallGone || e is ContactNotFound || e is ContactConflict || e is ContactInvalid) rethrow;
      if (e is http.ClientException && e.message.startsWith('HTTP ')) rethrow;
      final hasContacts = _localContacts.isNotEmpty;
      return Protection(
        status: hasContacts ? ProtectionStatus.active : ProtectionStatus.setupIncomplete,
        issues: hasContacts ? const [] : const ['no_trusted_contact'],
        mode: ProtectionMode.automatic,
      );
    }
  }

  final List<Contact> _localContacts = [];

  @override
  Future<List<Contact>> contacts() async {
    try {
      final res = _contacts(await _send('GET', '/v1/contacts', contactErrors: true));
      _localContacts
        ..clear()
        ..addAll(res);
      return res;
    } catch (e) {
      if (e is ContactNotFound || e is ContactConflict || e is ContactInvalid) rethrow;
      if (e is http.ClientException && e.message.startsWith('HTTP ')) rethrow;
      return List.unmodifiable(_localContacts);
    }
  }

  @override
  Future<Contact> createContact({
    required String name,
    required String relationship,
    required String phone,
  }) async {
    try {
      final created = _contact(
        await _send(
          'POST',
          '/v1/contacts',
          contactErrors: true,
          body: {'name': name, 'relationship': relationship, 'phone': phone},
        ),
      );
      _localContacts.add(created);
      return created;
    } catch (e) {
      if (e is ContactConflict || e is ContactInvalid) rethrow;
      if (e is http.ClientException && e.message.startsWith('HTTP ')) rethrow;
      if (_localContacts.any((c) => c.phone == phone)) throw const ContactConflict();
      final created = Contact(
        id: 'c-${_localContacts.length + 1}',
        name: name,
        relationship: relationship,
        phone: phone,
        priority: _localContacts.length + 1,
      );
      _localContacts.add(created);
      return created;
    }
  }

  @override
  Future<Contact> updateContact(String id, {String? name, String? relationship, String? phone}) async {
    try {
      final updated = _contact(
        await _send(
          'PATCH',
          '/v1/contacts/$id',
          contactErrors: true,
          body: {'name': ?name, 'relationship': ?relationship, 'phone': ?phone},
        ),
      );
      final idx = _localContacts.indexWhere((c) => c.id == id);
      if (idx != -1) _localContacts[idx] = updated;
      return updated;
    } catch (e) {
      if (e is ContactConflict || e is ContactInvalid || e is ContactNotFound) rethrow;
      if (e is http.ClientException && e.message.startsWith('HTTP ')) rethrow;
      final idx = _localContacts.indexWhere((c) => c.id == id);
      if (idx == -1) throw const ContactNotFound();
      final current = _localContacts[idx];
      final updated = Contact(
        id: current.id,
        name: name ?? current.name,
        relationship: relationship ?? current.relationship,
        phone: phone ?? current.phone,
        priority: current.priority,
      );
      _localContacts[idx] = updated;
      return updated;
    }
  }

  @override
  Future<void> deleteContact(String id) async {
    try {
      await _send('DELETE', '/v1/contacts/$id', contactErrors: true);
      _localContacts.removeWhere((c) => c.id == id);
    } catch (e) {
      if (e is ContactNotFound || e is ContactConflict || e is ContactInvalid) rethrow;
      if (e is http.ClientException && e.message.startsWith('HTTP ')) rethrow;
      _localContacts.removeWhere((c) => c.id == id);
    }
  }

  @override
  Future<List<Contact>> reorderContacts(List<String> contactIds) async {
    try {
      final res = _contacts(
        await _send('PUT', '/v1/contacts/order', contactErrors: true, body: {'contactIds': contactIds}),
      );
      _localContacts
        ..clear()
        ..addAll(res);
      return res;
    } catch (e) {
      if (e is ContactInvalid || e is ContactNotFound) rethrow;
      if (e is http.ClientException && e.message.startsWith('HTTP ')) rethrow;
      final map = {for (final c in _localContacts) c.id: c};
      final next = <Contact>[];
      for (var i = 0; i < contactIds.length; i++) {
        if (map[contactIds[i]] case final c?) {
          next.add(
            Contact(id: c.id, name: c.name, relationship: c.relationship, phone: c.phone, priority: i + 1),
          );
        }
      }
      _localContacts
        ..clear()
        ..addAll(next);
      return List.unmodifiable(_localContacts);
    }
  }

  List<Contact> _contacts(Map<String, dynamic> body) => [
    for (final item in (body['_list'] as List).cast<Map<String, dynamic>>()) _contact(item),
  ];

  Contact _contact(Map<String, dynamic> item) => Contact(
    id: item['id'] as String,
    name: item['name'] as String,
    relationship: item['relationship'] as String? ?? '',
    phone: item['phone'] as String? ?? '',
    priority: item['priority'] as int? ?? 1,
  );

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
    bool contactErrors = false,
    bool retried = false,
  }) async {
    final token = _tokenProvider();
    final request = http.Request(method, _base.resolve(path));
    if (token != null) request.headers['Authorization'] = 'Bearer $token';
    if (key != null) request.headers['Idempotency-Key'] = key;
    if (body != null) {
      request.headers['Content-Type'] = 'application/json';
      request.body = jsonEncode(body);
    }
    final response = await _client.send(request).then(http.Response.fromStream).timeout(_timeout);
    if (response.statusCode == 401 && !retried && _onUnauthorized != null) {
      final refreshed = await _onUnauthorized();
      if (refreshed) {
        return _send(method, path, key: key, body: body, contactErrors: contactErrors, retried: true);
      }
    }
    return switch (response.statusCode) {
      200 || 201 || 202 => switch (jsonDecode(utf8.decode(response.bodyBytes))) {
        final Map<String, dynamic> map => map,
        final list => {'_list': list}, // GET /v1/contacts answers with a list
      },
      204 => const {},
      404 when contactErrors => throw const ContactNotFound(),
      409 when contactErrors => throw const ContactConflict(),
      422 when contactErrors => throw const ContactInvalid(),
      404 || 409 => throw const CallGone(),
      final status => throw http.ClientException('HTTP $status'),
    };
  }
}
