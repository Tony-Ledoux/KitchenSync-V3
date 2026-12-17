import 'dart:async';

import 'package:flutter/material.dart';

import 'package:frontend/core/data/api_exception.dart';
import 'package:frontend/core/widgets/app_card.dart';
import 'package:frontend/core/widgets/app_empty_state.dart';
import 'package:frontend/core/widgets/app_error_retry.dart';
import 'package:frontend/core/widgets/app_loading_view.dart';
import 'package:frontend/core/widgets/app_snackbar.dart';
import 'package:frontend/core/widgets/app_text_field.dart';
import 'package:frontend/features/auth/services/auth_service.dart';
import 'package:frontend/features/inventory/models/inventory_item.dart';
import 'package:frontend/features/inventory/services/inventory_service.dart';
import 'package:frontend/features/inventory/widgets/add_item_sheet.dart';
import 'package:frontend/features/inventory/widgets/consume_sheet.dart';
import 'package:frontend/features/inventory/widgets/item_action_sheet.dart';
import 'package:frontend/features/inventory/widgets/location_picker_sheet.dart';
import 'package:frontend/features/inventory/widgets/refreeze_guard.dart';
import 'package:frontend/features/inventory/widgets/split_sheet.dart';
import 'package:frontend/features/recipes/services/recipe_service.dart';
import 'package:frontend/features/settings/models/storage_location.dart';
import 'package:frontend/features/settings/services/product_catalog_service.dart';
import 'package:frontend/features/settings/services/storage_location_service.dart';

/// Inventaris-tab (API.md §6 stock-service, v0.1.29): de voorraad van
/// het actieve huishouden, **per opslaglocatie gegroepeerd** met
/// de **Inname** (staging) bovenaan, plus de voedselveiligheidsregels:
///
/// - **Filters**: chips Alle / Inname / Verlopend (≤7 dagen,
///   server-side `expiringWithin`) + een **locatie-dropdown**
///   (server-side `locationId`), gesorteerd op fysieke ruimte en daarin
///   op naam — "Vriezer · gang" komt vóór "IJskast · zolder". Naam-zoek
///   is eveneens server-side.
/// - **Badges** per item: ontdooide, geopend sinds X, verval-relatie,
///   "X uur in de Inname".
/// - **FAB** = [AddItemSheet] (product / eigen item / restje).
/// - **Tik op een item** = [ItemActionSheet] (gebruiken, verplaatsen,
///   splitsen, status, verwijderen — met de refreeze-guard).
///
/// De tenant-context (`householdId`) komt uitsluitend uit de
/// gateway-headers (AGENTS.md) — de body's bevatten die nooit.
///
/// **Deep-link** (v0.1.29): [filter] + [filterVersion] — de Home-kaart
/// ("spoedig verlopend" / "in de Inname") zet de chip en schakelt naar
/// deze tab; [filterVersion] verhoogt bij elke deep-link zodat ook een
/// herhaalde deep-link herkend wordt (anders zou dezelfde [filter]-waarde
/// geen verandering zijn).
class InventoryPage extends StatefulWidget {
  const InventoryPage({
    super.key,
    required this.auth,
    this.filter,
    this.filterVersion = 0,
  });

  final AuthService auth;

  /// `null` = Alle, `'inname'` = alleen Inname, `'verlopend'` =
  /// spoedig verlopend, `'loc:<locatieId>'` = alleen die opslaglocatie.
  final String? filter;

  /// Verhoogt bij elke deep-link (zie klas-documentatie).
  final int filterVersion;

  @override
  State<InventoryPage> createState() => _InventoryPageState();
}

class _InventoryPageState extends State<InventoryPage> {
  late final InventoryService _inventory =
      InventoryService(widget.auth.api);
  late final StorageLocationService _locationsSvc =
      StorageLocationService(widget.auth.api);
  late final ProductCatalogService _catalog =
      ProductCatalogService(widget.auth.api);
  late final RecipeService _recipes = RecipeService(widget.auth.api);

  /// Actieve chip: `null` = Alle, `'inname'`, `'verlopend'`,
  /// of `'loc:<locatieId>'` voor een opslaglocatie.
  String? _filter;

  /// Prefix voor locatie-chips (zie `_load`).
  static const String _locPrefix = 'loc:';

  static String _locFilterValue(String locationId) =>
      '$_locPrefix$locationId';

  /// Server-side naam-zoek (350 ms gedebounced, zelfde patroon als
  /// de producten-/recepten-pagina's).
  final TextEditingController _search = TextEditingController();
  Timer? _searchTimer;
  static const Duration _searchDebounce = Duration(milliseconds: 350);

  List<InventoryItem> _items = const [];
  List<StorageLocation> _locations = const [];

  /// Product-id → naam (best-effort — een mislukte lookup toont de
  /// eigen naam of "Product").
  Map<String, String> _names = const {};

  bool _loading = true;
  Object? _loadError;

  @override
  void initState() {
    super.initState();
    _filter = widget.filter;
    InventoryService.changed.addListener(_reload);
    _load();
  }

  @override
  void didUpdateWidget(covariant InventoryPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.filterVersion != widget.filterVersion) {
      setState(() => _filter = widget.filter);
      _load();
    }
  }

  @override
  void dispose() {
    InventoryService.changed.removeListener(_reload);
    _searchTimer?.cancel();
    _search.dispose();
    super.dispose();
  }

  /// App-breed signaal "voorraad veranderd" (v0.1.29) — herladen zolang
  /// de pagina zichtbaar is en niet al bezig is.
  void _reload() {
    if (!mounted || _loading) return;
    _load();
  }

  bool get _filtering =>
      _filter != null || _search.text.trim().isNotEmpty;

  void _searchChanged(String _) {
    _searchTimer?.cancel();
    _searchTimer = Timer(_searchDebounce, _load);
  }

  void _setFilter(String? value) {
    if (_filter == value) return;
    setState(() => _filter = value);
    _load();
  }

  /// Altijd herhaalbaar (zelfde patroon als producten-/recepten-pagina's):
  /// géén `if (_loading) return`-guard — [initState] start met
  /// `_loading = true`, en een dergelijke guard zou de eerste laad
  /// permanent blokkeren. Dubbele calls overlappen hooguit kort.
  Future<void> _load() async {
    setState(() {
      _loading = true;
      _loadError = null;
    });
    final search = _search.text.trim();
    try {
      // Chip-waarde → server-parameter (API.md §6):
      // 'inname' → staged=true, 'verlopend' → expiringWithin=7,
      // 'loc:<id>' → locationId=<id>, null → géén filter.
      String? locationId;
      bool? staged;
      int? expiringWithin;
      final filter = _filter;
      if (filter == 'inname') {
        staged = true;
      } else if (filter == 'verlopend') {
        expiringWithin = 7;
      } else if (filter != null && filter.startsWith(_locPrefix)) {
        locationId = filter.substring(_locPrefix.length);
      }
      final results = await Future.wait([
        _inventory.list(
          locationId: locationId,
          staged: staged,
          expiringWithin: expiringWithin,
          search: search.isEmpty ? null : search,
        ),
        _locationsSvc.locations(),
      ]);
      if (!mounted) return;
      final items = results[0] as List<InventoryItem>;
      final locations = results[1] as List<StorageLocation>;
      // Product-namen (best-effort; een mislukking mag de lijst niet breken).
      Map<String, String> names = const {};
      final ids = items
          .where((i) => i.productId != null)
          .map((i) => i.productId!)
          .toSet();
      if (ids.isNotEmpty) {
        try {
          names = await _catalog.namesFor(ids);
        } catch (_) {
          // best-effort — items zonder naam-resolutie tonen "Product".
        }
      }
      if (!mounted) return;
      setState(() {
        _items = items;
        _locations = locations;
        _names = names;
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

  String _displayName(InventoryItem item) {
    final pid = item.productId;
    if (pid != null) {
      final name = _names[pid];
      if (name != null && name.isNotEmpty) return name;
    }
    return item.customName ?? 'Product';
  }

  StorageLocation? _location(InventoryItem item) =>
      _locationById(item.locationId);

  /// Locatie opzoeken op id (`null` = Inname → `null`).
  StorageLocation? _locationById(String? id) {
    if (id == null) return null;
    for (final loc in _locations) {
      if (loc.id == id) return loc;
    }
    return null;
  }

  /// Locaties gesorteerd op **fysieke ruimte** (keuken < zolder) en
  /// daarin op naam — de volgorde van de locatie-dropdown.
  List<StorageLocation> get _sortedLocations {
    final list = List<StorageLocation>.of(_locations);
    list.sort((a, b) {
      final room = a.physicalLocation.toLowerCase()
          .compareTo(b.physicalLocation.toLowerCase());
      if (room != 0) return room;
      return a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });
    return list;
  }

  /// De locatie-id die via de dropdown geselecteerd is
  /// (`_filter = 'loc:<id>'`); `null` = alle locaties.
  String? get _selectedLocationId {
    final filter = _filter;
    if (filter != null && filter.startsWith(_locPrefix)) {
      return filter.substring(_locPrefix.length);
    }
    return null;
  }

  Future<void> _openActions(InventoryItem item) async {
    await ItemActionSheet.show(
      context,
      item: item,
      inventory: _inventory,
      locations: _locations,
      onChanged: () {},
    );
  }

  // ── Quick-actions (v0.1.30) ───────────────────────────────────────────
  //
  // Rechtstreeks vanaf de item-kaart, zonder de volledige actiesheet te
  // openen: **Verbruiken** (modal: alles / "wat is er over?"),
  // **Verplaatsen** (directe locatie-picker) en **Splitsen** (compacte
  // splits-form). Dezelfde contract-calls als de tabs in [ItemActionSheet]
  // (die blijft op tikken op de kaart: status, verwijderen, …).

  /// Verbruiken — de modal met "alles" of het invulveld voor de
  /// overgebleven hoeveelheid.
  Future<void> _quickConsume(InventoryItem item) async {
    await ConsumeSheet.show(context, item: item, inventory: _inventory);
  }

  /// Verplaatsen — directe locatie-picker; verplaatsen is deels verplaatsen
  /// → de geopend-regel hoort bij splitsen, de locatie-wissel zelf is
  /// simpelweg `PATCH locationId` (met de refreeze-guard).
  Future<void> _quickMove(InventoryItem item) async {
    final picked = await LocationPickerSheet.show(
      context,
      locations: _locations,
      currentLocationId: item.locationId,
    );
    if (picked == null || !mounted) return; // geannuleerd (swipe weg)
    final newId = picked.isEmpty ? null : picked;
    if (newId == item.locationId) return; // geen verandering
    final label = newId == null
        ? 'Inname'
        : (_locationById(newId)?.name ?? 'Onbekende locatie');
    await _guarded(
      (confirm) => _inventory.patch(
        item.id,
        locationId: newId,
        confirmRefreeze: confirm ? true : null,
      ),
      success: 'Verplaatst naar $label.',
    );
  }

  /// Splitsen — de compacte splits-form (beide hoeveelheden + doel).
  Future<void> _quickSplit(InventoryItem item) async {
    await SplitSheet.show(
      context,
      item: item,
      inventory: _inventory,
      locations: _locations,
    );
  }

  /// Mutatie met de refreeze-guard (409 → dialoog → retry met
  /// [confirmRefreeze]) + succes-/fout-snackbars. `false` = de
  /// herinvriezing is geannuleerd (géén melding — de user keert rustig
  /// terug); andere fouten worden afgevangen en gemeld.
  Future<bool> _guarded(
    Future Function(bool confirmRefreeze) call, {
    required String success,
  }) async {
    try {
      final done = await attemptWithRefreeze(context, call);
      if (done && mounted) AppSnackbar.showSuccess(context, success);
      return done;
    } on ApiException catch (e) {
      if (mounted) AppSnackbar.showError(context, e.message);
      return false;
    } catch (_) {
      if (mounted) {
        AppSnackbar.showError(
            context, 'Actie mislukte. Probeer het opnieuw.');
      }
      return false;
    }
  }

  Future<void> _openAdd() async {
    await AddItemSheet.show(
      context,
      inventory: _inventory,
      catalog: _catalog,
      recipes: _recipes,
      locations: _locations,
      onSaved: () {},
    );
  }

  // ── UI ────────────────────────────────────────────────────────────────

  IconData _leadingIcon(InventoryItem item) => item.isStaged
      ? Icons.storefront_outlined
      : (_location(item)?.type.icon ?? Icons.inventory_2_outlined);

  /// Verval-tekst + kleur voor de item-rij.
  (String, Color) _expiryInfo(InventoryItem item, ThemeData theme) {
    final days = daysUntilExpiry(item, DateTime.now());
    if (days == null) {
      return ('geen verval', theme.colorScheme.outline);
    }
    final label = expiryLabel(item, DateTime.now());
    if (days < 0) return (label, theme.colorScheme.error);
    if (days <= 1) return (label, theme.colorScheme.tertiary);
    return (label, theme.colorScheme.outline);
  }

  Widget _itemCard(InventoryItem item) {
    final theme = Theme.of(context);
    final (expiryText, expiryColor) = _expiryInfo(item, theme);
    final location = _location(item);
    final locationLabel = item.isStaged
        ? 'Inname'
        : (location?.name ?? 'Onbekende locatie');
    return AppCard(
      margin: const EdgeInsets.only(bottom: 8),
      onTap: () => _openActions(item),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(
            contentPadding: const EdgeInsets.symmetric(horizontal: 12),
            leading: Icon(_leadingIcon(item)),
            title: Text(_displayName(item)),
            subtitle: Text(
              '${item.quantityLabel} · $locationLabel · $expiryText',
              style: theme.textTheme.bodySmall?.copyWith(color: expiryColor),
            ),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (item.thawed)
                  Icon(Icons.ac_unit,
                      size: 18, color: theme.colorScheme.tertiary),
                if (item.openedAt != null)
                  Padding(
                    padding: const EdgeInsets.only(left: 4),
                    child: Icon(Icons.open_with,
                        size: 18, color: theme.colorScheme.primary),
                  ),
              ],
            ),
          ),
          // Quick-actions (v0.1.30): de meest gebruikte acties direct vanaf
          // de kaart. De knoppen vangen de taps af (deepest-inkwell-wins),
          // dus de kaart-tap (= volledige actiesheet) blijft op de rest.
          const Divider(height: 1),
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 0, 8, 0),
            child: Row(
              children: [
                _quickAction(
                  'Verbruiken',
                  Icons.check_circle_outline,
                  () => _quickConsume(item),
                ),
                _quickAction(
                  'Verplaatsen',
                  Icons.swap_vert,
                  () => _quickMove(item),
                ),
                _quickAction(
                  'Splitsen',
                  Icons.call_split,
                  () => _quickSplit(item),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// Eén quick-actieknop (icoon + label), even verdeeld over de rij.
  Widget _quickAction(String label, IconData icon, VoidCallback onTap) {
    final theme = Theme.of(context);
    return Expanded(
      child: TextButton(
        onPressed: onTap,
        style: TextButton.styleFrom(
          minimumSize: Size.zero,
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 16),
            const SizedBox(width: 4),
            Text(label, style: theme.textTheme.labelSmall),
          ],
        ),
      ),
    );
  }

  /// Eén sectie (Inname of een locatie): kop + items.
  Widget _section(
    ThemeData theme,
    String title,
    String? subtitle,
    List<InventoryItem> section,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 16, 4, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: theme.textTheme.titleSmall
                    ?.copyWith(fontWeight: FontWeight.w600),
              ),
              if (subtitle != null) ...[
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  style: theme.textTheme.bodySmall
                      ?.copyWith(color: theme.colorScheme.outline),
                ),
              ],
            ],
          ),
        ),
        for (final item in section) _itemCard(item),
      ],
    );
  }

  Widget _list(ThemeData theme) {
    final now = DateTime.now();
    final staged = _items.where((i) => i.isStaged).toList()
      ..sort((a, b) => b.placedAt.compareTo(a.placedAt));
    final located = _items.where((i) => !i.isStaged).toList();

    final sections = <Widget>[];

    if (staged.isNotEmpty) {
      final hours = hoursInStaging(staged.first, now);
      sections.add(_section(
        theme,
        'Inname — nog niet weggelaten',
        staged.length == 1
            ? '1 item${hours >= 1 ? ' · $hours uur geleden' : ''}'
            : '${staged.length} items',
        staged,
      ));
    }

    for (final location in _locations) {
      final items = located.where((i) => i.locationId == location.id).toList()
        ..sort((a, b) {
          final ea = a.expiresAt;
          final eb = b.expiresAt;
          if (ea == null && eb == null) return 0;
          if (ea == null) return 1;
          if (eb == null) return -1;
          return ea.compareTo(eb);
        });
      if (items.isEmpty) continue;
      sections.add(_section(
        theme,
        location.name,
        '${location.type.label} · ${location.physicalLocation}',
        items,
      ));
    }

    // Items op een locatie die we niet (meer) kennen (bv. verwijderd):
    // onder "Andere locaties" zodat er niets onzichtbaar verdwijnt.
    final known = _locations.map((l) => l.id).toSet();
    final orphan = located.where((i) => !known.contains(i.locationId)).toList();
    if (orphan.isNotEmpty) {
      sections.add(_section(theme, 'Andere locaties', null, orphan));
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: sections,
    );
  }

  Widget _chip(String label, String? value, bool active) {
    return ChoiceChip(
      label: Text(label),
      selected: active,
      onSelected: (_) => _setFilter(value),
    );
  }

  /// Locatie-dropdown (server-side `?locationId=`): "Alle locaties"
  /// plus één item per opslaglocatie, gesorteerd op fysieke ruimte
  /// (en daarin op naam). Een chip-wissel (Inname/Verlopend/Alle)
  /// zet de dropdown weer op "Alle locaties".
  ///
  /// De [key] bevat de selectie én het aantal locaties: zo wordt de
  /// form-field-state herbouwd wanneer de filter of de locatie-lijst
  /// verandert (de [initialValue] van een FormField is anders "vast").
  Widget _locationDropdown() {
    final selectedId = _selectedLocationId;
    final locations = _sortedLocations;
    return DropdownButtonFormField<String?>(
      key: ValueKey('$selectedId|${locations.length}'),
      initialValue:
          (selectedId != null && locations.any((l) => l.id == selectedId))
              ? selectedId
              : null,
      decoration: const InputDecoration(labelText: 'Opslaglocatie'),
      isExpanded: true,
      items: [
        const DropdownMenuItem<String?>(
            value: null, child: Text('Alle locaties')),
        for (final loc in locations)
          DropdownMenuItem<String?>(
            value: loc.id,
            child: Text(
              '${loc.name} · ${loc.physicalLocation}',
              overflow: TextOverflow.ellipsis,
            ),
          ),
      ],
      onChanged: (value) =>
          _setFilter(value == null ? null : _locFilterValue(value)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Stack(
      children: [
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // ── Filters: chips (status) + locatie-dropdown + zoekveld ──
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
              child: Row(
                children: [
                  _chip('Alle', null, _filter == null),
                  const SizedBox(width: 8),
                  _chip('Inname', 'inname', _filter == 'inname'),
                  const SizedBox(width: 8),
                  _chip('Verlopend', 'verlopend', _filter == 'verlopend'),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: _locationDropdown(),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: AppTextField(
                controller: _search,
                label: 'Zoeken',
                icon: Icons.search,
                hint: 'Naam of hoeveelheid (bv. melk, 250 g)',
                onChanged: _searchChanged,
              ),
            ),
            // ── Lijst ──────────────────────────────────────────────────
            Expanded(
              child: _loading
                  ? const AppLoadingView()
                  : _loadError != null
                      ? AppErrorRetry(
                          message: _loadError is ApiException
                              ? (_loadError! as ApiException).message
                              : 'De voorraad kon niet geladen worden.',
                          onRetry: _load,
                        )
                      : _items.isEmpty
                          ? (_filtering
                              ? const AppEmptyState(
                                  icon: Icons.search_off,
                                  title: 'Geen resultaten.',
                                  subtitle:
                                      'Pas de zoekterm of het filter aan.',
                                )
                              : const AppEmptyState(
                                  icon: Icons.inventory_2_outlined,
                                  title: 'Nog geen voorraad.',
                                  subtitle:
                                      'Voeg je eerste item toe met de '
                                          '"Voorraad toevoegen"-knop.',
                                ))
                          : ListView(
                              padding: const EdgeInsets.fromLTRB(
                                  16, 0, 16, 96),
                              children: [_list(theme)],
                            ),
            ),
          ],
        ),
        // ── FAB (de balken zijn van het HomeScaffold-frame) ────────────
        Positioned(
          right: 16,
          bottom: 16,
          child: FloatingActionButton(
            onPressed: _openAdd,
            tooltip: 'Voorraad toevoegen',
            child: const Icon(Icons.add_shopping_cart),
          ),
        ),
      ],
    );
  }
}
