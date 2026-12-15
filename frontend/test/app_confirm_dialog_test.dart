import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:frontend/core/widgets/app_confirm_dialog.dart';

/// `AppConfirmDialog` is de enige plek voor bevestigingsvragen (uitloggen,
/// account/huishouden/kind/lid/locatie wissen). Test: titel + melding +
/// labels, en de `show`-return (`true` = bevestigen, `false` = annuleren).
void main() {
  Widget host() => MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => Center(
              child: TextButton(
                onPressed: () async {
                  await AppConfirmDialog.show(
                    context,
                    title: 'Kind verwijderen?',
                    message: '"Jan" wordt uit het huishouden verwijderd.',
                    confirmLabel: 'Verwijderen',
                    danger: true,
                  );
                },
                child: const Text('anker'),
              ),
            ),
          ),
        ),
      );

  testWidgets('toont titel, melding en maatwerk-labels', (tester) async {
    await tester.pumpWidget(host());
    await tester.tap(find.text('anker'));
    await tester.pumpAndSettle();

    expect(find.text('Kind verwijderen?'), findsOneWidget);
    expect(
        find.text('"Jan" wordt uit het huishouden verwijderd.'), findsOneWidget);
    expect(find.text('Verwijderen'), findsOneWidget);
    expect(find.text('Annuleren'), findsOneWidget);
  });

  testWidgets('bevestigen sluit de dialoog (show → true)', (tester) async {
    var result = false;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => Center(
            child: TextButton(
              onPressed: () async {
                result = await AppConfirmDialog.show(
                    context, title: 'x', message: 'y');
              },
              child: const Text('anker'),
            ),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('anker'));
    await tester.pumpAndSettle();

    await tester.tap(find.widgetWithText(FilledButton, 'Bevestigen'));
    await tester.pumpAndSettle();

    expect(result, isTrue);
    expect(find.text('x'), findsNothing);
  });

  testWidgets('annuleren sluit de dialoog (show → false)', (tester) async {
    var result = true;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => Center(
            child: TextButton(
              onPressed: () async {
                result = await AppConfirmDialog.show(
                    context, title: 'x', message: 'y');
              },
              child: const Text('anker'),
            ),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('anker'));
    await tester.pumpAndSettle();

    await tester.tap(find.widgetWithText(TextButton, 'Annuleren'));
    await tester.pumpAndSettle();

    expect(result, isFalse);
    expect(find.text('x'), findsNothing);
  });
}
