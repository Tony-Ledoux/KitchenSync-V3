import 'dart:async';

import 'package:flutter/material.dart';

import 'package:frontend/core/data/api_exception.dart';
import 'package:frontend/core/widgets/app_button.dart';
import 'package:frontend/core/widgets/app_shell.dart';
import 'package:frontend/core/widgets/app_snackbar.dart';
import 'package:frontend/core/widgets/error_box.dart';
import 'package:frontend/features/settings/pages/settings_page.dart';

import '../services/auth_service.dart';

/// E-mailwijziging bevestigen (API.md §3, v0.1.13).
///
/// De machtiging ([initialToken]) is reeds verkregen en wordt **niet**
/// getoond — de gebruiker is hier via één van twee paden beland:
///
/// - **Deep link**: de verificatielink uit de e-mail opent de app met
///   de token; het scherm verifieert die eerst (read-only statuscheck)
///   en toont daarna de bevestigingsknop.
/// - **Code + e-mailadres**: de profieldialoog heeft de 6-cijferige code
///   gecontroleerd (`POST /auth/email-change/verify-code`) en de server
///   een token gemit — dezelfde machtigingsvorm, zelfde bevestiging.
///
/// Een al-gebruikte of verlopen token toont de fout **vóór** bevestiging.
/// Na succes is de wijziging doorgevoerd en zijn <b>alle</b>
/// refresh-sessies ingetroken (de e-mail is de login-identiteit); de
/// [AuthService] heeft de actieve sessie al met de nieuwe user
/// bijgewerkt ([AuthService.confirmEmailChange]).
class EmailChangePage extends StatefulWidget {
  const EmailChangePage({
    super.key,
    required this.auth,
    required this.initialToken,
    required this.onDone,
  });

  final AuthService auth;

  /// De bevestigingstoken (deep link `…/verify-email/{token}`, of de
  /// gemitte token na de code-check) — intern vastgehouden, wordt op
  /// het scherm níet getoond.
  final String initialToken;

  /// Wordt aangeroepen na succes óf annuleren (de app valt terug op de
  /// normale routing).
  final VoidCallback onDone;

  @override
  State<EmailChangePage> createState() => _EmailChangePageState();
}

class _EmailChangePageState extends State<EmailChangePage> {
  bool _submitting = false;
  String? _formError;

  /// Token-status (API.md v0.1.13): `204` = geldig. Ongeldig (404/410/409)
  /// → bevestigingsknop verborgen: géén actie vóórdat de link geldig is.
  bool _checkingToken = false;
  bool _tokenInvalid = false;
  String? _statusError;

  @override
  void initState() {
    super.initState();
    // De token direct verifiëren (zelfde aanpak als de reset-status):
    // een al-gebruikte of verlopen token moet de fout tonen vóórdat de
    // gebruiker op de bevestigingsknop drukt.
    unawaited(_checkTokenStatus());
  }

  /// Read-only statuscheck (API.md v0.1.13): `204` = geldige token.
  /// `404`/`410`/`409` komen binnen als [ApiException] met de Nederlandse
  /// melding (zelfde als bij bevestiging) → [_tokenInvalid] zet de
  /// bevestigingsknop af. Een netwerkfout blokkeert niet hard (gebruiker
  /// kan alsnog proberen — bevestigen faalt dan op dezelfde manier).
  Future<void> _checkTokenStatus() async {
    setState(() {
      _checkingToken = true;
      _statusError = null;
    });
    try {
      await widget.auth.checkEmailChangeStatus(widget.initialToken);
      if (!mounted) return;
      setState(() {
        _checkingToken = false;
        _tokenInvalid = false;
        _statusError = null;
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _checkingToken = false;
        _tokenInvalid = true;
        _statusError = e.message;
      });
    } on NetworkException {
      if (!mounted) return;
      setState(() {
        _checkingToken = false;
        _statusError =
            'Gateway niet bereikbaar — check de server-URL in de instellingen (⚙).';
      });
    }
  }

  Future<void> _confirm() async {
    // Defensief: een ongeldige token levert géén bevestiging in (de
    // knop is in de UI al verborgen).
    if (_tokenInvalid) return;

    setState(() {
      _formError = null;
      _submitting = true;
    });

    try {
      // De sessie wordt hierin al bijgewerkt (me() na bevestiging): de
      // gebruiker blijft ingelogd met het nieuwe adres.
      await widget.auth.confirmEmailChange(widget.initialToken);
      if (!mounted) return;
      // Laadstatus opheffen vóór onDone (knop mag niet vastspinnen).
      setState(() => _submitting = false);
      AppSnackbar.showSuccess(context, 'E-mailadres gewijzigd.');
      widget.onDone();
    } on ApiException catch (e) {
      if (mounted) {
        setState(() {
          _formError = e.message;
          _submitting = false;
        });
      }
    } on NetworkException {
      if (mounted) {
        setState(() {
          _formError =
              'Gateway niet bereikbaar — check de server-URL in de instellingen (⚙).';
          _submitting = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _formError = 'Iets ging mis. Probeer het opnieuw.';
          _submitting = false;
        });
      }
    }
  }

  /// Instellingen (o.a. de server-URL) zijn ook vóór aanmelden
  /// bereikbaar — zelfde gedrag als op het loginscherm.
  void _openSettings() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => SettingsPage(auth: widget.auth),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return AppShell(
      pageTitle: 'E-mailadres wijzigen',
      // Anoniem/overgangsscherm: het menu bevat alleen "Instellingen".
      onSettings: _openSettings,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'E-mailadres wijzigen',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.headlineSmall,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Bevestig de wijziging met deze link. Na bevestiging '
                    'log je in met het nieuwe adres — op alle apparaten '
                    'moet opnieuw ingelogd worden.',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodyMedium,
                  ),
                  const SizedBox(height: 32),

                  if (_statusError != null) ...[
                    // Ongeldige token (onbekend/verlopen/al gebruikt, óf
                    // gateway niet bereikbaar): géén bevestigingsknop — de
                    // fout is vóór actie. Een nieuwe link aanvragen kan via
                    // "Wijzigen" op het profielscherm.
                    ErrorBox(message: _statusError!),
                    const SizedBox(height: 16),
                    AppButton(
                      label: 'Terug',
                      icon: Icons.arrow_back,
                      onPressed: widget.onDone,
                    ),
                  ] else ...[
                    if (_formError != null) ...[
                      ErrorBox(message: _formError!),
                      const SizedBox(height: 24),
                    ] else
                      const SizedBox(height: 8),

                    // Ook uitgeschakeld tijdens de statuscheck, zodat er
                    // niet tegelijk wordt bevestigd en gecheckt.
                    AppButton(
                      label: 'Wijziging bevestigen',
                      icon: Icons.verified,
                      loading: _submitting || _checkingToken,
                      onPressed: _submitting || _checkingToken ? null : _confirm,
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
