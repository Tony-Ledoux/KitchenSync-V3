import 'package:flutter/material.dart';

import 'package:frontend/core/data/api_exception.dart';
import 'package:frontend/core/widgets/app_snackbar.dart';
import 'package:frontend/core/widgets/error_box.dart';
import 'package:frontend/features/auth/services/auth_service.dart';
import 'package:frontend/features/settings/models/child_profile.dart';
import 'package:frontend/features/settings/services/allergen_master_service.dart';
import 'package:frontend/features/settings/services/household_service.dart';
import 'package:frontend/features/settings/widgets/allergen_icon.dart';
import 'package:frontend/features/settings/widgets/child_form_dialog.dart';

/// Kindprofielen van het **actieve huishouden** (API.md §3, v0.1.1):
/// `GET/POST/PATCH/DELETE /auth/households/{id}/children`.
///
/// - Lijst met naam, geboortedatum en allergenen (chips uit de
///   masterlist, EU-14).
/// - **Toevoegen/bewerken** via [ChildFormDialog] (naam + datum +
///   allergenen).
/// - **Verwijderen** met bevestigingsdialoog.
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

  List<ChildProfile> _children = const [];
  bool _loading = true;
  Object? _loadError;

  /// Chip-namen (`id` → `name` uit de masterlist); onbekende ids tonen
  /// de slug zelf (zelfde fallback als de profielpagina).
  Map<String, String> _allergenNames = const {};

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
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => ChildFormDialog(
        service: _households,
        allergens: _allergenService,
        householdId: _householdId,
      ),
    );
    if (ok != true || !mounted) return;
    if (await _load() && mounted) {
      AppSnackbar.showSuccess(context, 'Kind toegevoegd.');
    }
  }

  Future<void> _openEdit(ChildProfile child) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => ChildFormDialog(
        service: _households,
        allergens: _allergenService,
        householdId: _householdId,
        child: child,
      ),
    );
    if (ok != true || !mounted) return;
    if (await _load() && mounted) {
      AppSnackbar.showSuccess(context, 'Kind bijgewerkt.');
    }
  }

  void _confirmDelete(ChildProfile child) {
    showDialog<void>(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        title: const Text('Kind verwijderen?'),
        content: Text(
          '"${child.name}" wordt uit "$_householdName" verwijderd. '
          'Dit kan niet ongedaan worden gemaakt.',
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
              _deleteChild(child);
            },
            child: const Text('Verwijderen'),
          ),
        ],
      ),
    );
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

  /// `YYYY-MM-DD` (API) → `dd/mm/jjjj` (toon); onherkenbaar = ongewijzigd.
  String _formatBirthDate(String iso) {
    final parts = iso.split('-');
    if (parts.length != 3) return iso;
    return '${parts[2]}/${parts[1]}/${parts[0]}';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Kindprofielen')),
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
              : _children.isEmpty
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.child_care_outlined,
                                size: 48, color: theme.colorScheme.outline),
                            const SizedBox(height: 12),
                            Text(
                              'Nog geen kindprofielen.',
                              style: theme.textTheme.titleSmall,
                            ),
                            const SizedBox(height: 4),
                            Text(
                              'Een kindprofiel is een profiel zonder account — '
                              'voor aanwezigheid en allergenen.',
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
                      itemCount: _children.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 12),
                      itemBuilder: (context, index) =>
                          _childCard(context, _children[index]),
                    ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _openCreate,
        icon: const Icon(Icons.child_care_outlined),
        label: const Text('Kind toevoegen'),
      ),
    );
  }

  Widget _childCard(BuildContext context, ChildProfile child) {
    final theme = Theme.of(context);
    return Card(
      elevation: 0,
      color: theme.colorScheme.surfaceContainerLow,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                CircleAvatar(
                  radius: 16,
                  backgroundColor: theme.colorScheme.primaryContainer,
                  child: Text(
                    child.name.isNotEmpty
                        ? child.name[0].toUpperCase()
                        : '?',
                    style: TextStyle(
                      color: theme.colorScheme.onPrimaryContainer,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(child.name,
                          style: theme.textTheme.titleSmall?.copyWith(
                              fontWeight: FontWeight.w600)),
                      if (child.birthDate != null)
                        Text(
                          'Geb. ${_formatBirthDate(child.birthDate!)}',
                          style: theme.textTheme.bodySmall,
                        ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: 'Bewerken',
                  icon: const Icon(Icons.edit_outlined, size: 20),
                  onPressed: () => _openEdit(child),
                ),
                IconButton(
                  tooltip: 'Verwijderen',
                  icon: const Icon(Icons.delete_outline, size: 20),
                  color: theme.colorScheme.error,
                  onPressed: () => _confirmDelete(child),
                ),
              ],
            ),
            if (child.allergens.isNotEmpty) ...[
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final id in child.allergens)
                    Chip(
                      label: Text(_allergenNames[id] ?? id),
                      avatar: AllergenIcon(slug: id),
                    ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}
