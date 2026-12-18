import 'package:flutter/material.dart';

import 'package:frontend/core/data/api_exception.dart';
import 'package:frontend/core/widgets/app_error_retry.dart';
import 'package:frontend/core/widgets/app_loading_view.dart';
import 'package:frontend/features/planning/models/planning.dart';
import 'package:frontend/features/planning/services/planning_service.dart';

/// Recept-picker voor één dag + type (API.md §5
/// `GET /planning/suggestions?date=&type=`): de veiligheidsgefilterde
/// recepten, gerangschikt (gewogen rating-gemiddelde van de **aanwezige**
/// profielen die dag, verjaardag ×2).
///
/// [type] = [MealType.main] (alles behalve `desserts-gebak`) óf
/// [MealType.dessert] (alleen `desserts-gebak`). De server berekent de
/// veiligheidsfilter op basis van de **aanwezigheid** die dag — deze
/// sheet stuurt dus alleen [date] + [type] mee.
///
/// Tikken op een rij sluit de sheet met de gekozen [RankedRecipe]
/// (de caller vervangt dan de maaltijd/voorstel-dag).
class SuggestionsSheet extends StatefulWidget {
  const SuggestionsSheet({
    super.key,
    required this.planning,
    required this.date,
    required this.type,
  });

  final PlanningService planning;
  final String date;
  final MealType type;

  @override
  State<SuggestionsSheet> createState() => _SuggestionsSheetState();
}

class _SuggestionsSheetState extends State<SuggestionsSheet> {
  List<RankedRecipe> _items = const [];
  bool _loading = true;
  Object? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final items = await widget.planning.suggestions(
          date: widget.date, type: widget.type);
      if (!mounted) return;
      setState(() {
        _items = items;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e;
        _loading = false;
      });
    }
  }

  String _message(Object e) {
    if (e is ApiException) return e.message;
    if (e is NetworkException) return e.message;
    return 'De receptenvoorstellen konden niet geladen worden.';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    final Widget body;
    if (_loading) {
      body = const AppLoadingView();
    } else if (_error != null) {
      body = AppErrorRetry(
        message: _message(_error!),
        onRetry: _load,
      );
    } else if (_items.isEmpty) {
      body = Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.no_food, size: 40, color: theme.colorScheme.outline),
              const SizedBox(height: 12),
              Text(
                'Geen veilig ${widget.type.label.toLowerCase()} voor deze dag.',
                style: theme.textTheme.titleSmall,
              ),
              const SizedBox(height: 4),
              Text(
                'Alle kandidaten bevatten allergenen of te vermijden '
                'producten van wie die dag aanwezig is.',
                textAlign: TextAlign.center,
                style: theme.textTheme.bodySmall
                    ?.copyWith(color: theme.colorScheme.outline),
              ),
            ],
          ),
        ),
      );
    } else {
      body = ListView(
        children: [
          for (final item in _items)
            ListTile(
              onTap: () => Navigator.of(context).pop(item),
              title: Text(item.name),
              subtitle: item.warnings.isEmpty
                  ? null
                  : Text(item.warnings.join(' · ')),
              trailing: item.score != null
                  ? Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.star_rounded,
                            size: 18, color: theme.colorScheme.primary),
                        const SizedBox(width: 4),
                        Text(item.score!.toStringAsFixed(1)),
                      ],
                    )
                  : null,
            ),
        ],
      );
    }

    return DraggableScrollableSheet(
      initialChildSize: 0.55,
      minChildSize: 0.4,
      maxChildSize: 0.92,
      expand: false,
      builder: (context, scrollController) => Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
            child: Text(
              '${widget.type.label} kiezen',
              style: theme.textTheme.titleLarge
                  ?.copyWith(fontWeight: FontWeight.w600),
            ),
          ),
          Expanded(child: body),
        ],
      ),
    );
  }
}
