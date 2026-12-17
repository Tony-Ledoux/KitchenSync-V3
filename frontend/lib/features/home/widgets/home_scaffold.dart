import 'package:flutter/material.dart';

import 'package:frontend/core/widgets/app_shell.dart';
import 'package:frontend/features/auth/services/auth_service.dart';
import 'package:frontend/features/auth/services/logout_feedback.dart';
import 'package:frontend/features/auth/widgets/drawer_avatar.dart';

/// Het dashboard-frame: het [AppShell]-frame (header + hamburgermenu) +
/// de actieve tab-content.
///
/// Zes tab-contenten: **Home** (het dashboard zelf), vijf tab-pagina's
/// (Inventaris, Recepten, Producten, Planning, Boodschappen —
/// [HomeScaffold] zelf weet niks over die inhoud). **Instellingen** is
/// géén tab: het is een item in het hamburgermenu (index 6 in
/// [onDestinationSelected]) dat een scherm pusht — de selectieindex
/// blijft op de actieve tab staan.
///
/// De oude bottom-bar (`NavigationBar`) is vervangen door het
/// hamburgermenu; de tabs zijn nu [AppMenuItem]'s in de drawer.
class HomeScaffold extends StatelessWidget {
  const HomeScaffold({
    super.key,
    required this.body,
    required this.auth,
    this.selectedIndex = 0,
    this.onDestinationSelected,
  });

  /// De tab-inhoud ([HomeContent] of een stub-pagina).
  final Widget body;

  /// De auth-service — voor het "Uitloggen"-item in het menu.
  final AuthService auth;

  /// De actieve tab (0 = Home, 1..5 = tab-pagina's); "Instellingen" (6)
  /// wordt nooit als geselecteerd getoond — die pusht een scherm.
  final int selectedIndex;

  /// Geroepen bij elke tik op de menu-item (index 0..6).
  final ValueChanged<int>? onDestinationSelected;

  /// De zes navigeerbare tabs (0..5); index 6 = Instellingen (push).
  static const List<(IconData icon, String label)> destinations = [
    (Icons.home_outlined, 'Home'),
    (Icons.inventory_2_outlined, 'Inventaris'),
    (Icons.restaurant_menu, 'Recepten'),
    (Icons.category, 'Producten'),
    (Icons.calendar_month_outlined, 'Planning'),
    (Icons.shopping_cart_outlined, 'Boodschappen'),
  ];

  @override
  Widget build(BuildContext context) {
    return AppShell(
      body: body,
      pageTitle: destinations[selectedIndex].$2,
      menuItems: [
        for (var i = 0; i < destinations.length; i++)
          AppMenuItem(
            icon: destinations[i].$1,
            label: destinations[i].$2,
            onTap: () => onDestinationSelected?.call(i),
          ),
      ],
      // Index 6 (Instellingen) = een menu-item, géén tab: de roeper
      // pusht het instellingenscherm.
      onSettings: () => onDestinationSelected?.call(6),
      onLogout: () => logoutWithFeedback(context, auth),
      // De ingelogde user: avatar bovenaan het menu.
      drawerAvatar: drawerAvatarFor(auth),
    );
  }
}
