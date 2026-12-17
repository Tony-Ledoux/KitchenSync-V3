import 'package:flutter/material.dart';

import 'package:frontend/core/data/api_exception.dart';
import 'package:frontend/core/widgets/app_confirm_dialog.dart';
import 'package:frontend/core/widgets/app_snackbar.dart';
import 'package:frontend/core/widgets/app_text_field.dart';
import 'package:frontend/features/inventory/models/inventory_item.dart';
import 'package:frontend/features/inventory/services/inventory_service.dart';

/// **Verbruiken** als modal (quick-actie vanaf de item-kaart, v0.1.30):
/// twee manieren om een voorraaditem te gebruiken —
///
/// - **Alles gebruiken** — bevestigingsdialoog, dan `consume` zonder
///   hoeveelheid (item verdwijnt, 204);
/// - **Deels gebruiken** — het veld "Wat is er dan over?" is de
///   **overgebleven** hoeveelheid (vrije tekst; de server rekent niet).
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
  bool _busy = false;
  final TextEditingController _remaining = TextEditingController();

  @override
  void dispose() {
    _remaining.dispose();
    super.dispose();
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
    await _consume(remaining: null,
        success: '"${widget.item.displayName}" volledig gebruikt.');
  }

  Future<void> _consumePartial() async {
    final remaining = _remaining.text.trim();
    if (remaining.isEmpty) {
      AppSnackbar.showWarning(context, 'Vul in hoeveel er overblijft.');
      return;
    }
    await _consume(
      remaining: remaining,
      success: 'Deels gebruikt — over: $remaining.',
    );
  }

  Future<void> _consume({
    required String? remaining,
    required String success,
  }) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await widget.inventory.consume(widget.item.id,
          remainingQuantity: remaining);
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
              '${widget.item.displayName} — ${widget.item.quantityText}',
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
              controller: _remaining,
              label: 'Wat is er dan over? (van ${widget.item.quantityText})',
              icon: Icons.scale_outlined,
              hint: 'Bijv. 750 g (als je 250 g hebt gebruikt)',
              helper:
                  'Je vult in wat er **in de voorraad overblijft** — de '
                  'app kan niet bijrekenen (hoeveelheden zijn vrije tekst).',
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
    );
  }
}
