import 'package:flutter/material.dart';

import 'package:frontend/core/data/api_exception.dart';
import 'package:frontend/core/widgets/app_snackbar.dart';

import 'auth_service.dart';

/// `POST /auth/logout` + gebruikersfeedback (snackbar) in één deelbare
/// functie. Gebruikt door de "Sessie"-sectie van het instellingenscherm
/// én het "Uitloggen"-item in het hamburgermenu ([AppShell]).
///
/// De navigatie terug naar het loginscherm doet [MyApp] via de
/// [SessionState] (pop-tot-root); de snackbar is app-breed
/// (`ScaffoldMessenger`) en blijft dus zichtbaar.
Future<void> logoutWithFeedback(BuildContext context, AuthService auth) async {
  try {
    await auth.logout();
  } on ApiException catch (e) {
    if (!context.mounted) return;
    AppSnackbar.showError(context, 'Uitloggen mislukte: ${e.message}');
    return;
  } catch (_) {
    if (!context.mounted) return;
    AppSnackbar.showError(context, 'Uitloggen mislukte. Probeer het opnieuw.');
    return;
  }
  if (!context.mounted) return;
  AppSnackbar.showSuccess(context, 'Succesvol afgemeld.');
}
