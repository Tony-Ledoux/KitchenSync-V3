import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:frontend/data/api_config.dart';
import 'package:frontend/main.dart';
import 'package:frontend/pages/login_page.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    ApiConfig.resetForTests();
  });

  testWidgets('Login-scherm toont e-mail + wachtwoordveld', (WidgetTester tester) async {
    await tester.pumpWidget(const MyApp());

    expect(find.text('Welkom terug'), findsOneWidget);
    expect(find.text('E-mail'), findsOneWidget);
    expect(find.text('Wachtwoord'), findsOneWidget);
    expect(find.text('Nog geen account?'), findsOneWidget);
  });

  testWidgets('Lege submit toont validatiefouten', (WidgetTester tester) async {
    await tester.pumpWidget(const MyApp());

    await tester.tap(find.widgetWithText(FilledButton, 'Inloggen'));
    await tester.pump();

    expect(find.text('E-mail is verplicht.'), findsOneWidget);
    expect(find.text('Wachtwoord is verplicht.'), findsOneWidget);
  });

  testWidgets('Registratiemodus toont herhaal-veld', (WidgetTester tester) async {
    await tester.pumpWidget(const MyApp());

    await tester.tap(find.widgetWithText(TextButton, 'Registreren'));
    await tester.pump();

    expect(find.text('Maak een account'), findsOneWidget);
    expect(find.text('Herhaal wachtwoord'), findsOneWidget);
    expect(find.text('Al een account?'), findsOneWidget);
  });

  testWidgets('Volledige visuele flow: inloggen → instellingen → uitloggen', (WidgetTester tester) async {
    await tester.pumpWidget(const MyApp());

    // Inloggen met een geldig e-mail + wachtwoord (min 8 tekens).
    await tester.enterText(find.byType(TextField).at(0), 'tonyl@voorbeeld.be');
    await tester.enterText(find.byType(TextField).at(1), 'wachtwoord123');
    await tester.tap(find.widgetWithText(FilledButton, 'Inloggen'));

    // Submit simuleert 1 s laadtijd — fake clock vooruitspoelen.
    await tester.pump(const Duration(seconds: 2));

    // Instellingen-scherm.
    expect(find.text('Instellingen'), findsOneWidget);
    expect(find.text('Tony Lievens'), findsOneWidget);
    expect(find.text('Het huishouden van Tony'), findsOneWidget);

    // Uitloggen via bevestigingsdialog (tile ligt onderin de lazy ListView).
    await tester.scrollUntilVisible(find.text('Uitloggen'), 200);
    await tester.tap(find.widgetWithText(InkWell, 'Uitloggen'));
    await tester.pumpAndSettle();
    expect(find.text('Uitloggen?'), findsOneWidget);

    await tester.tap(find.widgetWithText(FilledButton, 'Uitloggen'));
    await tester.pump();

    // Terug op het login-scherm.
    expect(find.text('Welkom terug'), findsOneWidget);
  });

  testWidgets('Wachtwoord-toggle werkt', (WidgetTester tester) async {
    await tester.pumpWidget(const MaterialApp(home: LoginPage()));

    final field = tester.widget<TextField>(find.byType(TextField).at(1));
    expect(field.obscureText, isTrue);

    await tester.tap(find.byIcon(Icons.visibility_outlined));
    await tester.pump();

    final after = tester.widget<TextField>(find.byType(TextField).at(1));
    expect(after.obscureText, isFalse);
  });

  testWidgets('Settings is vóór aanmelden bereikbaar (⚙️) en toont de URL', (WidgetTester tester) async {
    await tester.pumpWidget(const MyApp());

    await tester.tap(find.byIcon(Icons.settings_outlined));
    await tester.pumpAndSettle();

    expect(find.text('Verbinding'), findsOneWidget);
    expect(find.text('Server-URL (gateway)'), findsOneWidget);
    expect(find.text(ApiConfig.defaultBaseUrl), findsOneWidget);
    // Niet-ingelogd: geen account-/sessie-secties.
    expect(find.text('Account'), findsNothing);
    expect(find.text('Sessie'), findsNothing);
  });

  testWidgets('Ongeldige URL wordt afgewezen in de editor', (WidgetTester tester) async {
    await tester.pumpWidget(const MyApp());

    await tester.tap(find.byIcon(Icons.settings_outlined));
    await tester.pumpAndSettle();

    await tester.tap(find.widgetWithText(InkWell, 'Server-URL (gateway)'));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField), 'niet-geen-url');
    await tester.tap(find.widgetWithText(FilledButton, 'Opslaan'));
    await tester.pump();

    expect(find.text('Voer een geldige URL in, bijv. http://localhost:8080'), findsOneWidget);
    // Dialog blijft open, URL ongewijzigd.
    expect(find.byType(AlertDialog), findsOneWidget);
    expect(ApiConfig.baseUrl, ApiConfig.defaultBaseUrl);
  });

  testWidgets('Geldige URL wordt bewaard en overleefd door herlaad', (WidgetTester tester) async {
    await tester.pumpWidget(const MyApp());

    await tester.tap(find.byIcon(Icons.settings_outlined));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(InkWell, 'Server-URL (gateway)'));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byType(TextField),
      'http://192.168.1.50:8080/', // trailing slash moet genormaliseerd worden
    );
    await tester.tap(find.widgetWithText(FilledButton, 'Opslaan'));
    await tester.pumpAndSettle();

    expect(ApiConfig.baseUrl, 'http://192.168.1.50:8080');
    // De tile toont de nieuwe URL.
    expect(find.text('http://192.168.1.50:8080'), findsOneWidget);

    // Lokaal bewaard: herladen herinnert de waarde.
    ApiConfig.resetForTests();
    await ApiConfig.load();
    expect(ApiConfig.baseUrl, 'http://192.168.1.50:8080');
  });
}
