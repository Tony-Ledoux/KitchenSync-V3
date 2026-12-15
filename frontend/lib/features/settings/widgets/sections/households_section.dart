import 'package:flutter/material.dart';

import 'package:frontend/core/data/api_exception.dart';
import 'package:frontend/core/widgets/app_confirm_dialog.dart';
import 'package:frontend/core/widgets/app_snackbar.dart';
import 'package:frontend/features/auth/models/user.dart';
import 'package:frontend/features/auth/services/auth_service.dart';
import 'package:frontend/features/ai/pages/ai_settings_page.dart';
import 'package:frontend/features/settings/pages/child_profiles_page.dart';
import 'package:frontend/features/settings/pages/members_page.dart';
import 'package:frontend/features/settings/pages/storage_locations_page.dart';
import 'package:frontend/features/settings/services/household_service.dart';
import 'package:frontend/features/settings/widgets/accept_invitation_dialog.dart';
import 'package:frontend/features/settings/widgets/create_household_dialog.dart';
import 'package:frontend/features/settings/widgets/settings_section.dart';

/// "Huishoudens"-sectie (alleen ingelogd): de boom (actief = uitgeklapt
/// met de huishoudensspecifieke instellingen, inactief = dichtgeklapt,
/// tik = activeren) plus "Nieuw huishouden" en "Ik heb een uitnodiging".
///
/// Het **actieve** huishouden staat uitgeklapt met kindprofielen,
/// uitnodigingen, opslaglocaties en AI-instellingen — die horen bij het
/// huishouden, niet bij het account (API.md §3: `/auth/households/{id}/…`).
class HouseholdsSection extends StatefulWidget {
  const HouseholdsSection({super.key, required this.auth});

  final AuthService auth;

  @override
  State<HouseholdsSection> createState() => _HouseholdsSectionState();
}

class _HouseholdsSectionState extends State<HouseholdsSection> {
  bool _deletingHousehold = false;

  /// `DELETE /auth/households/{id}` (API.md §3, OWNER) — cascade-delete
  /// van het actieve huishouden en al zijn data.
  late final HouseholdService _households = HouseholdService(widget.auth.api);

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

  /// `POST /auth/households` (API.md §3 v0.1.3): nieuw huishouden; retour =
  /// login-payload met tokens voor het nieuwe huishouden (aanmaker = OWNER).
  /// De dialoog doet de call en toont API-fouten; na succes is de sessie al
  /// aangevuld (het nieuwe huishouden is actief) en toont dit scherm dat.
  Future<void> _createHousehold() async {
    // Bottom sheet (niet AlertDialog): met het open toetsenbord blijft de
    // sheet binnen het zichtbare venster, een dialog zou vastschuiven.
    final ok = await showModalBottomSheet<bool>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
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
    // Bottom sheet (niet AlertDialog): met het open toetsenbord blijft de
    // sheet binnen het zichtbare venster, een dialog zou vastschuiven.
    final ok = await showModalBottomSheet<bool>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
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
  /// vóór de cascade-delete van het actieve huishouden en al zijn data —
  /// één herbruikbare [AppConfirmDialog] in plaats van een inline AlertDialog.
  Future<void> _confirmDeleteHousehold() async {
    final active = widget.auth.session.currentHousehold;
    if (active == null) return;
    final confirmed = await AppConfirmDialog.show(
      context,
      title: 'Huishouden verwijderen?',
      message:
          '"${active.name}" en al zijn data (recepten, voorraad, '
          'kindprofielen, uitnodigingen, …) worden onomkeerbaar '
          'verwijderd.',
      confirmLabel: 'Verwijderen',
      danger: true,
    );
    if (confirmed) _deleteHousehold(active);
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

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final allHouseholds = widget.auth.session.result?.households ??
        const <Household>[];

    return SettingsSection(
      title: 'Huishoudens',
      children: [
        for (final h in allHouseholds) ...[
          if (h.isCurrent) ...[
            // Boomknoop: actief huishouden (uitgeklapt).
            Padding(
              padding:
                  const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              child: Row(
                children: [
                  Icon(Icons.home, size: 22, color: theme.colorScheme.primary),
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
              // /auth/households/{id}`, cascade) — liddes zien de knop niet.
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
              subtitle: 'Jouw rol: ${h.role.label} — tik om te activeren',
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
    );
  }
}
