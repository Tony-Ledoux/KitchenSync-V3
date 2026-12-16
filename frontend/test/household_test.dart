import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:frontend/core/data/api_client.dart';
import 'package:frontend/core/data/api_config.dart';
import 'package:frontend/core/data/token_backend.dart';
import 'package:frontend/core/data/token_store.dart';
import 'package:frontend/core/widgets/app_text_field.dart';
import 'package:frontend/features/auth/models/user.dart';
import 'package:frontend/features/auth/services/auth_service.dart';
import 'package:frontend/features/settings/pages/child_profiles_page.dart';
import 'package:frontend/features/settings/pages/members_page.dart';
import 'package:frontend/features/settings/pages/storage_locations_page.dart';
import 'package:frontend/features/settings/widgets/invite_dialog.dart';

/// Tests voor de huishoudensspecifieke pagina's (API.md §3, v0.1.1):
/// kindprofielen en leden & uitnodigingen. Zelfde harness als
/// [widget_test.dart]: een [MockClient] als valse gateway + in-memory
/// [TokenStore].
http.Response _json(int status, Object body) => http.Response(
      jsonEncode(body),
      status,
      headers: {'content-type': 'application/json'},
    );

/// Geldige 1×1-PNG — productfoto in de picker (`Image.memory` decodeert
/// deze zonder echte server).
const List<int> _kPhotoPng = <int>[
  0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A,
  0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44, 0x52,
  0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
  0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4, 0x89,
  0x00, 0x00, 0x00, 0x0A, 0x49, 0x44, 0x41, 0x54,
  0x78, 0x9C, 0x63, 0x00, 0x01, 0x00, 0x00, 0x05,
  0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4,
  0x00, 0x00, 0x00, 0x00, 0x49, 0x45, 0x4E, 0x44,
  0xAE, 0x42, 0x60, 0x82,
];

User _me() => const User(
      id: 'u1',
      email: 'tonyl@voorbeeld.be',
      name: 'Tony Lievens',
    );

/// Sessie met één actief huishouden (OWNER) — de pagina's werken met het
/// actieve huishouden uit [AuthService.session].
AuthService _auth(http.Client client) {
  final auth = AuthService(ApiClient(client: client, store: TokenStore(InMemoryTokenBackend())));
  auth.session.apply(LoginResult(
    user: _me(),
    households: const [
      Household(
        id: 'h1',
        name: 'Testhuis',
        role: HouseholdRole.owner,
        isCurrent: true,
      ),
    ],
  ));
  return auth;
}

Widget _app(Widget page) => MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: ThemeData(colorScheme: ColorScheme.fromSeed(seedColor: Colors.indigo)),
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: const [Locale('nl')],
      home: page,
    );

void main() {
  setUp(() => ApiConfig.resetForTests());

  // ── Kindprofielen ─────────────────────────────────────────────────────

  testWidgets('Kindprofielen-pagina toont naam, geboortedatum en allergenen',
      (tester) async {
    final client = MockClient((request) async {
      final path = request.url.path;
      if (request.method == 'GET' && path == '/auth/households/h1/children') {
        return _json(200, [
          {
            'childId': 'c1',
            'name': 'Jan',
            'birthDate': '2020-05-10',
            'allergens': ['gluten'],
            'scheduleRef': null,
          },
        ]);
      }
      if (request.method == 'GET' && path == '/recipes/allergens') {
        return _json(200, [
          {'id': 'gluten', 'name': 'Gluten', 'examples': ['brood', 'pasta']},
        ]);
      }
      return _json(404, {'code': 'NOT_FOUND', 'message': 'Niet gevonden.'});
    });
    final auth = _auth(client);

    await tester.pumpWidget(_app(ChildProfilesPage(auth: auth)));
    await tester.pumpAndSettle();

    expect(find.text('Jan'), findsOneWidget);
    expect(find.text('Geb. 10/05/2020'), findsOneWidget);
    // Chip-naam uit de masterlist (id → naam).
    expect(find.text('Gluten'), findsOneWidget);
  });

  testWidgets('Kind toevoegen: dialoog → POST → lijst verversd', (tester) async {
    final created = <Map<String, dynamic>>[
      {
        'childId': 'c1',
        'name': 'Jan',
        'birthDate': null,
        'allergens': <String>[],
        'scheduleRef': null,
      },
    ];
    http.Request? postRequest;
    final client = MockClient((request) async {
      final path = request.url.path;
      if (request.method == 'GET' && path == '/auth/households/h1/children') {
        return _json(200, created);
      }
      if (request.method == 'POST' && path == '/auth/households/h1/children') {
        postRequest = request;
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        final child = {
          'childId': 'c2',
          'name': body['name'],
          'birthDate': body['birthDate'],
          'allergens': body['allergens'],
          'scheduleRef': null,
        };
        created.add(child);
        return _json(201, child);
      }
      if (request.method == 'GET' && path == '/recipes/allergens') {
        return _json(200, <Map<String, dynamic>>[]);
      }
      return _json(404, {'code': 'NOT_FOUND', 'message': 'Niet gevonden.'});
    });
    final auth = _auth(client);

    await tester.pumpWidget(_app(ChildProfilesPage(auth: auth)));
    await tester.pumpAndSettle();

    // Nieuw kind via de FAB + bottom-sheet-formulier (keyboard-aware,
    // géén AlertDialog — Android-toetsenbord).
    await tester.tap(find.widgetWithText(FloatingActionButton, 'Kind toevoegen'));
    await tester.pumpAndSettle();
    // Sheet is open (titel — ook de paginatitel — + Annuleren/Toevoegen).
    expect(find.text('Kind toevoegen'), findsWidgets);
    expect(find.text('Annuleren'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, 'Toevoegen'), findsOneWidget);

    // Naam invullen en aanmaken.
    await tester.enterText(
      find.widgetWithText(AppTextField, 'Naam'),
      'Piet',
    );
    await tester.tap(find.widgetWithText(FilledButton, 'Toevoegen'));
    await tester.pumpAndSettle();

    // POST is verstuurd met naam + lege allergenen- én
    /// te-venijden-productenlijsten (contract:
    // `{name, birthDate?, allergens[], avoidProducts[]}` — v0.1.22).
    final body = jsonDecode(postRequest!.body) as Map<String, dynamic>;
    expect(body['name'], 'Piet');
    expect(body['allergens'], isEmpty);
    expect(body['avoidProducts'], isEmpty);
    // De sheet is gesloten en de lijst toont het nieuwe kind.
    expect(find.text('Piet'), findsOneWidget);
    expect(find.text('Jan'), findsOneWidget);
    expect(find.text('Kind toegevoegd.'), findsOneWidget);
  });

  testWidgets('Kind-formulier: productpicker toont productfoto\'s',
      (tester) async {
    final client = MockClient((request) async {
      final path = request.url.path;
      if (request.method == 'GET' && path == '/auth/households/h1/children') {
        return _json(200, <Map<String, dynamic>>[
          {
            'childId': 'c1',
            'name': 'Jan',
            'birthDate': null,
            'allergens': <String>[],
            'avoidProducts': <String>[],
            'scheduleRef': null,
          },
        ]);
      }
      if (request.method == 'GET' && path == '/recipes/allergens') {
        return _json(200, <Map<String, dynamic>>[]);
      }
      if (request.method == 'GET' && path == '/recipes/products') {
        // Eén product mét foto (ref → `GET /files/{…}`).
        return _json(200, {
          'content': [
            {
              'id': 'p-kaas',
              'global': true,
              'name': 'Kaas',
              'category': 'zuivel',
              'photoRef': 'files/global/kaas.jpg',
            },
            {
              'id': 'p-rijst',
              'global': true,
              'name': 'Rijst',
              'category': 'granen',
              'photoRef': null,
            },
          ],
          'totalElements': 2,
          'totalPages': 1,
          'page': 0,
          'size': 25,
        });
      }
      if (request.method == 'GET' && path == '/recipes/product-categories') {
        return _json(200, <Map<String, dynamic>>[]);
      }
      if (request.method == 'GET' && path == '/files/global/kaas.jpg') {
        // Geldige 1×1-PNG (zelfde truc als de avatar-tests).
        return http.Response.bytes(_kPhotoPng, 200,
            headers: {'content-type': 'image/png'});
      }
      return _json(404, {'code': 'NOT_FOUND', 'message': 'Niet gevonden.'});
    });
    final auth = _auth(client);

    await tester.pumpWidget(_app(ChildProfilesPage(auth: auth)));
    await tester.pumpAndSettle();

    await tester.tap(find.widgetWithText(FloatingActionButton, 'Kind toevoegen'));
    await tester.pumpAndSettle();
    // De sheet-body is scrollbaar — de productknop kan onder de
    // zichtbare rand staan (510 px sheet op het 600 px testoppervlak).
    await tester.scrollUntilVisible(
      find.widgetWithText(TextButton, 'Producten beheren'),
      200,
      scrollable: find.ancestor(
        of: find.widgetWithText(TextButton, 'Producten beheren'),
        matching: find.byType(Scrollable),
      ).last,
    );
    await tester.tap(find.widgetWithText(TextButton, 'Producten beheren'));
    await tester.pumpAndSettle();

    // De picker is open en de rij met foto toont daadwerkelijk de
    // afbeelding (via FileService.avatarBytes → Image.memory); de rij
    // zonder foto toont het fallback-icoon.
    expect(find.text('Te vermijden producten'), findsWidgets);
    expect(find.text('Kaas'), findsOneWidget);
    // Alleen het productfoto (MemoryImage); het header-logo is een
    // AssetImage en telt hier dus niet mee.
    expect(
      find.byWidgetPredicate(
        (w) => w is Image && w.image is MemoryImage,
      ),
      findsOneWidget,
    );
    expect(find.byIcon(Icons.image_not_supported_outlined), findsOneWidget);
  });

  testWidgets('Kind verwijderen: bevestiging → DELETE → lijst verversd',
      (tester) async {
    bool deleted = false;
    final children = <Map<String, dynamic>>[
      {
        'childId': 'c1',
        'name': 'Jan',
        'birthDate': null,
        'allergens': <String>[],
        'scheduleRef': null,
      },
    ];
    final client = MockClient((request) async {
      final path = request.url.path;
      if (request.method == 'GET' && path == '/auth/households/h1/children') {
        return _json(200, deleted ? <Map<String, dynamic>>[] : children);
      }
      if (request.method == 'DELETE' && path == '/auth/households/h1/children/c1') {
        deleted = true;
        return http.Response('', 204);
      }
      if (request.method == 'GET' && path == '/recipes/allergens') {
        return _json(200, <Map<String, dynamic>>[]);
      }
      return _json(404, {'code': 'NOT_FOUND', 'message': 'Niet gevonden.'});
    });
    final auth = _auth(client);

    await tester.pumpWidget(_app(ChildProfilesPage(auth: auth)));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Verwijderen'));
    await tester.pumpAndSettle();
    expect(find.text('Kind verwijderen?'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Verwijderen'));
    await tester.pumpAndSettle();

    expect(deleted, isTrue);
    expect(find.text('Jan'), findsNothing);
    expect(find.text('"Jan" verwijderd.'), findsOneWidget);
  });

  // ── Leden & uitnodigingen ──────────────────────────────────────────────

  testWidgets('Leden-pagina toont leden (rollen) + openstaande uitnodigingen',
      (tester) async {
    final client = MockClient((request) async {
      final path = request.url.path;
      if (request.method == 'GET' && path == '/auth/households/h1/members') {
        return _json(200, {
          'members': [
            {
              'userId': 'u1',
              'email': 'tonyl@voorbeeld.be',
              'name': 'Tony Lievens',
              'role': 'OWNER',
              'allergens': <String>[],
              'addedAt': '2026-01-01T00:00:00Z',
            },
            {
              'userId': 'u2',
              'email': 'marie@voorbeeld.be',
              'name': 'Marie',
              'role': 'MEMBER',
              'allergens': <String>[],
              'addedAt': '2026-02-01T00:00:00Z',
            },
          ],
          'children': <Map<String, dynamic>>[],
        });
      }
      if (request.method == 'GET' && path == '/auth/households/h1/invitations') {
        return _json(200, [
          {
            'invitationId': 'i1',
            'email': 'niks@voorbeeld.be',
            'note': 'Kom je meekoken?',
            'createdAt': '2026-12-13T00:00:00Z',
            'expiresAt': '2026-12-16T00:00:00Z',
          },
        ]);
      }
      if (request.method == 'GET' && path == '/recipes/allergens') {
        return _json(200, <Map<String, dynamic>>[]);
      }
      return _json(404, {'code': 'NOT_FOUND', 'message': 'Niet gevonden.'});
    });
    final auth = _auth(client);

    await tester.pumpWidget(_app(MembersPage(auth: auth)));
    await tester.pumpAndSettle();

    expect(find.text('Leden (2)'), findsOneWidget);
    expect(find.text('Tony Lievens'), findsOneWidget);
    expect(find.text('Marie'), findsOneWidget);
    // Rolbadges.
    expect(find.text('Jij · Eigenaar'), findsOneWidget);
    expect(find.text('Lid'), findsOneWidget);
    // Openstaande uitnodiging met vervaldatum.
    expect(find.text('niks@voorbeeld.be'), findsOneWidget);
    expect(find.text('verloopt 16/12/2026'), findsOneWidget);
  });

  testWidgets('OWNER verwijdert een lid: bevestiging → DELETE → lijst verversd',
      (tester) async {
    bool removed = false;
    final client = MockClient((request) async {
      final path = request.url.path;
      if (request.method == 'GET' && path == '/auth/households/h1/members') {
        final members = [
          {
            'userId': 'u1',
            'email': 'tonyl@voorbeeld.be',
            'name': 'Tony Lievens',
            'role': 'OWNER',
            'allergens': <String>[],
            'addedAt': '2026-01-01T00:00:00Z',
          },
        ];
        if (!removed) {
          members.add({
            'userId': 'u2',
            'email': 'marie@voorbeeld.be',
            'name': 'Marie',
            'role': 'MEMBER',
            'allergens': <String>[],
            'addedAt': '2026-02-01T00:00:00Z',
          });
        }
        return _json(200, {'members': members, 'children': <Map<String, dynamic>>[]});
      }
      if (request.method == 'DELETE' && path == '/auth/households/h1/members/u2') {
        removed = true;
        return http.Response('', 204);
      }
      if (request.method == 'GET' && path == '/auth/households/h1/invitations') {
        return _json(200, <Map<String, dynamic>>[]);
      }
      if (request.method == 'GET' && path == '/recipes/allergens') {
        return _json(200, <Map<String, dynamic>>[]);
      }
      return _json(404, {'code': 'NOT_FOUND', 'message': 'Niet gevonden.'});
    });
    final auth = _auth(client);

    await tester.pumpWidget(_app(MembersPage(auth: auth)));
    await tester.pumpAndSettle();

    // Marie (een ander lid) verwijdert de OWNER.
    await tester.tap(find.byTooltip('Verwijderen'));
    await tester.pumpAndSettle();
    expect(find.text('Lid verwijderen?'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Verwijderen'));
    await tester.pumpAndSettle();

    expect(removed, isTrue);
    expect(find.text('Marie'), findsNothing);
    expect(find.text('"Marie" verwijderd uit het huishouden.'), findsOneWidget);
  });

  testWidgets('Uitnodiging intrekken: DELETE → uitnodigingenlijst leeg',
      (tester) async {
    bool revoked = false;
    final client = MockClient((request) async {
      final path = request.url.path;
      if (request.method == 'GET' && path == '/auth/households/h1/members') {
        return _json(200, {
          'members': [
            {
              'userId': 'u1',
              'email': 'tonyl@voorbeeld.be',
              'name': 'Tony Lievens',
              'role': 'OWNER',
              'allergens': <String>[],
              'addedAt': '2026-01-01T00:00:00Z',
            },
          ],
          'children': <Map<String, dynamic>>[],
        });
      }
      if (request.method == 'GET' && path == '/auth/households/h1/invitations') {
        return _json(
            200,
            revoked
                ? <Map<String, dynamic>>[]
                : [
                    {
                      'invitationId': 'i1',
                      'email': 'niks@voorbeeld.be',
                      'note': null,
                      'createdAt': '2026-12-13T00:00:00Z',
                      'expiresAt': '2026-12-16T00:00:00Z',
                    },
                  ]);
      }
      if (request.method == 'DELETE' &&
          path == '/auth/households/h1/invitations/i1') {
        revoked = true;
        return http.Response('', 204);
      }
      if (request.method == 'GET' && path == '/recipes/allergens') {
        return _json(200, <Map<String, dynamic>>[]);
      }
      return _json(404, {'code': 'NOT_FOUND', 'message': 'Niet gevonden.'});
    });
    final auth = _auth(client);

    await tester.pumpWidget(_app(MembersPage(auth: auth)));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Intrekken'));
    await tester.pumpAndSettle();

    expect(revoked, isTrue);
    expect(find.text('niks@voorbeeld.be'), findsNothing);
    expect(find.text('Nog geen openstaande uitnodigingen.'), findsOneWidget);
    expect(
        find.text('Uitnodiging voor niks@voorbeeld.be ingetrokken.'),
        findsOneWidget);
  });

  testWidgets('Uitnodigen: 409 (adres al lid) toont servermelding in dialoog',
      (tester) async {
    http.Request? postRequest;
    final client = MockClient((request) async {
      final path = request.url.path;
      if (request.method == 'GET' && path == '/auth/households/h1/members') {
        return _json(200, {
          'members': [
            {
              'userId': 'u1',
              'email': 'tonyl@voorbeeld.be',
              'name': 'Tony Lievens',
              'role': 'OWNER',
              'allergens': <String>[],
              'addedAt': '2026-01-01T00:00:00Z',
            },
          ],
          'children': <Map<String, dynamic>>[],
        });
      }
      if (request.method == 'GET' && path == '/auth/households/h1/invitations') {
        return _json(200, <Map<String, dynamic>>[]);
      }
      if (request.method == 'POST' && path == '/auth/households/h1/invitations') {
        postRequest = request;
        return _json(
            409,
            {
              'code': 'CONFLICT',
              'message': 'Dit adres is al lid van het huishouden.',
            });
      }
      if (request.method == 'GET' && path == '/recipes/allergens') {
        return _json(200, <Map<String, dynamic>>[]);
      }
      return _json(404, {'code': 'NOT_FOUND', 'message': 'Niet gevonden.'});
    });
    final auth = _auth(client);

    await tester.pumpWidget(_app(MembersPage(auth: auth)));
    await tester.pumpAndSettle();

    await tester.tap(find.widgetWithText(FloatingActionButton, 'Uitnodigen'));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.descendant(of: find.byType(InviteDialog), matching: find.byType(TextField)).first,
      'marie@voorbeeld.be',
    );
    await tester.tap(find.widgetWithText(FilledButton, 'Uitnodigen'));
    await tester.pumpAndSettle();

    final body = jsonDecode(postRequest!.body) as Map<String, dynamic>;
    expect(body['email'], 'marie@voorbeeld.be');
    // De 409-melding (contract §1.1) staat in de dialoog, dialoog blijft open.
    expect(find.text('Dit adres is al lid van het huishouden.'), findsOneWidget);
    expect(find.text('Lid uitnodigen'), findsOneWidget);
  });

  testWidgets(
      'Eigenaarschap overdragen: transfer + sessie-refresh (POST /auth/switch) → wij zijn MEMBER (v0.1.21)',
      (tester) async {
    // Regression (Feature 37): na de transfer moest de app de sessie
    // verversen — anders hingen de oude OWNER-claim in de token en zagen we
    // nog steeds "Verwijder huishouden" / de OWNER-weergave.
    bool transferred = false;
    http.Request? switchRequest;
    final client = MockClient((request) async {
      final path = request.url.path;
      if (request.method == 'GET' && path == '/auth/households/h1/members') {
        return _json(200, {
          'members': [
            {
              'userId': 'u1',
              'email': 'tonyl@voorbeeld.be',
              'name': 'Tony Lievens',
              'role': transferred ? 'MEMBER' : 'OWNER',
              'allergens': <String>[],
              'addedAt': '2026-01-01T00:00:00Z',
            },
            {
              'userId': 'u2',
              'email': 'marie@voorbeeld.be',
              'name': 'Marie',
              'role': transferred ? 'OWNER' : 'MEMBER',
              'allergens': <String>[],
              'addedAt': '2026-02-01T00:00:00Z',
            },
          ],
          'children': <Map<String, dynamic>>[],
        });
      }
      if (request.method == 'GET' && path == '/auth/households/h1/invitations') {
        return _json(200, <Map<String, dynamic>>[]);
      }
      if (request.method == 'POST' && path == '/auth/households/h1/transfer-owner') {
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        expect(body['toUserId'], 'u2');
        transferred = true;
        return _json(200, <String>[]);
      }
      if (request.method == 'POST' && path == '/auth/switch') {
        switchRequest = request;
        // Nieuw token-pair in de body (ApiClient slaat die op) + de rol
        // is nu MEMBER — de backend heeft de rol uit de DB herlezen.
        return _json(200, {
          'accessToken': 'access-2',
          'refreshToken': 'refresh-2',
          'user': {
            'id': 'u1',
            'email': 'tonyl@voorbeeld.be',
            'name': 'Tony Lievens',
          },
          'households': [
            {
              'householdId': 'h1',
              'name': 'Testhuis',
              'role': 'MEMBER',
              'isCurrent': true,
            },
          ],
        });
      }
      if (request.method == 'GET' && path == '/recipes/allergens') {
        return _json(200, <Map<String, dynamic>>[]);
      }
      return _json(404, {'code': 'NOT_FOUND', 'message': 'Niet gevonden.'});
    });
    final auth = _auth(client);

    await tester.pumpWidget(_app(MembersPage(auth: auth)));
    await tester.pumpAndSettle();
    expect(find.text('Jij · Eigenaar'), findsOneWidget);

    // "Eigenaar maken" op Marie → bevestigingsdialoog → "Overdragen".
    await tester.tap(find.byTooltip('Eigenaar maken'));
    await tester.pumpAndSettle();
    expect(find.text('Eigenaar worden?'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Overdragen'));
    await tester.pumpAndSettle();

    // De transfer is verstuurd én de sessie is ververst — zonder de
    // switch-call had de app de oude OWNER-claim behouden.
    expect(switchRequest, isNotNull);
    expect(jsonDecode(switchRequest!.body)['householdId'], 'h1');

    // Sessie: wij zijn nu MEMBER in h1 (rol uit het switch-respons).
    expect(auth.session.currentHousehold?.role, HouseholdRole.member);

    // De pagina is verversd: wij lid, Marie eigenaar.
    expect(find.text('Jij · Lid'), findsOneWidget);
    expect(find.text('Eigenaar'), findsOneWidget);
    expect(find.text('Eigenaar is nu "Marie".'), findsOneWidget);
  });

  // ── Opslaglocaties (API.md §6) ──────────────────────────────────────────

  testWidgets('Opslaglocaties-pagina toont naam, ruimte en type',
      (tester) async {
    final client = MockClient((request) async {
      final path = request.url.path;
      if (request.method == 'GET' && path == '/stock/locations') {
        return _json(200, [
          {
            'id': 'l1',
            'householdId': 'h1',
            'type': 'IJSKAST',
            'name': 'Woonkeuken',
            'physicalLocation': 'keuken',
          },
          {
            'id': 'l2',
            'householdId': 'h1',
            'type': 'DIEPVRIEZER',
            'name': 'Bovenste vriezer',
            'physicalLocation': 'bijkeuken',
          },
        ]);
      }
      return _json(404, {'code': 'NOT_FOUND', 'message': 'Niet gevonden.'});
    });
    final auth = _auth(client);

    await tester.pumpWidget(_app(StorageLocationsPage(auth: auth)));
    await tester.pumpAndSettle();

    // Naam op zich + subtitle "ruimte · type" (v0.1.19).
    expect(find.text('Woonkeuken'), findsOneWidget);
    expect(find.text('keuken · IJskast'), findsOneWidget);
    expect(find.text('Bovenste vriezer'), findsOneWidget);
    expect(find.text('bijkeuken · Diepvriezer'), findsOneWidget);
  });

  testWidgets('Locatie toevoegen: dialoog → POST {name, type, physicalLocation}',
      (tester) async {
    final created = <Map<String, dynamic>>[
      {
        'id': 'l1',
        'householdId': 'h1',
        'type': 'IJSKAST',
        'name': 'Woonkeuken',
        'physicalLocation': 'keuken',
      },
    ];
    http.Request? postRequest;
    final client = MockClient((request) async {
      final path = request.url.path;
      if (request.method == 'GET' && path == '/stock/locations') {
        return _json(200, created);
      }
      if (request.method == 'POST' && path == '/stock/locations') {
        postRequest = request;
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        created.add({
          'id': 'l2',
          'householdId': 'h1',
          'type': body['type'],
          'name': body['name'],
          'physicalLocation': body['physicalLocation'],
        });
        return _json(201, created.last);
      }
      return _json(404, {'code': 'NOT_FOUND', 'message': 'Niet gevonden.'});
    });
    final auth = _auth(client);

    await tester.pumpWidget(_app(StorageLocationsPage(auth: auth)));
    await tester.pumpAndSettle();

    // Nieuwe locatie via de FAB + dialoog.
    await tester.tap(
        find.widgetWithText(FloatingActionButton, 'Locatie toevoegen'));
    await tester.pumpAndSettle();
    // Dialoog is open (eigen titel + Annuleren/Toevoegen-acties).
    expect(find.text('Annuleren'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, 'Toevoegen'), findsOneWidget);

    // Naam + fysieke locatie invullen + type "Diepvriezer" kiezen + aanmaken.
    await tester.enterText(
        find.widgetWithText(AppTextField, 'Naam'), 'Gazetenvriezer');
    await tester.enterText(
        find.widgetWithText(AppTextField, 'Fysieke locatie'), 'bijkeuken');
    await tester.tap(find.widgetWithText(ChoiceChip, 'Diepvriezer'));
    await tester.tap(find.widgetWithText(FilledButton, 'Toevoegen'));
    await tester.pumpAndSettle();

    // POST is verstuurd met naam + type + ruimte (contract §6, v0.1.19).
    final body = jsonDecode(postRequest!.body) as Map<String, dynamic>;
    expect(body['name'], 'Gazetenvriezer');
    expect(body['type'], 'DIEPVRIEZER');
    expect(body['physicalLocation'], 'bijkeuken');
    // De dialoog is gesloten en de lijst toont de nieuwe locatie.
    expect(find.text('Gazetenvriezer'), findsOneWidget);
    expect(find.text('bijkeuken · Diepvriezer'), findsOneWidget);
    expect(find.text('Woonkeuken'), findsOneWidget);
    expect(find.text('Opslaglocatie toegevoegd.'), findsOneWidget);
  });

  testWidgets('Locatie verwijderen: bevestiging → DELETE → lijst verversd',
      (tester) async {
    bool deleted = false;
    final client = MockClient((request) async {
      final path = request.url.path;
      if (request.method == 'GET' && path == '/stock/locations') {
        return _json(
            200,
            deleted
                ? <Map<String, dynamic>>[]
                : [
                    {
                      'id': 'l1',
                      'householdId': 'h1',
                      'type': 'KAST',
                      'name': 'Speceriskast',
                      'physicalLocation': 'keuken',
                    },
                  ]);
      }
      if (request.method == 'DELETE' &&
          path == '/stock/locations/l1') {
        deleted = true;
        return http.Response('', 204);
      }
      return _json(404, {'code': 'NOT_FOUND', 'message': 'Niet gevonden.'});
    });
    final auth = _auth(client);

    await tester.pumpWidget(_app(StorageLocationsPage(auth: auth)));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Verwijderen'));
    await tester.pumpAndSettle();
    expect(find.text('Opslaglocatie verwijderen?'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Verwijderen'));
    await tester.pumpAndSettle();

    expect(deleted, isTrue);
    expect(find.text('Speceriskast'), findsNothing);
    expect(find.text('"Speceriskast" verwijderd.'), findsOneWidget);
  });

  testWidgets('Locatie verwijderen: 409 (niet leeg) toont servermelding',
      (tester) async {
    final client = MockClient((request) async {
      final path = request.url.path;
      if (request.method == 'GET' && path == '/stock/locations') {
        return _json(200, [
          {
            'id': 'l1',
            'householdId': 'h1',
            'type': 'IJSKAST',
            'name': 'Woonkeuken',
            'physicalLocation': 'keuken',
          },
        ]);
      }
      if (request.method == 'DELETE' &&
          path == '/stock/locations/l1') {
        return _json(
            409,
            {
              'code': 'CONFLICT',
              'message':
                  'Deze locatie bevat nog voorraad — verwijder die eerst.',
            });
      }
      return _json(404, {'code': 'NOT_FOUND', 'message': 'Niet gevonden.'});
    });
    final auth = _auth(client);

    await tester.pumpWidget(_app(StorageLocationsPage(auth: auth)));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Verwijderen'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Verwijderen'));
    await tester.pumpAndSettle();

    // De 409-melding (contract §1.1) als snackbar; de locatie blijft staan.
    expect(
        find.text(
            'Deze locatie bevat nog voorraad — verwijder die eerst.'),
        findsOneWidget);
    expect(find.text('Woonkeuken'), findsOneWidget);
  });
}
