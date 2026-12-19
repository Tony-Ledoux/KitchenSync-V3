import 'dart:async';

import 'package:flutter/material.dart';

import 'package:frontend/core/data/onboarding_prefs.dart';
import 'package:frontend/core/widgets/app_card.dart';
import 'package:frontend/features/auth/services/auth_service.dart';
import 'package:frontend/features/settings/services/household_service.dart';
import 'package:frontend/features/settings/services/storage_location_service.dart';

/// Dashboard-banner "Instellingen afmaken" (v0.1.36):
///
/// Toont op de Home-tab zodra in het actieve huishouden **nog geen**
/// opslaglocaties óf **nog geen** kindprofielen staan — de twee setup-
/// acties die de onboarding-flow overlaat. **Per huishouden** weg te
/// zetten ([OnboardingPrefs.dismissBanner]; het huishouden id is de
/// sleutel, dus het verdwijnt alleen op dat huishouden en re-opteert
/// bij een ander).
///
/// Best-effort: de controle is twee read-only calls (`GET /stock/locations`,
/// `GET /auth/households/{id}/children`) — een mislukte ophaling onderdrukt
/// de banner (liever géén valse "afmaken"-melding dan een foutmelding op
/// het dashboard).
class FinishSetupBanner extends StatefulWidget {
  const FinishSetupBanner({
    super.key,
    required this.auth,
    required this.onOpenLocations,
    required this.onOpenChildren,
  });

  final AuthService auth;

  /// Deep-link naar de opslaglocaties-pagina (wordt gepusht boven het
  /// dashboard, zelfde conventie als [SettingsPage]).
  final VoidCallback onOpenLocations;

  /// Deep-link naar de kindprofielen-pagina.
  final VoidCallback onOpenChildren;

  @override
  State<FinishSetupBanner> createState() => _FinishSetupBannerState();
}

class _FinishSetupBannerState extends State<FinishSetupBanner> {
  /// `null` = nog aan het laden (nichts tonen); `true` = er ontbreken
  /// nog locaties/kindprofielen (banner); `false` = alles aanwezig of
  /// niet te bepalen (nichts tonen).
  bool? _needsSetup;

  /// Het huishouden waarvoor [_needsSetup] geldig is; verandert het
  /// actieve huishouden, dan verversen we (de controle is per huishouden).
  String? _loadedFor;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final householdId = widget.auth.session.currentHousehold?.id;
    if (householdId != null && householdId != _loadedFor) {
      _loadedFor = householdId;
      _load(householdId);
    }
  }

  /// De twee read-only checks; een mislukte ophaling onderdrukt de
  /// banner (best-effort — zie klas-documentatie).
  Future<void> _load(String householdId) async {
    final locations = StorageLocationService(widget.auth.api);
    final households = HouseholdService(widget.auth.api);
    List<dynamic> locs;
    try {
      locs = await locations.locations();
    } catch (_) {
      if (mounted) setState(() => _needsSetup = false);
      return;
    }
    if (!mounted ||
        widget.auth.session.currentHousehold?.id != householdId) {
      return;
    }
    var needs = locs.isEmpty;
    if (!needs) {
      List<dynamic> children;
      try {
        children = await households.children(householdId);
      } catch (_) {
        if (mounted) setState(() => _needsSetup = false);
        return;
      }
      if (!mounted ||
          widget.auth.session.currentHousehold?.id != householdId) {
        return;
      }
      needs = children.isEmpty;
    }
    setState(() => _needsSetup = needs);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final householdId = widget.auth.session.currentHousehold?.id;
    if (_needsSetup != true || householdId == null) {
      return const SizedBox.shrink();
    }
    // Weggezet voor dit huishouden → verdwenen (verandert via
    // [OnboardingPrefs.changed] → deze widget herbouwt).
    return ListenableBuilder(
      listenable: OnboardingPrefs.changed,
      builder: (context, _) {
        if (OnboardingPrefs.isBannerDismissed(householdId)) {
          return const SizedBox.shrink();
        }
        return AppCard(
          margin: const EdgeInsets.only(bottom: 16),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Icon(
                      Icons.settings_outlined,
                      color: theme.colorScheme.primary,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'Instellingen afmaken',
                        style: theme.textTheme.titleMedium,
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.close),
                      tooltip: 'Verbergen',
                      visualDensity: VisualDensity.compact,
                      iconSize: 18,
                      onPressed: () {
                        // Fire-and-forget: de ListenableBuilder hierboven
                        // herbouwt zodra [OnboardingPrefs] meldt.
                        unawaited(OnboardingPrefs.dismissBanner(householdId));
                      },
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  'Voeg opslaglocaties of kindprofielen toe om '
                  'KitchenSync volledig te gebruiken.',
                  style: theme.textTheme.bodySmall
                      ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: FilledButton.tonalIcon(
                        onPressed: widget.onOpenLocations,
                        icon: const Icon(Icons.location_on_outlined),
                        label: const Text('Opslaglocaties'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: FilledButton.tonalIcon(
                        onPressed: widget.onOpenChildren,
                        icon: const Icon(Icons.child_care_outlined),
                        label: const Text('Kindprofielen'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
