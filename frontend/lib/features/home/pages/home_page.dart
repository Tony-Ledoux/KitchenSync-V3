import 'package:flutter/material.dart';

import 'package:frontend/features/auth/services/auth_service.dart';
import 'package:frontend/features/home/pages/stubs/inventory_stub_page.dart';
import 'package:frontend/features/home/pages/stubs/planning_stub_page.dart';
import 'package:frontend/features/home/pages/stubs/shopping_stub_page.dart';
import 'package:frontend/features/products/pages/products_page.dart';
import 'package:frontend/features/recipes/pages/recipes_page.dart';
import 'package:frontend/features/home/widgets/home_content.dart';
import 'package:frontend/features/home/widgets/home_scaffold.dart';
import 'package:frontend/features/settings/pages/settings_page.dart';

/// Dashboard (v0.1.17, vervangt het oude setup-scherm): het startscherm
/// na inloggen, als de user **minstens één** huishouden heeft.
/// (0 huishoudens routeert [MyApp] direct naar de instellingen — daar
/// zitten "Nieuw huishouden aanmaken" en "Ik heb een uitnodiging".)
///
/// **Orchestrator**: het [HomeScaffold]-frame (header +
/// hamburgermenu met de zes tabs) + de actieve tab-content:
/// - **Home** → [HomeContent] (actief huishouden / eenmalige keuze);
/// - **Recepten** → [RecipesPage] (persoonlijke recepten + catalogus);
/// - **Producten** → [ProductsPage] (huishoud-producten);
/// - **Inventaris, Planning, Boodschappen** → stubs ("binnenkort",
///   nog géén feature-code);
/// - **Instellingen** → menu-item dat [SettingsPage] pusht (geen
///   tab-wissel — de selectieindex blijft op de actieve tab staan).
class HomePage extends StatefulWidget {
  const HomePage({super.key, required this.auth});

  /// Live sessietoestand (user + huishoudens + actief huishouden).
  final AuthService auth;

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  /// De actieve tab: 0 = Home, 1 = Inventaris, 2 = Recepten,
  /// 3 = Producten, 4 = Planning, 5 = Boodschappen. Index 6
  /// (Instellingen) wordt nooit "actief" — die pusht een scherm.
  int _tab = 0;

  void _openSettings() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => SettingsPage(auth: widget.auth)),
    );
  }

  @override
  Widget build(BuildContext context) {
    return HomeScaffold(
      auth: widget.auth,
      selectedIndex: _tab,
      onDestinationSelected: (index) {
        if (index == 6) {
          _openSettings();
          return;
        }
        setState(() => _tab = index);
      },
      body: switch (_tab) {
        0 => HomeContent(auth: widget.auth),
        1 => const InventoryStubPage(),
        2 => RecipesPage(auth: widget.auth),
        3 => ProductsPage(auth: widget.auth),
        4 => const PlanningStubPage(),
        _ => const ShoppingStubPage(),
      },
    );
  }
}
