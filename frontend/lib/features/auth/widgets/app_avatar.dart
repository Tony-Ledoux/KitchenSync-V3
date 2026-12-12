import 'package:flutter/material.dart';

import 'package:frontend/features/auth/models/user.dart';

/// Avatar met initialen-vallback; toont [User.avatarRef] later
/// zodra die gekoppeld is aan de file-service.
class AppAvatar extends StatelessWidget {
  const AppAvatar({super.key, required this.user, this.size = 48});

  final User user;
  final double size;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = theme.colorScheme.primaryContainer;
    final textColor = theme.colorScheme.onPrimaryContainer;

    return CircleAvatar(
      radius: size / 2,
      backgroundColor: color,
      child: Text(
        user.initials,
        style: theme.textTheme.titleMedium?.copyWith(
          color: textColor,
          fontSize: size * 0.4,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}
