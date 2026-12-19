import 'package:flutter/material.dart';

import 'package:frontend/core/widgets/app_empty_state.dart';
import 'package:frontend/core/widgets/app_list_state.dart';
import 'package:frontend/features/ai/services/ai_service.dart';
import 'package:frontend/features/auth/services/auth_service.dart';
import 'package:frontend/features/planning/models/planning.dart';
import 'package:frontend/features/planning/services/planning_service.dart';
import 'package:frontend/features/planning/widgets/day_card.dart';
import 'package:frontend/features/planning/widgets/day_detail_sheet.dart';
import 'package:frontend/features/planning/widgets/proposal_sheet.dart';
import 'package:frontend/features/settings/models/child_profile.dart';
import 'package:frontend/features/settings/models/member.dart';
import 'package:frontend/features/settings/services/household_service.dart';

/// Planning-tab (API.md §5, v0.1.33): het **weekoverzicht** (7 dagen) met
/// per dag het geplande hoofdgerecht + eventueel dessert, verjaardagen
/// (🎂) en wie die dag afwezig staat.
///
/// - **Tik op een dag** → [DayDetailSheet]: hoofdgerecht/dessert
///   kiezen·wijzigen·verwijderen (`POST/PATCH/DELETE /planning/meals`,
///   de keuze uit `GET /planning/suggestions`) + aanwezigheid instellen
///   (`PATCH /planning/presence/{date}`).
/// - **"Genereer weekmenu"** → [MenuProposalSheet]: basis
///   (deterministisch) óf AI-voorstel, per dag aanpasbaar, en met "Pas
///   toe" atoom opslaan (`POST /planning/week-menu/apply`).
/// - **Weeknavigatie**: `◀ ▶` verschuift het 7-daags venster.
///
/// De tenant-context (`householdId`) komt uitsluitend uit de
/// gateway-headers (AGENTS.md) — de body's bevatten die nooit.
class PlanningPage extends StatefulWidget {
  const PlanningPage({super.key, required this.auth});

  final AuthService auth;

  @override
  State<PlanningPage> createState() => _PlanningPageState();
}

class _PlanningPageState extends State<PlanningPage> {
  late final PlanningService _planning = PlanningService(widget.auth.api);
  late final HouseholdService _household =
      HouseholdService(widget.auth.api);
  late final AiService _ai = AiService(widget.auth.api);

  /// Startdag van het te tonen venster (ISO `YYYY-MM-DD`); default =
  /// eerstvolgende maandag (zelfde server-default, API.md §5).
  String _from = nextMonday();

  Week? _week;
  bool _loading = true;
  Object? _loadError;

  /// Profiel-id → naam (leden + kinderen) — voor de jarige- en
  /// afwezigheids-badges (best-effort ophaling).
  Map<String, String> _profileNames = const {};

  /// `true` als dit huishouden een AI-instelling heeft
  /// (`GET /ai/settings` → `configured`) — alleen dan toont het
  /// voorstelscherm de AI-motor.
  bool _aiAvailable = false;

  @override
  void initState() {
    super.initState();
    _loadWeek();
    _loadProfiles();
    _loadAiAvailability();
  }

  // ── Laden ─────────────────────────────────────────────────────────────

  /// `GET /planning/week?from=` — het 7-daags venster.
  Future<void> _loadWeek() async {
    setState(() {
      _loading = true;
      _loadError = null;
    });
    try {
      final week = await _planning.week(from: _from);
      if (!mounted) return;
      setState(() {
        _week = week;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loadError = e;
        _loading = false;
      });
    }
  }

  /// Leden + kindprofielen (API.md §3) → [profileId, naam] map, leden
  /// eerst en daarna de kinderen (de volgorde toont [DayDetailSheet]
  /// zo). Best-effort: bij een mislukte call blijven de badges de ids
  /// zelf tonen; de planning zelf werkt gewoon verder.
  Future<void> _loadProfiles() async {
    final householdId = widget.auth.session.currentHousehold?.id;
    if (householdId == null) return;
    List<Member> members = const [];
    List<ChildProfile> children = const [];
    try {
      members = await _household.members(householdId);
    } catch (_) {
      // best-effort: de badges tonen dan alleen de kinderen.
    }
    try {
      children = await _household.children(householdId);
    } catch (_) {
      // best-effort: de badges tonen dan alleen de leden.
    }
    try {
      final names = <String, String>{
        for (final m in members)
          m.userId: m.name ?? m.email,
        for (final c in children) c.childId: c.name,
      };
      if (!mounted) return;
      setState(() => _profileNames = names);
    } catch (_) {
      // best-effort — de planning mag niet afhangen van de profiel-lijst.
    }
  }

  /// `GET /ai/settings` (best-effort): bepaalt of de AI-motor in het
  /// voorstelscherm zichtbaar is.
  Future<void> _loadAiAvailability() async {
    try {
      final settings = await _ai.getSettings();
      if (!mounted) return;
      setState(() => _aiAvailable = settings.configured);
    } catch (_) {
      // best-effort: AI-motor blijft verborgen.
    }
  }

  // ── Acties ────────────────────────────────────────────────────────────

  /// `◀ ▶`: het 7-daags venster met één week verplaatsen.
  void _shiftWeek(int deltaWeeks) {
    final start = parseIsoDate(_from);
    if (start == null) return;
    final newFrom = start.add(Duration(days: 7 * deltaWeeks));
    setState(() => _from = toIsoDate(newFrom));
    _loadWeek();
  }

  /// Dag-detail (beheren van maaltijden + aanwezigheid). Pop't `true`
  /// na een wijziging → de week opnieuw laden.
  Future<void> _openDay(WeekDay day) async {
    final context = this.context;
    final changed = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (_) => DayDetailSheet(
        planning: _planning,
        auth: widget.auth,
        date: day.date,
        main: day.main,
        dessert: day.dessert,
        absent: day.absent,
        profileNames: _profileNames,
      ),
    );
    if (changed == true) {
      await _loadWeek();
    }
  }

  /// De generator is alleen zinvol voor vensters die (mede) vandaag of
  /// in de toekomst liggen (v0.1.38: een verstreken venster weigert de
  /// server met `400`) → de FAB verbergen zodra het **getoonde** venster
  /// volledig in het verleden ligt.
  bool get _canGenerate {
    final from = parseIsoDate(_week?.from);
    if (from == null) return false;
    // Het venster is `[from … from+6]`; volledig verstreken alleen als
    // `from+6` vóór vandaag ligt (de server weigert dan met `400`).
    final end = from.add(const Duration(days: 6));
    final today = DateTime.now().copyWith(
        hour: 0, minute: 0, second: 0, millisecond: 0, microsecond: 0);
    return !end.isBefore(today);
  }

  /// "Genereer weekmenu" → het voorstelscherm; pop't `true` na "Pas toe"
  /// (de sheet bevestigt zelf) → de week opnieuw laden. Een venster dat
  /// (deels) in het verleden ligt wordt ge-clamped naar vandaag —
  /// `apply` op een verstreken `from` faalt (v0.1.38, `400`).
  Future<void> _openProposal() async {
    final context = this.context;
    final todayIso = toIsoDate(DateTime.now().copyWith(
        hour: 0, minute: 0, second: 0, millisecond: 0, microsecond: 0));
    // Het getoonde venster als basis (de week is het enige dat toepasbaar
    // is; `week.from` is de start die de server teruggegeven heeft).
    final windowFrom = _week?.from ?? _from;
    final proposalFrom =
        windowFrom.compareTo(todayIso) < 0 ? todayIso : windowFrom;
    final applied = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      isDismissible: false, // een lopende (AI-)generatie mag niet verwezen worden
      builder: (_) => MenuProposalSheet(
        planning: _planning,
        ai: _ai,
        from: proposalFrom,
        aiAvailable: _aiAvailable,
        profileNames: _profileNames,
      ),
    );
    if (applied == true) {
      await _loadWeek();
    }
  }

  // ── UI ────────────────────────────────────────────────────────────────

  /// "ma 22 dec – zo 28 dec" voor de balk; ongeldige startdatum → alleen
  /// die string tonen (geen valse einddatum uit `now()`).
  String _weekLabel() {
    final from = _week?.from ?? _from;
    final fromDate = parseIsoDate(from);
    if (fromDate == null) return from;
    return '${formatDayName(from)} – '
        '${formatDayName(toIsoDate(fromDate.add(const Duration(days: 6))))}';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    final week = _week;
    final Widget content = AppListState(
      loading: _loading,
      error: _loadError,
      fallback: 'De planning kon niet geladen worden.',
      onRetry: _loadWeek,
      hasItems: week != null && week.days.isNotEmpty,
      empty: const AppEmptyState(
        icon: Icons.calendar_month_outlined,
        title: 'Nog geen planning.',
        subtitle: 'Genereer een weekmenu om te starten.',
      ),
      content: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
        children: [
          for (final day in week?.days ?? const <WeekDay>[])
            PlanningDayCard(
              day: day,
              profileNames: _profileNames,
              onTap: () => _openDay(day),
            ),
        ],
      ),
    );

    return Column(
      children: [
        // Weknavigatie + venster-label.
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          child: Row(
            children: [
              IconButton(
                tooltip: 'Vorige week',
                icon: const Icon(Icons.chevron_left),
                onPressed: () => _shiftWeek(-1),
              ),
              Expanded(
                child: Center(
                  child: Text(
                    _weekLabel(),
                    style: theme.textTheme.titleSmall
                        ?.copyWith(fontWeight: FontWeight.w600),
                  ),
                ),
              ),
              IconButton(
                tooltip: 'Volgende week',
                icon: const Icon(Icons.chevron_right),
                onPressed: () => _shiftWeek(1),
              ),
            ],
          ),
        ),
        Expanded(
          child: Stack(
            children: [
              content,
              if (!_loading && _loadError == null && _canGenerate)
                Positioned(
                  right: 16,
                  bottom: 16,
                  child: FloatingActionButton.extended(
                    onPressed: _openProposal,
                    icon: const Icon(Icons.auto_awesome),
                    label: const Text('Genereer weekmenu'),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}
