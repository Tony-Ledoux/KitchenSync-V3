import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';

import 'package:frontend/core/data/api_exception.dart';
import 'package:frontend/core/widgets/app_text_field.dart';
import 'package:frontend/features/settings/models/product.dart';
import 'package:frontend/features/settings/services/product_catalog_service.dart';

/// Te-vermijden-producten picker (API.md §3, v0.1.16) als **bottom sheet**
/// — zelfde patroon als de allergen-picker (keyboard-meeschuiven,
/// toogled-keuze, "Klaar" alleen bij wijziging), maar dan met:
///
/// - **server-side zoek**: elke (gedebounced) invoer wordt als `search`
///   param naar `GET /recipes/products` gestuurd, zodat het zoeken over
///   ALLE producten gaat — ook over die op pagina 2+;
/// - **paginatie**: scrollen onderaan haalt de volgende pagina
///   (`totalPages` uit de response bepaalt of er nog meer is);
/// - **categoriefilter**: chips uit de masterlist (`category`-param);
/// - alleen **globale** producten (`scope=global`) — het profiel is
///   huishoudens-onafhankelijk.
///
/// Retourneert de **volledige nieuwe selectie** (product-ids) of `null`
/// bij "Annuleren". Items uit de huidige selectie die nog niet in de
/// geladen lijst staan (bv. na zoekterm-wijziging) blijven gewoon in de
/// selectie staan — deselecteren kan via de chip op het profielscherm.
class ProductPickerSheet extends StatefulWidget {
  const ProductPickerSheet({
    super.key,
    required this.service,
    required this.selected,
    this.photoLoader,
  });

  /// Productcatalogus (API.md §4) — bron voor de lijst + categorieën.
  final ProductCatalogService service;

  /// Huidige selectie van het profiel (product-ids). De sheet begint
  /// ermee en retourneert de volledige (mogelijk gewijzigde) selectie.
  final List<String> selected;

  /// Ladt de foto-bytes van een `files/…`-ref (API.md §7); `null` =
  /// geen foto's tonen (tests, of geen [FileService] beschikbaar).
  final Future<Uint8List?> Function(String ref)? photoLoader;

  @override
  State<ProductPickerSheet> createState() => _ProductPickerSheetState();
}

class _ProductPickerSheetState extends State<ProductPickerSheet> {
  static const Duration _searchDebounce = Duration(milliseconds: 350);
  static const double _loadMoreThreshold = 240;

  final TextEditingController _search = TextEditingController();
  final ScrollController _scroll = ScrollController();
  Timer? _searchTimer;

  /// Werkselectie (product-ids, volgorde = volgorde van toevoegen) +
  /// de O(1)-set erachter (geïnit in [initState]: een veld-initilizer
  /// mag geen andere instantleden refereren).
  late final List<String> _selection = List.of(widget.selected);
  late final Set<String> _selectionKeys;

  // ── Lijst-status (server-side) ────────────────────────────────────────
  List<Product> _products = const [];
  int _lastPage = 0;
  int _totalPages = 0;
  int _totalElements = 0;
  bool _loadingFirst = true;
  bool _loadingMore = false;
  Object? _error;
  String? _categoryId;

  /// Afboksings-token: een oude paginahal kan niet meer de state
  /// overschrijven na een nieuwere zoek/categorie-wijziging.
  int _requestId = 0;

  /// Categorie-masterlist voor de filter-chips (best-effort: bij een
  /// laadfout is de rij met chips er gewoon niet — de lijst blijft bruikbaar).
  List<ProductCategory>? _categories;

  bool get _changed {
    final now = _selectionKeys;
    final then = widget.selected.toSet();
    return now.length != then.length || now.difference(then).isNotEmpty;
  }

  bool get _canLoadMore => !_loadingFirst && _lastPage + 1 < _totalPages;

  @override
  void initState() {
    super.initState();
    _selectionKeys = _selection.toSet();
    _scroll.addListener(_onScroll);
    _loadCategories();
    _loadFirst();
  }

  Future<void> _loadCategories() async {
    try {
      final list = await widget.service.listCategories();
      if (!mounted) return;
      setState(() => _categories = list);
    } catch (_) {
      // negeren: de rij met filter-chips blijft dan gewoon weg.
    }
  }

  @override
  void dispose() {
    _searchTimer?.cancel();
    _search.dispose();
    _scroll.dispose();
    super.dispose();
  }

  // ── Laden (server-side search + paginatie) ────────────────────────────

  Future<void> _loadFirst({String? search, String? categoryId}) async {
    final id = ++_requestId;
    setState(() {
      _loadingFirst = true;
      _error = null;
      _products = const [];
      _lastPage = 0;
      _totalPages = 0;
      _totalElements = 0;
    });
    try {
      final page = await widget.service.listGlobalProducts(
        page: 0,
        search: search,
        categoryId: categoryId,
      );
      if (!mounted || id != _requestId) return;
      setState(() {
        _products = List.of(page.content);
        _lastPage = 0;
        _totalPages = page.totalPages;
        _totalElements = page.totalElements;
        _loadingFirst = false;
      });
    } catch (e) {
      if (!mounted || id != _requestId) return;
      setState(() {
        _error = e;
        _loadingFirst = false;
      });
    }
  }

  Future<void> _loadMore() async {
    if (!_canLoadMore || _loadingMore || _loadingFirst) return;
    final id = _requestId;
    final next = _lastPage + 1;
    setState(() => _loadingMore = true);
    try {
      final page = await widget.service.listGlobalProducts(
        page: next,
        search: _search.text.trim(),
        categoryId: _categoryId,
      );
      if (!mounted || id != _requestId) return;
      final known = _products.map((p) => p.id).toSet();
      final fresh = page.content.where((p) => !known.contains(p.id)).toList();
      setState(() {
        _products = [..._products, ...fresh];
        _lastPage = next;
        _totalPages = page.totalPages;
        _totalElements = page.totalElements;
        _loadingMore = false;
      });
    } catch (_) {
      if (!mounted || id != _requestId) return;
      // Scrollen verder is de retry: de footer toont de fout niet —
      // de eerste pagina is al geladen en bruikbaar.
      setState(() => _loadingMore = false);
    }
  }

  void _onScroll() {
    if (!_scroll.hasClients) return;
    final pos = _scroll.position;
    if (pos.pixels >= pos.maxScrollExtent - _loadMoreThreshold) {
      _loadMore();
    }
  }

  void _searchChanged(String _) {
    _searchTimer?.cancel();
    _searchTimer = Timer(_searchDebounce, () {
      final query = _search.text.trim();
      _loadFirst(search: query.isEmpty ? null : query, categoryId: _categoryId);
    });
  }

  void _toggleCategory(String categoryId) {
    final next = _categoryId == categoryId ? null : categoryId;
    _categoryId = next;
    _searchTimer?.cancel();
    _loadFirst(
      search: _search.text.trim().isEmpty ? null : _search.text.trim(),
      categoryId: next,
    );
  }

  // ── Selectie ──────────────────────────────────────────────────────────

  void _toggle(Product p) {
    if (_selectionKeys.contains(p.id)) {
      _selectionKeys.remove(p.id);
      _selection.removeWhere((x) => x == p.id);
    } else {
      _selectionKeys.add(p.id);
      _selection.add(p.id);
    }
    setState(() {});
  }

  // ── UI ────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    // Keyboard-hoogte: zelfde afleiding als de allergen-picker — de sheet
    // staat een `viewInsets.bottom`-padding boven de onderkant (dus nooit
    // achter de toetsen) en de hoogte is afgeleid van het *zichtbare*
    // viewport (venster minus keyboard), niet van het volledige scherm.
    final mq = MediaQuery.of(context);
    final keyboard = mq.viewInsets.bottom;
    final visible = mq.size.height - keyboard;
    final ratio = keyboard > 0 ? 0.75 : 0.55;
    final sheetHeight = (visible * ratio).clamp(320.0, 900.0);

    return Padding(
      padding: EdgeInsets.only(bottom: keyboard),
      child: SizedBox(
        height: sheetHeight,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Te vermijden producten',
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'Alleen globale producten uit de catalogus — zoeken werkt '
                'over de volledige catalogus, niet alleen de zichtbare lijst.',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.outline,
                ),
              ),
              const SizedBox(height: 12),
              AppTextField(
                controller: _search,
                label: 'Zoeken',
                icon: Icons.search,
                hint: 'Bijv. kaas of rijst',
                onChanged: _searchChanged,
              ),
              const SizedBox(height: 8),
              if (_categories != null && _categories!.isNotEmpty)
                SizedBox(
                  height: 44,
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    children: [
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: FilterChip(
                          label: const Text('Alle'),
                          selected: _categoryId == null,
                          onSelected: (_) {
                            // Alleen actief als er daadwerkelijk een
                            // categorie geselecteerd is (anders is "Alle"
                            // al de actieve staat).
                            if (_categoryId != null) {
                              _toggleCategory(_categoryId!);
                            }
                          },
                        ),
                      ),
                      for (final c in _categories!)
                        Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: FilterChip(
                            label: Text(c.name),
                            selected: _categoryId == c.id,
                            onSelected: (_) => _toggleCategory(c.id),
                          ),
                        ),
                    ],
                  ),
                ),
              const SizedBox(height: 8),
              Expanded(
                child: _buildList(theme),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      // [totalElements] uit de response: het totale aantal
                      // (na filter) in de catalogus — de teller klopt dus
                      // ook met server-side zoek/paginatie.
                      '${_selection.length} geselecteerd · '
                      '$_totalElements in de catalogus',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.outline,
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: _loadingFirst ? null : () => Navigator.of(context).pop(),
                    child: const Text('Annuleren'),
                  ),
                  FilledButton(
                    // "Klaar" alleen als er iets is verandert t.o.v. het
                    // profiel — "Annuleren" (of swipen weg) = ongewijzigd.
                    onPressed: (_loadingFirst || !_changed)
                        ? null
                        : () => Navigator.of(context).pop(List.of(_selection)),
                    child: const Text('Klaar'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  String? _categoryName(String categoryId) {
    final categories = _categories;
    if (categories == null) return null;
    for (final c in categories) {
      if (c.id == categoryId) return c.name;
    }
    return null;
  }

  Widget _buildList(ThemeData theme) {
    if (_loadingFirst) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.symmetric(vertical: 24),
          child: CircularProgressIndicator(),
        ),
      );
    }
    if (_error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                _errorMessage(_error!),
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.error,
                ),
              ),
              const SizedBox(height: 8),
              FilledButton.tonal(
                onPressed: () => _loadFirst(
                  search: _search.text.trim(),
                  categoryId: _categoryId,
                ),
                child: const Text('Opnieuw proberen'),
              ),
            ],
          ),
        ),
      );
    }
    if (_products.isEmpty) {
      final query = _search.text.trim();
      return Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 16),
          child: Text(
            query.isEmpty
                ? 'Geen (globale) producten gevonden.'
                : 'Geen producten gevonden op "$query".',
            style: theme.textTheme.bodyMedium,
          ),
        ),
      );
    }

    final rows = <Widget>[
      for (final p in _products)
        ListTile(
          dense: true,
          title: Text(p.name),
          subtitle: _categoryName(p.category) == null
              ? null
              : Text(_categoryName(p.category)!),
          leading: _ProductPhoto(
            ref: p.photoRef,
            loader: widget.photoLoader,
          ),
          trailing: Icon(
            _selectionKeys.contains(p.id)
                ? Icons.check_circle
                : Icons.circle_outlined,
            size: 20,
            color: _selectionKeys.contains(p.id)
                ? theme.colorScheme.primary
                : theme.colorScheme.outline,
          ),
          onTap: () => _toggle(p),
        ),
      if (_canLoadMore || _loadingMore)
        const Padding(
          padding: EdgeInsets.symmetric(vertical: 12),
          child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
        ),
    ];

    return ListView(
      controller: _scroll,
      children: rows,
    );
  }

  String _errorMessage(Object e) {
    if (e is ApiException) return e.message;
    if (e is NetworkException) return e.message;
    return 'De productlijst kon niet geladen worden.';
  }
}

/// Foto-tile: laadt de bytes via [photoLoader] (`GET /files/{ref}`) en
/// toont een fallback-icoon bij een afwezige foto of mislukte ophaling.
class _ProductPhoto extends StatelessWidget {
  const _ProductPhoto({required this.ref, required this.loader});

  final String? ref;
  final Future<Uint8List?> Function(String ref)? loader;

  @override
  Widget build(BuildContext context) {
    final r = ref;
    final l = loader;
    if (r == null || r.isEmpty || l == null) {
      return const Icon(Icons.image_not_supported_outlined, size: 18);
    }
    return FutureBuilder<Uint8List?>(
      future: l(r),
      builder: (context, snapshot) {
        final bytes = snapshot.data;
        if (bytes == null || bytes.isEmpty) {
          return const Icon(Icons.image_not_supported_outlined, size: 18);
        }
        return Image.memory(
          bytes,
          width: 28,
          height: 28,
          fit: BoxFit.cover,
        );
      },
    );
  }
}
