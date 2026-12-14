/// AI-instelling per huishouden (API.md §8, v0.1.21).
///
/// [keyPreview] is hooguit de laatste 4 tekens van de API-key
/// (herkenning); de ruwe key wordt door de backend **nooit**
/// teruggegeven — ook niet aan de OWNER.
class AiSettingsView {
  const AiSettingsView({
    required this.configured,
    this.baseUrl,
    this.model,
    this.keyPreview,
  });

  /// `false` + lege velden = het huishouden heeft nog geen instelling.
  final bool configured;

  /// Base-URL van de OpenAI-compatibele provider (bv.
  /// `https://api.openai.com/v1`) — geen secret.
  final String? baseUrl;

  /// Gekozen model (bv. `gpt-4o-mini`); `null` = de provider-default.
  final String? model;

  /// Laatste 4 tekens van de API-key (bv. `••••1234`) — of `null` als
  /// er geen key is opgeslagen.
  final String? keyPreview;

  factory AiSettingsView.fromJson(Map<String, dynamic> json) => AiSettingsView(
        configured: json['configured'] as bool? ?? false,
        baseUrl: json['baseUrl'] as String?,
        model: json['model'] as String?,
        keyPreview: json['keyPreview'] as String?,
      );
}

/// Een model uit `GET /ai/models` (provider-side `[{id, owned_by?}]`).
class AiModel {
  const AiModel({required this.id, this.ownedBy});

  final String id;

  /// Optionele `owned_by` van de provider (bv. eigen fine-tuned model);
  /// `null` = standaardmodel.
  final String? ownedBy;

  factory AiModel.fromJson(Map<String, dynamic> json) => AiModel(
        id: json['id'] as String,
        ownedBy: json['owned_by'] as String?,
      );
}
