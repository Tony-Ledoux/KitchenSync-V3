import 'package:flutter/material.dart';

import 'package:frontend/core/data/api_exception.dart';
import 'package:frontend/core/widgets/app_confirm_dialog.dart';
import 'package:frontend/core/widgets/app_shell.dart';
import 'package:frontend/core/widgets/app_empty_state.dart';
import 'package:frontend/core/widgets/app_error_retry.dart';
import 'package:frontend/core/widgets/app_loading_view.dart';
import 'package:frontend/core/widgets/app_snackbar.dart';
import 'package:frontend/features/auth/services/auth_service.dart';
import 'package:frontend/features/auth/widgets/drawer_avatar.dart';
import 'package:frontend/features/settings/models/storage_location.dart';
import 'package:frontend/features/settings/services/storage_location_service.dart';
import 'package:frontend/features/settings/widgets/storage_location_card.dart';
import 'package:frontend/features/settings/widgets/storage_location_dialog.dart';

import 'settings_nav.dart';

/// Opslaglocaties van het **actieve huishouden** (API.md §6 stock-service):
/// `GET/POST/PATCH/DELETE /stock/locations`.
///
/// - Lijst met naam + type (ijskast, diepvriezer, kast, ander) — elke
///   locatie in een [StorageLocationCard].
/// - **Toevoegen/bewerken** via [StorageLocationDialog].
/// - **Verwijderen** met bevestigingsdialoog ([AppConfirmDialog]); de
///   server wijst een niet-leeg verwijderen af met `409` (de melding
///   wordt getoond).
/// - Lading-/fout-/leeg-states via de core-widgets [AppLoadingView],
///   [AppErrorRetry] en [AppEmptyState].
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
    // Bottom sheet (niet AlertDialog): met het open toetsenbord blijft de
    // sheet binnen het zichtbare venster, een dialog zou vastschuiven.
    final ok = await showModalBottomSheet<bool>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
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
    // Bottom sheet (niet AlertDialog): met het open toetsenbord blijft de
    // sheet binnen het zichtbare venster, een dialog zou vastschuiven.
    final ok = await showModalBottomSheet<bool>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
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

  /// Bevestigingsdialoog vóór `DELETE /stock/locations/{id}`; de server
  /// wijst een niet-lege locatie af met `409` (de melding wordt getoond).
  Future<void> _confirmDelete(StorageLocation location) async {
    final confirmed = await AppConfirmDialog.show(
      context,
      title: 'Opslaglocatie verwijderen?',
      message:
          '"${location.name}" in "${location.physicalLocation}" wordt uit '
          '"$_householdName" verwijderd. Dit kan niet ongedaan worden gemaakt.',
      confirmLabel: 'Verwijderen',
      danger: true,
    );
    if (confirmed) _delete(location);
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
    return AppShell(
      pageTitle: 'Opslaglocaties',
      menuItems: SettingsNav.navItems(context),
      // Vanuit dit scherm: één stap terug naar het instellingenscherm.
      onSettings: () => Navigator.of(context).pop(),
      onLogout: () => SettingsNav.logout(context, widget.auth),
      drawerAvatar: drawerAvatarFor(widget.auth),
      body: _loading
          ? const AppLoadingView()
          : _loadError != null
              ? AppErrorRetry(
                  message: _message(_loadError!),
                  onRetry: _load,
                )
              : _items.isEmpty
                  ? const AppEmptyState(
                      icon: Icons.inventory_2_outlined,
                      title: 'Nog geen opslaglocaties.',
                      subtitle:
                          'Een huishouden kan meerdere locaties hebben: '
                          'ijskast, vriezer, kasten, …',
                    )
                  : ListView.separated(
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
                      itemCount: _items.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 12),
                      itemBuilder: (context, index) => StorageLocationCard(
                        location: _items[index],
                        onEdit: () => _openEdit(_items[index]),
                        onDelete: () => _confirmDelete(_items[index]),
                      ),
                    ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _openCreate,
        icon: const Icon(Icons.add_location_alt_outlined),
        label: const Text('Locatie toevoegen'),
      ),
    );
  }
}
