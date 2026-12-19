import 'package:flutter/material.dart';

import 'package:frontend/features/auth/services/auth_service.dart';
import 'package:frontend/features/planning/pages/planning_page.dart';
import 'package:frontend/features/inventory/pages/inventory_page.dart';
import 'package:frontend/features/products/pages/products_page.dart';
import 'package:frontend/features/recipes/pages/recipes_page.dart';
import 'package:frontend/features/home/widgets/home_content.dart';
import 'package:frontend/features/home/widgets/home_scaffold.dart';
import 'package:frontend/features/settings/pages/settings_page.dart';
import 'package:frontend/features/shopping/pages/shopping_page.dart';

/// Dashboard (v0.1.17, vervangt het oude setup-scherm): het startscherm
/// na inloggen, als de user **minstens één** huishouden heeft.
/// (0 huishoudens routeert [MyApp] direct naar de instellingen — daar
/// zitten "Nieuw huishouden aanmaken" en "Ik heb een uitnodiging".)
///
/// **Orchestrator**: het [HomeScaffold]-frame (header +
/// hamburgermenu met de zes tabs) + de actieve tab-content:
/// - **Home** → [HomeContent] (actief huishouden / eenmalige keuze +
///   voorraad-stats, v0.1.29);
/// - **Inventaris** → [InventoryPage] (voorraad + voedselveiligheid,
///   v0.1.29);
/// - **Recepten** → [RecipesPage] (persoonlijke recepten + catalogus);
/// - **Producten** → [ProductsPage] (huishoud-producten);
/// - **Planning** → [PlanningPage] (weekoverzicht + weekmenu-generatie,
///   v0.1.33);
/// - **Boodschappen** → [ShoppingPage] (gezamenlijke boodschappenlijst +
///   missing-items + SSE-live-sync, v0.1.34);
/// - **Instellingen** → menu-item dat [SettingsPage] pusht (geen
///   tab-wissel — de selectieindex blijft op de actieve tab staan).
///
/// **Deep-link** (v0.1.29): de Home-stats-kaart ("spoedig verlopend" /
/// "in de Inname") roept [openInventory] → tab 1 + de bijbehorende
/// filter-chip. [inventoryFilterVersion] verhoogt per deep-link, zodat
/// ook een herhaalde deep-link met dezelfde filter herkend wordt.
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

  /// Deep-link-filter voor de Inventaris-tab (v0.1.29): `null` = geen
  /// deep-link, `'verlopend'` of `'inname'`.
  String? _inventoryFilter;

  /// Verhoogt bij elke deep-link (zie klas-documentatie).
  int _inventoryFilterVersion = 0;

  /// Vanuit de Home-stats-kaart naar de Inventaris-tab met de
  /// bijbehorende filter-chip.
  void _openInventory(String filter) {
    setState(() {
      _inventoryFilter = filter;
      _inventoryFilterVersion++;
      _tab = 1;
    });
  }

  /// Snelkoppeling vanuit het Home-dashboard (v0.1.35): rechtstreeks
  /// naar tab 1..5 (Inventaris, Recepten, Producten, Planning,
  /// Boodschappen). Index 6 = Instellingen (push, géén tab — zelfde
  /// conventie als het hamburgermenu).
  void _openTab(int tab) {
    if (tab == 6) {
      _openSettings();
      return;
    }
    if (tab >= 0 && tab < 6) {
      setState(() => _tab = tab);
    }
  }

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
        0 => HomeContent(
            auth: widget.auth,
            onOpenInventory: _openInventory,
            onOpenTab: _openTab,
          ),
        1 => InventoryPage(
            auth: widget.auth,
            filter: _inventoryFilter,
            filterVersion: _inventoryFilterVersion,
          ),
        2 => RecipesPage(auth: widget.auth),
        3 => ProductsPage(auth: widget.auth),
        4 => PlanningPage(auth: widget.auth),
        5 => ShoppingPage(auth: widget.auth),
        _ => const SizedBox.shrink(),
      },
    );
  }
}
