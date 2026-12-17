import 'package:flutter/material.dart';

import 'package:frontend/core/data/api_exception.dart';
import 'package:frontend/core/widgets/app_shell.dart';
import 'package:frontend/core/widgets/app_snackbar.dart';
import 'package:frontend/core/widgets/error_box.dart';
import 'package:frontend/features/auth/models/user.dart';
import 'package:frontend/features/auth/services/auth_service.dart';
import 'package:frontend/features/auth/widgets/drawer_avatar.dart';
import 'package:frontend/features/files/services/file_service.dart';
import 'package:frontend/features/settings/services/allergen_master_service.dart';
import 'package:frontend/features/settings/services/product_catalog_service.dart';
import 'package:frontend/features/settings/widgets/allergen_icon.dart';
import 'package:frontend/features/settings/widgets/allergen_picker_dialog.dart';
import 'package:frontend/features/settings/widgets/product_picker_sheet.dart';
import 'package:frontend/features/settings/widgets/avatar_picker_sheet.dart';
import 'package:frontend/features/settings/widgets/email_change_dialog.dart';
import 'package:frontend/features/settings/widgets/profile/profile_avatar_section.dart';
import 'package:frontend/features/settings/widgets/profile/profile_chip_section.dart';
import 'package:frontend/features/settings/widgets/profile/profile_delete_account_section.dart';
import 'package:frontend/features/settings/widgets/profile/profile_identity_section.dart';

import 'settings_nav.dart';

/// Profielscherm (API.md §3 `GET`/`PATCH /auth/me`): naam,
/// **geboortedatum (optioneel)**, **eigen allergenen** en
/// **te-avoid-producten (v0.1.16)** bewerken; het **e-mailadres** is hier
/// read-only.
///
/// Deze pagina is een **orchestrator**: alle weergaveblokken zijn
/// zelfstandige widgets in `settings/widgets/profile/`; de pagina beziet
/// de **state** (controllers, werkselecties, diff-bepaling) en de
/// **acties** (save, avatar-flow, e-mailwijziging, account-verwijderen):
///
/// - [ProfileAvatarSection] (avatar + hint; flow = hieronder).
/// - [ProfileIdentitySection] (naam/e-mail/geboortedatum).
/// - [ProfileChipSection] ×2 (allergieën + te-venijden-producten).
/// - [ProfileDeleteAccountSection] (rode knop + bevestiging).
///
/// Contract:
/// - De allergenkeuze komt uitsluitend uit de masterlist van de
///   recipe-service (`GET /recipes/allergens`, EU-14; API.md §4).
///   Allergenen zijn **masterlist-ids** (API v0.1.14).
/// - **Bewaren** stuurt `PATCH /auth/me` met **alleen de gewijzigde**
///   velden (contract: "alleen opgegeven velden worden gewijzigd") en
///   updatet daarna de sessie — het instellingenscherm herbouwt via de
///   [SessionState] van [AuthService].
/// - **Avatar wijzigen** (API.md §7): kiesdialoog → `POST /files`
///   (`scope=avatars`) → `PATCH /auth/me` (`avatarRef`) → sessie
///   bijgewerkt — afgezonderd van "Bewaren" (naam/allergenen/datum).
/// - **E-mailadres wijzigen** (API.md v0.1.13) verloopt uitsluitend
///   door de verificatie-flow: [EmailChangeDialog] (nieuw adres → code
///   uit de e-mail → bevestiging).
/// - **Account verwijderen** (API.md v0.1.20): `DELETE /auth/account`
///   beëindigt alle deelnames, cascade-verwijdert huishoudens waarvan de
///   user het enige lid is, en trekt alle refresh-sessies in. Na succes
///   zijn tokens + sessie gewist en gaat de app automatisch terug naar
///   het loginscherm (zelfde mechanisme als uitloggen).
class ProfilePage extends StatefulWidget {
  const ProfilePage({
    super.key,
    required this.auth,
    required this.user,
    required this.allergens,
    required this.products,
    required this.files,
    this.pickAvatar = imagePickerPickAvatar,
  });

  /// Sessie + `PATCH /auth/me` (verantwoordelijk voor de URL/tokens).
  final AuthService auth;

  /// De user **op het moment waarop de pagina werd geopend** (de bron
  /// voor de diff-bepaling; na "Bewaren" is de sessie bijgewerkt).
  final User user;

  /// Bron van de allergen-masterlist (injected zodat tests een valse
  /// gateway kunnen gebruiken).
  final AllergenMasterService allergens;

  /// Bron van de productcatalogus (API.md §4) — te-avoid-producten
  /// (v0.1.16): chip-namen + de [ProductPickerSheet].
  final ProductCatalogService products;

  /// Upload/ophalen/verwijderen van avatar-bestanden (API.md §7).
  final FileService files;

  /// Galerij/camera → de gekozen afbeelding als bytes; `null` =
  /// geannuleerd. Product: [imagePickerPickAvatar] (in
  /// [ProfileAvatarSection], waar de flow zelf zit); tests injecteren
  /// een fake (geen platform-kanaal in unit-tests).
  final Future<List<int>?> Function(AvatarSource) pickAvatar;

  @override
  State<ProfilePage> createState() => _ProfilePageState();
}

class _ProfilePageState extends State<ProfilePage> {
  late final TextEditingController _name =
      TextEditingController(text: widget.user.name ?? '');
  late final TextEditingController _email =
      TextEditingController(text: widget.user.email);
  /// Toonbare tekst in het veld: `dd/mm/jjjj` (leeg = niet opgegeven).
  late final TextEditingController _birthDateCtrl =
      TextEditingController(text: _initialBirthDateText());

  /// Geboortedatum; [widget.user.birthDate] is ISO `yyyy-MM-dd` (API.md §3);
  /// `null` = niet opgegeven.
  DateTime? _birthDate;

  /// Werkselectie: begint bij de allergenen van [widget.user]
  /// (masterlist-ids, API v0.1.14).
  late List<String> _allergens = List.of(widget.user.allergens);

  /// Allergen-namen voor de chips (`id` → `name` uit de masterlist);
  /// onbekende ids tonen de slug zelf.
  Map<String, String> _allergenNames = const {};

  /// Werkselectie: begint bij de avoidProducts van [widget.user]
  /// (product-ids uit de catalogus, API v0.1.16 — in de praktijk
  /// globale ids; het profiel kent géén huishouden).
  late List<String> _avoidProducts = List.of(widget.user.avoidProducts);

  /// Avoid-product-namen voor de chips (`id` → `name` uit de catalogus);
  /// onbekende ids tonen de id zelf. (Mislukte lookups onthoudt de
  /// service zelf — [ProductCatalogService.namesFor].)
  final Map<String, String> _avoidNames = {};

  bool _saving = false;
  bool _deleting = false;
  String? _apiError;

  @override
  void initState() {
    super.initState();
    _birthDate = _parseBirthDate();
    _loadAllergenNames();
    _loadAvoidProductNames();
  }

  /// Masterlist laden voor de **chip-namen** (id → menselijke naam).
  /// Best-effort: bij een laadfout tonen de chips de slug zelf — de
  /// keuzefunctionaliteit zit in de picker en die laadt zelf opnieuw.
  Future<void> _loadAllergenNames() async {
    try {
      final list = await widget.allergens.listAllergens();
      if (!mounted) return;
      setState(() {
        _allergenNames = {for (final a in list) a.id: a.name};
      });
    } catch (_) {
      // negeren: fallback = de slug.
    }
  }

  /// Chip-namen van de te-avoid-producten laden (`id` → menselijke naam)
  /// via de **deelbare** bulk-lookup ([ProductCatalogService.namesFor]):
  /// eerst de globale catalogus, daarna de ontbrekende per id; mislukte
  /// lookups onthoudt de service zodat we ze niet eindeloos opnieuw
  /// proberen. Best-effort: bij een laadfout tonen de chips de id zelf —
  /// de keuzefunctionaliteit zit in de picker en die laadt zelf.
  Future<void> _loadAvoidProductNames() async {
    if (_avoidProducts.isEmpty) return;
    final names = await widget.products.namesFor(_avoidProducts);
    if (!mounted) return;
    setState(() {
      _avoidNames.addAll(names);
    });
  }

  /// Ontbrekende chip-namen opvragen via dezelfde deelbare lookup
  /// (zie [ProductCatalogService.namesFor]).
  Future<void> _resolveMissingAvoidNames() async {
    final missing = _avoidProducts
        .where((id) => !_avoidNames.containsKey(id))
        .toList();
    if (missing.isEmpty) {
      return;
    }
    final names = await widget.products.namesFor(missing);
    if (mounted) {
      setState(() {
        _avoidNames.addAll(names);
      });
    }
  }

  DateTime? _parseBirthDate() =>
      DateTime.tryParse(widget.user.birthDate ?? '');

  String _initialBirthDateText() {
    final d = _parseBirthDate();
    if (d == null) return '';
    return '${d.day.toString().padLeft(2, '0')}/'
        '${d.month.toString().padLeft(2, '0')}/${d.year}';
  }

  @override
  void dispose() {
    _name.dispose();
    _email.dispose();
    _birthDateCtrl.dispose();
    super.dispose();
  }

  // ── Diff-bepaling (alleen gewijzigde velden naar de server) ─────────

  bool get _nameChanged => _name.text.trim() != (widget.user.name?.trim() ?? '');

  bool get _allergensChanged {
    if (_allergens.length != widget.user.allergens.length) return true;
    final now = _allergens.toSet();
    final then = widget.user.allergens.toSet();
    return now.difference(then).isNotEmpty || then.difference(now).isNotEmpty;
  }

  /// Geboortedatum als `YYYY-MM-DD` (API.md §3) — **niet**
  /// `DateTime.toIso8601String()`, want die geeft een full datetime
  /// (`1987-03-20T00:00:00.000`) die de server afwijst.
  String? get _birthDateIso {
    final d = _birthDate;
    if (d == null) return null;
    return '${d.year.toString().padLeft(4, '0')}-'
        '${d.month.toString().padLeft(2, '0')}-'
        '${d.day.toString().padLeft(2, '0')}';
  }

  bool get _avoidProductsChanged {
    if (_avoidProducts.length != widget.user.avoidProducts.length) return true;
    final now = _avoidProducts.toSet();
    final then = widget.user.avoidProducts.toSet();
    return now.difference(then).isNotEmpty || then.difference(now).isNotEmpty;
  }

  bool get _birthDateChanged => _birthDateIso != widget.user.birthDate;

  bool get _hasChanges =>
      _nameChanged ||
      _allergensChanged ||
      _avoidProductsChanged ||
      _birthDateChanged;

  // ── Acties ───────────────────────────────────────────────────────────

  /// E-mailadres wijzigen via verificatie (API.md v0.1.13): nieuw adres
  /// aanvragen → code uit de e-mail → bevestiging. De [EmailChangeDialog]
  /// retourneert `true` als de wijziging is bevestigd — de sessie is dan
  /// al bijgewerkt ([AuthService.confirmEmailChange] haalt de nieuwe
  /// user op). Dit scherm is een snapshot: toon het nieuwe adres in het
  /// read-only veld.
  Future<void> _changeEmail() async {
    final confirmed = await EmailChangeDialog.show(
      context,
      widget.auth,
      _email.text.trim(),
    );
    if (confirmed != true || !mounted) return;
    setState(() {
      _email.text = widget.auth.session.result?.user.email ?? _email.text;
    });
    AppSnackbar.showSuccess(context, 'E-mailadres gewijzigd.');
  }

  /// Het echte account-verwijderen: `DELETE /auth/account` → op succes
  /// tokens + sessie kwijt (app herbouwt naar login); op fout (bv. 409)
  /// de servermelding tonen — er is dan niets gewist.
  ///
  /// `409 CONFLICT` (eigenaar van huishoudens met andere leden) toont de
  /// servermelding — die benoemt de betreffende huishoudens en wijst op
  /// het eerst overdragen van het eigenaarschap.
  Future<void> _deleteAccount() async {
    setState(() => _deleting = true);
    try {
      await widget.auth.deleteAccount();
      // Sessie is gewist → de app navigeert automatisch terug naar het
      // loginscherm (SessionState). De app-brede snackbar blijft zichtbaar.
      if (!mounted) return;
      AppSnackbar.showSuccess(context, 'Account verwijderd.');
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _deleting = false);
      AppSnackbar.showError(context, e.message);
    } catch (_) {
      if (!mounted) return;
      setState(() => _deleting = false);
      AppSnackbar.showError(
          context, 'Het account kon niet worden verwijderd. Probeer het opnieuw.');
    }
  }

  // ── Allergenen + te-venijden-producten (selectie) ───────────────────

  Future<void> _openPicker() async {
    // De picker retourneert de **volledige nieuwe selectie** (toogled,
    // toegevoegd én verwijderd); `null` = "Annuleren" → niets doen.
    // Bottom sheet in plaats van AlertDialog: de sheet meebeweegt met de
    // virtual keyboard (Android), een dialog-overflow was anders vast.
    final selection = await showModalBottomSheet<List<String>>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (dialogContext) => AllergenPickerDialog(
        service: widget.allergens,
        selected: _allergens,
      ),
    );
    if (selection == null || !mounted) return;
    setState(() {
      _allergens = List.of(selection);
    });
  }

  void _removeAllergen(String id) {
    setState(() {
      _allergens.removeWhere((a) => a == id);
    });
  }

  void _removeAvoidProduct(String id) {
    setState(() {
      _avoidProducts.removeWhere((p) => p == id);
    });
  }

  /// Tik op "Producten beheren" → [ProductPickerSheet] (bottom sheet met
  /// server-side zoek + paginatie, alleen globale producten). Retourneert
  /// de **volledige nieuwe selectie** (toogled); `null` = "Annuleren".
  Future<void> _openProductPicker() async {
    final selection = await showModalBottomSheet<List<String>>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (dialogContext) => ProductPickerSheet(
        service: widget.products,
        selected: _avoidProducts,
        photoLoader: widget.files.avatarBytes,
      ),
    );
    if (selection == null || !mounted) return;
    setState(() {
      _avoidProducts = List.of(selection);
    });
    // De nieuwe selectie mag ids bevatten waarvan we de naam nog niet
    // hebben (bv. toegevoegd via een zoekterm die ze buiten de
    // naamcache blies) → die oplossen voor de chip-weergave.
    _resolveMissingAvoidNames();
  }

  Future<void> _save() async {
    setState(() {
      _apiError = null;
      _saving = true;
    });

    try {
      // E-mail zit hier **niet** in (API.md v0.1.13): een adreswijziging
      // verloopt uitsluitend via [EmailChangeDialog] (verificatie-flow).
      await widget.auth.patchMe(
        name: _nameChanged ? _name.text.trim() : null,
        allergens: _allergensChanged ? List.of(_allergens) : null,
        // Te-avoid-producten: null = ongewijzigd, [] = wissen (API.md §3,
        // v0.1.16) — zelfde conventie als [allergens].
        avoidProducts: _avoidProductsChanged ? List.of(_avoidProducts) : null,
        // Geboortedatum: null = ongewijzigd, '' = wissen (API.md §3).
        birthDate:
            _birthDateChanged ? (_birthDateIso ?? '') : null,
      );
      if (!mounted) return;
      // De sessie is bijgewerkt (patchMe) → het instellingen-scherm herbouwt
      // met de nieuwe naam/e-mail. Terugnavigeren + bevestiging.
      Navigator.of(context).pop();
      AppSnackbar.showSuccess(context, 'Profiel bijgewerkt.');
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _apiError = e.message;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _apiError = 'Het profiel kon niet worden bijgewerkt. Probeer het opnieuw.';
      });
    }
  }

  // ── UI (orchestratie van de sectie-widgets) ──────────────────────────

  @override
  Widget build(BuildContext context) {
    return AppShell(
      pageTitle: 'Profiel',
      menuItems: SettingsNav.navItems(context),
      // Vanuit dit scherm: één stap terug naar het instellingenscherm.
      onSettings: () => Navigator.of(context).pop(),
      onLogout: () => SettingsNav.logout(context, widget.auth),
      drawerAvatar: drawerAvatarFor(widget.auth),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          ProfileAvatarSection(
            user: widget.user,
            auth: widget.auth,
            files: widget.files,
            pickAvatar: widget.pickAvatar,
          ),
          const SizedBox(height: 16),
          ProfileIdentitySection(
            nameController: _name,
            onNameChanged: () => setState(() {}),
            emailController: _email,
            onChangeEmail: _changeEmail,
            birthDateController: _birthDateCtrl,
            onBirthDateChanged: (d) => setState(() => _birthDate = d),
          ),

          // ── Allergieën ───────────────────────────────────────────────
          const SizedBox(height: 28),
          ProfileChipSection(
            title: 'Allergieën',
            icon: Icons.health_and_safety,
            subtitle:
                'Worden meegenomen in recept-suggesties en waarschuwingen. '
                'Bij elke allergene staan voorbeelden in de kieslijst.',
            items: _allergens,
            names: _allergenNames,
            avatars: {for (final id in _allergens) id: AllergenIcon(slug: id)},
            emptyText: 'Geen allergenen geregistreerd.',
            manageLabel: 'Allergenen beheren',
            manageIcon: Icons.tune,
            onRemoved: _removeAllergen,
            onManage: _openPicker,
          ),

          // ── Te vermijden producten (v0.1.16) ────────────────────────
          const SizedBox(height: 28),
          ProfileChipSection(
            title: 'Te vermijden producten',
            icon: Icons.no_meals_outlined,
            subtitle:
                'Globale producten uit de catalogus die de app overal uit '
                'de weg moet houden (recept-suggesties, boodschappenlijst).',
            items: _avoidProducts,
            names: _avoidNames,
            emptyText: 'Geen producten te vermijden.',
            manageLabel: 'Producten beheren',
            manageIcon: Icons.search_off,
            onRemoved: _removeAvoidProduct,
            onManage: _openProductPicker,
          ),

          // ── Account verwijderen (v0.1.20) ────────────────────────────
          // Destructief → eigen sectie onderaan, rode knop, bevestiging.
          const SizedBox(height: 28),
          ProfileDeleteAccountSection(
            deleting: _deleting,
            onDelete: _deleteAccount,
          ),

          // ── API-fout (bv. 409 e-mail al in gebruik) ─────────────────
          if (_apiError != null) ...[
            const SizedBox(height: 20),
            ErrorBox(message: _apiError!),
          ],
        ],
      ),
      // Vaste "Bewaren"-balk (niet mee-scrolbaar): het profiel is langer
      // dan het scherm op smalle apparaten en een save-actie hoort altijd
      // bereikbaar te zijn (als [AppShell.bottomBar] — het frame is het
      // shell-frame).
      bottomBar: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
          child: SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: (_saving || !_hasChanges) ? null : _save,
              icon: _saving
                  ? const SizedBox.square(
                      dimension: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.save_outlined),
              label: Text(
                _saving
                    ? 'Wordt bijgewerkt…'
                    : (_hasChanges ? 'Bewaren' : 'Geen wijzigingen'),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
