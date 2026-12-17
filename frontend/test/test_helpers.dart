import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Test-helpers voor het hamburgermenu ([AppShell]-end-drawer).
///
/// De oude bottom-bar (`NavigationBar` + `NavigationDestination`) is
/// vervangen door een end-drawer: de tests openen dus eerst de drawer
/// (hamburgerknop `Icons.menu`, uniek in de app) en tikken daarna het
/// [ListTile]-item. [openMenu] opent alleen; [tapMenuItem] opent én
/// tikt in één stap.
///
/// Beide stellen eerst een **realistische (mobiele) test-oppervlakte** in
/// (zie [_phoneSurface]).

/// Stelt een realistische mobiele test-oppervlakte in (800×1200 logisch,
/// hetzelfde profiel dat de overige menu-tests al gebruiken, bv.
/// [profile_page_test.dart]).
///
/// Waarom: de default test-oppervlakte (800×600) is te **kort** voor de
/// end-drawer: inhoud (avatar + navigatie-tabs) + de vaste footer
/// (Instellingen + Uitloggen) zijn samen langer dan 600px, waardoor de
/// scroll-viewports clip-rect het laatste tab-item (bv. "Boodschappen")
/// deels afknippt en dat item niet meer te tikken is. Op 800×1200 past
/// alles met ruimte; dezelfde waarde als de tests die hun eigen
/// oppervlakte instellen, dus geen conflicterende overrides.
///
/// `addTearDown` herstelt de default (800×600) aan het eind van de test.
void _phoneSurface(WidgetTester tester) {
  tester.view.physicalSize = const Size(800, 1200);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
}

/// Opent de hamburger-drawer en wacht tot die volledig open is.
Future<void> openMenu(WidgetTester tester) async {
  _phoneSurface(tester);
  await tester.pumpAndSettle();
  await tester.tap(find.byIcon(Icons.menu));
  await tester.pumpAndSettle();
}

/// Opent de menu-drawer en tikt het item met [label].
Future<void> tapMenuItem(WidgetTester tester, String label) async {
  await openMenu(tester);
  await tester.tap(find.widgetWithText(ListTile, label));
  await tester.pumpAndSettle();
}
