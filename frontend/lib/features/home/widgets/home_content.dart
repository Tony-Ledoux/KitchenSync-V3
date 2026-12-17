import 'package:flutter/material.dart';

import 'package:frontend/core/data/api_exception.dart';
import 'package:frontend/core/widgets/app_avatar.dart';
import 'package:frontend/core/widgets/app_card.dart';
import 'package:frontend/core/widgets/app_snackbar.dart';
import 'package:frontend/features/auth/models/user.dart';
import 'package:frontend/features/auth/services/auth_service.dart';
import 'package:frontend/features/inventory/models/inventory_item.dart';
import 'package:frontend/features/inventory/services/inventory_service.dart';

/// De inhoud van de **Home**-tab: het dashboard (zonder het tab-frame van
/// [HomeScaffold]).
///
/// Twee states (API.md §2.1, v0.1.17):
/// - **actief huishouden** → welkomstblok + huishoudenkaart + de
///   **voorraad-stats** (v0.1.29: spoedig verlopend + Inname-teller);
/// - **2+ huishoudens, nog geen actief** → eenmalige keuzelijst;
///   na de keuze verdwijnt de lijst (het gekozen huishouden is actief).
/// (0 huishoudens komt hier niet: [MyApp] routeert die state direct
/// naar de instellingen-pagina.)
class HomeContent extends StatefulWidget {
  const HomeContent({
    super.key,
    required this.auth,
    this.onOpenInventory,
  });

  /// Live sessietoestand (user + huishoudens + actief huishouden).
  final AuthService auth;

  /// Deep-link naar de Inventaris-tab (v0.1.29): [filter] = `'verlopend'`
  /// (spoedig verlopend) of `'inname'` (Inname-teller). `null` = de
  /// stats-kaart toont géén deep-link (alleen tonen).
  final void Function(String filter)? onOpenInventory;

  @override
  State<HomeContent> createState() => _HomeContentState();
}

class _HomeContentState extends State<HomeContent> {
  bool _working = false;

  late final InventoryService _inventory =
      InventoryService(widget.auth.api);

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
            const SizedBox(height: 16),
            // ── Voorraad-stats (v0.1.29): spoedig verlopend +
            // Inname-teller; deep-linkt naar de Inventaris-tab.
            // Ververs automatisch zodra de voorraad wijzigt
            // (`InventoryService.changed`).
            ValueListenableBuilder<int>(
              valueListenable: InventoryService.changed,
              builder: (context, version, _) => _InventoryStatsCard(
                inventory: _inventory,
                version: version,
                onOpen: widget.onOpenInventory,
              ),
            ),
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

/// Voorraad-stats op het dashboard (v0.1.29): twee tikkbare rijen —
///
/// - **Spoedig verlopend** (`GET /stock/inventory/expiring`): het
///   aantal + de top 3 items met hun verval-relatie;
/// - **In de Inname** (`GET /stock/inventory?staged=true`): het aantal
///   items dat nog niet weggelaten is — de user gevraagd om dit ook op
///   het hoofdscherm te zien.
///
/// Beide ophalingen zijn **best-effort**: een mislukking mag het
/// dashboard niet breken (de card toont dan een neutrale melding).
/// [version] (de waarde van `InventoryService.changed`) verandert bij
/// elke voorraad-mutatie → de card verfrist.
class _InventoryStatsCard extends StatefulWidget {
  const _InventoryStatsCard({
    required this.inventory,
    required this.version,
    this.onOpen,
  });

  final InventoryService inventory;
  final int version;

  /// Deep-link: `'verlopend'` of `'inname'`; `null` = alleen tonen.
  final void Function(String filter)? onOpen;

  @override
  State<_InventoryStatsCard> createState() => _InventoryStatsCardState();
}

class _InventoryStatsCardState extends State<_InventoryStatsCard> {
  List<InventoryItem> _expiring = const [];
  int _stagedCount = 0;
  bool _loaded = false;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant _InventoryStatsCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.version != widget.version) {
      _load();
    }
  }

  Future<void> _load() async {
    try {
      final results = await Future.wait([
        widget.inventory
            .expiring(days: 7)
            .catchError((_) => const <InventoryItem>[]),
        widget.inventory
            .list(staged: true)
            .catchError((_) => const <InventoryItem>[]),
      ]);
      if (!mounted) return;
      setState(() {
        _expiring = results[0];
        _stagedCount = results[1].length;
        _loaded = true;
        _failed = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loaded = true;
        _failed = true;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    if (!_loaded) {
      return AppCard(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 16),
          child: Row(
            children: [
              const SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
              const SizedBox(width: 12),
              Text(
                'Voorraad laden…',
                style: theme.textTheme.bodyMedium
                    ?.copyWith(color: theme.colorScheme.outline),
              ),
            ],
          ),
        ),
      );
    }

    if (_failed) {
      return AppCard(
        child: ListTile(
          leading: const Icon(Icons.error_outline),
          title: const Text('Voorraad niet beschikbaar'),
          subtitle: const Text('Probeer het later opnieuw.'),
        ),
      );
    }

    final now = DateTime.now();
    final restCount = _expiring.length - 3;

    return AppCard(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Column(
        children: [
          // ── Spoedig verlopend ────────────────────────────────────────
          InkWell(
            onTap: widget.onOpen == null ? null : () => widget.onOpen!('verlopend'),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        Icons.schedule_outlined,
                        size: 20,
                        color: _expiring.isEmpty
                            ? theme.colorScheme.outline
                            : theme.colorScheme.tertiary,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Spoedig verlopend',
                          style: theme.textTheme.titleSmall
                              ?.copyWith(fontWeight: FontWeight.w600),
                        ),
                      ),
                      Text(
                        _expiring.isEmpty
                            ? 'geen'
                            : (_expiring.length == 1
                                ? '1 item'
                                : '${_expiring.length} items'),
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: _expiring.isEmpty
                              ? theme.colorScheme.outline
                              : theme.colorScheme.tertiary,
                        ),
                      ),
                    ],
                  ),
                  if (_expiring.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    for (final item in _expiring.take(3))
                      Padding(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 28, vertical: 2),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                item.customName ?? 'Product',
                                style: theme.textTheme.bodyMedium,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            Text(
                              expiryLabel(item, now),
                              style: theme.textTheme.bodySmall
                                  ?.copyWith(color: theme.colorScheme.outline),
                            ),
                          ],
                        ),
                      ),
                    if (restCount > 0)
                      Padding(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 28, vertical: 2),
                        child: Text(
                          '… en nog $restCount ${restCount == 1 ? 'item' : 'items'}',
                          style: theme.textTheme.bodySmall
                              ?.copyWith(color: theme.colorScheme.outline),
                        ),
                      ),
                  ],
                ],
              ),
            ),
          ),
          Divider(height: 1, indent: 16, endIndent: 16),
          // ── In de Inname (teller — v0.1.29, op verzoek) ──────────────
          InkWell(
            onTap: widget.onOpen == null
                ? null
                : () => widget.onOpen!('inname'),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
              child: Row(
                children: [
                  Icon(
                    Icons.storefront_outlined,
                    size: 20,
                    color: _stagedCount == 0
                        ? theme.colorScheme.outline
                        : theme.colorScheme.primary,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'In de Inname — nog niet weggelaten',
                      style: theme.textTheme.titleSmall
                          ?.copyWith(fontWeight: FontWeight.w600),
                    ),
                  ),
                  Text(
                    _stagedCount == 1 ? '1 item' : '$_stagedCount items',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: _stagedCount == 0
                          ? theme.colorScheme.outline
                          : theme.colorScheme.primary,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
