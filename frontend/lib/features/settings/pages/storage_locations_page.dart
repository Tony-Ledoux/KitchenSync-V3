import 'package:flutter/material.dart';

import 'package:frontend/core/data/api_exception.dart';
import 'package:frontend/core/widgets/app_snackbar.dart';
import 'package:frontend/core/widgets/error_box.dart';
import 'package:frontend/features/auth/services/auth_service.dart';
import 'package:frontend/features/settings/models/storage_location.dart';
import 'package:frontend/features/settings/services/storage_location_service.dart';
import 'package:frontend/features/settings/widgets/storage_location_dialog.dart';

/// Opslaglocaties van het **actieve huishouden** (API.md §6 stock-service):
/// `GET/POST/PATCH/DELETE /stock/locations`.
///
/// - Lijst met naam + type (ijskast, diepvriezer, kast, ander).
/// - **Toevoegen/bewerken** via [StorageLocationDialog].
/// - **Verwijderen** met bevestigingsdialoog; de server wijst een
///   niet-leeg verwijderen af met `409` (de melding wordt getoond).
///
/// De pagina werkt met het actieve huishouden
/// (`SessionState.currentHousehold`); de tenant-context komt uit de
/// gateway-headers, de `householdId` zit nooit in de body (AGENTS.md).
class StorageLocationsPage extends StatefulWidget {
  const StorageLocationsPage({super.key, required this.auth});

  final AuthService auth;

  @override
  State<StorageLocationsPage> createState() => _StorageLocationsPageState();
}

class _StorageLocationsPageState extends State<StorageLocationsPage> {
  late final StorageLocationService _locations =
      StorageLocationService(widget.auth.api);

  List<StorageLocation> _items = const [];
  bool _loading = true;
  Object? _loadError;

  String get _householdName =>
      widget.auth.session.currentHousehold?.name ?? 'dit huishouden';

  @override
  void initState() {
    super.initState();
    _load();
  }

  /// `GET /stock/locations`; `true` = gelukt.
  Future<bool> _load() async {
    setState(() {
      _loading = true;
      _loadError = null;
    });
    try {
      final list = await _locations.locations();
      if (!mounted) return false;
      setState(() {
        _items = list;
        _loading = false;
      });
      return true;
    } catch (e) {
      if (!mounted) return false;
      setState(() {
        _loadError = e;
        _loading = false;
      });
      return false;
    }
  }

  String _message(Object e) {
    if (e is ApiException) return e.message;
    if (e is NetworkException) return e.message;
    return 'De opslaglocaties konden niet geladen worden.';
  }

  // ── Acties ───────────────────────────────────────────────────────────

  Future<void> _openCreate() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StorageLocationDialog(
        service: _locations,
      ),
    );
    if (ok != true || !mounted) return;
    if (await _load() && mounted) {
      AppSnackbar.showSuccess(context, 'Opslaglocatie toegevoegd.');
    }
  }

  Future<void> _openEdit(StorageLocation location) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StorageLocationDialog(
        service: _locations,
        location: location,
      ),
    );
    if (ok != true || !mounted) return;
    if (await _load() && mounted) {
      AppSnackbar.showSuccess(context, 'Opslaglocatie bijgewerkt.');
    }
  }

  void _confirmDelete(StorageLocation location) {
    showDialog<void>(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        title: const Text('Opslaglocatie verwijderen?'),
        content: Text(
          '"${location.name}" in "${location.physicalLocation}" wordt uit '
          '"$_householdName" verwijderd. Dit kan niet ongedaan worden gemaakt.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogCtx).pop(),
            child: const Text('Annuleren'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(dialogCtx).colorScheme.error,
            ),
            onPressed: () {
              Navigator.of(dialogCtx).pop();
              _delete(location);
            },
            child: const Text('Verwijderen'),
          ),
        ],
      ),
    );
  }

  /// `DELETE /stock/locations/{id}`; `409` = locatie is nog niet leeg
  /// (de servermelding toont waarom).
  Future<void> _delete(StorageLocation location) async {
    try {
      await _locations.remove(location.id);
      if (!mounted) return;
      if (await _load() && mounted) {
        AppSnackbar.showSuccess(context, '"${location.name}" verwijderd.');
      }
    } on ApiException catch (e) {
      if (!mounted) return;
      AppSnackbar.showError(context, e.message);
    } catch (_) {
      if (!mounted) return;
      AppSnackbar.showError(
          context, 'Verwijderen mislukte. Probeer het opnieuw.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Opslaglocaties')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _loadError != null
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        ErrorBox(message: _message(_loadError!)),
                        const SizedBox(height: 12),
                        FilledButton.tonal(
                          onPressed: _load,
                          child: const Text('Opnieuw proberen'),
                        ),
                      ],
                    ),
                  ),
                )
              : _items.isEmpty
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.inventory_2_outlined,
                                size: 48, color: theme.colorScheme.outline),
                            const SizedBox(height: 12),
                            Text(
                              'Nog geen opslaglocaties.',
                              style: theme.textTheme.titleSmall,
                            ),
                            const SizedBox(height: 4),
                            Text(
                              'Een huishouden kan meerdere locaties hebben: '
                              'ijskast, vriezer, kasten, …',
                              textAlign: TextAlign.center,
                              style: theme.textTheme.bodySmall
                                  ?.copyWith(color: theme.colorScheme.outline),
                            ),
                          ],
                        ),
                      ),
                    )
                  : ListView.separated(
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
                      itemCount: _items.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 12),
                      itemBuilder: (context, index) =>
                          _locationCard(context, _items[index]),
                    ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _openCreate,
        icon: const Icon(Icons.add_location_alt_outlined),
        label: const Text('Locatie toevoegen'),
      ),
    );
  }

  Widget _locationCard(BuildContext context, StorageLocation location) {
    final theme = Theme.of(context);
    return Card(
      elevation: 0,
      color: theme.colorScheme.surfaceContainerLow,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(
          children: [
            CircleAvatar(
              radius: 16,
              backgroundColor: theme.colorScheme.primaryContainer,
              child: Icon(
                location.type.icon,
                size: 20,
                color: theme.colorScheme.onPrimaryContainer,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(location.name,
                      style: theme.textTheme.titleSmall
                          ?.copyWith(fontWeight: FontWeight.w600)),
                  Text(
                    '${location.physicalLocation} · ${location.type.label}',
                    style: theme.textTheme.bodySmall,
                  ),
                ],
              ),
            ),
            IconButton(
              tooltip: 'Bewerken',
              icon: const Icon(Icons.edit_outlined, size: 20),
              onPressed: () => _openEdit(location),
            ),
            IconButton(
              tooltip: 'Verwijderen',
              icon: const Icon(Icons.delete_outline, size: 20),
              color: theme.colorScheme.error,
              onPressed: () => _confirmDelete(location),
            ),
          ],
        ),
      ),
    );
  }
}
