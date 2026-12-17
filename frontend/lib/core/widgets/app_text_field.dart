import 'package:flutter/material.dart';

/// Gedeelde tekstveld-widget: label, iconen, foutmelding en
/// optionele "show/hide" voor wachtwoorden.
class AppTextField extends StatelessWidget {
  const AppTextField({
    super.key,
    this.controller,
    required this.label,
    this.helper,
    this.error,
    this.hint,
    this.icon,
    this.obscure = false,
    this.keyboardType,
    this.textInputAction,
    this.maxLines = 1,
    this.readOnly = false,
    this.onTap,
    this.autofillHints,
    this.suffixIcon,
    this.onSuffixIconTap,
    this.onSubmitted,
    this.onChanged,
  });

  /// `null` = onbestuurd veld (alleen tonen/klikken — bv. een "Kies…"
  /// rij die een picker opent; [onTap] doet het werk, géén invoer).
  final TextEditingController? controller;
  final String label;
  final String? helper;
  final String? error;
  final String? hint;
  final IconData? icon;
  final IconData? suffixIcon;
  final VoidCallback? onSuffixIconTap;
  final bool obscure;
  final TextInputType? keyboardType;
  final TextInputAction? textInputAction;
  final int maxLines;

  /// `true` = waarde alleen via de suffix-action/extern veranderen
  /// (bv. de geboortedatum: tap → datepicker).
  final bool readOnly;

  /// Tap op het veld (ook op de label/decoratie): de kanonieke manier om
  /// een read-only veld aan een dialoog te koppelen. Niet via een
  /// omringende `InkWell` — die verliest de gesture-arena van het veld.
  final VoidCallback? onTap;
  final Iterable<String>? autofillHints;
  final ValueChanged<String>? onSubmitted;
  final ValueChanged<String>? onChanged;

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: controller,
      obscureText: obscure,
      keyboardType: keyboardType,
      textInputAction: textInputAction,
      maxLines: maxLines,
      readOnly: readOnly,
      onTap: onTap,
      autofillHints: autofillHints,
      onSubmitted: onSubmitted,
      onChanged: onChanged,
      textCapitalization: maxLines > 1 ? TextCapitalization.sentences : TextCapitalization.none,
      decoration: InputDecoration(
        labelText: label,
        helperText: error == null ? helper : null,
        errorText: error,
        hintText: hint,
        prefixIcon: icon == null ? null : Icon(icon),
        suffixIcon: suffixIcon == null
            ? null
            : InkWell(
                onTap: onSuffixIconTap,
                child: Padding(
                  padding: const EdgeInsets.all(6),
                  child: Icon(suffixIcon),
                ),
              ),
        border: OutlineInputBorder(),
      ),
    );
  }
}
