import 'package:flutter/material.dart';

import 'package:frontend/core/data/app_theme.dart';
import 'package:frontend/core/data/cache_config.dart';
import 'package:frontend/features/settings/widgets/settings_section.dart';

/// "Algemeen"-sectie (altijd zichtbaar, ook vóór aanmelden):
/// donkere-modus toggle + "Over de app".
class GeneralSection extends StatelessWidget {
  const GeneralSection({super.key});

  /// Toonbare TTL ("uit" / "30 sec" / "3 min").
  static String _formatTtl(Duration ttl) {
    if (ttl <= Duration.zero) return 'uit';
    if (ttl.inSeconds < 60) return '${ttl.inSeconds} sec';
    return '${ttl.inMinutes} min';
  }

  /// Keuze van de data-cache-TTL (product- en receptlijsten, lokaal
  /// bewaard via [CacheConfig]). Na "Bewaren" leegt
  /// [CacheConfig.setTtl] direct de caches, zodat de nieuwe TTL
  /// onmiddellijk geldt.
  void _showTtlDialog(BuildContext context) {
    // Niet-const: `Duration`-sleuten hebben een eigen `==`, dat mag
    // niet in een const-map.
    final options = <Duration, String>{
      Duration.zero: 'Uit — haal alles altijd live op',
      const Duration(seconds: 30): '30 seconden',
      const Duration(minutes: 1): '1 minuut',
      const Duration(minutes: 3): '3 minuten (standaard)',
      const Duration(minutes: 5): '5 minuten',
      const Duration(minutes: 10): '10 minuten',
    };

    // Buiten de builder: [StatefulBuilder] roept de builder-functie bij
    // elke herbuild opnieuw aan — een daarin gedeclareerde `var selected`
    // zou dan telkens opnieuw `CacheConfig.ttl` lezen en de radio-selectie
    // verliezen.
    var selected = CacheConfig.ttl;
    showDialog<void>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (builderContext, setDialogState) {
          return AlertDialog(
            title: const Text('Gegevens-cache (TTL)'),
            content: RadioGroup<Duration>(
              groupValue: selected,
              onChanged: (value) {
                if (value != null) {
                  setDialogState(() => selected = value);
                }
              },
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final option in options.entries)
                    RadioListTile<Duration>(
                      title: Text(option.value),
                      value: option.key,
                    ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(),
                child: const Text('Annuleren'),
              ),
              FilledButton(
                onPressed: () async {
                  // Messenger/navigator/theme vóór de await vangen (geen
                  // context over een async gap gebruiken).
                  final messenger = ScaffoldMessenger.of(builderContext);
                  final theme = Theme.of(builderContext);
                  final navigator = Navigator.of(dialogContext);
                  final error = await CacheConfig.setTtl(selected);
                  navigator.pop();
                  if (error != null) {
                    // Alleen bij een ongeldige waarde (de vaste keuzes
                    // vallen binnen de grenzen) — foutkleur conform
                    // AppSnackbar (rood = fout).
                    messenger.showSnackBar(SnackBar(
                      content: Text(
                        error,
                        style: theme.textTheme.bodyMedium,
                      ),
                      backgroundColor: theme.colorScheme.errorContainer,
                      behavior: SnackBarBehavior.floating,
                    ));
                  }
                },
                child: const Text('Bewaren'),
              ),
            ],
          );
        },
      ),
    );
  }

  /// "Over de app": versie en korte omschrijving — altijd bereikbaar,
  /// ook vóór aanmelden (de app is dan ook niet meer dan verbinding
  /// en weergave).
  void _showAbout(BuildContext context) {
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

  @override
  Widget build(BuildContext context) {
    // [AppTheme.notifier] luisteren is essentieel: na een toggle moet de
    // schakelaar de **nieuwe** waarde tonen — de [Switch] wordt hier dus
    // opnieuw aangemaakt. (In een statische, niet-luisterende widget zou
    // het framework de rebuild overslaan en de Switch de oude waarde
    // houden, waardoor een tweede tap óók op "aan" zou eindigen.)
    //
    // De toggle toont de **effectieve** donker/licht-status, niet de
    // opgeslagen modus: in systeemmodus hangt die af van het OS-brightness.
    // `platformBrightnessOf` registreert een dependency → herbouwt bij
    // systeemwissel terwijl de app openstaat.
    return ValueListenableBuilder<ThemeMode>(
      valueListenable: AppTheme.notifier,
      builder: (context, mode, _) {
        final isDark = switch (mode) {
          ThemeMode.dark => true,
          ThemeMode.light => false,
          ThemeMode.system =>
              MediaQuery.platformBrightnessOf(context) == Brightness.dark,
        };

        return SettingsSection(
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
            // Data-cache-TTL (product-/receptlijsten; ontlasting van de
            // rate-limited gateway). Leest [CacheConfig.notifier] zodat
            // de waarde direct herbouwt na een wijziging.
            ValueListenableBuilder<Duration>(
              valueListenable: CacheConfig.notifier,
              builder: (context, ttl, _) => SettingsTile(
                icon: Icons.sync_outlined,
                label: 'Gegevens-cache (TTL)',
                subtitle: 'Hoe lang product- en receptlijsten lokaal '
                    'worden bewaard (leeg bij eigen wijzigingen, '
                    'logout of huishoudenswissel)',
                value: _formatTtl(ttl),
                onTap: () => _showTtlDialog(context),
              ),
            ),
            const Divider(height: 1, indent: 16),
            SettingsTile(
              icon: Icons.info_outline,
              label: 'Over de app',
              subtitle: 'Versie en korte omschrijving',
              onTap: () => _showAbout(context),
            ),
          ],
        );
      },
    );
  }
}
