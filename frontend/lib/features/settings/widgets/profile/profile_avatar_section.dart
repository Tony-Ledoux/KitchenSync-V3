import 'dart:async';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import 'package:frontend/core/data/api_exception.dart';
import 'package:frontend/core/widgets/app_avatar.dart';
import 'package:frontend/core/widgets/app_snackbar.dart';
import 'package:frontend/features/auth/models/user.dart';
import 'package:frontend/features/auth/services/auth_service.dart';
import 'package:frontend/features/files/services/file_service.dart';
import 'package:frontend/features/settings/widgets/avatar_picker_sheet.dart';

/// Hoofd van het profielscherm: de avatar (tiktabel → wijzigen) met
/// daaronder een uitleg-hint, **en de complete avatar-flow** (API.md §7):
///
/// tik → kiesdialoog (galerij/camera/wissen) →
/// - galerij/camera: bytes → lokale validatie (JPG/PNG, ≤ 8 MB) →
///   `POST /files` (`scope=avatars`) → `PATCH /auth/me` (`avatarRef`)
///   → sessie bijgewerkt → terug naar instellingen;
/// - wissen: `PATCH /auth/me` (`avatarRef: ''`) + best-effort opruimen
///   van het oude bestand (`DELETE /files/…`).
///
/// De flow is **direct** (afgezonderd van "Bewaren" voor
/// naam/allergenen/datum): na elke stap is de sessie al bijgewerkt en
/// herbouwt het instellingenscherm via de [SessionState] van [AuthService].
/// De afbeelding laadt via [FileService.avatarBytes] (tenant-gescopet,
/// auth-header nodig); initialen = fallback.
class ProfileAvatarSection extends StatefulWidget {
  const ProfileAvatarSection({
    super.key,
    required this.user,
    required this.auth,
    required this.files,
    required this.pickAvatar,
  });

  /// De user **op het moment waarop de pagina werd geopend** (de bron
  /// voor avatarRef + initialen; na een wijziging is de sessie bijgewerkt).
  final User user;

  /// `PATCH /auth/me` (verantwoordelijk voor de URL/tokens).
  final AuthService auth;

  /// Upload/ophalen/verwijderen van avatar-bestanden (API.md §7).
  final FileService files;

  /// Galerij/camera → de gekozen afbeelding als bytes; `null` =
  /// geannuleerd. Product: [imagePickerPickAvatar]; tests injecteren een
  /// fake (geen platform-kanaal in unit-tests).
  final Future<List<int>?> Function(AvatarSource) pickAvatar;

  @override
  State<ProfileAvatarSection> createState() => _ProfileAvatarSectionState();
}

class _ProfileAvatarSectionState extends State<ProfileAvatarSection> {
  /// Avatar-flow bezig (kiesdialoog open of upload/patch onderweg) —
  /// de avatar-knop is dan uitgeschakeld.
  bool _busy = false;

  /// Tik op de avatar → kiesdialoog (galerij/camera/wissen) → de
  /// bijbehorende directe actie (upload + `PATCH /auth/me`, of wissen).
  Future<void> _changeAvatar() async {
    final hasAvatar = widget.user.avatarRef != null &&
        widget.user.avatarRef!.isNotEmpty;
    final choice = await showAvatarPicker(context, hasAvatar: hasAvatar);
    if (choice == null || !mounted) return;
    if (choice == AvatarSource.clear) {
      await _clearAvatar();
      return;
    }
    await _selectAndUploadAvatar(choice);
  }

  /// Galerij/camera → bytes → lokale validatie (JPG/PNG, ≤ 8 MB) →
  /// `POST /files` (`scope=avatars`) → `PATCH /auth/me` (`avatarRef`).
  /// De sessie wordt door [AuthService.patchMe] bijgewerkt; daarna terug
  /// naar instellingen (dezelfde route die de pagina onder ons heeft).
  Future<void> _selectAndUploadAvatar(AvatarSource source) async {
    List<int> bytes;
    try {
      final picked = await widget.pickAvatar(source);
      if (picked == null) return; // geannuleerd
      bytes = picked;
    } catch (_) {
      if (!mounted) return;
      AppSnackbar.showError(context,
          'De galerij of camera is niet beschikbaar op dit apparaat.');
      return;
    }

    setState(() => _busy = true);
    try {
      final contentType = FileService.validateAvatarBytes(bytes);
      final ref = await widget.files.uploadAvatar(
        bytes: bytes,
        filename: contentType == 'image/png' ? 'avatar.png' : 'avatar.jpg',
        contentType: contentType,
      );
      if (!mounted) return;
      await widget.auth.patchMe(avatarRef: ref);
      if (!mounted) return;
      Navigator.of(context).pop();
      AppSnackbar.showSuccess(context, 'Avatar bijgewerkt.');
    } on AvatarValidationException catch (e) {
      if (!mounted) return;
      AppSnackbar.showError(context, e.message);
    } on ApiException catch (e) {
      if (!mounted) return;
      AppSnackbar.showError(context, e.message);
    } catch (_) {
      if (!mounted) return;
      AppSnackbar.showError(
          context, 'De avatar kon niet worden bijgewerkt. Probeer het opnieuw.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Bestaande avatar wissen: `PATCH /auth/me` (`avatarRef: ''`) en
  /// daarna — best effort — het oude bestand opruimen (`DELETE /files/…`).
  /// Een mislukte opruiming levert hooguit een verweesd bestand op.
  Future<void> _clearAvatar() async {
    final oldRef = widget.user.avatarRef;
    setState(() => _busy = true);
    try {
      await widget.auth.patchMe(avatarRef: '');
      if (oldRef != null && oldRef.isNotEmpty) {
        unawaited(widget.files.deleteAvatar(oldRef).catchError((_) {}));
      }
      if (!mounted) return;
      Navigator.of(context).pop();
      AppSnackbar.showSuccess(context, 'Avatar verwijderd.');
    } on ApiException catch (e) {
      if (!mounted) return;
      AppSnackbar.showError(context, e.message);
    } catch (_) {
      if (!mounted) return;
      AppSnackbar.showError(
          context, 'De avatar kon niet worden verwijderd. Probeer het opnieuw.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      children: [
        Center(
          child: Padding(
            padding: const EdgeInsets.only(top: 12, bottom: 4),
            child: Tooltip(
              message: 'Avatar wijzigen',
              child: InkWell(
                borderRadius: BorderRadius.circular(40),
                onTap: _busy ? null : _changeAvatar,
                child: AppAvatar(
                  initials: widget.user.initials,
                  size: 72,
                  avatarRef: widget.user.avatarRef,
                  avatarLoader: widget.files.avatarBytes,
                ),
              ),
            ),
          ),
        ),
        Center(
          child: Text(
            'Tik om avatar te wijzigen',
            style: theme.textTheme.bodySmall
                ?.copyWith(color: theme.colorScheme.outline),
          ),
        ),
      ],
    );
  }
}

/// Product-implementatie van [ProfileAvatarSection.pickAvatar]:
/// [ImagePicker] (galerij of camera) → de afbeelding als bytes.
///
/// `maxWidth`/`imageQuality` houden de upload klein (AGENTS.md:
/// compressie ≤ 8 MB); de harde checks (JPG/PNG, 8 MB) staan in
/// [FileService.validateAvatarBytes]. `null` = gebruiker annuleerde.
Future<List<int>?> imagePickerPickAvatar(AvatarSource source) async {
  final picked = await ImagePicker().pickImage(
    source: source == AvatarSource.gallery
        ? ImageSource.gallery
        : ImageSource.camera,
    maxWidth: 2048,
    imageQuality: 85,
  );
  if (picked == null) return null;
  return picked.readAsBytes();
}
