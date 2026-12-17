import 'package:flutter/material.dart';

import 'app_confirm_dialog.dart';

/// Eén item in het hamburgermenu (de end-drawer van [AppShell]).
class AppMenuItem {
  const AppMenuItem({required this.icon, required this.label, this.onTap});

  final IconData icon;
  final String label;

  /// Geroepen na het tikken (de drawer sluit eerst). `null` = inactief.
  final VoidCallback? onTap;
}

/// Het app-frame: op **elke** pagina dezelfde header (logo + naam
/// gecentreerd, met daaronder een subtitel die de actieve pagina
/// benoemt) + een hamburgermenu (hotzone rechtsboven in de header).
///
/// De menu-inhoud is per roeper:
/// - [menuItems] — de navigatie-items (bv. de dashboard-tabs); op
///   anonieme schermen (login, deep-link-schermen) leeg.
/// - **Instellingen** — staat altijd in het menu ([onSettings]); op het
///   aanmeldscherm het enige item.
/// - **Uitloggen** — alleen als [onLogout] is meegegeven (d.w.z.
///   ingelogd); als **laatste item, onderaan** het menu, met een
///   bevestigingsdialoog vóór de eigenlijke call.
///
/// De oude bottom-bar (`NavigationBar`) is hiermee vervangen; het
/// onderste schermgedeelte blijft vrij voor pagina-eigen acties
/// (bv. de "Bewaren"-balk via [bottomBar]).
class AppShell extends StatelessWidget {
  const AppShell({
    super.key,
    required this.body,
    required this.pageTitle,
    this.menuItems = const [],
    this.onSettings,
    this.onLogout,
    this.drawerAvatar,
    this.bottomBar,
    this.floatingActionButton,
    this.automaticallyImplyLeading = true,
    this.onBack,
  });

  /// De pagina-inhoud (onder de header).
  final Widget body;

  /// De subtitel in de header: de naam van de actieve pagina
  /// ("Home", "Producten", "Instellingen", "Inloggen", …).
  final String pageTitle;

  /// De navigatie-items bovenaan het menu (zie klas-dokumentatie).
  final List<AppMenuItem> menuItems;

  /// "Instellingen" in het menu (altijd aanwezig).
  final VoidCallback? onSettings;

  /// Avatar van de ingelogde user bovenaan het menu (boven de eerste
  /// scheidingslijn); `null` = geen avatar (anonieme schermen). De roeper
  /// bouwt de widget zelf (bv. een `AppAvatar` met initialen + avatar-lading)
  /// — [AppShell] blijft model-onafhankelijk.
  final Widget? drawerAvatar;

  /// "Uitloggen" onderaan het menu; `null` = item niet tonen (niet
  /// ingelogd). De bevestigingsdialoog toont [AppShell] zelf.
  final Future<void> Function()? onLogout;

  /// Optionele vaste balk onderaan (bv. "Bewaren") — de plaats van de
  /// oude `bottomNavigationBar`.
  final Widget? bottomBar;

  /// Optionele floating action button (bv. "Uitnodigen", "Toevoegen").
  final Widget? floatingActionButton;

  /// Toon de terug-pijl (gepushte schermen); `false` op root-schermen.
  final bool automaticallyImplyLeading;

  /// Gedrag van de terug-pijl; default = `Navigator.pop`.
  final VoidCallback? onBack;

  /// De header: logo + app-naam gecentreerd, daaronder de
  /// pagina-subtitel (dat weet de gebruiker altijd op welke pagina hij is).
  ///
  /// [Center] + [MainAxisSize.min]-[Column]: de kolom wordt zo smal als
  /// de breedste regel (logo-rij óf subtitel) en centraal in de
  /// [AppBar] — geen `double.maxFinite`, dat zou de title oneindig
  /// breed maken en de AppBar overlaten met de layout.
  static Widget header(BuildContext context, String pageTitle) {
    final theme = Theme.of(context);
    return Center(
      child: ConstrainedBox(
        // Subtitel mag de volle balkbreedte vullen (ellips op te lang),
        // maar de logo-rij blijft compact.
        constraints: const BoxConstraints(maxWidth: 320),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Column(
              children: [
                SizedBox(height: 5),
                Image.asset(
                  'assets/images/login_hero.png',
                  width: 70,
                  height: 70,
                  fit: BoxFit.contain,
                  filterQuality: FilterQuality.medium,
                ),
              ],
            ),
            const SizedBox(width: 8),
            // [ConstrainedBox(maxWidth: 242)] = 320 − logo(70) − gap(8):
            // de tekst-kolom mag nooit de balkbreedte overschrijden
            // (met een brede test-font zou de vaste breedte anders met
            // ~3px overlopen). GEEN [Flexible]/[Expanded] hier: de
            // AppBar-title-spoelt onbeperkte breedte door, waar flex
            // een harde layout-error van maakt (header verdwijnt).
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 242),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SizedBox(height: 5),
                  Text(
                    'KitchenSync',
                    style: theme.textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.3,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  Text(
                    pageTitle,
                    textAlign: TextAlign.center,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        automaticallyImplyLeading: automaticallyImplyLeading,
        leading: onBack != null && automaticallyImplyLeading
            ? IconButton(
                icon: const Icon(Icons.arrow_back),
                tooltip: 'Terug',
                onPressed: onBack,
              )
            : null,
        title: header(context, pageTitle),
        actions: [
          // [Builder] = een context *onder* de [Scaffold] (deze [AppShell]
          // is een StatelessWidget die de Scaffold zelf aanmaakt — een
          // directe `Scaffold.of(context)` zou de parent-context zoeken
          // en de Scaffold missen).
          Builder(
            builder: (menuContext) => IconButton(
              icon: const Icon(Icons.menu),
              tooltip: 'Menu',
              onPressed: () => Scaffold.of(menuContext).openEndDrawer(),
            ),
          ),
        ],
      ),
      endDrawer: _AppMenuDrawer(
        pageTitle: pageTitle,
        menuItems: menuItems,
        onSettings: onSettings,
        onLogout: onLogout,
        drawerAvatar: drawerAvatar,
      ),
      bottomNavigationBar: bottomBar,
      floatingActionButton: floatingActionButton,
      body: body,
    );
  }
}

/// De end-drawer achter de hamburger: navigatie-items, dan
/// "Instellingen", en (als ingelogd) "Uitloggen" als **laatste item,
/// onderaan** het menu — met bevestigingsdialoog vóór de call.
class _AppMenuDrawer extends StatelessWidget {
  const _AppMenuDrawer({
    required this.pageTitle,
    required this.menuItems,
    required this.onSettings,
    required this.onLogout,
    this.drawerAvatar,
  });

  final String pageTitle;

  final List<AppMenuItem> menuItems;
  final VoidCallback? onSettings;
  final Future<void> Function()? onLogout;
  final Widget? drawerAvatar;

  /// Bevestigingsdialoog vóór `POST /auth/logout` (zelfde tekst als de
  /// "Sessie"-sectie in de instellingen). De drawer sluit eerst; de
  /// bevestiging roept [onLogout] aan. De navigatie terug naar het
  /// loginscherm (pop-tot-root) doet [MyApp] zelf via de [SessionState] —
  /// hier niet vooraf doen, want dat zou vanuit een gepusht scherm
  /// (bv. profiel) eerst even het dashboard laten flitsen.
  Future<void> _confirmLogout(BuildContext context) async {
    Scaffold.of(context).closeEndDrawer();
    final confirmed = await AppConfirmDialog.show(
      context,
      title: 'Uitloggen?',
      message:
          'Je refresh-sessie wordt voor dit huishouden ingetrokken. '
          'Je kunt gerust weer inloggen.',
      confirmLabel: 'Uitloggen',
      danger: true,
    );
    if (!confirmed) return;
    // [onLogout] is een zelfstandige callback (`logoutWithFeedback` met de
    // [HomeScaffold]-context) die z'n eigen context-veiligheid regelt — hier
    // dus géén `context.mounted`-check: [context] is de *drawer*-context,
    // die door de `closeEndDrawer()` hierboven al gedisposed is en het zou
    // de call ten onrechte blokkeren.
    await onLogout!();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final error = theme.colorScheme.error;
    return Drawer(
      child: SafeArea(
        child: Column(
          children: [
            const SizedBox(height: 8),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
              child: Text(
                'Menu',
                style: theme.textTheme.labelLarge?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                  letterSpacing: 1.1,
                ),
              ),
            ),
            // Scrollbaar middendeel: de avatar én de navigatie-tabs.
            // [SingleChildScrollView] + [Column] (niet [ListView]): het menu
            // is een vaste, korte lijst en [Column] bouwt al zijn kinderen
            // *eager* — een lazy [ListView] bouwt items ver buiten de viewport
            // niet, waardoor items op kleine schermen uit de boom verdwenen.
            // Scroll gedrag blijft identiek (SingleChildScrollView).
            Expanded(
              child: SingleChildScrollView(
                padding: EdgeInsets.zero,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (drawerAvatar != null) ...[
                      drawerAvatar!,
                      const Divider(indent: 16, endIndent: 16),
                    ],
                    for (final item in menuItems)
                      ListTile(
                        leading: Icon(item.icon),
                        title: Text(item.label),
                        selected: item.label == pageTitle,
                        onTap: item.onTap == null
                            ? null
                            : () {
                                Scaffold.of(context).closeEndDrawer();
                                item.onTap!();
                              },
                      ),
                  ],
                ),
              ),
            ),
            // Instellingen: altijd zichtbaar onderaan het menu (gepind, buiten
            // de scrollbare lijst) — op elk scherm bereikbaar, ook op kleine
            // schermen waar de tabs erboven scrollen.
            if (menuItems.isNotEmpty)
              const Divider(indent: 16, endIndent: 16),
            ListTile(
              leading: const Icon(Icons.settings_outlined),
              title: const Text('Instellingen'),
              selected: pageTitle == 'Instellingen',
              onTap: () {
                Scaffold.of(context).closeEndDrawer();
                onSettings?.call();
              },
            ),
            // Uitloggen: laatste item, onderaan het menu (gepind via
            // de Column — buiten de scrollbare lijst).
            if (onLogout != null) ...[
              const Divider(indent: 16, endIndent: 16),
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: ListTile(
                  leading: Icon(Icons.logout, color: error),
                  title: Text(
                    'Uitloggen',
                    style: TextStyle(color: error, fontWeight: FontWeight.w600),
                  ),
                  onTap: () => _confirmLogout(context),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
