import 'package:flutter/material.dart';

import 'package:frontend/core/data/api_exception.dart';
import 'package:frontend/core/data/onboarding_prefs.dart';
import 'package:frontend/core/widgets/app_card.dart';
import 'package:frontend/core/widgets/app_snackbar.dart';
import 'package:frontend/core/widgets/app_shell.dart';
import 'package:frontend/features/auth/services/auth_service.dart';
import 'package:frontend/features/files/services/file_service.dart';
import 'package:frontend/features/settings/models/child_profile.dart';
import 'package:frontend/features/settings/models/storage_location.dart';
import 'package:frontend/features/settings/services/allergen_master_service.dart';
import 'package:frontend/features/settings/services/household_service.dart';
import 'package:frontend/features/settings/services/product_catalog_service.dart';
import 'package:frontend/features/settings/services/storage_location_service.dart';
import 'package:frontend/features/settings/widgets/accept_invitation_dialog.dart';
import 'package:frontend/features/settings/widgets/child_profile_form_sheet.dart';
import 'package:frontend/features/settings/widgets/create_household_dialog.dart';

/// De **geduide setup-flow** (v0.1.36) voor nieuwe gebruikers:
///
/// [MyApp] routeert een ingelogde user hierheen zodra de onboarding voor
/// diens e-mailadres nog niet voltooid is (`OnboardingPrefs`) — in plaats
/// van de ruwe instellingen-pagina (v0.1.17). Bij 0 huishoudens start de
/// flow bij de huishoudensstap; bij een bestaand huishouden (flow
/// onderbroken → app hernieuwd, of uitnodiging intussen geaccepteerd)
/// vóór de huishoudensstap.
///
/// Stappen (elke stap overlaatsbaar met "Slip over voor nu"):
/// 1. **Huishouden** — nieuw huishouden aanmaken ([CreateHouseholdDialog])
///    of een uitnodiging accepteren ([AcceptInvitationDialog]) — beide
///    hergebruikt uit de instellingen;
/// 2. **Opslaglocaties** — de standaardset (IJskast / Diepvriezer /
///    Keukenkast in de Keuken) als keuzerijen; "Aanmaken" slaat al
///    bestaande over (`409 CONFLICT`, API.md §6 v0.1.19);
/// 3. **Kindprofielen** — optioneel; [ChildProfileFormSheet] hergebruikt.
///
/// Afsluiten roept [OnboardingPrefs.markComplete] (per e-mailadres
/// bewaard) — de [MyApp]-root herbouwt dan via [OnboardingPrefs.changed]
/// naar het dashboard (of de instellingen bij 0 huishoudens — daar
/// zitten de huishoudensacties, zelfde als vóór de onboarding).
class OnboardingPage extends StatefulWidget {
  const OnboardingPage({super.key, required this.auth});

  final AuthService auth;

  @override
  State<OnboardingPage> createState() => _OnboardingPageState();
}

/// Stappen van de flow (de volgorde is de weergavevolgorde).
enum _Step { household, locations, children }

class _OnboardingPageState extends State<OnboardingPage> {
  /// De services (allemaal via de centrale [ApiClient] — AGENTS.md).
  late final StorageLocationService _locations =
      StorageLocationService(widget.auth.api);
  late final HouseholdService _households = HouseholdService(widget.auth.api);
  late final AllergenMasterService _allergens =
      AllergenMasterService(widget.auth.api);
  late final ProductCatalogService _products =
      ProductCatalogService(widget.auth.api);
  late final FileService _files = FileService(widget.auth.api);

  /// De stappen die **voor deze sessie** gelden: 0 huishoudens → met de
  /// huishoudensstap; anders rechtstreeks vanaf de locatiestap.
  late final List<_Step> _steps;
  int _index = 0;

  /// De standaardlocaties (API.md §6: naam + type + fysieke ruimte).
  /// Alle drie aanvankelijk geselecteerd.
  static const List<({String name, StorageLocationType type, String room})>
      _defaults = [
    (name: 'IJskast', type: StorageLocationType.ijskast, room: 'Keuken'),
    (name: 'Diepvriezer', type: StorageLocationType.diepvriezer, room: 'Keuken'),
    (name: 'Keukenkast', type: StorageLocationType.kast, room: 'Keuken'),
  ];

  final Set<String> _selectedDefaults = _defaults.map((d) => d.name).toSet();

  /// Bestaande locaties van het actieve huishouden (blijven getoond;
  /// de standaardlocaties worden ertegen gecontroleerd).
  List<StorageLocation> _existingLocations = const [];
  bool _creating = false;

  List<ChildProfile> _children = const [];

  // ── Levenscyclus ──────────────────────────────────────────────────────

  @override
  void initState() {
    super.initState();
    final hasHousehold =
        (widget.auth.session.result?.households ?? const []).isNotEmpty;
    _steps = hasHousehold
        ? const [_Step.locations, _Step.children]
        : const [_Step.household, _Step.locations, _Step.children];
    _loadForStep(_steps.first);
  }

  /// De API-data van een stap laden (best-effort: een mislukte ophaling
  /// mag de flow niet blokkeren — de gebruiker kan altijd slippen of
  /// later in de instellingen terugkomen).
  void _loadForStep(_Step step) {
    switch (step) {
      case _Step.household:
        break;
      case _Step.locations:
        _loadLocations();
        break;
      case _Step.children:
        _loadChildren();
        break;
    }
  }

  /// Ga naar [step] en laad diens data.
  void _showStep(_Step step) {
    final i = _steps.indexOf(step);
    if (i < 0) return;
    if (i != _index) {
      setState(() => _index = i);
    }
    _loadForStep(step);
  }

  /// Sluit de flow af: het e-mailadres komt in de voltooi-lijst — de
  /// [MyApp]-root herbouwt dan (via [OnboardingPrefs.changed]) naar het
  /// dashboard óf de instellingen (0 huishoudens).
  Future<void> _finish() async {
    final email = widget.auth.session.result?.user.email;
    if (email == null) return;
    await OnboardingPrefs.markComplete(email);
  }

  // ── Stap 1: huishouden ────────────────────────────────────────────────

  /// "Nieuw huishouden aanmaken" — de bestaande dialoog (API.md §3);
  /// na succes is er een actief huishouden → direct de locatiestap.
  Future<void> _openCreateHousehold() async {
    final ok = await showModalBottomSheet<bool>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (dialogContext) => CreateHouseholdDialog(auth: widget.auth),
    );
    if (ok == true && mounted) {
      AppSnackbar.showSuccess(context, 'Huishouden aangemaakt — welkom!');
      _showStep(_Step.locations);
    }
  }

  /// "Ik heb een uitnodiging" — de bestaande dialoog (code + e-mail,
  /// API.md §3 v0.1.17); de e-mail is geprefilled vanuit het account.
  Future<void> _openAcceptInvitation() async {
    final email = widget.auth.session.result?.user.email;
    final ok = await showModalBottomSheet<bool>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (dialogContext) =>
          AcceptInvitationDialog(auth: widget.auth, initialEmail: email),
    );
    if (ok == true && mounted) {
      AppSnackbar.showSuccess(context, 'Uitnodiging geaccepteerd — welkom!');
      _showStep(_Step.locations);
    }
  }

  // ── Stap 2: opslaglocaties ───────────────────────────────────────────

  /// `GET /stock/locations` — de bestaande locaties van het actieve
  /// huishouden (best-effort; bij een fout tonen we ze simpelweg niet).
  Future<void> _loadLocations() async {
    final household = widget.auth.session.currentHousehold;
    if (household == null) return;
    try {
      final list = await _locations.locations();
      if (!mounted ||
          widget.auth.session.currentHousehold?.id != household.id) {
        return;
      }
      setState(() => _existingLocations = list);
    } catch (_) {
      // Negeren: de keuzerijen tonen we wel, en "Aanmaken" slaat
      // conflicten (409) zelf over.
    }
  }

  bool _defaultExists({required String name, required String room}) =>
      _existingLocations.any((l) =>
          l.name.toLowerCase() == name.toLowerCase() &&
          l.physicalLocation.toLowerCase() == room.toLowerCase());

  /// "Aanmaken": elke geselecteerde standaardlocatie die (nog) niet
  /// bestaat → `POST /stock/locations`; `409 CONFLICT` (dubbel, API.md
  /// §6 v0.1.19) slaan we over — de overige gaan gewoon door.
  Future<void> _createDefaults() async {
    if (_selectedDefaults.isEmpty || _creating) return;
    setState(() => _creating = true);
    var created = 0;
    var skipped = 0;
    for (final d in _defaults) {
      if (!_selectedDefaults.contains(d.name)) continue;
      if (_defaultExists(name: d.name, room: d.room)) {
        skipped++;
        continue;
      }
      try {
        await _locations.create(
          name: d.name,
          type: d.type,
          physicalLocation: d.room,
        );
        created++;
      } on ApiException catch (e) {
        if (e.status == 409) {
          skipped++;
          continue;
        }
        if (mounted) {
          setState(() => _creating = false);
          AppSnackbar.showError(context, e.message);
        }
        return;
      } catch (_) {
        if (mounted) {
          setState(() => _creating = false);
          AppSnackbar.showError(context, 'Iets ging mis. Probeer het opnieuw.');
        }
        return;
      }
    }
    if (!mounted) return;
    setState(() => _creating = false);
    final createdText = created == 1 ? '1 locatie' : '$created locaties';
    final skippedText =
        skipped > 0 ? ' — $skipped ${skipped == 1 ? 'locatie' : 'locaties'} bestond al' : '';
    final msg = created == 0
        ? 'Alle geselecteerde locaties waren al aanwezig.'
        : '$createdText aangemaakt$skippedText.';
    AppSnackbar.showSuccess(context, msg);
  }

  // ── Stap 3: kindprofielen ─────────────────────────────────────────────

  /// `GET /auth/households/{id}/children` (API.md §3) — best-effort.
  Future<void> _loadChildren() async {
    final household = widget.auth.session.currentHousehold;
    if (household == null) return;
    try {
      final list = await _households.children(household.id);
      if (!mounted ||
          widget.auth.session.currentHousehold?.id != household.id) {
        return;
      }
      setState(() => _children = list);
    } catch (_) {
      // Negeren: de stap is optioneel.
    }
  }

  /// "Kind toevoegen" — de bestaande bottom-sheet (API.md §3).
  Future<void> _openChildForm() async {
    final household = widget.auth.session.currentHousehold;
    if (household == null) return;
    final ok = await showModalBottomSheet<bool>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (dialogContext) => ChildProfileFormSheet(
        service: _households,
        allergens: _allergens,
        products: _products,
        files: _files,
        householdId: household.id,
      ),
    );
    if (ok == true && mounted) {
      AppSnackbar.showSuccess(context, 'Kindprofiel toegevoegd.');
      _loadChildren();
    }
  }

  // ── UI ────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final step = _steps[_index];
    return Scaffold(
      appBar: AppBar(
        title: AppShell.header(context, 'Kom aan de gang'),
        titleSpacing: 0,
      ),
      body: SafeArea(
        child: Column(
          children: [
            _ProgressDots(current: _index, total: _steps.length),
            Expanded(
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 250),
                child: switch (step) {
                  _Step.household =>
                    _StepBody(key: const ValueKey('household'), child: _householdBody()),
                  _Step.locations =>
                    _StepBody(key: const ValueKey('locations'), child: _locationsBody()),
                  _Step.children =>
                    _StepBody(key: const ValueKey('children'), child: _childrenBody()),
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Scrollbare, gecentreerde frame voor elke stap (zelfde conventie
  /// als het dashboard: `ConstrainedBox(maxWidth: 480)`).
  Widget _frame(Widget child) => SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: child,
        ),
      );

  /// "Slip over voor nu" — elke stap draagt dit mee (vereiste UX).
  Widget _skipButton({required VoidCallback onPressed}) => TextButton(
        onPressed: onPressed,
        child: const Text('Slip over voor nu'),
      );

  /// ── Stap 1: huishouden ───────────────────────────────────────────────
  Widget _householdBody() {
    final theme = Theme.of(context);
    return _frame(
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Welkom bij KitchenSync',
            style: theme.textTheme.headlineSmall,
          ),
          const SizedBox(height: 8),
          Text(
            'Een huishouden is de ruimte waarin jullie samen koken, '
            'plannen en boodschappen doen. Kies hoe je wilt starten:',
            style: theme.textTheme.bodyMedium,
          ),
          const SizedBox(height: 24),
          AppCard(
            onTap: _openCreateHousehold,
            child: ListTile(
              leading: const Icon(Icons.add_home_outlined),
              title: const Text('Nieuw huishouden aanmaken'),
              subtitle: const Text('Je wordt er direct eigenaar van.'),
              trailing: const Icon(Icons.chevron_right),
            ),
          ),
          const SizedBox(height: 12),
          AppCard(
            onTap: _openAcceptInvitation,
            child: ListTile(
              leading: const Icon(Icons.verified_outlined),
              title: const Text('Ik heb een uitnodiging'),
              subtitle: const Text(
                  'Voeg je account toe aan het huishouden van een huisgenoot.'),
              trailing: const Icon(Icons.chevron_right),
            ),
          ),
          const SizedBox(height: 8),
          _skipButton(onPressed: _finish),
        ],
      ),
    );
  }

  /// ── Stap 2: opslaglocaties ───────────────────────────────────────────
  Widget _locationsBody() {
    final theme = Theme.of(context);
    final selectable =
        _defaults.where((d) => !_defaultExists(name: d.name, room: d.room));
    final allPresent = selectable.isEmpty;
    return _frame(
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Waar bewaren jullie voedsel?',
            style: theme.textTheme.headlineSmall,
          ),
          const SizedBox(height: 8),
          Text(
            'Voeg de locaties toe waarin jullie voedsel bewaren — '
            'zodat voorraad en boodschappen op de juiste plek terechtkomen.',
            style: theme.textTheme.bodyMedium,
          ),
          const SizedBox(height: 20),
          if (_existingLocations.isNotEmpty) ...[
            Text(
              'Al aanwezig in "${widget.auth.session.currentHousehold?.name ?? 'dit huishouden'}"',
              style: theme.textTheme.titleSmall,
            ),
            const SizedBox(height: 8),
            for (final l in _existingLocations)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Row(
                  children: [
                    Icon(
                      l.type.icon,
                      size: 18,
                      color: theme.colorScheme.primary,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        l.name,
                        style: theme.textTheme.bodyMedium,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    Text(
                      l.physicalLocation,
                      style: theme.textTheme.bodySmall
                          ?.copyWith(color: theme.colorScheme.outline),
                    ),
                  ],
                ),
              ),
            const SizedBox(height: 12),
          ],
          if (allPresent)
            Text(
              'Alle standaardlocaties zijn al aanwezig — ga gewoon verder.',
              style: theme.textTheme.bodySmall
                  ?.copyWith(color: theme.colorScheme.outline),
            )
          else
            // Alleen de nog ontbrekende standaardlocaties als keuzerijen;
            // de al bestaande staan bovenaan (één keer tonen, geen dubbele rij).
            for (final d in _defaults)
              if (!_defaultExists(name: d.name, room: d.room))
                CheckboxListTile(
                  value: _selectedDefaults.contains(d.name),
                  onChanged: (v) => setState(() {
                    if (v == true) {
                      _selectedDefaults.add(d.name);
                    } else {
                      _selectedDefaults.remove(d.name);
                    }
                  }),
                  controlAffinity: ListTileControlAffinity.leading,
                  secondary: Icon(d.type.icon),
                  title: Text(d.name),
                  subtitle: Text('${d.type.label} · ${d.room}'),
                ),
          if (!allPresent) ...[
            const SizedBox(height: 8),
            FilledButton.icon(
              onPressed: (_selectedDefaults.isEmpty || _creating)
                  ? null
                  : _createDefaults,
              icon: _creating
                  ? const SizedBox.square(
                      dimension: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.location_on_outlined),
              label: const Text('Standaardlocaties aanmaken'),
            ),
          ],
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: TextButton(
                  onPressed: () => _showStep(_Step.children),
                  child: const Text('Slip over voor nu'),
                ),
              ),
              FilledButton(
                onPressed: () => _showStep(_Step.children),
                child: const Text('Verder'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  /// ── Stap 3: kindprofielen ────────────────────────────────────────────
  Widget _childrenBody() {
    final theme = Theme.of(context);
    return _frame(
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Kinderen in het huishouden?',
            style: theme.textTheme.headlineSmall,
          ),
          const SizedBox(height: 8),
          Text(
            'Met een kindprofiel (naam, allergenen, te-venijden-producten) '
            'let KitchenSync erop bij recepten en boodschappen. Helemaal '
            'optioneel — je kunt ze altijd nog in de instellingen toevoegen.',
            style: theme.textTheme.bodyMedium,
          ),
          const SizedBox(height: 20),
          if (_children.isNotEmpty) ...[
            Text('Al in dit huishouden', style: theme.textTheme.titleSmall),
            const SizedBox(height: 8),
            for (final c in _children)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Row(
                  children: [
                    Icon(
                      Icons.child_care_outlined,
                      size: 18,
                      color: theme.colorScheme.primary,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        c.name,
                        style: theme.textTheme.bodyMedium,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    if (c.allergens.isNotEmpty)
                      Text(
                        '${c.allergens.length} allergenen',
                        style: theme.textTheme.bodySmall
                            ?.copyWith(color: theme.colorScheme.outline),
                      ),
                  ],
                ),
              ),
            const SizedBox(height: 12),
          ],
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _openChildForm,
                  icon: const Icon(Icons.add),
                  label: const Text('Kind toevoegen'),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: FilledButton(
                  onPressed: _finish,
                  child: const Text('Naar het dashboard'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          _skipButton(onPressed: _finish),
        ],
      ),
    );
  }
}

/// Animatie-omhulsel voor [AnimatedSwitcher]: een doorzichtige wrapper
/// met de [ValueKey] van de stap, zodat elke wissel fade-out/fade-in
/// krijgt (de key hoort op het directe kind van de switcher).
class _StepBody extends StatelessWidget {
  const _StepBody({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => child;
}

/// Voortgangspuntjes onder de header: de actieve stap is een brede
/// balk, de overige zijn kleine puntjes (zodra de stap verandert
/// animeren de afmetingen).
class _ProgressDots extends StatelessWidget {
  const _ProgressDots({required this.current, required this.total});

  final int current;
  final int total;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 4, 24, 8),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          for (var i = 0; i < total; i++) ...[
            if (i > 0) const SizedBox(width: 8),
            AnimatedContainer(
              duration: const Duration(milliseconds: 200),
              width: i == current ? 22 : 8,
              height: 8,
              decoration: BoxDecoration(
                color: i == current
                    ? theme.colorScheme.primary
                    : theme.colorScheme.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(4),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
