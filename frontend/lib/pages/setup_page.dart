import 'package:flutter/material.dart';

import '../data/api_exception.dart';
import '../models/user.dart';
import '../services/auth_service.dart';
import '../widgets/app_button.dart';
import '../widgets/app_text_field.dart';

/// Setup-scherm (API.md §2.1 v0.1.3): de user is ingelogd maar heeft geen
/// actief huishouden.
///
/// - **0 huishoudens** → nieuw huishouden aanmaken òf uitnodiging accepteren.
/// - **2+ huishoudens** → een kiezen (switch).
///
/// Na succes vult de [AuthService] de sessie aan en navigeert [MyApp] door
/// naar het juiste scherm (via [SessionState]).
class SetupPage extends StatefulWidget {
  const SetupPage({super.key, required this.auth});

  final AuthService auth;

  @override
  State<SetupPage> createState() => _SetupPageState();
}

class _SetupPageState extends State<SetupPage> {
  final _householdNameController = TextEditingController();
  final _invitationTokenController = TextEditingController();
  final _invitationPasswordController = TextEditingController();

  bool _working = false;
  String? _error;
  bool _acceptingInvitation = false;

  @override
  void dispose() {
    _householdNameController.dispose();
    _invitationTokenController.dispose();
    _invitationPasswordController.dispose();
    super.dispose();
  }

  void _fail(String message) {
    setState(() {
      _error = message;
      _working = false;
    });
  }

  Future<void> _createHousehold() async {
    final name = _householdNameController.text.trim();
    if (name.isEmpty) {
      setState(() => _error = 'Geef het huishouden een naam.');
      return;
    }
    setState(() {
      _error = null;
      _working = true;
    });
    try {
      await widget.auth.createHousehold(name);
      // Sessie is aangevuld — MyApp navigeert via SessionState.
    } on ApiException catch (e) {
      if (mounted) _fail(e.message);
    } catch (_) {
      if (mounted) _fail('Iets ging mis bij het aanmaken van het huishouden.');
    }
  }

  Future<void> _acceptInvitation() async {
    final token = _invitationTokenController.text.trim();
    if (token.isEmpty) {
      setState(() => _error = 'Plak de uitnodigingslink/token in.');
      return;
    }
    final password = _invitationPasswordController.text;
    setState(() {
      _error = null;
      _working = true;
    });
    try {
      await widget.auth.acceptInvitation(token, password: password);
    } on ApiException catch (e) {
      if (mounted) _fail(e.message);
    } catch (_) {
      if (mounted) _fail('Iets ging mis bij het accepteren van de uitnodiging.');
    }
  }

  Future<void> _pickHousehold(Household household) async {
    setState(() {
      _error = null;
      _working = true;
    });
    try {
      await widget.auth.switchHousehold(household.id);
    } on ApiException catch (e) {
      if (mounted) _fail(e.message);
    } catch (_) {
      if (mounted) _fail('Iets ging mis bij het wisselen van huishouden.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final households = widget.auth.session.result?.households ?? const <Household>[];
    final isMultiple = households.length > 1;

    return Scaffold(
      appBar: AppBar(title: const Text('Welkom bij KitchenSync')),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  isMultiple
                      ? 'Kies een huishouden'
                      : 'Begin met een huishouden',
                  style: theme.textTheme.headlineSmall,
                ),
                const SizedBox(height: 8),
                Text(
                  isMultiple
                      ? 'Je bent lid van meerdere huishoudens — kies waar je wil starten. Je kunt later wisselen in de instellingen.'
                      : 'Een huishouden is het hart van KitchenSync: samen koken, plannen en boodschappen doen. Maak er één aan of accepteer een uitnodiging.',
                  style: theme.textTheme.bodyMedium,
                ),
                const SizedBox(height: 24),

                if (isMultiple) ...[
                  // ── Kiezen uit meerdere ───────────────────────────────
                  for (final household in households) ...[
                    Card(
                      clipBehavior: Clip.antiAlias,
                      elevation: 0,
                      color: theme.colorScheme.surfaceContainerLow,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      child: ListTile(
                        leading: CircleAvatar(
                          backgroundColor: theme.colorScheme.primaryContainer,
                          child: Icon(
                            Icons.home_outlined,
                            color: theme.colorScheme.onPrimaryContainer,
                          ),
                        ),
                        title: Text(household.name),
                        subtitle: Text('Jouw rol: ${household.role.label}'),
                        trailing: _working
                            ? null
                            : const Icon(Icons.chevron_right),
                        onTap: _working ? null : () => _pickHousehold(household),
                      ),
                    ),
                    const SizedBox(height: 12),
                  ],
                ] else ...[
                  // ── Huishouden aanmaken ───────────────────────────────
                  AppTextField(
                    controller: _householdNameController,
                    label: 'Naam van het huishouden',
                    icon: Icons.home_outlined,
                    hint: 'bijv. Het huishouden van de familie…',
                    textInputAction: TextInputAction.done,
                    onSubmitted: (_) => _createHousehold(),
                  ),
                  const SizedBox(height: 16),
                  AppButton(
                    label: 'Huishouden aanmaken',
                    icon: Icons.home_work_outlined,
                    loading: _working,
                    onPressed: _working ? null : _createHousehold,
                  ),
                  const SizedBox(height: 24),

                  // ── Uitnodiging accepteren ────────────────────────────
                  Center(
                    child: Text('— of —', style: theme.textTheme.bodySmall),
                  ),
                  const SizedBox(height: 16),
                  if (!_acceptingInvitation)
                    TextButton.icon(
                      onPressed: _working
                          ? null
                          : () => setState(() {
                                _acceptingInvitation = true;
                                _error = null;
                              }),
                      icon: const Icon(Icons.mail_outline),
                      label: const Text('Ik heb een uitnodiging'),
                    )
                  else ...[
                    AppTextField(
                      controller: _invitationTokenController,
                      label: 'Uitnodigingslink of token',
                      icon: Icons.link,
                      hint: 'bijv. https://…/invitations?token=…',
                      textInputAction: TextInputAction.next,
                    ),
                    const SizedBox(height: 16),
                    AppTextField(
                      controller: _invitationPasswordController,
                      label: 'Wachtwoord (alleen als je nog geen account had)',
                      icon: Icons.lock_outline,
                      obscure: true,
                      textInputAction: TextInputAction.done,
                      onSubmitted: (_) => _acceptInvitation(),
                    ),
                    const SizedBox(height: 16),
                    AppButton(
                      label: 'Uitnodiging accepteren',
                      icon: Icons.check_circle_outline,
                      loading: _working,
                      onPressed: _working ? null : _acceptInvitation,
                    ),
                    const SizedBox(height: 8),
                    TextButton(
                      onPressed: _working
                          ? null
                          : () => setState(() {
                                _acceptingInvitation = false;
                                _invitationTokenController.clear();
                                _invitationPasswordController.clear();
                                _error = null;
                              }),
                      child: const Text('Annuleren'),
                    ),
                  ],
                ],

                if (_error != null) ...[
                  const SizedBox(height: 16),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: theme.colorScheme.errorContainer,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Row(
                      children: [
                        Icon(Icons.error_outline, color: theme.colorScheme.onErrorContainer),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            _error!,
                            style: theme.textTheme.bodyMedium
                                ?.copyWith(color: theme.colorScheme.onErrorContainer),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
