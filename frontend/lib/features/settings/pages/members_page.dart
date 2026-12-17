import 'package:flutter/material.dart';

import 'package:frontend/core/data/api_exception.dart';
import 'package:frontend/core/widgets/app_card.dart';
import 'package:frontend/core/widgets/app_confirm_dialog.dart';
import 'package:frontend/core/widgets/app_shell.dart';
import 'package:frontend/core/widgets/app_error_retry.dart';
import 'package:frontend/core/widgets/app_loading_view.dart';
import 'package:frontend/core/widgets/app_section_header.dart';
import 'package:frontend/core/widgets/app_snackbar.dart';
import 'package:frontend/features/auth/models/user.dart';
import 'package:frontend/features/auth/services/auth_service.dart';
import 'package:frontend/features/auth/widgets/drawer_avatar.dart';
import 'package:frontend/features/settings/models/invitation.dart';
import 'package:frontend/features/settings/models/member.dart';
import 'package:frontend/features/settings/services/allergen_master_service.dart';
import 'package:frontend/features/settings/services/household_service.dart';
import 'package:frontend/features/settings/widgets/invitation_card.dart';
import 'package:frontend/features/settings/widgets/invite_dialog.dart';
import 'package:frontend/features/settings/widgets/member_card.dart';

import 'settings_nav.dart';

/// Leden & uitnodigingen van het **actieve huishouden** (API.md §3, v0.1.1):
/// `GET /auth/households/{id}/members`, `…/invitations` en de
/// wijzig-calls (uitnodigen, intrekken, lid verwijderen, owner-transfer).
///
/// Rolregels (API.md §2.3: de backend beslist, de UI toont ze):
/// - **elk lid** mag: uitnodigen, uitnodiging intrekken, **zichzelf**
///   verwijderen ("uit huis stappen");
/// - **OWNER** mag ook: een ander lid verwijderen en de eigendom overdragen
///   (daarna is het de nieuwe eigenaar die dit doet).
///
/// De weergave van de lijsten zit in [MemberCard]/[InvitationCard]; de
/// pagina beziet het laden, de rol-bepaling en alle acties.
class MembersPage extends StatefulWidget {
  const MembersPage({super.key, required this.auth});

  final AuthService auth;

  @override
  State<MembersPage> createState() => _MembersPageState();
}

class _MembersPageState extends State<MembersPage> {
  late final HouseholdService _households =
      HouseholdService(widget.auth.api);
  late final AllergenMasterService _allergenService =
      AllergenMasterService(widget.auth.api);

  List<Member> _members = const [];
  List<Invitation> _invitations = const [];
  bool _loading = true;
  Object? _loadError;

  /// Chip-namen (`id` → `name` uit de masterlist); onbekende ids tonen
  /// de slug zelf (zelfde fallback als de profielpagina).
  Map<String, String> _allergenNames = const {};

  /// Eigen id + rol binnen dit huishouden (voor de UI-regels; de
  /// backend controleert zelf, API.md §2.3).
  String get _myId => widget.auth.session.result?.user.id ?? '';
  String get _householdId =>
      widget.auth.session.currentHousehold?.id ?? '';
  HouseholdRole get _myRole =>
      widget.auth.session.currentHousehold?.role ?? HouseholdRole.member;
  bool get _isOwner => _myRole == HouseholdRole.owner;

  @override
  void initState() {
    super.initState();
    _load();
    _loadAllergenNames();
  }

  /// Masterlist laden voor de **chip-namen** (id → menselijke naam).
  /// Best-effort: bij een laadfout tonen de chips de slug zelf.
  Future<void> _loadAllergenNames() async {
    try {
      final list = await _allergenService.listAllergens();
      if (!mounted) return;
      setState(() {
        _allergenNames = {for (final a in list) a.id: a.name};
      });
    } catch (_) {
      // negeren: fallback = de slug.
    }
  }

  /// Leden én openstaande uitnodigingen; `true` = gelukt.
  Future<bool> _load() async {
    setState(() {
      _loading = true;
      _loadError = null;
    });
    try {
      final members = await _households.members(_householdId);
      final invitations = await _households.pendingInvitations(_householdId);
      if (!mounted) return false;
      setState(() {
        _members = members;
        _invitations = invitations;
        _loading = false;
      });
      return true;
    } catch (e) {
      if (!mounted) return false;
      setState(() {
        _loadError = e;
        _loading = false;
      });
      return false;
    }
  }

  String _message(Object e) {
    if (e is ApiException) return e.message;
    if (e is NetworkException) return e.message;
    return 'De leden konden niet geladen worden.';
  }

  // ── Acties ───────────────────────────────────────────────────────────

  /// `POST …/invitations` (API.md §3): dialoog → server stuurt e-mail
  /// (TTL 72 h); na succes verversen we de uitnodigingenlijst.
  Future<void> _invite() async {
    // Bottom sheet (niet AlertDialog): met het open toetsenbord blijft de
    // sheet binnen het zichtbare venster, een dialog zou vastschuiven.
    final ok = await showModalBottomSheet<bool>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (dialogContext) => InviteDialog(
        service: _households,
        householdId: _householdId,
      ),
    );
    if (ok != true || !mounted) return;
    if (await _load() && mounted) {
      AppSnackbar.showSuccess(context, 'Uitnodiging verstuurd.');
    }
  }

  /// `DELETE …/invitations/{id}` (API.md §3): openstaande intrekken.
  Future<void> _revokeInvitation(Invitation invitation) async {
    try {
      await _households.revokeInvitation(_householdId, invitation.invitationId);
      if (!mounted) return;
      if (await _load() && mounted) {
        AppSnackbar.showSuccess(
            context, 'Uitnodiging voor ${invitation.email} ingetrokken.');
      }
    } on ApiException catch (e) {
      if (!mounted) return;
      AppSnackbar.showError(context, e.message);
    } catch (_) {
      if (!mounted) return;
      AppSnackbar.showError(
          context, 'Intrekken mislukte. Probeer het opnieuw.');
    }
  }

  /// `POST …/transfer-owner` (API.md §3, OWNER): eigendom overdragen aan
  /// [member]; de roeper zelf wordt daarna MEMBER.
  Future<void> _confirmTransfer(Member member) async {
    final confirmed = await AppConfirmDialog.show(
      context,
      title: 'Eigenaar worden?',
      message:
          'De eigendom van dit huishouden gaat over op '
          '"${member.displayName}". Jij wordt dan een gewone lid.'
          ' De eigenaar kan dit niet ongedaan maken — wel kun jij '
          'de overdracht later zelf terugdraaien.',
      confirmLabel: 'Overdragen',
    );
    if (confirmed) _transferOwner(member);
  }

  Future<void> _transferOwner(Member member) async {
    try {
      await _households.transferOwner(_householdId, member.userId);
      if (!mounted) return;
      // Rol is veranderd (wij → MEMBER), maar de tokens in de sessie
      // bevatten nog de oude rol (JWT-claim `householdRole`): zonder
      // refresh zou de instellingenpagina ons nog OWNER tonen ("Verwijder
      // huishouden" actief) en zou `PUT /ai/settings` o.a. 403 geven.
      // `switchHousehold` (POST /auth/switch) laat de backend de rol uit
      // de DB herlezen en stuurt een nieuwe token-pair met de juiste rol —
      // zelfde patroon als `_removeMember` (zelf-removal).
      await widget.auth.switchHousehold(_householdId);
      if (!mounted) return;
      if (await _load() && mounted) {
        AppSnackbar.showSuccess(
            context, 'Eigenaar is nu "${member.displayName}".');
      }
    } on ApiException catch (e) {
      if (!mounted) return;
      AppSnackbar.showError(context, e.message);
    } catch (_) {
      if (!mounted) return;
      AppSnackbar.showError(
          context, 'Owner-overdracht mislukte. Probeer het opnieuw.');
    }
  }

  /// `DELETE …/members/{userId}` (API.md §3): lid verwijderen of
  /// (als het **zichzelf** is) uit het huishouden stappen.
  Future<void> _confirmRemove(Member member) async {
    final isSelf = member.userId == _myId;
    final confirmed = await AppConfirmDialog.show(
      context,
      title: isSelf ? 'Uit huis stappen?' : 'Lid verwijderen?',
      message: isSelf
          ? 'Je wordt uit dit huishouden verwijderd en je '
              'refresh-sessie voor dit huishouden wordt ingetrokken.'
          : '"${member.displayName}" wordt uit dit huishouden '
              'verwijderd en die refresh-sessie wordt ingetrokken.',
      confirmLabel: isSelf ? 'Uit huis stappen' : 'Verwijderen',
      danger: true,
    );
    if (confirmed) _removeMember(member);
  }

  Future<void> _removeMember(Member member) async {
    final isSelf = member.userId == _myId;
    try {
      await _households.removeMember(_householdId, member.userId);
      if (!mounted) return;

      if (isSelf) {
        // Eigen refresh-sessie is weg — de huidige tokens zijn nutteloos
        // geworden. Nog andere huishoudens? → daar naartoe; anders uitloggen.
        final all =
            widget.auth.session.result?.households ?? const <Household>[];
        final others = all.where((h) => h.id != _householdId).toList();
        if (others.isEmpty) {
          await widget.auth.logout();
          if (!mounted) return;
          AppSnackbar.showSuccess(context, 'Je bent uit het huishouden gestapt.');
          return;
        }
        final next = others.first;
        await widget.auth.switchHousehold(next.id);
        if (!mounted) return;
        AppSnackbar.showSuccess(
            context, 'Je bent uit het huishouden gestapt — nu in "${next.name}".');
        return;
      }

      if (await _load() && mounted) {
        AppSnackbar.showSuccess(
            context, '"${member.displayName}" verwijderd uit het huishouden.');
      }
    } on ApiException catch (e) {
      if (!mounted) return;
      AppSnackbar.showError(context, e.message);
    } catch (_) {
      if (!mounted) return;
      AppSnackbar.showError(
          context, 'Verwijderen mislukte. Probeer het opnieuw.');
    }
  }

  // ── UI ───────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AppShell(
      pageTitle: 'Leden & uitnodigingen',
      menuItems: SettingsNav.navItems(context),
      // Vanuit dit scherm: één stap terug naar het instellingenscherm.
      onSettings: () => Navigator.of(context).pop(),
      onLogout: () => SettingsNav.logout(context, widget.auth),
      drawerAvatar: drawerAvatarFor(widget.auth),
      body: _loading
          ? const AppLoadingView()
          : _loadError != null
              ? AppErrorRetry(
                  message: _message(_loadError!),
                  onRetry: _load,
                )
              : RefreshIndicator(
                  onRefresh: _load,
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
                    children: [
                      AppSectionHeader(
                        title: 'Leden (${_members.length})',
                        icon: Icons.people_outline,
                      ),
                      const SizedBox(height: 8),
                      for (final m in _members)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: MemberCard(
                            member: m,
                            isSelf: m.userId == _myId,
                            canRemove:
                                m.userId == _myId ||
                                (_isOwner && m.role != HouseholdRole.owner),
                            canMakeOwner:
                                _isOwner &&
                                m.role == HouseholdRole.member &&
                                m.userId != _myId,
                            allergenNames: _allergenNames,
                            onRemove: () => _confirmRemove(m),
                            onMakeOwner: () => _confirmTransfer(m),
                          ),
                        ),
                      const SizedBox(height: 16),
                      AppSectionHeader(
                        title: 'Openstaande uitnodigingen (${_invitations.length})',
                        icon: Icons.mark_email_unread_outlined,
                      ),
                      const SizedBox(height: 8),
                      if (_invitations.isEmpty)
                        AppCard(
                          padding: const EdgeInsets.all(16),
                          child: Row(
                            children: [
                              Icon(Icons.mark_email_unread_outlined,
                                  size: 28, color: theme.colorScheme.outline),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Text(
                                  'Nog geen openstaande uitnodigingen.',
                                  style: theme.textTheme.bodySmall
                                      ?.copyWith(
                                          color: theme.colorScheme.outline),
                                ),
                              ),
                            ],
                          ),
                        )
                      else
                        for (final inv in _invitations)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: InvitationCard(
                              invitation: inv,
                              onRevoke: () => _revokeInvitation(inv),
                            ),
                          ),
                    ],
                  ),
                ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _invite,
        icon: const Icon(Icons.person_add_alt_1_outlined),
        label: const Text('Uitnodigen'),
      ),
    );
  }
}
