import 'package:flutter/material.dart';

import 'package:frontend/core/data/api_exception.dart';
import 'package:frontend/core/validators/validators.dart';
import 'package:frontend/core/widgets/app_snackbar.dart';
import 'package:frontend/core/widgets/app_text_field.dart';
import 'package:frontend/features/inventory/models/inventory_item.dart'
    show parseQuantity;
import 'package:frontend/features/shopping/services/shopping_service.dart';

/// "Item toevoegen" (API.md §5 Boodschappenlijst, v0.1.34):
/// `POST /planning/shoppinglist` met `{name, quantity?, unit?}`.
///
/// Aantal + eenheid gaan **samen** — de server weigert een aantal
/// zonder eenheid (`400 VALIDATION_ERROR`), dus het scherm valideert
/// dat zelf al: aantal ingevuld + eenheid leeg = fout, géén call.
/// Pop't `true` na een succesvolle toevoeging (de pagina re-sync't).
class AddItemSheet extends StatefulWidget {
  const AddItemSheet({super.key, required this.shopping});

  final ShoppingService shopping;

  @override
  State<AddItemSheet> createState() => _AddItemSheetState();
}

class _AddItemSheetState extends State<AddItemSheet> {
  final _formKey = GlobalKey<FormState>();
  final TextEditingController _name = TextEditingController();
  final TextEditingController _quantity = TextEditingController();
  final TextEditingController _unit = TextEditingController();

  bool _submitting = false;

  @override
  void dispose() {
    _name.dispose();
    _quantity.dispose();
    _unit.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final context = this.context;
    // Lokale voorvalidatie (spiegel van de server-regels, §5): de
    // validator op het eenheidsveld checkt de cross-field-regel
    // "aantal vereist een eenheid".
    if (!_formKey.currentState!.validate()) return;
    setState(() => _submitting = true);

    final name = _name.text.trim();
    final qtyText = _quantity.text.trim();
    final quantity = qtyText.isEmpty ? null : parseQuantity(qtyText);
    final unit = _unit.text.trim();

    try {
      await widget.shopping.create(
        name,
        quantity: quantity,
        unit: quantity == null ? null : unit,
      );
      if (!context.mounted) return;
      AppSnackbar.showSuccess(context, '"$name" toegevoegd.');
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
      padding: EdgeInsets.fromLTRB(
          16, 8, 16, MediaQuery.viewInsetsOf(context).bottom + 24),
      child: Form(
        key: _formKey,
        autovalidateMode: AutovalidateMode.onUserInteraction,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Item toevoegen',
              style: theme.textTheme.titleLarge
                  ?.copyWith(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 16),
            AppTextField(
              controller: _name,
              label: 'Naam',
              hint: 'Bv. melk, brood, kipfilet',
              icon: Icons.shopping_cart_outlined,
              textInputAction: TextInputAction.next,
              validator: Validators.compose([
                Validators.required(message: 'De naam is verplicht.'),
                Validators.maxLength(
                    100, 'De naam is te lang (max 100 tekens).'),
              ]),
            ),
            const SizedBox(height: 12),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  flex: 2,
                  child: AppTextField(
                    controller: _quantity,
                    label: 'Aantal (optioneel)',
                    hint: 'Bv. 1,5',
                    icon: Icons.numbers,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    textInputAction: TextInputAction.next,
                    validator: Validators.positiveNumber(allowEmpty: true),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  flex: 3,
                  child: AppTextField(
                    controller: _unit,
                    label: 'Eenheid (bij aantal)',
                    hint: 'Bv. gram, stuks, liter',
                    icon: Icons.straighten,
                    // Cross-field: een aantal zonder eenheid weigert de
                    // server (§5) — hier al afvangen op het eenheidsveld.
                    validator: (value) =>
                        (_quantity.text.trim().isNotEmpty &&
                                (value ?? '').trim().isEmpty)
                            ? 'Een aantal heeft een eenheid nodig (bv. "gram").'
                            : null,
                  ),
                ),
              ],
            ),
          const SizedBox(height: 20),
          Align(
            alignment: AlignmentDirectional.centerEnd,
            child: FilledButton.icon(
              onPressed: _submitting ? null : _submit,
              icon: _submitting
                  ? const SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.add_shopping_cart),
              label: const Text('Toevoegen'),
            ),
          ),
          ],
        ),
      ),
    );
  }
}
