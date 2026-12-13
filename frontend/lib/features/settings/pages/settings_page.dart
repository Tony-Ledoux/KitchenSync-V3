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
import 'package:frontend/features/files/services/file_service.dart';
import 'package:frontend/features/settings/pages/profile_page.dart';
import 'package:frontend/features/settings/services/allergen_master_service.dart';

import '../widgets/change_password_dialog.dart';
import '../widgets/settings_section.dart';
import '../widgets/url_dialog.dart';

/// Instellingen-scherm — bereikbaar **vóór én na** aanmelden.
///
/// - **Verbinding** (altijd zichtbaar): backend-URL instellen en testen.
///   De URL wordt centraal bewaard in [ApiConfig] (de enige plek voor de
///   server-URL, conform AGENTS.md).
/// - Account / Huishouden / Sessie: alleen als er een sessie is
///   (user + huishoudens komen uit [AuthService.session], endpoints
///   `docs/API.md` §3).
class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key, required this.auth});

  /// Live sessietoestand (user + huishoudens + actief huishouden).
  final AuthService auth;

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  String _unit = 'metrisch';

  bool _checking = false;
  bool _checkOk = false;
  String? _checkMessage;

  bool _loggingOut = false;

  /// Avatar-opslag (API.md §7): uploaden, ophalen en verwijderen van
  /// avatar-bestanden — zowel hier (afbeelding tonen) als op het
  /// profielscherm (kies- én wijzigflow).
  late final FileService _files = FileService(widget.auth.api);

  void _notYet(String what) {
    AppSnackbar.showWarning(context, '"$what" komt in een volgend onderdeel.');
  }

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

  /// Al het sessiedata komt uit de [AuthService] (API.md §3) — dit scherm
  /// toont het, het bepaalt de navigatie niet (dat doet MyApp via SessionState).
  @override
  Widget build(BuildContext context) {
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

          // ── Huishoudens (alleen ingelogd) ─────────────────────────
          if (loggedIn)
            SettingsSection(
              title: 'Huishoudens',
              children: [
                for (final h in allHouseholds) ...[
                  SettingsTile(
                    icon: Icons.home_outlined,
                    label: h.name,
                    subtitle: 'Jouw rol: ${h.role.label}',
                    value: h.isCurrent ? 'actief' : null,
                    trailing: h.isCurrent
                        ? const Icon(Icons.check_circle, size: 18)
                        : null,
                    onTap: h.isCurrent
                        ? null
                        : () => _switchHousehold(h),
                  ),
                  const Divider(height: 1, indent: 16),
                ],
                SettingsTile(
                  icon: Icons.groups_outlined,
                  label: 'Leden beheren',
                  subtitle: 'Uitnodigen, rollen en verwijderen',
                  onTap: () => _notYet('Leden beheren'),
                ),
                const Divider(height: 1, indent: 16),
                SettingsTile(
                  icon: Icons.cake_outlined,
                  label: 'Kindprofielen',
                  subtitle: 'Profielen zonder login, voor aanwezigheid en allergenen',
                  onTap: () => _notYet('Kindprofielen'),
                ),
              ],
            ),

          // ── Voorkeuren ────────────────────────────────────────────
          SettingsSection(
            title: 'Voorkeuren',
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
                icon: Icons.straighten,
                label: 'Eenheden',
                value: _unit == 'metrisch' ? 'metrisch' : 'imperiaal',
                onTap: () =>
                    setState(() => _unit = _unit == 'metrisch' ? 'imperiaal' : 'metrisch'),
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

          const SizedBox(height: 24),
          Center(
            child: Text(
              'KitchenSync v0.1.0',
              style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.outline),
            ),
          ),
        ],
      ),
    );
  }
}
