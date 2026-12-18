import 'package:frontend/features/auth/models/user.dart';

/// Lid van een huishouden (API.md §3: `GET /auth/households/{id}/members`).
///
/// 1-op-1 met `MemberDto` uit de auth-service.
class Member {
  const Member({
    required this.userId,
    required this.email,
    this.name,
    required this.role,
    this.allergens = const <String>[],
    this.avoidProducts = const <String>[],
    this.birthDate,
    this.addedAt,
  });

  final String userId;
  final String email;

  /// Toonbare naam; `null` = geen naam opgegeven (toon dan de e-mail).
  final String? name;
  final HouseholdRole role;

  /// Allergen-masterlist-ids (API v0.1.14).
  final List<String> allergens;

  /// Te vermijden producten (API v0.1.26): product-ids uit de globale
  /// productcatalogus — zelfde conventie als [User.avoidProducts].
  final List<String> avoidProducts;

  /// Geboortedatum, ISO `YYYY-MM-DD` (API v0.1.33); `null` = niet
  /// opgegeven. De planning-service gebruikt hem voor de verjaardag-
  /// bonus (API.md §5).
  final String? birthDate;

  /// Sinds wanneer lid, ISO-timestamp (API v0.1.1).
  final String? addedAt;

  /// Naam of e-mail — wat er te zien is in de lijst.
  String get displayName {
    final name = this.name?.trim() ?? '';
    return name.isEmpty ? email : name;
  }

  factory Member.fromJson(Map<String, dynamic> json) => Member(
        userId: json['userId'] as String,
        email: json['email'] as String,
        name: json['name'] as String?,
        role: HouseholdRoleX.parse(json['role'] as String?),
        allergens: (json['allergens'] as List<dynamic>? ?? const [])
            .whereType<String>()
            .toList(),
        avoidProducts:
            (json['avoidProducts'] as List<dynamic>? ?? const [])
                .whereType<String>()
                .toList(),
        birthDate: json['birthDate'] as String?,
        addedAt: json['addedAt'] as String?,
      );
}
