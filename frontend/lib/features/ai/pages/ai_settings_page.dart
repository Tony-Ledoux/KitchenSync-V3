import 'package:flutter/material.dart';

import 'package:frontend/core/data/api_exception.dart';
import 'package:frontend/core/widgets/app_snackbar.dart';
import 'package:frontend/core/widgets/app_text_field.dart';
import 'package:frontend/features/auth/models/user.dart';
import 'package:frontend/features/auth/services/auth_service.dart';

import '../models/ai_settings.dart';
import '../services/ai_service.dart';

/// AI-instellingen van het **actieve** huishouden (API.md §8, v0.1.21):
/// base-URL + API-key + model, opgeslagen op de ai-service.
///
/// - **OWNER** beheert: formulier (URL, key, model-dropdown) +
///   "Bewaren" (`PUT /ai/settings`) + "Instelling wissen"
///   (`DELETE /ai/settings`).
/// - **LID** ziet read-only: of de AI al ingesteld is, met welk
///   adres/model, en dat de eigenaar de instelling beheert.
///
/// De API-key is een *write-only*-veld: de server geeft hoogstens
/// [AiSettingsView.keyPreview] (laatste 4 tekens) terug. De key-veld
/// staat daarom altijd leeg; een leeg veld bij "Bewaren" houdt de
/// huidige key, een ingetypte key vervangt hem.
///
/// Model-dropdown: `GET /ai/models` (provider-proxy met de opgeslagen
/// key). Zolang die call nog niet geslaagd is (of bij een
/// provider-fout) valt het veld terug op vrije tekst — het contract
/// staat dus nooit in de weg.
class AiSettingsPage extends StatefulWidget {
  const AiSettingsPage({super.key, required this.auth});

  /// Sessie + de centrale [ApiClient] (via [AuthService.api]).
  final AuthService auth;

  @override
  State<AiSettingsPage> createState() => _AiSettingsPageState();
}

class _AiSettingsPageState extends State<AiSettingsPage> {
  late final AiService _ai = AiService(widget.auth.api);

  /// `null` + [loadError] == null = nog aan het laden.
  AiSettingsView? _view;
  String? _loadError;

  final TextEditingController _baseUrlCtrl = TextEditingController();
  final TextEditingController _apiKeyCtrl = TextEditingController();
  final TextEditingController _modelCtrl = TextEditingController();

  /// `true` = de API-key onthullen (suffix-icoon).
  bool _showKey = false;

  /// Modellen uit `GET /ai/models`; leeg = nog niet (her)laden.
  List<AiModel> _models = const [];
  bool _modelsLoading = false;
  /// Oorzaak van een mislukte models-opvraag (bv. provider-fout) —
  /// het model-veld is dan een plain text field.
  String? _modelsError;

  bool _saving = false;
  bool _deleting = false;
  String? _apiError;

  /// De rol in het **actieve** huishouden bepaalt de weergave
  /// (de backend beslist uiteindelijk — API.md §8).
  bool get _isOwner =>
      widget.auth.session.currentHousehold?.role == HouseholdRole.owner;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _baseUrlCtrl.dispose();
    _apiKeyCtrl.dispose();
    _modelCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final view = await _ai.getSettings();
      if (!mounted) return;
      setState(() {
        _view = view;
        _loadError = null;
        _baseUrlCtrl.text = view.baseUrl ?? '';
        _modelCtrl.text = view.model ?? '';
        _apiKeyCtrl.clear();
      });
      if (view.configured) {
        await _loadModels();
      }
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _loadError = e.message;
      });
      AppSnackbar.showError(context, e.message);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loadError =
            'De AI-instellingen konden niet worden opgehaald. Probeer het opnieuw.';
      });
      AppSnackbar.showError(
          context, 'De AI-instellingen konden niet worden opgehaald. Probeer het opnieuw.');
    }
  }

  /// `GET /ai/models` (best-effort: de pagina werkt ook zonder de lijst).
  Future<void> _loadModels() async {
    setState(() {
      _modelsLoading = true;
      _modelsError = null;
    });
    try {
      final models = await _ai.listModels();
      if (!mounted) return;
      setState(() {
        _models = models;
        _modelsLoading = false;
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _models = const [];
        _modelsLoading = false;
        _modelsError = e.message;
      });
      AppSnackbar.showError(context, e.message);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _models = const [];
        _modelsLoading = false;
        _modelsError =
            'De modellenlijst kon niet worden opgehaald — vul het model handmatig in.';
      });
      AppSnackbar.showError(
          context,
          'De modellenlijst kon niet worden opgehaald — vul het model handmatig in.');
    }
  }

  // ── Acties (OWNER) ────────────────────────────────────────────────────

  /// `PUT /ai/settings`: base-URL altijd, key alleen als gewijzigd,
  /// model leeg = wissen.
  Future<void> _save() async {
    final baseUrl = _baseUrlCtrl.text.trim();
    if (!baseUrl.startsWith('http://') && !baseUrl.startsWith('https://')) {
      setState(() {
        _apiError =
            'De base-URL moet beginnen met http:// of https:// (bv. https://api.openai.com/v1).';
      });
      return;
    }

    final apiKey = _apiKeyCtrl.text.trim();
    final model = _modelCtrl.text.trim();
    setState(() {
      _saving = true;
      _apiError = null;
    });
    try {
      final view = await _ai.saveSettings(
        baseUrl: baseUrl,
        apiKey: apiKey.isEmpty ? null : apiKey,
        model: model.isEmpty ? null : model,
      );
      if (!mounted) return;
      setState(() {
        _view = view;
        _saving = false;
        _baseUrlCtrl.text = view.baseUrl ?? baseUrl;
        _modelCtrl.text = view.model ?? '';
        _apiKeyCtrl.clear();
        _showKey = false;
      });
      AppSnackbar.showSuccess(context, 'AI-instellingen opgeslagen.');
      // De provider (en dus de modellenlijst) kan nu veranderen → opnieuw
      // ophalen, best-effort.
      await _loadModels();
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _apiError = e.message;
      });
      AppSnackbar.showError(context, e.message);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _apiError =
            'De AI-instellingen konden niet worden opgeslagen. Probeer het opnieuw.';
      });
      AppSnackbar.showError(
          context,
          'De AI-instellingen konden niet worden opgeslagen. Probeer het opnieuw.');
    }
  }

  /// "Instelling wissen" → bevestiging → `DELETE /ai/settings` (204).
  Future<void> _confirmDelete() async {
    final theme = Theme.of(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('AI-instelling wissen?'),
        content: const Text(
            'De base-URL en de opgeslagen API-key van dit huishouden worden '
            'definitief verwijderd. Alle leden zien de AI daarna als '
            'niet-geconfigureerd. Dit kan niet ongedaan worden gemaakt.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Annuleren'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: theme.colorScheme.error,
              foregroundColor: theme.colorScheme.onError,
            ),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Wissen'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    await _delete();
  }

  Future<void> _delete() async {
    setState(() {
      _deleting = true;
      _apiError = null;
    });
    try {
      await _ai.deleteSettings();
      if (!mounted) return;
      setState(() {
        _deleting = false;
        _view = null;
        _baseUrlCtrl.clear();
        _apiKeyCtrl.clear();
        _modelCtrl.clear();
        _models = const [];
      });
      AppSnackbar.showSuccess(context, 'AI-instelling gewist.');
      // De achtergrond is veranderd → opnieuw laden (nu onconfigured).
      await _load();
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _deleting = false;
        _apiError = e.message;
      });
      AppSnackbar.showError(context, e.message);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _deleting = false;
        _apiError = 'De AI-instelling kon niet worden gewist. Probeer het opnieuw.';
      });
      AppSnackbar.showError(
          context,
          'De AI-instelling kon niet worden gewist. Probeer het opnieuw.');
    }
  }

  // ── Weergave ──────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(title: const Text('AI-instellingen')),
      body: _buildBody(theme),
      bottomNavigationBar: _isOwner
          ? SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                child: SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: (_saving || _deleting) ? null : _save,
                    icon: _saving
                        ? const SizedBox.square(
                            dimension: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.save_outlined),
                    label: Text(_saving ? 'Wordt opgeslagen…' : 'Bewaren'),
                  ),
                ),
              ),
            )
          : null,
    );
  }

  Widget _buildBody(ThemeData theme) {
    // Laden.
    if (_view == null && _loadError == null) {
      return const Center(child: CircularProgressIndicator());
    }

    // Laadfout.
    if (_view == null && _loadError != null) {
      return _errorBody(theme, _loadError!, onRetry: _load);
    }

    final view = _view!;

    if (!_isOwner) {
      // ── Lid: read-only ───────────────────────────────────────────────
      return ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
        children: [
          _statusCard(theme, view),
          const SizedBox(height: 16),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Row(
                children: [
                  Icon(
                    view.configured ? Icons.info_outline : Icons.lock_outline,
                    color: theme.colorScheme.outline,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      view.configured
                          ? 'De eigenaar van dit huishouden beheert de AI-instellingen. Je kunt de AI hier wel gebruiken.'
                          : 'De eigenaar van dit huishouden beheert de AI-instellingen. De AI is nog niet geconfigureerd.',
                      style: theme.textTheme.bodyMedium,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      );
    }

    // ── Eigenaar: formulier ─────────────────────────────────────────────
    final keyConfigured = view.keyPreview != null;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
      children: [
        _statusCard(theme, view),
        const SizedBox(height: 16),
        // Uitleg boven de velden.
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Text(
            'Deze instelling hoort bij het hele huishouden: alle leden '
            'krijgen toegang tot de AI met deze provider en dit model. '
            'De API-key wordt versleuteld opgeslagen en wordt nooit '
            'teruggestuurd naar apparaten.',
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.outline,
            ),
          ),
        ),

        AppTextField(
          controller: _baseUrlCtrl,
          label: 'Base-URL',
          icon: Icons.link,
          helper: 'OpenAI-compatibele endpoint, '
              'bv. https://api.openai.com/v1',
          hint: 'https://…',
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: 16),
        AppTextField(
          controller: _apiKeyCtrl,
          label: 'API-key',
          icon: Icons.key,
          obscure: !_showKey,
          helper: keyConfigured
              ? '${view.keyPreview} is opgeslagen — laat dit veld leeg '
                  'om de huidige key te behouden.'
              : 'Verplicht bij het eerste opslaan (bv. sk-…)',
          hint: keyConfigured ? 'Nieuwe key (optioneel)' : 'sk-…',
          suffixIcon: _showKey ? Icons.visibility : Icons.visibility_off,
          onSuffixIconTap: () => setState(() => _showKey = !_showKey),
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: 16),
        _buildModelField(theme),
        if (_modelsLoading) ...[
          const SizedBox(height: 12),
          Row(
            children: [
              const SizedBox.square(
                dimension: 16,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
              const SizedBox(width: 10),
              Text(
                'Modellenlijst wordt opgehaald…',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.outline,
                ),
              ),
            ],
          ),
        ],

        // ── Instelling wissen (alleen als er iets is opgeslagen) ───────
        if (view.configured) ...[
          const SizedBox(height: 28),
          Row(
            children: [
              Icon(Icons.delete_outline,
                  size: 18, color: theme.colorScheme.error),
              const SizedBox(width: 8),
              Text(
                'Instelling wissen',
                style: theme.textTheme.titleSmall?.copyWith(
                  color: theme.colorScheme.error,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(
              foregroundColor: theme.colorScheme.error,
              side: BorderSide(color: theme.colorScheme.error),
            ),
            onPressed: (_saving || _deleting)
                ? null
                : _confirmDelete,
            icon: _deleting
                ? const SizedBox.square(
                    dimension: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.delete_sweep_outlined),
            label: Text(_deleting ? 'Wordt gewist…' : 'Instelling wissen'),
          ),
        ],

        // ── API-fout ────────────────────────────────────────────────────
        if (_apiError != null) ...[
          const SizedBox(height: 20),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: theme.colorScheme.errorContainer,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              children: [
                Icon(Icons.error_outline,
                    color: theme.colorScheme.onErrorContainer),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    _apiError!,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: theme.colorScheme.onErrorContainer,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  /// Modelveld: dropdown met de provider-modellen (`GET /ai/models`);
  /// zonder lijst (nog niet ingesteld / provider-fout) een plain text
  /// field, zodat het contract de user niet blokkeert.
  Widget _buildModelField(ThemeData theme) {
    final models = _models;
    if (models.isEmpty) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AppTextField(
            controller: _modelCtrl,
            label: 'Model',
            icon: Icons.auto_awesome,
            helper: _modelsError ??
                'Model-id van de provider (bv. gpt-4o-mini); leeg = '
                'provider-default.',
            hint: 'gpt-4o-mini',
            onChanged: (_) => setState(() {}),
          ),
          if (_modelsError != null) ...[
            const SizedBox(height: 8),
            Row(
              children: [
                Icon(Icons.refresh,
                    size: 16, color: theme.colorScheme.outline),
                const SizedBox(width: 6),
                TextButton(
                  onPressed: _modelsLoading ? null : _loadModels,
                  child: const Text('Opnieuw proberen'),
                ),
              ],
            ),
          ],
        ],
      );
    }

    // Dropdown-items: "provider-default" (leeg) + de model-ids; de
    // huidige waarde komt altijd in de lijst (anders weigert de
    // DropdownButton hem — bv. een model dat de provider niet (meer)
    // teruggeeft).
    final current = _modelCtrl.text.trim();
    final ids = models.map((m) => m.id).toList();
    if (current.isNotEmpty && !ids.contains(current)) {
      ids.insert(0, current);
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        DropdownButtonFormField<String>(
          initialValue: current.isEmpty ? '' : current,
          isExpanded: true,
          decoration: const InputDecoration(
            labelText: 'Model',
            helperText:
                'Uit de provider (GET /ai/models); leeg = provider-default.',
            prefixIcon: Icon(Icons.auto_awesome),
          ),
          items: [
            const DropdownMenuItem<String>(
              value: '',
              child: Text('(provider-default)'),
            ),
            for (final id in ids)
              DropdownMenuItem<String>(value: id, child: Text(id)),
          ],
          onChanged: (_saving || _deleting)
              ? null
              : (value) {
                  setState(() {
                    _modelCtrl.text = value ?? '';
                  });
                },
        ),
      ],
    );
  }

  /// Statuskaart: of de AI ingesteld is (beide rollen).
  Widget _statusCard(ThemeData theme, AiSettingsView view) {
    final ok = view.configured;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            Icon(
              ok ? Icons.check_circle_outline : Icons.radio_button_unchecked,
              color: ok
                  ? theme.colorScheme.primary
                  : theme.colorScheme.outline,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    ok ? 'AI ingesteld' : 'Nog niet ingesteld',
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  if (ok) ...[
                    const SizedBox(height: 4),
                    Text(
                      'Base-URL: ${view.baseUrl ?? '—'}',
                      style: theme.textTheme.bodySmall,
                    ),
                    Text(
                      'Model: ${view.model ?? 'provider-default'}'
                      '${view.keyPreview != null ? ' · key ${view.keyPreview}' : ''}',
                      style: theme.textTheme.bodySmall,
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Foutbody met "Opnieuw proberen".
  Widget _errorBody(
    ThemeData theme,
    String message, {
    VoidCallback? onRetry,
  }) {
    return Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        children: [
          Icon(Icons.error_outline, size: 40, color: theme.colorScheme.error),
          const SizedBox(height: 12),
          Text(
            message,
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyLarge,
          ),
          if (onRetry != null) ...[
            const SizedBox(height: 16),
            OutlinedButton.icon(
              onPressed: onRetry,
              icon: const Icon(Icons.refresh),
              label: const Text('Opnieuw proberen'),
            ),
          ],
        ],
      ),
    );
  }
}
