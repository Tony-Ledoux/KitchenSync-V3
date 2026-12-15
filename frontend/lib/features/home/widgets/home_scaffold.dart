import 'package:flutter/material.dart';

/// Het dashboard-frame (Scaffold + `NavigationBar`) van de app.
///
/// Zeven tabs: **Home** (het dashboard zelf), vijf tab-pagina's
/// (Inventaris, Recepten, Producten, Planning, Boodschappen —
/// [HomeScaffold] zelf weet niks over die inhoud) en **Instellingen**. De roeper
/// bezit de geselecteerde index en schakelt [body]; "Instellingen"
/// is géén tab-wissel, maar een push naar het instellingen-scherm —
/// de selectieindex blijft op de actieve tab staan.
class HomeScaffold extends StatelessWidget {
  const HomeScaffold({
    super.key,
    required this.body,
    this.appBarTitle = 'KitchenSync',
    this.selectedIndex = 0,
    this.onDestinationSelected,
  });

  /// De tab-inhoud ([HomeContent] of een stub-pagina).
  final Widget body;

  /// De AppBar-titel.
  final String appBarTitle;

  /// De actieve tab (0 = Home, 1..5 = tab-pagina's); "Instellingen" (6)
  /// wordt nooit als geselecteerd getoond — die pusht een scherm.
  final int selectedIndex;

  /// Geroepen bij elke tik op de balk (index 0..6).
  final ValueChanged<int>? onDestinationSelected;

  /// De zeven tab-bestemmingen; index 6 (Instellingen) = push, geen tab.
  static const List<(IconData icon, String label)> destinations = [
    (Icons.home_outlined, 'Home'),
    (Icons.inventory_2_outlined, 'Inventaris'),
    (Icons.restaurant_menu, 'Recepten'),
    (Icons.category, 'Producten'),
    (Icons.calendar_month_outlined, 'Planning'),
    (Icons.shopping_cart_outlined, 'Boodschappen'),
    (Icons.settings_outlined, 'Instellingen'),
  ];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(appBarTitle)),
      body: body,
      bottomNavigationBar: NavigationBar(
        selectedIndex: selectedIndex,
        onDestinationSelected: onDestinationSelected,
        destinations: [
          for (final (icon, label) in destinations)
            NavigationDestination(icon: Icon(icon), label: label),
        ],
      ),
    );
  }
}
