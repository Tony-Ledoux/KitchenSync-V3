import 'dart:async';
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
import 'package:frontend/features/auth/models/user.dart';
import 'package:frontend/features/auth/services/auth_service.dart';
import 'package:frontend/features/shopping/pages/shopping_page.dart';

/// Widget-tests voor de Boodschappen-tab (API.md §5 + §11, v0.1.34):
///
/// - [ShoppingPage]: leeg-/fout-/geladen-staat, afvinken, verwijderen,
///   alles-wissen, "door X"-labels;
/// - [AddItemSheet] (via de FAB): invoer + lokale voorvalidatie
///   (aantal zonder eenheid = fout, géén call) + succesvolle toevoeging;
/// - [MissingItemsSheet] (via de actieknop): items met `avoidedBy`-
///   waarschuwing, `mealsCount: 0`, `unavailable`-hint + toevoegen.
///
/// De SSE-route (`GET …/shoppinglist/events`) krijgt **503**: dan opent
/// de live-sync de stream niet (niet-200 = [ApiException], géén
/// `connected`-signaal) en is er géén reconnect-lus — de pagina toont
/// gewoon de (MockClient-)stand, wat precies gedekt is in
/// shopping_live_sync_test.dart.
void main() {
  setUp(() => ApiConfig.resetForTests());

  // ── Valse "server-side" boodschappenlijst ─────────────────────────────

  /// Item-JSON zoals §5 die stuurt (minimale vorm + optionele velden).
  Map<String, dynamic> itemJson(
    String id,
    String name, {
    bool checked = false,
    String? checkedBy,
    num? quantity,
    String? unit,
  }) {
    final j = <String, dynamic>{
      'id': id,
      'name': name,
      'checked': checked,
      'checkedBy': checkedBy,
      'addedBy': 'u1',
      'createdAt': '2026-12-18T10:00:${id.codeUnitAt(0) % 60}Z',
    };
    if (quantity != null) j['quantity'] = quantity;
    if (unit != null) j['unit'] = unit;
    return j;
  }

  http.Response json(int status, Object body) => http.Response(
        jsonEncode(body),
        status,
        headers: {'content-type': 'application/json'},
      );

  /// Bouwt de test-app: [ShoppingPage] met een MockClient-gateway.
  /// [route] = test-specifieke routes; de standaard-routes (SSE, leden,
  /// kinderen, 404) worden hier afgehandeld.
  Widget buildPage({
    required FutureOr<http.Response?> Function(http.BaseRequest) route,
  }) {
    final client = MockClient((request) async {
      final r = await route(request);
      if (r != null) return r;
      final path = request.url.path;
      if (request.method == 'GET' &&
          path == '/planning/shoppinglist/events') {
        // Stream niet te bereiken → géén live-sync, géén reconnect-lus.
        return json(
            503, {'code': 'CONTEXT_UNAVAILABLE', 'message': 'niet bereikbaar'});
      }
      if (request.method == 'GET' &&
          path == '/auth/households/h1/members') {
        return json(200, {
          'members': [
            {
              'userId': 'u1',
              'email': 'tony@voorbeeld.be',
              'name': 'Tony',
              'role': 'OWNER',
              'allergens': <String>[],
              'avoidProducts': <String>[],
            },
          ],
        });
      }
      if (request.method == 'GET' &&
          path == '/auth/households/h1/children') {
        return json(200, [
          {
            'childId': 'c1',
            'name': 'Finn',
            'allergens': <String>[],
            'avoidProducts': <String>[],
          },
        ]);
      }
      return json(404, {'code': 'NOT_FOUND', 'message': 'Onbekend.'});
    });

    final auth = AuthService(ApiClient(
        client: client, store: TokenStore(InMemoryTokenBackend())));
    auth.session.apply(LoginResult(
      user: const User(id: 'u1', email: 'tony@voorbeeld.be', name: 'Tony'),
      households: const [
        Household(
            id: 'h1', name: 'Testhuis', role: HouseholdRole.owner, isCurrent: true),
      ],
    ));
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
          colorScheme: ColorScheme.fromSeed(seedColor: Colors.indigo)),
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: const [Locale('nl')],
      home: Scaffold(body: ShoppingPage(auth: auth)),
    );
  }

  // ── Paginastaten ──────────────────────────────────────────────────────

  testWidgets('leeg: "Nog geen boodschappen" + actieknoppen + FAB',
      (tester) async {
    await tester.pumpWidget(buildPage(
        route: (request) async =>
            request.method == 'GET' &&
                request.url.path == '/planning/shoppinglist'
                ? json(200, {'items': <dynamic>[]})
                : null));
    await tester.pumpAndSettle();

    expect(find.text('Nog geen boodschappen.'), findsOneWidget);
    expect(find.text('Ontbrekende invullen'), findsOneWidget);
    expect(find.text('Toevoegen'), findsOneWidget); // FAB
    // Lege lijst → géén "Alles wissen"-knop.
    expect(find.text('Alles wissen'), findsNothing);
  });

  testWidgets('geladen: ongecheckt eerst, "Afgevinkt" met "door X"-label',
      (tester) async {
    await tester.pumpWidget(buildPage(
        route: (request) async =>
            request.method == 'GET' &&
                request.url.path == '/planning/shoppinglist'
                ? json(200, {
                    'items': [
                      itemJson('a', 'Kip', quantity: 500, unit: 'gram'),
                      itemJson('b', 'Eieren',
                          checked: true, checkedBy: 'u1'),
                    ],
                  })
                : null));
    await tester.pumpAndSettle();

    // Beide items + de hoeveelheid + de "door"-label (profielnaam uit
    // de leden-lookup, niet de ruwe id).
    expect(find.text('Kip'), findsOneWidget);
    expect(find.text('500 gram'), findsOneWidget);
    expect(find.text('Eieren'), findsOneWidget);
    expect(find.text('door Tony'), findsOneWidget);
    // Sectie-indeling.
    expect(find.text('Afgevinkt'), findsOneWidget);
    // "Alles wissen" verschijnt zodra er items zijn.
    expect(find.text('Alles wissen'), findsOneWidget);
  });

  testWidgets('fout bij laden → fout-staat met retry die slagt',
      (tester) async {
    var listCalls = 0;
    await tester.pumpWidget(buildPage(route: (request) async {
      if (request.method == 'GET' &&
          request.url.path == '/planning/shoppinglist') {
        listCalls++;
        if (listCalls == 1) {
          return json(500, {'code': 'INTERNAL', 'message': 'storing'});
        }
        return json(200, {'items': [itemJson('a', 'Melk')]});
      }
      return null;
    }));
    await tester.pumpAndSettle();

    expect(find.text('storing'), findsOneWidget);
    expect(find.text('Opnieuw proberen'), findsOneWidget);

    await tester.tap(find.text('Opnieuw proberen'));
    await tester.pumpAndSettle();

    expect(find.text('Melk'), findsOneWidget);
  });

  // ── Afvinken ──────────────────────────────────────────────────────────

  testWidgets('afvinken stuurt PATCH {checked:true} en item zakt omlaag',
      (tester) async {
    Map<String, dynamic>? lastPatch;
    var item = itemJson('a', 'Melk');
    await tester.pumpWidget(buildPage(route: (request) async {
      final path = request.url.path;
      if (request.method == 'GET' && path == '/planning/shoppinglist') {
        return json(200, {'items': [item]});
      }
      if (request.method == 'PATCH' &&
          path == '/planning/shoppinglist/a') {
        lastPatch = jsonDecode((request as http.Request).body)
            as Map<String, dynamic>;
        item = {...item, 'checked': true, 'checkedBy': 'u1'};
        return json(200, item);
      }
      return null;
    }));
    await tester.pumpAndSettle();

    expect(find.text('Melk'), findsOneWidget);
    expect(find.text('Afgevinkt'), findsNothing);

    await tester.tap(find.byType(Checkbox).first);
    await tester.pumpAndSettle();

    expect(lastPatch, {'checked': true}); // alleen het gevinkte veld
    // Re-sync'te: het item staat nu gecheckt met de "door"-label.
    expect(find.text('Afgevinkt'), findsOneWidget);
    expect(find.text('door Tony'), findsOneWidget);
    expect(tester.widgetList<Checkbox>(find.byType(Checkbox)).first.value,
        isTrue);
  });

  // ── Verwijderen / alles wissen ───────────────────────────────────────

  testWidgets('verwijderen: bevestigingsdialoog + DELETE …/{id}',
      (tester) async {
    var deleted = false;
    var item = itemJson('a', 'Melk');
    await tester.pumpWidget(buildPage(route: (request) async {
      final path = request.url.path;
      if (request.method == 'GET' && path == '/planning/shoppinglist') {
        return json(200, {'items': deleted ? <dynamic>[] : [item]});
      }
      if (request.method == 'DELETE' && path == '/planning/shoppinglist/a') {
        deleted = true;
        return http.Response('', 204);
      }
      return null;
    }));
    await tester.pumpAndSettle();
    expect(find.text('Melk'), findsOneWidget);

    // Delete-icoon (tooltip "Verwijderen").
    await tester.tap(find.byTooltip('Verwijderen'));
    await tester.pumpAndSettle();

    // Bevestigingsdialoog eerst — nog niets verwijderd.
    expect(find.text('Item verwijderen?'), findsOneWidget);
    expect(deleted, isFalse);

    await tester.tap(find.text('Verwijderen').last); // dialoogknop
    await tester.pumpAndSettle();

    expect(deleted, isTrue);
    expect(find.text('Melk'), findsNothing);
    expect(find.text('Nog geen boodschappen.'), findsOneWidget);
  });

  testWidgets('alles wissen: bevestiging + DELETE /planning/shoppinglist',
      (tester) async {
    var cleared = false;
    await tester.pumpWidget(buildPage(route: (request) async {
      final path = request.url.path;
      if (request.method == 'GET' && path == '/planning/shoppinglist') {
        return json(200, {
          'items': cleared ? <dynamic>[] : [itemJson('a', 'Melk')]
        });
      }
      if (request.method == 'DELETE' && path == '/planning/shoppinglist') {
        cleared = true;
        return http.Response('', 204);
      }
      return null;
    }));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Alles wissen'));
    await tester.pumpAndSettle();
    expect(find.text('Alles wissen?'), findsOneWidget);
    expect(cleared, isFalse);

    await tester.tap(find.text('Wissen'));
    await tester.pumpAndSettle();

    expect(cleared, isTrue);
    expect(find.text('Nog geen boodschappen.'), findsOneWidget);
  });

  testWidgets('alles wissen: annuleren doet niets', (tester) async {
    var cleared = false;
    await tester.pumpWidget(buildPage(route: (request) async {
      if (request.method == 'DELETE' &&
          request.url.path == '/planning/shoppinglist') {
        cleared = true;
        return http.Response('', 204);
      }
      return json(200, {'items': [itemJson('a', 'Melk')]});
    }));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Alles wissen'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Annuleren'));
    await tester.pumpAndSettle();

    expect(cleared, isFalse);
    expect(find.text('Melk'), findsOneWidget);
  });

  // ── AddItemSheet ──────────────────────────────────────────────────────

  testWidgets('item toevoegen: naam alleen → POST {name} → re-sync',
      (tester) async {
    Map<String, dynamic>? posted;
    final added = <Map<String, dynamic>>[itemJson('a', 'Melk')];
    await tester.pumpWidget(buildPage(route: (request) async {
      final path = request.url.path;
      if (request.method == 'GET' && path == '/planning/shoppinglist') {
        return json(200, {'items': added});
      }
      if (request.method == 'POST' && path == '/planning/shoppinglist') {
        posted = jsonDecode((request as http.Request).body)
            as Map<String, dynamic>;
        added.add(itemJson('b', 'Room'));
        return json(201, added.last);
      }
      return null;
    }));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Toevoegen')); // FAB
    await tester.pumpAndSettle();
    expect(find.text('Item toevoegen'), findsOneWidget); // het sheet

    await tester.enterText(find.byType(TextField).first, 'Room');
    await tester.pump();
    await tester.tap(find.text('Toevoegen').last); // sheet-knop
    await tester.pumpAndSettle();

    expect(posted, {'name': 'Room'});
    expect(find.text('Room'), findsOneWidget);
    expect(find.text('"Room" toegevoegd.'), findsOneWidget);
  });

  testWidgets('item toevoegen: aantal zonder eenheid → lokale fout, géén call',
      (tester) async {
    var posted = false;
    await tester.pumpWidget(buildPage(route: (request) async {
      if (request.method == 'POST' &&
          request.url.path == '/planning/shoppinglist') {
        posted = true;
        return json(201, itemJson('b', 'Room'));
      }
      return json(200, {'items': <dynamic>[]});
    }));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Toevoegen')); // FAB
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, 'Room');
    await tester.enterText(find.byType(TextField).at(1), '1,5');
    await tester.pump();
    await tester.tap(find.text('Toevoegen').last);
    await tester.pump();

    // Lokale voorvalidatie: foutmelding, het sheet blijft open.
    expect(find.text('Een aantal heeft een eenheid nodig (bv. "gram").'),
        findsOneWidget);
    expect(find.text('Item toevoegen'), findsOneWidget);
    expect(posted, isFalse);

    // Eenheid ingevuld → wél doorgestuurd (aantal + eenheid samen, §5).
    await tester.enterText(find.byType(TextField).at(2), 'liter');
    await tester.pump();
    await tester.tap(find.text('Toevoegen').last);
    await tester.pumpAndSettle();

    expect(posted, isTrue);
  });

  testWidgets('item toevoegen: server-400 → foutmelding in het sheet',
      (tester) async {
    await tester.pumpWidget(buildPage(route: (request) async {
      if (request.method == 'POST' &&
          request.url.path == '/planning/shoppinglist') {
        return json(400, {
          'code': 'VALIDATION_ERROR',
          'message': 'De naam is te lang (max 100 tekens).'
        });
      }
      return json(200, {'items': <dynamic>[]});
    }));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Toevoegen'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, 'x' * 101);
    await tester.pump();
    await tester.tap(find.text('Toevoegen').last);
    await tester.pumpAndSettle();

    // Lokale validatie vangt de lengte ook af (spiegel van de server) —
    // in elk geval: géén item toegevoegd, fout zichtbaar.
    expect(find.text('De naam is te lang (max 100 tekens).'), findsWidgets);
  });

  // ── MissingItemsSheet ─────────────────────────────────────────────────

  testWidgets('missing-items: items + avoidedBy-waarschuwing + toevoegen',
      (tester) async {
    var fromMissingCalls = 0;
    final added = <Map<String, dynamic>>[];
    await tester.pumpWidget(buildPage(route: (request) async {
      final path = request.url.path;
      if (request.method == 'GET' && path == '/planning/shoppinglist') {
        return json(200, {'items': added});
      }
      if (request.method == 'GET' && path == '/planning/missing-items') {
        return json(200, {
          'from': '2026-12-21',
          'mealsCount': 3,
          'items': [
            {'name': 'Kip', 'quantity': 1, 'unit': 'kg'},
            {
              'name': 'Room',
              'quantity': 0.5,
              'unit': 'liter',
              'avoidedBy': ['c1']
            },
          ],
          'unavailable': false,
        });
      }
      if (request.method == 'POST' &&
          path == '/planning/shoppinglist/from-missing') {
        fromMissingCalls++;
        added.add(itemJson('m1', 'Kip'));
        added.add(itemJson('m2', 'Room'));
        return json(200, {
          'added': added,
          'skipped': 0
        });
      }
      return null;
    }));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Ontbrekende invullen'));
    await tester.pumpAndSettle();

    // Voorkeuring met de avoidedBy-waarschuwing (1 profiel → "profiel").
    expect(find.text('Ontbrekende ingrediënten'), findsOneWidget);
    expect(find.text('Kip'), findsOneWidget);
    expect(find.text('1 kg'), findsOneWidget);
    expect(find.text('Room'), findsOneWidget);
    expect(find.text('⚠ Vermijdt door 1 profiel'), findsOneWidget);
    expect(find.text('2 items toevoegen'), findsOneWidget);

    await tester.tap(find.text('2 items toevoegen'));
    await tester.pumpAndSettle();

    expect(fromMissingCalls, 1);
    expect(find.text('Kip'), findsOneWidget);
    expect(find.text('2 toegevoegd aan de lijst.'), findsOneWidget);
  });

  testWidgets('missing-items: mealsCount 0 → "niets gepland"-info',
      (tester) async {
    await tester.pumpWidget(buildPage(route: (request) async {
      if (request.method == 'GET' &&
          request.url.path == '/planning/missing-items') {
        return json(200, {
          'from': '2026-12-21',
          'mealsCount': 0,
          'items': <dynamic>[],
          'unavailable': false,
        });
      }
      return json(200, {'items': <dynamic>[]});
    }));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Ontbrekende invullen'));
    await tester.pumpAndSettle();

    expect(
      find.text(
          'Er staat nog niets gepland in de komende week — dus is er ook niets om te kopen.'),
      findsOneWidget,
    );
    expect(find.textContaining('items toevoegen'), findsNothing);
  });

  testWidgets('missing-items: unavailable → hint, géén "niets ontbreekt"',
      (tester) async {
    await tester.pumpWidget(buildPage(route: (request) async {
      if (request.method == 'GET' &&
          request.url.path == '/planning/missing-items') {
        return json(200, {
          'from': '2026-12-21',
          'mealsCount': 2,
          'items': <dynamic>[],
          'unavailable': true,
        });
      }
      return json(200, {'items': <dynamic>[]});
    }));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Ontbrekende invullen'));
    await tester.pumpAndSettle();

    expect(
      find.text('De voorraad of recepten zijn nu niet te raadplegen.'),
      findsOneWidget,
    );
    expect(find.textContaining('toevoegen'), findsNothing);
  });
}
