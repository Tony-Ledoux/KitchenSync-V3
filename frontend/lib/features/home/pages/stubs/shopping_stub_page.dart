import 'package:flutter/material.dart';

import 'package:frontend/features/home/widgets/stub_page.dart';

/// **Stub** voor de Boodschappen-tab:
/// alleen de [StubPage], nog géén feature-code — de echte
/// boodschappenlijst volgt later als eigen feature.
class ShoppingStubPage extends StatelessWidget {
  const ShoppingStubPage({super.key});

  @override
  Widget build(BuildContext context) {
    return const StubPage(
      icon: Icons.shopping_cart_outlined,
      title: 'Boodschappen',
      subtitle:
          'Samengestelde boodschappenlijst op basis van je voorraad — binnenkort in de app.',
    );
  }
}
