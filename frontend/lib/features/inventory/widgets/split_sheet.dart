import 'package:flutter/material.dart';

import 'package:frontend/core/data/api_exception.dart';
import 'package:frontend/core/widgets/app_snackbar.dart';
import 'package:frontend/core/widgets/app_text_field.dart';
import 'package:frontend/features/inventory/models/inventory_item.dart';
import 'package:frontend/features/inventory/services/inventory_service.dart';
import 'package:frontend/features/inventory/widgets/location_picker_sheet.dart';
import 'package:frontend/features/inventory/widgets/refreeze_guard.dart';
import 'package:frontend/features/settings/models/storage_location.dart';

/// **Splitsen** als modal (quick-actie vanaf de item-kaart, v0.1.30):
/// een deel afsplitsen als nieuw item (bv. "250 g wegnemen uit 1 kg").
///
/// Dezelfde contract-call als de Splitsen-tab van de [ItemActionSheet]
/// (`POST /stock/inventory/{id}/split`): de client stuurt **beide**
/// hoeveelheden (de server rekent niet); het nieuwe item krijgt de
/// doellocatie (afwezig = Inname). De refreeze-guard (409 → dialoog →
/// retry) komt uit [attemptWithRefreeze].
///
/// De geopend-regel (v0.1.30, server-side): splitsen = aangebroken — het
/// item is daarna per definitie geopend (eerste openingsdatum blijft
/// staan; het nieuwe stuk erft die status).
class SplitSheet extends StatefulWidget {
  const SplitSheet({
    super.key,
    required this.item,
    required this.inventory,
    required this.locations,
  });

  final InventoryItem item;
  final InventoryService inventory;
  final List<StorageLocation> locations;

  static Future<void> show(
    BuildContext context, {
    required InventoryItem item,
    required InventoryService inventory,
    required List<StorageLocation> locations,
  }) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => SplitSheet(
        item: item,
        inventory: inventory,
        locations: locations,
      ),
    );
  }

  @override
  State<SplitSheet> createState() => _SplitSheetState();
}

class _SplitSheetState extends State<SplitSheet> {
  bool _busy = false;
  final TextEditingController _newQty = TextEditingController();
  final TextEditingController _originalQty = TextEditingController();

  /// Splits-doel: `null` = Inname (staging) — het default.
  String? _target;

  @override
  void dispose() {
    _newQty.dispose();
    _originalQty.dispose();
    super.dispose();
  }

  String _locationLabel(String? locationId) {
    if (locationId == null) return 'Inname';
    for (final loc in widget.locations) {
      if (loc.id == locationId) return loc.name;
    }
    return 'Onbekend';
  }

  Future<void> _split() async {
    final newQty = _newQty.text.trim();
    final originalQty = _originalQty.text.trim();
    if (newQty.isEmpty || originalQty.isEmpty) {
      AppSnackbar.showWarning(context,
          'Vul beide hoeveelheden in (nieuw item én overblijvend).');
      return;
    }
    if (_busy) return;
    setState(() => _busy = true);
    final target = _target;
    try {
      final done = await attemptWithRefreeze(
        context,
        (confirm) => widget.inventory.split(
          widget.item.id,
          originalQuantityText: originalQty,
          splitQuantityText: newQty,
          locationId: target,
          confirmRefreeze: confirm ? true : null,
        ),
      );
      if (!mounted) return;
      if (!done) return; // herinvriezing geannuleerd — terug naar de vorm
      Navigator.of(context).pop();
      AppSnackbar.showSuccess(context,
          'Gesplitst — nieuw item van $newQty in ${_locationLabel(target)}.');
    } on ApiException catch (e) {
      if (mounted) AppSnackbar.showError(context, e.message);
    } catch (_) {
      if (mounted) {
        AppSnackbar.showError(context, 'Actie mislukte. Probeer het opnieuw.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Splitsen',
              style: theme.textTheme.titleMedium
                  ?.copyWith(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 2),
            Text(
              '${widget.item.displayName} — ${widget.item.quantityText}',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.outline,
              ),
            ),
            const SizedBox(height: 12),
            AppTextField(
              controller: _newQty,
              label: 'Hoeveelheid nieuw item',
              icon: Icons.add_shopping_cart_outlined,
              hint: 'Bijv. 250 g',
            ),
            const SizedBox(height: 8),
            AppTextField(
              controller: _originalQty,
              label: 'Hoeveelheid origineel (overblijft)',
              icon: Icons.shopping_cart_outlined,
              hint: 'Bijv. 750 g',
            ),
            const SizedBox(height: 8),
            AppTextField(
              label: 'Nieuw item naar…',
              icon: Icons.home_outlined,
              readOnly: true,
              onTap: _busy
                  ? null
                  : () async {
                      final picked = await LocationPickerSheet.show(
                        context,
                        locations: widget.locations,
                        currentLocationId: _target,
                      );
                      if (picked == null || !mounted) return;
                      setState(() => _target = picked.isEmpty ? null : picked);
                    },
              helper: _target == null
                  ? 'Inname (default)'
                  : _locationLabel(_target),
            ),
            const SizedBox(height: 4),
            Text(
              'Splitsen maakt het item per definitie geopend '
              '(eerste openingsdatum blijft staan).',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.outline,
              ),
            ),
            const SizedBox(height: 12),
            FilledButton.icon(
              onPressed: _busy ? null : _split,
              icon: const Icon(Icons.call_split, size: 18),
              label: const Text('Splitsen'),
            ),
          ],
        ),
      ),
    );
  }
}
