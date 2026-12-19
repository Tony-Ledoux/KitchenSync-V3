import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:frontend/core/validators/validators.dart';

/// Gedeelde tekstveld-widget: label, iconen, foutmelding en
/// optionele "show/hide" voor wachtwoorden.
///
/// Met een [validator] rendert het veld een [TextFormField] — bedoeld
/// voor gebruik in een [Form] (de submit-knop roept `validate()` aan;
/// met [AutovalidateMode.onUserInteraction] verdwijnen fouten live
/// tijdens het bijwerken). Zonder [validator] blijft het een gewone
/// [TextField] (zoekvelden, read-only picker-rijen, …).
///
/// [error] toont een *server*-fout direct onder het veld (bv. een
/// `409` uit de API); de validator-fout van het [Form] wint als
/// beide tegelijk aanwezig zijn.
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
    this.inputFormatters,
    this.validator,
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
  final List<TextInputFormatter>? inputFormatters;

  /// Alleen zinvol in een [Form]: maakt dit een [TextFormField] en
  /// laat de validator de foutmelding beheren (zie [Validators]).
  final Validator? validator;

  @override
  Widget build(BuildContext context) {
    final decoration = InputDecoration(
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
      border: const OutlineInputBorder(),
    );
    final textCapitalization =
        maxLines > 1 ? TextCapitalization.sentences : TextCapitalization.none;
    if (validator == null) {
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
        inputFormatters: inputFormatters,
        textCapitalization: textCapitalization,
        decoration: decoration,
      );
    }
    return TextFormField(
      controller: controller,
      obscureText: obscure,
      keyboardType: keyboardType,
      textInputAction: textInputAction,
      maxLines: maxLines,
      readOnly: readOnly,
      onTap: onTap,
      autofillHints: autofillHints,
      onFieldSubmitted: onSubmitted,
      onChanged: onChanged,
      inputFormatters: inputFormatters,
      textCapitalization: textCapitalization,
      decoration: decoration,
      validator: validator,
    );
  }
}
