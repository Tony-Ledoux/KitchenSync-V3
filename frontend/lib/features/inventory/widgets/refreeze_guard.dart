import 'package:flutter/material.dart';

import 'package:frontend/core/data/api_exception.dart';
import 'package:frontend/core/widgets/app_confirm_dialog.dart';
import 'package:frontend/features/inventory/services/inventory_service.dart';

/// De **refreeze-guard** (API.md §6, v0.1.29) als één gedeelde helper:
/// probeer [call] eerst zonder bevestiging; bij `409
/// REFREEZE_CONFIRMATION_REQUIRED` toont deze de bevestigingsdialoog en
/// herhaalt met `confirmRefreeze: true`.
///
/// Gedeeld tussen de [ItemActionSheet] (volledige actiesheet) en de
/// quick-actions (verplaatsen/splitsen vanaf de item-kaart) — dezelfde
/// dialoog en retry-logica op één plek.
///
/// [call] krijgt de `confirmRefreeze`-waarde mee (eerste poging `false`,
/// retry `true`).
///
/// Retourneert:
/// - `true` — de call is geslaagd (eventueel na de refreeze-bevestiging);
/// - `false` — de user heeft de herinvriezing **geannuleerd** (géén
///   retry-uitgevoerd, géén melding getoond — de caller keert rustig
///   terug naar de vorm);
/// - andere [ApiException]'s en fouten **rethrow** de aanroeper, die de
///   fout-snackbar toont.
Future<bool> attemptWithRefreeze(
  BuildContext context,
  Future Function(bool confirmRefreeze) call,
) async {
  try {
    await call(false);
    return true;
  } on ApiException catch (e) {
    if (!InventoryService.isRefreezeRequired(e)) rethrow;
    // De dialoog heeft een live context nodig — bij een weggevallen
    // aanroeper is de herinvriezing zinneloos; we breken af.
    if (!context.mounted) return false;
    final ok = await AppConfirmDialog.show(
      context,
      title: 'Ontdooide product invriezen?',
      message:
          'Dit item is ontdooide. Herinvriezen wordt uit '
          'voedselveiligheidsoogpunt niet aangeraden — '
          'kwaliteit en bacteriegroei. Wil je het toch in de '
          'diepvriezer zetten?',
      confirmLabel: 'Toch invriezen',
      cancelLabel: 'Annuleren',
      danger: true,
    );
    if (!ok) return false;
    await call(true);
    return true;
  }
}
