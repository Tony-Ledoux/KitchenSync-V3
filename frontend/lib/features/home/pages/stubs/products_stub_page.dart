import 'package:flutter/material.dart';

import 'package:frontend/features/home/widgets/stub_page.dart';

/// **Stub** voor de Producten-tab:
/// alleen de [StubPage], nog géén feature-code — de echte
/// producten-omgang volgt later als eigen feature.
class ProductsStubPage extends StatelessWidget {
  const ProductsStubPage({super.key});

  @override
  Widget build(BuildContext context) {
    return const StubPage(
      icon: Icons.category,
      title: 'Producten',
      subtitle:
          'Je productcatalogus, eigen en global — binnenkort in de app.',
    );
  }
}
