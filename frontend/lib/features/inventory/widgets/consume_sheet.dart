import 'package:flutter/material.dart';

import 'package:frontend/core/data/api_exception.dart';
import 'package:frontend/core/validators/validators.dart';
import 'package:frontend/core/widgets/app_confirm_dialog.dart';
import 'package:frontend/core/widgets/app_snackbar.dart';
import 'package:frontend/core/widgets/app_text_field.dart';
import 'package:frontend/features/inventory/models/inventory_item.dart';
import 'package:frontend/features/inventory/services/inventory_service.dart';

/// **Verbruiken** als modal (quick-actie vanaf de item-kaart, v0.1.30;
/// structuurde hoeveelheid v0.1.32): twee manieren om een voorraaditem
/// te gebruiken —
///
/// - **Alles gebruiken** — bevestigingsdialoog, dan `consume` zonder
///   hoeveelheid (item verdwijnt, 204);
/// - **Deels gebruiken** — het veld "Wat je gebruikt hebt" is een
///   **getal** in de statische eenheid van het item; de **server trekt
///   af** (`rest = quantity − usedQuantity`, v0.1.32).
///
/// Dezelfde contract-calls als de Verbruiken-tab van de [ItemActionSheet]
/// (`POST /stock/inventory/{id}/consume`) — de quick-actie is de
/// kortere weg ernaartoe, de volledige sheet blijft op tikken.
class ConsumeSheet extends StatefulWidget {
  const ConsumeSheet({
    super.key,
    required this.item,
    required this.inventory,
  });

  final InventoryItem item;
  final InventoryService inventory;

  static Future<void> show(
    BuildContext context, {
    required InventoryItem item,
    required InventoryService inventory,
  }) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => ConsumeSheet(item: item, inventory: inventory),
    );
  }

  @override
  State<ConsumeSheet> createState() => _ConsumeSheetState();
}

class _ConsumeSheetState extends State<ConsumeSheet> {
  final _formKey = GlobalKey<FormState>();
  bool _busy = false;
  final TextEditingController _used = TextEditingController();

  @override
  void dispose() {
    _used.dispose();
    super.dispose();
  }

  /// Toonbare invoer-hint: helft van de voorraad + eenheid, bv.
  /// "Bijv. 500 g" (of "Bijv. 0,5" zonder eenheid).
  String get _hintSuffix {
    final unit = widget.item.unit;
    final suffix = (unit == null || unit.isEmpty) ? '' : ' $unit';
    return 'Bijv. ${formatQuantity(widget.item.quantity / 2)}$suffix';
  }

  Future<void> _consumeAll() async {
    final ok = await AppConfirmDialog.show(
      context,
      title: 'Alles gebruiken?',
      message:
          '"${widget.item.displayName}" wordt volledig verbruikt en '
          'verdwijnt uit de voorraad.',
      confirmLabel: 'Gebruiken',
    );
    if (!ok) return;
    await _consume(
        used: null, success: '"${widget.item.displayName}" volledig gebruikt.');
  }

  Future<void> _consumePartial() async {
    // Structuurde hoeveelheid (v0.1.32): "wat je gebruikt hebt" als
    // getal; de server trekt af (rest = quantity − usedQuantity).
    if (!_formKey.currentState!.validate()) return;
    final used = parseQuantity(_used.text)!;
    final unit = widget.item.unit;
    final rest = widget.item.quantity - used;
    final restLabel = (unit == null || unit.isEmpty)
        ? formatQuantity(rest)
        : '${formatQuantity(rest)} $unit';
    await _consume(
      used: used,
      success: 'Deels gebruikt — over: $restLabel.',
    );
  }

  Future<void> _consume({
    required double? used,
    required String success,
  }) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await widget.inventory.consume(
        widget.item.id,
        usedQuantity: used,
        usedUnit: used != null ? widget.item.unit : null,
      );
      if (!mounted) return;
      Navigator.of(context).pop();
      AppSnackbar.showSuccess(context, success);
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
              'Verbruiken',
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
            FilledButton.icon(
              onPressed: _busy ? null : _consumeAll,
              icon: const Icon(Icons.check, size: 18),
              label: const Text('Alles gebruiken'),
            ),
            const SizedBox(height: 12),
            AppTextField(
              controller: _used,
              label:
                  'Wat je gebruikt hebt (van ${widget.item.quantityLabel})',
              icon: Icons.scale_outlined,
              hint: _hintSuffix,
              helper:
                  'Je vult in wat je **gebruikt hebt** — de server trekt '
                  'dat af van de voorraad.',
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              validator: Validators.positiveNumber(
                emptyMessage:
                    'Vul in wat je hebt gebruikt (aantal groter dan 0).',
                notPositiveMessage:
                    'Vul in wat je hebt gebruikt (aantal groter dan 0).',
                maxExclusive: widget.item.quantity,
                maxMessage:
                    'Dat is alles of meer — gebruik dan "Alles gebruiken".',
              ),
            ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: _busy ? null : _consumePartial,
              icon: const Icon(Icons.remove_shopping_cart, size: 18),
              label: const Text('Deels gebruiken'),
            ),
            ],
          ),
        ),
      ),
    );
  }
}
