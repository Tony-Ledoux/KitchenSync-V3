import 'package:flutter/material.dart';

/// Waar de nieuwe avatar vandaan komt (profielpagina, API.md §7).
///
/// [clear] is géén bron maar een actie (bestaande avatar wissen) en zit
/// hier zodat de kiesflow (showAvatarPicker) en de actie (profielpagina)
/// één keuzepunt delen.
enum AvatarSource { gallery, camera, clear }

/// Avatar-kiesdialoog: "Kies uit galerij", "Maak een foto" en — als de
/// user al een avatar heeft — "Avatar wissen".
///
/// Retourneert `null` bij annuleren; de profielpagina voert de werkelijke
/// actie uit (upload + `PATCH /auth/me`, of `avatarRef: ''` bij [AvatarSource.clear]).
Future<AvatarSource?> showAvatarPicker(
  BuildContext context, {
  required bool hasAvatar,
}) {
  return showModalBottomSheet<AvatarSource>(
    context: context,
    showDragHandle: true,
    builder: (dialogContext) {
      final theme = Theme.of(dialogContext);
      return SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Avatar wijzigen',
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 8),
              _OptionTile(
                context: dialogContext,
                icon: Icons.photo_library_outlined,
                label: 'Kies uit galerij',
                value: AvatarSource.gallery,
              ),
              const SizedBox(height: 4),
              _OptionTile(
                context: dialogContext,
                icon: Icons.photo_camera_outlined,
                label: 'Maak een foto',
                value: AvatarSource.camera,
              ),
              if (hasAvatar) ...[
                const SizedBox(height: 4),
                _OptionTile(
                  context: dialogContext,
                  icon: Icons.delete_outline,
                  label: 'Avatar wissen',
                  value: AvatarSource.clear,
                  isDestructive: true,
                ),
              ],
            ],
          ),
        ),
      );
    },
  );
}

class _OptionTile extends StatelessWidget {
  const _OptionTile({
    required this.context,
    required this.icon,
    required this.label,
    required this.value,
    this.isDestructive = false,
  });

  final BuildContext context;
  final IconData icon;
  final String label;
  final AvatarSource value;
  final bool isDestructive;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(this.context);
    final color = isDestructive
        ? theme.colorScheme.error
        : theme.colorScheme.onSurface;
    return ListTile(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      leading: Icon(icon, color: color),
      title: Text(label,
          style: theme.textTheme.bodyLarge?.copyWith(color: color)),
      onTap: () => Navigator.of(this.context).pop(value),
    );
  }
}
