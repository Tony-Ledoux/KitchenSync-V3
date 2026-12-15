import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:frontend/core/widgets/app_form_sheet.dart';

/// `AppFormSheet` is het keyboard-aware frame voor alle formulier-sheets
/// (kindprofiel, uitnodiging, opslaglocatie, …). Tests: structuur
/// (kop/body/actiebalk), het meeschuiven met het toetsenbord
/// (`viewInsets.bottom` als bottom-padding) en géén overflow op smalle
/// schermen (actions in een `Wrap`).
void main() {
  Widget host(List<Widget>? actions) => MaterialApp(
        home: Scaffold(
          body: AppFormSheet(
            title: 'Kind toevoegen',
            subtitle: 'Geef het kind een naam.',
            actions: actions,
            child: const Text('formulier'),
          ),
        ),
      );

  testWidgets('toont kop (titel + subtitle), body en actiebalk',
      (tester) async {
    await tester.pumpWidget(host(const [
      TextButton(onPressed: null, child: Text('Annuleren')),
      FilledButton(onPressed: null, child: Text('Bewaren')),
    ]));

    expect(find.text('Kind toevoegen'), findsOneWidget);
    expect(find.text('Geef het kind een naam.'), findsOneWidget);
    expect(find.text('formulier'), findsOneWidget);
    expect(find.text('Annuleren'), findsOneWidget);
    expect(find.text('Bewaren'), findsOneWidget);
    // Body is scrollbaar (lange formulieren blijven bereikbaar).
    expect(find.byType(SingleChildScrollView), findsOneWidget);
    // Actiebalk is één Wrap (niet Row → geen overflow).
    expect(find.byType(Wrap), findsOneWidget);
  });

  testWidgets('hoogte is beperkt tot 85% van het venster', (tester) async {
    // Testview = 800×600 logische px → max. hoogte 510.
    await tester.pumpWidget(host(null));

    final box = tester.widget<ConstrainedBox>(
        find.byWidgetPredicate((w) =>
            w is ConstrainedBox && w.constraints.maxHeight == 600 * 0.85));
    expect(box.constraints.maxHeight, 600 * 0.85);
  });

  testWidgets('schuift mee met het toetsenbord (viewInsets.bottom)',
      (tester) async {
    // Zoals in de echte app: de sheet wordt via showModalBottomSheet in de
    // overlay getoond (daar leest de root-MediaQuery uit fromView → ziet de
    // echte viewInsets; een Scaffold-body zou die shadowen).
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => Center(
            child: TextButton(
              onPressed: () => showModalBottomSheet<void>(
                context: context,
                builder: (_) => const AppFormSheet(
                  title: 't',
                  child: Text('x'),
                ),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    // Geen keyboard → geen bottom-padding.
    expect(_outerBottomPadding(tester), 0.0);

    // Android toetsenbord opent → [AppFormSheet] krijgt bottom-padding (de
    // test-view haalt die via fromView met de dpr van de testomgeving) en
    // schuift daardoor omhoog in plaats van te overlopen.
    tester.view.viewInsets = const FakeViewPadding(bottom: 300);
    await tester.pump();

    expect(_outerBottomPadding(tester), greaterThan(0.0));
  });

  testWidgets('smal scherm + lange acties → Wrap, géén overflow',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(240, 600));
    addTearDown(() async => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(host(const [
      TextButton(onPressed: null, child: Text('Heel-lange-annuleren-knop')),
      FilledButton(
          onPressed: null, child: Text('Heel-lange-bewaren-knop')),
    ]));
    await tester.pump();

    // Beide acties blijven zichtbaar; de Wrap wikkelt in plaats van een
    // RenderFlex-overflow te gooien.
    expect(find.text('Heel-lange-annuleren-knop'), findsOneWidget);
    expect(find.text('Heel-lange-bewaren-knop'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}

/// De bottom-padding van de buitenste [Padding] van [AppFormSheet] — die is
/// exact `viewInsets.bottom`, dus deze waarde is het signaal dat de sheet
/// meeschuift met het toetsenbord.
double _outerBottomPadding(WidgetTester tester) {
  final el = tester.element(
    find.descendant(
      of: find.byType(AppFormSheet),
      matching: find.byType(Padding),
    ).first,
  );
  return (el.widget as Padding).padding.resolve(TextDirection.ltr).bottom;
}
