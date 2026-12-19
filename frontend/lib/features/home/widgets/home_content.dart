import 'package:flutter/material.dart';

import 'package:frontend/core/data/api_exception.dart';
import 'package:frontend/core/widgets/app_avatar.dart';
import 'package:frontend/core/widgets/app_card.dart';
import 'package:frontend/core/widgets/app_snackbar.dart';
import 'package:frontend/features/auth/models/user.dart';
import 'package:frontend/features/auth/services/auth_service.dart';
import 'package:frontend/features/inventory/models/inventory_item.dart';
import 'package:frontend/features/inventory/services/inventory_service.dart';
import 'package:frontend/features/onboarding/widgets/finish_setup_banner.dart';
import 'package:frontend/features/planning/models/planning.dart';
import 'package:frontend/features/planning/services/planning_service.dart';
import 'package:frontend/features/settings/pages/child_profiles_page.dart';
import 'package:frontend/features/settings/pages/storage_locations_page.dart';
import 'package:frontend/features/shopping/models/shopping.dart';
import 'package:frontend/features/shopping/services/shopping_service.dart';

/// De inhoud van de **Home**-tab: het **huis-dashboard** (zonder het
/// tab-frame van [HomeScaffold]).
///
/// Twee states (API.md §2.1, v0.1.17):
/// - **actief huishouden** → welkomstblok + huishoudenkaart + het dashboard
///   (v0.1.35):
///   1. **Voorraad** — spoedig verlopend (top 3) + Inname-teller (v0.1.29);
///   2. **Weekmenu** — de 7 geplande dagen van `GET /planning/week`;
///   3. **Boodschappen** — aantal nog af te vinken + top 3;
///   4. **Weggegooid & verlopen** — cumulatief per week/maand/jaar
///      (`GET /stock/inventory/discard-stats`, v0.1.35);
///   5. **Snelkoppelingen** — één tik naar de andere tabs.
/// - **2+ huishoudens, nog geen actief** → eenmalige keuzelijst;
///   na de keuze verdwijnt de lijst (het gekozen huishouden is actief).
/// (0 huishoudens komt hier niet: [MyApp] routeert die state direct
/// naar de instellingen-pagina.)
///
/// Alle dashboard-kaarten zijn **best-effort**: een mislukte ophaling
/// mag het dashboard niet breken (de card toont dan een neutrale melding).
class HomeContent extends StatefulWidget {
  const HomeContent({
    super.key,
    required this.auth,
    this.onOpenInventory,
    this.onOpenTab,
  });

  /// Live sessietoestand (user + huishoudens + actief huishouden).
  final AuthService auth;

  /// Deep-link naar de Inventaris-tab (v0.1.29): [filter] = `'verlopend'`
  /// (spoedig verlopend) of `'inname'` (Inname-teller). `null` = de
  /// stats-kaart toont géén deep-link (alleen tonen).
  final void Function(String filter)? onOpenInventory;

  /// Snelkoppeling naar een tab (v0.1.35): index 1..5 = Inventaris,
  /// Recepten, Producten, Planning, Boodschappen (zie
  /// [HomeScaffold.destinations]). `null` = kaarten alleen tonen.
  final void Function(int tab)? onOpenTab;

  @override
  State<HomeContent> createState() => _HomeContentState();
}

class _HomeContentState extends State<HomeContent> {
  bool _working = false;

  late final InventoryService _inventory =
      InventoryService(widget.auth.api);
  late final PlanningService _planning = PlanningService(widget.auth.api);
  late final ShoppingService _shopping = ShoppingService(widget.auth.api);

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
  ///
  /// Responsive (v0.1.37): op **smalle** schermen (portret-smartphone)
  /// één kolom — de oorspronkelijke flow; op **brede** schermen
  /// (tablet, landscape, desktop; `maxWidth >= 720`) stromen de
  /// dashboard-kaarten in twee kolommen, met de welkomstrij
  /// (avatar + groet) horizontaal — alles past binnen 960px en blijft
  /// gecentreerd.
  Widget _activeHousehold(User? user) {
    final active = widget.auth.session.currentHousehold!;
    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= 720;

        // ── De dashboard-kaarten, in flow- volgorde ─────────────────────
        // Instellingen afmaken (v0.1.36): toont zolang in dit huishouden
        // nog geen opslaglocaties óf kindprofielen staan (per huishouden
        // weg te zetten); deep-linkt naar de instellingssubpagina's.
        // Toont zich als [SizedBox.shrink()] als alles aanwezig is.
        final banner = FinishSetupBanner(
          auth: widget.auth,
          onOpenLocations: () => Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => StorageLocationsPage(auth: widget.auth),
            ),
          ),
          onOpenChildren: () => Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => ChildProfilesPage(auth: widget.auth),
            ),
          ),
        );
        // 1. Voorraad (v0.1.29): spoedig verlopend + Inname-teller;
        // deep-linkt naar de Inventaris-tab. Ververs automatisch zodra
        // de voorraad wijzigt (`InventoryService.changed`).
        final inventory = ValueListenableBuilder<int>(
          valueListenable: InventoryService.changed,
          builder: (context, version, _) => _InventoryStatsCard(
            inventory: _inventory,
            version: version,
            onOpen: widget.onOpenInventory,
          ),
        );
        // 2. Weekmenu (v0.1.35): de 7 geplande dagen.
        final weekMenu =
            _WeekMenuCard(planning: _planning, onOpenTab: widget.onOpenTab);
        // 3. Boodschappen (v0.1.35): nog af te vinken + top 3.
        final shopping =
            _ShoppingCard(shopping: _shopping, onOpenTab: widget.onOpenTab);
        // 4. Weggegooid & verlopen (v0.1.35): cumulatief per
        // week/maand/jaar; ververs bij elke voorraad-mutatie
        // (verwijderen = een discard-log).
        final discard = ValueListenableBuilder<int>(
          valueListenable: InventoryService.changed,
          builder: (context, version, _) => _DiscardStatsCard(
            inventory: _inventory,
            version: version,
          ),
        );
        // 5. Snelkoppelingen (v0.1.35) — breed = één rij van 5 tiles.
        final quickLinks = _QuickLinksCard(onOpenTab: widget.onOpenTab);

        final cards = wide
            // Twee kolommen, boven-uitgelijnd: de weekmenukaart is de
            // langste — naast de compactere voorraadkaart, dan
            // boodschappen naast de afvalstats; snelkoppelingen full-width.
            ? <Widget>[
                _cardRow(inventory, weekMenu),
                const SizedBox(height: 16),
                _cardRow(shopping, discard),
                const SizedBox(height: 16),
                quickLinks,
              ]
            // Eén kolom (portret-smartphone — de oorspronkelijke flow).
            : <Widget>[
                inventory,
                const SizedBox(height: 16),
                weekMenu,
                const SizedBox(height: 16),
                shopping,
                const SizedBox(height: 16),
                discard,
                const SizedBox(height: 16),
                quickLinks,
              ];

        return SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: wide ? 960 : 480),
            child: Column(
              children: [
                if (user != null) ...[
                  _welcome(user, wide: wide),
                  const SizedBox(height: 24),
                ],
                _householdCard(active.name, active.role.label),
                const SizedBox(height: 16),
                banner,
                const SizedBox(height: 16),
                ...cards,
              ],
            ),
          ),
        );
      },
    );
  }

  /// Twee dashboard-kaarten naast elkaar (brede schermen), boven-uitgelijnd
  /// zodat een langere kaart (weekmenu) de kortere niet rekkt.
  Widget _cardRow(Widget left, Widget right) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(child: left),
        const SizedBox(width: 16),
        Expanded(child: right),
      ],
    );
  }

  /// Welkomstblok: smal = gecentreerde avatar + groet (mobiel);
  /// breed = avatar links, groet ernaast (linksgelijnd) binnen 720px —
  /// de "mobiele" stapel voelt op een breed scherm ontdaan.
  Widget _welcome(User user, {required bool wide}) {
    final theme = Theme.of(context);
    final greeting = Text(
      'Fijne dag, ${user.displayName}',
      style: theme.textTheme.headlineSmall,
    );
    final subtitle = Text(
      'Dit is je huishouden — alles wat je samen doet, '
      'beheer je in de instellingen.',
      style: theme.textTheme.bodyMedium,
    );
    final avatar =
        AppAvatar(initials: user.initials, size: wide ? 64 : 72);

    if (!wide) {
      return Column(
        children: [
          avatar,
          const SizedBox(height: 12),
          greeting,
          const SizedBox(height: 4),
          subtitle,
        ],
      );
    }
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 720),
        child: Row(
          children: [
            avatar,
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  greeting,
                  const SizedBox(height: 4),
                  subtitle,
                ],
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

// ── Dashboard-kaarten (v0.1.35) ─────────────────────────────────────────

/// Laadmelding voor de dashboard-kaarten (best-effort: een ophaling mag
/// het dashboard niet breken).
class _LoadingCard extends StatelessWidget {
  const _LoadingCard(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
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
            // [Expanded] + ellipsis: in de 2-koloms layout (v0.1.37) is de
            // card ~360px breed en een lange laadmelding mag niet overlopen.
            Expanded(
              child: Text(
                text,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodyMedium
                    ?.copyWith(color: theme.colorScheme.outline),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Foutmelding voor de dashboard-kaarten (de card toont een neutrale
/// melding; de rest van het dashboard blijft bruikbaar).
class _ErrorCard extends StatelessWidget {
  const _ErrorCard(this.title);

  final String title;

  @override
  Widget build(BuildContext context) {
    return AppCard(
      child: ListTile(
        leading: const Icon(Icons.error_outline),
        title: Text(title),
        subtitle: const Text('Probeer het later opnieuw.'),
      ),
    );
  }
}

/// Weekmenu op het dashboard (v0.1.35, v0.1.38): een **rolling window**
/// van 9 dagen — eergisteren tot 7 dagen verder. De server levert per
/// call exact 7 dagen vanaf `from`, dus de kaart haalt twee vensters in
/// parallel op (`from = gisteren` en `from = vandaag+6`) en mergt de
/// unieke dagen binnen het bereik.
///
/// Toont per dag: de hoofdmaaltijd (snapshot-naam) en, als er één is,
/// het dessert. Dagen zonder plan → "—". **Vandaag** is gemarkeerd;
/// verstreken dagen zijn read-only (server-side v0.1.38 — hier alleen
/// getoond). De kaart is best-effort: een mislukte ophaling mag het
/// dashboard niet breken.
class _WeekMenuCard extends StatefulWidget {
  const _WeekMenuCard({required this.planning, this.onOpenTab});

  final PlanningService planning;

  /// `null` = alleen tonen (geen deep-link).
  final void Function(int tab)? onOpenTab;

  @override
  State<_WeekMenuCard> createState() => _WeekMenuCardState();
}

class _WeekMenuCardState extends State<_WeekMenuCard> {
  List<WeekDay> _days = const [];
  bool _loaded = false;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final days = await _fetchRollingWindow();
      if (!mounted) return;
      setState(() {
        _days = days;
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

  /// Eén venster ophalen, `null` bij fout (best-effort: de overige dagen
  /// moeten wel blijven werken).
  Future<Week?> _safeWeek(String from) async {
    try {
      return await widget.planning.week(from: from);
    } catch (_) {
      return null;
    }
  }

  /// Rolling window (v0.1.38): [gisteren … vandaag+7] (9 dagen).
  /// Twee `GET /planning/week`-vensters (de server levert per call
  /// exact 7 dagen vanaf `from`), in parallel opgehaald en samengevoegd
  /// tot het 9-daags bereik. Best-effort: één mislukte call levert de
  /// overgebleven dagen op; alleen als **beide** falen gooit het.
  Future<List<WeekDay>> _fetchRollingWindow() async {
    final today = DateTime.now().copyWith(
        hour: 0, minute: 0, second: 0, millisecond: 0, microsecond: 0);
    final lo = toIsoDate(today.subtract(const Duration(days: 1)));
    final hi = toIsoDate(today.add(const Duration(days: 7)));
    final results = await Future.wait<Object?>([
      _safeWeek(lo),
      _safeWeek(toIsoDate(today.add(const Duration(days: 6)))),
    ]);
    final merged = <String, WeekDay>{};
    var gotAny = false;
    for (final r in results) {
      final week = r is Week ? r : null;
      if (week == null) continue;
      gotAny = true;
      for (final d in week.days) {
        if (d.date.compareTo(lo) >= 0 && d.date.compareTo(hi) <= 0) {
          merged[d.date] = d;
        }
      }
    }
    if (!gotAny) {
      throw StateError('geen planning-venster ontvangen');
    }
    final days = merged.values.toList()
      ..sort((a, b) => a.date.compareTo(b.date));
    return days;
  }

  /// Dutch daglabel (ISO `YYYY-MM-DD` → ma, di, wo, do, vr, za, zo).
  static String _dayLabel(String isoDate) {
    final dt = DateTime.tryParse(isoDate);
    if (dt == null) return isoDate;
    const labels = ['ma', 'di', 'wo', 'do', 'vr', 'za', 'zo'];
    return labels[(dt.weekday - 1) % 7];
  }

  /// Eén rij in de rolling window: daglabel + hoofdgerecht (+ dessert),
  /// met **vandaag** gemarkeerd (accent + badge) en verstreken dagen
  /// gedimd (read-only — server-side v0.1.38; hier alleen weergegeven).
  Widget _dayRow(ThemeData theme, WeekDay day, String todayIso) {
    final isToday = day.date == todayIso;
    final isPast = day.date.compareTo(todayIso) < 0;
    final nameColor = isPast
        ? theme.colorScheme.outline
        : (theme.textTheme.bodyMedium?.color);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 28,
          child: Text(
            _dayLabel(day.date),
            style: theme.textTheme.bodySmall?.copyWith(
              color: isToday
                  ? theme.colorScheme.primary
                  : theme.colorScheme.outline,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  if (isToday) ...[
                    Icon(
                      Icons.today,
                      size: 14,
                      color: theme.colorScheme.primary,
                    ),
                    const SizedBox(width: 4),
                  ],
                  Expanded(
                    child: Text(
                      day.main?.recipeSnapshotName ??
                          day.dessert?.recipeSnapshotName ??
                          '—',
                      style: (theme.textTheme.bodyMedium ??
                              const TextStyle())
                          .copyWith(color: nameColor),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
              if (day.main != null && day.dessert != null)
                Text(
                  'met ${day.dessert!.recipeSnapshotName}',
                  style: theme.textTheme.bodySmall
                      ?.copyWith(color: theme.colorScheme.outline),
                ),
            ],
          ),
        ),
      ],
    );
  }

  /// ISO-datum van vandaag (referentie voor de vandaag-/verleden-marker).
  String get _todayIso => toIsoDate(DateTime.now());

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final todayIso = _todayIso;

    if (!_loaded) {
      return const _LoadingCard('Weekmenu laden…');
    }
    if (_failed) {
      return const _ErrorCard('Weekmenu niet beschikbaar');
    }

    final planned = _days
        .where((d) => d.main != null || d.dessert != null)
        .length;

    return AppCard(
      padding: const EdgeInsets.symmetric(vertical: 8),
      onTap: widget.onOpenTab == null ? null : () => widget.onOpenTab!(4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
            child: Row(
              children: [
                Icon(
                  Icons.restaurant_menu,
                  size: 20,
                  color: planned == 0
                      ? theme.colorScheme.outline
                      : theme.colorScheme.primary,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Weekmenu',
                    style: theme.textTheme.titleSmall
                        ?.copyWith(fontWeight: FontWeight.w600),
                  ),
                ),
                Text(
                  planned == 0
                      ? 'nog niets gepland'
                      : '$planned/${_days.length} dagen',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: planned == 0
                        ? theme.colorScheme.outline
                        : theme.colorScheme.primary,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          for (final day in _days)
            Padding(
              padding: const EdgeInsets.symmetric(
                  horizontal: 12, vertical: 4),
              child: _dayRow(theme, day, todayIso),
            ),
          const SizedBox(height: 4),
        ],
      ),
    );
  }
}

/// Boodschappen op het dashboard (v0.1.35): het aantal items dat nog
/// afgevinkt moet worden + de eerste 3.
///
/// Data: `GET /planning/shoppinglist` (de volledige lijst is de
/// re-sync-bron — exact dezelfde call als de Boodschappen-tab).
class _ShoppingCard extends StatefulWidget {
  const _ShoppingCard({required this.shopping, this.onOpenTab});

  final ShoppingService shopping;

  /// `null` = alleen tonen (geen deep-link).
  final void Function(int tab)? onOpenTab;

  @override
  State<_ShoppingCard> createState() => _ShoppingCardState();
}

class _ShoppingCardState extends State<_ShoppingCard> {
  List<ShoppingItem> _pending = const [];
  bool _loaded = false;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final all = await widget.shopping.list();
      if (!mounted) return;
      setState(() {
        _pending = all.where((i) => !i.checked).toList();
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
      return const _LoadingCard('Boodschappen laden…');
    }
    if (_failed) {
      return const _ErrorCard('Boodschappen niet beschikbaar');
    }

    final restCount = _pending.length - 3;

    return AppCard(
      padding: const EdgeInsets.symmetric(vertical: 8),
      onTap: widget.onOpenTab == null ? null : () => widget.onOpenTab!(5),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
            child: Row(
              children: [
                Icon(
                  Icons.shopping_cart_outlined,
                  size: 20,
                  color: _pending.isEmpty
                      ? theme.colorScheme.outline
                      : theme.colorScheme.primary,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Boodschappen',
                    style: theme.textTheme.titleSmall
                        ?.copyWith(fontWeight: FontWeight.w600),
                  ),
                ),
                Text(
                  _pending.isEmpty
                      ? 'allemaal afgevinkt'
                      : (_pending.length == 1
                          ? '1 te halen'
                          : '${_pending.length} te halen'),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: _pending.isEmpty
                        ? theme.colorScheme.outline
                        : theme.colorScheme.primary,
                  ),
                ),
              ],
            ),
          ),
          if (_pending.isNotEmpty) ...[
            const SizedBox(height: 8),
            for (final item in _pending.take(3))
              Padding(
                padding: const EdgeInsets.symmetric(
                    horizontal: 12, vertical: 2),
                child: Row(
                  children: [
                    SizedBox(
                      width: 16,
                      child: Icon(
                        Icons.radio_button_unchecked,
                        size: 14,
                        color: theme.colorScheme.outline,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        item.name,
                        style: theme.textTheme.bodyMedium,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ),
            if (restCount > 0)
              Padding(
                padding: const EdgeInsets.symmetric(
                    horizontal: 12, vertical: 2),
                child: Text(
                  '… en nog $restCount ${restCount == 1 ? 'item' : 'items'}',
                  style: theme.textTheme.bodySmall
                      ?.copyWith(color: theme.colorScheme.outline),
                ),
              ),
          ],
          const SizedBox(height: 4),
        ],
      ),
    );
  }
}

/// Weggegooid & verlopen op het dashboard (v0.1.35): de cumulatieve
/// tellers van `GET /stock/inventory/discard-stats` — per venster
/// (week/maand/jaar) het totaal + de opsplitsing verlopen/weggegooid.
///
/// [version] (de waarde van `InventoryService.changed`) verandert bij
/// elke voorraad-mutatie → de card verfrist (verwijderen = discard-log).
class _DiscardStatsCard extends StatefulWidget {
  const _DiscardStatsCard({required this.inventory, required this.version});

  final InventoryService inventory;
  final int version;

  @override
  State<_DiscardStatsCard> createState() => _DiscardStatsCardState();
}

class _DiscardStatsCardState extends State<_DiscardStatsCard> {
  DiscardStats? _stats;
  bool _loaded = false;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant _DiscardStatsCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.version != widget.version) {
      _load();
    }
  }

  Future<void> _load() async {
    try {
      final stats = await widget.inventory.discardStats();
      if (!mounted) return;
      setState(() {
        _stats = stats;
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
      return const _LoadingCard('Weggegooid & verlopen laden…');
    }
    if (_failed) {
      return const _ErrorCard('Afvalstats niet beschikbaar');
    }

    final stats = _stats!;
    return AppCard(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
            child: Row(
              children: [
                Icon(
                  Icons.delete_sweep_outlined,
                  size: 20,
                  color: theme.colorScheme.outline,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Weggegooid & verlopen',
                    style: theme.textTheme.titleSmall
                        ?.copyWith(fontWeight: FontWeight.w600),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Row(
              children: [
                _periodColumn(theme, 'week', stats.week),
                _periodColumn(theme, 'maand', stats.month),
                _periodColumn(theme, 'jaar', stats.year),
              ],
            ),
          ),
          const SizedBox(height: 4),
        ],
      ),
    );
  }

  /// Eén vensterkolom: grote teller + de opsplitsing verlopen/weggegooid.
  Widget _periodColumn(ThemeData theme, String label, DiscardStatsPeriod p) {
    final hasData = p.total > 0;
    return Expanded(
      child: Column(
        children: [
          Text(
            '${p.total}',
            style: theme.textTheme.headlineMedium?.copyWith(
              fontWeight: FontWeight.w700,
              color: hasData
                  ? theme.colorScheme.primary
                  : theme.colorScheme.outline,
            ),
          ),
          Text(
            label,
            style: theme.textTheme.bodySmall
                ?.copyWith(color: theme.colorScheme.outline),
          ),
          Text(
            '${p.expired} verlopen · ${p.discarded} weggegooid',
            style: theme.textTheme.bodySmall?.copyWith(
              fontSize: 10,
              color: theme.colorScheme.outline,
            ),
          ),
        ],
      ),
    );
  }
}

/// Snelkoppelingen op het dashboard (v0.1.35): één tik naar de andere
/// tabs — Inventaris, Recepten, Producten, Planning, Boodschappen
/// (index 1..5; [HomeScaffold.destinations] is de bron van waarheid voor
/// de volgorde en de iconen).
class _QuickLinksCard extends StatelessWidget {
  const _QuickLinksCard({this.onOpenTab});

  /// `null` = alleen tonen (geen navigatie).
  final void Function(int tab)? onOpenTab;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    // (tab-index, icoon, label) — dezelfde iconen/labels als de drawer.
    const links = [
      (1, Icons.inventory_2_outlined, 'Inventaris'),
      (2, Icons.restaurant_menu, 'Recepten'),
      (3, Icons.category, 'Producten'),
      (4, Icons.calendar_month_outlined, 'Planning'),
      (5, Icons.shopping_cart_outlined, 'Boodschappen'),
    ];
    return AppCard(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final (tab, icon, label) in links)
            SizedBox(
              width: 88,
              height: 84,
              child: InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: onOpenTab == null ? null : () => onOpenTab!(tab),
                child: Container(
                  decoration: BoxDecoration(
                    color: theme.colorScheme.surfaceContainerLow,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(
                        icon,
                        color: theme.colorScheme.primary,
                      ),
                      const SizedBox(height: 6),
                      Text(
                        label,
                        textAlign: TextAlign.center,
                        style: theme.textTheme.bodySmall
                            ?.copyWith(fontWeight: FontWeight.w500),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

// ── Voorraad-stats (v0.1.29) ────────────────────────────────────────────

/// Voorraad-stats op het dashboard (v0.1.29): twee tikkbare rijen —
///
/// - **Spoedig verlopend** (`GET /stock/inventory/expiring`): het
///   aantal + de top 3 items met hun verval-relatie;
/// - **In de Inname** (`GET /stock/inventory?staged=true`): het aantal
///   items dat nog niet weggelaten is.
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
              // [Expanded] + ellipsis: in de 2-koloms layout (v0.1.37) is
              // de card ~360px breed en de melding mag niet overlopen.
              Expanded(
                child: Text(
                  'Voorraad laden…',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodyMedium
                      ?.copyWith(color: theme.colorScheme.outline),
                ),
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
