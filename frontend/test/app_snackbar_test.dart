import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:frontend/core/widgets/app_snackbar.dart';

/// `AppSnackbar` is de enige plek voor app-brede meldingen:
/// groen = succes, rood = fout (thema-kleur), één tegelijk.
void main() {
  Widget host() {
    return MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => Center(
            child: TextButton(
              onPressed: () => AppSnackbar.showSuccess(context, 'x'),
              child: const Text('anker'),
            ),
          ),
        ),
      ),
    );
  }

  testWidgets('showSuccess = groene achtergrond + check-icoon', (tester) async {
    await tester.pumpWidget(host());

    final context = tester.element(find.text('anker'));
    AppSnackbar.showSuccess(context, 'Succesvol afgemeld.');
    await tester.pumpAndSettle();

    final bar = tester.widget<SnackBar>(find.byType(SnackBar));
    expect(bar.backgroundColor, const Color(0xFF2E7D32));
    expect(find.text('Succesvol afgemeld.'), findsOneWidget);
    expect(find.byIcon(Icons.check_circle), findsOneWidget);
  });

  testWidgets('showError = themerrood + fout-icoon', (tester) async {
    await tester.pumpWidget(host());

    final context = tester.element(find.text('anker'));
    AppSnackbar.showError(context, 'Wisselen mislukte: onbekend huishouden.');
    await tester.pumpAndSettle();

    final bar = tester.widget<SnackBar>(find.byType(SnackBar));
    final errorContainer =
        Theme.of(tester.element(find.text('anker'))).colorScheme.errorContainer;
    expect(bar.backgroundColor, errorContainer);
    expect(find.text('Wisselen mislukte: onbekend huishouden.'), findsOneWidget);
    expect(find.byIcon(Icons.error_outline), findsOneWidget);
  });

  testWidgets('showWarning = amber + waarschuwing-icoon', (tester) async {
    await tester.pumpWidget(host());

    final context = tester.element(find.text('anker'));
    AppSnackbar.showWarning(context, 'Je sessie verloopt binnen 1 minuut.');
    await tester.pumpAndSettle();

    final bar = tester.widget<SnackBar>(find.byType(SnackBar));
    expect(bar.backgroundColor, const Color(0xFFF9A825));
    expect(find.text('Je sessie verloopt binnen 1 minuut.'), findsOneWidget);
    expect(find.byIcon(Icons.warning_amber_rounded), findsOneWidget);
  });

  testWidgets('showInfo = blauw + info-icoon', (tester) async {
    await tester.pumpWidget(host());

    final context = tester.element(find.text('anker'));
    AppSnackbar.showInfo(context, 'Je bent nu lid van "Huis van Tony".');
    await tester.pumpAndSettle();

    final bar = tester.widget<SnackBar>(find.byType(SnackBar));
    expect(bar.backgroundColor, const Color(0xFF1565C0));
    expect(find.text('Je bent nu lid van "Huis van Tony".'), findsOneWidget);
    expect(find.byIcon(Icons.info_outline), findsOneWidget);
  });

  testWidgets('nieuwe snackbar verdringt de vorige (één tegelijk)', (tester) async {
    await tester.pumpWidget(host());

    final context = tester.element(find.text('anker'));
    AppSnackbar.showSuccess(context, 'eerste');
    await tester.pump();
    AppSnackbar.showError(context, 'tweede');
    await tester.pumpAndSettle();

    expect(find.text('eerste'), findsNothing);
    expect(find.text('tweede'), findsOneWidget);
  });
}
