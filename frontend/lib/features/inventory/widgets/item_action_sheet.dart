import 'package:flutter/material.dart';

import 'package:frontend/core/data/api_exception.dart';
import 'package:frontend/core/validators/validators.dart';
import 'package:frontend/core/widgets/app_confirm_dialog.dart';
import 'package:frontend/core/widgets/app_date_field.dart';
import 'package:frontend/core/widgets/app_section_header.dart';
import 'package:frontend/core/widgets/app_snackbar.dart';
import 'package:frontend/core/widgets/app_text_field.dart';
import 'package:frontend/features/inventory/models/inventory_item.dart';
import 'package:frontend/features/inventory/services/inventory_service.dart';
import 'package:frontend/features/inventory/widgets/location_picker_sheet.dart';
import 'package:frontend/features/inventory/widgets/refreeze_guard.dart';
import 'package:frontend/features/settings/models/storage_location.dart';

/// Actie-sheet voor één voorraaditem (API.md §6, v0.1.29), in **vier tabs**
/// (zelfde [SegmentedButton]-pattern als [AddItemSheet] — v0.1.29.1):
///
/// - **Verbruiken** — volledig (bevestiging) of deels ("wat je gebruikt
///   hebt" invullen — de server trekt af, v0.1.32), daarna "status na
///   gebruik": geopend markeren en de vervaldatum aanpassen. Raakt
///   `thawed`/locatie niet aan.
/// - **Verplaatsen** — [LocationPickerSheet] (Inname of een locatie) + de
///   `thawed`-override. Refreeze-guard: ontdooide → DIEPVRIEZER vraagt
///   bevestiging (`409 REFREEZE_CONFIRMATION_REQUIRED` → dialoog → retry
///   met `confirmRefreeze: true`).
/// - **Splitsen** — een deel als nieuw item (v0.1.29); zelfde guard.
/// - **Verwijderen** — bevestigingsdialoog, uit de voorraad.
///
/// Na verbruiken (volledig)/verplaatsen/splitsen/verwijderen sluit de
/// sheet (de pagina ververs via [onChanged]); status-wijzigingen
/// (geopend, thawed, verval) houden de sheet open en tonen het
/// bijgewerkte item.
class ItemActionSheet extends StatefulWidget {
  const ItemActionSheet({
    super.key,
    required this.item,
    required this.inventory,
    required this.locations,
    required this.onChanged,
  });

  final InventoryItem item;
  final InventoryService inventory;

  /// Opslaglocaties van het huishouden (labels + picker).
  final List<StorageLocation> locations;

  /// Geroepen na elke succesvolle wijziging (de pagina ververs).
  final VoidCallback onChanged;

  static Future<void> show(
    BuildContext context, {
    required InventoryItem item,
    required InventoryService inventory,
    required List<StorageLocation> locations,
    required VoidCallback onChanged,
  }) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => ItemActionSheet(
        item: item,
        inventory: inventory,
        locations: locations,
        onChanged: onChanged,
      ),
    );
  }

  @override
  State<ItemActionSheet> createState() => _ItemActionSheetState();
}

class _ItemActionSheetState extends State<ItemActionSheet> {
  final _formKey = GlobalKey<FormState>();

  // ── Tab ───────────────────────────────────────────────────────────────
  int _tab = 0; // 0=Verbruiken 1=Verplaatsen 2=Splitsen 3=Verwijderen

  /// Het actuele item — ververst na elke status-patch, zodat de
  /// badges/switch direct de server-waarde tonen.
  late InventoryItem _item = widget.item;

  bool _busy = false;

  final TextEditingController _partialUsed = TextEditingController();
  final TextEditingController _splitQty = TextEditingController();
  final TextEditingController _expiry = TextEditingController();

  /// Splits-doel: `null` = Inname (staging) — het default.
  String? _splitTarget;

  @override
  void initState() {
    super.initState();
    final e = widget.item.expiresAt;
    if (e != null) {
      _expiry.text = InventoryItem.formatDisplay(e);
    }
  }

  @override
  void dispose() {
    _partialUsed.dispose();
    _splitQty.dispose();
    _expiry.dispose();
    super.dispose();
  }

  /// Toonbare invoer-hint: helft van de voorraad + eenheid, bv.
  /// "Bijv. 500 g" (of "Bijv. 0,5" zonder eenheid).
  String get _usedHint {
    final unit = _item.unit;
    final suffix = (unit == null || unit.isEmpty) ? '' : ' $unit';
    return 'Bijv. ${formatQuantity(_item.quantity / 2)}$suffix';
  }

  /// Toonbare invoer-hint: kwart van de voorraad + eenheid, bv.
  /// "Bijv. 250 g" (of "Bijv. 0,25" zonder eenheid).
  String get _splitHint {
    final unit = _item.unit;
    final suffix = (unit == null || unit.isEmpty) ? '' : ' $unit';
    return 'Bijv. ${formatQuantity(_item.quantity / 4)}$suffix';
  }

  String _locationLabel(String? locationId) {
    if (locationId == null) return 'Inname';
    for (final loc in widget.locations) {
      if (loc.id == locationId) return loc.name;
    }
    return 'Onbekend';
  }

  String _ago(DateTime from) {
    final diff = DateTime.now().difference(from);
    if (diff.inMinutes < 1) return 'korter dan een minuut';
    if (diff.inHours < 1) return '${diff.inMinutes} minuten';
    if (diff.inHours < 24) {
      final h = diff.inHours;
      return h == 1 ? '1 uur' : '$h uur';
    }
    final d = diff.inDays;
    return d == 1 ? '1 dag' : '$d dagen';
  }

  // ── Acties ────────────────────────────────────────────────────────────

  /// Wijziging met de **refreeze-guard** (v0.1.29): eerste poging; bij
  /// `REFREEZE_CONFIRMATION_REQUIRED` → bevestigingsdialoog → retry met
  /// `confirmRefreeze: true` (de dialoog komt uit [attemptWithRefreeze],
  /// dezelfde helper als de quick-actions). [call] krijgt
  /// `false`/`true` mee.
  Future<void> _mutateWithRefreeze(
    Future Function(bool confirmRefreeze) call, {
    required String successMessage,
  }) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final done = await attemptWithRefreeze(context, call);
      if (!done) return; // herinvriezing geannuleerd — sheet blijft open
      if (!mounted) return;
      AppSnackbar.showSuccess(context, successMessage);
      widget.onChanged();
      Navigator.of(context).pop();
    } on ApiException catch (e) {
      if (mounted) AppSnackbar.showError(context, e.message);
    } catch (_) {
      if (mounted) {
        AppSnackbar.showError(context,
            'Actie mislukte. Probeer het opnieuw.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _consumeAll() async {
    final ok = await AppConfirmDialog.show(
      context,
      title: 'Alles gebruiken?',
      message:
          '"${_item.displayName}" wordt volledig verbruikt en '
          'verdwijnt uit de voorraad.',
      confirmLabel: 'Gebruiken',
    );
    if (!ok) return;
    await _mutateWithRefreeze(
      (_) => widget.inventory.consume(_item.id),
      successMessage: 'Volledig gebruikt.',
    );
  }

  Future<void> _consumePartial() async {
    // Structuurde hoeveelheid (v0.1.32): "wat je gebruikt hebt" als
    // getal — de server trekt af (rest = quantity − usedQuantity).
    if (!_formKey.currentState!.validate()) return;
    final used = parseQuantity(_partialUsed.text)!;
    final unit = _item.unit;
    final rest = _item.quantity - used;
    final restLabel = (unit == null || unit.isEmpty)
        ? formatQuantity(rest)
        : '${formatQuantity(rest)} $unit';
    await _mutateWithRefreeze(
      (_) => widget.inventory.consume(
        _item.id,
        usedQuantity: used,
        usedUnit: unit,
      ),
      successMessage: 'Deels gebruikt — over: $restLabel.',
    );
  }

  Future<void> _move() async {
    final picked = await LocationPickerSheet.show(
      context,
      locations: widget.locations,
      currentLocationId: _item.locationId,
    );
    if (picked == null) return; // geannuleerd (swipe weg)
    final newId = picked.isEmpty ? null : picked;
    if (newId == _item.locationId) return;
    await _mutateWithRefreeze(
      (confirm) => widget.inventory.patch(
        _item.id,
        locationId: newId,
        confirmRefreeze: confirm ? true : null,
      ),
      successMessage:
          'Verplaatst naar ${_locationLabel(newId)}.',
    );
  }

  Future<void> _split() async {
    // Structuurde hoeveelheid (v0.1.32): alleen het **nieuwe stuk** als
    // getal — de server trekt af (het origineel houdt de rest).
    if (!_formKey.currentState!.validate()) return;
    final qty = parseQuantity(_splitQty.text)!;
    final unit = _item.unit;
    final newLabel = (unit == null || unit.isEmpty)
        ? formatQuantity(qty)
        : '${formatQuantity(qty)} $unit';
    final target = _splitTarget;
    await _mutateWithRefreeze(
      (confirm) => widget.inventory.split(
        _item.id,
        splitQuantity: qty,
        splitUnit: unit,
        locationId: target,
        confirmRefreeze: confirm ? true : null,
      ),
      successMessage:
          'Gesplitst — nieuw item van $newLabel in ${_locationLabel(target)}.',
    );
  }

  /// Status-patch die de sheet **openhoudt** (geopend, thawed, verval).
  Future<void> _patchAndKeep(
    Future<InventoryItem> Function() call, {
    required String successMessage,
  }) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final updated = await call();
      if (!mounted) return;
      setState(() => _item = updated);
      AppSnackbar.showSuccess(context, successMessage);
      widget.onChanged();
    } on ApiException catch (e) {
      if (mounted) AppSnackbar.showError(context, e.message);
    } catch (_) {
      if (mounted) {
        AppSnackbar.showError(context,
            'Wijzigen mislukte. Probeer het opnieuw.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _markOpened() => _patchAndKeep(
        () => widget.inventory
            .patch(_item.id, openedAt: DateTime.now()),
        successMessage: 'Gemarkeerd als geopend (vandaag).',
      );

  Future<void> _toggleThawed(bool value) => _patchAndKeep(
        () => widget.inventory.patch(_item.id, thawed: value),
        successMessage:
            value ? 'Ontdooide-status aangezet.' : 'Ontdooide-status uitgezet.',
      );

  Future<void> _saveExpiry() async {
    if (!_formKey.currentState!.validate()) return;
    final parts = _expiry.text.trim().split('/');
    await _patchAndKeep(
      () => widget.inventory.patch(
        _item.id,
        expiresAt: DateTime(
          int.parse(parts[2]),
          int.parse(parts[1]),
          int.parse(parts[0]),
        ),
      ),
      successMessage: 'Vervaldatum bijgewerkt.',
    );
  }

  Future<void> _delete() async {
    final ok = await AppConfirmDialog.show(
      context,
      title: 'Verwijderen?',
      message:
          '"${_item.displayName}" wordt uit de voorraad verwijderd.',
      confirmLabel: 'Verwijderen',
      danger: true,
    );
    if (!ok) return;
    await _mutateWithRefreeze(
      (_) => widget.inventory.delete(_item.id),
      successMessage: 'Verwijderd.',
    );
  }

  // ── UI ────────────────────────────────────────────────────────────────

  /// Kleur van de verval-tekst: rood = verlopen, amber = ≤1 dag, anders
  /// neutraal.
  Color _expiryColor(ThemeData theme) {
    final days = daysUntilExpiry(_item, DateTime.now());
    if (days == null) return theme.colorScheme.outline;
    if (days < 0) return theme.colorScheme.error;
    if (days <= 1) return theme.colorScheme.tertiary;
    return theme.colorScheme.outline;
  }

  Widget _badge(
    ThemeData theme,
    IconData icon,
    String text,
    Color color,
    Color background,
  ) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: color),
          const SizedBox(width: 4),
          Text(
            text,
            style: theme.textTheme.labelSmall?.copyWith(
              color: color,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }

  // ── Tabs ──────────────────────────────────────────────────────────────

  /// Tab 0 — **Verbruiken**: volledig of deels consumeren, daarna de
  /// "status na gebruik" (geopend markeren, vervaldatum aanpassen).
  Widget _tabVerbruiken(ThemeData theme) {
    final now = DateTime.now();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        FilledButton.icon(
          onPressed: _busy ? null : _consumeAll,
          icon: const Icon(Icons.check, size: 18),
          label: const Text('Alles gebruiken'),
        ),
        const SizedBox(height: 8),
        AppTextField(
          controller: _partialUsed,
          label: 'Wat je gebruikt hebt (van ${_item.quantityLabel})',
          icon: Icons.scale_outlined,
          hint: _usedHint,
          helper:
              'Je vult in wat je **gebruikt hebt** — de server trekt '
              'dat af van de voorraad.',
          keyboardType:
              const TextInputType.numberWithOptions(decimal: true),
          validator: Validators.positiveNumber(
            emptyMessage:
                'Vul in wat je hebt gebruikt (aantal groter dan 0).',
            invalidMessage:
                'Vul in wat je hebt gebruikt (aantal groter dan 0).',
            notPositiveMessage:
                'Vul in wat je hebt gebruikt (aantal groter dan 0).',
            maxExclusive: _item.quantity,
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
        const SizedBox(height: 20),

        // ── Status na gebruik ───────────────────────────────────────────
        AppSectionHeader(
          title: 'Status na gebruik',
          icon: Icons.info_outline,
          subtitle:
              'Aangebroken? Markeer het als geopend en pas het verval aan.',
        ),
        const SizedBox(height: 8),
        if (_item.openedAt == null)
          OutlinedButton.icon(
            onPressed: _busy ? null : _markOpened,
            icon: const Icon(Icons.open_with, size: 18),
            label: const Text('Markeer als geopend (vandaag)'),
          )
        else
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(
              'Geopend sinds '
              '${formatOpenedAgo(_item.openedAt!, now)} — '
              'houdt rekening bij de houdbaarheid.',
              style: theme.textTheme.bodySmall,
            ),
          ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: AppDateField(
                controller: _expiry,
                label: 'Vervaldatum',
                icon: Icons.cake_outlined,
                helper: _item.expiresAt == null
                    ? 'Nog geen vervaldatum.'
                    : null,
                lastDate:
                    DateTime.now().add(const Duration(days: 365 * 2)),
                validator: Validators.dmyDate(allowEmpty: false),
              ),
            ),
            const SizedBox(width: 8),
            OutlinedButton(
              onPressed: _busy ? null : _saveExpiry,
              child: const Text('Opslaan'),
            ),
          ],
        ),
      ],
    );
  }

  /// Tab 1 — **Verplaatsen**: nieuwe locatie kiezen (met de refreeze-
  /// guard) + de `thawed`-override (de ontdooide-status hoort bij de
  /// vriezer, dus hier samen).
  Widget _tabVerplaatsen(ThemeData theme) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        AppSectionHeader(
          title: 'Verplaatsen',
          icon: Icons.move_to_inbox_outlined,
          subtitle:
              'Uit de vriezer = ontdooide; ernaartoe met ontdooide '
              'status vraagt bevestiging.',
        ),
        const SizedBox(height: 8),
        AppTextField(
          label: 'Verplaatsen naar…',
          icon: Icons.swap_vert,
          readOnly: true,
          onTap: _busy ? null : _move,
          helper: 'Nu: ${_locationLabel(_item.locationId)}',
        ),
        const SizedBox(height: 12),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          dense: true,
          value: _item.thawed,
          onChanged: _busy ? null : _toggleThawed,
          title: const Text('Ontdooide'),
          subtitle: const Text(
            'Automatisch zodra het item de diepvriezer verlaat; '
            'uitschakelen = je weet beter (override).',
          ),
        ),
      ],
    );
  }

  /// Tab 2 — **Splitsen**: een deel als nieuw item; het origineel behoudt
  /// zijn locatie, het nieuwe item krijgt een doel (default Inname).
  Widget _tabSplitsen(ThemeData theme) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        AppSectionHeader(
          title: 'Splitsen',
          icon: Icons.call_split,
          subtitle:
              'Een deel afsplitsen als nieuw item — bv. 250 g '
              'wegnemen uit 1 kg.',
        ),
        const SizedBox(height: 8),
        AppTextField(
          controller: _splitQty,
          label: 'Hoeveelheid nieuw item (van ${_item.quantityLabel})',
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
            invalidMessage:
                'Vul in hoeveel het nieuwe item is (aantal groter dan 0).',
            notPositiveMessage:
                'Vul in hoeveel het nieuwe item is (aantal groter dan 0).',
            maxExclusive: _item.quantity,
            maxMessage:
                'Dat is alles of meer — splitsen vraagt een restje achter '
                'te laten (gebruik dan "Verbruiken").',
          ),
        ),
        const SizedBox(height: 8),
        AppTextField(
          label: 'Nieuw item naar…',
          icon: Icons.home_outlined,
          readOnly: true,
          onTap: () async {
            final picked = await LocationPickerSheet.show(
              context,
              locations: widget.locations,
              currentLocationId: _splitTarget,
            );
            if (picked == null) return;
            setState(
                () => _splitTarget =
                    picked.isEmpty ? null : picked);
          },
          helper: _splitTarget == null
              ? 'Inname (default)'
              : _locationLabel(_splitTarget),
        ),
        const SizedBox(height: 8),
        FilledButton.icon(
          onPressed: _busy ? null : _split,
          icon: const Icon(Icons.call_split, size: 18),
          label: const Text('Splitsen'),
        ),
      ],
    );
  }

  /// Tab 3 — **Verwijderen**: het item uit de voorraad halen.
  Widget _tabVerwijderen(ThemeData theme) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        AppSectionHeader(
          title: 'Verwijderen',
          icon: Icons.delete_outline,
          danger: true,
          subtitle:
              'Het item verdwijnt uit de voorraad — het is niet te '
              'terug te halen.',
        ),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          style: OutlinedButton.styleFrom(
            foregroundColor: theme.colorScheme.error,
          ),
          onPressed: _busy ? null : _delete,
          icon: Icon(Icons.delete_outline,
              color: theme.colorScheme.error),
          label: const Text('Uit voorraad verwijderen'),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final now = DateTime.now();

    return Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.9,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SafeArea(
              bottom: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _item.displayName,
                      style: theme.textTheme.titleMedium
                          ?.copyWith(fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${_item.quantityLabel} · '
                      '${_locationLabel(_item.locationId)} · '
                      'sinds ${_ago(_item.placedAt)}',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.outline,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        if (_item.expiresAt != null)
                          _badge(
                            theme,
                            Icons.cake_outlined,
                            expiryLabel(_item, now),
                            _expiryColor(theme),
                            _expiryColor(theme).withValues(alpha: 0.12),
                          ),
                        if (_item.thawed)
                          _badge(
                            theme,
                            Icons.ac_unit_outlined,
                            'Ontdooide',
                            theme.colorScheme.tertiary,
                            theme.colorScheme.tertiaryContainer,
                          ),
                        if (_item.openedAt != null)
                          _badge(
                            theme,
                            Icons.open_with,
                            'Geopend sinds ${formatOpenedAgo(_item.openedAt!, now)}',
                            theme.colorScheme.primary,
                            theme.colorScheme.primaryContainer,
                          ),
                        if (_item.isStaged &&
                            hoursInStaging(_item, now) >= 1)
                          _badge(
                            theme,
                            Icons.storefront_outlined,
                            '${hoursInStaging(_item, now)} uur in de Inname',
                            theme.colorScheme.tertiary,
                            theme.colorScheme.tertiaryContainer,
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
              child: SegmentedButton<int>(
                segments: const [
                  ButtonSegment(value: 0, label: Text('Verbruiken')),
                  ButtonSegment(value: 1, label: Text('Verplaatsen')),
                  ButtonSegment(value: 2, label: Text('Splitsen')),
                  ButtonSegment(value: 3, label: Text('Verwijderen')),
                ],
                selected: {_tab},
                onSelectionChanged: (s) =>
                    setState(() => _tab = s.first),
              ),
            ),
            Flexible(
              fit: FlexFit.loose,
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                child: Form(
                  key: _formKey,
                  autovalidateMode: AutovalidateMode.onUserInteraction,
                  child: switch (_tab) {
                    0 => _tabVerbruiken(theme),
                    1 => _tabVerplaatsen(theme),
                    2 => _tabSplitsen(theme),
                    _ => _tabVerwijderen(theme),
                  },
                ),
              ),
            ),
            SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
                child: TextButton(
                  onPressed: _busy
                      ? null
                      : () => Navigator.of(context).pop(),
                  child: const Text('Sluiten'),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
