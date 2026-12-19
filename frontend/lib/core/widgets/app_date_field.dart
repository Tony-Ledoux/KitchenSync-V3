import 'package:flutter/material.dart';

import 'package:frontend/core/validators/validators.dart';

import 'app_text_field.dart';

/// Herbruikbare datum-veld: read-only [AppTextField] + native datepicker +
/// optionele "Wissen"-knop.
///
/// Deelt de toon- (dd/mm/jjjj) en server- (ISO yyyy-MM-dd) conversie die
/// anders dubbel bestond in de profiel- én kindprofiel-formulieren.
///
/// [controller] toont de huidige waarde; [onChanged] krijgt de gekozen
/// [DateTime] (of `null` bij wissen). De interne toontekst wordt op
/// [controller] bijgewerkt.
///
/// Het veld zelf is **niet** in een omringende `InkWell` geplaatst — de tap
/// zit op het veld zelf ([AppTextField.onTap]), anders verliest het veld de
/// gesture-arena.
class AppDateField extends StatefulWidget {
  const AppDateField({
    super.key,
    required this.controller,
    required this.label,
    this.icon = Icons.cake_outlined,
    this.hint = 'dd/mm/jjjj',
    this.helper,
    this.helpText = 'Kies de datum',
    this.allowClear = true,
    this.enabled = true,
    this.onChanged,
    this.firstDate,
    this.lastDate,
    this.validator,
  });

  /// Bestuurt de toontekst (dd/mm/jjjj).
  final TextEditingController controller;

  final String label;
  final IconData icon;
  final String? hint;
  final String? helper;

  /// De uitlegregel in de native datepicker (bv. "Kies de geboortedatum").
  final String helpText;

  /// `true` = een "Wissen"-knop tonen (als er een waarde staat).
  final bool allowClear;

  /// `false` = veld + picker uitgeschakeld (bijv. tijdens "bewaren").
  final bool enabled;

  /// Picker-grenzen (default: 1900 → vandaag, bv. geboortedata). Voor
  /// vervaldatums: `lastDate` op een toekomstige datum (v0.1.29).
  final DateTime? firstDate;
  final DateTime? lastDate;

  /// Geroepen met de gekozen datum, of `null` bij wissen.
  final ValueChanged<DateTime?>? onChanged;

  /// Alleen zinvol in een [Form]: maakt het veld een [TextFormField]
  /// (zie [AppTextField.validator], bv. [Validators.dmyDate]).
  final Validator? validator;

  @override
  State<AppDateField> createState() => _AppDateFieldState();
}

class _AppDateFieldState extends State<AppDateField> {
  @override
  void initState() {
    super.initState();
    // Parse de bestaande toontekst (dd/mm/jjjj) zodat de picker op de
    // huidige datum begint.
    _date = _parseDisplay(widget.controller.text);
  }

  DateTime? _date;

  /// `dd/mm/jjjj` (leeg bij `null`) — toonvorm; de server spreekt ISO.
  String _format(DateTime d) =>
      '${d.day.toString().padLeft(2, '0')}/'
      '${d.month.toString().padLeft(2, '0')}/${d.year}';

  DateTime? _parseDisplay(String text) {
    final parts = text.trim().split('/');
    if (parts.length != 3) return null;
    final day = int.tryParse(parts[0]);
    final month = int.tryParse(parts[1]);
    final year = int.tryParse(parts[2]);
    if (day == null || month == null || year == null) return null;
    return DateTime(year, month, day);
  }

  Future<void> _pick() async {
    final now = DateTime.now();
    final first = widget.firstDate ?? DateTime(1900);
    final last = widget.lastDate ?? now;
    // initialDate binnen de grenzen houden (showDatePicker assert dat).
    final initial = (_date ?? now);
    final initialClamped = initial.isBefore(first)
        ? first
        : (initial.isAfter(last) ? last : initial);
    final picked = await showDatePicker(
      context: context,
      initialDate: initialClamped,
      firstDate: first,
      lastDate: last,
      helpText: widget.helpText,
    );
    if (picked == null) return;
    widget.controller.text = _format(picked);
    _date = picked;
    // Direct herbouwen: de "Wissen"-suffix moet direct verschijnen
    // (vóór een eventuele rebuild van de roepende pagina).
    setState(() {});
    widget.onChanged?.call(picked);
  }

  void _clear() {
    widget.controller.clear();
    _date = null;
    // Direct herbouwen: de "Wissen"-suffix verdwijnt direct.
    setState(() {});
    widget.onChanged?.call(null);
  }

  @override
  Widget build(BuildContext context) {
    final hasValue = widget.controller.text.trim().isNotEmpty;
    // Geen aparte "Wissen"-knop in een Row (die knijpt op smal scherm):
    // de clear-actie is de suffixIcon van het veld zelf (de bestaande
    // suffixIcon/onSuffixIconTap-plumbing van [AppTextField]) — het
    // veld houdt zijn volledige breedte, altijd.
    return _DateFieldView(
      controller: widget.controller,
      label: widget.label,
      icon: widget.icon,
      hint: widget.hint,
      helper: widget.helper,
      enabled: widget.enabled,
      onTap: widget.enabled ? _pick : null,
      suffixIcon: widget.allowClear && hasValue ? Icons.close : null,
      onSuffixIconTap: widget.enabled ? _clear : null,
      validator: widget.validator,
    );
  }
}

/// Dunne wrapper rond een read-only [AppTextField] (geïmporteerd via de
/// bestaande core-widget) zodat [AppDateField] de tap-afhandeling kan
/// injecteren zonder de field-configuratie te dupliceren.
class _DateFieldView extends StatelessWidget {
  const _DateFieldView({
    required this.controller,
    required this.label,
    required this.icon,
    this.hint,
    this.helper,
    required this.enabled,
    this.onTap,
    this.suffixIcon,
    this.onSuffixIconTap,
    this.validator,
  });

  final TextEditingController controller;
  final String label;
  final IconData icon;
  final String? hint;
  final String? helper;
  final bool enabled;
  final VoidCallback? onTap;
  final Validator? validator;

  /// De "Wissen"-action (optioneel; alleen als er een waarde staat).
  final IconData? suffixIcon;
  final VoidCallback? onSuffixIconTap;

  @override
  Widget build(BuildContext context) {
    return AppTextField(
      controller: controller,
      label: label,
      icon: icon,
      hint: hint,
      helper: helper,
      readOnly: true,
      onTap: onTap,
      suffixIcon: suffixIcon,
      onSuffixIconTap: onSuffixIconTap,
      validator: validator,
    );
  }
}
