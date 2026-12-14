import 'package:frontend/core/data/api_client.dart';

import '../models/ai_settings.dart';

/// AI-instellingen per huishouden (API.md §8, v0.1.21):
/// `GET/PUT/DELETE /ai/settings` + `GET /ai/models`.
///
/// De tenant-context komt uit de gateway-headers (`X-User-Id`,
/// `X-Household-Id`, `X-Household-Role` — uit de JWT van het **actieve**
/// huishouden; API.md §2.2/§2.3) — deze service stuurt dus géén
/// `householdId` mee: het actieve huishouden uit de sessie is het
/// bedoelde huishouden (zelfde conventie als HouseholdService).
///
/// Rollen (de backend beslist, API.md §8):
/// - OWNER: `PUT`/`DELETE /ai/settings`;
/// - elk lid: `GET /ai/settings`, `GET /ai/models`.
/// Als een MEMBER probeert te schrijven → `403 FORBIDDEN` ([ApiException])
/// en de UI toont de servermelding.
///
/// De API-key reist **nooit** via deze service heen: `PUT /ai/settings`
/// krijgt hem hooguit één keer mee (nieuw opslaan/wijzigen) en de
/// response bevat hoogstens [AiSettingsView.keyPreview].
class AiService {
  AiService(this._api);

  final ApiClient _api;

  /// `GET /ai/settings` — de instelling zoals alle leden die zien.
  Future<AiSettingsView> getSettings() async {
    final json = await _api.call('GET', '/ai/settings');
    return AiSettingsView.fromJson((json as Map).cast<String, dynamic>());
  }

  /// `PUT /ai/settings` (OWNER).
  ///
  /// - [baseUrl]: altijd meegegeven (verplicht; moet met `http://` of
  ///   `https://` beginnen, anders `400 VALIDATION_ERROR`);
  /// - [apiKey]: alleen meesturen als er een nieuwe/in een gewijzigde is
  ///   ingetypt — weggelaten = de bestaande key blijft (het is onmogelijk
  ///   om de huidige op te vragen: die komt nooit terug);
  /// - [model]: lege/`null` waarde = wissen (provider-default).
  ///
  /// Retourneert de nieuwe view (met `keyPreview`).
  Future<AiSettingsView> saveSettings({
    required String baseUrl,
    String? apiKey,
    String? model,
  }) async {
    final body = <String, dynamic>{
      'baseUrl': baseUrl,
      if (apiKey != null && apiKey.isNotEmpty) 'apiKey': apiKey,
      'model': model ?? '',
    };
    final json = await _api.call('PUT', '/ai/settings', body: body);
    return AiSettingsView.fromJson((json as Map).cast<String, dynamic>());
  }

  /// `DELETE /ai/settings` (OWNER): instelling + opgeslagen key wissen
  /// (204, geen body).
  Future<void> deleteSettings() async {
    await _api.call('DELETE', '/ai/settings');
  }

  /// `GET /ai/models` — proxy naar `{base}/models` met de **opgeslagen**
  /// key als Bearer-token. Nog geen instelling → `400 LLM_CONFIG_MISSING`;
  /// provider-fout → `502 LLM_UPSTREAM_ERROR` (Nederlands, sans-key).
  Future<List<AiModel>> listModels() async {
    final list = await _api.call('GET', '/ai/models');
    return (list as List<dynamic>? ?? const <dynamic>[])
        .whereType<Map<String, dynamic>>()
        .map(AiModel.fromJson)
        .toList();
  }
}
