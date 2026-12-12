import 'dart:async';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import '../data/api_config.dart';
import '../data/api_exception.dart';
import '../data/app_theme.dart';
import '../models/user.dart';
import '../services/auth_service.dart';
import '../widgets/app_avatar.dart';
import '../widgets/app_text_field.dart';
import '../widgets/settings_section.dart';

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

  void _notYet(String what) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text('"$what" komt in een volgend onderdeel.'),
          behavior: SnackBarBehavior.floating,
        ),
      );
  }

  Future<void> _editServerUrl() async {
    final saved = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => _UrlDialog(initial: ApiConfig.baseUrl),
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
    final messenger = ScaffoldMessenger.of(context);
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => _ChangePasswordDialog(auth: widget.auth),
    );
    if (ok != true || !mounted) return;
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        const SnackBar(
          content: Text('Wachtwoord gewijzigd.'),
          behavior: SnackBarBehavior.floating,
        ),
      );
  }

  Future<void> _logout() async {
    setState(() => _loggingOut = true);
    try {
      await widget.auth.logout();
      // Sessie is gewist — MyApp navigeert via SessionState terug naar login.
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _loggingOut = false);
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text('Uitloggen mislukte: ${e.message}'),
            behavior: SnackBarBehavior.floating,
          ),
        );
    } catch (_) {
      if (!mounted) return;
      setState(() => _loggingOut = false);
    }
  }

  /// `POST /auth/switch` (API.md §3): nieuwe token-pair voor het gekozen
  /// huishouden — de sessie update en de app toont het nieuwe context.
  Future<void> _switchHousehold(Household household) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      await widget.auth.switchHousehold(household.id);
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text('Huishouden gewisseld naar "${household.name}".'),
            behavior: SnackBarBehavior.floating,
          ),
        );
    } on ApiException catch (e) {
      if (!mounted) return;
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text('Wisselen mislukte: ${e.message}'),
            behavior: SnackBarBehavior.floating,
          ),
        );
    } catch (_) {
      if (!mounted) return;
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(
            content: Text('Wisselen mislukte. Probeer het opnieuw.'),
            behavior: SnackBarBehavior.floating,
          ),
        );
    }
  }

  /// Al het sessiedata komt uit de [AuthService] (API.md §3) — dit scherm
  /// toont het, het bepaalt de navigatie niet (dat doet MyApp via SessionState).
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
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
                    AppAvatar(user: user, size: 72),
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
                  subtitle: 'Naam, e-mail en eigen allergenen',
                  onTap: () => _notYet('Profiel bewerken'),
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
              SettingsTile(
                icon: AppTheme.mode == ThemeMode.dark
                    ? Icons.dark_mode_outlined
                    : Icons.light_mode_outlined,
                label: 'Donkere modus',
                value: AppTheme.mode == ThemeMode.dark ? 'aan' : 'uit',
                trailing: Switch(
                  value: AppTheme.mode == ThemeMode.dark,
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

/// Diaalok om het wachtwoord te wijzigen (API.md §3: `POST /auth/me/password`):
/// oud + nieuw + bevestigd, lokale validatie, API-fout in de dialoog tonen.
/// Sluit na succes; de roepende pagina toont de bevestiging.
class _ChangePasswordDialog extends StatefulWidget {
  const _ChangePasswordDialog({required this.auth});

  final AuthService auth;

  @override
  State<_ChangePasswordDialog> createState() => _ChangePasswordDialogState();
}

class _ChangePasswordDialogState extends State<_ChangePasswordDialog> {
  final _oldController = TextEditingController();
  final _newController = TextEditingController();
  final _confirmController = TextEditingController();

  bool _obscureNew = true;
  bool _working = false;
  String? _oldError;
  String? _newError;
  String? _confirmError;
  String? _formError;

  @override
  void dispose() {
    _oldController.dispose();
    _newController.dispose();
    _confirmController.dispose();
    super.dispose();
  }

  String? _validateOld(String value) {
    if (value.isEmpty) return 'Het oude wachtwoord is verplicht.';
    return null;
  }

  String? _validateNew(String value) {
    if (value.isEmpty) return 'Het nieuwe wachtwoord is verplicht.';
    if (value.length < 8) return 'Minimaal 8 tekens.';
    // Zinloze wijziging blokkeren (ook in de backend, API.md §3):
    // nieuw = oud is geen wijziging.
    if (value == _oldController.text) {
      return 'Moet verschillen van het huidige wachtwoord.';
    }
    return null;
  }

  String? _validateConfirm(String value) {
    if (value.isEmpty) return 'Bevestig het nieuwe wachtwoord.';
    if (value != _newController.text) return 'Wachtwoorden komen niet overeen.';
    return null;
  }

  Future<void> _submit() async {
    final errors = <String?>[
      _validateOld(_oldController.text),
      _validateNew(_newController.text),
      _validateConfirm(_confirmController.text),
    ];
    if (errors.any((e) => e != null)) {
      setState(() {
        _oldError = errors[0];
        _newError = errors[1];
        _confirmError = errors[2];
        _formError = null;
      });
      return;
    }

    setState(() {
      _formError = null;
      _working = true;
    });
    try {
      await widget.auth.changePassword(_oldController.text, _newController.text);
      if (!mounted) return;
      // Succes (204): sluit, bevestiging komt van de roepende pagina.
      Navigator.of(context).pop(true);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _formError = e.message;
        _working = false;
      });
    } on NetworkException {
      if (!mounted) return;
      setState(() {
        _formError = 'Gateway niet bereikbaar — check de server-URL.';
        _working = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _formError = 'Iets ging mis. Probeer het opnieuw.';
        _working = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Wachtwoord wijzigen'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AppTextField(
              controller: _oldController,
              label: 'Huidig wachtwoord',
              icon: Icons.lock_outline,
              obscure: true,
              error: _oldError,
              onChanged: (value) {
                if (_oldError != null) setState(() => _oldError = null);
              },
            ),
            const SizedBox(height: 16),
            AppTextField(
              controller: _newController,
              label: 'Nieuw wachtwoord',
              icon: Icons.lock_reset,
              obscure: _obscureNew,
              suffixIcon: _obscureNew
                  ? Icons.visibility_outlined
                  : Icons.visibility_off_outlined,
              onSuffixIconTap: () => setState(() => _obscureNew = !_obscureNew),
              error: _newError,
              onChanged: (value) {
                if (_newError != null) setState(() => _newError = null);
              },
            ),
            const SizedBox(height: 16),
            AppTextField(
              controller: _confirmController,
              label: 'Nieuw wachtwoord (bevestiging)',
              icon: Icons.lock_reset,
              obscure: true,
              error: _confirmError,
              onSubmitted: (_) => _submit(),
              onChanged: (value) {
                if (_confirmError != null) setState(() => _confirmError = null);
              },
            ),
            if (_formError != null) ...[
              const SizedBox(height: 16),
              Row(
                children: [
                  Icon(Icons.error_outline,
                      size: 18, color: Theme.of(context).colorScheme.error),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      _formError!,
                      style: TextStyle(color: Theme.of(context).colorScheme.error),
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _working ? null : () => Navigator.of(context).pop(false),
          child: const Text('Annuleren'),
        ),
        FilledButton.icon(
          onPressed: _working ? null : _submit,
          icon: _working
              ? const SizedBox.square(
                  dimension: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.check),
          label: const Text('Wijzigen'),
        ),
      ],
    );
  }
}

/// Diaalok om de gateway-URL te wijzigen: veld, live-validatie,
/// "Opslaan" (schrijft naar [ApiConfig] + [SharedPreferencesAsync]).
class _UrlDialog extends StatefulWidget {
  const _UrlDialog({required this.initial});

  final String initial;

  @override
  State<_UrlDialog> createState() => _UrlDialogState();
}

class _UrlDialogState extends State<_UrlDialog> {
  late final TextEditingController _controller = TextEditingController(text: widget.initial);
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  String? _validate(String? value) {
    if (!ApiConfig.isValidBaseUrl(value ?? '')) {
      return 'Voer een geldige URL in, bijv. http://localhost:8080';
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AlertDialog(
      title: const Text('Server-URL (gateway)'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Alle requests gaan via deze gateway. Lokaal default: '
            '${ApiConfig.defaultBaseUrl}',
            style: theme.textTheme.bodySmall,
          ),
          const SizedBox(height: 16),
          AppTextField(
            controller: _controller,
            label: 'Gateway-URL',
            icon: Icons.link,
            keyboardType: TextInputType.url,
            helper: 'Bijv. http://192.168.1.50:8080 of de tunnel-URL',
            error: _error,
            onChanged: (value) {
              if (_error != null) setState(() => _error = _validate(value));
            },
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('Annuleren'),
        ),
        FilledButton(
          onPressed: () {
            final error = _validate(_controller.text);
            if (error != null) {
              setState(() => _error = error);
              return;
            }
            ApiConfig.setBaseUrl(_controller.text);
            Navigator.of(context).pop(true);
          },
          child: const Text('Opslaan'),
        ),
      ],
    );
  }
}
