import 'package:flutter/material.dart';

/// Gedeelde primaire knop met ingebouwde "laden"-toestand
/// (spinner vervangt de label; knop wordt uitgeschakeld).
class AppButton extends StatelessWidget {
  const AppButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.loading = false,
    this.expanded = true,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final bool loading;
  final bool expanded;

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
        label: Text(loading ? 'Even geduld…' : label),
      ),
    );
  }
}
