import 'package:flutter/material.dart';

import 'package:frontend/core/data/api_exception.dart';
import 'package:frontend/core/widgets/app_button.dart';
import 'package:frontend/core/widgets/app_snackbar.dart';
import 'package:frontend/features/auth/models/user.dart';
import 'package:frontend/features/auth/services/auth_service.dart';
import 'package:frontend/features/auth/widgets/app_avatar.dart';
import 'package:frontend/features/settings/pages/settings_page.dart';

/// Dashboard (v0.1.17, vervangt het oude setup-scherm): het startscherm
/// na inloggen — ongeacht het huishoudataal.
///
/// - **Actief huishouden** → welkomstknop met de actieve huishoudenkaart.
/// - **0 huishoudens** (geen actief) → melding: een huishouden aanmaken
///   kan in de **instellingen** (ook een uitnodiging accepteren).
/// - **2+ huishoudens** (nog geen actief) → één kiezen; na de keuze
///   verdwijnt de lijst (het gekozen huishouden is actief). Wisselen
///   kan daarna alleen nog in de instellingen.
///
/// De **balk onderaan** is de doorverwijzing naar de instellingen
/// (waar o.a. huishoudens wisselen/aanmaken en "Ik heb een uitnodiging"
/// zitten).
class HomePage extends StatefulWidget {
  const HomePage({super.key, required this.auth});

  /// Live sessietoestand (user + huishoudens + actief huishouden).
  final AuthService auth;

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  bool _working = false;

  void _openSettings() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => SettingsPage(auth: widget.auth)),
    );
  }

  /// `POST /auth/switch`: het gekozen huishouden wordt actief (nieuwe
  /// token-pair, sessie aangevuld) — de keuzelijst verdwijnt van het
  /// dashboard. Fout → snackbar, de keuze blijft staan.
  Future<void> _pickHousehold(Household household) async {
    setState(() => _working = true);
    try {
      await widget.auth.switchHousehold(household.id);
      if (!mounted) return;
      AppSnackbar.showSuccess(context, 'Huishouden "${household.name}" actief.');
    } on ApiException catch (e) {
      if (!mounted) return;
      AppSnackbar.showError(context, 'Wisselen mislukte: ${e.message}');
    } catch (_) {
      if (!mounted) return;
      AppSnackbar.showError(context, 'Wisselen mislukte. Probeer het opnieuw.');
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('KitchenSync')),
      body: ListenableBuilder(
        listenable: widget.auth.session,
        builder: (context, _) {
          final user = widget.auth.session.result?.user;
          final active = widget.auth.session.currentHousehold;
          final households =
              widget.auth.session.result?.households ?? const <Household>[];

          if (active != null) {
            // ── Actief huishouden ──────────────────────────────────────
            return SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 480),
                child: Column(
                  children: [
                    if (user != null) ...[
                      AppAvatar(
                        user: user,
                        size: 72,
                      ),
                      const SizedBox(height: 12),
                      Text(
                        'Fijne dag, ${user.displayName}',
                        style: theme.textTheme.headlineSmall,
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Dit is je huishouden — alles wat je samen doet, '
                        'beheer je in de instellingen.',
                        textAlign: TextAlign.center,
                        style: theme.textTheme.bodyMedium,
                      ),
                    ],
                    const SizedBox(height: 24),
                    Card(
                      clipBehavior: Clip.antiAlias,
                      elevation: 0,
                      color: theme.colorScheme.surfaceContainerLow,
                      shape:
                          RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      child: ListTile(
                        leading: CircleAvatar(
                          backgroundColor: theme.colorScheme.primaryContainer,
                          child: Icon(
                            Icons.home_outlined,
                            color: theme.colorScheme.onPrimaryContainer,
                          ),
                        ),
                        title: Text(active.name),
                        subtitle: Text('Jouw rol: ${active.role.label}'),
                        trailing: const Icon(Icons.home_work_outlined),
                      ),
                    ),
                  ],
                ),
              ),
            );
          }

          if (households.isEmpty) {
            // ── 0 huishoudens: aanmaken/accepteren zit in instellingen ─
            return Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(24),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 480),
                  child: Column(
                    children: [
                      Icon(Icons.home_outlined,
                          size: 56, color: theme.colorScheme.primary),
                      const SizedBox(height: 16),
                      Text(
                        'Nog geen huishouden',
                        style: theme.textTheme.headlineSmall,
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'Een huishouden is het hart van KitchenSync: samen '
                        'koken, plannen en boodschappen doen. Je kunt er in '
                        'de instellingen een aanmaken — of je uitnodiging '
                        'accepteren ("Ik heb een uitnodiging").',
                        textAlign: TextAlign.center,
                        style: theme.textTheme.bodyMedium,
                      ),
                      const SizedBox(height: 24),
                      AppButton(
                        label: 'Naar instellingen',
                        icon: Icons.settings_outlined,
                        onPressed: _openSettings,
                      ),
                    ],
                  ),
                ),
              ),
            );
          }

          // ── 2+ huishoudens: één kiezen (eenmalige keuze) ─────────────
          return SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 480),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'Kies een huishouden',
                    style: theme.textTheme.headlineSmall,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Je bent lid van meerdere huishoudens — kies waar je '
                    'wil starten. Je kunt later wisselen in de instellingen.',
                    style: theme.textTheme.bodyMedium,
                  ),
                  const SizedBox(height: 24),
                  for (final household in households) ...[
                    Card(
                      clipBehavior: Clip.antiAlias,
                      elevation: 0,
                      color: theme.colorScheme.surfaceContainerLow,
                      shape:
                          RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      child: ListTile(
                        leading: CircleAvatar(
                          backgroundColor: theme.colorScheme.primaryContainer,
                          child: Icon(
                            Icons.home_outlined,
                            color: theme.colorScheme.onPrimaryContainer,
                          ),
                        ),
                        title: Text(household.name),
                        subtitle: Text('Jouw rol: ${household.role.label}'),
                        trailing: _working
                            ? null
                            : const Icon(Icons.chevron_right),
                        onTap: _working ? null : () => _pickHousehold(household),
                      ),
                    ),
                    const SizedBox(height: 12),
                  ],
                ],
              ),
            ),
          );
        },
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: 0,
        onDestinationSelected: (index) {
          if (index == 1) _openSettings();
        },
        destinations: const [
          NavigationDestination(icon: Icon(Icons.home_outlined), label: 'Home'),
          NavigationDestination(icon: Icon(Icons.settings_outlined), label: 'Instellingen'),
        ],
      ),
    );
  }
}
