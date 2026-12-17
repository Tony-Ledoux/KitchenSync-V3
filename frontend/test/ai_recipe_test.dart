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
import 'package:frontend/features/ai/models/recipe_proposal.dart';
import 'package:frontend/features/ai/services/ai_service.dart';
import 'package:frontend/features/ai/widgets/ai_recipe_sheet.dart';
import 'package:frontend/features/auth/models/user.dart';
import 'package:frontend/features/auth/services/auth_service.dart';
import 'package:frontend/features/products/services/household_product_service.dart';
import 'package:frontend/features/recipes/services/recipe_service.dart';

/// Tests voor de AI-receptflow (API.md §8, v0.1.26):
/// - [RecipeProposal.fromJson] (het contract van `POST /ai/generate-recipe`);
/// - [AiRecipeSheet]: voorstel-fase (toon + "nieuw"-badge) → expliciete
///   goedkeuring: eerst ontbrekende producten (`POST /recipes/products`),
///   daarna het recept (`POST /recipes`); verwerpen = géén schrijfcalls.
///
/// Zelfde harness als [ai_settings_test.dart]: [MockClient] als valse
/// gateway + in-memory [TokenStore] (geen platform-plugins).
http.Response _json(int status, Object body) => http.Response(
      jsonEncode(body),
      status,
      headers: {'content-type': 'application/json'},
    );

/// Het voorstel dat de (valse) AI-LLM "genereert": één bestaand product
/// (`p-kip`) + één nieuw product ("Bouillonblokken") met opslagvoorstel.
const Map<String, dynamic> kProposal = {
  'name': 'Schnelle kip met bouillon',
  'description': 'Vlot restjes-recept.',
  'category': 'hoofdgerechten',
  'portions': 2,
  'prepMinutes': 10,
  'cookMinutes': 15,
  'ingredients': [
    {'productId': 'p-kip', 'name': 'Kip', 'quantity': 500, 'unit': 'gram'},
    {
      'productId': null,
      'name': 'Bouillonblokken',
      'quantity': 2,
      'unit': 'stuk'
    },
  ],
  'steps': ['Kip snijden.', 'Bouillon oplossen.', 'Bakken.'],
  'newProducts': [
    {
      'name': 'Bouillonblokken',
      'unit': 'stuk',
      'units': [
        {'name': 'potje', 'baseAmount': 8, 'baseUnit': 'stuk'},
      ],
      'category': 'cat-bouillon',
      'allergens': ['glutenvrij-niet'],
      'storage': {
        'preferred': 'KAST',
        'closed': {'KAST': 'P6M'},
      },
    }
  ],
};

Widget _app(Widget home) => MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: ThemeData(colorScheme: ColorScheme.fromSeed(seedColor: Colors.indigo)),
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: const [Locale('nl')],
      home: home,
    );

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

/// Test-harness: een pagina met één knop die [AiRecipeSheet] opent
/// (zelfde invulling als de "AI-recept"-FAB op de recepten-pagina).
class _Harness extends StatelessWidget {
  const _Harness({required this.ai, required this.recipes, required this.products});

  final AiService ai;
  final RecipeService recipes;
  final HouseholdProductService products;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: FilledButton(
          onPressed: () {
            showModalBottomSheet<void>(
              context: context,
              isScrollControlled: true,
              isDismissible: false, // zelfde als de FAB-call-site
              builder: (_) => AiRecipeSheet(
                ai: ai,
                recipes: recipes,
                products: products,
              ),
            );
          },
          child: const Text('AI-recept openen'),
        ),
      ),
    );
  }
}

void main() {
  setUp(() => ApiConfig.resetForTests());

  // ── Model ─────────────────────────────────────────────────────────────

  test('RecipeProposal.fromJson leest het volledige contract', () {
    final p = RecipeProposal.fromJson(
        Map<String, dynamic>.from(kProposal));
    expect(p.name, 'Schnelle kip met bouillon');
    expect(p.category, 'hoofdgerechten');
    expect(p.portions, 2);
    expect(p.ingredients, hasLength(2));
    expect(p.ingredients[0].productId, 'p-kip');
    expect(p.ingredients[0].quantity, 500);
    expect(p.ingredients[1].productId, isNull);
    expect(p.steps, hasLength(3));

    expect(p.newProducts, hasLength(1));
    final np = p.newProducts.single;
    expect(np.name, 'Bouillonblokken');
    expect(np.unit, 'stuk');
    expect(np.category, 'cat-bouillon');
    expect(np.units.single.name, 'potje');
    expect(np.units.single.baseAmount, 8);
    expect(np.allergens, ['glutenvrij-niet']);
    expect(np.storage!.preferred.label, isNotEmpty);
    expect(np.storage!.closed, isNotEmpty);
  });

  test('RecipeProposal.fromJson is lenient bij ontbrekende velden', () {
    final p = RecipeProposal.fromJson(const {
      'name': 'Minimaal',
      'portions': 1,
      'prepMinutes': 0,
      'cookMinutes': 0,
    });
    expect(p.name, 'Minimaal');
    expect(p.description, isNull);
    expect(p.category, isNull);
    expect(p.ingredients, isEmpty);
    expect(p.steps, isEmpty);
    expect(p.newProducts, isEmpty);
  });

  // ── Sheet: voorstel-flow ──────────────────────────────────────────────

  testWidgets('genereer → voorstel toont naam, ingrediënten, stappen, nieuwe producten',
      (tester) async {
    http.Request? generateRequest;
    final client = MockClient((request) async {
      if (request.method == 'POST' &&
          request.url.path == '/ai/generate-recipe') {
        generateRequest = request;
        return _json(200, kProposal);
      }
      return _json(404, {'code': 'NOT_FOUND', 'message': 'Onbekend.'});
    });
    final auth = _auth(client);
    final ai = AiService(auth.api);

    await tester.pumpWidget(_app(_Harness(
        ai: ai,
        recipes: RecipeService(auth.api),
        products: HouseholdProductService(auth.api))));
    await tester.pumpAndSettle();

    await tester.tap(find.text('AI-recept openen'));
    await tester.pumpAndSettle();

    // Formulier: wens + categorie + porties invullen (allemaal optioneel —
    // hier invullen om de request-body te controleren).
    await tester.enterText(find.byType(TextField).first, 'iets vlot');
    await tester.pump();
    await tester.enterText(find.byType(TextField).last, '2');
    await tester.pump();

    await tester.tap(find.widgetWithText(FilledButton, 'Genereer'));
    await tester.pumpAndSettle();

    // De request bevat de wens + porties (categorie = "Overal geschikt"
    // → null → weggelaten uit de body).
    final body = jsonDecode(generateRequest!.body) as Map<String, dynamic>;
    expect(body['description'], 'iets vlot');
    expect(body['portions'], 2);
    expect(body.containsKey('category'), isFalse);

    // Voorstel-fase: "niets is nog opgeslagen" + inhoud.
    expect(find.text('Dit is een voorstel — niets is nog opgeslagen.'),
        findsOneWidget);
    expect(find.text('Schnelle kip met bouillon'), findsOneWidget);
    expect(find.textContaining('Hoofdgerechten'), findsOneWidget);
    expect(find.text('Kip'), findsOneWidget);
    expect(find.text('Bouillonblokken'), findsWidgets);
    expect(find.text('Kip snijden.'), findsOneWidget);
    // "nieuw"-badge voor het ontbrekende product.
    expect(find.text('nieuw'), findsOneWidget);
    // Nieuwe productsectie met opslagvoorstel.
    expect(find.text('Nieuwe producten'), findsOneWidget);
    expect(find.textContaining('Opslag:'), findsOneWidget);
    // Acties van de voorstel-fase.
    expect(find.widgetWithText(FilledButton, 'Bewaar recept'), findsOneWidget);
    expect(find.widgetWithText(TextButton, 'Verwerp'), findsOneWidget);
    expect(find.widgetWithText(TextButton, 'Opnieuw'), findsOneWidget);
  });

  testWidgets('bewaar → eerst product (POST /recipes/products), daarna recept (POST /recipes)',
      (tester) async {
    final calls = <String>[];
    http.Request? productRequest;
    http.Request? recipeRequest;
    final client = MockClient((request) async {
      final path = request.url.path;
      if (request.method == 'POST' && path == '/ai/generate-recipe') {
        calls.add('generate');
        return _json(200, kProposal);
      }
      if (request.method == 'POST' && path == '/recipes/products') {
        calls.add('product');
        productRequest = request;
        return _json(201, {
          'id': 'p-new-1',
          'global': false,
          'name': 'Bouillonblokken',
          'category': 'cat-bouillon',
          'unit': 'stuk',
        });
      }
      if (request.method == 'POST' && path == '/recipes') {
        calls.add('recipe');
        recipeRequest = request;
        return _json(201, {
          'id': 'r-new-1',
          'global': false,
          'householdId': 'h1',
          'name': 'Schnelle kip met bouillon',
          'category': 'hoofdgerechten',
          'portions': 2,
        });
      }
      return _json(404, {'code': 'NOT_FOUND', 'message': 'Onbekend.'});
    });
    final auth = _auth(client);
    final ai = AiService(auth.api);

    await tester.pumpWidget(_app(_Harness(
        ai: ai,
        recipes: RecipeService(auth.api),
        products: HouseholdProductService(auth.api))));
    await tester.pumpAndSettle();

    await tester.tap(find.text('AI-recept openen'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Genereer'));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(FilledButton, 'Bewaar recept'), findsOneWidget);

    await tester.tap(find.widgetWithText(FilledButton, 'Bewaar recept'));
    await tester.pumpAndSettle();

    // Volgorde: het product word **vóór** het recept aangemaakt.
    expect(calls, ['generate', 'product', 'recipe']);

    // Product-body: alle verplichte velden + opslagvoorstel.
    final productBody =
        jsonDecode(productRequest!.body) as Map<String, dynamic>;
    expect(productBody['name'], 'Bouillonblokken');
    expect(productBody['category'], 'cat-bouillon');
    expect(productBody['unit'], 'stuk');
    expect(productBody['allergens'], ['glutenvrij-niet']);
    expect(productBody['storage'], {
      'preferred': 'KAST',
      'closed': {'KAST': 'P6M'},
    });

    // Recept-body: de nieuwe ingrediënt verwijst op het **nieuwe product-id**
    // (geen customName); het bestaande product behoudt zijn id.
    final recipeBody = jsonDecode(recipeRequest!.body) as Map<String, dynamic>;
    expect(recipeBody['name'], 'Schnelle kip met bouillon');
    expect(recipeBody['category'], 'hoofdgerechten');
    final ingredients =
        (recipeBody['ingredients'] as List<dynamic>).cast<Map>();
    expect(ingredients, hasLength(2));
    expect(ingredients[0]['productId'], 'p-kip');
    expect(ingredients[1]['productId'], 'p-new-1');
    expect(ingredients[1]['customName'], isNull);

    // De sheet is gesloten (pop `true`).
    await tester.pumpAndSettle();
    expect(find.text('Schnelle kip met bouillon'), findsNothing);
  });

  testWidgets('verwerp → géén schrijfcalls (alleen het genereren)',
      (tester) async {
    final calls = <String>[];
    final client = MockClient((request) async {
      final path = request.url.path;
      if (request.method == 'POST' && path == '/ai/generate-recipe') {
        calls.add('generate');
        return _json(200, kProposal);
      }
      calls.add('verwacht-niet:$path');
      return _json(404, {'code': 'NOT_FOUND', 'message': 'Onbekend.'});
    });
    final auth = _auth(client);
    final ai = AiService(auth.api);

    await tester.pumpWidget(_app(_Harness(
        ai: ai,
        recipes: RecipeService(auth.api),
        products: HouseholdProductService(auth.api))));
    await tester.pumpAndSettle();

    await tester.tap(find.text('AI-recept openen'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Genereer'));
    await tester.pumpAndSettle();

    await tester.tap(find.widgetWithText(TextButton, 'Verwerp'));
    await tester.pumpAndSettle();

    expect(calls, ['generate']);
  });

  testWidgets('generate-fout → contract-melding inline, terug in het formulier',
      (tester) async {
    final client = MockClient((request) async {
      if (request.method == 'POST' &&
          request.url.path == '/ai/generate-recipe') {
        return _json(400, {
          'code': 'LLM_CONFIG_MISSING',
          'message': 'Deze huishouden heeft nog geen AI-instelling.',
        });
      }
      return _json(404, {'code': 'NOT_FOUND', 'message': 'Onbekend.'});
    });
    final auth = _auth(client);
    final ai = AiService(auth.api);

    await tester.pumpWidget(_app(_Harness(
        ai: ai,
        recipes: RecipeService(auth.api),
        products: HouseholdProductService(auth.api))));
    await tester.pumpAndSettle();

    await tester.tap(find.text('AI-recept openen'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Genereer'));
    await tester.pumpAndSettle();

    // Fout inline (ErrorBox), formulier terug, géén voorstel.
    expect(find.text('Deze huishouden heeft nog geen AI-instelling.'),
        findsOneWidget);
    expect(find.widgetWithText(FilledButton, 'Genereer'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, 'Bewaar recept'), findsNothing);
  });

  testWidgets('annuleer tijdens genereren: request valt, sheet sluit, géén fout',
      (tester) async {
    final gate = Completer<void>();
    var generateStarted = false;
    var cancelCalled = false;
    String? generateRequestId;
    String? cancelRequestId;
    final client = MockClient((request) async {
      if (request.method == 'POST' &&
          request.url.path == '/ai/generate-recipe') {
        generateStarted = true;
        generateRequestId = request.headers['X-Request-Id'];
        await gate.future; // "LLM denkt na" — blijft lopen tot we het laten
        return _json(200, kProposal);
      }
      if (request.method == 'POST' &&
          request.url.path == '/ai/generate-recipe/cancel') {
        // "Annuleer" → de server breekt de in-vlucht-provider-call af.
        cancelCalled = true;
        cancelRequestId = request.headers['X-Request-Id'];
        return http.Response('', 204);
      }
      return _json(404, {'code': 'NOT_FOUND', 'message': 'Onbekend.'});
    });
    final auth = _auth(client);
    final ai = AiService(auth.api);

    await tester.pumpWidget(_app(_Harness(
        ai: ai,
        recipes: RecipeService(auth.api),
        products: HouseholdProductService(auth.api))));
    await tester.pumpAndSettle();

    await tester.tap(find.text('AI-recept openen'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Genereer'));
    // Generatie-fase: eindeloze spinner → géén pumpAndSettle.
    await tester.pump();
    expect(generateStarted, isTrue);
    expect(find.widgetWithText(TextButton, 'Annuleer'), findsOneWidget);

    // "Annuleer": de call wordt geannuleerd én de sheet sluit.
    await tester.tap(find.widgetWithText(TextButton, 'Annuleer'));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 300));

    // Sheet gesloten (terug op de harness-pagina), géén foutmelding,
    // géén voorstel.
    expect(find.text('AI-recept openen'), findsOneWidget);
    expect(find.widgetWithText(TextButton, 'Annuleer'), findsNothing);
    expect(find.text('Genereren mislukte. Probeer het opnieuw.'), findsNothing);
    expect(find.text('Schnelle kip met bouillon'), findsNothing);

    // Server-side abort: "Annuleer" stuurt een cancel-call met dezelfde
    // X-Request-Id als de generate-call (de server breekt de provider-call
    // daadwerkelijk af — géén credits meer).
    expect(cancelCalled, isTrue);
    expect(generateRequestId, isNotNull);
    expect(cancelRequestId, generateRequestId);

    // De "LLM" draait nu nog uit: het late resultaat mag de gesloten
    // sheet níét weer openden.
    gate.complete();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Schnelle kip met bouillon'), findsNothing);
  });

  testWidgets('bewaar-fout (product 400) → blijft in het voorstel, recept niet aangemaakt',
      (tester) async {
    bool recipeCalled = false;
    final client = MockClient((request) async {
      final path = request.url.path;
      if (request.method == 'POST' && path == '/ai/generate-recipe') {
        return _json(200, kProposal);
      }
      if (request.method == 'POST' && path == '/recipes/products') {
        return _json(400, {
          'code': 'VALIDATION_ERROR',
          'message': 'Onbekende productcategorie.',
        });
      }
      if (request.method == 'POST' && path == '/recipes') {
        recipeCalled = true;
        return _json(201, {'id': 'r-x', 'global': false, 'name': 'x'});
      }
      return _json(404, {'code': 'NOT_FOUND', 'message': 'Onbekend.'});
    });
    final auth = _auth(client);
    final ai = AiService(auth.api);

    await tester.pumpWidget(_app(_Harness(
        ai: ai,
        recipes: RecipeService(auth.api),
        products: HouseholdProductService(auth.api))));
    await tester.pumpAndSettle();

    await tester.tap(find.text('AI-recept openen'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Genereer'));
    await tester.pumpAndSettle();

    await tester.tap(find.widgetWithText(FilledButton, 'Bewaar recept'));
    await tester.pumpAndSettle();

    // De server-fout staat inline; het voorstel is nog zichtbaar (gebruiker
    // kan "Opnieuw" of "Verwerp" kiezen) en het recept is **niet** aangemaakt.
    expect(find.text('Onbekende productcategorie.'), findsOneWidget);
    expect(find.text('Schnelle kip met bouillon'), findsOneWidget);
    expect(recipeCalled, isFalse);
  });
}
