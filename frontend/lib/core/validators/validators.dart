import 'package:flutter/widgets.dart';

import 'package:frontend/core/data/api_config.dart';

/// Validator voor een [TextFormField] in een [Form]: retourneert `null` als
/// de waarde geldig is, anders de (Nederlandse) foutmelding.
///
/// Gebruik: velden met een [validator] horen in een [Form] met een
/// `GlobalKey<FormState>`; de submit-knop roept `validate()` aan. Zo
/// verdwijnen de handmatige `_error`-state + `onChanged`-wissen-patronen
/// uit de formulieren — de fouten worden door het veld zelf getoond en
/// bij [AutovalidateMode.onUserInteraction] live gecorrigeerd.
typedef Validator = String? Function(String? value);

/// Herbruikbare validators voor de formulieren in de app.
///
/// Elke factory retourneert een [Validator]; combineer meerdere met
/// [Validators.compose] (eerste fout wint). De meldingen volgen de
/// bestaande Nederlandse teksten van de schermen.
abstract final class Validators {
  Validators._();

  /// Leeg (of alleen spaties) = fout.
  static Validator required({required String message}) =>
      (value) => (value ?? '').trim().isEmpty ? message : null;

  /// E-mailadres. Standaard streng (`[^@\s]+@[^@\s]+\.[^@\s]+`); met
  /// [loose] de losse vorm-check (`@` én `.` aanwezig — zoals de
  /// uitnodigingsdialoog die vroeger had).
  static Validator email({
    String requiredMessage = 'E-mail is verplicht.',
    String invalidMessage = 'Voer een geldig e-mailadres in.',
    bool loose = false,
  }) {
    return (value) {
      final v = (value ?? '').trim();
      if (v.isEmpty) return requiredMessage;
      final ok = loose
          ? (v.contains('@') && v.contains('.'))
          : _emailPattern.hasMatch(v);
      return ok ? null : invalidMessage;
    };
  }

  static final RegExp _emailPattern = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$');

  /// Wachtwoord: verplicht + minimaal [minLength] tekens.
  static Validator password({
    int minLength = 8,
    String requiredMessage = 'Wachtwoord is verplicht.',
    String? tooShortMessage,
  }) {
    return (value) {
      final pw = value ?? '';
      if (pw.isEmpty) return requiredMessage;
      if (pw.length < minLength) {
        return tooShortMessage ?? 'Wachtwoord moet minstens $minLength tekens zijn.';
      }
      return null;
    };
  }

  /// Bevestigingsveld: moet overeenkomen met de waarde van [other]
  /// (leest die op validatie-moment, dus altijd actueel).
  static Validator confirmPassword(
    TextEditingController other, {
    String requiredMessage = 'Herhaal het wachtwoord.',
    String mismatchMessage = 'Wachtwoorden komen niet overeen.',
  }) {
    return (value) {
      final confirm = value ?? '';
      if (confirm.isEmpty) return requiredMessage;
      return confirm != other.text ? mismatchMessage : null;
    };
  }

  /// Waarde moet verschillen van die van [other] (bv. nieuw ≠ oud).
  static Validator notEqualTo(
    TextEditingController other, {
    required String message,
  }) =>
      (value) => (value ?? '') == other.text ? message : null;

  /// 6-cijferige code uit de e-mail.
  static Validator sixDigitCode({
    String message = 'Voer de 6-cijferige code uit de e-mail in.',
  }) =>
      (value) =>
          RegExp(r'^\d{6}$').hasMatch((value ?? '').trim()) ? null : message;

  /// Positief getal; decimaal mag met punt of komma. Leeg is alleen
  /// fout als [allowEmpty] `false` is (default). [maxExclusive] blokkeert
  /// "alles of meer" (bv. verbruiken/splitsen: kleiner dan de voorraad).
  static Validator positiveNumber({
    bool allowEmpty = false,
    String? emptyMessage,
    String invalidMessage = 'Het aantal moet een getal zijn.',
    String notPositiveMessage = 'Het aantal moet groter dan 0 zijn.',
    double? maxExclusive,
    String? maxMessage,
  }) {
    return (value) {
      final raw = (value ?? '').trim();
      if (raw.isEmpty) {
        return allowEmpty ? null : (emptyMessage ?? 'Vul een aantal in.');
      }
      final parsed = double.tryParse(raw.replaceAll(',', '.'));
      if (parsed == null) return invalidMessage;
      if (parsed <= 0) return notPositiveMessage;
      if (maxExclusive != null && parsed >= maxExclusive) {
        return maxMessage ?? 'Dat is alles of meer.';
      }
      return null;
    };
  }

  /// Heel getal binnen [min]..[max] (inclusief). Leeg is alleen fout
  /// als [allowEmpty] `false` is (default).
  static Validator positiveInt({
    int min = 1,
    int? max,
    bool allowEmpty = false,
    String requiredMessage = 'Minimaal 1 portie.',
    String? invalidMessage,
    String? maxMessage,
  }) {
    return (value) {
      final raw = (value ?? '').trim();
      if (raw.isEmpty) {
        return allowEmpty ? null : requiredMessage;
      }
      final parsed = int.tryParse(raw);
      if (parsed == null || parsed < min) {
        return invalidMessage ?? requiredMessage;
      }
      if (max != null && parsed > max) {
        return maxMessage ?? 'Maximaal $max.';
      }
      return null;
    };
  }

  /// Optioneel aantal minuten: leeg = ok, anders een heel getal ≥ 0.
  static Validator nonNegativeInt({
    String invalidMessage = 'Vul een geldig aantal minuten in (0 of hoger).',
  }) {
    return (value) {
      final raw = (value ?? '').trim();
      if (raw.isEmpty) return null;
      final parsed = int.tryParse(raw);
      return (parsed == null || parsed < 0) ? invalidMessage : null;
    };
  }

  /// Datum in toonvorm `dd/mm/jjjj` (zoals [AppDateField] die toont).
  /// Leeg is alleen fout als [allowEmpty] `false` is. Een ongeldige
  /// vorm (niet 3 delen, niet-numeriek of onmogelijke datum zoals
  /// 31/02) geeft [invalidMessage].
  static Validator dmyDate({
    bool allowEmpty = true,
    String emptyMessage = 'Kies eerst een datum.',
    String invalidMessage = 'Herkenbare datum (dd/mm/jjjj) nodig.',
  }) {
    return (value) {
      final raw = (value ?? '').trim();
      if (raw.isEmpty) return allowEmpty ? null : emptyMessage;
      final parts = raw.split('/');
      if (parts.length != 3) return invalidMessage;
      final day = int.tryParse(parts[0]);
      final month = int.tryParse(parts[1]);
      final year = int.tryParse(parts[2]);
      if (day == null || month == null || year == null) return invalidMessage;
      // DateTime normaliseert stilletjes (31/02 → 2/03); vergelijk de
      // componenten terug om onmogelijke data te weigeren.
      final parsed = DateTime(year, month, day);
      return (parsed.year == year && parsed.month == month && parsed.day == day)
          ? null
          : invalidMessage;
    };
  }

  /// URL die met `http://` of `https://` begint.
  static Validator httpUrl({
    String message =
        'De base-URL moet beginnen met http:// of https:// (bv. https://api.openai.com/v1).',
  }) {
    return (value) {
      final v = (value ?? '').trim();
      return (v.startsWith('http://') || v.startsWith('https://')) ? null : message;
    };
  }

  /// Volledige gateway-URL-check (host + schema; zie [ApiConfig]).
  static Validator url({
    String message = 'Voer een geldige URL in, bijv. http://localhost:8080',
  }) =>
      (value) => ApiConfig.isValidBaseUrl(value ?? '') ? null : message;

  /// Maximaal [max] tekens (na trim).
  static Validator maxLength(int max, String message) =>
      (value) => (value ?? '').trim().length > max ? message : null;

  /// Meerdere validators op één veld: de **eerste** fout wint.
  static Validator compose(List<Validator> validators) => (value) {
        for (final validator in validators) {
          final error = validator(value);
          if (error != null) return error;
        }
        return null;
      };
}
