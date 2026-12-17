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
import 'package:frontend/features/recipes/pages/recipes_page.dart';
import 'package:frontend/features/settings/widgets/avatar_picker_sheet.dart';

/// Tests voor de Recepten-tab (API.md §4):
/// - lijst eigen huishoud-recepten (naam + meta-regel + foto-tile),
/// - verwijderen (bevestiging + hard-delete),
/// - aanmaken (staged-validatie + POST-body + ingrediënten uit de
///   catalogus + stappen),
/// - foto-galerij: upload (scope=recipes), hoofd-foto-kies,
///   `PUT /recipes/{id}/photos` (volledige vervanging),
/// - catalogus: globale recepten, puur alleen-lezen (sinds v0.1.31
///   géén fork-actie meer),
/// - wijzigen: het formulier stuurt alle velden expliciet (tri-state:
///   `''` = beschrijving wissen, `0` = minuten wissen).
///
/// De [ImagePicker] is een platform-plugin (geen unit-test-kanaal) —
/// de foto-flow test daarom met de injecteerbare
/// [RecipeFormSheet.pickPhoto].
http.Response _json(int status, Object body) => http.Response(
      jsonEncode(body),
      status,
      headers: {'content-type': 'application/json'},
    );

/// Geldige 1×1 transparante PNG: decodeerbaar voor [Image.memory] en
/// met een herkenbaar PNG magic number (JPG/PNG-check van
/// [FileService.validateAvatarBytes]).
const List<int> _kRecipePng = <int>[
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

/// Eén catalogus-product (voor de ingredientennaam-lookups en de
/// ingrediënt-picker).
Map<String, dynamic> _kip() => {
      'id': 'p-kip',
      'global': true,
      'name': 'Kip',
      'category': 'vlees',
      'unit': 'gram',
    };

Map<String, dynamic> _page(List<Map<String, dynamic>> content) => {
      'content': content,
      'totalElements': content.length,
      'totalPages': 1,
      'page': 0,
      'size': 100,
    };

/// Eén eigen huishoud-recept (met hoofd-foto + ingrediënt + stap).
Map<String, dynamic> _recipe({String id = 'r1', String name = 'Kipstoofpot'}) =>
    {
      'id': id,
      'global': false,
      'householdId': 'h1',
      'name': name,
      'description': 'Tranquille zondagmaaltijd',
      'photoRefs': [
        {'ref': 'files/h1/recipes/$id/a.jpg', 'createdAt': '2026-01-01T00:00:00Z'}
      ],
      'mainPhotoRef': 'files/h1/recipes/$id/a.jpg',
      'ingredients': [
        {'productId': 'p-kip', 'customName': null, 'quantity': 800, 'unit': 'gram'}
      ],
      'steps': ['Snijd de kip.', 'Stoof 90 min.'],
      'portions': 4,
      'prepMinutes': 20,
      'cookMinutes': 90,
    };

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

  group('Recepten-pagina (lijst)', () {
    testWidgets('toont eigen recepten met meta-regel, foto en FAB',
        (tester) async {
      final auth = _auth(MockClient((request) async {
        if (request.method == 'GET' && request.url.path == '/recipes') {
          return _json(200, _page([_recipe()]));
        }
        if (request.method == 'GET' && request.url.path == '/recipes/catalog') {
          return _json(200, _page([]));
        }
        if (request.method == 'GET' && request.url.path == '/recipes/products') {
          return _json(200, _page([_kip()]));
        }
        if (request.method == 'GET' && request.url.path.startsWith('/files/')) {
          return http.Response.bytes(_kRecipePng, 200,
              headers: {'content-type': 'image/png'});
        }
        return _json(404, {'code': 'NOT_FOUND', 'message': 'Onbekend.'});
      }));

      await tester.pumpWidget(_app(RecipesPage(auth: auth)));
      await tester.pumpAndSettle();

      // Naam + meta-regel (porties · tijden · ingrediënten).
      expect(find.text('Kipstoofpot'), findsOneWidget);
      expect(
          find.text('4 porties · prep 20 min + bakken 90 min · 1 ingrediënt'),
          findsOneWidget);
      // Ingrediënt-naam opgelost uit de catalogus.
      expect(find.text('o.a. Kip'), findsOneWidget);
      // Hoofd-foto geladen (1×1-PNG); de acties staan op de kaart.
      expect(find.byType(Image), findsOneWidget);
      expect(find.byTooltip('Recept bewerken'), findsOneWidget);
      expect(find.byTooltip('Recept verwijderen'), findsOneWidget);
      // De "Recept toevoegen"-FAB (altijd zichtbaar — de lijst is
      // gecombineerd: eigen + globale recepten in één lijn).
      expect(find.widgetWithText(FloatingActionButton, 'Recept toevoegen'),
          findsOneWidget);
    });
  });

  group('Verwijderen', () {
    testWidgets('vraagt bevestiging en roept DELETE aan (hard-delete)',
        (tester) async {
      List<Map<String, dynamic>> db = [_recipe()];
      final calls = <http.Request>[];
      final auth = _auth(MockClient((request) async {
        calls.add(request);
        final path = request.url.path;
        if (request.method == 'GET' && path == '/recipes') {
          return _json(200, _page(db));
        }
        if (request.method == 'GET' && path == '/recipes/catalog') {
          return _json(200, _page([]));
        }
        if (request.method == 'DELETE' && path == '/recipes/r1') {
          db = [];
          return http.Response('', 204);
        }
        return _json(404, {'code': 'NOT_FOUND', 'message': 'Onbekend.'});
      }));

      await tester.pumpWidget(_app(RecipesPage(auth: auth)));
      await tester.pumpAndSettle();
      expect(find.text('Kipstoofpot'), findsOneWidget);

      // Delete → bevestigingsdialoog (geen directe verwijdering).
      await tester.tap(find.byTooltip('Recept verwijderen'));
      await tester.pumpAndSettle();
      expect(find.text('Recept verwijderen?'), findsOneWidget);

      // Annuleren eerst: de DELETE mag nog níét zijn aangeroepen.
      await tester.tap(find.widgetWithText(TextButton, 'Annuleren'));
      await tester.pumpAndSettle();
      expect(find.text('Kipstoofpot'), findsOneWidget);
      expect(calls.where((c) => c.method == 'DELETE'), isEmpty);

      // Bevestigen: DELETE + lege lijst.
      await tester.tap(find.byTooltip('Recept verwijderen'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Verwijderen'));
      await tester.pumpAndSettle();

      expect(
          calls.where((c) => c.method == 'DELETE' && c.url.path == '/recipes/r1'),
          hasLength(1));
      expect(find.text('Nog geen recepten.'), findsOneWidget);
    });
  });

  group('Aanmaken', () {
    testWidgets('validatie blokkeert lege naam en porties (staged)',
        (tester) async {
      Map<String, dynamic>? created;
      List<Map<String, dynamic>> db = [];
      final auth = _auth(MockClient((request) async {
        final path = request.url.path;
        if (request.method == 'GET' && path == '/recipes') {
          return _json(200, _page(db));
        }
        if (request.method == 'GET' && path == '/recipes/catalog') {
          return _json(200, _page([]));
        }
        if (request.method == 'POST' && path == '/recipes') {
          final body = Map<String, dynamic>.from(jsonDecode(request.body));
          created = body;
          db.add({
            'id': 'r1',
            'global': false,
            'householdId': 'h1',
            ...body,
            'photoRefs': <dynamic>[],
            'mainPhotoRef': null,
          });
          return _json(201, db.last);
        }
        return _json(404, {'code': 'NOT_FOUND', 'message': 'Onbekend.'});
      }));

      await tester.pumpWidget(_app(RecipesPage(auth: auth)));
      await tester.pumpAndSettle();

      // Form-sheet openen en direct "Toevoegen" (alles leeg).
      await tester.tap(
          find.widgetWithText(FloatingActionButton, 'Recept toevoegen'));
      await tester.pumpAndSettle();

      // _submit valideert één fout tegelijk (early-return): eerst de naam.
      await tester.tap(find.widgetWithText(FilledButton, 'Toevoegen'));
      await tester.pump();
      expect(find.text('Geef het recept een naam.'), findsOneWidget);
      expect(find.text('Minimaal 1 portie.'), findsNothing);

      // Naam oplossen → de volgende fout is de porties.
      await tester.enterText(find.widgetWithText(AppTextField, 'Naam'),
          'Kipstoofpot');
      await tester.tap(find.widgetWithText(FilledButton, 'Toevoegen'));
      await tester.pump();
      expect(find.text('Geef het recept een naam.'), findsNothing);
      expect(find.text('Minimaal 1 portie.'), findsOneWidget);
      expect(created, isNull, reason: 'POST /recipes mag nog níét');

      // Porties oplossen → de POST gaat door (lege lijsten = geldig).
      await tester.enterText(
          find.widgetWithText(AppTextField, 'Porties'), '4');
      await tester.tap(find.widgetWithText(FilledButton, 'Toevoegen'));
      await tester.pumpAndSettle();

      expect(created, isNotNull, reason: 'POST /recipes ontbreekt');
      expect(created!['name'], 'Kipstoofpot');
      expect(created!['portions'], 4);
      expect(created!['ingredients'], isEmpty);
      expect(created!['steps'], isEmpty);
      // Na succes: terug in de lijst met het nieuwe recept.
      expect(find.text('Kipstoofpot'), findsOneWidget);
    });

    testWidgets('aanmaken stuwt POST (Ingrediënten + stappen) + '
        'PUT photos met hoofd-foto', (tester) async {
      int uploadCount = 0;
      Map<String, dynamic>? created;
      Map<String, dynamic>? photosBody;
      List<Map<String, dynamic>> db = [];
      final auth = _auth(MockClient((request) async {
        final path = request.url.path;
        if (request.method == 'GET' && path == '/recipes') {
          return _json(200, _page(db));
        }
        if (request.method == 'GET' && path == '/recipes/catalog') {
          return _json(200, _page([]));
        }
        if (request.method == 'GET' && path == '/recipes/products') {
          return _json(200, _page([_kip()]));
        }
        if (request.method == 'POST' && path == '/files') {
          final body = utf8.decode(request.bodyBytes, allowMalformed: true);
          if (!body.contains('name="scope"') || !body.contains('recipes')) {
            return _json(400, {
              'code': 'VALIDATION_ERROR',
              'message': 'Scope ontbreekt.',
            });
          }
          uploadCount++;
          return _json(201,
              {'ref': 'files/h1/recipes/r1/upload-$uploadCount.jpg'});
        }
        if (request.method == 'GET' && path.startsWith('/files/')) {
          return http.Response.bytes(_kRecipePng, 200,
              headers: {'content-type': 'image/png'});
        }
        if (request.method == 'POST' && path == '/recipes') {
          final body = Map<String, dynamic>.from(jsonDecode(request.body));
          created = body;
          db.add({
            'id': 'r1',
            'global': false,
            'householdId': 'h1',
            ...body,
            'photoRefs': <dynamic>[],
            'mainPhotoRef': null,
          });
          return _json(201, db.last);
        }
        if (request.method == 'PUT' && path == '/recipes/r1/photos') {
          photosBody = Map<String, dynamic>.from(jsonDecode(request.body));
          final ref = photosBody!['mainPhotoRef'] as String?;
          db.last['photoRefs'] = [
            for (final r in photosBody!['photoRefs'] as List<dynamic>)
              {'ref': r, 'createdAt': '2026-01-01T00:00:00Z'}
          ];
          db.last['mainPhotoRef'] = ref;
          return _json(200, db.last);
        }
        return _json(404, {'code': 'NOT_FOUND', 'message': 'Onbekend.'});
      }));

      // Fake picker: géén platform-kanaal, direct de 1×1-PNG.
      Future<List<int>?> fakePick(AvatarSource source) async => _kRecipePng;
      await tester.pumpWidget(_app(RecipesPage(
        auth: auth,
        pickPhoto: fakePick,
      )));
      await tester.pumpAndSettle();

      await tester.tap(
          find.widgetWithText(FloatingActionButton, 'Recept toevoegen'));
      await tester.pumpAndSettle();

      // Basisvelden.
      await tester.enterText(find.widgetWithText(AppTextField, 'Naam'),
          'Kipstoofpot');
      await tester.enterText(
          find.widgetWithText(AppTextField, 'Porties'), '4');

      // Ingrediënt uit de catalogus: picker → "Kip" → rij met
      // vooraf-gevulde eenheid. De knop staat diep in de scrollbare
      // sheet → eerst zichtbaar maken (zelfde patroon als de
      // producten-foto-flow-test).
      final addIngredient =
          find.widgetWithText(TextButton, 'Ingrediënt toevoegen');
      await tester.ensureVisible(addIngredient);
      await tester.pumpAndSettle();
      await tester.tap(addIngredient);
      await tester.pumpAndSettle();
      expect(find.text('Ingrediënt kiezen'), findsOneWidget);
      await tester.tap(find.text('Kip'));
      await tester.pumpAndSettle();
      // De rij toont het product + de eenheid is al ingevuld ("gram").
      final unitField = tester.widget<AppTextField>(
          find.widgetWithText(AppTextField, 'Eenheid'));
      expect(unitField.controller!.text, 'gram');
      await tester.enterText(
          find.widgetWithText(AppTextField, 'Hoeveelheid'), '800');

      // Stap toevoegen + invullen (ook diep in de sheet → ensureVisible).
      final addStep = find.widgetWithText(TextButton, 'Stap toevoegen');
      await tester.ensureVisible(addStep);
      await tester.pumpAndSettle();
      await tester.tap(addStep);
      await tester.pumpAndSettle();
      await tester.enterText(
          find.widgetWithText(AppTextField, 'Stap'), 'Snijd de kip.');

      // Foto 1: add-tile → kiesdialoog → galerij → (fake) upload
      // (scope=recipes) → tile met hoofd-foto-ster.
      var addPhoto = find.byTooltip('Foto toevoegen');
      await tester.ensureVisible(addPhoto);
      await tester.pumpAndSettle();
      await tester.tap(addPhoto);
      await tester.pumpAndSettle();
      expect(find.text('Foto toevoegen'), findsOneWidget); // sheet-titel
      await tester.tap(find.text('Kies uit galerij'));
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.star), findsOneWidget);

      // Foto 2: dezelfde flow; nu is foto 1 de hoofd-foto en foto 2
      // nog niet → de outline-ster tikken = hoofd-foto wisselen.
      addPhoto = find.byTooltip('Foto toevoegen');
      await tester.ensureVisible(addPhoto);
      await tester.pumpAndSettle();
      await tester.tap(addPhoto);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Kies uit galerij'));
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.star_border), findsOneWidget);
      await tester.tap(find.byIcon(Icons.star_border));
      await tester.pump();

      // Bewaren: POST /recipes + PUT photos (volledige vervanging).
      await tester.tap(find.widgetWithText(FilledButton, 'Toevoegen'));
      await tester.pumpAndSettle();

      expect(created, isNotNull, reason: 'POST /recipes ontbreekt');
      expect(created!['name'], 'Kipstoofpot');
      expect(created!['portions'], 4);
      final ingredients =
          created!['ingredients'] as List<dynamic>;
      expect(ingredients, hasLength(1));
      expect(ingredients[0]['productId'], 'p-kip');
      expect(ingredients[0]['quantity'], 800);
      expect(ingredients[0]['unit'], 'gram');
      expect(created!['steps'], ['Snijd de kip.']);

      // Upload met scope=recipes.
      expect(uploadCount, 2);

      // PUT photos: beide refs, hoofd-foto = de tweede.
      expect(photosBody, isNotNull, reason: 'PUT photos ontbreekt');
      expect(photosBody!['photoRefs'], [
        'files/h1/recipes/r1/upload-1.jpg',
        'files/h1/recipes/r1/upload-2.jpg',
      ]);
      expect(photosBody!['mainPhotoRef'],
          'files/h1/recipes/r1/upload-2.jpg');

      // Na succes: de lijst toont het recept met de hoofd-foto.
      expect(find.text('Kipstoofpot'), findsOneWidget);
      expect(find.byType(Image), findsOneWidget);
    });
  });

  group('Ingrediënt-picker (live-zoek, scope en foto)', () {
    testWidgets(
        'debounced live-zoek (server-side) + globale én eigen producten',
        (tester) async {
      final calls = <http.Request>[];

      Map<String, dynamic> prod(String id, String name, {String? photoRef}) =>
          {
            'id': id,
            'global': true,
            'name': name,
            'category': 'vlees',
            'unit': 'gram',
            'photoRef': photoRef,
          };

      // "Server-side" data: globale én eigen huishoud-producten samen
      // (GET /recipes/products zonder scope, API.md §4).
      final List<Map<String, dynamic>> db = [
        prod('p-kip', 'Kipfilet'),
        prod('p-ui', 'Ui', photoRef: 'files/public/catalog/ui.png'),
        prod('p-eigen', 'Eigen speciaal product'),
      ];
      final auth = _auth(MockClient((request) async {
        calls.add(request);
        final url = request.url;
        if (request.method == 'GET' && url.path == '/recipes/products') {
          final search =
              (url.queryParameters['search'] ?? '').toLowerCase();
          final content = db
              .where((p) =>
                  (p['name'] as String).toLowerCase().contains(search))
              .toList();
          return _json(200, _page(content));
        }
        if (request.method == 'GET' && url.path == '/recipes') {
          return _json(200, _page(<Map<String, dynamic>>[]));
        }
        if (request.method == 'GET' && url.path == '/recipes/catalog') {
          return _json(200, _page(<Map<String, dynamic>>[]));
        }
        if (request.method == 'GET' && url.path.startsWith('/files/')) {
          return http.Response.bytes(_kRecipePng, 200,
              headers: {'content-type': 'image/png'});
        }
        return _json(404, {'code': 'NOT_FOUND', 'message': 'Onbekend.'});
      }));

      Future<List<int>?> fakePick(AvatarSource source) async => _kRecipePng;
      await tester.pumpWidget(_app(RecipesPage(
        auth: auth,
        pickPhoto: fakePick,
      )));
      await tester.pumpAndSettle();

      // Formulier → "Ingrediënt toevoegen" → de picker-sheet.
      await tester.tap(
          find.widgetWithText(FloatingActionButton, 'Recept toevoegen'));
      await tester.pumpAndSettle();
      final addIngredient =
          find.widgetWithText(TextButton, 'Ingrediënt toevoegen');
      await tester.ensureVisible(addIngredient);
      await tester.pumpAndSettle();
      await tester.tap(addIngredient);
      await tester.pumpAndSettle();
      expect(find.text('Ingrediënt kiezen'), findsOneWidget);

      // Zowel globale als eigen producten staan in de lijst (scope is
      // géén restrictie meer) én de product-foto is geladen (1×1-PNG).
      expect(find.text('Kipfilet'), findsOneWidget);
      expect(find.text('Ui'), findsOneWidget);
      expect(find.text('Eigen speciaal product'), findsOneWidget);
      expect(find.byType(Image), findsOneWidget);

      // Live-zoek: "Ki" → géén request vóór de 350 ms-debounce, er wél
      // na. (De initiatiale laadcall heeft géén `search`-parameter.)
      final searchField = find.widgetWithText(TextField, 'Zoek op naam…');
      await tester.enterText(searchField, 'Ki');
      await tester.pump(const Duration(milliseconds: 200));
      expect(
          calls.where((c) => c.url.queryParameters['search'] == 'Ki'),
          isEmpty);
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump();
      expect(
          calls.where((c) => c.url.queryParameters['search'] == 'Ki'),
          hasLength(1));
      expect(find.text('Kipfilet'), findsOneWidget);
      expect(find.text('Ui'), findsNothing);
      expect(find.text('Eigen speciaal product'), findsNothing);

      // Vervolg-typen ("Kipx") → leeg-état na dezelfde debounce.
      await tester.enterText(searchField, 'Kipx');
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump();
      expect(find.text('Kipfilet'), findsNothing);
      expect(find.text('Geen producten gevonden.'), findsOneWidget);
    });
  });

  group('Catalogus (globale recepten, alleen-lezen)', () {
    testWidgets('toont globale recepten; géén schrijf-acties (sinds v0.1.31 '
        'géén fork meer)', (tester) async {
      final Map<String, dynamic> global = {
        'id': 'g1',
        'global': true,
        'householdId': null,
        'name': 'Broodje kaas',
        'description': null,
        'photoRefs': <dynamic>[],
        'mainPhotoRef': null,
        'ingredients': [
          {'productId': 'p-kip', 'customName': null, 'quantity': 1, 'unit': 'stuk'}
        ],
        'steps': ['Warm het broodje.'],
        'portions': 1,
        'prepMinutes': null,
        'cookMinutes': null,
      };
      final calls = <http.Request>[];
      final auth = _auth(MockClient((request) async {
        calls.add(request);
        final path = request.url.path;
        if (request.method == 'GET' && path == '/recipes') {
          return _json(200, _page(<Map<String, dynamic>>[]));
        }
        if (request.method == 'GET' && path == '/recipes/catalog') {
          return _json(200, _page([global]));
        }
        if (request.method == 'GET' && path == '/recipes/products') {
          return _json(200, _page([_kip()]));
        }
        return _json(404, {'code': 'NOT_FOUND', 'message': 'Onbekend.'});
      }));

      await tester.pumpWidget(_app(RecipesPage(auth: auth)));
      await tester.pumpAndSettle();

      // Gecombineerde lijst: het globale recept staat direct in de lijst
      // (geén segment-separatie meer).
      expect(find.text('Broodje kaas'), findsOneWidget);
      // Globaal recept: géén delete en géén fork-"Kopieer" (sinds
      // v0.1.31 alleen-lezen).
      expect(find.byTooltip('Recept verwijderen'), findsNothing);
      expect(find.widgetWithText(OutlinedButton, 'Kopieer'), findsNothing);

      // De "Recept toevoegen"-FAB blijft er staan (huishoud-actie).
      expect(
          find.widgetWithText(FloatingActionButton, 'Recept toevoegen'),
          findsOneWidget);

      // Geen enkele schrijf-call naar de server (noch een fork).
      expect(
          calls.where((c) => c.method == 'POST' || c.method == 'PATCH'),
          isEmpty,
          reason: 'globale recepten zijn alleen-lezen');
    });

    testWidgets(
        'catalogus-kaart tikken → read-only detail met namen en stappen',
        (tester) async {
      final Map<String, dynamic> global = {
        'id': 'g2',
        'global': true,
        'householdId': null,
        'name': 'Brie met roggenbrood',
        'description': 'Koudje met een knal.',
        'photoRefs': [
          {'ref': 'files/public/recipes/brie.png', 'createdAt': '2026-01-01T00:00:00Z'}
        ],
        'mainPhotoRef': 'files/public/recipes/brie.png',
        'ingredients': [
          {'productId': 'p-brie', 'customName': null, 'quantity': 2, 'unit': 'stuk'}
        ],
        'steps': ['Smur de brie.', 'Serveer met roggenbrood.'],
        'portions': 2,
        'prepMinutes': 5,
        'cookMinutes': null,
      };
      final auth = _auth(MockClient((request) async {
        final path = request.url.path;
        if (request.method == 'GET' && path == '/recipes') {
          return _json(200, _page(<Map<String, dynamic>>[]));
        }
        if (request.method == 'GET' && path == '/recipes/catalog') {
          return _json(200, _page([global]));
        }
        if (request.method == 'GET' && path == '/recipes/products') {
          return _json(200, _page([
            {
              'id': 'p-brie',
              'global': true,
              'name': 'Brie',
              'category': 'zuivel',
              'unit': 'gram',
            }
          ]));
        }
        if (request.method == 'GET' && path.startsWith('/files/')) {
          return http.Response.bytes(_kRecipePng, 200,
              headers: {'content-type': 'image/png'});
        }
        return _json(404, {'code': 'NOT_FOUND', 'message': 'Onbekend.'});
      }));

      await tester.pumpWidget(_app(RecipesPage(auth: auth)));
      await tester.pumpAndSettle();

      // Kaart: naam + "o.a. Brie" (géén UUID op het catalogusscherm).
      expect(find.text('Brie met roggenbrood'), findsOneWidget);
      expect(find.text('o.a. Brie'), findsOneWidget);
      expect(find.text('p-brie'), findsNothing,
          reason: 'UUID op het catalogusscherm = de bug');

      // Kaart tikken → read-only detail (géén bewerkingsformulier).
      // De "Recept toevoegen"-FAB staat wél op de pagina (altijd zichtbaar
      // in de gecombineerde lijst) — achter de modale sheet, dus die
      // controleert hier níét.
      await tester.tap(find.widgetWithText(Card, 'Brie met roggenbrood'));
      await tester.pumpAndSettle();
      expect(find.text('Recept wijzigen'), findsNothing);

      // Detail-inhoud: beschrijving, meta-regel, ingrediënt (naam +
      // hoeveelheid) en beide stappen.
      expect(find.text('Koudje met een knal.'), findsOneWidget);
      // Meta-regel: op de kaart én in het detail.
      expect(find.text('2 porties · prep 5 min · 1 ingrediënt'),
          findsNWidgets(2));
      expect(find.text('Brie'), findsOneWidget);
      expect(find.text('2 stuk'), findsOneWidget);
      expect(find.text('Smur de brie.'), findsOneWidget);
      expect(find.text('Serveer met roggenbrood.'), findsOneWidget);

      // Globale recepten zijn alleen-lezen (sinds v0.1.31 géén fork-
      // actie meer).
      expect(
          find.widgetWithText(FilledButton, 'Kopieer naar mijn recepten'),
          findsNothing);

      // Foto is geladen (1×1-PNG), kaart én detail.
      expect(find.byType(Image), findsWidgets);
    });
  });

  group('Wijzigen (tri-state via het volledige formulier)', () {
    testWidgets('stuwt PATCH met alle velden expliciet ('
        '"" = wissen, 0 = minuten wissen)', (tester) async {
      List<Map<String, dynamic>> db = [_recipe()];
      Map<String, dynamic>? patched;
      final auth = _auth(MockClient((request) async {
        final path = request.url.path;
        if (request.method == 'GET' && path == '/recipes') {
          return _json(200, _page(db));
        }
        if (request.method == 'GET' && path == '/recipes/catalog') {
          return _json(200, _page([]));
        }
        if (request.method == 'GET' && path == '/recipes/products') {
          return _json(200, _page([_kip()]));
        }
        if (request.method == 'GET' && path.startsWith('/files/')) {
          return http.Response.bytes(_kRecipePng, 200,
              headers: {'content-type': 'image/png'});
        }
        if (request.method == 'PATCH' && path == '/recipes/r1') {
          patched = Map<String, dynamic>.from(jsonDecode(request.body));
          db[0] = {...db[0], ...patched!, 'photoRefs': db[0]['photoRefs']};
          return _json(200, db[0]);
        }
        return _json(404, {'code': 'NOT_FOUND', 'message': 'Onbekend.'});
      }));

      await tester.pumpWidget(_app(RecipesPage(auth: auth)));
      await tester.pumpAndSettle();

      // Tik op de kaart → eerst het detail-scherm (géén formulier).
      await tester.tap(find.widgetWithText(
          Card, 'Kipstoofpot')); // AppCard omvat de RecipeCard-content
      await tester.pumpAndSettle();
      expect(find.text('Recept wijzigen'), findsNothing);
      // Eigen recept: "Bewerk recept" (en géén fork-actie).
      expect(find.widgetWithText(FilledButton, 'Bewerk recept'),
          findsOneWidget);
      expect(find.widgetWithText(FilledButton, 'Kopieer naar mijn recepten'),
          findsNothing);
      // "Bewerk" → het bewerkingsformulier.
      await tester.tap(find.widgetWithText(FilledButton, 'Bewerk recept'));
      await tester.pumpAndSettle();
      expect(find.text('Recept wijzigen'), findsOneWidget);
      // De bestaande naam, beschrijving en beide stappen staan erin.
      expect(find.text('Tranquille zondagmaaltijd'), findsOneWidget);
      expect(find.widgetWithText(AppTextField, 'Stap'), findsNWidgets(2));

      // Ingrediënt-rij: label = de catalogus-naam, níét de product-UUID.
      expect(find.text('Kip'), findsWidgets);
      expect(find.text('p-kip'), findsNothing,
          reason: 'een UUID in het formulier is de bug uit 2026-12-15');

      // Naam wijzigen; beschrijving wissen; prep-minuten wissen.
      // (Het verwijderen van een stap wordt in de backend gedekt:
      // RecipesIntegrationTest. In deze UI-test beperken we ons tot
      // de tri-state-contract: null = ongewijzigd, "" = wissen,
      // 0 = wissen.)
      await tester.enterText(find.widgetWithText(AppTextField, 'Naam'),
          'Kipstoofpot deluxe');
      await tester.enterText(
          find.widgetWithText(AppTextField, 'Beschrijving'), '');
      await tester.enterText(
          find.widgetWithText(AppTextField, 'Prep (min)'), '');

      await tester.tap(find.widgetWithText(FilledButton, 'Bewaren'));
      await tester.pumpAndSettle();

      expect(patched, isNotNull, reason: 'PATCH /recipes/r1 ontbreekt');
      expect(patched!['name'], 'Kipstoofpot deluxe');
      expect(patched!['description'], '',
          reason: '"" = beschrijving wissen (tri-state)');
      expect(patched!['prepMinutes'], 0, reason: '0 = minuten wissen');
      expect(patched!['cookMinutes'], 90,
          reason: 'ongewijzigd → expliciet meegegeven');
      expect(patched!['steps'], ['Snijd de kip.', 'Stoof 90 min.'],
          reason: 'ongewijzigd → expliciet meegegeven');
      expect(patched!['portions'], 4);
      final ingredients = patched!['ingredients'] as List<dynamic>;
      expect(ingredients, hasLength(1));
      expect(ingredients[0]['productId'], 'p-kip');
    });
  });

  group('Detail + allergenen (eigen recepten)', () {
    testWidgets(
        'kaart tikken → detail met allergenen uit de ingrediënten; '
        '"Bewerk recept" opent het formulier', (tester) async {
      // Recept met twee ingrediënten: Tarwe (gluten + selderij) en
      // Kip (géén allergenen).
      List<Map<String, dynamic>> db = [{
        ..._recipe(),
        'ingredients': [
          {'productId': 'p-tarwe', 'customName': null, 'quantity': 100, 'unit': 'gram'},
          {'productId': 'p-kip', 'customName': null, 'quantity': 800, 'unit': 'gram'},
        ],
      }];
      Map<String, dynamic>? patched;
      final auth = _auth(MockClient((request) async {
        final path = request.url.path;
        if (request.method == 'GET' && path == '/recipes') {
          return _json(200, _page(db));
        }
        if (request.method == 'GET' && path == '/recipes/catalog') {
          return _json(200, _page([]));
        }
        if (request.method == 'GET' && path == '/recipes/products') {
          return _json(200, _page([
            {
              'id': 'p-tarwe',
              'global': true,
              'name': 'Tarwe',
              'category': 'granen',
              'unit': 'gram',
              'allergens': ['gluten', 'selderij'],
            },
            _kip(),
          ]));
        }
        if (request.method == 'GET' && path == '/recipes/allergens') {
          return _json(200, [
            {'id': 'gluten', 'name': 'Gluten', 'examples': ['brood', 'pasta']},
            {'id': 'selderij', 'name': 'Selderij', 'examples': ['stokbrood']},
          ]);
        }
        if (request.method == 'PATCH' && path == '/recipes/r1') {
          patched = Map<String, dynamic>.from(jsonDecode(request.body));
          return _json(200, db[0]);
        }
        return _json(404, {'code': 'NOT_FOUND', 'message': 'Onbekend.'});
      }));

      await tester.pumpWidget(_app(RecipesPage(auth: auth)));
      await tester.pumpAndSettle();

      // Kaart tikken → detail-scherm (géén bewerkingsformulier).
      await tester.tap(find.widgetWithText(Card, 'Kipstoofpot'));
      await tester.pumpAndSettle();
      expect(find.text('Recept wijzigen'), findsNothing);

      // Allergenen-sectie: de unie over de ingrediënten (Kip levert
      // niets toe), met de masterlist-namen (géén slugs).
      expect(find.text('Allergenen'), findsOneWidget);
      expect(find.text('Gluten'), findsOneWidget);
      expect(find.text('Selderij'), findsOneWidget);
      expect(find.text('gluten'), findsNothing,
          reason: 'een ruwe slug in de UI is een bug');
      expect(find.text('selderij'), findsNothing);

      // Ingrediënten blijven zichtbaar (beide namen, geen UUID's).
      expect(find.text('Tarwe'), findsOneWidget);
      expect(find.text('Kip'), findsOneWidget);
      expect(find.text('p-tarwe'), findsNothing);
      expect(find.text('p-kip'), findsNothing);

      // "Bewerk recept" → het bewerkingsformulier (PATCH-flow werkt
      // vanuit deze ingang).
      await tester.tap(find.widgetWithText(FilledButton, 'Bewerk recept'));
      await tester.pumpAndSettle();
      expect(find.text('Recept wijzigen'), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, 'Bewaren'));
      await tester.pumpAndSettle();
      expect(patched, isNotNull, reason: 'PATCH /recipes/r1 ontbreekt');
      expect(patched!['name'], 'Kipstoofpot');
    });
  });

  group('Filters (naam + categorie + Persoonlijk)', () {
    // De recepten-lijstcache is statisch (per isolate) — tussen tests
    // resetten, anders levert een vorige "ongefilterde" load hier de
    // stale lijst.
    setUp(() => CacheConfig.resetForTests());

    testWidgets(
        'zoekveld + categorie-dropdown + Persoonlijk-chip filteren',
        (tester) async {
      // Eén recept (eigen of globaal) met [category]-slug.
      Map<String, dynamic> rec(
          String id, String name, String category, {bool global = false}) =>
          {
            'id': id,
            'global': global,
            'householdId': global ? null : 'h1',
            'name': name,
            'category': category,
            'description': null,
            'photoRefs': <dynamic>[],
            'mainPhotoRef': null,
            'ingredients': <dynamic>[],
            'steps': ['Stap 1.'],
            'portions': 2,
            'prepMinutes': null,
            'cookMinutes': null,
          };

      final mineQueries = <Uri>[];
      final catalogQueries = <Uri>[];
      final auth = _auth(MockClient((request) async {
        final url = request.url;
        if (request.method == 'GET' && url.path == '/recipes') {
          mineQueries.add(url);
          // De mock-gateway "is" de server: zelfde filter-logica
          // (naam-match + categorie-slug, API.md §4).
          var items = <Map<String, dynamic>>[
            rec('m1', 'Kipstoofpot', 'hoofdgerechten'),
            rec('m2', 'Melkshake', 'dranken-smoothies'),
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
          return _json(200, _page(items));
        }
        if (request.method == 'GET' && url.path == '/recipes/catalog') {
          catalogQueries.add(url);
          var items = <Map<String, dynamic>>[
            rec('g1', 'Broodje kaas', 'lunch-broodjes', global: true),
            rec('g2', 'Citroenshake', 'dranken-smoothies', global: true),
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
          return _json(200, _page(items));
        }
        return _json(404, {'code': 'NOT_FOUND', 'message': 'Onbekend.'});
      }));

      await tester.pumpWidget(_app(RecipesPage(auth: auth)));
      await tester.pumpAndSettle();
      // Gecombineerde lijst: eigen én globale recepten samen.
      expect(find.text('Kipstoofpot'), findsOneWidget);
      expect(find.text('Melkshake'), findsOneWidget);
      expect(find.text('Broodje kaas'), findsOneWidget);
      expect(find.text('Citroenshake'), findsOneWidget);

      // Zoeken op naam: de invoer wordt gedebounced (350 ms) vóór de
      // herladen — de clock 400 ms door laten lopen. De filters gelden
      // voor beide bronnen in één ophaling.
      await tester.enterText(find.widgetWithText(AppTextField, 'Zoeken'),
          'shake');
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();
      expect(mineQueries.last.queryParameters['search'], 'shake');
      expect(catalogQueries.last.queryParameters['search'], 'shake');
      // Eigen én globale "shake"s blijven staan.
      expect(find.text('Melkshake'), findsOneWidget);
      expect(find.text('Citroenshake'), findsOneWidget);
      expect(find.text('Kipstoofpot'), findsNothing);
      expect(find.text('Broodje kaas'), findsNothing);

      // Categorie via de dropdown (Alle + de 8 slugs, API.md §4):
      // dranken-smoothies = beide shakes.
      await tester.tap(find.widgetWithText(
          DropdownButtonFormField<String?>, 'Categorie'));
      await tester.pumpAndSettle();
      // Het menu-item, niet iets op de pagina erachter.
      await tester.tap(find.widgetWithText(
          DropdownMenuItem<String?>, 'Dranken & Smoothies'));
      await tester.pumpAndSettle();
      expect(mineQueries.last.queryParameters['category'], 'dranken-smoothies');
      expect(catalogQueries.last.queryParameters['category'],
          'dranken-smoothies');
      expect(find.text('Melkshake'), findsOneWidget);
      expect(find.text('Citroenshake'), findsOneWidget);
      expect(find.text('Broodje kaas'), findsNothing);

      // "Persoonlijk" (apart filter-chip, níét in de dropdown): de
      // globale recepten verdwijnen en de catalogus-call wordt
      // overgeslagen.
      final catalogCallsBefore = catalogQueries.length;
      await tester.tap(find.widgetWithText(FilterChip, 'Persoonlijk'));
      await tester.pumpAndSettle();
      expect(catalogQueries.length, catalogCallsBefore,
          reason: 'Persoonlijk: de catalogus mag níét opgehaald worden');
      expect(find.text('Melkshake'), findsOneWidget);
      expect(find.text('Broodje kaas'), findsNothing);
      expect(find.text('Citroenshake'), findsNothing);

      // Alles wissen: Persoonlijk uit, zoekterm leeg + dropdown "Alle"
      // → onbeperkte lijst (géén search/category-params). De
      // "ongefilterde" combi is al geladen in initState en TTL-gecacht
      // — zonder cache-reset zou deze herladen uit de cache komen en
      // géén request sturen.
      CacheConfig.resetForTests();
      await tester.tap(find.widgetWithText(FilterChip, 'Persoonlijk'));
      await tester.pumpAndSettle();
      await tester.enterText(find.widgetWithText(AppTextField, 'Zoeken'), '');
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(
          DropdownButtonFormField<String?>, 'Categorie'));
      await tester.pumpAndSettle();
      await tester
          .tap(find.widgetWithText(DropdownMenuItem<String?>, 'Alle'));
      await tester.pumpAndSettle();
      final last = catalogQueries.last;
      expect(last.queryParameters.containsKey('search'), isFalse);
      expect(last.queryParameters.containsKey('category'), isFalse);
      expect(find.text('Kipstoofpot'), findsOneWidget);
      expect(find.text('Melkshake'), findsOneWidget);
      expect(find.text('Broodje kaas'), findsOneWidget);
      expect(find.text('Citroenshake'), findsOneWidget);
    });
  });
}
