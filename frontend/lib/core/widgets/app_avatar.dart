import 'dart:typed_data';

import 'package:flutter/material.dart';

/// Herbruikbare avatar: toont een afbeelding (via [avatarRef] + [avatarLoader])
/// met **initialen** als fallback (géén ref, nog lading, of lading mislukt —
/// bv. het bestand is intussen verwijderd → `404`).
///
/// Model-onafhankelijk (geen `User`/`Product`): de roepende widget geeft
/// [initials] en — optioneel — een [avatarRef] mee die [avatarLoader] naar
/// bytes laadt. Zo is de avatar een zuivere bouwssteen die profielen,
/// huishoudens en andere entiteiten kunnen delen.
///
/// [avatarLoader] haalt de beeldbytes op (tenant-gescopete afbeeldingen
/// vereisen auth-headers — dus géén `Image.network`); `null` = alleen
/// initialen tonen.
class AppAvatar extends StatefulWidget {
  const AppAvatar({
    super.key,
    required this.initials,
    this.size = 48,
    this.avatarRef,
    this.avatarLoader,
  });

  /// Initialen voor de fallback (bv. "TL" uit "Tony Lievens"); mag `''`
  /// zijn (dan toont het widget een "?"-achtige lege cirkel — geef liever
  /// een tekenset mee).
  final String initials;

  /// Diameter in logische pixels.
  final double size;

  /// Bestandsref van de afbeelding (bv. `files/h1/avatars/x.jpg`);
  /// `null`/leeg = alleen initialen.
  final String? avatarRef;

  /// Laadt [avatarRef] naar bytes; `null` = géén afbeelding laden.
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
    if (old.avatarRef != widget.avatarRef ||
        old.avatarLoader != widget.avatarLoader) {
      _load();
    }
  }

  void _load() {
    final ref = widget.avatarRef;
    final loader = widget.avatarLoader;
    _loadedRef = ref;
    _bytes = null;
    if (ref == null || ref.isEmpty || loader == null) return;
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

    final initials = widget.initials.trim();
    return CircleAvatar(
      radius: widget.size / 2,
      backgroundColor: color,
      child: Text(
        initials.isEmpty ? '?' : initials,
        style: theme.textTheme.titleMedium?.copyWith(
          color: textColor,
          fontSize: widget.size * 0.4,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}
