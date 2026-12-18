import 'package:flutter/material.dart';

import 'package:frontend/core/data/api_exception.dart';
import 'package:frontend/core/widgets/app_card.dart';
import 'package:frontend/core/widgets/app_confirm_dialog.dart';
import 'package:frontend/core/widgets/app_empty_state.dart';
import 'package:frontend/core/widgets/app_error_retry.dart';
import 'package:frontend/core/widgets/app_loading_view.dart';
import 'package:frontend/core/widgets/app_snackbar.dart';
import 'package:frontend/features/auth/services/auth_service.dart';
import 'package:frontend/features/settings/models/child_profile.dart';
import 'package:frontend/features/settings/models/member.dart';
import 'package:frontend/features/settings/services/household_service.dart';
import 'package:frontend/features/shopping/models/shopping.dart';
import 'package:frontend/features/shopping/services/shopping_live_sync.dart';
import 'package:frontend/features/shopping/services/shopping_service.dart';
import 'package:frontend/features/shopping/widgets/add_item_sheet.dart';
import 'package:frontend/features/shopping/widgets/missing_items_sheet.dart';

/// Boodschappen-tab (API.md §5, v0.1.34): de **gezamenlijke**
/// boodschappenlijst van het huishouden — elk lid mag toevoegen,
/// wijzigen, afvinken en verwijderen (géén OWNER-grenzen).
///
/// - **Live-sync (SSE, §11)** via [ShoppingLiveSync]: de volledige staat
///   uit `GET /planning/shoppinglist` + de mutatie-events erop; bij
///   stream-herstel eerst een volledige re-sync. De lijst blijft volledig
///   bruikbaar zónder de stream (die is een verrijking, geen vereiste).
/// - **Afvinken** = `PATCH …/{id}` met `checked: true` — de server vult
///   `checkedBy` (de aanroeper) in; het item zakt naar beneden met de
///   label `door <profiel>`. Ontvinken wist `checkedBy` (server-side).
/// - **"Ontbrekende invullen"** = de missing-items-flow (v0.1.34):
///   `GET /planning/missing-items` als voorkeuring,
///   `POST /planning/shoppinglist/from-missing` voor de toevoeging.
///
/// De tenant-context (`householdId`) komt uitsluitend uit de
/// gateway-headers (AGENTS.md) — de body's bevatten die nooit.
class ShoppingPage extends StatefulWidget {
  const ShoppingPage({super.key, required this.auth});

  final AuthService auth;

  @override
  State<ShoppingPage> createState() => _ShoppingPageState();
}

class _ShoppingPageState extends State<ShoppingPage> {
  late final ShoppingService _shopping = ShoppingService(widget.auth.api);
  late final ShoppingLiveSync _sync = ShoppingLiveSync(_shopping);
  late final HouseholdService _household =
      HouseholdService(widget.auth.api);

  bool _starting = true;
  Object? _loadError;

  /// Profiel-id → naam (leden + kinderen) — voor de "door X"-labels.
  /// Best-effort: bij een mislukte lookup toont het label het id zelf.
  Map<String, String> _profileNames = const {};

  @override
  void initState() {
    super.initState();
    _sync.addListener(_rebuild);
    _start();
    _loadProfiles();
  }

  void _rebuild() {
    if (mounted) setState(() {});
  }

  /// Initiele laden (re-sync) + events aansluiten.
  Future<void> _start() async {
    try {
      await _sync.start();
      if (!mounted) return;
      setState(() {
        _loadError = null;
        _starting = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loadError = e;
        _starting = false;
      });
    }
  }

  @override
  void dispose() {
    _sync.removeListener(_rebuild);
    _sync.dispose();
    super.dispose();
  }

  /// Leden + kindprofielen → [profileId, naam] (zelfde best-effort-patroon
  /// als de Planning-tab).
  Future<void> _loadProfiles() async {
    final householdId = widget.auth.session.currentHousehold?.id;
    if (householdId == null) return;
    List<Member> members = const [];
    List<ChildProfile> children = const [];
    try {
      members = await _household.members(householdId);
    } catch (_) {
      // best-effort: de labels tonen dan de id's zelf.
    }
    try {
      children = await _household.children(householdId);
    } catch (_) {
      // best-effort: de labels tonen dan alleen de leden.
    }
    if (!mounted) return;
    setState(() => _profileNames = {
          for (final m in members)
            m.userId: m.displayName,
          for (final c in children) c.childId: c.name,
        });
  }

  String _message(Object e) {
    if (e is ApiException) return e.message;
    if (e is NetworkException) return e.message;
    return 'De boodschappenlijst kon niet geladen worden.';
  }

  // ── Acties ────────────────────────────────────────────────────────────

  /// Vinken/ontvinken: `PATCH …/{id}` (de server vult `checkedBy` in of
  /// wist het, §5) + directe re-sync van deze client (deterministischer
  /// dan wachten op het eigen SSE-event).
  Future<void> _toggleCheck(ShoppingItem item) async {
    final context = this.context;
    try {
      await _shopping.patch(item.id, checked: !item.checked);
      await _sync.refresh();
    } on ApiException catch (e) {
      if (!context.mounted) return;
      AppSnackbar.showError(context, e.message);
    } catch (_) {
      if (!context.mounted) return;
      AppSnackbar.showError(
          context, 'Afvinken mislukte. Probeer het opnieuw.');
    }
  }

  /// "Ontbrekende invullen" → het voorkeuringsscherm; pop't `true` na
  /// een succesvolle toevoeging → directe re-sync.
  Future<void> _openMissing() async {
    final context = this.context;
    final added = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (_) => MissingItemsSheet(shopping: _shopping),
    );
    if (added == true) {
      await _sync.refresh();
    }
  }

  /// Item verwijderen: bevestiging + `DELETE …/{id}` + re-sync.
  Future<void> _delete(ShoppingItem item) async {
    final context = this.context;
    final ok = await AppConfirmDialog.show(
      context,
      title: 'Item verwijderen?',
      message: '"${item.name}" wordt van de lijst gehaald.',
      confirmLabel: 'Verwijderen',
      danger: true,
    );
    if (!ok) return;
    try {
      await _shopping.remove(item.id);
      await _sync.refresh();
    } on ApiException catch (e) {
      if (!context.mounted) return;
      AppSnackbar.showError(context, e.message);
    } catch (_) {
      if (!context.mounted) return;
      AppSnackbar.showError(
          context, 'Verwijderen mislukte. Probeer het opnieuw.');
    }
  }

  /// "Alles wissen": bevestiging + `DELETE /planning/shoppinglist`
  /// (idempotent, §5) + re-sync.
  Future<void> _clearAll() async {
    final context = this.context;
    final ok = await AppConfirmDialog.show(
      context,
      title: 'Alles wissen?',
      message:
          'De volledige boodschappenlijst van het huishouden wordt gewist '
          '(ook de afgevinkte rijen).',
      confirmLabel: 'Wissen',
      danger: true,
    );
    if (!ok) return;
    try {
      await _shopping.clearAll();
      await _sync.refresh();
    } on ApiException catch (e) {
      if (!context.mounted) return;
      AppSnackbar.showError(context, e.message);
    } catch (_) {
      if (!context.mounted) return;
      AppSnackbar.showError(
          context, 'Wissen mislukte. Probeer het opnieuw.');
    }
  }

  /// "Item toevoegen" → het invoerscherm; pop't `true` na succes →
  /// directe re-sync.
  Future<void> _openAdd() async {
    final context = this.context;
    final added = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (_) => AddItemSheet(shopping: _shopping),
    );
    if (added == true) {
      await _sync.refresh();
    }
  }

  // ── UI ────────────────────────────────────────────────────────────────

  /// Eén rij: checkbox + naam + optionele hoeveelheid + optioneel
  /// "door …" (de afvinkende profielnaam) + verwijderen.
  Widget _itemRow(ShoppingItem item) {
    final theme = Theme.of(context);
    final checkerName = item.checkedBy == null
        ? null
        : (_profileNames[item.checkedBy!] ?? item.checkedBy);
    return AppCard(
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
      margin: const EdgeInsets.only(bottom: 8),
      child: Row(
        children: [
          Checkbox(
            value: item.checked,
            visualDensity: VisualDensity.compact,
            onChanged: (_) => _toggleCheck(item),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  item.name,
                  style: item.checked
                      ? theme.textTheme.bodyLarge?.copyWith(
                          decoration: TextDecoration.lineThrough,
                          color: theme.colorScheme.outline,
                        )
                      : null,
                ),
                if (item.quantityLabel.isNotEmpty)
                  Text(
                    item.quantityLabel,
                    style: theme.textTheme.bodySmall
                        ?.copyWith(color: theme.colorScheme.outline),
                  ),
                if (checkerName != null)
                  Text(
                    'door $checkerName',
                    style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.outline,
                        fontStyle: FontStyle.italic),
                  ),
              ],
            ),
          ),
          IconButton(
            tooltip: 'Verwijderen',
            icon: const Icon(Icons.delete_outline),
            onPressed: () => _delete(item),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final items = _sync.items;

    final Widget content;
    if (_starting) {
      content = const AppLoadingView();
    } else if (_loadError != null) {
      content = AppErrorRetry(
        message: _message(_loadError!),
        onRetry: _start,
      );
    } else if (items.isEmpty) {
      content = const AppEmptyState(
        icon: Icons.shopping_cart_outlined,
        title: 'Nog geen boodschappen.',
        subtitle:
            'Voeg iets toe — of vul de ontbrekende ingrediënten in voor '
            'de geplande week.',
      );
    } else {
      final unchecked = [for (final i in items) if (!i.checked) i];
      final checked = [for (final i in items) if (i.checked) i];
      content = ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
        children: [
          for (final item in unchecked) _itemRow(item),
          if (checked.isNotEmpty) ...[
            const SizedBox(height: 4),
            Padding(
              padding: const EdgeInsets.only(left: 4, top: 8, bottom: 8),
              child: Text(
                'Afgevinkt',
                style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w600,
                    color: theme.colorScheme.outline),
              ),
            ),
            for (final item in checked) _itemRow(item),
          ],
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Actierij: missing-items-flow + alles wissen.
        if (!_starting && _loadError == null)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
            child: Row(
              children: [
                Expanded(
                  child: FilledButton.tonalIcon(
                    onPressed: _openMissing,
                    icon: const Icon(Icons.inventory_2),
                    label: const Text('Ontbrekende invullen'),
                  ),
                ),
                if (items.isNotEmpty)
                  TextButton(
                    onPressed: _clearAll,
                    style: TextButton.styleFrom(
                      foregroundColor: theme.colorScheme.error,
                    ),
                    child: const Text('Alles wissen'),
                  ),
              ],
            ),
          ),
        Expanded(child: content),
        if (!_starting && _loadError == null)
          PositionedFAB(onPressed: _openAdd),
      ],
    );
  }
}

/// Rechtsonder-FAB (de tab-body staat buiten een [Scaffold], dus de
/// app-standaard is een drijvende knop binnen de layout zelf — zelfde
/// conventie als [PlanningPage]).
class PositionedFAB extends StatelessWidget {
  const PositionedFAB({super.key, required this.onPressed});

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      child: Align(
        alignment: Alignment.centerRight,
        child: FloatingActionButton.extended(
          onPressed: onPressed,
          icon: const Icon(Icons.add_shopping_cart),
          label: const Text('Toevoegen'),
        ),
      ),
    );
  }
}
