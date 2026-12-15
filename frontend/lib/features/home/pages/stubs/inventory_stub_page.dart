import 'package:flutter/material.dart';

import 'package:frontend/features/home/widgets/stub_page.dart';

/// **Stub** voor de Inventaris-tab (kortingslijst & voorraad):
/// alleen de [StubPage], nog géén feature-code — de echte inventaris
/// volgt later als eigen feature.
class InventoryStubPage extends StatelessWidget {
  const InventoryStubPage({super.key});

  @override
  Widget build(BuildContext context) {
    return const StubPage(
      icon: Icons.inventory_2_outlined,
      title: 'Inventaris',
      subtitle:
          'Kortingslijst & voorraad op één plek — binnenkort in de app.',
    );
  }
}
