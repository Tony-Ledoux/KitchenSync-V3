import 'package:flutter/material.dart';

import 'package:frontend/core/data/app_theme.dart';
import 'package:frontend/features/settings/widgets/settings_section.dart';

/// "Algemeen"-sectie (altijd zichtbaar, ook vóór aanmelden):
/// donkere-modus toggle + "Over de app".
class GeneralSection extends StatelessWidget {
  const GeneralSection({super.key});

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
