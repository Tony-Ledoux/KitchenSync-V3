import 'package:flutter/material.dart';

import 'package:frontend/core/widgets/app_snackbar.dart';
import 'package:frontend/features/auth/services/auth_service.dart';
import 'package:frontend/features/files/services/file_service.dart';
import 'package:frontend/features/settings/pages/profile_page.dart';
import 'package:frontend/features/settings/services/allergen_master_service.dart';
import 'package:frontend/features/settings/services/product_catalog_service.dart';
import 'package:frontend/features/settings/widgets/change_password_dialog.dart';
import 'package:frontend/features/settings/widgets/settings_section.dart';

/// "Account"-sectie (alleen ingelogd): profiel bewerken + wachtwoord
/// wijzigen. De sectie roept zelf de schermen/dialogen op — de
/// [SettingsPage] hoeft alleen te compositen.
class AccountSection extends StatefulWidget {
  const AccountSection({super.key, required this.auth});

  final AuthService auth;

  @override
  State<AccountSection> createState() => _AccountSectionState();
}

class _AccountSectionState extends State<AccountSection> {
  /// `PATCH /auth/me` (API.md §3): naam/e-mail/geboortedatum/allergenen
  /// wijzigen. Opent het profielscherm; na "Bewaren" is de sessie
  /// bijgewerkt en herbouwt de instellingen via de [SessionState].
  Future<void> _editProfile() async {
    final user = widget.auth.session.result?.user;
    if (user == null) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ProfilePage(
          auth: widget.auth,
          user: user,
          allergens: AllergenMasterService(widget.auth.api),
          products: ProductCatalogService(widget.auth.api),
          files: FileService(widget.auth.api),
        ),
      ),
    );
  }

  /// `POST /auth/me/password` (API.md §3): dialoog met oud/nieuw/herhaal,
  /// lokale validatie (min. 8 tekens, overeenkomst), API-fout (bv. 401
  /// "Het oude wachtwoord is onjuist.") direct in de dialoog tonen.
  Future<void> _changePassword() async {
    // Bottom sheet (niet AlertDialog): met het open toetsenbord blijft de
    // sheet binnen het zichtbare venster, een dialog zou vastschuiven.
    final ok = await showModalBottomSheet<bool>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (dialogContext) => ChangePasswordDialog(auth: widget.auth),
    );
    if (ok != true || !mounted) return;
    AppSnackbar.showSuccess(context, 'Wachtwoord gewijzigd.');
  }

  @override
  Widget build(BuildContext context) {
    return SettingsSection(
      title: 'Account',
      children: [
        const Divider(height: 1, indent: 16),
        SettingsTile(
          icon: Icons.person_outline,
          label: 'Profiel bewerken',
          subtitle: 'Naam, e-mail, geboortedatum en eigen allergenen',
          onTap: _editProfile,
        ),
        const Divider(height: 1, indent: 16),
        SettingsTile(
          icon: Icons.password,
          label: 'Wachtwoord wijzigen',
          subtitle: 'Oud, nieuw en bevestigd — min. 8 tekens',
          onTap: _changePassword,
        ),
      ],
    );
  }
}
