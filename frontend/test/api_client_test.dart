import 'dart:convert';
import 'dart:io' show SocketException;

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:frontend/core/data/api_client.dart';
import 'package:frontend/core/data/api_config.dart';
import 'package:frontend/core/data/api_exception.dart';
import 'package:frontend/core/data/token_backend.dart';
import 'package:frontend/core/data/token_store.dart';
import 'package:frontend/features/auth/models/user.dart';
import 'package:frontend/features/auth/services/auth_service.dart';

http.Response _json(int status, Object body,
        [Map<String, String>? headers]) =>
    http.Response(
      jsonEncode(body),
      status,
      headers: {'content-type': 'application/json', ...?headers},
    );

TokenStore _store() => TokenStore(InMemoryTokenBackend());

/// HTTP-header-namen zijn case-insensitief, maar Dart's [Map] wel niet.
/// Zoek een header op ongeacht de case (zoals de echte transportlaag).
String? _header(Map<String, String> headers, String name) {
  final lower = name.toLowerCase();
  for (final entry in headers.entries) {
    if (entry.key.toLowerCase() == lower) return entry.value;
  }
  return null;
}

bool _hasHeader(Map<String, String> headers, String name) =>
    _header(headers, name) != null;

void main() {
  setUp(ApiConfig.resetForTests);

  group('ApiClient — tokens (API.md §2.2)', () {
    test('stelt Authorization + X-Refresh-Token mee op de request', () async {
      final store = _store();
      await store.save(const TokenPair(
          accessToken: 'access-1', refreshToken: 'refresh-1'));

      Map<String, String>? seenHeaders;
      final client = MockClient((request) async {
        seenHeaders = Map.of(request.headers);
        return _json(200, <String, dynamic>{});
      });
      final api = ApiClient(client: client, store: store);

      await api.call('GET', '/auth/me');

      expect(_header(seenHeaders!, 'authorization'), 'Bearer access-1');
      expect(_header(seenHeaders!, 'x-refresh-token'), 'refresh-1');
    });

    test('stelt géén tokens mee als er geen sessie is', () async {
      final store = _store();
      Map<String, String>? seenHeaders;
      final client = MockClient((request) async {
        seenHeaders = Map.of(request.headers);
        return _json(200, <String, dynamic>{});
      });
      final api = ApiClient(client: client, store: store);

      await api.call('POST', '/auth/login', body: {'email': 'a@b.be'});

      expect(_hasHeader(seenHeaders!, 'authorization'), isFalse);
      expect(_hasHeader(seenHeaders!, 'x-refresh-token'), isFalse);
    });

    test('vangt rotatie-headers af en vervangt de paar in de store', () async {
      final store = _store();
      await store.save(const TokenPair(
          accessToken: 'access-oude', refreshToken: 'refresh-oude'));

      final client = MockClient((request) async => _json(
            200,
            <String, dynamic>{},
            {
              'X-Access-Token': 'access-nieuw',
              'X-Refresh-Token': 'refresh-nieuw',
            },
          ));
      final api = ApiClient(client: client, store: store);

      await api.call('GET', '/auth/me');

      final pair = await store.load();
      expect(pair.accessToken, 'access-nieuw');
      expect(pair.refreshToken, 'refresh-nieuw');
      // En de volgende call gebruikt direct de nieuwe paar (cache).
      Map<String, String>? seen;
      final client2 = MockClient((request) async {
        seen = Map.of(request.headers);
        return _json(200, <String, dynamic>{});
      });
      await ApiClient(client: client2, store: store).call('GET', '/auth/me');
      expect(_header(seen!, 'authorization'), 'Bearer access-nieuw');
    });

    test('login-payload (tokens in body) wordt opgeslagen én opvolgend meegegeven',
        () async {
      final store = _store();
      final client = MockClient((request) async {
        if (request.url.path == '/auth/login') {
          return _json(200, {
            'accessToken': 'body-access',
            'refreshToken': 'body-refresh',
            'user': <String, dynamic>{'id': 'u1', 'email': 'a@b.be'},
            'households': <Map<String, dynamic>>[],
          });
        }
        // Opvolgende, ingelogde call.
        return _json(200, <String, dynamic>{});
      });
      final api = ApiClient(client: client, store: store);

      await api.call('POST', '/auth/login',
          body: {'email': 'a@b.be', 'password': 'wachtwoord123'});

      // De body-tokens zijn nu in de veilige opslag.
      final pair = await store.load();
      expect(pair.accessToken, 'body-access');
      expect(pair.refreshToken, 'body-refresh');

      // En de volgende call draagt ze mee (het oorspronkelijke bug-beeld:
      // "huis aanmaken" zonder token → 401).
      Map<String, String>? seen;
      final client2 = MockClient((request) async {
        seen = Map.of(request.headers);
        return _json(200, <String, dynamic>{});
      });
      await ApiClient(client: client2, store: store)
          .call('POST', '/auth/households', body: {'name': 'Testhuis'});
      expect(_header(seen!, 'authorization'), 'Bearer body-access');
      expect(_header(seen!, 'x-refresh-token'), 'body-refresh');
    });

    test('logout wist de opgeslagen tokens (clearTokens)', () async {
      final store = _store();
      await store.save(const TokenPair(
          accessToken: 'a1', refreshToken: 'r1'));

      final client = MockClient((request) async => http.Response('', 204));
      final api = ApiClient(client: client, store: store);

      await api.clearTokens();
      expect((await store.load()).hasTokens, isFalse);
    });

    test('401 SESSION_EXPIRED wist tokens en meldt onSessionLost', () async {
      final store = _store();
      await store.save(const TokenPair(
          accessToken: 'access-1', refreshToken: 'refresh-1'));

      final client = MockClient((request) async => _json(401, {
            'code': 'SESSION_EXPIRED',
            'message': 'Je sessie is verlopen — log opnieuw in.',
          }));
      final api = ApiClient(client: client, store: store);

      ApiException? seen;
      var lostCalled = false;
      api.onSessionLost = (e) {
        lostCalled = true;
        seen = e;
      };

      await expectLater(
        api.call('GET', '/auth/me'),
        throwsA((e) => e is ApiException && e.code == 'SESSION_EXPIRED'),
      );

      expect(lostCalled, isTrue);
      expect(seen!.message, 'Je sessie is verlopen — log opnieuw in.');
      final pair = await store.load();
      expect(pair.hasTokens, isFalse);
    });

    test('404 zonder sessie roept onSessionLost níet', () async {
      final store = _store();
      final client = MockClient((request) async => _json(404, {
            'code': 'RESOURCE_NOT_FOUND',
            'message': 'Niet gevonden.',
          }));
      final api = ApiClient(client: client, store: store);

      var lostCalled = false;
      api.onSessionLost = (_) => lostCalled = true;

      await expectLater(
        api.call('GET', '/auth/households'),
        throwsA((e) => e is ApiException && e.code == 'RESOURCE_NOT_FOUND'),
      );
      expect(lostCalled, isFalse);
    });
  });

  group('ApiClient — contract (API.md §1.1)', () {
    test('parst een contractfout naar ApiException met code + message',
            () async {
      final client = MockClient((request) async => _json(409, {
            'code': 'CONFLICT',
            'message': 'Er bestaat al een account met dit e-mailadres.',
            'details': {'field': 'email'},
          }));
      final api = ApiClient(client: client, store: _store());

      try {
        await api.call('POST', '/auth/register');
        fail('moest een ApiException gooien');
      } on ApiException catch (e) {
        expect(e.status, 409);
        expect(e.code, 'CONFLICT');
        expect(e.message, 'Er bestaat al een account met dit e-mailadres.');
        expect(e.details, {'field': 'email'});
      }
    });

    test('niet-JSON antwoord → UNKNOWN-code, niet een crash', () async {
      final client =
          MockClient((request) async => http.Response('<html>oops</html>', 502));
      final api = ApiClient(client: client, store: _store());

      try {
        await api.call('GET', '/auth/me');
        fail('moest een ApiException gooien');
      } on ApiException catch (e) {
        expect(e.status, 502);
        expect(e.code, 'UNKNOWN');
        expect(e.message, isNotEmpty);
      }
    });
  });

  group('TokenStore', () {
    test('save → load → clear round-trip', () async {
      final store = _store();
      expect((await store.load()).hasTokens, isFalse);

      await store.save(const TokenPair(
          accessToken: 'a', refreshToken: 'r'));
      var pair = await store.load();
      expect(pair.accessToken, 'a');
      expect(pair.refreshToken, 'r');

      await store.clear();
      pair = await store.load();
      expect(pair.hasTokens, isFalse);
    });

    test('halve paar (alleen access) → leeg, zodat de app opnieuw inlogt',
            () async {
      final backend = InMemoryTokenBackend();
      await backend.write('kitchensync.accessToken', 'a');
      final store = TokenStore(backend);

      expect((await store.load()).hasTokens, isFalse);
    });
  });

  group('Model-parsing (API.md §3)', () {
    test('User.fromJson met allergenen (rijk type)', () {
      final user = User.fromJson({
        'id': 'u1',
        'email': 'tony@voorbeeld.be',
        'name': 'Tony',
        'avatarRef': null,
        'allergens': [
          {'allergenId': 'gluten'},
          {'customText': 'shrimp'},
        ],
      });

      expect(user.allergens, hasLength(2));
      expect(user.allergens.first.label, 'gluten');
      expect(user.allergens.last.label, 'shrimp');
      expect(user.initials, 'TO');
    });

    test('User.fromJson zonder optionele velden', () {
      final user = User.fromJson({
        'id': 'u1',
        'email': 'a@b.be',
      });
      expect(user.name, isNull);
      expect(user.allergens, isEmpty);
      expect(user.initials, isNotEmpty);
    });

    test('Household.fromJson + rol-parsing', () {
      final h = Household.fromJson({
        'householdId': 'h1',
        'name': 'Huis',
        'role': 'MEMBER',
        'isCurrent': false,
      });
      expect(h.id, 'h1');
      expect(h.role, HouseholdRole.member);
      expect(h.isCurrent, isFalse);
    });
  });

  group('restoreSession (opstart, tokens al opgeslagen)', () {
    test('token in store → user + huishoudens opgehaald → sessie gevuld', () async {
      final store = _store();
      await store.save(const TokenPair(
          accessToken: 'a1', refreshToken: 'r1'));

      final client = MockClient((request) async {
        final path = request.url.path;
        if (request.method == 'GET' && path == '/auth/me') {
          return _json(200, {
            'id': 'u1',
            'email': 'tonyl@voorbeeld.be',
            'name': 'Tony',
            'avatarRef': null,
            'allergens': <Map<String, dynamic>>[],
          });
        }
        if (request.method == 'GET' && path == '/auth/households') {
          return _json(200, [
            {
              'householdId': 'h1',
              'name': 'Testhuis',
              'role': 'OWNER',
              'isCurrent': true,
            },
          ]);
        }
        return _json(404, {'code': 'NOT_FOUND', 'message': 'Niet gevonden.'});
      });
      final auth =
          AuthService(ApiClient(client: client, store: store),
              session: SessionState());

      await auth.restoreSession();

      expect(auth.session.isLoggedIn, isTrue);
      expect(auth.session.currentHousehold!.id, 'h1');
      expect(auth.session.result!.user.email, 'tonyl@voorbeeld.be');
    });

    test('setup-sessie (0 huishoudens) → sessie zonder actief huishouden',
        () async {
      final store = _store();
      await store.save(const TokenPair(
          accessToken: 'a1', refreshToken: 'r1'));

      final client = MockClient((request) async {
        final path = request.url.path;
        if (request.method == 'GET' && path == '/auth/me') {
          return _json(200, {'id': 'u1', 'email': 'a@b.be'});
        }
        if (request.method == 'GET' && path == '/auth/households') {
          return _json(200, <Map<String, dynamic>>[]);
        }
        return _json(404, {'code': 'NOT_FOUND', 'message': 'Niet gevonden.'});
      });
      final auth =
          AuthService(ApiClient(client: client, store: store),
              session: SessionState());

      await auth.restoreSession();

      expect(auth.session.isLoggedIn, isTrue);
      expect(auth.session.currentHousehold, isNull); // → SetupPage
    });

    test('geen tokens opgeslagen → geen calls, sessie blijft leeg', () async {
      final store = _store();
      var called = false;
      final client = MockClient((request) async {
        called = true;
        return _json(200, <String, dynamic>{});
      });
      final auth =
          AuthService(ApiClient(client: client, store: store),
              session: SessionState());

      await auth.restoreSession();

      expect(called, isFalse);
      expect(auth.session.isLoggedIn, isFalse);
    });

    test('sessie intrekken (401) bij herstel → sessie leeg, tokens weg',
        () async {
      final store = _store();
      await store.save(const TokenPair(
          accessToken: 'a1', refreshToken: 'r1'));

      final client = MockClient((request) async => _json(401, {
            'code': 'SESSION_EXPIRED',
            'message': 'Je sessie is verlopen — log opnieuw in.',
          }));
      final auth =
          AuthService(ApiClient(client: client, store: store),
              session: SessionState());

      await auth.restoreSession();

      expect(auth.session.isLoggedIn, isFalse);
      expect((await store.load()).hasTokens, isFalse);
    });

    test('netwerkfout bij herstel → tokens blijven bewaard (herstelbaar)',
        () async {
      final store = _store();
      await store.save(const TokenPair(
          accessToken: 'a1', refreshToken: 'r1'));

      final client = MockClient((request) async =>
          throw SocketException('gateway onbereikbaar'));
      final auth =
          AuthService(ApiClient(client: client, store: store),
              session: SessionState());

      await auth.restoreSession();

      expect(auth.session.isLoggedIn, isFalse);
      expect((await store.load()).hasTokens, isTrue);
    });
  });

  group('AuthService.changePassword (API.md §3)', () {
    AuthService authFor(http.Client client) =>
        AuthService(ApiClient(client: client, store: _store()),
            session: SessionState());

    test('204 → succes, body = {oldPassword, newPassword}', () async {
      Map<String, dynamic>? seenBody;
      final client = MockClient((request) async {
        seenBody = jsonDecode(request.body) as Map<String, dynamic>;
        return http.Response('', 204);
      });
      final auth = authFor(client);

      await auth.changePassword('oud123456', 'nieuw123456');

      expect(seenBody, {
        'oldPassword': 'oud123456',
        'newPassword': 'nieuw123456',
      });
    });

    test('401 → ApiException met de Nederlandse foutmelding', () async {
      final client = MockClient((request) async => _json(401, {
            'code': 'UNAUTHENTICATED',
            'message': 'Het oude wachtwoord is onjuist.',
          }));
      final auth = authFor(client);

      await expectLater(
        auth.changePassword('verkeerd', 'nieuw123456'),
        throwsA((e) => e is ApiException &&
            e.code == 'UNAUTHENTICATED' &&
            e.message == 'Het oude wachtwoord is onjuist.'),
      );
    });
  });

  group('AuthService.passwordReset (API.md §3 v0.1.4)', () {
    AuthService authFor(http.Client client) =>
        AuthService(ApiClient(client: client, store: _store()),
            session: SessionState());

    test('request → POST /auth/password-reset/request met {email}', () async {
      Map<String, dynamic>? seenBody;
      final client = MockClient((request) async {
        seenBody = jsonDecode(request.body) as Map<String, dynamic>;
        return _json(202, {
          'message': 'Als dit e-mailadres aan een account is gekoppeld, …',
        });
      });
      final auth = authFor(client);

      await auth.requestPasswordReset('tonyl@voorbeeld.be');

      expect(seenBody, {'email': 'tonyl@voorbeeld.be'});
    });

    test('confirm → POST /auth/password-reset/confirm met {token, newPassword}',
            () async {
      Map<String, dynamic>? seenBody;
      final client = MockClient((request) async {
        seenBody = jsonDecode(request.body) as Map<String, dynamic>;
        return http.Response('', 204);
      });
      final auth = authFor(client);

      await auth.confirmPasswordReset('token123', 'nieuwWachtwoord1');

      expect(seenBody, {
        'token': 'token123',
        'newPassword': 'nieuwWachtwoord1',
      });
    });

    test('confirm 410 → ApiException met de Nederlandse foutmelding', () async {
      final client = MockClient((request) async => _json(410, {
            'code': 'GONE',
            'message': 'Deze link is verlopen — vraag een nieuwe aan.',
          }));
      final auth = authFor(client);

      await expectLater(
        auth.confirmPasswordReset('verlopen', 'nieuwWachtwoord1'),
        throwsA((e) => e is ApiException &&
            e.code == 'GONE' &&
            e.message == 'Deze link is verlopen — vraag een nieuwe aan.'),
      );
    });

    test('verify-code (v0.1.8) → {email, code} en retour de gemitte token',
            () async {
      Map<String, dynamic>? seenBody;
      String? seenPath;
      final client = MockClient((request) async {
        seenPath = request.url.path;
        seenBody = jsonDecode(request.body) as Map<String, dynamic>;
        return _json(200, {'token': 'gemitteToken123'});
      });
      final auth = authFor(client);

      final token = await auth.verifyPasswordResetCode(
          'tonyl@voorbeeld.be', '482913');

      expect(seenPath, '/auth/password-reset/verify-code');
      expect(seenBody, {
        'email': 'tonyl@voorbeeld.be',
        'code': '482913',
      });
      expect(token, 'gemitteToken123');
    });

    test('verify-code 404 (code van ander adres) → ApiException', () async {
      final message = 'Deze code is niet (meer) geldig. Vul de meest recente '
          'code uit de reset-e-mail in of vraag een nieuwe aan.';
      final client = MockClient((request) async => _json(404, {
            'code': 'RESOURCE_NOT_FOUND',
            'message': message,
          }));
      final auth = authFor(client);

      await expectLater(
        auth.verifyPasswordResetCode('tonyl@voorbeeld.be', '000000'),
        throwsA((e) => e is ApiException &&
            e.code == 'RESOURCE_NOT_FOUND' &&
            e.message == message),
      );
    });
  });

  group('LoginResult / SessionState', () {
    test('isSetup = true zonder isCurrent-entry', () {
      final result = LoginResult(
        user: User.fromJson({'id': 'u1', 'email': 'a@b.be'}),
        households: const [
          Household(id: 'hA', name: 'A', role: HouseholdRole.owner),
          Household(id: 'hB', name: 'B', role: HouseholdRole.member),
        ],
      );
      expect(result.isSetup, isTrue);
      expect(result.currentHousehold, isNull);
    });

    test('actief huishouden = de isCurrent=true entry', () {
      final result = LoginResult(
        user: User.fromJson({'id': 'u1', 'email': 'a@b.be'}),
        households: const [
          Household(id: 'hA', name: 'A', role: HouseholdRole.owner),
          Household(
              id: 'hB', name: 'B', role: HouseholdRole.member, isCurrent: true),
        ],
      );
      expect(result.isSetup, isFalse);
      expect(result.currentHousehold!.id, 'hB');
    });

    test('SessionState meldt apply/clear aan luisteraars', () {
      final session = SessionState();
      var notified = 0;
      session.addListener(() => notified++);

      session.apply(LoginResult(
        user: User.fromJson({'id': 'u1', 'email': 'a@b.be'}),
        households: const [],
      ));
      expect(session.isLoggedIn, isTrue);

      session.clear();
      expect(session.isLoggedIn, isFalse);
      expect(notified, 2);
    });
  });
}
