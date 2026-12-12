import 'package:flutter/material.dart';

/// Type van een app-brede melding.
enum SnackbarType { success, error }

/// Eén centrale plek voor alle snackbars (in plaats van verspreide
/// `ScaffoldMessenger`-blokken):
///
/// ```dart
/// AppSnackbar.showSuccess(context, 'Succesvol afgemeld.');
/// AppSnackbar.showError(context, 'Wisselen mislukte: ${e.message}');
/// ```
///
/// Kleurconventie: **groen = succes**, **rood = fout**. Het rood volgt de
/// themekleuren (`errorContainer`), het groen is vast (thema-onafhankelijk,
/// zodat "groen = ok" overal hetzelfde is).
class AppSnackbar {
  AppSnackbar._();

  /// Groene succes-melding (standaard 3 s zichtbaar).
  static void showSuccess(
    BuildContext context,
    String message, {
    Duration? duration,
  }) =>
      show(context, message, SnackbarType.success, duration: duration);

  /// Rode fout-melding (standaard 5 s zichtbaar — fouten lezen mensen
  /// trager en moeten niet te snel verdwijnen).
  static void showError(
    BuildContext context,
    String message, {
    Duration? duration,
  }) =>
      show(context, message, SnackbarType.error, duration: duration);

  static void show(
    BuildContext context,
    String message,
    SnackbarType type, {
    Duration? duration,
  }) {
    final theme = Theme.of(context);
    final isError = type == SnackbarType.error;
    final background =
        isError ? theme.colorScheme.errorContainer : _successBackground;
    final foreground =
        isError ? theme.colorScheme.onErrorContainer : Colors.white;

    // Eén actieve snackbar per keer: vóór we tonen, verdwijnt de oude.
    final messenger = ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar();

    messenger.showSnackBar(SnackBar(
      content: Row(
        children: [
          Icon(
            isError ? Icons.error_outline : Icons.check_circle,
            size: 20,
            color: foreground,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              message,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: foreground,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
        ],
      ),
      backgroundColor: background,
      behavior: SnackBarBehavior.floating,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      duration:
          duration ?? (isError ? const Duration(seconds: 5) : const Duration(seconds: 3)),
    ));
  }

  /// Vast groen voor succes — bewust géén themakleuren, zodat "groen = ok"
  /// in licht én donker thema dezelfde herkenbare tint is.
  static const Color _successBackground = Color(0xFF2E7D32);
}
