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
import 'package:frontend/features/recipes/services/recipe_service.dart';
import 'package:frontend/features/recipes/widgets/recipe_rating_section.dart';

/// Tests voor de **Beoordelingen**-sectie (API.md §4, v0.1.31):
/// - gemiddelde + aantal tonen (best-effort),
/// - bestaande rating per profiel (naam + sterren + opmerking),
/// - 1..5 sterren + opmerking → `POST /recipes/{id}/ratings`
///   (upsert; `forProfileId` = `null` voor jezelf),
/// - "Beoordeel voor…" (jezelf of namens een kind; kindprofielen via
///   `GET /auth/households/{id}/children`),
/// - verwijderen (bevestiging + `DELETE /recipes/{id}/ratings?profileId=`).
http.Response _json(int status, Object body) => http.Response(
      jsonEncode(body),
      status,
      headers: {'content-type': 'application/json'},
    );

Map<String, dynamic> _rating({
  String profileId = 'u1',
  int value = 3,
  String? comment,
}) =>
    {
      'id': 'rt-$profileId',
      'profileId': profileId,
      'ratedByUserId': 'u1',
      'value': value,
      'comment': comment,
      'updatedAt': '2026-01-01T00:00:00Z',
    };

Widget _app(Widget child) => MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: ThemeData(colorScheme: ColorScheme.fromSeed(seedColor: Colors.indigo)),
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: const [Locale('nl')],
      home: Scaffold(
        body: SingleChildScrollView(padding: const EdgeInsets.all(16), child: child),
      ),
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

/// Een [RecipeRatingSection] met de mock-gateway; levert de captures op.
Future<({
  AuthService auth,
  List<http.Request> posts,
  List<http.Request> deletes,
  List<Map<String, dynamic>> ratings,
  dynamic Function() lastPostBody,
})> _section(
  WidgetTester tester, {
  List<Map<String, dynamic>> initialRatings = const [],
  List<Map<String, dynamic>> children = const [],
}) async {
  final ratings = <Map<String, dynamic>>[...initialRatings];
  final posts = <http.Request>[];
  final deletes = <http.Request>[];
  final state = <String, Object?>{'lastPostBody': null};

  final client = MockClient((request) async {
    if (request.method == 'GET' && request.url.path == '/recipes/r1/ratings/average') {
      // Gemiddelde over de actuele ratings (net als de server).
      final avg = ratings.isEmpty
          ? 0.0
          : (ratings.map((r) => (r['value'] as num).toDouble()).reduce((a, b) => a + b) /
                ratings.length);
      return _json(200, {
        'average': double.parse(avg.toStringAsFixed(1)),
        'count': ratings.length,
      });
    }
    if (request.method == 'GET' && request.url.path == '/recipes/r1/ratings') {
      return _json(200, ratings);
    }
    if (request.method == 'GET' &&
        request.url.path == '/auth/households/h1/children') {
      return _json(200, children);
    }
    if (request.method == 'POST' && request.url.path == '/recipes/r1/ratings') {
      final body = jsonDecode(request.body) as Map<String, dynamic>;
      posts.add(request);
      state['lastPostBody'] = body;
      // Upsert per profiel (zelfde semantiek als de server).
      final profileId = (body['forProfileId'] as String?) ?? 'u1';
      final updated = _rating(
          profileId: profileId,
          value: (body['value'] as num).toInt(),
          comment: body['comment'] as String?);
      final idx = ratings.indexWhere((r) => r['profileId'] == profileId);
      if (idx >= 0) {
        ratings[idx] = updated;
      } else {
        ratings.add(updated);
      }
      return _json(201, updated);
    }
    if (request.method == 'DELETE' && request.url.path == '/recipes/r1/ratings') {
      deletes.add(request);
      final profileId = request.url.queryParameters['profileId'];
      ratings.removeWhere((r) => r['profileId'] == profileId);
      return http.Response('', 204);
    }
    return _json(404, {'code': 'NOT_FOUND', 'message': 'Onbekend.'});
  });

  final auth = _auth(client);
  await tester.pumpWidget(_app(RecipeRatingSection(
    recipeId: 'r1',
    service: _service(auth),
    auth: auth,
  )));
  await tester.pumpAndSettle();

  return (
    auth: auth,
    posts: posts,
    deletes: deletes,
    ratings: ratings,
    lastPostBody: () => state['lastPostBody'] as Map<String, dynamic>?,
  );
}

RecipeService _service(AuthService auth) => RecipeService(auth.api);

void main() {
  setUp(() => ApiConfig.resetForTests());

  testWidgets('toont gemiddelde en bestaande rating per profiel', (tester) async {
    final s = await _section(tester,
        initialRatings: [
          _rating(profileId: 'u1', value: 3, comment: 'lekker'),
        ]);

    // Sectiekop + gemiddelde.
    expect(find.text('Beoordelingen'), findsOneWidget);
    expect(find.text('Gemiddeld 3.0 sterren (1 beoordeling)'), findsOneWidget);

    // Bestaande rating van jezelf: naam + opmerking + verwijder-actie.
    expect(find.text('Tony Lievens (jezelf)'), findsOneWidget);
    expect(find.text('“lekker”'), findsOneWidget);
    expect(find.byKey(ValueKey('remove-u1')), findsOneWidget);

    // Voor-geladen: 3 gevulde sterren, 4e leeg (upsert-weergave).
    final star3 = tester.widget<IconButton>(find.byKey(ValueKey('star-3')));
    expect((star3.icon as Icon).icon, Icons.star);
    final star4 = tester.widget<IconButton>(find.byKey(ValueKey('star-4')));
    expect((star4.icon as Icon).icon, Icons.star_border);

    // Zonder kinderen = géén "Beoordeel voor…"-dropdown.
    expect(find.text('Beoordeel voor'), findsNothing);
    expect(s.posts, isEmpty);
  });

  testWidgets('bewaart een nieuwe rating (jezelf) met opmerking', (tester) async {
    final s = await _section(tester);

    // Nog onbeoordeeld.
    expect(find.text('Nog niet beoordeeld in dit huishouden.'), findsOneWidget);
    expect(find.text('Beoordeling opslaan'), findsOneWidget,
        reason: 'disabled-knop toont nog de base-label');

    // 4 sterren + opmerking + opslaan.
    await tester.tap(find.byKey(ValueKey('star-4')));
    await tester.pump();
    await tester
        .enterText(find.widgetWithText(AppTextField, 'Opmerking (optioneel)'),
            'minder zout');
    await tester.pump();
    await tester.tap(find.text('Beoordeling opslaan'));
    await tester.pumpAndSettle();

    // POST /recipes/r1/ratings met value + comment, géén forProfileId
    // (jezelf — de server gebruikt dan de user-id uit de header).
    expect(s.posts, hasLength(1));
    final body = s.lastPostBody();
    expect(body['value'], 4);
    expect(body['comment'], 'minder zout');
    expect(body['forProfileId'], isNull);

    // Success-feedback + de nieuwe rating verschijnt (upsert).
    expect(find.text('Beoordeling opgeslagen.'), findsOneWidget);
    expect(find.text('Tony Lievens (jezelf)'), findsOneWidget);
    expect(find.text('“minder zout”'), findsOneWidget);
    expect(find.text('Gemiddeld 4.0 sterren (1 beoordeling)'), findsOneWidget);
  });

  testWidgets('bewaart namens een kind via "Beoordeel voor"', (tester) async {
    final s = await _section(tester,
        children: [
          {'childId': 'c1', 'name': 'Lotte'},
        ]);

    // De dropdown toont jezelf + het kind.
    await tester.tap(find.widgetWithText(
        DropdownButtonFormField<String?>, 'Beoordeel voor'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(DropdownMenuItem<String?>, 'Lotte'),
        warnIfMissed: false);
    await tester.pumpAndSettle();

    // 5 sterren + opslaan → POST met forProfileId = kindprofiel-id.
    await tester.tap(find.byKey(ValueKey('star-5')));
    await tester.pump();
    await tester.tap(find.text('Beoordeling opslaan'));
    await tester.pumpAndSettle();

    expect(s.posts, hasLength(1));
    final body = s.lastPostBody();
    expect(body['value'], 5);
    expect(body['forProfileId'], 'c1');
    expect(body['comment'], isNull);

    // De rating staat nu op naam van het kind (veld + rating-rij).
    expect(find.text('Lotte'), findsNWidgets(2));
    expect(find.text('Beoordeling opgeslagen.'), findsOneWidget);
    expect(find.text('Gemiddeld 5.0 sterren (1 beoordeling)'), findsOneWidget);
  });

  testWidgets('laadt de bestaande rating voor omgeschaakt profiel voor',
      (tester) async {
    await _section(tester,
        initialRatings: [
          _rating(profileId: 'u1', value: 3, comment: 'lekker'),
          _rating(profileId: 'c1', value: 5),
        ],
        children: [
          {'childId': 'c1', 'name': 'Lotte'},
        ]);

    // Initieel (jezelf): 3 gevuld, 4e leeg.
    expect((tester.widget<IconButton>(find.byKey(ValueKey('star-3'))).icon as Icon).icon,
        Icons.star);
    expect((tester.widget<IconButton>(find.byKey(ValueKey('star-4'))).icon as Icon).icon,
        Icons.star_border);

    // Naar Lotte → haar rating (5) wordt voorgeladen.
    await tester.tap(find.widgetWithText(
        DropdownButtonFormField<String?>, 'Beoordeel voor'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(DropdownMenuItem<String?>, 'Lotte'),
        warnIfMissed: false);
    await tester.pumpAndSettle();
    expect((tester.widget<IconButton>(find.byKey(ValueKey('star-4'))).icon as Icon).icon,
        Icons.star);
    expect((tester.widget<IconButton>(find.byKey(ValueKey('star-5'))).icon as Icon).icon,
        Icons.star);
  });

  testWidgets('verwijdert een rating na bevestiging', (tester) async {
    final s = await _section(tester,
        initialRatings: [
          _rating(profileId: 'u1', value: 3, comment: 'lekker'),
        ]);

    // Verwijder-icoon → bevestigingsdialoog.
    await tester.tap(find.byKey(ValueKey('remove-u1')));
    await tester.pumpAndSettle();
    expect(find.text('Beoordeling verwijderen?'), findsOneWidget);
    await tester.tap(find.text('Verwijderen'));
    await tester.pumpAndSettle();

    // DELETE met profileId-query-param.
    expect(s.deletes, hasLength(1));
    expect(s.deletes.first.url.queryParameters['profileId'], 'u1');

    // Feedback + de rating is weg.
    expect(find.text('Beoordeling verwijderd.'), findsOneWidget);
    expect(find.text('Tony Lievens (jezelf)'), findsNothing);
    expect(find.text('Nog niet beoordeeld in dit huishouden.'), findsOneWidget);
  });
}
