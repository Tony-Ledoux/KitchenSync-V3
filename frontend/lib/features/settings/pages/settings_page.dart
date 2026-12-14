import 'dart:async';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import 'package:frontend/core/data/api_config.dart';
import 'package:frontend/core/data/api_exception.dart';
import 'package:frontend/core/data/app_theme.dart';
import 'package:frontend/core/widgets/app_snackbar.dart';
import 'package:frontend/features/auth/models/user.dart';
import 'package:frontend/features/auth/services/auth_service.dart';
import 'package:frontend/features/auth/widgets/app_avatar.dart';
import 'package:frontend/features/ai/pages/ai_settings_page.dart';
import 'package:frontend/features/files/services/file_service.dart';
import 'package:frontend/features/settings/pages/child_profiles_page.dart';
import 'package:frontend/features/settings/pages/members_page.dart';
import 'package:frontend/features/settings/pages/profile_page.dart';
import 'package:frontend/features/settings/pages/storage_locations_page.dart';
import 'package:frontend/features/settings/services/allergen_master_service.dart';
import 'package:frontend/features/settings/services/household_service.dart';
import 'package:frontend/features/settings/services/product_catalog_service.dart';

import '../widgets/accept_invitation_dialog.dart';
import '../widgets/change_password_dialog.dart';
import '../widgets/create_household_dialog.dart';
import '../widgets/settings_section.dart';
import '../widgets/url_dialog.dart';

/// Instellingen-scherm — bereikbaar **vóór én na** aanmelden.
///
/// - **Verbinding** (altijd zichtbaar): backend-URL instellen en testen.
///   De URL wordt centraal bewaard in [ApiConfig] (de enige plek voor de
///   server-URL, conform AGENTS.md).
/// - Account / Sessie: alleen als er een sessie is (user uit
///   [AuthService.session], endpoints `docs/API.md` §3).
/// - **Huishoudens** (een boom per huishouden): het **actieve**
///   huishouden staat uitgeklapt met de huishoudensspecifieke instellingen
///   (kindprofielen, uitnodigingen, opslaglocaties — die horen bij het
///   huishouden, niet bij het account); inactieve huishoudens staan
///   dichtgeklapt (tik = activeren via `POST /auth/switch`) plus
///   "Nieuw huishouden aanmaken" (`POST /auth/households`).
class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key, required this.auth});

  /// Live sessietoestand (user + huishoudens + actief huishouden).
  final AuthService auth;

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  bool _checking = false;
  bool _checkOk = false;
  String? _checkMessage;

  bool _loggingOut = false;
  bool _deletingHousehold = false;

  /// Avatar-opslag (API.md §7): uploaden, ophalen en verwijderen van
  /// avatar-bestanden — zowel hier (afbeelding tonen) als op het
  /// profielscherm (kies- én wijzigflow).
  late final FileService _files = FileService(widget.auth.api);

  /// `DELETE /auth/households/{id}` (API.md §3, OWNER) — cascade-delete
  /// van het actieve huishouden en al zijn data.
  late final HouseholdService _households = HouseholdService(widget.auth.api);

  Future<void> _editServerUrl() async {
    final saved = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => UrlDialog(initial: ApiConfig.baseUrl),
    );
    if (saved == true && mounted) setState(() {});
  }

  Future<void> _testConnection() async {
    setState(() {
      _checking = true;
      _checkMessage = null;
    });

    // `GET {baseUrl}/actuator/health` — de gateway exposeert `health`
    // (zie `application.yml` → management.endpoints.web.exposure.include).
    String message;
    bool ok;
    try {
      final response = await http
          .get(ApiConfig.uriFor('/actuator/health'))
          .timeout(const Duration(seconds: 5));
      ok = response.statusCode == 200;
      message = ok
          ? 'Gateway bereikbaar.'
          : 'HTTP ${response.statusCode} — gateway reageert niet zoals verwacht.';
    } on TimeoutException {
      ok = false;
      message = 'Timeout — gateway reageert niet op ${ApiConfig.baseUrl}.';
    } catch (e) {
      ok = false;
      message = 'Onbereikbaar (${e.runtimeType}). Draait de stack? (infra/docker compose up)';
    }

    if (!mounted) return;
    setState(() {
      _checking = false;
      _checkOk = ok;
      _checkMessage = message;
    });
  }

  /// `GET/POST/PATCH/DELETE /auth/households/{id}/children` (API.md §3,
  /// v0.1.1): kindprofielen van het **actieve** huishouden — het scherm
  /// zelf werkt met het actieve huishouden uit de sessie (tenant-context
  /// komt uit de gateway-headers, niet uit de body — AGENTS.md).
  Future<void> _openChildProfiles() async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ChildProfilesPage(auth: widget.auth),
      ),
    );
  }

  /// `…/members` + `…/invitations` (API.md §3, v0.1.1): leden,
  /// uitnodigingen en owner-management van het **actieve** huishouden.
  Future<void> _openMembers() async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => MembersPage(auth: widget.auth),
      ),
    );
  }

  /// `/ai/settings` + `/ai/models` (API.md §8, v0.1.21): de AI-instelling
  /// (LLM-base-URL, API-key, model) van het **actieve** huishouden.
  /// OWNER beheert, MEMBER kijkt (read-only) — de rol komt uit de sessie
  /// en de backend bevestigt haar (API.md §8).
  Future<void> _openAiSettings() async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => AiSettingsPage(auth: widget.auth),
      ),
    );
  }

  /// `/stock/locations` (API.md §6, stock-service): de opslaglocaties
  /// (ijskast, vriezer, kast, …) van het **actieve** huishouden.
  Future<void> _openStorageLocations() async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => StorageLocationsPage(auth: widget.auth),
      ),
    );
  }

  /// `PATCH /auth/me` (API.md §3): naam/e-mail/geboortedatum/allergenen wijzigen.
  /// Opent het profielscherm; na "Bewaren" is de sessie bijgewerkt en
  /// herbouwt dit scherm via de [SessionState].
  Future<void> _editProfile() async {
    final user = widget.auth.session.result?.user;
    if (user == null) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ProfilePage(
          auth: widget.auth,
          user: user,
          allergens: AllergenMasterService(widget.auth.api),
          products: ProductCatalogService(widget.auth.api),
          files: _files,
        ),
      ),
    );
  }

  void _confirmLogout() {
    final dialogContext = context;
    showDialog<void>(
      context: dialogContext,
      builder: (dialogCtx) => AlertDialog(
        title: const Text('Uitloggen?'),
        content: const Text(
            'Je refresh-sessie wordt voor dit huishouden ingetrokken. Je kunt gerust weer inloggen.'),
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
              _logout();
            },
            child: const Text('Uitloggen'),
          ),
        ],
      ),
    );
  }

  /// "Over de app": versie en korte omschrijving — altijd bereikbaar,
  /// ook vóór aanmelden (de app is dan ook niet meer dan verbinding
  /// en weergave).
  void _showAbout() {
    showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('KitchenSync'),
        content: const Text(
            'KitchenSync v0.1.0\n'
            'De keukenmaat voor het gezamenlijke huishouden: recepten, '
            'voorraad en profielen — gedeeld over alle leden via '
            'de lokale gateway.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Sluiten'),
          ),
        ],
      ),
    );
  }

  /// `POST /auth/me/password` (API.md §3): dialoog met oud/nieuw/herhaal,
  /// lokale validatie (min. 8 tekens, overeenkomst), API-fout (bv. 401
  /// "Het oude wachtwoord is onjuist.") direct in de dialoog tonen.
  Future<void> _changePassword() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => ChangePasswordDialog(auth: widget.auth),
    );
    if (ok != true || !mounted) return;
    AppSnackbar.showSuccess(context, 'Wachtwoord gewijzigd.');
  }

  Future<void> _logout() async {
    setState(() => _loggingOut = true);
    try {
      await widget.auth.logout();
      // Sessie is gewist — MyApp navigeert via SessionState terug naar login;
      // de snackbar is app-breed (ScaffoldMessenger) en blijft dus zichtbaar.
      if (!mounted) return;
      AppSnackbar.showSuccess(context, 'Succesvol afgemeld.');
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _loggingOut = false);
      AppSnackbar.showError(context, 'Uitloggen mislukte: ${e.message}');
    } catch (_) {
      if (!mounted) return;
      setState(() => _loggingOut = false);
      AppSnackbar.showError(context, 'Uitloggen mislukte. Probeer het opnieuw.');
    }
  }

  /// `POST /auth/households` (API.md §3 v0.1.3): nieuw huishouden; retour =
  /// login-payload met tokens voor het nieuwe huishouden (aanmaker = OWNER).
  /// De dialoog doet de call en toont API-fouten; na succes is de sessie al
  /// aangevuld (het nieuwe huishouden is actief) en toont dit scherm dat.
  Future<void> _createHousehold() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => CreateHouseholdDialog(auth: widget.auth),
    );
    if (ok != true || !mounted) return;
    final current = widget.auth.session.currentHousehold;
    AppSnackbar.showSuccess(
        context, 'Huishouden${current == null ? '' : ' "${current.name}"'} aangemaakt — je bent er nu OWNER van.');
  }

  /// `POST /auth/invitations/accept` (API.md §3, v0.1.17): uitnodiging
  /// accepteren met de **6-cijferige code + het e-mailadres** waar de
  /// uitnodiging naar is gestuurd. De acceptatie is geauthenticeerd: de
  /// **ingelogde** gebruiker wordt als MEMBER aan het uitgenodigde
  /// huishouden toegevoegd — de server maakt géén account aan. De dialoog
  /// toont API-fouten (bv. code hoort niet tot dat adres → `404`); na
  /// succes is de sessie aangevuld (het uitgenodigde huishouden is actief).
  Future<void> _acceptInvitation() async {
    final user = widget.auth.session.result?.user;
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AcceptInvitationDialog(
        auth: widget.auth,
        initialEmail: user?.email,
      ),
    );
    if (ok != true || !mounted) return;
    final current = widget.auth.session.currentHousehold;
    AppSnackbar.showSuccess(
        context,
        'Uitnodiging geaccepteerd'
        '${current == null ? '' : ' — "${current.name}" is actief.'}');
  }

  /// `POST /auth/switch` (API.md §3): nieuwe token-pair voor het gekozen
  /// huishouden — de sessie update en de app toont het nieuwe context.
  Future<void> _switchHousehold(Household household) async {
    try {
      await widget.auth.switchHousehold(household.id);
      if (!mounted) return;
      AppSnackbar.showSuccess(
          context, 'Huishouden gewisseld naar "${household.name}".');
    } on ApiException catch (e) {
      if (!mounted) return;
      AppSnackbar.showError(context, 'Wisselen mislukte: ${e.message}');
    } catch (_) {
      if (!mounted) return;
      AppSnackbar.showError(context, 'Wisselen mislukte. Probeer het opnieuw.');
    }
  }

  /// `DELETE /auth/households/{id}` (API.md §3, OWNER): bevestigingsdialoog
  /// vóór de cascade-delete van het actieve huishouden en al zijn data.
  Future<void> _confirmDeleteHousehold() async {
    final active = widget.auth.session.currentHousehold;
    if (active == null) return;
    final dialogContext = context;
    await showDialog<void>(
      context: dialogContext,
      builder: (dialogCtx) => AlertDialog(
        title: const Text('Huishouden verwijderen?'),
        content: Text(
            '"${active.name}" en al zijn data (recepten, voorraad, '
            'kindprofielen, uitnodigingen, …) worden onomkeerbaar '
            'verwijderd.'),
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
              _deleteHousehold(active);
            },
            child: const Text('Verwijderen'),
          ),
        ],
      ),
    );
  }

  /// De daadwerkelijke delete-flow (na bevestiging):
  /// 1. `DELETE /auth/households/{id}` (OWNER; cascade, contract §3);
  /// 2. nog huishoudens over → **eerstvolgende** uit de lijst activeren
  ///    (`POST /auth/switch` → nieuwe tokens, sessie aangevuld);
  /// 3. géén huishoudens meer → sessie valt terug op de setup-toestand:
  ///    actief huishouden = `null` (geen householdId in de context) en
  ///    [MyApp] toont het setup-scherm (aanmaken / uitnodiging accepteren).
  Future<void> _deleteHousehold(Household active) async {
    setState(() => _deletingHousehold = true);
    try {
      await _households.deleteHousehold(active.id);

      final remaining = (widget.auth.session.result?.households ?? const [])
          .where((h) => h.id != active.id)
          .toList();
      if (remaining.isNotEmpty) {
        final next = remaining.first;
        await widget.auth.switchHousehold(next.id);
        if (!mounted) return;
        AppSnackbar.showSuccess(context,
            'Huishouden "${active.name}" verwijderd. Gewisseld naar "${next.name}".');
        return;
      }

      // Geen huishoudens meer: actief huishouden wordt `null`
      // (setup-sessie; MyApp routeert via SessionState).
      final user = widget.auth.session.result?.user;
      if (user != null) {
        widget.auth.session
            .apply(LoginResult(user: user, households: const []));
      }
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _deletingHousehold = false);
      AppSnackbar.showError(context, 'Verwijderen mislukte: ${e.message}');
    } catch (_) {
      if (!mounted) return;
      setState(() => _deletingHousehold = false);
      AppSnackbar.showError(context, 'Verwijderen mislukte. Probeer het opnieuw.');
    }
  }

  /// Al het sessiedata komt uit de [AuthService] (API.md §3) — dit scherm
  /// toont het, het bepaalt de navigatie niet (dat doet MyApp via SessionState).
  ///
  /// De [ListenableBuilder] herbouwt de pagina bij **elke** sessiewissel
  /// (login/uitloggen/wisselen/aanmaken/uitnodiging accepteren): deze pagina
  /// staat op een eigen route en zou anders stalle huishoudens tonen.
  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: widget.auth.session,
        builder: (context, _) => _buildContent(),
      );

  Widget _buildContent() {
    final theme = Theme.of(context);
    // De toggle toont de **effectieve** donker/licht-status, niet de opgeslagen
    // modus: in systeemmodus hangt die af van het OS-brightness. Zo toont de
    // schakelaar "aan" ook bij AppTheme.system + systeem in dark mode.
    // `platformBrightnessOf` registreert een dependency → herbouwt bij
    // systeemwissel terwijl de app openstaat.
    final isDark = switch (AppTheme.mode) {
      ThemeMode.dark => true,
      ThemeMode.light => false,
      ThemeMode.system =>
          MediaQuery.platformBrightnessOf(context) == Brightness.dark,
    };
    final session = widget.auth.session;
    final result = session.result;
    final user = result?.user;
    final loggedIn = user != null;
    final allHouseholds = result?.households ?? const <Household>[];

    return Scaffold(
      appBar: AppBar(
        title: Text(loggedIn ? 'Instellingen' : 'Instellingen · Verbinding'),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          // ── Profiel (alleen ingelogd) ──────────────────────────────
          if (loggedIn)
            Center(
              child: Padding(
                padding: const EdgeInsets.only(top: 16, bottom: 8),
                child: Column(
                  children: [
                    AppAvatar(
                      user: user,
                      size: 72,
                      avatarLoader: _files.avatarBytes,
                    ),
                    const SizedBox(height: 12),
                    Text(user.displayName, style: theme.textTheme.titleLarge),
                    const SizedBox(height: 2),
                    Text(user.email, style: theme.textTheme.bodySmall),
                  ],
                ),
              ),
            ),

          // ── Verbinding (altijd zichtbaar) ─────────────────────────
          SettingsSection(
            title: 'Verbinding',
            children: [
              const Divider(height: 1, indent: 16),
              SettingsTile(
                icon: Icons.dns_outlined,
                label: 'Server-URL (gateway)',
                subtitle: 'Alles loopt via de gateway — geen losse service-URLs',
                value: ApiConfig.baseUrl,
                onTap: _editServerUrl,
              ),
              const Divider(height: 1, indent: 16),
              SettingsTile(
                icon: _checking
                    ? Icons.hourglass_top
                    : (_checkOk ? Icons.check_circle_outline : Icons.wifi_tethering),
                label: 'Verbinding testen',
                subtitle: _checkMessage ?? 'Pingt GET /actuator/health op de gateway',
                trailing: _checking
                    ? const SizedBox.square(
                        dimension: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : null,
                onTap: _checking ? null : _testConnection,
              ),
            ],
          ),

          // ── Account (alleen ingelogd) ─────────────────────────────
          if (loggedIn)
            SettingsSection(
              title: 'Account',
              children: [
                const Divider(height: 1, indent: 16),
                SettingsTile(
                  icon: Icons.person_outline,
                  label: 'Profiel bewerken',
                  subtitle: 'Naam, e-mail, geboortedatum en eigen allergenen',
                  onTap: _editProfile,
                ),
                const Divider(height: 1, indent: 16),
                SettingsTile(
                  icon: Icons.password,
                  label: 'Wachtwoord wijzigen',
                  subtitle: 'Oud, nieuw en bevestigd — min. 8 tekens',
                  onTap: _changePassword,
                ),
              ],
            ),

          // ── Huishoudens (alleen ingelogd): switch + nieuw aanmaken ──
          if (loggedIn)
            SettingsSection(
              title: 'Huishoudens',
              children: [
                for (final h in allHouseholds) ...[
                  if (h.isCurrent) ...[
                    // Boomknoop: actief huishouden (uitgeklapt).
                    Padding(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 16, vertical: 12),
                      child: Row(
                        children: [
                          Icon(Icons.home,
                              size: 22, color: theme.colorScheme.primary),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  h.name,
                                  style: theme.textTheme.bodyMedium
                                      ?.copyWith(fontWeight: FontWeight.w600),
                                ),
                                const SizedBox(height: 1),
                                Text(
                                  'Jouw rol: ${h.role.label} · actief',
                                  style: theme.textTheme.bodySmall,
                                ),
                              ],
                            ),
                          ),
                          const Icon(Icons.expand_more, size: 18),
                        ],
                      ),
                    ),
                    const Divider(height: 1, indent: 16),
                    // Sub-items — alleen onder het actieve huishouden.
                    Padding(
                      padding: const EdgeInsets.only(left: 28),
                      child: SettingsTile(
                        icon: Icons.cake_outlined,
                        label: 'Kindprofielen',
                        subtitle:
                            'Profielen zonder login, voor aanwezigheid en allergenen',
                        onTap: _openChildProfiles,
                      ),
                    ),
                    const Divider(height: 1, indent: 16),
                    Padding(
                      padding: const EdgeInsets.only(left: 28),
                      child: SettingsTile(
                        icon: Icons.groups_outlined,
                        label: 'Uitnodigingen',
                        subtitle: 'Leden uitnodigen, rollen en verwijderen',
                        onTap: _openMembers,
                      ),
                    ),
                    const Divider(height: 1, indent: 16),
                    Padding(
                      padding: const EdgeInsets.only(left: 28),
                      child: SettingsTile(
                        icon: Icons.inventory_2_outlined,
                        label: 'Opslaglocaties',
                        subtitle: 'IJskast, vriezer, kasten, …',
                        onTap: _openStorageLocations,
                      ),
                    ),
                    const Divider(height: 1, indent: 16),
                    Padding(
                      padding: const EdgeInsets.only(left: 28),
                      child: SettingsTile(
                        icon: Icons.auto_awesome,
                        label: 'AI-instellingen',
                        subtitle: h.role == HouseholdRole.owner
                            ? 'LLM-URL, API-key en model voor dit huishouden'
                            : 'AI ingesteld door de eigenaar — instelling bekijken',
                        onTap: _openAiSettings,
                      ),
                    ),
                    if (h.role == HouseholdRole.owner) ...[
                      // Verwijderen = OWNER-actie (API.md §3: `DELETE
                      // /auth/households/{id}`, cascade) — liddes zien de
                      // knop niet.
                      const Divider(height: 1, indent: 16),
                      Padding(
                        padding: const EdgeInsets.only(left: 28),
                        child: SettingsTile(
                          icon: Icons.delete_sweep_outlined,
                          label: 'Verwijder huishouden',
                          subtitle: _deletingHousehold
                              ? 'Wordt verwijderd…'
                              : 'Huishouden en al zijn data onomkeerbaar verwijderen',
                          danger: true,
                          trailing: _deletingHousehold
                              ? const SizedBox.square(
                                  dimension: 18,
                                  child: CircularProgressIndicator(strokeWidth: 2),
                                )
                              : null,
                          onTap: _deletingHousehold
                              ? null
                              : _confirmDeleteHousehold,
                        ),
                      ),
                      const Divider(height: 1, indent: 16),
                    ],
                  ] else ...[
                    // Boomknoop: inactief huishouden (dichtgeklapt —
                    // tik = activeren via `POST /auth/switch`).
                    SettingsTile(
                      icon: Icons.home_outlined,
                      label: h.name,
                      subtitle:
                          'Jouw rol: ${h.role.label} — tik om te activeren',
                      onTap: () => _switchHousehold(h),
                    ),
                    const Divider(height: 1, indent: 16),
                  ],
                ],
                SettingsTile(
                  icon: Icons.add_home_outlined,
                  label: 'Nieuw huishouden aanmaken',
                  subtitle: 'Aanmaker wordt OWNER — je wisselt er direct naar over',
                  onTap: _createHousehold,
                ),
                const Divider(height: 1, indent: 16),
                SettingsTile(
                  icon: Icons.mark_email_read_outlined,
                  label: 'Ik heb een uitnodiging',
                  subtitle:
                      '6-cijferige code + e-mailadres uit de uitnodigings-e-mail — '
                      'je komt als lid in het uitgenodigde huishouden',
                  onTap: _acceptInvitation,
                ),
              ],
            ),

          // Huishoudenspecifieke settings: kindprofielen en uitnodigingen
          // horen bij het huishouden (API.md §3: `/auth/households/{id}/…`),
          // niet bij het account — dus in een eigen sectie, gekoppeld aan
          // het actieve huishouden.
          // ── Algemeen (altijd zichtbaar, ook vóór aanmelden) ───────
          SettingsSection(
            title: 'Algemeen',
            children: [
              // Thememodus komt uit [AppTheme] (centraal, lokaal bewaard) —
              // MyApp bouwt het hele app-thema opnieuw via AppTheme.notifier.
              // De toestand is de effectieve `isDark` (zie build()), zodat
              // systeemmodus + donker OS correct "aan" toont.
              SettingsTile(
                icon: isDark
                    ? Icons.dark_mode_outlined
                    : Icons.light_mode_outlined,
                label: 'Donkere modus',
                value: isDark ? 'aan' : 'uit',
                trailing: Switch(
                  value: isDark,
                  onChanged: (value) =>
                      AppTheme.setMode(value ? ThemeMode.dark : ThemeMode.light),
                ),
              ),
              const Divider(height: 1, indent: 16),
              SettingsTile(
                icon: Icons.info_outline,
                label: 'Over de app',
                subtitle: 'Versie en korte omschrijving',
                onTap: _showAbout,
              ),
            ],
          ),

          // ── Sessie (alleen ingelogd) ──────────────────────────────
          if (loggedIn)
            SettingsSection(
              title: 'Sessie',
              children: [
                SettingsTile(
                  icon: Icons.logout,
                  label: 'Uitloggen',
                  subtitle: _loggingOut
                      ? 'Sessie wordt beëindigd…'
                      : 'Intrekt de refresh-sessie en verwijdert de tokens',
                  danger: true,
                  trailing: _loggingOut
                      ? const SizedBox.square(
                          dimension: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : null,
                  onTap: _loggingOut ? null : _confirmLogout,
                ),
              ],
            ),

        ],
      ),
    );
  }
}
