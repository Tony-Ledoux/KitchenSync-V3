import 'package:flutter/material.dart';

import 'package:frontend/core/widgets/app_date_field.dart';
import 'package:frontend/core/widgets/app_text_field.dart';

/// Identiteitsblok van het profielscherm: naam (bewerkbaar),
/// e-mailadres (read-only + "Wijzigen"-knop via verificatie-flow) en
/// geboortedatum (optioneel, datepicker).
///
/// Alle [TextEditingController]s en de acties (e-mailwijziging,
/// datum-kies) worden door de [ProfilePage] bezeten — deze widget toont
/// alleen de velden en geeft invoer/acties terug via de callbacks.
class ProfileIdentitySection extends StatelessWidget {
  const ProfileIdentitySection({
    super.key,
    required this.nameController,
    required this.onNameChanged,
    required this.emailController,
    required this.onChangeEmail,
    required this.birthDateController,
    required this.onBirthDateChanged,
  });

  /// Naam (optioneel; `PATCH /auth/me` `name`).
  final TextEditingController nameController;

  /// Geroepen bij elke toetsaanslag op de naam — de pagina herbouwt zo de
  /// diff-bepaling (anders blijft "Bewaren" op de oude staat staan).
  final VoidCallback onNameChanged;

  /// E-mailadres (read-only; login-identiteit).
  final TextEditingController emailController;

  /// Geroepen op "Wijzigen" → [EmailChangeDialog] (verificatie-flow).
  final VoidCallback onChangeEmail;

  /// Geboortedatum (toonvorm dd/mm/jjjj; leeg = niet opgegeven).
  final TextEditingController birthDateController;

  /// Geroepen met de gekozen datum, of `null` bij wissen.
  final ValueChanged<DateTime?> onBirthDateChanged;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        AppTextField(
          controller: nameController,
          label: 'Naam',
          icon: Icons.person_outline,
          helper: 'Optioneel — wordt bijv. getoond bij "Maaltijd klaar" en in de app.',
          onChanged: (_) => onNameChanged(),
        ),
        const SizedBox(height: 16),
        // E-mail is read-only (API.md v0.1.13): het adres is de
        // login-identiteit en wijzigt alleen via de verificatie-flow
        // ("Wijzigen" → [EmailChangeDialog]: nieuw adres → code uit
        // de e-mail → bevestiging, waarna de sessie al bijgewerkt is).
        Row(
          children: [
            Expanded(
              child: AppTextField(
                controller: emailController,
                label: 'E-mail',
                icon: Icons.alternate_email,
                readOnly: true,
                helper:
                    'Wordt gebruikt voor inloggen en e-mails (uitnodigingen, reset). '
                    'Wijzigen verloopt via verificatie-e-mail.',
              ),
            ),
            const SizedBox(width: 8),
            TextButton(
              onPressed: onChangeEmail,
              child: const Text('Wijzigen'),
            ),
          ],
        ),
        const SizedBox(height: 16),
        // Geboortedatum: optioneel; tap op het veld → native datepicker.
        // Het veld zelf is niet in een omringende `InkWell` geplaatst —
        // de tap zit op het veld zelf (anders verliest het de arena).
        AppDateField(
          controller: birthDateController,
          label: 'Geboortedatum',
          icon: Icons.cake_outlined,
          hint: 'dd/mm/jjjj',
          helpText: 'Kies de geboortedatum',
          onChanged: onBirthDateChanged,
        ),
      ],
    );
  }
}
