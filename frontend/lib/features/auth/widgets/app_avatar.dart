import 'dart:typed_data';

import 'package:flutter/material.dart';

import 'package:frontend/features/auth/models/user.dart';

/// Avatar: toont [User.avatarRef] als beeld, met initialen als fallback
/// (géén ref, nog lading, of lading mislukt — bv. het bestand is
/// intussen verwijderd → `404`).
///
/// [avatarLoader] haalt de beeldbytes op (tenant-gescopete afbeeldingen
/// vereisen auth-headers — dus géén `Image.network`); `null` = alleen
/// initialen tonen.
class AppAvatar extends StatefulWidget {
  const AppAvatar({
    super.key,
    required this.user,
    this.size = 48,
    this.avatarLoader,
  });

  final User user;
  final double size;
  final Future<Uint8List> Function(String ref)? avatarLoader;

  @override
  State<AppAvatar> createState() => _AppAvatarState();
}

class _AppAvatarState extends State<AppAvatar> {
  Uint8List? _bytes;

  /// De ref waartegen [_bytes] is geladen (oude loads na een ref-wissel
  /// mogen de status níét overschrijven).
  String? _loadedRef;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(AppAvatar old) {
    super.didUpdateWidget(old);
    if (old.user.avatarRef != widget.user.avatarRef) {
      _load();
    }
  }

  void _load() {
    final ref = widget.user.avatarRef;
    final loader = widget.avatarLoader;
    _loadedRef = ref;
    _bytes = null;
    if (ref == null || ref.isEmpty || loader == null) {
      return;
    }
    loader(ref).then<void>(
      (bytes) {
        if (!mounted || _loadedRef != ref) return;
        setState(() => _bytes = bytes);
      },
      onError: (Object _) {
        // Mislukt (404/offline) → initialen blijven zichtbaar.
        if (!mounted || _loadedRef != ref) return;
        setState(() {});
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = theme.colorScheme.primaryContainer;
    final textColor = theme.colorScheme.onPrimaryContainer;

    final bytes = _bytes;
    if (bytes != null) {
      return CircleAvatar(
        radius: widget.size / 2,
        backgroundColor: color,
        backgroundImage: MemoryImage(bytes),
      );
    }

    return CircleAvatar(
      radius: widget.size / 2,
      backgroundColor: color,
      child: Text(
        widget.user.initials,
        style: theme.textTheme.titleMedium?.copyWith(
          color: textColor,
          fontSize: widget.size * 0.4,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}
