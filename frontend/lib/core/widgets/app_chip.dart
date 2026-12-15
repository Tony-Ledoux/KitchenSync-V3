import 'package:flutter/material.dart';

/// Herbruikbare, verwijderbare chip met een optionele "avatar" (icoon of
/// emoji-widget) links van het label.
///
/// Vervangt de in profielen én kindprofielen herhaalde `Chip(label, avatar,
/// onDeleted)`-blokken: allergen-chips (met [AllergenIcon]) en
/// te-venijden-product-chips (zonder avatar) delen één bouwsteen.
class AppChip extends StatelessWidget {
  const AppChip({
    super.key,
    required this.label,
    this.avatar,
    this.onDeleted,
  });

  /// De tekende label (naam van het allergeen/product).
  final String label;

  /// Optieel icoon/emoji-widget vóór het label (bv. een [AllergenIcon]).
  final Widget? avatar;

  /// `null` = niet verwijdertbaar (alleen tonen).
  final VoidCallback? onDeleted;

  @override
  Widget build(BuildContext context) {
    return Chip(
      label: Text(label),
      avatar: avatar,
      onDeleted: onDeleted,
    );
  }
}
