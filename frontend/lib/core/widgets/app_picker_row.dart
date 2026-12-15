import 'package:flutter/material.dart';

/// Herbruikbare, selecteerbare rij voor kieslijsten (allergenen,
/// producten, …): optionele afbeelding/icoon links, titel + optionele
/// subtitle, en een selectie-indicator rechts.
///
/// Dit is de rij die de allergen- én product-picker elk zelf implementeerde
/// (`ListTile(dense, leading, trailing: check-circle)`) — nu één bouwsteen
/// met dezelfde vorm en gedrag overal. [leading] is een vrije widget
/// (bv. [AllergenIcon] of een productfoto); `null` = géén pictogram.
class AppPickerRow extends StatelessWidget {
  const AppPickerRow({
    super.key,
    required this.title,
    this.subtitle,
    this.leading,
    required this.selected,
    required this.onTap,
  });

  /// Hoofdtekst van de rij (naam van het item).
  final String title;

  /// Optionele uitleg onder de titel (bv. allergenvoorbeelden of de
  /// productcategorie).
  final String? subtitle;

  /// Pictogram/afbeelding links van de titel; `null` = géén.
  final Widget? leading;

  /// `true` = het item staat in de selectie (gevulde check).
  final bool selected;

  /// Tap-actie (doorgaans: toggle in de werkselectie van de picker).
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ListTile(
      dense: true,
      title: Text(title),
      subtitle: subtitle == null ? null : Text(subtitle!),
      leading: leading,
      trailing: Icon(
        selected ? Icons.check_circle : Icons.circle_outlined,
        size: 20,
        color: selected ? theme.colorScheme.primary : theme.colorScheme.outline,
      ),
      onTap: onTap,
    );
  }
}
