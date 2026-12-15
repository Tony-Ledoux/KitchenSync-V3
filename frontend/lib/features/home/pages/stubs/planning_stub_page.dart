import 'package:flutter/material.dart';

import 'package:frontend/features/home/widgets/stub_page.dart';

/// **Stub** voor de Planning-tab:
/// alleen de [StubPage], nog géén feature-code — de echte
/// weekplanning (maaltijden per dag) volgt later als eigen feature.
class PlanningStubPage extends StatelessWidget {
  const PlanningStubPage({super.key});

  @override
  Widget build(BuildContext context) {
    return const StubPage(
      icon: Icons.calendar_month_outlined,
      title: 'Planning',
      subtitle:
          'Maaltijden per dag plannen op basis van je recepten en voorraad — binnenkort in de app.',
    );
  }
}
