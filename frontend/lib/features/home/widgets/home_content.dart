import 'package:flutter/material.dart';

import 'package:frontend/core/data/api_exception.dart';
import 'package:frontend/core/widgets/app_avatar.dart';
import 'package:frontend/core/widgets/app_card.dart';
import 'package:frontend/core/widgets/app_snackbar.dart';
import 'package:frontend/features/auth/models/user.dart';
import 'package:frontend/features/auth/services/auth_service.dart';

/// De inhoud van de **Home**-tab: de dashboard-content zelf (zonder het
/// tab-frame van [HomeScaffold]).
///
/// Twee states (API.md §2.1, v0.1.17):
/// - **actief huishouden** → welkomstblok met de actieve huishoudenkaart;
/// - **2+ huishoudens, nog geen actief** → eenmalige keuzelijst;
///   na de keuze verdwijnt de lijst (het gekozen huishouden is actief).
/// (0 huishoudens komt hier niet: [MyApp] routeert die state direct
/// naar de instellingen-pagina.)
class HomeContent extends StatefulWidget {
  const HomeContent({super.key, required this.auth});

  /// Live sessietoestand (user + huishoudens + actief huishouden).
  final AuthService auth;

  @override
  State<HomeContent> createState() => _HomeContentState();
}

class _HomeContentState extends State<HomeContent> {
  bool _working = false;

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
    return ListenableBuilder(
      listenable: widget.auth.session,
      builder: (context, _) {
        final user = widget.auth.session.result?.user;
        final active = widget.auth.session.currentHousehold;
        final households =
            widget.auth.session.result?.households ?? const <Household>[];

        if (active != null) {
          return _activeHousehold(user);
        }
        return _pickHouseholdList(households);
      },
    );
  }

  /// ── Actief huishouden ────────────────────────────────────────────────
  Widget _activeHousehold(User? user) {
    final theme = Theme.of(context);
    final active = widget.auth.session.currentHousehold!;
    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 480),
        child: Column(
          children: [
            if (user != null) ...[
              AppAvatar(
                initials: user.initials,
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
            _householdCard(active.name, active.role.label),
          ],
        ),
      ),
    );
  }

  /// ── 2+ huishoudens: één kiezen (eenmalige keuze) ────────────────────
  Widget _pickHouseholdList(List<Household> households) {
    final theme = Theme.of(context);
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
              AppCard(
                onTap: _working ? null : () => _pickHousehold(household),
                child: ListTile(
                  leading: _householdIcon,
                  title: Text(household.name),
                  subtitle: Text('Jouw rol: ${household.role.label}'),
                  trailing: _working ? null : const Icon(Icons.chevron_right),
                ),
              ),
              const SizedBox(height: 12),
            ],
          ],
        ),
      ),
    );
  }

  /// De huishouden-kaart (actieve kaart óf keuzelijst-item): één
  /// styling via [AppCard].
  Widget _householdCard(String name, String roleLabel) {
    return AppCard(
      child: ListTile(
        leading: _householdIcon,
        title: Text(name),
        subtitle: Text('Jouw rol: $roleLabel'),
        trailing: const Icon(Icons.home_work_outlined),
      ),
    );
  }

  CircleAvatar get _householdIcon {
    final theme = Theme.of(context);
    return CircleAvatar(
      backgroundColor: theme.colorScheme.primaryContainer,
      child: Icon(
        Icons.home_outlined,
        color: theme.colorScheme.onPrimaryContainer,
      ),
    );
  }
}
