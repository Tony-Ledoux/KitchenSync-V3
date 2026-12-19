import 'package:flutter/material.dart';

import 'package:frontend/core/data/api_client.dart';
import 'package:frontend/core/data/api_exception.dart';
import 'package:frontend/core/validators/validators.dart';
import 'package:frontend/core/widgets/app_form_sheet.dart';
import 'package:frontend/core/widgets/app_section_header.dart';
import 'package:frontend/core/widgets/app_text_field.dart';
import 'package:frontend/core/widgets/error_box.dart';
import 'package:frontend/features/products/services/household_product_service.dart';
import 'package:frontend/features/recipes/models/recipe.dart';
import 'package:frontend/features/recipes/services/recipe_service.dart';
import 'package:frontend/features/settings/models/product.dart';

import '../models/recipe_proposal.dart';
import '../services/ai_service.dart';

/// Fijntuning-formulier + voorstel-weergave voor
/// `POST /ai/generate-recipe` (API.md §8, v0.1.26) als [AppFormSheet].
///
/// **Voorstel-flow** (expliciete goedkeuring, nooit auto-saved):
/// 1. `form`: wens/categorie/porties invullen (alles optioneel) →
///    "Genereer" → [AiService.generateRecipe];
/// 2. `generating`: de LLM denkt na (tot een paar minuten);
/// 3. `proposal`: het voorstel tonen (naam, ingrediënten met
///    "nieuw"-badge, stappen, nieuw-producten met opslagvoorstel) —
///    "Bewaar" of "Verwerp" (of "Opnieuw" regeren);
/// 4. `saving`: "Bewaar" voert uit — eerst elke [NewProductProposal]
///    via [HouseholdProductService.create] (`POST /recipes/products`,
///    vóór het recept, zodat de ingrediënten op het nieuwe product-id
///    kunnen refereren), daarna het recept via [RecipeService.create]
///    (`POST /recipes`). De sheet pop't `true` na succes — de roepende
///    pagina ververs de lijst en toont de bevestiging.
///
/// Fouten (API.md §1.1, [ApiException]) tonen inline; de sheet sluit
/// niet op fout, dus de gebruiker kan "Opnieuw" of "Verwerp" kiezen.
class AiRecipeSheet extends StatefulWidget {
  const AiRecipeSheet({
    super.key,
    required this.ai,
    required this.recipes,
    required this.products,
  });

  final AiService ai;

  /// `POST /recipes` (na goedkeuring).
  final RecipeService recipes;

  /// `POST /recipes/products` voor de ontbrekende producten (na
  /// goedkeuring, vóór het recept).
  final HouseholdProductService products;

  @override
  State<AiRecipeSheet> createState() => _AiRecipeSheetState();
}

enum _Phase { form, generating, proposal, saving }

class _AiRecipeSheetState extends State<AiRecipeSheet> {
  final _formKey = GlobalKey<FormState>();
  final TextEditingController _description = TextEditingController();
  final TextEditingController _portions = TextEditingController();
  String? _category; // `null` = overal geschikt

  _Phase _phase = _Phase.form;
  String? _error;
  RecipeProposal? _proposal;

  /// Het signaal van de lopende generatie — "Annuleer" maakt de
  /// `generateRecipe`-call direct vast ([RequestCancelledException]).
  CancelSignal? _activeCancel;

  @override
  void dispose() {
    _description.dispose();
    _portions.dispose();
    super.dispose();
  }

  int? _portionsValue() {
    final t = _portions.text.trim();
    if (t.isEmpty) return null;
    final p = int.tryParse(t);
    return (p != null && p >= 1 && p <= 30) ? p : null;
  }

  /// Fase 1→3: het voorstel opvragen. Een mislukte call toont de
  /// contract-melding inline en keert terug naar het formulier.
  Future<void> _generate() async {
    if (!_formKey.currentState!.validate()) return;
    final desc = _description.text.trim();
    setState(() {
      _phase = _Phase.generating;
      _error = null;
    });
    final cancel = CancelSignal();
    _activeCancel = cancel;
    try {
      final p = await widget.ai.generateRecipe(
        description: desc.isEmpty ? null : desc,
        category: _category,
        portions: _portionsValue(),
        cancel: cancel,
      );
      if (!mounted) return;
      setState(() {
        _proposal = p;
        _phase = _Phase.proposal;
      });
    } on RequestCancelledException {
      // De gebruiker koos "Annuleer" — de sheet is al weg, géén melding.
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _phase = _Phase.form;
        _error = e.message;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _phase = _Phase.form;
        _error = 'Genereren mislukte. Probeer het opnieuw.';
      });
    } finally {
      if (identical(_activeCancel, cancel)) _activeCancel = null;
    }
  }

  /// "Annuleer" (generatie-fase): de lopende LLM-call laten vallen én de
  /// sheet sluiten. De call gooit [RequestCancelledException] in [_generate]
  /// — die wordt daar zwijgend geslikt.
  void _cancelGeneration() {
    _activeCancel?.cancel();
    Navigator.of(context).pop();
  }

  /// Fase 3→4: het voorstel opslaan — eerst de ontbrekende producten
  /// (zodat de ingrediënten op hun id kunnen refereren), daarna het
  /// recept. Pop't `true` na succes.
  Future<void> _approve() async {
    final p = _proposal!;
    setState(() {
      _phase = _Phase.saving;
      _error = null;
    });
    try {
      final createdByName = <String, String>{};
      for (final np in p.newProducts) {
        final created = await widget.products.create(
          name: np.name,
          category: np.category,
          unit: np.unit,
          units: np.units,
          allergens: np.allergens,
          storage: np.storage,
        );
        createdByName[np.name.trim().toLowerCase()] = created.id;
      }

      final ingredients = <RecipeIngredient>[];
      for (final i in p.ingredients) {
        final newId = i.productId ??
            createdByName[i.name.trim().toLowerCase()];
        ingredients.add(RecipeIngredient(
          productId: newId,
          customName: newId == null ? i.name : null,
          quantity: i.quantity,
          unit: i.unit,
        ));
      }

      await widget.recipes.create(
        name: p.name,
        description: p.description,
        category: p.category,
        ingredients: ingredients,
        steps: p.steps,
        portions: p.portions,
        prepMinutes: p.prepMinutes == 0 ? null : p.prepMinutes,
        cookMinutes: p.cookMinutes == 0 ? null : p.cookMinutes,
      );
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _phase = _Phase.proposal;
        _error = e.message;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _phase = _Phase.proposal;
        _error = 'Bewaren mislukte. Probeer het opnieuw.';
      });
    }
  }

  /// Terug naar het formulier (voor een nieuwe generatie).
  void _reset() {
    setState(() {
      _proposal = null;
      _phase = _Phase.form;
      _error = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final bool busy = _phase == _Phase.generating || _phase == _Phase.saving;

    final Widget body;
    if (_phase == _Phase.generating) {
      body = Padding(
        padding: const EdgeInsets.symmetric(vertical: 32),
        child: Column(
          children: [
            const CircularProgressIndicator(),
            const SizedBox(height: 16),
            Text(
              'De AI bedicht je recept — dit kan tot een paar minuten duren…',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium,
            ),
          ],
        ),
      );
    } else if (_phase == _Phase.proposal && _proposal != null) {
      body = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (_error != null) ...[
            ErrorBox(message: _error!),
            const SizedBox(height: 12),
          ],
          _ProposalView(proposal: _proposal!),
        ],
      );
    } else {
      body = Form(
        key: _formKey,
        autovalidateMode: AutovalidateMode.onUserInteraction,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (_error != null) ...[
              ErrorBox(message: _error!),
              const SizedBox(height: 12),
            ],
            AppTextField(
              controller: _description,
              label: 'Wens (optioneel)',
              hint: 'bv. vlot iets met restjes uit de kast',
              maxLines: 2,
            ),
          const SizedBox(height: 12),
          DropdownButtonFormField<String?>(
            initialValue: _category,
            decoration: const InputDecoration(
              labelText: 'Categorie (optioneel)',
              border: OutlineInputBorder(),
            ),
            items: [
              const DropdownMenuItem<String?>(
                value: null,
                child: Text('Overal geschikt'),
              ),
              for (final e in recipeCategoryLabels.entries)
                DropdownMenuItem<String?>(
                  value: e.key,
                  child: Text(e.value),
                ),
            ],
            onChanged: (v) => setState(() => _category = v),
          ),
          const SizedBox(height: 12),
            AppTextField(
              controller: _portions,
              label: 'Porties (optioneel)',
              hint: 'bv. 2',
              keyboardType: TextInputType.number,
              validator: Validators.positiveInt(
                min: 1,
                max: 30,
                allowEmpty: true,
                requiredMessage:
                    'Porties moet een heel getal zijn tussen 1 en 30.',
                invalidMessage:
                    'Porties moet een heel getal zijn tussen 1 en 30.',
                maxMessage:
                    'Porties moet een heel getal zijn tussen 1 en 30.',
              ),
            ),
          ],
        ),
      );
    }

    final List<Widget> actions;
    if (_phase == _Phase.generating) {
      // De LLM denkt na (tot ~2 min): buiten-klik sluit de sheet níét
      // (isDismissible: false op de call-site); de uitgang is
      // expliciet — "Annuleer" laat de call vallen én sluit.
      actions = [
        TextButton(
          onPressed: _cancelGeneration,
          child: const Text('Annuleer'),
        ),
      ];
    } else if (_phase == _Phase.form) {
      actions = [
        TextButton(
          onPressed: busy ? null : () => Navigator.of(context).pop(),
          child: const Text('Annuleren'),
        ),
        FilledButton.icon(
          onPressed: _generate,
          icon: const Icon(Icons.auto_awesome, size: 18),
          label: const Text('Genereer'),
        ),
      ];
    } else if (_phase == _Phase.proposal) {
      actions = [
        TextButton(
          onPressed: busy ? null : () => Navigator.of(context).pop(),
          child: const Text('Verwerp'),
        ),
        TextButton(
          onPressed: busy ? null : _reset,
          child: const Text('Opnieuw'),
        ),
        FilledButton.icon(
          onPressed: _approve,
          icon: const Icon(Icons.check, size: 18),
          label: const Text('Bewaar recept'),
        ),
      ];
    } else {
      actions = const [
        Padding(
          padding: EdgeInsets.symmetric(vertical: 8),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
              SizedBox(width: 12),
              Text('Bezig…'),
            ],
          ),
        ),
      ];
    }

    return AppFormSheet(
      title: 'AI-recept',
      subtitle:
          _phase == _Phase.proposal
              ? 'Dit is een voorstel — niets is nog opgeslagen.'
              : 'De AI stelt een recept voor uit de producten van dit '
                  'huishouden, rekening houdend met bestaande recepten en '
                  'de allergenen/te-voorkomende producten van jullie.',
      actions: actions,
      child: body,
    );
  }
}

/// Weergave van het voorstel (fase `proposal`): naam + meta,
/// ingrediënten (met "nieuw"-badge voor ontbrekende producten),
/// bereidingsstappen en per nieuw product de voorgestelde opslag.
/// ("Opnieuw" staat in de actiebalk, niet hier.)
class _ProposalView extends StatelessWidget {
  const _ProposalView({required this.proposal});

  final RecipeProposal proposal;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final newNames = {
      for (final np in proposal.newProducts) np.name.trim().toLowerCase(),
    };

    final meta = <String>[];
    if (proposal.category != null) {
      meta.add(recipeCategoryLabels[proposal.category] ??
          proposal.category!);
    }
    meta.add(proposal.portions == 1 ? '1 portie' :
        '${proposal.portions} porties');
    if (proposal.prepMinutes > 0) meta.add('prep ${proposal.prepMinutes} min');
    if (proposal.cookMinutes > 0) meta.add('bakken ${proposal.cookMinutes} min');

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          proposal.name,
          style: theme.textTheme.titleMedium
              ?.copyWith(fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 4),
        Text(
          meta.join(' · '),
          style: theme.textTheme.bodySmall
              ?.copyWith(color: theme.colorScheme.outline),
        ),
        if ((proposal.description ?? '').isNotEmpty) ...[
          const SizedBox(height: 8),
          Text(proposal.description!, style: theme.textTheme.bodyMedium),
        ],

        const SizedBox(height: 16),
        AppSectionHeader(title: 'Ingrediënten', icon: Icons.restaurant),
        const SizedBox(height: 8),
        for (final i in proposal.ingredients)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    i.name,
                    style: theme.textTheme.bodyMedium,
                  ),
                ),
                if (newNames.contains(i.name.trim().toLowerCase()))
                  Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 6, vertical: 2),
                    decoration: BoxDecoration(
                      color: theme.colorScheme.tertiaryContainer,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      'nieuw',
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: theme.colorScheme.onTertiaryContainer,
                      ),
                    ),
                  ),
                const SizedBox(width: 8),
                Text(
                  '${_fmtQty(i.quantity)} ${i.unit}',
                  style: theme.textTheme.bodySmall
                      ?.copyWith(color: theme.colorScheme.outline),
                ),
              ],
            ),
          ),

        if (proposal.steps.isNotEmpty) ...[
          const SizedBox(height: 16),
          AppSectionHeader(title: 'Bereiding', icon: Icons.play_circle_outline),
          const SizedBox(height: 8),
          for (var s = 0; s < proposal.steps.length; s++)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${s + 1}.',
                    style: theme.textTheme.bodyMedium
                        ?.copyWith(fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(proposal.steps[s],
                        style: theme.textTheme.bodyMedium),
                  ),
                ],
              ),
            ),
        ],

        if (proposal.newProducts.isNotEmpty) ...[
          const SizedBox(height: 16),
          AppSectionHeader(
            title: 'Nieuwe producten',
            icon: Icons.add_shopping_cart_outlined,
            subtitle:
                'Bij goedkeuring worden deze producten eerst aan je '
                'huishouden toegevoegd (met de voorgestelde opslagregels).',
          ),
          const SizedBox(height: 8),
          for (final np in proposal.newProducts)
            Container(
              margin: const EdgeInsets.only(bottom: 8),
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: theme.colorScheme.surfaceContainerLow,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(np.name,
                      style: theme.textTheme.titleSmall
                          ?.copyWith(fontWeight: FontWeight.w600)),
                  if (np.storage != null)
                    Text(
                      'Opslag: ${describeStorage(np.storage!)}',
                      style: theme.textTheme.bodySmall
                          ?.copyWith(color: theme.colorScheme.outline),
                    ),
                  if (np.units.isNotEmpty)
                    Text(
                      np.units
                          .map((u) =>
                              '${u.name} = ${_fmtQty(u.baseAmount)} ${u.baseUnit}')
                          .join(' · '),
                      style: theme.textTheme.bodySmall
                          ?.copyWith(color: theme.colorScheme.outline),
                    ),
                  if (np.allergens.isNotEmpty)
                    Text(
                      'Allergenen: ${np.allergens.join(', ')}',
                      style: theme.textTheme.bodySmall
                          ?.copyWith(color: theme.colorScheme.outline),
                    ),
                ],
              ),
            ),
        ],
      ],
    );
  }

  static String _fmtQty(num q) =>
      q == q.roundToDouble() ? q.toInt().toString() : q.toStringAsFixed(1);
}
