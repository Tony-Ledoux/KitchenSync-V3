import 'package:flutter/material.dart';

import 'package:frontend/core/data/api_exception.dart';
import 'package:frontend/core/widgets/app_snackbar.dart';
import 'package:frontend/core/widgets/error_box.dart';
import 'package:frontend/features/auth/models/user.dart';
import 'package:frontend/features/auth/services/auth_service.dart';
import 'package:frontend/features/settings/models/invitation.dart';
import 'package:frontend/features/settings/models/member.dart';
import 'package:frontend/features/settings/services/allergen_master_service.dart';
import 'package:frontend/features/settings/services/household_service.dart';
import 'package:frontend/features/settings/widgets/allergen_icon.dart';
import 'package:frontend/features/settings/widgets/invite_dialog.dart';

/// Leden & uitnodigingen van het **actieve huishouden** (API.md §3, v0.1.1):
/// `GET /auth/households/{id}/members`, `…/invitations` en de
/// wijzig-calls (uitnodigen, intrekken, lid verwijderen, owner-transfer).
///
/// Rolregels (API.md §2.3: de backend beslist, de UI toont ze):
/// - **elk lid** mag: uitnodigen, uitnodiging intrekken, **zichzelf**
///   verwijderen ("uit huis stappen");
/// - **OWNER** mag ook: een ander lid verwijderen en de eigendom overdragen
///   (daarna is het de nieuwe eigenaar die dit doet).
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
    final ok = await showDialog<bool>(
      context: context,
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
  void _confirmTransfer(Member member) {
    final dialogContext = context;
    showDialog<void>(
      context: dialogContext,
      builder: (dialogCtx) => AlertDialog(
        title: const Text('Eigenaar worden?'),
        content: Text(
          'De eigendom van dit huishouden gaat over op '
          '"${member.displayName}". Jij wordt dan een gewone lid.'
          ' De eigenaar kan dit niet ongedaan maken — wel kun jij '
          'de overdracht later zelf terugdraaien.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogCtx).pop(),
            child: const Text('Annuleren'),
          ),
          FilledButton(
            onPressed: () {
              Navigator.of(dialogCtx).pop();
              _transferOwner(member);
            },
            child: const Text('Overdragen'),
          ),
        ],
      ),
    );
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
  void _confirmRemove(Member member) {
    final isSelf = member.userId == _myId;
    final dialogContext = context;
    showDialog<void>(
      context: dialogContext,
      builder: (dialogCtx) => AlertDialog(
        title: Text(isSelf ? 'Uit huis stappen?' : 'Lid verwijderen?'),
        content: Text(isSelf
            ? 'Je wordt uit dit huishouden verwijderd en je '
                'refresh-sessie voor dit huishouden wordt ingetrokken.'
            : '"${member.displayName}" wordt uit dit huishouden '
                'verwijderd en die refresh-sessie wordt ingetrokken.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogCtx).pop(),
            child: const Text('Annuleren'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(dialogCtx).colorScheme.error,
            ),
            onPressed: () {
              Navigator.of(dialogCtx).pop();
              _removeMember(member);
            },
            child: Text(isSelf ? 'Uit huis stappen' : 'Verwijderen'),
          ),
        ],
      ),
    );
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
    return Scaffold(
      appBar: AppBar(title: const Text('Leden & uitnodigingen')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _loadError != null
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        ErrorBox(message: _message(_loadError!)),
                        const SizedBox(height: 12),
                        FilledButton.tonal(
                          onPressed: _load,
                          child: const Text('Opnieuw proberen'),
                        ),
                      ],
                    ),
                  ),
                )
              : RefreshIndicator(
                  onRefresh: _load,
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
                    children: [
                      Text('Leden (${_members.length})',
                          style: theme.textTheme.titleSmall
                              ?.copyWith(fontWeight: FontWeight.w600)),
                      const SizedBox(height: 8),
                      for (final m in _members)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: _memberCard(context, m),
                        ),
                      const SizedBox(height: 16),
                      Text('Openstaande uitnodigingen (${_invitations.length})',
                          style: theme.textTheme.titleSmall
                              ?.copyWith(fontWeight: FontWeight.w600)),
                      const SizedBox(height: 8),
                      if (_invitations.isEmpty)
                        Card(
                          elevation: 0,
                          color: theme.colorScheme.surfaceContainerLow,
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(16)),
                          child: Padding(
                            padding: const EdgeInsets.all(16),
                            child: Row(
                              children: [
                                Icon(Icons.mark_email_unread_outlined,
                                    size: 28,
                                    color: theme.colorScheme.outline),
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
                          ),
                        )
                      else
                        for (final inv in _invitations)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: _invitationCard(context, inv),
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

  Widget _memberCard(BuildContext context, Member member) {
    final theme = Theme.of(context);
    final isSelf = member.userId == _myId;
    // De eigenaar kan níét verwijderd worden (server: 409) — toon dan
    // géén knop; alle anderen mag de OWNER verwijderen, en iedereen
    // mag zichzelf verwijderen (API.md §3).
    final removable = isSelf || (_isOwner && member.role != HouseholdRole.owner);

    return Card(
      elevation: 0,
      color: theme.colorScheme.surfaceContainerLow,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                CircleAvatar(
                  radius: 16,
                  backgroundColor: theme.colorScheme.primaryContainer,
                  child: Text(
                    member.displayName.isNotEmpty
                        ? member.displayName[0].toUpperCase()
                        : '?',
                    style: TextStyle(
                      color: theme.colorScheme.onPrimaryContainer,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        member.displayName,
                        style: theme.textTheme.titleSmall
                            ?.copyWith(fontWeight: FontWeight.w600),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      if (member.name != null &&
                          member.name!.trim() != member.email)
                        Text(
                          member.email,
                          style: theme.textTheme.bodySmall,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                    ],
                  ),
                ),
                _roleBadge(theme, member.role, isSelf),
                if (removable)
                  IconButton(
                    tooltip: isSelf ? 'Uit huis stappen' : 'Verwijderen',
                    icon: const Icon(Icons.person_remove, size: 20),
                    color: theme.colorScheme.error,
                    onPressed: () => _confirmRemove(member),
                  ),
                if (_isOwner &&
                    member.role == HouseholdRole.member &&
                    !isSelf)
                  IconButton(
                    tooltip: 'Eigenaar maken',
                    icon: const Icon(Icons.gpp_bad, size: 20),
                    onPressed: () => _confirmTransfer(member),
                  ),
              ],
            ),
            if (member.allergens.isNotEmpty) ...[
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final id in member.allergens)
                    Chip(
                      visualDensity: VisualDensity.compact,
                      label: Text(_allergenNames[id] ?? id),
                      avatar: AllergenIcon(slug: id, size: 14),
                    ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _roleBadge(ThemeData theme, HouseholdRole role, bool isSelf) {
    final isOwner = role == HouseholdRole.owner;
    return Padding(
      padding: const EdgeInsets.only(left: 8),
      child: Chip(
        visualDensity: VisualDensity.compact,
        backgroundColor: isOwner
            ? theme.colorScheme.secondaryContainer
            : theme.colorScheme.surfaceContainerHighest,
        label: Text(isSelf ? 'Jij · ${role.label}' : role.label,
            style: TextStyle(
              color: isOwner
                  ? theme.colorScheme.onSecondaryContainer
                  : theme.colorScheme.onSurfaceVariant,
              fontSize: 12,
            )),
        avatar: isOwner
            ? Icon(Icons.gpp_bad,
                size: 14, color: theme.colorScheme.onSecondaryContainer)
            : null,
      ),
    );
  }

  Widget _invitationCard(BuildContext context, Invitation invitation) {
    final theme = Theme.of(context);
    return Card(
      elevation: 0,
      color: theme.colorScheme.surfaceContainerLow,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(
          children: [
            Icon(Icons.mark_email_read_outlined,
                color: theme.colorScheme.outline),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    invitation.email,
                    style: theme.textTheme.titleSmall
                        ?.copyWith(fontWeight: FontWeight.w600),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  if (invitation.expiresAt != null)
                    Text(
                      'verloopt ${_formatDate(invitation.expiresAt!)}',
                      style: theme.textTheme.bodySmall
                          ?.copyWith(color: theme.colorScheme.outline),
                    ),
                ],
              ),
            ),
            IconButton(
              tooltip: 'Intrekken',
              icon: const Icon(Icons.block, size: 20),
              color: theme.colorScheme.error,
              onPressed: () => _revokeInvitation(invitation),
            ),
          ],
        ),
      ),
    );
  }

  /// ISO-timestamp (`2026-12-13T10:00:00Z`) → `dd/mm/jjjj`;
  /// onherkenbaar = ongewijzigd tonen.
  String _formatDate(String iso) {
    final date = DateTime.tryParse(iso);
    if (date == null) return iso;
    return '${date.day.toString().padLeft(2, '0')}/'
        '${date.month.toString().padLeft(2, '0')}/${date.year}';
  }
}
