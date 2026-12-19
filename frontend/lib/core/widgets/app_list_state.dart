import 'package:flutter/material.dart';

import '../data/api_exception.dart';
import 'app_empty_state.dart';
import 'app_error_retry.dart';
import 'app_loading_view.dart';

/// Lijst-statenscheiding: **laden → fout → leeg → content** — de
/// app-brede eenheid voor het herhaalde
/// `if (loading) … else if (error != null) … else if (items.isEmpty) …`-
/// patroon in alle lijst-pagina's (boodschappen, voorraad, recepten,
/// producten, profielen, …).
///
/// De pagina zelf bouwt haar eigen content ([content] = de lijst-widget
/// met eigen rijen; [empty] = het lege-état) en geeft die door; deze
/// atoom beslist alleen welke staat zichtbaar is. Bij een [error] wordt
/// de Nederlandse API-melding (API.md §1.1) gehaald via de
/// [errorMessage]-helper; [fallback] geldt als de exception geen
/// contract-melding draagt.
class AppListState extends StatelessWidget {
  const AppListState({
    super.key,
    required this.loading,
    this.error,
    this.fallback = 'De lijst kon niet geladen worden.',
    required this.onRetry,
    required this.hasItems,
    required this.empty,
    required this.content,
  });

  /// `true` = initiale laad (spinner zichtbaar).
  final bool loading;

  /// Laadfout (`null` = géén); toont de API-melding + "Opnieuw proberen".
  final Object? error;

  /// Valback-melding als [error] geen contract-melding draagt.
  final String fallback;

  /// Retry-actie (meestal de `load`-methode van de pagina).
  final VoidCallback onRetry;

  /// `false` = leeg-état ([empty]) i.p.v. [content].
  final bool hasItems;

  /// Lege-état (meestal een [AppEmptyState]).
  final Widget empty;

  /// De lijst-zelf (ListView met de pagina's eigen rijen).
  final Widget content;

  @override
  Widget build(BuildContext context) {
    if (loading) return const AppLoadingView();
    final e = error;
    if (e != null) {
      return AppErrorRetry(
        message: errorMessage(e, fallback: fallback),
        onRetry: onRetry,
      );
    }
    if (!hasItems) return empty;
    return content;
  }
}
