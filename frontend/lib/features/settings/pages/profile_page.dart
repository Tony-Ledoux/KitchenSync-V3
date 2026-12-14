import 'dart:async';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import 'package:frontend/core/data/api_exception.dart';
import 'package:frontend/core/widgets/app_snackbar.dart';
import 'package:frontend/core/widgets/app_text_field.dart';
import 'package:frontend/features/auth/models/user.dart';
import 'package:frontend/features/auth/services/auth_service.dart';
import 'package:frontend/features/auth/widgets/app_avatar.dart';
import 'package:frontend/features/files/services/file_service.dart';
import 'package:frontend/features/settings/services/allergen_master_service.dart';
import 'package:frontend/features/settings/services/product_catalog_service.dart';
import 'package:frontend/features/settings/widgets/allergen_icon.dart';
import 'package:frontend/features/settings/widgets/allergen_picker_dialog.dart';
import 'package:frontend/features/settings/widgets/product_picker_sheet.dart';
import 'package:frontend/features/settings/widgets/avatar_picker_sheet.dart';
import 'package:frontend/features/settings/widgets/email_change_dialog.dart';

/// Profielscherm (API.md §3 `GET`/`PATCH /auth/me`): naam,
/// **geboortedatum (optioneel)**, **eigen allergenen** en
/// **te-avoid-producten (v0.1.16)** bewerken; het **e-mailadres** is hier
/// read-only.
///
/// - De allergenkeuze komt uitsluitend uit de masterlist van de
///   recipe-service (`GET /recipes/allergens`, EU-14; API.md §4).
///   Allergenen zijn **masterlist-ids** (API v0.1.14) — het
///   vrij-tekstveld "eigen allergie" bestaat niet meer.
/// - **Bewaren** stuurt `PATCH /auth/me` met **alleen de gewijzigde**
///   velden (contract: "alleen opgegeven velden worden gewijzigd") en
///   updatet daarna de sessie — het instellingensscherm herbouwt via de
///   [SessionState] van [AuthService].
/// - **Avatar wijzigen** (API.md §7): tik op de avatar → kiesdialoog
///   (galerij/camera/wissen). De flow is direct: `POST /files`
///   (`scope=avatars`) → `PATCH /auth/me` (`avatarRef`) → sessie
///   bijgewerkt — afgezonderd van "Bewaren" (naam/allergenen/datum).
/// - **E-mailadres wijzigen** (API.md §3, v0.1.13) loopt uitsluitend
///   door de verificatie-flow: [EmailChangeDialog] (nieuw adres → code
///   uit de e-mail → bevestiging). De sessie wordt na bevestiging al
///   bijgewerkt door [AuthService.confirmEmailChange].
/// - **Account verwijderen** (API.md §3, v0.1.20): met bevestiging
///   ([_confirmDeleteAccount]). `DELETE /auth/account` beëindigt alle
///   huishouden-deelnames, cascade-verwijdert huishoudens waarvan de
///   user het enige lid is, en trekt alle refresh-sessies in. Eigenaars
///   van huishoudens mét andere leden krijgen `409 CONFLICT` — eerst
///   overdragen. Na succes zijn tokens + sessie gewist en gaat de app
///   automatisch terug naar het loginscherm (zelfde mechanisme als
///   uitloggen: [AuthService.deleteAccount] leegt de [SessionState]).
class ProfilePage extends StatefulWidget {
  const ProfilePage({
    super.key,
    required this.auth,
    required this.user,
    required this.allergens,
    required this.products,
    required this.files,
    this.pickAvatar = _imagePickerPickAvatar,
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
  /// geannuleerd. Product: [ImagePicker] (zie [_imagePickerPickAvatar]);
  /// tests injecteren een fake (geen platform-kanaal in unit-tests).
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
  /// onbekende ids tonen de id zelf. [_avoidNameFailed] voorkomt een
  /// eindeloze retry-loop op ids die de server niet (meer) kent.
  final Map<String, String> _avoidNames = {};
  final Set<String> _avoidNameFailed = {};

  bool _saving = false;
  bool _deleting = false;
  String? _apiError;

  /// Avatar-flow bezig (kiesdialoog open of upload/patch onderweg) —
  /// de avatar-knop is dan uitgeschakeld.
  bool _avatarBusy = false;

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

  /// Catalogus laden voor de **chip-namen** van de te-avoid-producten
  /// (`id` → menselijke naam): eerst één call met pagina 0 (size 100 —
  /// dekt de volledige globale catalogus), daarna per id de ontbrekende
  /// (bv. als de catalogus groter is geworden). Best-effort: bij een
  /// laadfout tonen de chips de id zelf — de keuzefunctionaliteit zit
  /// in de picker en die laadt zelf.
  Future<void> _loadAvoidProductNames() async {
    try {
      final page = await widget.products.listGlobalProducts(page: 0, size: 100);
      if (!mounted) return;
      setState(() {
        for (final p in page.content) {
          _avoidNames[p.id] = p.name;
        }
      });
    } catch (_) {
      // negeren: fallback = de id.
    }
    await _resolveMissingAvoidNames();
  }

  /// Ontbrekende chip-namen per id opvragen; `null` = id niet (meer)
  /// oplosbaar → niet opnieuw proberen.
  Future<void> _resolveMissingAvoidNames() async {
    final missing = _avoidProducts
        .where((id) => !_avoidNames.containsKey(id) &&
            !_avoidNameFailed.contains(id))
        .toList();
    if (missing.isEmpty) return;
    await Future.wait(missing.map((id) async {
      final name = await widget.products.productNameFor(id);
      if (name == null || name.isEmpty) {
        _avoidNameFailed.add(id);
      } else {
        _avoidNames[id] = name;
      }
    }));
    if (mounted) setState(() {});
  }

  DateTime? _parseBirthDate() =>
      DateTime.tryParse(widget.user.birthDate ?? '');

  String _initialBirthDateText() {
    final d = _parseBirthDate();
    return d == null ? '' : _formatDate(d);
  }

  /// `dd/mm/jjjj` (leeg bij `null`) — toonvorm in het veld; de server
  /// spreekt ISO `yyyy-MM-dd` (zie [_birthDateIso]).
  String _formatDate(DateTime d) =>
      '${d.day.toString().padLeft(2, '0')}/'
      '${d.month.toString().padLeft(2, '0')}/${d.year}';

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

  /// Account verwijderen (API.md §3, v0.1.20): bevestigingsdialoog →
  /// `DELETE /auth/account`. Na succes zijn de tokens + sessie al gewist
  /// door [AuthService.deleteAccount] en navigeert de app via de
  /// [SessionState] automatisch terug naar het loginscherm — dus géén
  /// expliciete [Navigator]-call hier.
  ///
  /// `409 CONFLICT` (eigenaar van huishoudens met andere leden) toont de
  /// servermelding — die benoemt de betreffende huishoudens en wijst op
  /// het eerst overdragen van het eigenaarschap.
  Future<void> _confirmDeleteAccount() async {
    final theme = Theme.of(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Account verwijderen?'),
        content: Text(
          'Je account wordt definitief verwijderd: je bent op alle '
          'apparaten uitgelogd en je deelnames aan huishoudens worden '
          'beëindigd. Huishoudens waarvan je het enige lid bent, worden '
          'samen met hun data (lijsten, kindprofielen, foto\u2019s) '
          'verwijderd. Dit kan niet ongedaan worden gemaakt.\n\n'
          'Bent je eigenaar van een huishouden met andere leden? Draai dan '
          'eerst het eigenaarschap over, anders mislukt de verwijdering.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Annuleren'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: theme.colorScheme.error,
              foregroundColor: theme.colorScheme.onError,
            ),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Account verwijderen'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    await _deleteAccount();
  }

  /// Het echte verwijderen: `DELETE /auth/account` → op succes tokens +
  /// sessie kwijt (app herbouwt naar login); op fout (bv. 409) de
  /// servermelding tonen — er is dan niets gewist.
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

  // ── Avatar (API.md §7) ───────────────────────────────────────────────

  /// Tik op de avatar → kiesdialoog (galerij/camera/wissen) → de
  /// bijbehorende directe actie (upload + `PATCH /auth/me`, of wissen).
  Future<void> _changeAvatar() async {
    final hasAvatar = widget.user.avatarRef != null &&
        widget.user.avatarRef!.isNotEmpty;
    final choice =
        await showAvatarPicker(context, hasAvatar: hasAvatar);
    if (choice == null || !mounted) return;
    if (choice == AvatarSource.clear) {
      await _clearAvatar();
      return;
    }
    await _selectAndUploadAvatar(choice);
  }

  /// Galerij/camera → bytes → lokale validatie (JPG/PNG, ≤ 8 MB) →
  /// `POST /files` (`scope=avatars`) → `PATCH /auth/me` (`avatarRef`).
  /// De sessie wordt door [AuthService.patchMe] bijgewerkt; daarna terug
  /// naar instellingen (zelfde patroon als [_save]).
  Future<void> _selectAndUploadAvatar(AvatarSource source) async {
    List<int> bytes;
    try {
      final picked = await widget.pickAvatar(source);
      if (picked == null) return; // geannuleerd
      bytes = picked;
    } catch (_) {
      if (!mounted) return;
      AppSnackbar.showError(context,
          'De galerij of camera is niet beschikbaar op dit apparaat.');
      return;
    }

    setState(() => _avatarBusy = true);
    try {
      final contentType = FileService.validateAvatarBytes(bytes);
      final ref = await widget.files.uploadAvatar(
        bytes: bytes,
        filename: contentType == 'image/png' ? 'avatar.png' : 'avatar.jpg',
        contentType: contentType,
      );
      if (!mounted) return;
      await widget.auth.patchMe(avatarRef: ref);
      if (!mounted) return;
      Navigator.of(context).pop();
      AppSnackbar.showSuccess(context, 'Avatar bijgewerkt.');
    } on AvatarValidationException catch (e) {
      if (!mounted) return;
      AppSnackbar.showError(context, e.message);
    } on ApiException catch (e) {
      if (!mounted) return;
      AppSnackbar.showError(context, e.message);
    } catch (_) {
      if (!mounted) return;
      AppSnackbar.showError(
          context, 'De avatar kon niet worden bijgewerkt. Probeer het opnieuw.');
    } finally {
      if (mounted) setState(() => _avatarBusy = false);
    }
  }

  /// Bestaande avatar wissen: `PATCH /auth/me` (`avatarRef: ''`) en
  /// daarna — best effort — het oude bestand opruimen (`DELETE /files/…`).
  /// Een mislukte opruiming levert hooguit een verweesd bestand op.
  Future<void> _clearAvatar() async {
    final oldRef = widget.user.avatarRef;
    setState(() => _avatarBusy = true);
    try {
      await widget.auth.patchMe(avatarRef: '');
      if (oldRef != null && oldRef.isNotEmpty) {
        unawaited(widget.files.deleteAvatar(oldRef).catchError((_) {}));
      }
      if (!mounted) return;
      Navigator.of(context).pop();
      AppSnackbar.showSuccess(context, 'Avatar verwijderd.');
    } on ApiException catch (e) {
      if (!mounted) return;
      AppSnackbar.showError(context, e.message);
    } catch (_) {
      if (!mounted) return;
      AppSnackbar.showError(
          context, 'De avatar kon niet worden verwijderd. Probeer het opnieuw.');
    } finally {
      if (mounted) setState(() => _avatarBusy = false);
    }
  }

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

  Future<void> _pickBirthDate() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _birthDate ?? now,
      firstDate: DateTime(1900),
      lastDate: now,
      helpText: 'Kies de geboortedatum',
    );
    if (picked == null || !mounted) return;
    setState(() {
      _birthDate = picked;
      _birthDateCtrl.text = _formatDate(picked);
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

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final user = widget.user;

    return Scaffold(
      appBar: AppBar(title: const Text('Profiel')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          // ── Hoofd: avatar + account-context ─────────────────────────
          // Tik op de avatar → kiesdialoog (galerij/camera/wissen,
          // API.md §7). De afbeelding komt via [FileService.avatarBytes]
          // (tenant-gescopet, auth-header nodig); initialen = fallback.
          Center(
            child: Padding(
              padding: const EdgeInsets.only(top: 12, bottom: 4),
              child: Tooltip(
                message: 'Avatar wijzigen',
                child: InkWell(
                  borderRadius: BorderRadius.circular(40),
                  onTap: _avatarBusy ? null : _changeAvatar,
                  child: AppAvatar(
                    user: user,
                    size: 72,
                    avatarLoader: widget.files.avatarBytes,
                  ),
                ),
              ),
            ),
          ),
          Center(
            child: Text(
              'Tik om avatar te wijzigen',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.outline,
              ),
            ),
          ),
          const SizedBox(height: 16),

          // ── Identiteit ───────────────────────────────────────────────
          AppTextField(
            controller: _name,
            label: 'Naam',
            icon: Icons.person_outline,
            helper: 'Optioneel — wordt bijv. getoond bij "Maaltijd klaar" en in de app.',
            // Typen herbouwt de pagina NIET vanzelf (de TextEditingController
            // meldt alleen aan het eigen TextField) → zonder deze callback
            // blijft "Bewaren" op de oude diff staan ("Geen wijzigingen").
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: 16),
          // E-mail is read-only (API.md v0.1.13): het adres is de
          // login-identiteit en wijzigt alleen via de verificatie-flow
          // ("Wijzigen" → [EmailChangeDialog]: nieuw adres → code uit
          // de e-mail → bevestiging, waarna de sessie al bijgewerkt is).
          Row(
            children: [
              Expanded(
                child: AppTextField(
                  controller: _email,
                  label: 'E-mail',
                  icon: Icons.alternate_email,
                  readOnly: true,
                  helper:
                      'Wordt gebruikt voor inloggen en e-mails (uitnodigingen, reset). '
                      'Wijzigen verloopt via verificatie-e-mail.',
                ),
              ),
              const SizedBox(width: 8),
              TextButton(
                onPressed: _changeEmail,
                child: const Text('Wijzigen'),
              ),
            ],
          ),
          const SizedBox(height: 16),
          // Geboortedatum: optioneel; tap op het veld → native datepicker.
          // `onTap` op het veld zelf (niet een omringende InkWell: die
          // verliest de gesture-arena van het text field).
          Row(
            children: [
              Expanded(
                child: AppTextField(
                  controller: _birthDateCtrl,
                  label: 'Geboortedatum',
                  icon: Icons.cake_outlined,
                  readOnly: true,
                  onTap: _pickBirthDate,
                  hint: 'dd/mm/jjjj',
                ),
              ),
              const SizedBox(width: 8),
              TextButton(
                onPressed: _birthDateCtrl.text.isEmpty ? null : () {
                  setState(() {
                    _birthDate = null;
                    _birthDateCtrl.clear();
                  });
                },
                child: const Text('Wissen'),
              ),
            ],
          ),

          // ── Allergieën ───────────────────────────────────────────────
          const SizedBox(height: 28),
          Row(
            children: [
              Icon(Icons.health_and_safety, size: 18, color: theme.colorScheme.primary),
              const SizedBox(width: 8),
              Text(
                'Allergieën',
                style: theme.textTheme.titleSmall?.copyWith(
                  color: theme.colorScheme.primary,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Padding(
            padding: const EdgeInsets.only(left: 26),
            child: Text(
              'Worden meegenomen in recept-suggesties en waarschuwingen. '
              'Bij elke allergene staan voorbeelden in de kieslijst.',
              style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.outline),
            ),
          ),
          const SizedBox(height: 12),
          if (_allergens.isEmpty)
            Padding(
              padding: const EdgeInsets.only(left: 26),
              child: Text(
                'Geen allergenen geregistreerd.',
                style: theme.textTheme.bodyMedium,
              ),
            )
          else
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final id in _allergens)
                  Chip(
                    // Naam uit de masterlist (id → naam); onbekende id toont
                    // de slug zelf.
                    label: Text(_allergenNames[id] ?? id),
                    // Pictogram per EU-14-slug; onbekende slug → fallback-icoon.
                    avatar: AllergenIcon(slug: id),
                    onDeleted: () => _removeAllergen(id),
                  ),
              ],
            ),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: _openPicker,
            icon: const Icon(Icons.tune),
            label: const Text('Allergenen beheren'),
          ),

          // ── Te vermijden producten (v0.1.16) ────────────────────────
          const SizedBox(height: 28),
          Row(
            children: [
              Icon(Icons.no_meals_outlined, size: 18, color: theme.colorScheme.primary),
              const SizedBox(width: 8),
              Text(
                'Te vermijden producten',
                style: theme.textTheme.titleSmall?.copyWith(
                  color: theme.colorScheme.primary,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Padding(
            padding: const EdgeInsets.only(left: 26),
            child: Text(
              'Globale producten uit de catalogus die de app overal uit '
              'de weg moet houden (recept-suggesties, boodschappenlijst).',
              style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.outline),
            ),
          ),
          const SizedBox(height: 12),
          if (_avoidProducts.isEmpty)
            Padding(
              padding: const EdgeInsets.only(left: 26),
              child: Text(
                'Geen producten te vermijden.',
                style: theme.textTheme.bodyMedium,
              ),
            )
          else
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final id in _avoidProducts)
                  Chip(
                    // Naam uit de catalogus (id → naam); een onbekende id
                    // toont de id zelf (zie [_avoidNames]).
                    label: Text(_avoidNames[id] ?? id),
                    onDeleted: () => _removeAvoidProduct(id),
                  ),
              ],
            ),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: _openProductPicker,
            icon: const Icon(Icons.search_off),
            label: const Text('Producten beheren'),
          ),

          // ── Account verwijderen (v0.1.20) ────────────────────────────
          // Destructief → eigen sectie onderaan, rode knop, bevestiging.
          const SizedBox(height: 28),
          Row(
            children: [
              Icon(Icons.delete_forever_outlined,
                  size: 18, color: theme.colorScheme.error),
              const SizedBox(width: 8),
              Text(
                'Account',
                style: theme.textTheme.titleSmall?.copyWith(
                  color: theme.colorScheme.error,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Padding(
            padding: const EdgeInsets.only(left: 26),
            child: Text(
              'Account verwijderen beëindigt alle huishouden-deelnames, '
              'verwijdert huishoudens waarvan je het enige lid bent, en '
              'logt je op alle apparaten uit. Eigendoms overdragen bij '
              'huishoudens met andere leden gaat eerst.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.outline,
              ),
            ),
          ),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(
              foregroundColor: theme.colorScheme.error,
              side: BorderSide(color: theme.colorScheme.error),
            ),
            onPressed: _deleting ? null : _confirmDeleteAccount,
            icon: _deleting
                ? const SizedBox.square(
                    dimension: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.delete_outline),
            label: Text(_deleting ? 'Wordt verwijderd…' : 'Account verwijderen'),
          ),

          // ── API-fout (bv. 409 e-mail al in gebruik) ─────────────────
          if (_apiError != null) ...[
            const SizedBox(height: 20),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: theme.colorScheme.errorContainer,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                children: [
                  Icon(Icons.error_outline, color: theme.colorScheme.onErrorContainer),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      _apiError!,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: theme.colorScheme.onErrorContainer,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],

        ],
      ),
      // Vaste "Bewaren"-balk (niet mee-scrolbaar): het profiel is langer
      // dan het scherm op smalle apparaten en een save-actie hoort altijd
      // bereikbaar te zijn.
      bottomNavigationBar: SafeArea(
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

/// Product-implementatie van [ProfilePage.pickAvatar]: [ImagePicker]
/// (galerij of camera) → de afbeelding als bytes.
///
/// `maxWidth`/`imageQuality` houden de upload klein (AGENTS.md:
/// compressie ≤ 8 MB); de harde checks (JPG/PNG, 8 MB) staan in
/// [FileService.validateAvatarBytes]. `null` = gebruiker annuleerde.
Future<List<int>?> _imagePickerPickAvatar(AvatarSource source) async {
  final picked = await ImagePicker().pickImage(
    source: source == AvatarSource.gallery
        ? ImageSource.gallery
        : ImageSource.camera,
    maxWidth: 2048,
    imageQuality: 85,
  );
  if (picked == null) return null;
  return picked.readAsBytes();
}
