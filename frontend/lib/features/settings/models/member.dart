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
    this.addedAt,
  });

  final String userId;
  final String email;

  /// Toonbare naam; `null` = geen naam opgegeven (toon dan de e-mail).
  final String? name;
  final HouseholdRole role;

  /// Allergen-masterlist-ids (API v0.1.14).
  final List<String> allergens;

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
        addedAt: json['addedAt'] as String?,
      );
}
