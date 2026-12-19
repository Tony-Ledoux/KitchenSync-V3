import 'package:flutter/material.dart';

/// Gedeelde primaire knop met ingebouwde "laden"-toestand
/// (spinner vervangt de label; knop wordt uitgeschakeld).
///
/// [loadingLabel] dekt de varianten die overal handmatig met
/// `FilledButton.icon` + spinner-tertieër werden gebouwd (profiel-/AI-
/// save-balk, …) — één stijl, één gedrag.
class AppButton extends StatelessWidget {
  const AppButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.loading = false,
    this.expanded = true,
    this.loadingLabel = 'Even geduld…',
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final bool loading;
  final bool expanded;

  /// Label tijdens [loading] (standaard 'Even geduld…'; bv.
  /// 'Wordt bijgewerkt…' voor de profiel-save).
  final String loadingLabel;

  bool get _enabled => onPressed != null && !loading;

  @override
  Widget build(BuildContext context) {
    final width = expanded ? double.infinity : null;
    return SizedBox(
      width: width,
      height: 52,
      child: FilledButton.icon(
        onPressed: _enabled ? onPressed : null,
        icon: loading
            ? const SizedBox.square(
                dimension: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : icon == null
                ? const SizedBox.shrink()
                : Icon(icon),
        label: Text(loading ? loadingLabel : label),
      ),
    );
  }
}
