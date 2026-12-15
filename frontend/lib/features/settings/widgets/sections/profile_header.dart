import 'package:flutter/material.dart';

import 'package:frontend/core/widgets/app_avatar.dart';
import 'package:frontend/features/auth/models/user.dart';
import 'package:frontend/features/files/services/file_service.dart';

/// Kop van het instellingenscherm (alleen ingelogd): avatar + naam +
/// e-mail. De avatar laadt via [FileService.avatarBytes]
/// (tenant-gescopet, auth-header nodig); initialen = fallback.
class ProfileHeader extends StatelessWidget {
  const ProfileHeader({
    super.key,
    required this.user,
    required this.files,
  });

  final User user;
  final FileService files;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.only(top: 16, bottom: 8),
        child: Column(
          children: [
            AppAvatar(
              initials: user.initials,
              size: 72,
              avatarRef: user.avatarRef,
              avatarLoader: files.avatarBytes,
            ),
            const SizedBox(height: 12),
            Text(user.displayName, style: theme.textTheme.titleLarge),
            const SizedBox(height: 2),
            Text(user.email, style: theme.textTheme.bodySmall),
          ],
        ),
      ),
    );
  }
}
