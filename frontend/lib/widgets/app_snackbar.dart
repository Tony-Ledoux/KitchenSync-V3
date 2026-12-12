import 'package:flutter/material.dart';

/// Type van een app-brede melding.
enum SnackbarType { success, error, warning, info }

/// Styling per type: kleur, icoon, standaard-duur.
class _SnackbarStyle {
  const _SnackbarStyle({
    required this.background,
    required this.foreground,
    required this.icon,
    required this.defaultDuration,
  });

  final Color background;
  final Color foreground;
  final IconData icon;
  final Duration defaultDuration;
}

/// Eén centrale plek voor alle snackbars (in plaats van verspreide
/// `ScaffoldMessenger`-blokken):
///
/// ```dart
/// AppSnackbar.showSuccess(context, 'Succesvol afgemeld.');
/// AppSnackbar.showError(context, 'Wisselen mislukte: ${e.message}');
/// AppSnackbar.showWarning(context, 'Sessie verloopt binnenkort.');
/// AppSnackbar.showInfo(context, 'Je bent nu lid van "Huis van Tony".');
/// ```
///
/// Kleurconventie: **groen = succes**, **rood = fout**, **amber = warning**,
/// **blauw = info**. De kleuren zijn vast (thema-onafhankelijk), zodat de
/// betekenis in licht én donker thema hetzelfde is.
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

  /// Amber warning-melding (standaard 5 s zichtbaar): iets is wel gebeurd
  /// maar verdient aandacht (bv. sessie bijna verlopen, data niet gesynchroniseerd).
  static void showWarning(
    BuildContext context,
    String message, {
    Duration? duration,
  }) =>
      show(context, message, SnackbarType.warning, duration: duration);

  /// Blauwe info-melding (standaard 4 s zichtbaar): neutrale context die
  /// de user goed om te weten is, zonder dat het succes of fout is.
  static void showInfo(
    BuildContext context,
    String message, {
    Duration? duration,
  }) =>
      show(context, message, SnackbarType.info, duration: duration);

  static void show(
    BuildContext context,
    String message,
    SnackbarType type, {
    Duration? duration,
  }) {
    final theme = Theme.of(context);
    final style = _style(type, theme);

    // Eén actieve snackbar per keer: vóór we tonen, verdwijnt de oude.
    final messenger = ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar();

    messenger.showSnackBar(SnackBar(
      content: Row(
        children: [
          Icon(
            style.icon,
            size: 20,
            color: style.foreground,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              message,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: style.foreground,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
        ],
      ),
      backgroundColor: style.background,
      behavior: SnackBarBehavior.floating,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      duration: duration ?? style.defaultDuration,
    ));
  }

  static _SnackbarStyle _style(SnackbarType type, ThemeData theme) {
    return switch (type) {
      // Groen = ok — bewust géén themakleuren, zodat "groen = ok"
      // in licht én donker thema dezelfde herkenbare tint is.
      SnackbarType.success => const _SnackbarStyle(
          background: Color(0xFF2E7D32),
          foreground: Colors.white,
          icon: Icons.check_circle,
          defaultDuration: Duration(seconds: 3),
        ),
      // Rood = fout — volgt wél de themakleuren, zodat het rood
      // in harmonie is met de rest van de UI.
      SnackbarType.error => _SnackbarStyle(
          background: theme.colorScheme.errorContainer,
          foreground: theme.colorScheme.onErrorContainer,
          icon: Icons.error_outline,
          defaultDuration: Duration(seconds: 5),
        ),
      // Amber = "let op" — lichte achtergrond, donkere tekst.
      SnackbarType.warning => const _SnackbarStyle(
          background: Color(0xFFF9A825),
          foreground: Color(0xFF26221A),
          icon: Icons.warning_amber_rounded,
          defaultDuration: Duration(seconds: 5),
        ),
      // Blauw = neutrale context.
      SnackbarType.info => const _SnackbarStyle(
          background: Color(0xFF1565C0),
          foreground: Colors.white,
          icon: Icons.info_outline,
          defaultDuration: Duration(seconds: 4),
        ),
    };
  }
}
