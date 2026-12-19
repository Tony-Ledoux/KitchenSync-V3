import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:frontend/core/data/api_client.dart';
import 'package:frontend/core/data/api_config.dart';
import 'package:frontend/core/data/cache_config.dart';
import 'package:frontend/core/data/token_backend.dart';
import 'package:frontend/core/data/token_store.dart';
import 'package:frontend/core/widgets/app_text_field.dart';
import 'package:frontend/features/auth/models/user.dart';
import 'package:frontend/features/auth/services/auth_service.dart';
import 'package:frontend/features/files/services/file_service.dart';
import 'package:frontend/features/inventory/widgets/add_item_sheet.dart';
import 'package:frontend/features/products/services/household_product_service.dart';
import 'package:frontend/features/products/widgets/product_form_sheet.dart';
import 'package:frontend/features/products/pages/products_page.dart';
import 'package:frontend/features/settings/models/product.dart';
import 'package:frontend/features/settings/services/allergen_master_service.dart';
import 'package:frontend/features/settings/widgets/avatar_picker_sheet.dart';

/// Tests voor de Producten-tab (API.md §4, v0.1.15/16): lijst van
/// huishoud-producten, toevoegen (form-sheet met foto/allergenen/
/// bewaarregels), verwijderen (bevestiging + soft-delete).
///
/// De [ImagePicker] is een platform-plugin (geen unit-test-kanaal) —
/// de foto-flow test daarom met de injecteerbare [ProductFormSheet.pickPhoto].
http.Response _json(int status, Object body) => http.Response(
      jsonEncode(body),
      status,
      headers: {'content-type': 'application/json'},
    );

/// Geldige 1×1 transparante PNG (zie [profile_page_test]): decodeerbaar
/// voor [Image.memory] in de testomgeving.
const List<int> _kProductPng = <int>[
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

const List<Map<String, dynamic>> _masterList = [
  {'id': 'gluten', 'name': 'Gluten', 'examples': ['brood', 'pasta']},
  {'id': 'melk', 'name': 'Melk', 'examples': ['kaas', 'boter']},
];

const List<Map<String, dynamic>> _categories = [
  {'id': 'zuivel', 'name': 'Zuivel'},
  {'id': 'bakkerij', 'name': 'Bakkerij'},
];

/// Eén globale (ge-seedde) catalogus-product, mét foto-tile.
Map<String, dynamic> _melk() => {
      'id': 'p-melk',
      'global': true,
      'name': 'Melk',
      'category': 'zuivel',
      'unit': 'liter',
      'units': <dynamic>[],
      'allergens': ['melk'],
      'photoRef': 'files/public/catalog/melk.png',
    };

/// Eén globale (ge-seedde) catalogus-product in een andere categorie
/// (voor de categorie-filter-tests).
Map<String, dynamic> _rijst() => {
      'id': 'p-rijst',
      'global': true,
      'name': 'Rijst',
      'category': 'bakkerij',
      'unit': 'gram',
      'units': <dynamic>[],
      'allergens': <String>[],
    };

/// Eén eigen huishoud-product (met foto + bewaarregels).
Map<String, dynamic> _mozzarella() => {
      'id': 'p1',
      'global': false,
      'name': 'Mozzarella',
      'category': 'zuivel',
      'unit': 'stuk',
      'units': <dynamic>[],
      'allergens': ['melk'],
      'photoRef': 'files/h1/products/uuid-1.png',
      'storage': {
        'preferred': 'IJSKAST',
        'closed': {'IJSKAST': 'EXP', 'KAST': 'P3M'},
        'open': {'IJSKAST': 'P7D'},
      },
    };

Map<String, dynamic> _page(List<Map<String, dynamic>> content) => {
      'content': content,
      'totalElements': content.length,
      'totalPages': 1,
      'page': 0,
      'size': 100,
    };

/// Mock-gateway voor formulier-tests: levert de masterlijsten (categorieën,
/// allergenen) en vangt de `POST /recipes/products`-body op via [setCreated];
/// [getCreated] wordt voor de product-GET gebruikt (het product staat na de
/// POST "in de server").
http.Response _formGateway(
  http.Request request, {
  required Map<String, dynamic>? Function() getCreated,
  required void Function(Map<String, dynamic>) setCreated,
}) {
  final path = request.url.path;
  if (request.method == 'GET' && path == '/recipes/products') {
    final body = getCreated();
    return _json(200, _page(body == null
        ? const <Map<String, dynamic>>[]
        : [{'id': 'p-new', 'global': false, ...body}]));
  }
  if (request.method == 'GET' && path == '/recipes/product-categories') {
    return _json(200, _categories);
  }
  if (request.method == 'GET' && path == '/recipes/allergens') {
    return _json(200, _masterList);
  }
  if (request.method == 'POST' && path == '/recipes/products') {
    setCreated(Map<String, dynamic>.from(jsonDecode(request.body)));
    return _json(201, {'id': 'p-new', 'global': false});
  }
  return _json(404, {'code': 'NOT_FOUND', 'message': 'Onbekend.'});
}

/// Test-harness: `Scaffold` vereist omdat [AppSnackbar] via
/// `ScaffoldMessenger.showSnackBar` presenteert (geen Scaffold = assertion).
Widget _app(Widget page) => MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: ThemeData(colorScheme: ColorScheme.fromSeed(seedColor: Colors.indigo)),
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: const [Locale('nl')],
      home: Scaffold(body: page),
    );

/// Sessie met één actief huishouden + een mock-gateway [handler].
AuthService _auth(http.Client client) {
  final auth = AuthService(
      ApiClient(client: client, store: TokenStore(InMemoryTokenBackend())));
  auth.session.apply(LoginResult(
    user: const User(
      id: 'u1',
      email: 'tonyl@voorbeeld.be',
      name: 'Tony Lievens',
    ),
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

void main() {
  setUp(() => ApiConfig.resetForTests());

  group('Producten-pagina (lijst)', () {
    testWidgets(
        'toont eigen producten met categorie, eenheid en bewaarregels',
        (tester) async {
      final auth = _auth(MockClient((request) async {
        if (request.method == 'GET' &&
            request.url.path == '/recipes/products') {
          return _json(200, _page([_mozzarella()]));
        }
        if (request.method == 'GET' &&
            request.url.path == '/recipes/product-categories') {
          return _json(200, _categories);
        }
        if (request.method == 'GET' && request.url.path.startsWith('/files/')) {
          return http.Response.bytes(_kProductPng, 200,
              headers: {'content-type': 'image/png'});
        }
        return _json(404, {'code': 'NOT_FOUND', 'message': 'Onbekend.'});
      }));

      await tester.pumpWidget(_app(ProductsPage(auth: auth)));
      await tester.pumpAndSettle();

      // Naam + "categorie · eenheid" + de bewaarregels-samenvatting.
      expect(find.text('Mozzarella'), findsOneWidget);
      expect(find.text('Zuivel · stuk'), findsOneWidget);
      expect(
          find.text('Voorkeur IJskast · IJskast: tot de vervaldatum · '
              'Kast: 3 maanden · IJskast na openen: 7 dagen'),
          findsOneWidget);

      // Foto geladen (1×1-PNG); het delete-icoon is aanwezig.
      expect(find.byType(Image), findsOneWidget);
      expect(find.byTooltip('Product verwijderen'), findsOneWidget);

      // FAB "Product toevoegen" staat in de lijst.
      expect(find.widgetWithText(FloatingActionButton, 'Product toevoegen'),
          findsOneWidget);
    });

    testWidgets('verwijderen vraagt bevestiging en roept DELETE aan',
        (tester) async {
      // Mutabele "server-side" state: na de DELETE is de lijst leeg.
      List<Map<String, dynamic>> db = [_mozzarella()];
      final calls = <http.Request>[];
      final auth = _auth(MockClient((request) async {
        calls.add(request);
        final path = request.url.path;
        if (request.method == 'GET' && path == '/recipes/products') {
          return _json(200, _page(db));
        }
        if (request.method == 'DELETE' && path == '/recipes/products/p1') {
          db = [];
          return http.Response('', 204);
        }
        if (request.method == 'DELETE' && path.startsWith('/files/')) {
          return http.Response('', 204);
        }
        return _json(404, {'code': 'NOT_FOUND', 'message': 'Onbekend.'});
      }));

      await tester.pumpWidget(_app(ProductsPage(auth: auth)));
      await tester.pumpAndSettle();
      expect(find.text('Mozzarella'), findsOneWidget);

      // Delete → bevestigingsdialoog (geen directe verwijdering).
      await tester.tap(find.byTooltip('Product verwijderen'));
      await tester.pumpAndSettle();
      expect(find.text('Product verwijderen?'), findsOneWidget);
      expect(find.text('Mozzarella'), findsWidgets); // lijst én dialoog

      // Annuleren eerst: de DELETE mag nog níét zijn aangeroepen.
      await tester.tap(find.widgetWithText(TextButton, 'Annuleren'));
      await tester.pumpAndSettle();
      expect(find.text('Mozzarella'), findsOneWidget);
      expect(
          calls.where((c) => c.method == 'DELETE' && c.url.path.startsWith('/recipes/products')),
          isEmpty);

      // Bevestigen: DELETE + opruimen foto + lege lijst + bevestiging.
      await tester.tap(find.byTooltip('Product verwijderen'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Verwijderen'));
      await tester.pumpAndSettle();

      final deletes = calls
          .where((c) =>
              c.method == 'DELETE' &&
              (c.url.path == '/recipes/products/p1' ||
                  c.url.path.startsWith('/files/')))
          .toList();
      expect(deletes.length, 2,
          reason: 'DELETE product én opruimen foto-bestand: $calls');

      expect(find.text('Nog geen producten.'), findsOneWidget);
      // Snackbar "verwijderd" — al weg na pumpAndSettle (5 s fake-time),
      // dus de bevestiging is impliciet via de lege lijst + de calls.
    });
  });

  group('In de voorraad zetten (kaart-actie → AddItemSheet)', () {
    testWidgets(
        'opent de sheet met het product al toegepast en slaat het op',
        (tester) async {
      Map<String, dynamic>? body;
      final auth = _auth(MockClient((request) async {
        // POST eerst: de GET-branche (zelfde pad) mag de create-call
        // niet afvangen.
        if (request.method == 'POST' &&
            request.url.path == '/stock/inventory') {
          body = Map<String, dynamic>.from(jsonDecode(request.body));
          return _json(201, {
            'id': 'i-new',
            'locationId': 'loc-k',
            'productId': 'p1',
            'customName': null,
            'unit': 'stuk',
            'quantity': 1,
            'expiresAt': null,
            'source': null,
            'createdAt':
                DateTime(2026, 12, 16, 8).toIso8601String(),
            'thawed': false,
            'openedAt': null,
            'placedAt': DateTime(2026, 12, 16, 8).toIso8601String(),
          });
        }
        if (request.method == 'GET' && request.url.path == '/stock/locations') {
          return _json(200, [
            {'id': 'loc-k', 'householdId': 'h1', 'type': 'IJSKAST',
             'name': 'Koelkast', 'physicalLocation': 'keuken'},
          ]);
        }
        if (request.method == 'GET' && request.url.path == '/recipes/products') {
          return _json(200, _page([_mozzarella()]));
        }
        if (request.method == 'GET' &&
            request.url.path == '/recipes/product-categories') {
          return _json(200, _categories);
        }
        if (request.method == 'GET' && request.url.path.startsWith('/files/')) {
          return http.Response.bytes(_kProductPng, 200,
              headers: {'content-type': 'image/png'});
        }
        return _json(404, {'code': 'NOT_FOUND', 'message': 'Onbekend.'});
      }));

      await tester.pumpWidget(_app(ProductsPage(auth: auth)));
      await tester.pumpAndSettle();
      expect(find.text('Mozzarella'), findsOneWidget);
      // De kaart-actie staat (ook voor eigen producten, naast bewerken).
      expect(find.byTooltip('In de voorraad zetten'), findsOneWidget);

      // Kaart-actie → AddItemSheet in Product-modus, product toegepast.
      await tester.tap(find.byTooltip('In de voorraad zetten'));
      await tester.pumpAndSettle();
      expect(find.byType(AddItemSheet), findsOneWidget);

      // De productnaam is de **waarde** van het veld (niet de hint)…
      final productField = tester.widget<TextField>(
          find.byWidgetPredicate((w) =>
              w is TextField && w.decoration?.labelText == 'Product'));
      expect((productField.controller as TextEditingController).text,
          'Mozzarella');
      // …de hoeveelheid is voorgevuld (aantal = 1) met de basis-eenheid
      // van het product, en de voorkeurslocatie (IJSKAST = 'Koelkast')
      // is al geselecteerd.
      final quantityField = tester.widget<TextField>(find.byWidgetPredicate(
          (w) => w is TextField && w.decoration?.labelText == 'Aantal'));
      expect((quantityField.controller as TextEditingController).text, '1');
      final unitField = tester.widget<TextField>(find.byWidgetPredicate(
          (w) => w is TextField && w.decoration?.labelText == 'Eenheid'));
      expect((unitField.controller as TextEditingController).text, 'stuk');
      expect(find.text('Koelkast'), findsOneWidget);
      // Voorkeur geselecteerd → de 2-uur-hint (Inname) is afwezig.
      expect(find.textContaining('Zet het binnen 2 uur'), findsNothing);

      // Opslaan → POST met productId + voorvulde hoeveelheid + locatie.
      await tester.tap(find.widgetWithText(FilledButton, 'Toevoegen'));
      await tester.pumpAndSettle();

      expect(body, isNotNull);
      expect(body!['productId'], 'p1');
      expect(body!['quantity'], 1);
      expect(body!['unit'], 'stuk');
      expect(body!['locationId'], 'loc-k');
      expect(body!.containsKey('customName'), isFalse);

      expect(find.text('Toegevoegd aan de voorraad.'), findsOneWidget);
      expect(find.byType(AddItemSheet), findsNothing);
    });
  });

  group('Product-formulier (toevoegen)', () {
    testWidgets('validatie blokkeert lege naam/categorie/eenheid',
        (tester) async {
      final calls = <http.Request>[];
      final auth = _auth(MockClient((request) async {
        calls.add(request);
        if (request.method == 'GET' &&
            request.url.path == '/recipes/products') {
          return _json(200, _page([]));
        }
        if (request.method == 'GET' &&
            request.url.path == '/recipes/product-categories') {
          return _json(200, _categories);
        }
        if (request.method == 'GET' && request.url.path == '/recipes/allergens') {
          return _json(200, _masterList);
        }
        return _json(404, {'code': 'NOT_FOUND', 'message': 'Onbekend.'});
      }));

      await tester.pumpWidget(_app(ProductsPage(auth: auth)));
      await tester.pumpAndSettle();

      // Form-sheet openen en direct "Toevoegen" (alles leeg).
      await tester.tap(
          find.widgetWithText(FloatingActionButton, 'Product toevoegen'));
      await tester.pumpAndSettle();
      expect(find.text('Product toevoegen'), findsWidgets); // titel + FAB

      // Form.validate() toont alle fouten tegelijk.
      await tester.tap(find.widgetWithText(FilledButton, 'Toevoegen'));
      await tester.pump();
      expect(find.text('Geef het product een naam.'), findsOneWidget);
      expect(
          find.text('Kies een categorie uit de masterlist.'), findsOneWidget);
      expect(find.text('Geef de basis-eenheid op (bv. stuks, gram).'),
          findsOneWidget);

      // Naam oplossen → de naamfout verdwijnt (onUserInteraction).
      await tester
          .enterText(find.widgetWithText(AppTextField, 'Naam'), 'Mozzarella');
      await tester.pump();
      expect(find.text('Geef het product een naam.'), findsNothing);
      expect(find.text('Kies een categorie uit de masterlist.'), findsOneWidget);

      // Categorie kiezen → de volgende fout is de eenheid. De pagina
      // heeft óók een 'Categorie'-dropdown → de finder scopen op het
      // formulier.
      final categorie = find.descendant(
          of: find.byType(ProductFormSheet),
          matching: find.widgetWithText(
              DropdownButtonFormField<String?>, 'Categorie'));
      await tester.tap(categorie);
      await tester.pumpAndSettle();
      // Het menu-item, niet de dropdown op de pagina erachter.
      await tester.tap(find.widgetWithText(DropdownMenuItem<String?>, 'Zuivel'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Toevoegen'));
      await tester.pump();
      expect(find.text('Geef de basis-eenheid op (bv. stuks, gram).'),
          findsOneWidget);
      expect(
          calls.where((c) => c.method == 'POST' && c.url.path == '/recipes/products'),
          isEmpty);
    });

    testWidgets('aanmaken stuurt POST met naam/categorie/eenheid/opslag',
        (tester) async {
      Map<String, dynamic>? created; // de opgestuurde request-body
      Map<String, dynamic>? serverProduct; // vol product (met id) voor de GET
      final auth = _auth(MockClient((request) async {
        final path = request.url.path;
        if (request.method == 'GET' && path == '/recipes/products') {
          return _json(
              200, _page(serverProduct == null ? [] : [serverProduct!]));
        }
        if (request.method == 'GET' && path == '/recipes/product-categories') {
          return _json(200, _categories);
        }
        if (request.method == 'GET' && path == '/recipes/allergens') {
          return _json(200, _masterList);
        }
        if (request.method == 'POST' && path == '/recipes/products') {
          final body = Map<String, dynamic>.from(jsonDecode(request.body));
          created = body;
          serverProduct = {
            'id': 'p-new',
            'global': false,
            ...body,
          };
          return _json(201, serverProduct!);
        }
        return _json(404, {'code': 'NOT_FOUND', 'message': 'Onbekend.'});
      }));

      await tester.pumpWidget(_app(ProductsPage(auth: auth)));
      await tester.pumpAndSettle();

      await tester.tap(
          find.widgetWithText(FloatingActionButton, 'Product toevoegen'));
      await tester.pumpAndSettle();

      // Naam + eenheid invullen.
      await tester.enterText(find.widgetWithText(AppTextField, 'Naam'), 'Mozzarella');
      await tester.enterText(find.widgetWithText(AppTextField, 'Eenheid'), 'stuk');

      // Categorie uit de masterlist-dialoog kiezen. De pagina heeft
      // óók een 'Categorie'-dropdown → de finder scopen op het formulier.
      final categorie = find.descendant(
          of: find.byType(ProductFormSheet),
          matching: find.widgetWithText(
              DropdownButtonFormField<String?>, 'Categorie'));
      await tester.ensureVisible(categorie);
      await tester.pumpAndSettle();
      await tester.tap(categorie);
      await tester.pumpAndSettle();
      // Het menu-item, niet de dropdown op de pagina erachter.
      await tester.tap(find.widgetWithText(DropdownMenuItem<String?>, 'Zuivel'));
      await tester.pumpAndSettle();

      // Opslagregels per locatie: de eerste locatiegroep is IJskast
      // (enum-volgorde); daar "Gesloten product" = tot de vervaldatum.
      // De sheet is scrollbaar → eerst zichtbaar maken (de opslagregels
      // staan diep in het formulier).
      final ijskastGesloten = find
          .widgetWithText(DropdownButtonFormField<String>, 'Gesloten product')
          .first;
      await tester.ensureVisible(ijskastGesloten);
      await tester.pumpAndSettle();
      await tester.tap(ijskastGesloten);
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Tot de vervaldatum'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Tot de vervaldatum'));
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(FilledButton, 'Toevoegen'));
      await tester.pumpAndSettle();

      expect(created, isNotNull, reason: 'POST /recipes/products ontbreekt');
      expect(created!['name'], 'Mozzarella');
      expect(created!['category'], 'zuivel');
      expect(created!['unit'], 'stuk');
      final storage = created!['storage'] as Map<String, dynamic>;
      expect(storage['preferred'], 'KAST',
          reason: 'standaard-voorkeur KAST');
      expect(storage['closed'], {'IJSKAST': 'EXP'});

      // Na succes: terug in de lijst met het nieuwe product.
      expect(find.text('Mozzarella'), findsOneWidget);
    });

    testWidgets('allergenen toewijzen via "Beheren" (geen crash)',
        (tester) async {
      // Regressie: de allergen-picker crashtte het formulier met
      // `LateInitializationError` — `_allergens` was `late final` en de
      // picker-afhandeling herassigneerde hem.
      Map<String, dynamic>? created;
      final auth = _auth(MockClient((request) async => _formGateway(request,
          getCreated: () => created,
          setCreated: (body) => created = body)));

      await tester.pumpWidget(_app(ProductsPage(auth: auth)));
      await tester.pumpAndSettle();

      await tester.tap(
          find.widgetWithText(FloatingActionButton, 'Product toevoegen'));
      await tester.pumpAndSettle();

      await tester.enterText(find.widgetWithText(AppTextField, 'Naam'), 'Brie');
      await tester.enterText(
          find.widgetWithText(AppTextField, 'Eenheid'), 'stuk');
      final categorie = find.descendant(
          of: find.byType(ProductFormSheet),
          matching: find.widgetWithText(
              DropdownButtonFormField<String?>, 'Categorie'));
      await tester.pumpAndSettle();
      await tester.tap(categorie);
      await tester.pumpAndSettle();
      // Het menu-item, niet de dropdown op de pagina erachter.
      await tester.tap(find.widgetWithText(DropdownMenuItem<String?>, 'Zuivel'));
      await tester.pumpAndSettle();

      // "Beheren" → allergen-picker (bottom sheet) met de masterlist.
      final beheren = find.widgetWithText(TextButton, 'Beheren');
      await tester.ensureVisible(beheren);
      await tester.pumpAndSettle();
      await tester.tap(beheren);
      await tester.pumpAndSettle();

      // "Gluten" aanselecteren (toogles) → "Klaar" retourneert de
      // volledige nieuwe selectie naar het formulier.
      await tester.tap(find.text('Gluten'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Klaar'));
      await tester.pumpAndSettle();

      // De chip toont de naam uit de masterlist.
      expect(find.text('Gluten'), findsOneWidget);

      await tester.tap(find.widgetWithText(FilledButton, 'Toevoegen'));
      await tester.pumpAndSettle();

      expect(created, isNotNull, reason: 'POST /recipes/products ontbreekt');
      expect(created!['allergens'], ['gluten']);
    });

    testWidgets('voorkeurslocatie-chip is selecteerbaar (niet "locked")',
        (tester) async {
      // Regressie: de voorkeurslocatie-chips reageerden niet — `_preferred`
      // was `late final` en het tikken gaf dezelfde `LateInitializationError`.
      Map<String, dynamic>? created;
      final auth = _auth(MockClient((request) async => _formGateway(request,
          getCreated: () => created,
          setCreated: (body) => created = body)));

      await tester.pumpWidget(_app(ProductsPage(auth: auth)));
      await tester.pumpAndSettle();

      await tester.tap(
          find.widgetWithText(FloatingActionButton, 'Product toevoegen'));
      await tester.pumpAndSettle();

      await tester
          .enterText(find.widgetWithText(AppTextField, 'Naam'), 'Roomkaas');
      await tester.enterText(
          find.widgetWithText(AppTextField, 'Eenheid'), 'gram');
      final categorie = find.descendant(
          of: find.byType(ProductFormSheet),
          matching: find.widgetWithText(
              DropdownButtonFormField<String?>, 'Categorie'));
      await tester.pumpAndSettle();
      await tester.tap(categorie);
      await tester.pumpAndSettle();
      // Het menu-item, niet de dropdown op de pagina erachter.
      await tester.tap(find.widgetWithText(DropdownMenuItem<String?>, 'Zuivel'));
      await tester.pumpAndSettle();

      // Standaard-voorkeur is Kast; de IJskast-chip is dus niet geselecteerd.
      final ijskastChip = find.widgetWithText(ChoiceChip, 'IJskast');
      await tester.ensureVisible(ijskastChip);
      await tester.pumpAndSettle();
      expect(tester.widget<ChoiceChip>(ijskastChip).selected, isFalse);

      // Tikken wisselt de selectie (en toont het chip als geselecteerd).
      await tester.tap(ijskastChip);
      await tester.pumpAndSettle();
      expect(tester.widget<ChoiceChip>(ijskastChip).selected, isTrue);

      await tester.tap(find.widgetWithText(FilledButton, 'Toevoegen'));
      await tester.pumpAndSettle();

      expect(created, isNotNull, reason: 'POST /recipes/products ontbreekt');
      final storage = created!['storage'] as Map<String, dynamic>;
      expect(storage['preferred'], 'IJSKAST');
    });
  });

  group('Foto-flow (ProductFormSheet met fake picker)', () {
    testWidgets('galerij → validatie → upload (scope=products) → ref',
        (tester) async {
      final calls = <http.Request>[];
      final client = MockClient((request) async {
        calls.add(request);
        if (request.method == 'POST' && request.url.path == '/files') {
          final body = utf8.decode(request.bodyBytes, allowMalformed: true);
          if (!body.contains('name="scope"') || !body.contains('products')) {
            return _json(400, {
              'code': 'VALIDATION_ERROR',
              'message': 'Scope ontbreekt.',
            });
          }
          return _json(
              201, {'ref': 'files/h1/products/uuid-1.png'});
        }
        if (request.method == 'GET' && request.url.path == '/recipes/allergens') {
          return _json(200, _masterList);
        }
        if (request.method == 'GET' && request.url.path.startsWith('/files/')) {
          return http.Response.bytes(_kProductPng, 200,
              headers: {'content-type': 'image/png'});
        }
        return _json(404, {'code': 'NOT_FOUND', 'message': 'Onbekend.'});
      });

      final api =
          ApiClient(client: client, store: TokenStore(InMemoryTokenBackend()));
      final services = _FormServices(api);

      // Fake picker: géén platform-kanaal, direct de 1×1-PNG.
      Future<List<int>?> fakePick(AvatarSource source) async => _kProductPng;

      await tester.pumpWidget(_app(ProductFormSheet(
        service: services.products,
        categories: _categories
            .map((c) =>
                ProductCategory(id: c['id'] as String, name: c['name'] as String))
            .toList(),
        allergenService: services.allergens,
        files: services.files,
        pickPhoto: fakePick,
      )));
      await tester.pumpAndSettle();

      // "Foto toevoegen" → kiesdialoog → "Kies uit galerij". De knop
      // staat diep in de scrollbare sheet → eerst zichtbaar maken.
      final fotoKnop = find.widgetWithText(OutlinedButton, 'Foto toevoegen');
      await tester.ensureVisible(fotoKnop);
      await tester.pumpAndSettle();
      await tester.tap(fotoKnop);
      await tester.pumpAndSettle();
      expect(find.text('Foto wijzigen'), findsOneWidget);
      await tester.tap(find.text('Kies uit galerij'));
      await tester.pumpAndSettle();

      final upload = calls
          .where((c) => c.method == 'POST' && c.url.path == '/files')
          .toList();
      expect(upload, hasLength(1));
      final body = utf8.decode(upload.single.bodyBytes, allowMalformed: true);
      expect(body, contains('name="scope"'));
      expect(body, contains('products'));
      expect(body, contains('name="file"'));

      // De ref is nu in de tile zichtbaar (1×1-PNG).
      expect(find.byType(Image), findsOneWidget);
    });

    testWidgets('ongeldige afbeelding → foutmelding, géén upload',
        (tester) async {
      final calls = <http.Request>[];
      final client = MockClient((request) async {
        calls.add(request);
        if (request.method == 'GET' && request.url.path == '/recipes/allergens') {
          return _json(200, _masterList);
        }
        return _json(404, {'code': 'NOT_FOUND', 'message': 'Onbekend.'});
      });

      final api =
          ApiClient(client: client, store: TokenStore(InMemoryTokenBackend()));
      final services = _FormServices(api);

      // Onherkenbare bytes (géén JPEG/PNG magic number).
      Future<List<int>?> badPick(AvatarSource source) async =>
          [0x01, 0x02, 0x03, 0x04];

      await tester.pumpWidget(_app(ProductFormSheet(
        service: services.products,
        categories: const <ProductCategory>[],
        allergenService: services.allergens,
        files: services.files,
        pickPhoto: badPick,
      )));
      await tester.pumpAndSettle();

      final fotoKnop = find.widgetWithText(OutlinedButton, 'Foto toevoegen');
      await tester.ensureVisible(fotoKnop);
      await tester.pumpAndSettle();
      await tester.tap(fotoKnop);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Kies uit galerij'));
      await tester.pumpAndSettle();

      expect(find.text('Alleen JPG- of PNG-afbeeldingen zijn toegestaan.'),
          findsOneWidget);
      expect(
          calls.where((c) => c.method == 'POST' && c.url.path == '/files'),
          isEmpty);
    });
  });

  group('Gecombineerde lijst (globale producten)', () {
    testWidgets(
        'toont globale producten in de lijst, alleen-lezen (FAB wél)',
        (tester) async {
      final calls = <http.Request>[];
      final auth = _auth(MockClient((request) async {
        calls.add(request);
        final url = request.url;
        if (request.method == 'GET' && url.path == '/recipes/products') {
          // Eén gecombineerde ophaling **zonder** `scope` (API.md §4):
          // globale catalogus + eigen huishoud in dezelfde lijst.
          return _json(200, _page([_melk(), _mozzarella()]));
        }
        if (request.method == 'GET' &&
            url.path == '/recipes/product-categories') {
          return _json(200, _categories);
        }
        if (request.method == 'GET' && url.path.startsWith('/files/')) {
          return http.Response.bytes(_kProductPng, 200,
              headers: {'content-type': 'image/png'});
        }
        return _json(404, {'code': 'NOT_FOUND', 'message': 'Onbekend.'});
      }));

      await tester.pumpWidget(_app(ProductsPage(auth: auth)));
      await tester.pumpAndSettle();

      // Beide bronnen in één lijst (eigen + globale catalogus).
      expect(find.text('Mozzarella'), findsOneWidget);
      expect(find.text('Melk'), findsOneWidget);
      // De ophaling is mixed-scope: géén `scope`-param in de query.
      expect(
          calls.where((c) =>
              c.url.path == '/recipes/products' &&
              c.url.queryParameters.containsKey('scope')),
          isEmpty);

      // Eigen product: bewerken én verwijderen op de kaart. De globale
      // catalogus is alleen-lezen (PATCH/DELETE → 404, API.md §4), dus
      // er staat per pagina slechts één bewerken/verwijderen-knoppaar.
      expect(find.byTooltip('Product bewerken'), findsOneWidget);
      expect(find.byTooltip('Product verwijderen'), findsOneWidget);
      // De "Product toevoegen"-FAB is altijd zichtbaar (toevoegen is een
      // huishoud-operatie, onafhankelijk van de catalogus).
      expect(find.widgetWithText(FloatingActionButton, 'Product toevoegen'),
          findsOneWidget);
    });
  });

  group('Filters (naam + categorie, server-side)', () {
    // De caches zijn statisch (per isolate) — tussen tests resetten,
    // anders levert een vorige "ongefilterde" load hier de stale lijst.
    setUp(() => CacheConfig.resetForTests());

    testWidgets(
        'zoekveld + categorie-chip filteren server-side (gecombineerde lijst)',
        (tester) async {
      final queries = <Uri>[];
      final auth = _auth(MockClient((request) async {
        final url = request.url;
        if (request.method == 'GET' && url.path == '/recipes/products') {
          // De mock-gateway "is" de server: zelfde filter-logica
          // (case-insensitieve naam-match + categorie-id, API.md §4).
          // Eén gecombineerde lijst: eigen + globale producten.
          queries.add(url);
          var items = <Map<String, dynamic>>[
            _mozzarella(), // eigen (zuivel)
            _melk(), // globale catalogus (zuivel)
            _rijst(), // globale catalogus (bakkerij)
          ];
          final search =
              (url.queryParameters['search'] ?? '').toLowerCase();
          if (search.isNotEmpty) {
            items = items
                .where((p) =>
                    (p['name'] as String).toLowerCase().contains(search))
                .toList();
          }
          final cat = url.queryParameters['category'];
          if (cat != null && cat.isNotEmpty) {
            items = items.where((p) => p['category'] == cat).toList();
          }
          // "Persoonlijk"-filter (API.md §4): alleen eigen producten.
          final scope = url.queryParameters['scope'];
          if (scope == 'household') {
            items = items.where((p) => p['global'] == false).toList();
          }
          return _json(200, _page(items));
        }
        if (request.method == 'GET' &&
            url.path == '/recipes/product-categories') {
          return _json(200, _categories);
        }
        if (request.method == 'GET' && url.path.startsWith('/files/')) {
          return http.Response.bytes(_kProductPng, 200,
              headers: {'content-type': 'image/png'});
        }
        return _json(404, {'code': 'NOT_FOUND', 'message': 'Onbekend.'});
      }));

      await tester.pumpWidget(_app(ProductsPage(auth: auth)));
      await tester.pumpAndSettle();
      // Gecombineerde lijst: eigen én globale producten samen.
      expect(find.text('Mozzarella'), findsOneWidget);
      expect(find.text('Melk'), findsOneWidget);
      expect(find.text('Rijst'), findsOneWidget);

      // Zoeken op naam: de invoer wordt gedebounced (350 ms) vóór de
      // herladen — de clock 400 ms door laten lopen.
      await tester.enterText(find.widgetWithText(AppTextField, 'Zoeken'),
          'melk');
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();
      expect(queries.last.queryParameters['search'], 'melk');
      // 'Melk' is een globale product → wél in de gecombineerde lijst;
      // Mozzarella/Rijst vallen af op naam.
      expect(find.text('Melk'), findsOneWidget);
      expect(find.text('Mozzarella'), findsNothing);
      expect(find.text('Rijst'), findsNothing);

      // Categorie via de dropdown (Alle + masterlist): server-side op
      // de masterlist-id.
      await tester.tap(find.widgetWithText(
          DropdownButtonFormField<String?>, 'Categorie'));
      await tester.pumpAndSettle();
      // Het menu-item, niet iets op de pagina erachter.
      await tester.tap(find.widgetWithText(DropdownMenuItem<String?>, 'Bakkerij'));
      await tester.pumpAndSettle();
      expect(queries.last.queryParameters['category'], 'bakkerij');
      // Beide filters samen: melk ∧ bakkerij = leeg (melk is zuivel).
      expect(find.text('Geen producten gevonden.'), findsOneWidget);

      // "Persoonlijk" (apart filter-chip, níét in de dropdown): de
      // globale catalogus wordt server-side weggefilterd (API.md §4:
      // scope=household) → alleen het eigen product blijft (met de
      // andere filters teruggezet, want die combineren server-side).
      CacheConfig.resetForTests();
      await tester.enterText(find.widgetWithText(AppTextField, 'Zoeken'), '');
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(
          DropdownButtonFormField<String?>, 'Categorie'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(DropdownMenuItem<String?>, 'Alle'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilterChip, 'Persoonlijk'));
      await tester.pumpAndSettle();
      expect(queries.last.queryParameters['scope'], 'household');
      expect(queries.last.queryParameters.containsKey('category'), isFalse);
      expect(find.text('Mozzarella'), findsOneWidget);
      expect(find.text('Melk'), findsNothing);
      expect(find.text('Rijst'), findsNothing);

      // Terug naar de onbeperkte lijst: "Persoonlijk" uit → géén
      // search/category/scope-params.
      CacheConfig.resetForTests();
      await tester.tap(find.widgetWithText(FilterChip, 'Persoonlijk'));
      await tester.pumpAndSettle();
      final last = queries.last;
      expect(last.queryParameters.containsKey('search'), isFalse);
      expect(last.queryParameters.containsKey('category'), isFalse);
      expect(last.queryParameters.containsKey('scope'), isFalse);
      expect(find.text('Melk'), findsOneWidget);
      expect(find.text('Rijst'), findsOneWidget);
      expect(find.text('Mozzarella'), findsOneWidget);
    });
  });
}

/// Bundel services voor de directe [ProductFormSheet]-tests (één [api]).
class _FormServices {
  _FormServices(this.api);

  final ApiClient api;

  late final HouseholdProductService products = HouseholdProductService(api);
  late final AllergenMasterService allergens = AllergenMasterService(api);
  late final FileService files = FileService(api);
}
