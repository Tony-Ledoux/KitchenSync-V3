import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:frontend/core/validators/validators.dart';

import 'app_text_field.dart';

/// Herbruikbaar wachtwoordveld: een [AppTextField] met ingebouwde
/// show/hide-toggle. De toggle-toestand hoort bij het veld zelf, niet bij
/// het scherm dat het toont — elk scherm had vroeger zijn eigen `_obscure`
/// state + suffix-icon-plumbing.
///
/// [toggleVisibility] = `false` → het veld blijft altijd obscured, zonder
/// de show/hide-knop (optioneel: uitzetten voor velden waar de gebruiker
/// de inhoud liever niet onthuld wil hebben).
class AppPasswordField extends StatefulWidget {
  const AppPasswordField({
    super.key,
    required this.controller,
    required this.label,
    this.error,
    this.hint,
    this.helper,
    this.textInputAction,
    this.autofillHints,
    this.onSubmitted,
    this.onChanged,
    this.icon = Icons.lock_outline,
    this.toggleVisibility = true,
    this.inputFormatters,
    this.validator,
  });

  final TextEditingController controller;
  final String label;
  final String? error;
  final String? hint;
  final String? helper;
  final TextInputAction? textInputAction;
  final Iterable<String>? autofillHints;
  final ValueChanged<String>? onSubmitted;
  final ValueChanged<String>? onChanged;

  /// Prefix-icoon (standaard: slot).
  final IconData icon;

  /// Toon de show/hide-toggle. `false` → altijd obscured, géén toggle.
  final bool toggleVisibility;
  final List<TextInputFormatter>? inputFormatters;

  /// Alleen zinvol in een [Form]: maakt dit een [TextFormField] met
  /// validator (zie [Validators]).
  final Validator? validator;

  @override
  State<AppPasswordField> createState() => _AppPasswordFieldState();
}

class _AppPasswordFieldState extends State<AppPasswordField> {
  bool _obscure = true;

  @override
  Widget build(BuildContext context) {
    return AppTextField(
      controller: widget.controller,
      label: widget.label,
      error: widget.error,
      hint: widget.hint,
      helper: widget.helper,
      icon: widget.icon,
      textInputAction: widget.textInputAction,
      autofillHints: widget.autofillHints,
      onSubmitted: widget.onSubmitted,
      onChanged: widget.onChanged,
      inputFormatters: widget.inputFormatters,
      validator: widget.validator,
      obscure: !widget.toggleVisibility || _obscure,
      suffixIcon: widget.toggleVisibility
          ? (_obscure ? Icons.visibility_outlined : Icons.visibility_off_outlined)
          : null,
      onSuffixIconTap: () => setState(() => _obscure = !_obscure),
    );
  }
}
