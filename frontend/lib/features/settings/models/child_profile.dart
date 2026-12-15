/// Kindprofiel (API.md §3 "Kindprofielen", v0.1.1): een profiel **zonder
/// account/login** voor aanwezigheid, allergenen en te-venijden-producten
/// binnen een huishouden.
///
/// 1-op-1 met `ChildDto` uit de auth-service, zodat API-responses direct
/// geparst kunnen worden.
class ChildProfile {
  const ChildProfile({
    required this.childId,
    required this.name,
    this.birthDate,
    this.allergens = const <String>[],
    this.avoidProducts = const <String>[],
    this.scheduleRef,
  });

  final String childId;
  final String name;

  /// Geboortedatum, ISO `YYYY-MM-DD`; `null` = niet opgegeven.
  final String? birthDate;

  /// Allergen-**masterlist-ids** (API v0.1.14; `GET /recipes/allergens`).
  /// De toonbare naam haalt de UI uit de masterlist.
  final List<String> allergens;

  /// Te vermijden producten (API v0.1.22): **product-ids** uit de globale
  /// productcatalogus (recipe-service, §4) — zelfde conventie als
  /// `User.avoidProducts` (v0.1.16): ondoorzichtig opgeslagen, de toonbare
  /// naam haalt de UI uit de catalogus.
  final List<String> avoidProducts;

  /// Referentie naar een rooster (API v0.1.1) — vandaag altijd `null`.
  final String? scheduleRef;

  factory ChildProfile.fromJson(Map<String, dynamic> json) => ChildProfile(
        childId: json['childId'] as String,
        name: json['name'] as String,
        birthDate: json['birthDate'] as String?,
        allergens: (json['allergens'] as List<dynamic>? ?? const [])
            .whereType<String>()
            .toList(),
        avoidProducts: (json['avoidProducts'] as List<dynamic>? ?? const [])
            .whereType<String>()
            .toList(),
        scheduleRef: json['scheduleRef'] as String?,
      );
}
