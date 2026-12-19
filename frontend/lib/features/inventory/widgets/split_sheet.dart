import 'package:flutter/material.dart';

import 'package:frontend/core/data/api_exception.dart';
import 'package:frontend/core/validators/validators.dart';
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
/// (`POST /stock/inventory/{id}/split`, v0.1.32): de client stuurt alleen
/// het **nieuwe stuk** (`splitQuantity` als getal in de statische eenheid)
/// — de **server trekt af** (het origineel houdt
/// `quantity − splitQuantity`); het nieuwe item krijgt de doellocatie
/// (afwezig = Inname). De refreeze-guard (409 → dialoog → retry) komt
/// uit [attemptWithRefreeze].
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
  final _formKey = GlobalKey<FormState>();
  bool _busy = false;
  final TextEditingController _splitQty = TextEditingController();

  /// Splits-doel: `null` = Inname (staging) — het default.
  String? _target;

  @override
  void dispose() {
    _splitQty.dispose();
    super.dispose();
  }

  /// Toonbare invoer-hint: kwart van de voorraad + eenheid, bv.
  /// "Bijv. 250 g" (of "Bijv. 0,25" zonder eenheid).
  String get _splitHint {
    final unit = widget.item.unit;
    final suffix = (unit == null || unit.isEmpty) ? '' : ' $unit';
    return 'Bijv. ${formatQuantity(widget.item.quantity / 4)}$suffix';
  }

  String _locationLabel(String? locationId) {
    if (locationId == null) return 'Inname';
    for (final loc in widget.locations) {
      if (loc.id == locationId) return loc.name;
    }
    return 'Onbekend';
  }

  Future<void> _split() async {
    // Structuurde hoeveelheid (v0.1.32): alleen het **nieuwe stuk** als
    // getal — de server trekt af (het origineel houdt de rest).
    if (!_formKey.currentState!.validate()) return;
    final qty = parseQuantity(_splitQty.text)!;
    final unit = widget.item.unit;
    final newLabel =
        (unit == null || unit.isEmpty) ? formatQuantity(qty) : '${formatQuantity(qty)} $unit';
    if (_busy) return;
    setState(() => _busy = true);
    final target = _target;
    try {
      final done = await attemptWithRefreeze(
        context,
        (confirm) => widget.inventory.split(
          widget.item.id,
          splitQuantity: qty,
          splitUnit: unit,
          locationId: target,
          confirmRefreeze: confirm ? true : null,
        ),
      );
      if (!mounted) return;
      if (!done) return; // herinvriezing geannuleerd — terug naar de vorm
      Navigator.of(context).pop();
      AppSnackbar.showSuccess(context,
          'Gesplitst — nieuw item van $newLabel in ${_locationLabel(target)}.');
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
        child: Form(
          key: _formKey,
          autovalidateMode: AutovalidateMode.onUserInteraction,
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
              '${widget.item.displayName} — ${widget.item.quantityLabel}',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.outline,
              ),
            ),
            const SizedBox(height: 12),
            AppTextField(
              controller: _splitQty,
              label: 'Hoeveelheid nieuw item (van ${widget.item.quantityLabel})',
              icon: Icons.add_shopping_cart_outlined,
              hint: _splitHint,
              helper:
                  'De server trekt dit af van het originele item — het '
                  'origineel houdt de rest.',
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              validator: Validators.positiveNumber(
                emptyMessage:
                    'Vul in hoeveel het nieuwe item is (aantal groter dan 0).',
                notPositiveMessage:
                    'Vul in hoeveel het nieuwe item is (aantal groter dan 0).',
                maxExclusive: widget.item.quantity,
                maxMessage:
                    'Dat is alles of meer — splitsen vraagt een restje '
                    'achter te laten (gebruik dan "Verbruiken").',
              ),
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
      ),
    );
  }
}
