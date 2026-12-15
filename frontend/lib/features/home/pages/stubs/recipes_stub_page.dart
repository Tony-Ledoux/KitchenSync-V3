import 'package:flutter/material.dart';

import 'package:frontend/features/home/widgets/stub_page.dart';

/// **Stub** voor de Recepten-tab:
/// alleen de [StubPage], nog géén feature-code — de echte recepten-flow
/// volgt later als eigen feature.
class RecipesStubPage extends StatelessWidget {
  const RecipesStubPage({super.key});

  @override
  Widget build(BuildContext context) {
    return const StubPage(
      icon: Icons.restaurant_menu,
      title: 'Recepten',
      subtitle:
          'Recepten en suggesties op basis van je voorraad — binnenkort in de app.',
    );
  }
}
