import 'package:flutter/material.dart';

import 'package:frontend/core/data/api_exception.dart';
import 'package:frontend/core/widgets/app_loading_view.dart';
import 'package:frontend/core/widgets/app_snackbar.dart';
import 'package:frontend/features/shopping/models/shopping.dart';
import 'package:frontend/features/shopping/services/shopping_service.dart';

/// "Ontbrekende invullen" (API.md §5 missing-items, v0.1.34): de
/// berekende tekorten over het 7-daags venster (`GET /planning/missing-
/// items`) als voorkeuring, met "Voeg toe" die ze aan de lijst voegt
/// (`POST /planning/shoppinglist/from-missing`; al-ongevinkte items
/// slaat de server over → `{added, skipped}`).
///
/// Staten:
/// - **laden** → spinner;
/// - **fout** → melding + "Opnieuw";
/// - **unavailable** (`unavailable: true`) → amber-hint: de voorraad óf
///   recepten waren niet te raadplegen — géén "niets ontbreekt";
/// - **geen maaltijden** (`mealsCount: 0`) → neutrale info;
/// - **items** → lijst met `avoidedBy`-waarschuwingen + toevoegknop.
///
/// Pop't `true` na een succesvolle toevoeging (de pagina re-sync't).
class MissingItemsSheet extends StatefulWidget {
  const MissingItemsSheet({super.key, required this.shopping});

  final ShoppingService shopping;

  @override
  State<MissingItemsSheet> createState() => _MissingItemsSheetState();
}

class _MissingItemsSheetState extends State<MissingItemsSheet> {
  bool _loading = true;
  Object? _loadError;
  MissingItems? _missing;
  bool _submitting = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _loadError = null;
    });
    try {
      final missing = await widget.shopping.missingItems();
      if (!mounted) return;
      setState(() {
        _missing = missing;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loadError = e;
        _loading = false;
      });
    }
  }

  Future<void> _add() async {
    final context = this.context;
    setState(() => _submitting = true);
    try {
      final result = await widget.shopping.fromMissing();
      if (!context.mounted) return;
      final skipped = result.skipped;
      AppSnackbar.showSuccess(
        context,
        skipped > 0
            ? '${result.added.length} toegevoegd, $skipped al op de lijst (overgeslagen).'
            : '${result.added.length} toegevoegd aan de lijst.',
      );
      Navigator.of(context).pop(true);
    } on ApiException catch (e) {
      if (!context.mounted) return;
      setState(() => _submitting = false);
      AppSnackbar.showError(context, e.message);
    } catch (_) {
      if (!context.mounted) return;
      setState(() => _submitting = false);
      AppSnackbar.showError(
          context, 'Toevoegen mislukte. Probeer het opnieuw.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Ontbrekende ingrediënten',
            style: theme.textTheme.titleLarge
                ?.copyWith(fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 4),
          Text(
            'Tekorten voor de geplande week, rekening houdend met de '
            'voorraad.',
            style: theme.textTheme.bodySmall
                ?.copyWith(color: theme.colorScheme.outline),
          ),
          const SizedBox(height: 16),
          if (_loading)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 24),
              child: AppLoadingView(),
            )
          else if (_loadError != null)
            _errorState(theme)
          else
            _content(theme),
        ],
      ),
    );
  }

  Widget _errorState(ThemeData theme) {
    final e = _loadError!;
    final message = e is ApiException
        ? e.message
        : 'De berekening kon niet geladen worden.';
    return Column(
      children: [
        Text(message, textAlign: TextAlign.center),
        const SizedBox(height: 12),
        FilledButton.tonal(
          onPressed: _load,
          child: const Text('Opnieuw proberen'),
        ),
      ],
    );
  }

  Widget _content(ThemeData theme) {
    final missing = _missing!;

    if (missing.unavailable) {
      // V0.1.34: 502-equivalent — de voorraad óf recepten waren niet te
      // raadplegen. Niet "niets ontbreekt" tonen (dat zou onwaar zijn).
      return Column(
        children: [
          Icon(Icons.cloud_off, size: 40, color: theme.colorScheme.outline),
          const SizedBox(height: 12),
          Text(
            'De voorraad of recepten zijn nu niet te raadplegen.',
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 12),
          FilledButton.tonal(
            onPressed: _load,
            child: const Text('Opnieuw proberen'),
          ),
        ],
      );
    }

    if (missing.mealsCount == 0) {
      // Geen maaltijden in het venster → items: [] (geen fout, §5).
      return Column(
        children: [
          Icon(Icons.restaurant_outlined,
              size: 40, color: theme.colorScheme.outline),
          const SizedBox(height: 12),
          const Text(
            'Er staat nog niets gepland in de komende week — '
            'dus is er ook niets om te kopen.',
            textAlign: TextAlign.center,
          ),
        ],
      );
    }

    final withWarning =
        [for (final i in missing.items) if (i.avoidedBy.isNotEmpty) i].length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final item in missing.items)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(item.name),
                      if (item.avoidedBy.isNotEmpty)
                        Text(
                          item.avoidedBy.length == 1
                              ? '⚠ Vermijdt door 1 profiel'
                              : '⚠ Vermijdt door ${item.avoidedBy.length} profielen',
                          style: theme.textTheme.bodySmall?.copyWith(
                              color: theme.colorScheme.error),
                        ),
                    ],
                  ),
                ),
                Text(
                  item.quantityLabel,
                  style: theme.textTheme.bodyMedium
                      ?.copyWith(color: theme.colorScheme.outline),
                ),
              ],
            ),
          ),
        if (withWarning > 0)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              'Items met ⚠ worden vermeden door minstens één profiel in '
              'dit huishouden — kies bewust.',
              style: theme.textTheme.bodySmall
                  ?.copyWith(color: theme.colorScheme.outline),
            ),
          ),
        const SizedBox(height: 16),
        Align(
          alignment: AlignmentDirectional.centerEnd,
          child: FilledButton.icon(
            onPressed: _submitting ? null : _add,
            icon: _submitting
                ? const SizedBox(
                    width: 14,
                    height: 14,
                    child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.add_shopping_cart),
            label: Text(
              missing.items.length == 1
                  ? '1 item toevoegen'
                  : '${missing.items.length} items toevoegen',
            ),
          ),
        ),
      ],
    );
  }
}
