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
import 'package:frontend/features/files/services/file_service.dart';
import 'package:frontend/features/settings/models/child_profile.dart';
import 'package:frontend/features/settings/services/allergen_master_service.dart';
import 'package:frontend/features/settings/services/household_service.dart';
import 'package:frontend/features/settings/services/product_catalog_service.dart';
import 'package:frontend/features/settings/widgets/child_profile_card.dart';
import 'package:frontend/features/settings/widgets/child_profile_form_sheet.dart';

import 'settings_nav.dart';

/// Kindprofielen van het **actieve huishouden** (API.md §3, v0.1.1 +
/// v0.1.22): `GET/POST/PATCH/DELETE /auth/households/{id}/children`.
///
/// - Lijst met naam, geboortedatum, allergenen (chips uit de masterlist,
///   EU-14) en **te-venijden-producten** (chips uit de productcatalogus)
///   — elk profiel in een [ChildProfileCard].
/// - **Toevoegen/bewerken** via [ChildProfileFormSheet] (bottom sheet:
///   naam + datum + allergenen + te-venijden-producten; Android-
///   toetsenbord-proof).
/// - **Verwijderen** met bevestigingsdialoog ([AppConfirmDialog]).
/// - Lading-/fout-/leeg-states via de core-widgets [AppLoadingView],
///   [AppErrorRetry] en [AppEmptyState].
///
/// De pagina werkt alleen met het actieve huishouden
/// (`SessionState.currentHousehold`) — de tenant-context komt uit de
/// gateway-headers, de `householdId` in de URL is datzelfde actieve
/// huishouden (AGENTS.md: tenancy).
class ChildProfilesPage extends StatefulWidget {
  const ChildProfilesPage({super.key, required this.auth});

  final AuthService auth;

  @override
  State<ChildProfilesPage> createState() => _ChildProfilesPageState();
}

class _ChildProfilesPageState extends State<ChildProfilesPage> {
  late final HouseholdService _households =
      HouseholdService(widget.auth.api);
  late final AllergenMasterService _allergenService =
      AllergenMasterService(widget.auth.api);
  late final ProductCatalogService _products =
      ProductCatalogService(widget.auth.api);
  late final FileService _files = FileService(widget.auth.api);

  List<ChildProfile> _children = const [];
  bool _loading = true;
  Object? _loadError;

  /// Chip-namen (`id` → `name` uit de masterlist); onbekende ids tonen
  /// de slug zelf (zelfde fallback als de profielpagina).
  Map<String, String> _allergenNames = const {};

  /// Chip-namen van de te-venijden-producten (`id` → `name` uit de
  /// catalogus, v0.1.22); onbekende ids tonen de id zelf.
  Map<String, String> _avoidNames = const {};

  /// Het huishouden van de pagina (actief huishouden uit de sessie).
  String get _householdId =>
      widget.auth.session.currentHousehold?.id ?? '';

  String get _householdName =>
      widget.auth.session.currentHousehold?.name ?? 'dit huishouden';

  @override
  void initState() {
    super.initState();
    _load();
    _loadAllergenNames();
  }

  /// Chip-namen van alle te-venijden-producten van de geladen kinderen
  /// (v0.1.22) via de **deelbare** bulk-lookup (zie
  /// [ProductCatalogService.namesFor]). Best-effort: bij een laadfout
  /// tonen de chips de id zelf.
  Future<void> _loadAvoidNames() async {
    final ids = <String>{
      for (final c in _children) ...c.avoidProducts,
    };
    if (ids.isEmpty) return;
    try {
      final names = await _products.namesFor(ids);
      if (!mounted) return;
      setState(() {
        _avoidNames = names;
      });
    } catch (_) {
      // negeren: fallback = de id.
    }
  }

  /// Masterlist laden voor de **chip-namen** (id → menselijke naam).
  /// Best-effort: bij een laadfout tonen de chips de slug zelf.
  Future<void> _loadAllergenNames() async {
    try {
      final list = await _allergenService.listAllergens();
      if (!mounted) return;
      setState(() {
        _allergenNames = {for (final a in list) a.id: a.name};
      });
    } catch (_) {
      // negeren: fallback = de slug.
    }
  }

  /// `GET /auth/households/{id}/children`; `true` = gelukt.
  Future<bool> _load() async {
    setState(() {
      _loading = true;
      _loadError = null;
    });
    try {
      final list = await _households.children(_householdId);
      if (!mounted) return false;
      setState(() {
        _children = list;
        _loading = false;
      });
      _loadAvoidNames();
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
    return 'De kindprofielen konden niet geladen worden.';
  }

  // ── Acties ───────────────────────────────────────────────────────────

  Future<void> _openCreate() async {
    final ok = await showModalBottomSheet<bool>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (dialogContext) => ChildProfileFormSheet(
        service: _households,
        allergens: _allergenService,
        products: _products,
        files: _files,
        householdId: _householdId,
      ),
    );
    if (ok != true || !mounted) return;
    if (await _load() && mounted) {
      AppSnackbar.showSuccess(context, 'Kind toegevoegd.');
    }
  }

  Future<void> _openEdit(ChildProfile child) async {
    final ok = await showModalBottomSheet<bool>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (dialogContext) => ChildProfileFormSheet(
        service: _households,
        allergens: _allergenService,
        products: _products,
        files: _files,
        householdId: _householdId,
        child: child,
      ),
    );
    if (ok != true || !mounted) return;
    if (await _load() && mounted) {
      AppSnackbar.showSuccess(context, 'Kind bijgewerkt.');
    }
  }

  /// Bevestigingsdialoog vóór de destructieve `DELETE /auth/households/{id}/children/{childId}`.
  Future<void> _confirmDelete(ChildProfile child) async {
    final confirmed = await AppConfirmDialog.show(
      context,
      title: 'Kind verwijderen?',
      message:
          '"${child.name}" wordt uit "$_householdName" verwijderd. '
          'Dit kan niet ongedaan worden gemaakt.',
      confirmLabel: 'Verwijderen',
      danger: true,
    );
    if (confirmed) _deleteChild(child);
  }

  Future<void> _deleteChild(ChildProfile child) async {
    try {
      await _households.deleteChild(_householdId, child.childId);
      if (!mounted) return;
      if (await _load() && mounted) {
        AppSnackbar.showSuccess(context, '"${child.name}" verwijderd.');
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
      pageTitle: 'Kindprofielen',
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
              : _children.isEmpty
                  ? const AppEmptyState(
                      icon: Icons.child_care_outlined,
                      title: 'Nog geen kindprofielen.',
                      subtitle:
                          'Een kindprofiel is een profiel zonder account — '
                          'voor aanwezigheid en allergenen.',
                    )
                  : ListView.separated(
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
                      itemCount: _children.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 12),
                      itemBuilder: (context, index) => ChildProfileCard(
                        child: _children[index],
                        allergenNames: _allergenNames,
                        avoidProductNames: _avoidNames,
                        onEdit: () => _openEdit(_children[index]),
                        onDelete: () => _confirmDelete(_children[index]),
                      ),
                    ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _openCreate,
        icon: const Icon(Icons.child_care_outlined),
        label: const Text('Kind toevoegen'),
      ),
    );
  }
}
