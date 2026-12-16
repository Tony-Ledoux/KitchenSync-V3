import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Test-helpers voor het hamburgermenu ([AppShell]-end-drawer).
///
/// De oude bottom-bar (`NavigationBar` + `NavigationDestination`) is
/// vervangen door een end-drawer: de tests openen dus eerst de drawer
/// (hamburgerknop `Icons.menu`, uniek in de app) en tikken daarna het
/// [ListTile]-item. [openMenu] opent alleen; [tapMenuItem] opent én
/// tikt in één stap.

/// Opent de hamburger-drawer en wacht tot die volledig open is.
Future<void> openMenu(WidgetTester tester) async {
  await tester.tap(find.byIcon(Icons.menu));
  await tester.pumpAndSettle();
}

/// Opent de menu-drawer en tikt het item met [label].
Future<void> tapMenuItem(WidgetTester tester, String label) async {
  await openMenu(tester);
  await tester.tap(find.widgetWithText(ListTile, label));
  await tester.pumpAndSettle();
}
